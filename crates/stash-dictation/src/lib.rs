//! Shared model verification, download and local microphone-to-text pipeline.
use std::{
    sync::atomic::{AtomicBool, Ordering},
    time::Duration,
};

const REVISION: &str = "5359861c739e955e79d9a303bcbc70fb988958b1";
pub struct Model {
    pub id: &'static str,
    pub bytes: u64,
    pub hash: &'static str,
}
pub const MODELS: [Model; 2] = [
    Model {
        id: "small",
        bytes: 487601967,
        hash: "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b",
    },
    Model {
        id: "base",
        bytes: 147951465,
        hash: "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe",
    },
];
pub fn model(id: &str) -> Result<&'static Model, String> {
    MODELS
        .iter()
        .find(|m| m.id == id)
        .ok_or("Unknown dictation model".into())
}
pub async fn download(
    target: &std::path::Path,
    m: &Model,
    cancel: &AtomicBool,
    progress: impl Fn(u64),
) -> Result<(), String> {
    use sha2::{Digest, Sha256};
    use std::io::Write;
    let dir = target.parent().ok_or("Missing model directory")?;
    std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    let partial = target.with_extension(format!("{}.part", std::process::id()));
    let result = async {
        let client = reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(20))
            .read_timeout(Duration::from_secs(30))
            .timeout(Duration::from_secs(1800))
            .build()
            .map_err(|e| e.to_string())?;
        let request = client
            .get(format!(
                "https://huggingface.co/ggerganov/whisper.cpp/resolve/{REVISION}/ggml-{}.bin",
                m.id
            ))
            .send();
        let mut response = cancellable(request, cancel)
            .await?
            .error_for_status()
            .map_err(|e| format!("Model download failed: {e}"))?;
        let mut file = std::fs::File::create(&partial).map_err(|e| e.to_string())?;
        let mut hash = Sha256::new();
        let mut total = 0u64;
        let mut last = std::time::Instant::now();
        while let Some(bytes) = cancellable(response.chunk(), cancel).await? {
            total += bytes.len() as u64;
            if total > m.bytes {
                return Err("Model download exceeded its expected size.".into());
            }
            hash.update(&bytes);
            file.write_all(&bytes).map_err(|e| e.to_string())?;
            if last.elapsed() >= Duration::from_millis(200) {
                progress(total);
                last = std::time::Instant::now();
            }
        }
        verify_model(m, total, &format!("{:x}", hash.finalize()))?;
        if cancel.load(Ordering::Relaxed) {
            return Err("Download cancelled".into());
        }
        file.sync_all().map_err(|e| e.to_string())?;
        drop(file);
        std::fs::rename(&partial, &target).map_err(|e| e.to_string())?;
        progress(total);
        Ok(())
    }
    .await;
    if result.is_err() {
        let _ = std::fs::remove_file(partial);
    }
    result
}
pub async fn cancellable<T>(
    future: impl std::future::Future<Output = Result<T, reqwest::Error>>,
    cancel: &AtomicBool,
) -> Result<T, String> {
    tokio::pin!(future);
    loop {
        if cancel.load(Ordering::Relaxed) {
            return Err("Download cancelled".into());
        }
        tokio::select! {
            result = &mut future => return result.map_err(|e| format!("Model download interrupted: {e}")),
            _ = tokio::time::sleep(Duration::from_millis(100)) => {}
        }
    }
}

pub fn verify_local_model(
    path: &std::path::Path,
    m: &Model,
    cancel: &AtomicBool,
) -> Result<(), String> {
    use sha2::{Digest, Sha256};
    use std::io::Read;
    let mut file = std::fs::File::open(path)
        .map_err(|_| "Could not open the speech model. Download it again.")?;
    let mut hash = Sha256::new();
    let mut total = 0;
    let mut buffer = [0u8; 65536];
    loop {
        if cancel.load(Ordering::Relaxed) {
            return Err("Cancelled".into());
        }
        let n = file
            .read(&mut buffer)
            .map_err(|_| "Could not read the speech model.")?;
        if n == 0 {
            break;
        }
        total += n as u64;
        if total > m.bytes {
            return Err("Model verification failed. Please download it again.".into());
        }
        hash.update(&buffer[..n]);
    }
    verify_model(m, total, &format!("{:x}", hash.finalize()))
}
pub fn verify_model(m: &Model, size: u64, hash: &str) -> Result<(), String> {
    if size != m.bytes || hash != m.hash {
        Err("Model verification failed. Please download it again.".into())
    } else {
        Ok(())
    }
}
#[cfg(target_os = "macos")]
pub mod native {
    use super::*;
    use std::{
        path::PathBuf,
        sync::{atomic::AtomicU32, Arc, Mutex},
    };

    pub enum Event {
        Recording,
        Seconds(u32),
        Transcribing,
        Level(f32),
    }
    use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
    use rubato::{FftFixedInOut, Resampler};
    use whisper_rs::{FullParams, SamplingStrategy, WhisperContext, WhisperContextParameters};
    const MAX_SECONDS: usize = 300;
    #[link(name = "AVFoundation", kind = "framework")]
    extern "C" {
        static AVMediaTypeAudio: &'static objc2_foundation::NSString;
    }
    fn microphone_permission(cancel: &AtomicBool) -> Result<(), String> {
        use objc2::{
            msg_send,
            runtime::{AnyClass, Bool},
        };
        let class =
            AnyClass::get(c"AVCaptureDevice").ok_or("Microphone permission service unavailable")?;
        // AVFoundation documents these class methods as thread-safe. The framework owns
        // AVMediaTypeAudio; it copies the completion block until authorization completes.
        let status: isize =
            unsafe { msg_send![class, authorizationStatusForMediaType: AVMediaTypeAudio] };
        if status == 3 {
            return Ok(());
        }
        if status != 0 {
            return Err(microphone_error("permission denied"));
        }
        let (sender, receiver) = std::sync::mpsc::channel();
        let callback = block2::RcBlock::new(move |granted: Bool| {
            let _ = sender.send(granted.as_bool());
        });
        unsafe {
            let _: () = msg_send![class, requestAccessForMediaType: AVMediaTypeAudio, completionHandler: &*callback];
        }
        loop {
            if cancel.load(Ordering::Relaxed) {
                return Err("Cancelled".into());
            }
            match receiver.recv_timeout(Duration::from_millis(100)) {
                Ok(true) => return Ok(()),
                Ok(false) => return Err(microphone_error("permission denied")),
                Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {}
                Err(_) => return Err(microphone_error("permission request failed")),
            }
        }
    }
    fn microphone_error(error: impl std::fmt::Display) -> String {
        format!("Microphone unavailable: {error}. Check System Settings > Privacy & Security > Microphone and your sound input device.")
    }
    pub fn record_and_transcribe(
        emit: impl Fn(Event),
        path: PathBuf,
        language: &str,
        cancel: Arc<AtomicBool>,
        stop: Arc<AtomicBool>,
    ) -> Result<String, String> {
        microphone_permission(&cancel)?;
        let device = cpal::default_host()
            .default_input_device()
            .ok_or("No microphone found. Connect an input device and try again.")?;
        let supported = device.default_input_config().map_err(microphone_error)?;
        let rate = supported.sample_rate().0 as usize;
        let channels = supported.channels() as usize;
        if !(8000..=192000).contains(&rate) || channels == 0 || channels > 32 {
            return Err("Unsupported microphone format.".into());
        }
        // Grow organically from a 10-second buffer instead of eagerly allocating 58-230 MB.
        let audio = Arc::new(Mutex::new(Vec::<f32>::with_capacity(rate * 10)));
        let failure = Arc::new(Mutex::new(None::<String>));
        // Loudest buffer since the last publish, as f32 bits (they order like non-negative floats).
        let level = Arc::new(AtomicU32::new(0));
        let config = supported.config();
        macro_rules! stream {
            ($sample:ty) => {{
                let audio = audio.clone();
                let failure = failure.clone();
                let level = level.clone();
                device.build_input_stream(
                    &config,
                    move |data: &[$sample], _| {
                        let mut samples = audio.lock().unwrap();
                        let remaining = (rate * MAX_SECONDS).saturating_sub(samples.len());
                        let before = samples.len();
                        samples.extend(data.chunks_exact(channels).take(remaining).map(|frame| {
                            frame
                                .iter()
                                .map(|v| cpal::Sample::to_sample::<f32>(*v))
                                .sum::<f32>()
                                / channels as f32
                        }));
                        let added = &samples[before..];
                        if !added.is_empty() {
                            let power = added.iter().map(|v| v * v).sum::<f32>();
                            let rms = (power / added.len() as f32).sqrt();
                            level.fetch_max(rms.to_bits(), Ordering::Relaxed);
                        }
                    },
                    move |e| {
                        *failure.lock().unwrap() = Some(microphone_error(e));
                    },
                    None,
                )
            }};
        }
        let stream = match supported.sample_format() {
            cpal::SampleFormat::F32 => stream!(f32),
            cpal::SampleFormat::I16 => stream!(i16),
            cpal::SampleFormat::U16 => stream!(u16),
            cpal::SampleFormat::I32 => stream!(i32),
            _ => return Err("Unsupported microphone sample format.".into()),
        }
        .map_err(microphone_error)?;
        if cancel.load(Ordering::Relaxed) {
            return Err("Cancelled".into());
        }
        stream.play().map_err(microphone_error)?;
        emit(Event::Recording);
        let started = std::time::Instant::now();
        let mut last_second = 0;
        while !stop.load(Ordering::Relaxed)
            && !cancel.load(Ordering::Relaxed)
            && started.elapsed().as_secs() < MAX_SECONDS as u64
        {
            if let Some(e) = failure.lock().unwrap().take() {
                return Err(e);
            }
            let second = started.elapsed().as_secs() as u32;
            if second != last_second {
                emit(Event::Seconds(second));
                last_second = second;
            }
            emit(Event::Level(f32::from_bits(
                level.swap(0, Ordering::Relaxed),
            )));
            std::thread::sleep(Duration::from_millis(100));
        }
        drop(stream);
        if cancel.load(Ordering::Relaxed) {
            return Err("Cancelled".into());
        }
        let samples = std::mem::take(&mut *audio.lock().unwrap());
        if samples.len() < rate / 4
            || samples.iter().fold(0f32, |peak, v| peak.max(v.abs())) < 0.001
        {
            return Err("No speech detected. Try again closer to the microphone.".into());
        }
        emit(Event::Transcribing);
        let pcm = resample(&samples, rate)?;
        drop(samples);
        transcribe(&pcm, &path, language, cancel)
    }
    fn transcribe(
        pcm: &[f32],
        path: &std::path::Path,
        language: &str,
        cancel: Arc<AtomicBool>,
    ) -> Result<String, String> {
        // Native debug logs can include decoded tokens. No log backend is enabled,
        // so these hooks discard Whisper/GGML logs rather than leaking note text.
        whisper_rs::install_logging_hooks();
        let context = WhisperContext::new_with_params(
            path.to_str().ok_or("Invalid model path")?,
            WhisperContextParameters::default(),
        )
        .map_err(|_| {
            "Could not load the speech model. Remove it in Settings and download it again."
        })?;
        if cancel.load(Ordering::Relaxed) {
            return Err("Cancelled".into());
        }
        let mut state = context.create_state().map_err(|e| e.to_string())?;
        let mut params = FullParams::new(SamplingStrategy::Greedy { best_of: 1 });
        params.set_language(if language == "auto" {
            None
        } else {
            Some(language)
        });
        params.set_translate(false);
        params.set_no_context(true);
        params.set_no_timestamps(true);
        params.set_print_progress(false);
        params.set_print_realtime(false);
        params.set_print_timestamps(false);
        params.set_print_special(false);
        params.set_n_threads(2);
        params.set_no_speech_thold(0.6);
        // The Arc stays alive until synchronous full() returns; Whisper only reads the atomic.
        unsafe extern "C" fn abort(data: *mut std::ffi::c_void) -> bool {
            unsafe { &*(data as *const AtomicBool) }.load(Ordering::Relaxed)
        }
        unsafe {
            params.set_abort_callback(Some(abort));
            params.set_abort_callback_user_data(Arc::as_ptr(&cancel) as *mut std::ffi::c_void);
        }
        state
            .full(params, pcm)
            .map_err(|_| "Transcription failed. Try recording again.".to_string())?;
        let segments = state
            .as_iter()
            .map(|segment| segment.to_str_lossy().map(|s| s.into_owned()))
            .collect::<Result<Vec<_>, _>>()
            .map_err(|_| "Could not read the transcript. Try recording again.")?;
        let text = segments.join("").trim().to_string();
        if text.is_empty() {
            return Err("No speech detected. Try again.".into());
        }
        Ok(text)
    }
    pub(super) fn resample(samples: &[f32], rate: usize) -> Result<Vec<f32>, String> {
        if rate == 16000 {
            return Ok(samples.to_vec());
        }
        let mut resampler =
            FftFixedInOut::<f32>::new(rate, 16000, 1024, 1).map_err(|e| e.to_string())?;
        let chunk = resampler.input_frames_next();
        let delay = resampler.output_delay();
        let needed = samples.len() * 16000 / rate;
        let mut output = Vec::with_capacity(needed + delay + chunk);
        let mut padded = vec![0f32; chunk];
        for frame in samples.chunks(chunk) {
            padded[..frame.len()].copy_from_slice(frame);
            if frame.len() < chunk {
                padded[frame.len()..].fill(0.0);
            }
            let result = resampler
                .process(&[&padded[..]], None)
                .map_err(|e| e.to_string())?;
            output.extend_from_slice(&result[0]);
        }
        padded.fill(0.0);
        while output.len() < needed + delay {
            let result = resampler
                .process(&[&padded[..]], None)
                .map_err(|e| e.to_string())?;
            output.extend_from_slice(&result[0]);
        }
        Ok(output[delay..delay + needed].to_vec())
    }
    #[test]
    #[ignore = "requires a downloaded model and a synthetic 16 kHz mono f32le fixture"]
    fn transcribe_fixture() {
        let model = std::env::var("STASH_DICTATION_TEST_MODEL").unwrap();
        let audio = std::fs::read(std::env::var("STASH_DICTATION_TEST_AUDIO").unwrap()).unwrap();
        let pcm = audio
            .chunks_exact(4)
            .map(|b| f32::from_le_bytes(b.try_into().unwrap()))
            .collect::<Vec<_>>();
        let language = std::env::var("STASH_DICTATION_TEST_LANGUAGE").unwrap_or("auto".into());
        let started = std::time::Instant::now();
        let text = transcribe(
            &pcm,
            std::path::Path::new(&model),
            &language,
            Arc::new(AtomicBool::new(false)),
        )
        .unwrap();
        println!(
            "Synthetic fixture: {text} ({:.2}s for {:.2}s audio)",
            started.elapsed().as_secs_f32(),
            pcm.len() as f64 / 16000.
        );
        if let Ok(expected) = std::env::var("STASH_DICTATION_TEST_EXPECT") {
            assert!(
                text.to_lowercase().contains(&expected.to_lowercase()),
                "Unexpected fixture transcript"
            );
        }
    }
    #[test]
    fn conversion_preserves_duration() {
        for rate in [44100, 48000, 16000] {
            let data = vec![0.1; rate];
            let out = resample(&data, rate).unwrap();
            assert_eq!(out.len(), 16000);
            assert!((out[8000] - 0.1).abs() < 0.01);
        }
    }
}
