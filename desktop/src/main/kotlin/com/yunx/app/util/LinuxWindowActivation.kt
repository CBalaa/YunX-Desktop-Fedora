package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.json.JSONArray
import java.util.concurrent.TimeUnit

/**
 * Linux Wayland 唤醒主窗口：通过合成器 IPC 聚焦窗口。
 *
 * Niri：niri msg --json windows → 匹配 app_id=com-yunx-app-MainKt（或标题含 YunX）→ niri msg action focus-window --id。
 * 其他合成器暂不实现（X11/Windows 由 AWT toFront 处理）。返回 true 表示已成功下发聚焦命令。
 */
object LinuxWindowActivation {

    private const val TAG = "YunX-Activate"

    fun focusMainWindow(): Boolean {
        if (!Platform.isLinux) return false
        if (System.getenv("NIRI_SOCKET").isNullOrBlank()) {
            Log.w(TAG, "NIRI_SOCKET 未设置，跳过 niri 聚焦")
            return false
        }
        return runCatching { focusViaNiri() }.getOrDefault(false)
    }

    private fun focusViaNiri(): Boolean {
        val windows = runCommand(listOf("niri", "msg", "--json", "windows"), 3000)
        if (windows == null) {
            Log.w(TAG, "niri msg windows 执行失败")
            return false
        }
        val array = JSONArray(windows)
        var windowId: Long? = null
        for (i in 0 until array.length()) {
            val window = array.optJSONObject(i) ?: continue
            val appId = window.optString("app_id")
            val title = window.optString("title")
            if (appId.contains("yunx", ignoreCase = true) || title.contains("YunX") || title.contains("云析")) {
                windowId = window.optLong("id")
                break
            }
        }
        val id = windowId ?: run {
            Log.w(TAG, "未在 niri 窗口列表中找到应用窗口：" + windows.take(400))
            return false
        }
        val output = runCommand(listOf("niri", "msg", "action", "focus-window", "--id", id.toString()), 3000)
        if (output == null) {
            Log.w(TAG, "niri focus-window 执行失败")
            return false
        }
        Log.i(TAG, "niri focus-window id=" + id + " ok")
        return true
    }

    private fun runCommand(args: List<String>, timeoutMs: Long): String? = runCatching {
        val process = ProcessBuilder(args).redirectErrorStream(true).start()
        if (!process.waitFor(timeoutMs, TimeUnit.MILLISECONDS)) {
            process.destroyForcibly()
            return@runCatching null
        }
        val text = process.inputStream.bufferedReader().readText().trim()
        if (process.exitValue() != 0) {
            Log.w(TAG, "命令失败（exit=" + process.exitValue() + "）：" + args.joinToString(" ") + " -> " + text.take(200))
            return@runCatching null
        }
        text
    }.getOrNull()
}
