package com.yunx.app.platform

import java.io.File

/**
 * XDG Base Directory 规范（Linux 移植版）。Windows 上不使用。
 *
 * 依据 plan §2.2 与 ADR-008/009：
 * - `XDG_DATA_HOME`（默认 `~/.local/share`）：应用数据、数据库、日志；
 * - `XDG_CACHE_HOME`（默认 `~/.cache`）：可丢弃的缓存（下载分片、JCEF 浏览器数据）；
 * - `XDG_CONFIG_HOME`（默认 `~/.config`）：偏好设置（java.util.prefs 落在这里）；
 * - `XDG_RUNTIME_DIR`：单实例锁与本地 socket（无则回退到数据目录下 run/）。
 *
 * 环境变量为空串按未设置处理（规范要求）；目录不存在时由调用方 mkdirs。
 */
object XdgDirs {

    private fun env(name: String): String? =
        System.getenv(name)?.trim()?.takeIf { it.isNotEmpty() }

    private fun home(): File = File(System.getProperty("user.home").orEmpty())

    val dataHome: File
        get() = env("XDG_DATA_HOME")?.let(::File) ?: File(home(), ".local/share")

    val configHome: File
        get() = env("XDG_CONFIG_HOME")?.let(::File) ?: File(home(), ".config")

    val cacheHome: File
        get() = env("XDG_CACHE_HOME")?.let(::File) ?: File(home(), ".cache")

    /** XDG_RUNTIME_DIR（登录会话级、权限 0700、重启即清空）；缺失时回退到数据目录下 run/ */
    val runtimeDir: File
        get() = env("XDG_RUNTIME_DIR")?.let(::File) ?: File(dataHome, "yunx-run")

    fun dataDir(app: String): File = File(dataHome, app)

    fun cacheDir(app: String): File = File(cacheHome, app)

    fun configDir(app: String): File = File(configHome, app)

    /**
     * 让 java.util.prefs 落到 `$XDG_CONFIG_HOME/yunx-desktop/prefs`（默认 `~/.config/yunx-desktop/prefs`）。
     *
     * ★ 必须在首次读写 Preferences 之前调用（AppContext 是 object，一旦初始化就会建 prefs 节点）。
     *   未设置该属性时 Linux JDK 会落到 `~/.java/.userPrefs`，不符合 XDG 规范。
     *   Windows 上偏好本来在注册表，保持不动。
     */
    fun applyPreferencesRoot() {
        if (!Platform.isLinux) return
        val root = File(configDir("yunx-desktop"), "prefs")
        root.mkdirs()
        System.setProperty("java.util.prefs.userRoot", root.absolutePath)
    }
}
