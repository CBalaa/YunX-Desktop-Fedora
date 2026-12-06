package com.yunx.app.util

import com.yunx.app.platform.Platform
import java.util.concurrent.TimeUnit

/**
 * Linux 系统级深浅色：通过 XDG Portal Settings 读取 org.freedesktop.appearance / color-scheme。
 * 仅用于启动时同步（不在后台监听 SettingChanged）；失败/默认值时返回 null，由调用方保持原逻辑。
 */
object LinuxColorScheme {

    @Volatile
    private var watchProcess: Process? = null

    /** gdbus monitor 的 SettingChanged 输出：仅当 namespace/key 匹配时返回值（其余设置忽略） */
    internal fun parseSettingChanged(line: String): Boolean? {
        if (!line.contains("SettingChanged")) return null
        if (!line.contains("org.freedesktop.appearance")) return null
        if (!line.contains("color-scheme")) return null
        val value = Regex("uint32 ([0-2])").find(line)?.groupValues?.get(1)?.toIntOrNull() ?: return null
        return when (value) {
            0 -> false
            1 -> true
            else -> null
        }
    }

    /** 监听 Portal Settings.SettingChanged，系统主题切换时回调；返回是否成功启动 */
    fun startWatching(onChange: (Boolean?) -> Unit): Boolean {
        if (!Platform.isLinux || watchProcess != null) return false
        val proc = runCatching {
            ProcessBuilder(
                "gdbus", "monitor", "--session",
                "--dest", "org.freedesktop.portal.Desktop",
                "--object-path", "/org/freedesktop/portal/desktop"
            ).redirectErrorStream(true).start()
        }.getOrNull() ?: return false
        watchProcess = proc
        val reader = Thread({
            runCatching {
                proc.inputStream.bufferedReader().useLines { lines ->
                    for (line in lines) {
                        val dark = parseSettingChanged(line) ?: continue
                        onChange(dark)
                    }
                }
            }
        }, "yunx-portal-settings-watch")
        reader.isDaemon = true
        reader.start()
        return true
    }

    fun stopWatching() {
        runCatching { watchProcess?.destroy() }
        watchProcess = null
    }

    /** gdbus 文本形式的 color-scheme 值：0=浅色，1=深色，2=未设置（null） */
    internal fun parseColorScheme(gdbusOutput: String): Boolean? {
        val value = Regex("uint32 ([0-2])").find(gdbusOutput)?.groupValues?.get(1)?.toIntOrNull() ?: return null
        return when (value) {
            0 -> false
            1 -> true
            else -> null
        }
    }

    fun systemPrefersDark(): Boolean? {
        if (!Platform.isLinux) return null
        return runCatching {
            val process = ProcessBuilder(
                "gdbus", "call", "--session",
                "--dest", "org.freedesktop.portal.Desktop",
                "--object-path", "/org/freedesktop/portal/desktop",
                "--method", "org.freedesktop.portal.Settings.Read",
                "org.freedesktop.appearance", "color-scheme"
            ).redirectErrorStream(true).start()
            if (!process.waitFor(3, TimeUnit.SECONDS)) {
                process.destroyForcibly()
                return null
            }
            parseColorScheme(process.inputStream.bufferedReader().readText())
        }.getOrNull()
    }
}
