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
 * 本地控制接口（plan §7.1）：在 `$XDG_RUNTIME_DIR/yunx-desktop-control.sock` 监听，
 * 供 `yunxctl`（/usr/bin/yunxctl，Phase 8 随 RPM 安装）与 Noctalia 插件使用。
 *
 * 协议：每次请求一行纯文本，响应一行（JSON 或 ok/error）。命令：
 * - `status` → JSON：pid/version/platform/window?（不含任何账号、Cookie、路径等敏感信息）
 * - `show`   → 把主窗口还原到前台（复用单实例的 WindowActivation）
 * - `quit`   → 正常退出应用（走 JVM shutdown hook：WAL 落盘 + JCEF 释放）
 *
 * 安全：只监听 Unix socket（文件权限由 XDG_RUNTIME_DIR 0700 保护），不开放 TCP；
 * 请求长度上限 256 字节；不记录请求内容到日志（避免把用户命令写进日志）。
 */
object ControlServer {

    private const val TAG = "YunX-Control"
    private const val MAX_REQUEST_BYTES = 256

    @Volatile
    private var server: ServerSocketChannel? = null

    @Volatile
    private var closed = false

    private var thread: Thread? = null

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
                Log.i(TAG, "控制接口已监听：${path}")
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
            val request = Charsets.UTF_8.decode(buf).toString().trim()
            val command = request.substringBefore(" ")
            when (command) {
                "status" -> statusJson()
                "show" -> {
                    WindowActivation.request()
                    "ok"
                }
                "quit" -> {
                    // 先让响应回写给调用方，再走正常退出流程（shutdown hook 会落盘并释放 JCEF）
                    Thread({
                        runCatching { Thread.sleep(150) }
                        Log.i(TAG, "收到 quit 命令，正常退出")
                        Runtime.getRuntime().exit(0)
                    }, "yunx-control-quit").apply { isDaemon = true }.start()
                    "ok"
                }
                "" -> "error: empty request"
                else -> "error: unknown command"
            }
        }.getOrElse { Log.w(TAG, "处理控制请求失败：${it.message}"); "error: internal" }
        runCatching {
            channel.write(ByteBuffer.wrap((response + "\n").toByteArray(Charsets.UTF_8)))
        }
    }

    /** 状态 JSON（不含账号/路径/下载文件名等敏感信息） */
    fun statusJson(): String = buildString {
        append("{\"running\":true")
        append(",\"pid\":").append(ProcessHandle.current().pid())
        append(",\"version\":\"").append(APP_VERSION).append("\"")
        append(",\"platform\":\"").append(Platform.current.id).append("\"")
        append("}")
    }
}
