package cn.ntars.ai

import android.app.Activity
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlin.concurrent.thread

/** Only the documents selected in the system picker are visible to the app. */
internal class OndraDocuments(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private data class Request(
        val result: MethodChannel.Result,
        val images: Boolean,
        val archive: Boolean,
        val limit: Int,
        val source: File?,
    )

    private var pending: Request? = null
    private val cache = File(activity.cacheDir, "ondra-picked")

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "pick" && call.method != "save") {
            result.notImplemented()
            return
        }
        if (pending != null) {
            result.error("busy", "请先完成当前的文件选择", null)
            return
        }
        val images = call.argument<Boolean>("images") == true
        val archive = !images && call.argument<Boolean>("archive") == true
        val limit = if (images) (call.argument<Int>("limit") ?: 1).coerceIn(1, 5) else 1
        val source = if (call.method == "save") File(call.argument<String>("path") ?: "") else null
        if (source != null && (!source.isFile ||
                !source.canonicalFile.startsWith(activity.cacheDir.canonicalFile))) {
            result.error("source", "没有可保存的文件", null)
            return
        }
        val intent = if (source != null) {
            Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                type = when (source.extension.lowercase()) {
                    "zip" -> "application/zip"
                    "json" -> "application/json"
                    "md" -> "text/markdown"
                    else -> "application/octet-stream"
                }
                putExtra(Intent.EXTRA_TITLE, source.name)
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                type = if (images) "image/*" else "*/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, limit > 1)
                if (images) putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(
                    "image/jpeg", "image/png", "image/webp", "image/gif",
                ))
            }
        }
        intent.addCategory(Intent.CATEGORY_OPENABLE)
        val request = Request(result, images, archive, limit, source)
        pending = request
        if (source != null && archive) {
            // Validate before CREATE_DOCUMENT can create or truncate anything at the destination.
            thread(name = "ondra-archive-check") {
                val error = try {
                    OndraArchive.check(source)
                    null
                } catch (e: IllegalArgumentException) {
                    e.message ?: "压缩包不符合导入要求"
                } catch (_: Exception) {
                    "无法校验导出文件，请检查可用空间"
                }
                activity.runOnUiThread {
                    if (pending !== request) return@runOnUiThread
                    if (error == null) {
                        openPicker(intent, result)
                    } else {
                        pending = null
                        result.error("archive", "未保存：$error", null)
                    }
                }
            }
        } else {
            openPicker(intent, result)
        }
    }

    private fun openPicker(intent: Intent, result: MethodChannel.Result) {
        try {
            activity.startActivityForResult(intent, REQUEST)
        } catch (_: Exception) {
            pending = null
            result.error("picker", "无法打开系统文件选择器", null)
        }
    }

    fun finish(resultCode: Int, data: Intent?) {
        val request = pending ?: return
        pending = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            request.result.success(null)
            return
        }
        val uris = linkedSetOf<Uri>()
        data.data?.let { uris.add(it) }
        data.clipData?.let { clip ->
            for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { uris.add(it) }
        }
        if (uris.isEmpty() || uris.any { it.scheme != "content" }) {
            request.result.error("uri", "文件来源无效，请重新选择", null)
            return
        }
        if (uris.size > request.limit) {
            request.result.error("count", "还可以选择 " + request.limit + " 个文件", null)
            return
        }
        // A document provider may download from the cloud. Never block the UI thread.
        thread(name = "ondra-documents") {
            try {
                val value: Any = if (request.source != null) {
                    val output = activity.contentResolver.openOutputStream(uris.single(), "wt")
                        ?: throw IOException()
                    output.use { out -> request.source.inputStream().use { it.copyTo(out) } }
                    true
                } else {
                    stage(uris, request.images, request.archive)
                }
                activity.runOnUiThread { request.result.success(value) }
            } catch (e: Exception) {
                val message = if (e is IllegalArgumentException) e.message else "无法读写文件，请检查文件和可用空间"
                activity.runOnUiThread { request.result.error("file", message, null) }
            }
        }
    }

    private fun stage(uris: Set<Uri>, images: Boolean, archive: Boolean): List<String> {
        val resolver = activity.contentResolver
        val dir = File(cache, UUID.randomUUID().toString())
        if (!dir.mkdirs()) throw IOException()
        val maxMb = if (images) 16 else if (archive) OndraArchive.MAX_MB else 32
        var remaining = maxMb * 1024 * 1024
        try {
            return uris.mapIndexed { index, uri ->
                val original = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { if (it.moveToFirst()) it.getString(0) else null }
                // Never let a provider supply a path. Duplicate names get distinct folders.
                val name = original.orEmpty().substringAfterLast('/').substringAfterLast('\\')
                    .filter { !it.isISOControl() }.trim().takeLast(80)
                val folder = File(dir, index.toString())
                if (!folder.mkdir()) throw IOException()
                val target = File(folder, name.takeUnless { it.isBlank() || it == "." || it == ".." } ?: "file")
                val stream = resolver.openInputStream(uri) ?: throw IOException()
                stream.use { input ->
                    target.outputStream().use { output ->
                        val buffer = ByteArray(65536)
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            remaining -= count
                            require(remaining >= 0) {
                                if (images) "本次附件总计不能超过 16 MB" else "文件不能超过 $maxMb MB"
                            }
                            output.write(buffer, 0, count)
                        }
                    }
                }
                require(target.length() > 0) { "不能使用空文件" }
                if (archive) {
                    require(target.extension.equals("zip", ignoreCase = true)) { "请选择 ZIP 文件" }
                    val contents = File(dir, "contents")
                    OndraArchive.check(target, contents)
                    target.delete()
                    return@mapIndexed contents.path
                }
                if (!images) return@mapIndexed target.path
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(target.path, bounds)
                val extension = when (bounds.outMimeType) {
                    "image/png" -> "png"
                    "image/jpeg" -> "jpg"
                    "image/webp" -> "webp"
                    "image/gif" -> "gif"
                    else -> throw IllegalArgumentException("请选择 PNG、JPEG、WebP 或 GIF 文件")
                }
                val normalized = File(folder, target.nameWithoutExtension + "." + extension)
                if (normalized != target && !target.renameTo(normalized)) throw IOException()
                normalized.path
            }
        } catch (e: Exception) {
            dir.deleteRecursively()
            throw e
        }
    }

    // Attachments may still belong to queued or failed drafts until the next launch.
    fun pruneExpired() {
        val expiry = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        thread(name = "ondra-prune-picked") {
            cache.listFiles()?.filter { it.lastModified() < expiry }?.forEach { it.deleteRecursively() }
        }
    }

    companion object {
        const val REQUEST = 4003
    }
}
