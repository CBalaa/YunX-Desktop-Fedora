package com.yunx.app.util

import com.yunx.app.platform.Platform
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * XDG Desktop Portal 文件选择器（Linux）。
 *
 * 通过 gdbus CLI 调 org.freedesktop.portal.FileChooser.Open/SaveFile，
 * 监听 org.freedesktop.portal.Request.Response 信号并解析 uris。
 * Portal 不可用/协议失败时返回 null，由调用方回退 Swing/AWT 选择器。
 */
object PortalFileChooser {

    private const val TAG = "YunX-Portal"
    private const val PORTAL_NAME = "org.freedesktop.portal.Desktop"
    private const val PORTAL_PATH = "/org/freedesktop/portal/desktop"

    /** uris 为空且 cancelled=true 表示用户取消；null 表示 Portal 不可用/协议失败 */
    data class Outcome(val uris: List<String>, val cancelled: Boolean)

    /** file:// URI → 本地路径（URI 解码）；非法返回 null */
    fun uriToPath(uri: String): String? = runCatching { java.net.URI(uri).path }.getOrNull()

    fun isAvailable(): Boolean {
        if (!Platform.isLinux) return false
        val output = runGdbus(
            listOf(
                "call", "--session",
                "--dest", "org.freedesktop.DBus",
                "--object-path", "/org/freedesktop/DBus",
                "--method", "org.freedesktop.DBus.NameHasOwner", PORTAL_NAME
            ),
            timeoutMs = 2000
        ) ?: return false
        return output.contains("(true,")
    }

    /**
     * 打开文件/目录选择器；saveAs 非空时走 SaveFile。
     * @param filters 显示名 to 通配符（如 "备份文件" to "*.zip"）
     */
    fun choose(
        title: String,
        filters: List<Pair<String, String>> = emptyList(),
        multiple: Boolean = false,
        directory: Boolean = false,
        saveAs: String? = null,
        currentFolder: File? = null,
        timeoutMs: Long = 300000
    ): Outcome? {
        if (!Platform.isLinux) return null
        if (!isAvailable()) return null
        if (!ensureFileChooserReady()) return null
        val token = "yunx" + System.nanoTime()
        val method = if (saveAs != null) "SaveFile" else "OpenFile"
        val options = buildOptions(token, filters, multiple, directory, saveAs, currentFolder)
        val callOutput = runGdbus(
            listOf(
                "call", "--session",
                "--dest", PORTAL_NAME,
                "--object-path", PORTAL_PATH,
                "--method", "org.freedesktop.portal.FileChooser." + method,
                "", title, options
            ),
            timeoutMs = 10000
        ) ?: return null
        val marked = "(objectpath "
        if (!callOutput.contains(marked)) return null
        val requestPath = callOutput.substringAfter(marked).substringBefore(",").trim().trim('\'')
        if (requestPath.isBlank()) return null
        return monitorResponse(requestPath, timeoutMs)
    }

    /**
     * 等待 portal frontend 导出 FileChooser 接口（启动瞬间 NameHasOwner 已 true，但接口注册稍晚）。
     * 最多等待 timeoutMs，超时视为不可用。
     */
    private fun ensureFileChooserReady(timeoutMs: Long = 5000): Boolean {
        val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
        while (System.nanoTime() < deadline) {
            val introspect = runGdbus(
                listOf("introspect", "--session", "--dest", PORTAL_NAME, "--object-path", PORTAL_PATH),
                timeoutMs = 1500
            )
            if (introspect != null && introspect.contains("interface org.freedesktop.portal.FileChooser")) {
                return true
            }
            Thread.sleep(200)
        }
        return false
    }

    private fun buildOptions(
        token: String,
        filters: List<Pair<String, String>>,
        multiple: Boolean,
        directory: Boolean,
        saveAs: String?,
        currentFolder: File?
    ): String {
        val parts = mutableListOf<String>()
        parts += quoteKey("handle_token", tagged(token))
        if (saveAs != null) {
            parts += quoteKey("current_name", tagged(escapeVariant(saveAs)))
        } else {
            parts += quoteKey("multiple", "<" + multiple.toString() + ">")
            parts += quoteKey("directory", "<" + directory.toString() + ">")
        }
        if (filters.isNotEmpty()) {
            // FileChooser v3 规范：filters = a(sa(us))（名称, [(uint32 类型 0=文件/1=目录, 通配符)])
            val filterList = filters.joinToString(", ") { (name, pattern) ->
                "('" + escapeVariant(name) + "', [(uint32 0, '" + escapeVariant(pattern) + "')])"
            }
            parts += quoteKey("filters", "<[" + filterList + "]>")
        }
        return "{" + parts.joinToString(", ") + "}"
    }

    private fun quoteKey(key: String, value: String): String = "'" + key + "': " + value

    private fun tagged(value: String): String = "<'" + value + "'>"

    private fun escapeVariant(value: String): String = value.replace("\\", "\\\\").replace("'", "\\'")

    private fun monitorResponse(requestPath: String, timeoutMs: Long): Outcome? {
        val process = runCatching {
            ProcessBuilder(
                "gdbus", "monitor", "--session",
                "--dest", PORTAL_NAME,
                "--object-path", requestPath
            ).redirectErrorStream(true).start()
        }.getOrNull() ?: return null
        try {
            var responseLine: String? = null
            val readerThread = Thread({
                runCatching {
                    process.inputStream.bufferedReader().useLines { lines ->
                        for (line in lines) {
                            if (line.contains("Response") && responseLine == null) {
                                responseLine = line
                                break
                            }
                        }
                    }
                }
            }, "yunx-portal-monitor")
            readerThread.isDaemon = true
            readerThread.start()
            val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
            while (System.nanoTime() < deadline) {
                val line = responseLine
                if (line != null) {
                    if (line.contains("Response (1,")) return Outcome(emptyList(), cancelled = true)
                    val uris = line.split("'").filter { it.startsWith("file://") }
                    return Outcome(uris, cancelled = uris.isEmpty())
                }
                Thread.sleep(100)
            }
            return null
        } finally {
            process.destroyForcibly()
        }
    }

    private fun runGdbus(args: List<String>, timeoutMs: Long): String? = runCatching {
        val process = ProcessBuilder(listOf("gdbus") + args).redirectErrorStream(true).start()
        if (!process.waitFor(timeoutMs, TimeUnit.MILLISECONDS)) {
            process.destroyForcibly()
            return@runCatching null
        }
        process.inputStream.bufferedReader().readText()
    }.getOrNull()
}
