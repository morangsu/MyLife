package io.github.mylife.my_life

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.view.WindowManager
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import java.io.ByteArrayOutputStream
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private var pendingSharedImage: String? = null
    private var channel: MethodChannel? = null
    private var pdfBoxReady: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShareIntent(intent, notifyDart = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent, notifyDart = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mylife/share")
        channel?.setMethodCallHandler { call, result ->
            if (call.method == "getInitialSharedImage") {
                result.success(pendingSharedImage)
                pendingSharedImage = null
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mylife/pdf_render").setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (path.isNullOrEmpty()) {
                result.error("bad_args", "missing path", null)
                return@setMethodCallHandler
            }
            try {
                val canonical = File(path).canonicalFile
                val appFlutter = File(filesDir.parentFile, "app_flutter").canonicalFile
                val allowed = canonical.path.startsWith(filesDir.canonicalPath + File.separator) ||
                    canonical.path.startsWith(cacheDir.canonicalPath + File.separator) ||
                    canonical.path.startsWith(appFlutter.path + File.separator)
                if (!allowed || !canonical.exists()) {
                    result.error("bad_args", "file not accessible", null)
                    return@setMethodCallHandler
                }
                if (call.method == "extractText") {
                    try {
                        val maxPages = (call.argument<Int>("maxPages") ?: 5).coerceIn(1, 20)
                        if (!pdfBoxReady) {
                            PDFBoxResourceLoader.init(applicationContext)
                            pdfBoxReady = true
                        }
                        val doc = PDDocument.load(canonical)
                        try {
                            val total = doc.numberOfPages
                            if (total <= 0) {
                                result.success("")
                                return@setMethodCallHandler
                            }
                            val stripper = PDFTextStripper()
                            stripper.startPage = 1
                            stripper.endPage = minOf(total, maxPages)
                            val text = stripper.getText(doc)?.trim() ?: ""
                            result.success(if (text.length > 20000) text.substring(0, 20000) else text)
                        } finally {
                            doc.close()
                        }
                    } catch (e: Exception) {
                        result.error("pdf_text_error", e.message, null)
                    }
                    return@setMethodCallHandler
                }
                val pfd = ParcelFileDescriptor.open(canonical, ParcelFileDescriptor.MODE_READ_ONLY)
                val renderer = PdfRenderer(pfd)
                try {
                    when (call.method) {
                        "pageCount" -> result.success(renderer.pageCount)
                        "renderPage" -> {
                            val count = renderer.pageCount
                            if (count <= 0) {
                                result.error("pdf_error", "empty pdf", null)
                                return@setMethodCallHandler
                            }
                            val pageIdx = (call.argument<Int>("page") ?: 0).coerceIn(0, count - 1)
                            val scale = (call.argument<Double>("scale") ?: 1.6).toFloat().coerceIn(0.5f, 4f)
                            val page = renderer.openPage(pageIdx)
                            try {
                                val w = maxOf(1, (page.width * scale).toInt().coerceAtMost(2400))
                                val h = maxOf(1, (page.height * scale).toInt().coerceAtMost(3200))
                                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                                bmp.eraseColor(Color.WHITE)
                                page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                val out = ByteArrayOutputStream()
                                bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
                                bmp.recycle()
                                result.success(out.toByteArray())
                            } finally {
                                page.close()
                            }
                        }
                        else -> result.notImplemented()
                    }
                } finally {
                    renderer.close()
                    pfd.close()
                }
            } catch (e: Exception) {
                result.error("pdf_error", e.message, null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mylife/security").setMethodCallHandler { call, result ->
            if (call.method != "setSecureFlag") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val enabled = call.argument<Boolean>("enabled") ?: false
            runOnUiThread {
                if (enabled) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
            }
            result.success(true)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mylife/file_open").setMethodCallHandler { call, result ->
            if (call.method != "openFile") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            val mime = call.argument<String>("mime") ?: "*/*"
            if (path.isNullOrEmpty()) {
                result.error("bad_args", "missing path", null)
                return@setMethodCallHandler
            }
            try {
                val file = File(path)
                if (!file.exists()) {
                    result.error("not_found", "file not found", null)
                    return@setMethodCallHandler
                }
                val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                val intent = Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, mime)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(Intent.createChooser(intent, "打开附件"))
                result.success(true)
            } catch (e: Exception) {
                result.error("open_failed", e.message, null)
            }
        }
    }

    private fun handleShareIntent(intent: Intent?, notifyDart: Boolean) {
        if (intent == null) return
        if (intent.action != Intent.ACTION_SEND) return
        val type = intent.type ?: return
        if (!type.startsWith("image/")) return
        @Suppress("DEPRECATION")
        val uri = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) ?: return
        val path = copySharedImageToCache(uri) ?: return
        if (notifyDart) {
            channel?.invokeMethod("onSharedImage", path)
        } else {
            pendingSharedImage = path
        }
    }

    private fun copySharedImageToCache(uri: Uri): String? {
        return try {
            val resolver = contentResolver
            val ext = when (resolver.getType(uri)) {
                "image/png" -> "png"
                "image/webp" -> "webp"
                else -> "jpg"
            }
            val dir = File(cacheDir, "shared_images").apply { mkdirs() }
            val out = File(dir, "shared_${System.currentTimeMillis()}.$ext")
            resolver.openInputStream(uri)?.use { input ->
                out.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            out.absolutePath
        } catch (e: Exception) {
            null
        }
    }
}
