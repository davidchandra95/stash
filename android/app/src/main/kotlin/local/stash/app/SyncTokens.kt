package local.stash.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import android.util.Base64
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import local.stash.storage.TokenStore

/**
 * Keeps the sync API key encrypted with a key that never leaves the phone. The names and the file format are
 * those of the current app's `StashPlatformPlugin.kt`, so that this one can read a previously saved device token after an update.
 */
class SyncTokens(private val context: Context) : TokenStore {
    override fun save(device: String, token: String) {
        require(format.matches(token)) { "Invalid sync API key" }
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.ENCRYPT_MODE, key(device) ?: newKey(device))
        cipher.updateAAD(alias(device).toByteArray())
        val bytes = cipher.doFinal(token.toByteArray())
        val target = file(device)
        val stream = target.startWrite()
        try {
            stream.write("${cipher.iv.encoded()}:${bytes.encoded()}".toByteArray())
            target.finishWrite(stream)
        } catch (error: Exception) {
            target.failWrite(stream)
            throw error
        }
    }
    override fun load(device: String): String {
        val pieces = file(device).readFully().decodeToString().split(":")
        require(pieces.size == 2) { "Damaged API key file" }
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.DECRYPT_MODE, checkNotNull(key(device)) { "Missing encryption key" }, GCMParameterSpec(128, pieces[0].decoded()))
        cipher.updateAAD(alias(device).toByteArray())
        return cipher.doFinal(pieces[1].decoded()).decodeToString().also { require(format.matches(it)) { "Invalid sync API key" } }
    }

    private fun alias(device: String): String {
        require(Regex("[a-zA-Z0-9_-]{1,128}").matches(device)) { "Not a device ID" }
        return "stash.sync.$device"
    }
    private fun file(device: String) = AtomicFile(File(context.noBackupFilesDir, "${alias(device)}.enc"))
    private fun key(device: String): SecretKey? =
        KeyStore.getInstance(KEYS).apply { load(null) }.getKey(alias(device), null) as SecretKey?
    private fun newKey(device: String): SecretKey = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYS).apply {
        init(
            KeyGenParameterSpec.Builder(alias(device), KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build(),
        )
    }.generateKey()

    private companion object {
        const val KEYS = "AndroidKeyStore"
        const val CIPHER = "AES/GCM/NoPadding"
        val format = Regex("[a-fA-F0-9]{64}")
        fun ByteArray.encoded(): String = Base64.encodeToString(this, Base64.NO_WRAP)
        fun String.decoded(): ByteArray = Base64.decode(this, Base64.NO_WRAP)
    }
}
