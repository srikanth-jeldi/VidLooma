package com.vidlooma.vidlooma

import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.effect.Brightness
import androidx.media3.effect.Contrast
import androidx.media3.effect.Presentation
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

@UnstableApi
class MainActivity : FlutterActivity() {
    private var export: Transformer? = null
    private var exporting = false
    private var temporaryOutput: File? = null
    private var premium: PremiumBridge? = null
    private var hub: HubBridge? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (hub?.handlePickerResult(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        premium?.handleIntent(intent)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        hub?.dispose()
        hub = null
        premium?.dispose()
        premium = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        premium = PremiumBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        hub = HubBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vidlooma/watch")
            .setMethodCallHandler { call, result ->
                val informationPage = when (call.method) {
                    "openPrivacy" -> WatchVideoActivity.PRIVACY_POLICY_URL to "the privacy policy"
                    "openSupport" -> WatchVideoActivity.SUPPORT_URL to "support"
                    else -> null
                }
                if (informationPage != null) {
                    val (url, label) = informationPage
                    val browser = Intent(Intent.ACTION_VIEW, Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE)
                    try {
                        startActivity(browser)
                        result.success(null)
                    } catch (_: ActivityNotFoundException) {
                        result.error("browser", "No browser could open $label.", null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val raw = call.argument<String>("uri")
                if (raw == null || !WatchVideoActivity.isWatchUrl(raw)) {
                    result.error("link", "Enter a valid VidLooma watch link.", null)
                    return@setMethodCallHandler
                }
                startActivity(Intent(this, WatchVideoActivity::class.java)
                    .putExtra(WatchVideoActivity.WATCH_URL, raw)
                    .putExtra(WatchVideoActivity.ALLOW_ADS, call.argument<Boolean>("allowAds") == true)
                    .putExtra(WatchVideoActivity.PREVIEW_ADS, call.argument<Boolean>("previewAds") == true))
                result.success(null)
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vidlooma/editor")
            .setMethodCallHandler { call, result ->
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.error("version", "Saving edited videos requires Android 10 or later.", null)
                    return@setMethodCallHandler
                }
                if (exporting) {
                    result.error("busy", "A video export is already running.", null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "trim" -> {
                        val source = localUri(call.argument<String>("uri"))
                        val start = call.argument<Number>("startMs")?.toLong()
                        val end = call.argument<Number>("endMs")?.toLong()
                        if (source == null || start == null || end == null || start < 0 || end <= start) {
                            result.error("range", "Select a valid video and trim range.", null)
                            return@setMethodCallHandler
                        }
                        val media = MediaItem.Builder().setUri(source).setClippingConfiguration(
                            MediaItem.ClippingConfiguration.Builder()
                                .setStartPositionMs(start).setEndPositionMs(end).build()
                        ).build()
                        runExport("Trim", result) { transformer, path ->
                            transformer.start(EditedMediaItem.Builder(media).build(), path)
                        }
                    }
                    "join" -> {
                        val sources = call.argument<List<String>>("uris").orEmpty().map(::localUri)
                        if (sources.size !in 2..30 || sources.any { it == null }) {
                            result.error("inputs", "Choose two to thirty local clips.", null)
                            return@setMethodCallHandler
                        }
                        val clips = sources.filterNotNull().map {
                            EditedMediaItem.Builder(MediaItem.fromUri(it))
                                .setFrameRate(30)
                                .setEffects(Effects(emptyList(), listOf(
                                    Presentation.createForWidthAndHeight(
                                        1920, 1080, Presentation.LAYOUT_SCALE_TO_FIT
                                    )
                                )))
                                .build()
                        }
                        runExport("Join", result) { transformer, path ->
                            val sequence = EditedMediaItemSequence.withAudioAndVideoFrom(clips)
                            transformer.start(Composition.Builder(sequence).build(), path)
                        }
                    }
                    "enhance" -> {
                        val source = localUri(call.argument<String>("uri"))
                        val effect = when (call.argument<String>("preset")) {
                            "low-light" -> Brightness(0.12f)
                            "contrast" -> Contrast(0.16f)
                            else -> null
                        }
                        if (source == null || effect == null) {
                            result.error("inputs", "Choose a video and enhancement preset.", null)
                            return@setMethodCallHandler
                        }
                        val clip = EditedMediaItem.Builder(MediaItem.fromUri(source))
                            .setEffects(Effects(emptyList(), listOf(effect)))
                            .build()
                        runExport("Enhance", result) { transformer, path -> transformer.start(clip, path) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun localUri(value: String?): Uri? =
        value?.let(Uri::parse)?.takeIf { it.scheme == "content" || it.scheme == "file" }

    private fun runExport(
        label: String,
        result: MethodChannel.Result,
        start: (Transformer, String) -> Unit
    ) {
        exporting = true
        var scratch: File? = null
        try {
            val output = File.createTempFile("vidlooma-edit-", ".mp4", cacheDir)
            scratch = output
            temporaryOutput = output
            val transformer = Transformer.Builder(this)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        export = null
                        temporaryOutput = null
                        Thread {
                            try {
                                val name = saveToGallery(output, label)
                                runOnUiThread {
                                    exporting = false
                                    result.success(name)
                                }
                            } catch (_: Exception) {
                                runOnUiThread {
                                    exporting = false
                                    result.error("save", "Could not save the edited video.", null)
                                }
                            } finally {
                                output.delete()
                            }
                        }.start()
                    }

                    override fun onError(
                        composition: Composition, exportResult: ExportResult, exception: ExportException
                    ) {
                        export = null
                        exporting = false
                        temporaryOutput = null
                        output.delete()
                        result.error("export", "This edit could not be exported on this device.", null)
                    }
                }).build()
            export = transformer
            start(transformer, output.absolutePath)
        } catch (_: Exception) {
            export = null
            exporting = false
            temporaryOutput = null
            scratch?.delete()
            result.error("export", "Could not start the video export.", null)
        }
    }

    private fun saveToGallery(file: File, label: String): String {
        val name = "VidLooma-" + label + "-" + System.currentTimeMillis() + ".mp4"
        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, name)
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/VidLooma")
            put(MediaStore.Video.Media.IS_PENDING, 1)
        }
        val target = contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("Cannot create gallery entry")
        try {
            val stream = contentResolver.openOutputStream(target)
                ?: throw IOException("Cannot write gallery entry")
            stream.use { output -> file.inputStream().use { it.copyTo(output) } }
            values.clear()
            values.put(MediaStore.Video.Media.IS_PENDING, 0)
            if (contentResolver.update(target, values, null, null) != 1) throw IOException("Cannot publish gallery entry")
            return name
        } catch (error: Exception) {
            contentResolver.delete(target, null, null)
            throw error
        }
    }

    override fun onDestroy() {
        export?.cancel()
        temporaryOutput?.delete()
        super.onDestroy()
    }
}
