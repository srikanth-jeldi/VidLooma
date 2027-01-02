package com.vidlooma.vidlooma

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.Process
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONObject
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// SharedPreferences is single-process. Keep the only reader/writer in the
// default app process and let the isolated :watch process read through Binder.
// Only the bounded public visit metadata travels in the other direction.
class ViewerSessionProvider : ContentProvider() {
    override fun onCreate() = true

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
        check(Binder.getCallingUid() == Process.myUid())
        return when (method) {
            READ -> session(requireNotNull(context))
            VISIT -> {
                requireNotNull(extras)
                visits.add(arg, extras.getString("url").orEmpty(), extras.getString("title").orEmpty(),
                    extras.getString("creator").orEmpty())
                Bundle.EMPTY
            }
            else -> throw IllegalArgumentException("Unsupported viewer operation")
        }
    }

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
        selectionArgs: Array<out String>?, sortOrder: String?): Cursor? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = 0
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0
    override fun getType(uri: Uri): String? = null

    companion object {
        private const val KEYSTORE = "AndroidKeyStore"
        private const val ALIAS = "vidlooma.viewer.v1"
        private const val TOKEN = "token"
        private const val READ = "readViewerSession"
        private const val VISIT = "recordVisit"
        private const val GENERATION = "generation"
        internal val visits = VisitQueue()
        private const val IV_LENGTH = 12
        private const val TAG_BITS = 128
        private const val TRANSFORM = "AES/GCM/NoPadding"
        internal val worker = Executors.newSingleThreadExecutor()

        internal fun uri(context: Context): Uri =
            Uri.parse("content://${context.packageName}.viewer-session")

        @Synchronized
        private fun session(context: Context) = Bundle().apply {
            putString(TOKEN, read(context))
            visits.remember(hubPreferences(context).getBoolean("remember", true))
            putString(GENERATION, visits.generation)
        }

        internal fun hubPreferences(context: Context) =
            context.getSharedPreferences("vidlooma_hub", Context.MODE_PRIVATE)

        @Synchronized
        internal fun writeLibrary(context: Context, json: String) {
            val enabled = JSONObject(json).optBoolean("remember", true)
            if (!enabled) visits.remember(false)
            check(hubPreferences(context).edit()
                .putBoolean("remember", enabled).putString("library", json).commit())
            visits.remember(enabled)
        }

        internal class WatchSession(val token: String?, val generation: String?)

        internal fun readFromWatch(context: Context): WatchSession {
            val result = checkNotNull(context.contentResolver.call(uri(context), READ, null, null))
            return WatchSession(result.getString(TOKEN), result.getString(GENERATION))
        }

        internal fun recordVisit(context: Context, generation: String, url: String, title: String, creator: String) {
            val metadata = Bundle().apply {
                putString("url", url)
                putString("title", title)
                putString("creator", creator)
            }
            worker.execute {
                // A stopped main process must not interrupt the video.
                runCatching { context.contentResolver.call(uri(context), VISIT, generation, metadata) }
            }
        }

        private fun preferences(context: Context) =
            context.getSharedPreferences("vidlooma_viewer", Context.MODE_PRIVATE)

        private fun key(): SecretKey? = KeyStore.getInstance(KEYSTORE).apply {
            load(null)
        }.getKey(ALIAS, null) as? SecretKey

        private fun newKey(): SecretKey {
            val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
            generator.init(KeyGenParameterSpec.Builder(
                ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build())
            return generator.generateKey()
        }

        @Synchronized
        internal fun read(context: Context): String? {
            val value = preferences(context).getString(TOKEN, null) ?: return null
            val token = try {
                val bytes = Base64.decode(value, Base64.NO_WRAP)
                val key = key()
                if (key == null || bytes.size != IV_LENGTH + 64 + TAG_BITS / 8) null
                else {
                    val cipher = Cipher.getInstance(TRANSFORM)
                    cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_BITS, bytes, 0, IV_LENGTH))
                    String(cipher.doFinal(bytes, IV_LENGTH, bytes.size - IV_LENGTH), Charsets.US_ASCII)
                        .takeIf(viewerTokenPattern::matches)
                }
            } catch (_: AEADBadTagException) {
                null
            } catch (_: KeyPermanentlyInvalidatedException) {
                null
            } catch (_: IllegalArgumentException) {
                null
            }
            if (token == null) save(context, null)
            return token
        }

        @Synchronized
        internal fun save(context: Context, token: String?) {
            val prefs = preferences(context)
            if (token == null) {
                // Delete the key too, so an old ciphertext cannot revive a session.
                val changed = prefs.contains(TOKEN)
                val committed = prefs.edit().remove(TOKEN).commit()
                visits.clear()
                if (changed) context.contentResolver.notifyChange(uri(context), null, 0)
                KeyStore.getInstance(KEYSTORE).apply { load(null) }.deleteEntry(ALIAS)
                check(committed)
                return
            }
            require(viewerTokenPattern.matches(token))
            val cipher = Cipher.getInstance(TRANSFORM)
            cipher.init(Cipher.ENCRYPT_MODE, key() ?: newKey())
            check(cipher.iv.size == IV_LENGTH)
            val payload = cipher.iv + cipher.doFinal(token.toByteArray(Charsets.US_ASCII))
            val envelope = Base64.encodeToString(payload, Base64.NO_WRAP)
            if (!prefs.edit().putString(TOKEN, envelope).commit()) {
                save(context, null)
                error("Session could not be saved.")
            }
            visits.clear()
            context.contentResolver.notifyChange(uri(context), null, 0)
        }
    }
}
