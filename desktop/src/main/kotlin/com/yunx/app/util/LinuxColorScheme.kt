package com.yunx.app.util

import com.yunx.app.platform.Platform
import java.util.concurrent.TimeUnit

/**
 * Linux 系统级深浅色：通过 XDG Portal Settings 读取 org.freedesktop.appearance / color-scheme。
 * 仅用于启动时同步（不在后台监听 SettingChanged）；失败/默认值时返回 null，由调用方保持原逻辑。
 */
object LinuxColorScheme {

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
