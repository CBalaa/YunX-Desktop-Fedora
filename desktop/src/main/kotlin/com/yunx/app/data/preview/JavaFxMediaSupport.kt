package com.yunx.app.data.preview

import com.yunx.app.platform.Platform
import com.yunx.app.util.Log
import java.io.File

/**
 * Linux 上 JavaFX 媒体能力探测。
 *
 * 背景：`javafx-media:17.0.13:linux` 内的 `libavplugin-ffmpeg-{56..59}.so` 动态依赖系统 FFmpeg 4.x
 * 的 soname（`libavcodec.so.58` 等）。Fedora 45 系统 ffmpeg 是 9.x（soname 更高），因此默认安装下
 * JavaFX `MediaView` 无法工作，属于 plan §4.4 的已知降级项。
 *
 * 探测方式：扫描常见库目录里是否存在 `libavcodec.so.58` / `libavformat.so.58`（不启动 JVM 媒体栈，
 * 避免探测本身触发 UnsatisfiedLinkError）。结果缓存；Windows 恒为 true（Windows 版自带编解码库）。
 */
object JavaFxMediaSupport {

    private const val TAG = "YunX-JavaFxMedia"

    private val libDirs = listOf(
        "/usr/lib64", "/usr/lib", "/lib64", "/lib",
        "/usr/local/lib64", "/usr/local/lib"
    )

    @Volatile
    private var cached: Boolean? = null

    fun isAvailable(): Boolean {
        cached?.let { return it }
        val value = probe()
        cached = value
        return value
    }

    private fun probe(): Boolean {
        if (Platform.isWindows) return true
        val hasCodec = hasSoname("libavcodec.so.58")
        val hasFormat = hasSoname("libavformat.so.58")
        val available = hasCodec && hasFormat
        if (available) {
            Log.i(TAG, "检测到 FFmpeg 4.x 兼容库，JavaFX 媒体预览可用")
        } else {
            Log.w(
                TAG,
                "未检测到 FFmpeg 4.x 兼容库（libavcodec.so.58/libavformat.so.58），内置 JavaFX 媒体不可用；" +
                    "默认会自动回退到系统 ffplay"
            )
        }
        return available
    }

    private fun hasSoname(prefix: String): Boolean = libDirs.any { dir ->
        val files = File(dir).listFiles() ?: return@any false
        files.any { it.name == prefix || it.name.startsWith("$prefix.") }
    }
}
