package com.yunx.app.platform

import com.yunx.app.util.Log
import java.io.File
import java.util.Base64
import java.util.UUID
import java.util.concurrent.TimeUnit

/**
 * Secret Service（org.freedesktop.secrets）桥接：Linux 上把数据库主密钥交给系统密钥环保存。
 *
 * 依据 ADR-008：优先用 Secret Service 保护凭证主密钥；不可用时由调用方回退到本机派生密钥（NORMAL 档）。
 * 实现上通过 libsecret 的 `secret-tool` CLI（Fedora 默认安装，无需新增 JVM D-Bus 依赖），
 * 可用性用 `gdbus` 查询 D-Bus 上是否存在 `org.freedesktop.secrets` 的 owner。
 *
 * 所有失败都返回 null/false 并记日志，绝不吞异常；调用方据此明确降级（不伪造成功）。
 */
object SecretService {

    private const val TAG = "YunX-SecretService"
    private const val SERVICE_VALUE = "yunx-desktop"
    private const val KEY_VALUE = "db-master-key"
    private const val ATTR_ID = "id"

    private val secretToolPath: String? by lazy { which("secret-tool") }
    private val gdbusPath: String? by lazy { which("gdbus") }

    /** 密钥环是否可用（探测结果缓存；非 Linux 恒为 false） */
    private val available: Boolean by lazy { probe() }

    fun isAvailable(): Boolean = Platform.isLinux && available

    /** 把主密钥写入密钥环，返回条目 id（写进 credential.key 的封装头里）；失败抛异常 */
    fun store(key: ByteArray): String {
        val tool = secretToolPath ?: throw IllegalStateException("secret-tool 不存在，无法使用 Secret Service")
        val id = UUID.randomUUID().toString()
        val secret = Base64.getEncoder().encodeToString(key)
        val output = run(
            listOf(
                tool, "store", "--label=YunX-Desktop 数据库主密钥",
                "service", SERVICE_VALUE, "key", KEY_VALUE, ATTR_ID, id
            ),
            stdin = secret,
            timeoutSeconds = 15
        ) ?: throw IllegalStateException("Secret Service 写入失败（secret-tool 无法执行）")
        if (output.exitCode != 0) {
            throw IllegalStateException("Secret Service 写入失败：${output.text.trim()}")
        }
        Log.i(TAG, "主密钥已写入系统密钥环（id=$id）")
        return id
    }

    /** 按条目 id 读取主密钥（base64 解码）；任何失败返回 null */
    fun lookup(id: String): ByteArray? {
        val tool = secretToolPath ?: return null
        val output = run(
            listOf(tool, "lookup", "service", SERVICE_VALUE, "key", KEY_VALUE, ATTR_ID, id),
            timeoutSeconds = 15
        ) ?: return null
        if (output.exitCode != 0 || output.text.isBlank()) return null
        return runCatching { Base64.getDecoder().decode(output.text.trim()) }
            .onFailure { Log.w(TAG, "密钥环返回的密钥不是合法 base64：${it.message}") }
            .getOrNull()
    }

    /** 删除密钥环条目（切档离开 STRICT 时清理用；失败只记日志） */
    fun clear(id: String) {
        val tool = secretToolPath ?: return
        run(listOf(tool, "clear", "service", SERVICE_VALUE, "key", KEY_VALUE, ATTR_ID, id), timeoutSeconds = 10)
    }

    private fun probe(): Boolean {
        if (!Platform.isLinux) return false
        val gdbus = gdbusPath
        if (secretToolPath == null || gdbus == null) {
            Log.i(TAG, "secret-tool/gdbus 缺失，Secret Service 不可用")
            return false
        }
        val output = run(
            listOf(
                gdbus, "call", "--session",
                "--dest", "org.freedesktop.DBus",
                "--object-path", "/org/freedesktop/DBus",
                "--method", "org.freedesktop.DBus.NameHasOwner",
                "org.freedesktop.secrets"
            ),
            timeoutSeconds = 5
        )
        val hasOwner = output != null && output.exitCode == 0 && output.text.contains("true")
        if (!hasOwner) Log.i(TAG, "无 Secret Service 提供者（org.freedesktop.secrets 未注册），凭证将回退本机派生密钥")
        return hasOwner
    }

    private data class Output(val exitCode: Int, val text: String)

    private fun run(args: List<String>, stdin: String? = null, timeoutSeconds: Long = 10): Output? {
        return try {
            val process = ProcessBuilder(args).redirectErrorStream(true).start()
            if (stdin != null) {
                process.outputStream.use { it.write(stdin.toByteArray(Charsets.UTF_8)) }
            } else {
                process.outputStream.close()
            }
            if (!process.waitFor(timeoutSeconds, TimeUnit.SECONDS)) {
                process.destroyForcibly()
                Log.w(TAG, "命令超时（${timeoutSeconds}s）：$args")
                null
            } else {
                Output(process.exitValue(), process.inputStream.readBytes().toString(Charsets.UTF_8))
            }
        } catch (t: Throwable) {
            Log.w(TAG, "命令执行失败：${t.message}（$args）")
            null
        }
    }

    /** 在 PATH 里找可执行文件（不依赖 shell，避免注入与引号问题） */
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
