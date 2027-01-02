package com.vidlooma.vidlooma

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

internal class HubBridge(private val host: Activity, messenger: BinaryMessenger) {
    private val app = host.applicationContext
    private val channel = MethodChannel(messenger, "vidlooma/hub").apply { setMethodCallHandler(::handle) }
    private val prefs by lazy { ViewerSessionProvider.hubPreferences(app) }
    private var picker: MethodChannel.Result? = null
    private var disposed = false

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        picker?.success(null)
        picker = null
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val argument = call.arguments as? String
        when (call.method) {
            "networkStatus" -> background(result) { networkStatus(app) }
            "networkSettings" -> launch(result, *networkSettings())
            "accountDeletion" -> launch(result, browser(WatchVideoActivity.ACCOUNT_DELETION_URL))
            "shareApp" -> launch(result, Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, "https://vidlooma.onrender.com/")
            }, "Share VidLooma"))
            "rateApp" -> launch(result,
                Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=${app.packageName}"))
                    .setPackage("com.android.vending"),
                browser("https://play.google.com/store/apps/details?id=${app.packageName}"),
            )
            "takeVisits" -> result.success(ViewerSessionProvider.visits.take())
            "clearVisits" -> {
                ViewerSessionProvider.visits.clear()
                result.success(null)
            }
            "readLibrary" -> background(result) { prefs.getString("library", null) }
            "writeLibrary" -> background(result) {
                require(argument != null && argument.toByteArray().size <= 512 * 1024)
                ViewerSessionProvider.writeLibrary(app, argument)
                null
            }
            "pickDownload" -> pickDownload(result)
            "canReadDownload" -> background(result) {
                runCatching {
                    val uri = documentUri(argument)
                    app.contentResolver.openFileDescriptor(uri, "r")?.use { true } == true
                }.getOrDefault(false)
            }
            "forgetDownload" -> background(result) {
                val grants = prefs.getStringSet(GRANTS, emptySet()).orEmpty()
                if (argument != null && argument in grants) {
                    val uri = Uri.parse(argument)
                    if (hasPersistedRead(uri)) {
                        app.contentResolver.releasePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    check(prefs.edit().putStringSet(GRANTS, grants - argument).commit())
                }
                null
            }
            else -> result.notImplemented()
        }
    }

    private fun launch(result: MethodChannel.Result, vararg intents: Intent) {
        if (host.tryOpen(*intents)) result.success(null)
        else result.error("unavailable", "This device can't open that option.", null)
    }

    private fun background(result: MethodChannel.Result, operation: () -> Any?) {
        worker.execute {
            val response = runCatching(operation)
            host.runOnUiThread {
                if (disposed) return@runOnUiThread
                if (response.isSuccess) result.success(response.getOrNull())
                else result.error("library", "Couldn't access your library. Please try again.", null)
            }
        }
    }

    private fun pickDownload(result: MethodChannel.Result) {
        if (picker != null) {
            result.error("busy", "The file picker is already open.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "video/*"
            putExtra(Intent.EXTRA_LOCAL_ONLY, true)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                putExtra(DocumentsContract.EXTRA_INITIAL_URI, DocumentsContract.buildDocumentUri(
                    "com.android.externalstorage.documents", "primary:${Environment.DIRECTORY_DOWNLOADS}",
                ))
            }
        }
        picker = result
        try {
            host.startActivityForResult(intent, PICK_VIDEO)
        } catch (_: RuntimeException) {
            picker = null
            result.error("picker", "The Android file picker is unavailable.", null)
        }
    }

    fun handlePickerResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK_VIDEO) return false
        val result = picker ?: return false
        picker = null
        val raw = data?.dataString
        if (resultCode != Activity.RESULT_OK || raw == null) {
            result.success(null)
            return true
        }
        background(result) {
            val uri = documentUri(raw)
            val resolver = app.contentResolver
            require(resolver.getType(uri)?.startsWith("video/") == true)
            val label = OpenableColumns.DISPLAY_NAME
            val name = resolver.query(uri, arrayOf(label), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(cursor.getColumnIndexOrThrow(label)) else null
            }
            mapOf(
                "uri" to raw,
                "name" to displayLabel(name.orEmpty(), 200).ifBlank { "Video" },
                "persisted" to persistRead(uri, data.flags),
            )
        }
        return true
    }

    private fun documentUri(raw: String?): Uri {
        require(raw != null && raw.length <= 2048)
        val uri = Uri.parse(raw)
        require(uri.scheme == "content" && !uri.authority.isNullOrBlank() && DocumentsContract.isDocumentUri(app, uri))
        return uri
    }

    private fun hasPersistedRead(uri: Uri) = app.contentResolver.persistedUriPermissions.any {
        it.uri == uri && it.isReadPermission
    }

    // Never take write access or release grants owned by another feature.
    private fun persistRead(uri: Uri, flags: Int): Boolean {
        if (hasPersistedRead(uri)) return true
        val read = Intent.FLAG_GRANT_READ_URI_PERMISSION
        if (flags and read == 0 || flags and Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION == 0) return false
        val grants = prefs.getStringSet(GRANTS, emptySet()).orEmpty()
        return try {
            app.contentResolver.takePersistableUriPermission(uri, read)
            if (!prefs.edit().putStringSet(GRANTS, grants + uri.toString()).commit()) {
                app.contentResolver.releasePersistableUriPermission(uri, read)
                false
            } else true
        } catch (_: SecurityException) {
            false // A temporary read grant still works for the current selection.
        }
    }

    private companion object {
        const val PICK_VIDEO = 0x564C
        const val GRANTS = "persistedReads"
        val worker = Executors.newSingleThreadExecutor()
    }
}
