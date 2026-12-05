package com.yunx.app.platform

/**
 * 运行所在操作系统。
 *
 * Linux 移植版只支持 Windows 与 Linux 两类宿主；其余平台显式判定为不支持，
 * 不做"看起来能用"的静默降级（见 docs/porting/DECISIONS.md ADR-002）。
 */
enum class OperatingSystem(val id: String) {
    WINDOWS("windows"),
    LINUX("linux"),
    OTHER("other"),
}

/** CPU 架构。首版 Linux 目标只有 x86_64。 */
enum class Architecture(val id: String) {
    X86_64("x86_64"),
    AARCH64("aarch64"),
    OTHER("other"),
}

/**
 * 原生平台标识：构建脚本、日志、诊断包、原生工件命名统一用 [id]，必须保持稳定。
 *
 * - [WINDOWS_X86_64]：上游原平台，Windows 构建与行为完全保持原样。
 * - [LINUX_X86_64]：Linux 移植目标（Fedora x86_64 / Wayland + XWayland）。
 * - [UNSUPPORTED]：其余平台，构建期直接失败（desktop/build.gradle.kts 的 require），
 *   运行期若出现则说明有人绕过构建校验，只允许以"能力全不可用"的方式启动。
 */
enum class NativePlatform(
    val id: String,
    val os: OperatingSystem,
    val arch: Architecture,
) {
    WINDOWS_X86_64("windows-x86_64", OperatingSystem.WINDOWS, Architecture.X86_64),
    LINUX_X86_64("linux-x86_64", OperatingSystem.LINUX, Architecture.X86_64),
    UNSUPPORTED("unsupported-platform", OperatingSystem.OTHER, Architecture.OTHER);

    val isWindows: Boolean get() = this == WINDOWS_X86_64
    val isLinux: Boolean get() = this == LINUX_X86_64
    val isSupported: Boolean get() = isWindows || isLinux
}

/**
 * 当前进程的平台探测入口。
 *
 * 上游用 `System.getProperty("os.name").contains("win")` 散落判断，移植版收敛到这里：
 * 共享业务代码通过 [Platform.isWindows] / [Platform.isLinux] 分派，
 * 平台专属实现集中在 `com.yunx.app.platform` 与既有 util 包内的 Windows 适配器中。
 */
object Platform {

    /** 当前进程平台；无法识别时返回 [NativePlatform.UNSUPPORTED]（调用方必须能安全降级）。 */
    val current: NativePlatform = detect()

    val isWindows: Boolean get() = current.isWindows
    val isLinux: Boolean get() = current.isLinux

    /** 用于日志/诊断包的一行描述，例：`linux-x86_64 (os=Linux, arch=amd64)` */
    fun describe(): String =
        "${current.id} (os=${System.getProperty("os.name", "?")}, " +
            "arch=${System.getProperty("os.arch", "?")}, " +
            "jvm=${System.getProperty("java.version", "?")})"

    private fun detect(): NativePlatform {
        val osName = System.getProperty("os.name", "").lowercase()
        val archName = System.getProperty("os.arch", "").lowercase()
        val arch = when (archName) {
            "amd64", "x86_64", "x64" -> Architecture.X86_64
            "aarch64", "arm64" -> Architecture.AARCH64
            else -> Architecture.OTHER
        }
        return when {
            // 上游判定习惯保留：JDK 在 Windows 上 os.name = "Windows 10"/"Windows 11"
            osName.contains("win") && arch == Architecture.X86_64 -> NativePlatform.WINDOWS_X86_64
            osName.contains("linux") && arch == Architecture.X86_64 -> NativePlatform.LINUX_X86_64
            else -> NativePlatform.UNSUPPORTED
        }
    }
}
