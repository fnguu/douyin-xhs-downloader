package com.hivitool.xhsdy_tool

import android.content.ContentValues
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 把临时文件落到公共 Download 文件夹。
 * Android 10+ 走 MediaStore.Downloads（免权限，自动重名去冲突）；
 * Android 9 及以下直接写 /sdcard/Download 并扫描入库。
 */
class MainActivity : FlutterActivity() {
    private val channelName = "hivitool/download"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "save" -> {
                        val path = call.argument<String>("path")
                        val name = call.argument<String>("name")
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        val dir = call.argument<String>("dir") ?: ""
                        if (path.isNullOrEmpty() || name.isNullOrEmpty()) {
                            result.error("bad_args", "path/name required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(saveToDownload(File(path), name, mime, dir))
                        } catch (t: Throwable) {
                            result.error("save_failed", t.message ?: t.toString(), null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** 用户自定义的子目录（相对 Download），过滤非法片段，最多 3 层 */
    private fun safeSubDir(raw: String): String {
        return raw.split('/', '\\')
            .map { it.trim().replace(Regex("[\\\\/:*?\"<>|\\r\\n\\t]"), "_").trim('.', ' ') }
            .filter { it.isNotEmpty() && it != "." && it != ".." }
            .take(3)
            .joinToString("/")
    }

    private fun saveToDownload(src: File, name: String, mime: String, subDir: String): String {
        if (!src.exists() || src.length() <= 0L) {
            throw IllegalStateException("临时文件不存在或为空")
        }
        val sub = safeSubDir(subDir)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val relative = if (sub.isEmpty()) {
                Environment.DIRECTORY_DOWNLOADS
            } else {
                "${Environment.DIRECTORY_DOWNLOADS}/$sub"
            }
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, relative)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("无法创建 Download 文件")
            try {
                resolver.openOutputStream(uri)?.use { out ->
                    src.inputStream().use { it.copyTo(out) }
                } ?: throw IllegalStateException("无法写入 Download 文件")
                val done = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(uri, done, null, null)
            } catch (t: Throwable) {
                resolver.delete(uri, null, null)
                throw t
            }
            // MediaStore 重名时会自动改名，回读真实文件名
            var real = name
            resolver.query(uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)
                ?.use { c ->
                    if (c.moveToFirst()) {
                        val idx = c.getColumnIndex(MediaStore.Downloads.DISPLAY_NAME)
                        if (idx >= 0) real = c.getString(idx) ?: name
                    }
                }
            real
        } else {
            val dir = File(
                Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS
                ),
                sub
            )
            if (!dir.exists() && !dir.mkdirs()) {
                throw IllegalStateException("无法创建 Download 目录")
            }
            var target = File(dir, name)
            if (target.exists()) {
                val dot = name.lastIndexOf('.')
                val base = if (dot > 0) name.substring(0, dot) else name
                val ext = if (dot > 0) name.substring(dot) else ""
                var i = 1
                while (target.exists()) {
                    target = File(dir, "$base($i)$ext")
                    i++
                }
            }
            src.copyTo(target, overwrite = true)
            MediaScannerConnection.scanFile(
                applicationContext,
                arrayOf(target.absolutePath),
                arrayOf(mime),
                null
            )
            target.name
        }
    }
}
