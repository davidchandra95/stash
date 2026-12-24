import AppKit
import ScreenCaptureKit
import Testing

/// Observe only the disposable test window. The display timestamp comes from the window
/// server, not from the time this process gets around to handling the frame.
@MainActor
final class TypingFrames: NSObject, @preconcurrency SCStreamOutput {
  private var previous: CVPixelBuffer?
  private var pending: (start: UInt64, box: CGRect)?
  private(set) var times: [Double] = []

  @discardableResult
  static func checkVisible(_ window: NSWindow) async throws -> SCWindow {
    let own = try await SCShareableContent.currentProcess
    return try #require(own.windows.first { $0.windowID == window.windowNumber && $0.isOnScreen })
  }

  func start(_ window: NSWindow) async throws -> SCStream {
    let target = try await Self.checkVisible(window)
    let configuration = SCStreamConfiguration()
    configuration.ignoreShadowsSingleWindow = true
    configuration.showsCursor = false
    configuration.width = Int(window.frame.width)
    configuration.height = Int(window.frame.height)
    configuration.pixelFormat = kCVPixelFormatType_32BGRA
    configuration.minimumFrameInterval = CMTime(value: 1, timescale: 120)
    let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: target), configuration: configuration, delegate: nil)
    try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
    try await stream.startCapture()
    try await Task.sleep(for: .milliseconds(250))
    try #require(previous != nil)
    return stream
  }

  func expectCharacter(in view: NSTextView, since start: UInt64) {
    let range = NSRange(location: view.selectedRange().location - 1, length: 1)
    let rect = view.firstRect(forCharacterRange: range, actualRange: nil)
    let frame = view.window!.frame
    pending = (start, CGRect(x: rect.minX - frame.minX, y: frame.maxY - rect.maxY,
      width: rect.width, height: rect.height).integral)
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
    guard let buffer = sample.imageBuffer,
      let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
      let time = info.first?[.displayTime] as? UInt64
    else { return }
    defer { previous = buffer }
    guard let (start, box) = pending, time > start, let previous,
      changed(box, from: previous, to: buffer) else { return }
    var scale = mach_timebase_info_data_t()
    mach_timebase_info(&scale)
    times.append(Double(time - start) * Double(scale.numer) / Double(scale.denom) / 1_000_000)
    pending = nil
  }

  /// Look for new ink inside the typed character, excluding the insertion point at either edge.
  private func changed(_ box: CGRect, from old: CVPixelBuffer, to new: CVPixelBuffer) -> Bool {
    guard box.width >= 5, box.minX >= 0, box.minY >= 0,
      box.maxX <= CGFloat(min(CVPixelBufferGetWidth(old), CVPixelBufferGetWidth(new))),
      box.maxY <= CGFloat(min(CVPixelBufferGetHeight(old), CVPixelBufferGetHeight(new))) else { return false }
    guard CVPixelBufferLockBaseAddress(old, .readOnly) == kCVReturnSuccess else { return false }
    defer { CVPixelBufferUnlockBaseAddress(old, .readOnly) }
    guard CVPixelBufferLockBaseAddress(new, .readOnly) == kCVReturnSuccess else { return false }
    defer { CVPixelBufferUnlockBaseAddress(new, .readOnly) }
    guard let before = CVPixelBufferGetBaseAddress(old)?.assumingMemoryBound(to: UInt8.self),
      let after = CVPixelBufferGetBaseAddress(new)?.assumingMemoryBound(to: UInt8.self) else { return false }
    let oldStride = CVPixelBufferGetBytesPerRow(old), newStride = CVPixelBufferGetBytesPerRow(new)
    var darker = 0
    for y in Int(box.minY)..<Int(box.maxY) {
      for x in (Int(box.minX) + 2)..<(Int(box.maxX) - 2) {
        let index = 4 * x + 1
        if Int(before[y * oldStride + index]) - Int(after[y * newStride + index]) > 40 {
          darker += 1
        }
      }
    }
    return darker >= 3
  }
}
