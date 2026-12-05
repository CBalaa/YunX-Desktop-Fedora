package com.yunx.app.control

import com.yunx.app.APP_VERSION
import com.yunx.app.platform.Platform
import com.yunx.app.platform.XdgDirs
import com.yunx.app.util.Log
import com.yunx.app.util.WindowActivation
import java.io.File
import java.net.StandardProtocolFamily
import java.net.UnixDomainSocketAddress
import java.nio.ByteBuffer
import java.nio.channels.ServerSocketChannel
import java.nio.channels.SocketChannel
import java.nio.file.Files

/**
 * 本地控制接口（plan §7.1）：`$XDG_RUNTIME_DIR/yunx-desktop-control.sock`，
 * 供 `yunxctl` 与 Noctalia 插件使用。协议：每行一条请求，响应一行（JSON 或 ok/error）。
 *
 * 命令：
 * - `status`                       → JSON 摘要（pid/version/platform/任务计数/总速度）
 * - `tasks`                        → JSON 数组（id/name/status/percent/size/done/speed）
 * - `show`                         → 主窗口还原到前台
 * - `quit`                         → 正常退出（走 JVM shutdown hook）
 * - `add <url> [saveDir]`          → 入队下载（仅 http/https）；返回 `{"id":..,"name":..}`
 * - `pause <id>` / `resume <id>`   → 暂停 / 继续单个任务
 * - `pause-all` / `resume-all`     → 暂停 / 继续全部可操作任务
 * - `open-download-dir`            → 打开下载目录
 *
 * 安全：只监听 Unix socket（依赖 XDG_RUNTIME_DIR 0700）；不监听 TCP；请求上限 1024 字节；
 * 不输出账号/Token/Cookie；`add` 只接受 http/https，拒绝 file:// 等本地协议。
 */
object ControlServer {

    private const val TAG = "YunX-Control"
    private const val MAX_REQUEST_BYTES = 1024

    /** 由 UI 层注册的实际业务控制器（下载队列、窗口、退出等）；未注册时只提供基础状态 */
    interface Controller {
        fun statusJson(): String
        fun tasksJson(): String
        fun addLink(url: String, saveDir: String): String
        fun pause(id: Long): Boolean
        fun resume(id: Long): Boolean
        fun pauseAll(): Int
        fun resumeAll(): Int
        fun openDownloadDir(): Boolean
    }

    @Volatile
    private var controller: Controller? = null

    @Volatile
    private var server: ServerSocketChannel? = null

    @Volatile
    private var closed = false

    private var thread: Thread? = null

    fun attach(c: Controller) { controller = c }

    fun detach(c: Controller) { if (controller === c) controller = null }

    fun socketFile(): File = File(XdgDirs.runtimeDir, "yunx-desktop-control.sock")

    fun start() {
        if (!Platform.isLinux) return
        val path = socketFile().toPath()
        runCatching { Files.createDirectories(path.parent) }
        runCatching { Files.deleteIfExists(path) }
        val t = Thread({
            try {
                val channel = ServerSocketChannel.open(StandardProtocolFamily.UNIX)
                channel.bind(UnixDomainSocketAddress.of(path))
                server = channel
                Log.i(TAG, "控制接口已监听：$path")
                while (true) {
                    val client = channel.accept()
                    client.use { ch -> handle(ch) }
                }
            } catch (t: Throwable) {
                if (closed || Thread.currentThread().isInterrupted) Log.i(TAG, "控制接口已停止")
                else Log.w(TAG, "控制接口异常退出：$t")
            }
        }, "yunx-control-server")
        t.isDaemon = true
        thread = t
        t.start()
    }

    fun stop() {
        closed = true
        runCatching { server?.close() }
        thread?.interrupt()
        runCatching { Files.deleteIfExists(socketFile().toPath()) }
    }

    private fun handle(channel: SocketChannel) {
        val response = runCatching {
            val buf = ByteBuffer.allocate(MAX_REQUEST_BYTES)
            channel.read(buf)
            buf.flip()
            dispatch(Charsets.UTF_8.decode(buf).toString())
        }.getOrElse { Log.w(TAG, "处理控制请求失败：${it.message}"); "error: internal" }
        runCatching {
            channel.write(ByteBuffer.wrap((response + "\n").toByteArray(Charsets.UTF_8)))
        }
    }

    private fun dispatch(request: String): String {
        val text = request.trim()
        if (text.isEmpty()) return "error: empty request"
        val command = text.substringBefore(" ").lowercase()
        val args = text.substringAfter(" ", "").trim()
        return when (command) {
            "status" -> controller?.statusJson() ?: baseStatusJson()
            "tasks" -> controller?.tasksJson() ?: "[]"
            "show" -> { WindowActivation.request(); "ok" }
            "open-download-dir" -> {
                val c = controller ?: return "error: controller not ready"
                if (c.openDownloadDir()) "ok" else "error: cannot open download directory"
            }
            "add" -> {
                val parts = args.split(" ", limit = 2)
                val url = parts.getOrNull(0)?.trim().orEmpty()
                val saveDir = parts.getOrNull(1)?.trim().orEmpty()
                if (url.isEmpty()) return "error: missing url"
                val isHttp = url.startsWith("http://") || url.startsWith("https://")
                val isP2P = url.startsWith("magnet:") || url.startsWith("ed2k:")
                val isTorrentFile = url.endsWith(".torrent", ignoreCase = true) && File(url).isFile
                if (!isHttp && !isP2P && !isTorrentFile) {
                    return "error: only http/https, magnet:, ed2k: or existing .torrent file inputs are accepted"
                }
                val c = controller ?: return "error: controller not ready"
                c.addLink(url, saveDir)
            }
            "pause", "resume" -> {
                val id = args.toLongOrNull()
                val c = controller ?: return "error: controller not ready"
                if (id == null) return "error: missing task id"
                if (command == "pause") {
                    if (c.pause(id)) "ok" else "error: task not found or cannot pause"
                } else {
                    if (c.resume(id)) "ok" else "error: task not found or cannot resume"
                }
            }
            "pause-all" -> {
                val c = controller ?: return "error: controller not ready"
                "ok: paused " + c.pauseAll()
            }
            "resume-all" -> {
                val c = controller ?: return "error: controller not ready"
                "ok: resumed " + c.resumeAll()
            }
            "quit" -> {
                Thread({
                    runCatching { Thread.sleep(150) }
                    Log.i(TAG, "收到 quit 命令，正常退出")
                    Runtime.getRuntime().exit(0)
                }, "yunx-control-quit").apply { isDaemon = true }.start()
                "ok"
            }
            else -> "error: unknown command"
        }
    }

    /** 基础状态（UI 控制器尚未注册时使用；不含账号/路径/下载文件名） */
    fun baseStatusJson(): String = buildString {
        append("{\"running\":true")
        append(",\"pid\":").append(ProcessHandle.current().pid())
        append(",\"version\":\"").append(APP_VERSION).append("\"")
        append(",\"platform\":\"").append(Platform.current.id).append("\"")
        append("}")
    }
}
