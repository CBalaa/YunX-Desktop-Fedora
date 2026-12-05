package com.yunx.app.util

import com.yunx.app.AppContext
import com.yunx.app.platform.Platform
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Linux SNI（StatusNotifierItem）托盘：通过 python3-dbus helper 常驻 D-Bus 服务，
 * 向 org.kde.StatusNotifierWatcher 注册图标与 DBusMenu 菜单（显示主窗口 / 退出）。
 *
 * AWT 的 XEmbed 托盘在 Niri + Noctalia 下不可见；Noctalia bar 的 tray 组件是 SNI host，
 * 因此这里走标准 SNI。helper 不可用（无 python3-dbus/gi）时返回 false，由调用方保持无托盘降级。
 */
object SniTray {

    private const val TAG = "YunX-SniTray"
    private const val WATCHER = "org.kde.StatusNotifierWatcher"

    @Volatile
    var serviceName: String? = null
        private set

    private var process: Process? = null

    /** 环境变量 YUNX_SNI_TRAY=0/1 可强制；默认要求 SNI host + helper 依赖 */
    fun isSupported(): Boolean {
        if (!Platform.isLinux) return false
        val env = System.getenv("YUNX_SNI_TRAY")
        if (env == "0") return false
        if (env == "1") return true
        return watcherExists() && PortalFileChooser.isHelperUsable()
    }

    fun start(onShow: () -> Unit, onQuit: () -> Unit): Boolean {
        if (process != null) return true
        if (!isSupported()) {
            Log.i(TAG, "SNI 托盘不可用（无 SNI host 或缺少 python3-dbus/gi）")
            return false
        }
        val helper = helperScript()
        if (helper == null) {
            Log.w(TAG, "SNI helper 脚本缺失")
            return false
        }
        val icon = iconFile()
        val proc = runCatching {
            ProcessBuilder("python3", helper.absolutePath, icon?.absolutePath ?: "")
                .redirectErrorStream(true)
                .start()
        }.getOrNull() ?: return false
        process = proc
        val reader = Thread({
            runCatching {
                proc.inputStream.bufferedReader().useLines { lines ->
                    for (line in lines) {
                        val json = runCatching { JSONObject(line.trim()) }.getOrNull() ?: continue
                        when (json.optString("event")) {
                            "ready" -> {
                                serviceName = json.optString("service").takeIf { it.isNotBlank() }
                                Log.i(TAG, "SNI 已注册：" + serviceName)
                            }
                            "show" -> onShow()
                            "quit" -> onQuit()
                        }
                    }
                }
            }
        }, "yunx-sni-reader")
        reader.isDaemon = true
        reader.start()
        return true
    }

    fun stop() {
        runCatching { process?.destroy() }
        process = null
        serviceName = null
    }

    private fun helperScript(): File? {
        System.getenv("YUNX_SNI_TRAY_HELPER")?.let { path ->
            val file = File(path)
            if (file.isFile) return file
        }
        val cached = File(AppContext.cacheDir, "sni_tray.py")
        if (cached.isFile) return cached
        return runCatching {
            val stream = SniTray::class.java.getResourceAsStream("/sni_tray.py") ?: return null
            cached.parentFile?.mkdirs()
            stream.use { input -> cached.outputStream().use { input.copyTo(it) } }
            cached.setExecutable(true, false)
            cached
        }.getOrNull()?.takeIf { it.isFile }
    }

    /** 应用图标提取为文件，供 helper 生成 SNI IconPixmap */
    private fun iconFile(): File? {
        val cached = File(AppContext.cacheDir, "sni_icon.png")
        if (cached.isFile) return cached
        return runCatching {
            val stream = SniTray::class.java.getResourceAsStream("/icon.png") ?: return null
            cached.parentFile?.mkdirs()
            stream.use { input -> cached.outputStream().use { input.copyTo(it) } }
            cached
        }.getOrNull()?.takeIf { it.isFile }
    }

    private fun watcherExists(): Boolean = runCatching {
        val proc = ProcessBuilder(
            "gdbus", "call", "--session",
            "--dest", "org.freedesktop.DBus",
            "--object-path", "/org/freedesktop/DBus",
            "--method", "org.freedesktop.DBus.NameHasOwner", WATCHER
        ).redirectErrorStream(true).start()
        if (!proc.waitFor(2, TimeUnit.SECONDS)) {
            proc.destroyForcibly()
            return@runCatching false
        }
        proc.inputStream.bufferedReader().readText().contains("(true,")
    }.getOrDefault(false)
}
