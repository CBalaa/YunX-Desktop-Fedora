package com.yunx.app.platform

import com.yunx.app.util.Log
import java.io.File
import java.nio.file.Files
import java.nio.file.attribute.PosixFilePermissions
import java.util.UUID

/**
 * 机器身份：跨启动稳定、无需管理员权限即可读取的本机标识。
 *
 * 用途：把凭证主密钥"绑定到本机"（`DbKeyStore` 的 NORMAL 档）。设计要求见 plan §2.4：
 * **不得**用用户名/主机名（改名即解不开自己的凭证），必须是开机即稳定、且不随账号改名而变的值。
 *
 * - Windows：`HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid`（注册表，普通用户可读）；
 * - Linux：`/etc/machine-id`（systemd 首次启动生成、全机唯一）→ `/var/lib/dbus/machine-id` 回退；
 * - Linux 兜底：以上都不可读时，在用户数据目录生成 0600 的随机标识（每用户唯一；重装系统会变，
 *   属于可接受的极端兜底，日志会记一条）。
 *
 * 读取失败返回 `null`，调用方必须按"暂时不可用"处理（本次不解包、下次重试），
 * 绝不能拿回退值派生新密钥——否则一次读取失败就会让已有凭证永久无法解密。
 */
object MachineIdentity {

    private const val TAG = "YunX-MachineId"
    private const val SALT_LABEL = "yunx-desktop"

    /** 返回稳定机器标识（可读性无关，只求稳定唯一）；失败返回 null */
    fun stableId(): String? = if (Platform.isWindows) windowsMachineGuid() else linuxMachineId()

    private fun windowsMachineGuid(): String? = runCatching {
        com.sun.jna.platform.win32.Advapi32Util.registryGetStringValue(
            com.sun.jna.platform.win32.WinReg.HKEY_LOCAL_MACHINE,
            "SOFTWARE\\Microsoft\\Cryptography",
            "MachineGuid"
        ).takeIf { it.isNotBlank() }
    }.onFailure { Log.w(TAG, "读取 Windows MachineGuid 失败：${it.message}") }.getOrNull()

    private fun linuxMachineId(): String? {
        for (path in listOf("/etc/machine-id", "/var/lib/dbus/machine-id")) {
            val value = runCatching { File(path).readText().trim() }.getOrNull()
            if (!value.isNullOrBlank()) return "$SALT_LABEL:$value"
        }
        return perUserFallbackId()
    }

    /**
     * 极端兜底：在 `$XDG_DATA_HOME/yunx-desktop/machine-id`（默认 `~/.local/share`）生成 0600 随机标识。
     * 只在系统级 machine-id 读不到时使用；同一用户的数据目录删除后会变，需重新登录（已在文档说明）。
     */
    private fun perUserFallbackId(): String? = runCatching {
        val dataHome = System.getenv("XDG_DATA_HOME")?.takeIf { it.isNotBlank() }
            ?: File(System.getProperty("user.home").orEmpty(), ".local/share").path
        val dir = File(dataHome, "yunx-desktop")
        val file = File(dir, "machine-id")
        if (file.isFile) {
            val existing = file.readText().trim()
            if (existing.isNotBlank()) return@runCatching "$SALT_LABEL:file:$existing"
        }
        dir.mkdirs()
        val fresh = UUID.randomUUID().toString()
        file.writeText(fresh)
        runCatching {
            Files.setPosixFilePermissions(file.toPath(), PosixFilePermissions.fromString("rw-------"))
        }.onFailure { Log.w(TAG, "设置 machine-id 权限失败（非 POSIX 文件系统？）：${it.message}") }
        Log.w(TAG, "系统级 machine-id 不可读，已生成用户级兜底标识：${file.absolutePath}")
        "$SALT_LABEL:file:$fresh"
    }.onFailure { Log.w(TAG, "生成兜底 machine-id 失败：${it.message}") }.getOrNull()
}
