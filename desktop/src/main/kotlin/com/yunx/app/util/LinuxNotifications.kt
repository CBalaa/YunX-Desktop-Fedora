package com.yunx.app.util

import com.yunx.app.platform.Platform
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Linux 桌面通知（Freedesktop Notifications）：用 `notify-send` 发系统通知。
 *
 * 依据 plan §5.4 与桌面调研：Noctalia 自带 `org.freedesktop.Notifications` 守护进程，不要再起 mako/dunst；
 * 没有通知守护进程 / 没有会话总线时 `notify-send` 会失败——只记一次日志并降级，绝不阻塞下载与 UI。
 * 系统通知属于增强能力，不是核心链路依赖。
 */
object LinuxNotifications {

    private const val TAG = "YunX-Notify"

    private val notifySend: String? by lazy { which("notify-send") }

    @Volatile
    private var warned = false

    /** 是否具备发送条件（有 notify-send 且有会话总线） */
    fun isAvailable(): Boolean {
        if (!Platform.isLinux) return false
        if (notifySend == null) return false
        return System.getenv("DBUS_SESSION_BUS_ADDRESS")?.isNotBlank() == true
    }

    /** 发送一条系统通知；失败静默降级（只在首次失败时记一条 WARN） */
    fun notify(title: String, body: String, timeoutMs: Int = 5000) {
        if (!Platform.isLinux) return
        val exe = notifySend
        if (exe == null) {
            warnOnce("notify-send 不存在，跳过系统通知")
            return
        }
        runCatching {
            val proc = ProcessBuilder(
                exe,
                "--app-name=云析 YunX-Desktop",
                "--icon=applications-internet",
                "--expire-time=${timeoutMs.coerceAtLeast(1000)}",
                title,
                body
            ).redirectErrorStream(true).start()
            if (!proc.waitFor(5, TimeUnit.SECONDS)) proc.destroyForcibly()
            val text = proc.inputStream.readBytes().toString(Charsets.UTF_8).trim()
            if (proc.exitValue() != 0) warnOnce("系统通知发送失败（exit=${proc.exitValue()}）：$text")
        }.onFailure { warnOnce("系统通知发送异常：${it.message}") }
    }

    private fun warnOnce(message: String) {
        if (warned) return
        warned = true
        Log.w(TAG, message)
    }

    private fun which(name: String): String? {
        val path = System.getenv("PATH").orEmpty().split(File.pathSeparator)
        for (dir in path) {
            if (dir.isBlank()) continue
            val file = File(dir, name)
            if (file.isFile && file.canExecute()) return file.absolutePath
        }
        return null
    }
}
