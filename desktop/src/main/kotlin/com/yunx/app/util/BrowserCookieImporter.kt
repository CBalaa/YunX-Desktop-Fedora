package com.yunx.app.util

import com.sun.jna.platform.win32.Crypt32Util
import com.yunx.app.AppContext
import com.yunx.app.platform.Platform
import java.io.File
import java.security.MessageDigest
import java.sql.DriverManager
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * 一键从本机浏览器导入网盘登录 Cookie（方案 A）。
 *
 * - Chromium 系（Chrome / Edge / 360 / QQ / 搜狗 / Opera / Brave 等）：
 *   Network\Cookies（SQLite）中的 encrypted_value 为 "v10" 前缀 + Windows DPAPI 加密载荷，
 *   用 CryptUnprotectData 解密（同一 Windows 用户下可解）。
 *   "v20" 前缀为「应用绑定加密」（Chrome 127+ / 较新 Edge），本应用无法解密 → 跳过该 Cookie。
 * - Firefox：cookies.sqlite 中 value 为明文，直接读取。
 */
object BrowserCookieImporter {

    private const val TAG = "YunX-Cookie"

    enum class Kind { CHROMIUM, FIREFOX }

    data class BrowserInfo(
        val id: String,
        val displayName: String,
        val kind: Kind,
        val profileDirs: List<File>
    )

    data class FoundCookies(
        val browserName: String,
        val cookie: String,
        val count: Int
    )

    /** 平台 → 需要匹配的 Cookie 域名后缀 */
    fun domainSuffixes(platform: String): List<String> = when (platform) {
        "QUARK" -> listOf(".quark.cn")
        "UC" -> listOf(".uc.cn")
        "BAIDU" -> listOf(".baidu.com")
        "C139" -> listOf("mail.10086.cn", "yun.139.com", ".10086.cn")
        "PAN115" -> listOf(".115.com", ".115cdn.com")
        else -> emptyList()
    }

    /** 发现本机已安装浏览器的 Cookie 库目录（存在 cookies 文件才算） */
    fun discoverBrowsers(): List<BrowserInfo> {
        if (Platform.isLinux) return discoverLinuxBrowsers()
        val local = System.getenv("LOCALAPPDATA")?.let { File(it) } ?: return emptyList()
        val roaming = System.getenv("APPDATA")?.let { File(it) } ?: return emptyList()
        val out = mutableListOf<BrowserInfo>()

        // Chromium 系：<root>/Network/Cookies
        val chromiumCandidates = listOf(
            "Chrome" to listOf(File(local, "Google\\Chrome\\User Data")),
            "Edge" to listOf(File(local, "Microsoft\\Edge\\User Data")),
            "360极速浏览器" to listOf(File(local, "360Chrome\\Chrome\\User Data")),
            "360安全浏览器" to listOf(
                File(roaming, "360se6\\User Data"),
                File(roaming, "360se\\User Data"),
                File(local, "360se6\\User Data")
            ),
            "QQ浏览器" to listOf(File(local, "Tencent\\QQBrowser\\User Data")),
            "搜狗浏览器" to listOf(
                File(roaming, "SogouExplorer\\User Data"),
                File(local, "SogouExplorer\\User Data")
            ),
            "Opera" to listOf(File(roaming, "Opera Software\\Opera Stable")),
            "Brave" to listOf(File(local, "BraveSoftware\\Brave-Browser\\User Data")),
            "Vivaldi" to listOf(File(local, "Vivaldi\\User Data"))
        )
        for ((name, roots) in chromiumCandidates) {
            val existing = roots.filter { root ->
                root.isDirectory && cookiesFileFor(root).isFile
            }
            if (existing.isNotEmpty()) {
                out += BrowserInfo("chromium-$name", name, Kind.CHROMIUM, existing)
            }
        }

        // Firefox：<Profiles>/xxx/cookies.sqlite
        val ffRoot = File(roaming, "Mozilla\\Firefox\\Profiles")
        if (ffRoot.isDirectory) {
            val profiles = ffRoot.listFiles { f -> f.isDirectory && File(f, "cookies.sqlite").exists() }
                ?.toList() ?: emptyList()
            if (profiles.isNotEmpty()) {
                out += BrowserInfo("firefox", "Firefox", Kind.FIREFOX, profiles)
            }
        }
        return out
    }

    /** Linux 浏览器发现：Chromium 系在 `$XDG_CONFIG_HOME/<browser>/<Profile>/Network/Cookies`，Firefox 在 `~/.mozilla/firefox/<profile>/cookies.sqlite`（含 snap 路径） */
    private fun discoverLinuxBrowsers(): List<BrowserInfo> {
        val home = File(System.getProperty("user.home"))
        val config = System.getenv("XDG_CONFIG_HOME")?.takeIf { it.isNotBlank() }?.let(::File) ?: File(home, ".config")
        val chromiumCandidates = listOf(
            "Google Chrome" to "google-chrome",
            "Chromium" to "chromium",
            "Microsoft Edge" to "microsoft-edge",
            "Brave" to "BraveSoftware/Brave-Browser",
            "Vivaldi" to "vivaldi",
            "Opera" to "opera",
            "Yandex Browser" to "yandex-browser"
        )
        val out = mutableListOf<BrowserInfo>()
        for ((name, relative) in chromiumCandidates) {
            val root = File(config, relative)
            if (!root.isDirectory) continue
            val profiles = root.listFiles { f -> f.isDirectory && cookiesFileFor(f).isFile }?.toList() ?: emptyList()
            if (profiles.isNotEmpty()) out += BrowserInfo("chromium-$name", name, Kind.CHROMIUM, profiles)
        }
        val firefoxRoots = listOf(
            File(home, ".mozilla/firefox"),
            File(home, "snap/firefox/common/.mozilla/firefox")
        )
        val firefoxProfiles = firefoxRoots.filter { it.isDirectory }.flatMap { root ->
            root.listFiles { f -> f.isDirectory && File(f, "cookies.sqlite").isFile }?.toList() ?: emptyList()
        }
        if (firefoxProfiles.isNotEmpty()) out += BrowserInfo("firefox", "Firefox", Kind.FIREFOX, firefoxProfiles)
        return out
    }
    /** 从指定浏览器导入指定平台的 Cookie；未找到返回 null */
    fun importFrom(browser: BrowserInfo, domains: List<String>): FoundCookies? =
        when (browser.kind) {
            Kind.CHROMIUM -> importChromium(browser, domains)
            Kind.FIREFOX -> importFirefox(browser, domains)
        }

    // ---------- Chromium ----------

    private fun importChromium(browser: BrowserInfo, domains: List<String>): FoundCookies? {
        for (root in browser.profileDirs) {
            val cookiesFile = cookiesFileFor(root)
            if (!cookiesFile.exists()) continue
            val copy = File(AppContext.cacheDir, "browser-cookies-${System.nanoTime()}.db")
            try {
                cookiesFile.copyTo(copy, overwrite = true)
                val cookie = extractChromium(copy, domains) ?: continue
                return FoundCookies(browser.displayName, cookie, cookie.split(';').size)
            } catch (e: Exception) {
                Log.w(TAG, "读取 ${browser.displayName} Cookie 失败: ${e.message}")
            } finally {
                runCatching { copy.delete() }
            }
        }
        return null
    }

    private fun extractChromium(dbFile: File, domains: List<String>): String? {
        Class.forName("org.sqlite.JDBC")
        DriverManager.getConnection("jdbc:sqlite:${dbFile.absolutePath}").use { conn ->
            val likeClause = domains.joinToString(" OR ") { "host_key LIKE ?" }
            conn.prepareStatement(
                "SELECT host_key, name, encrypted_value FROM cookies WHERE $likeClause"
            ).use { st ->
                domains.forEachIndexed { i, d -> st.setString(i + 1, "%$d%") }
                st.executeQuery().use { rs ->
                    val pairs = mutableListOf<String>()
                    while (rs.next()) {
                        val hostKey = rs.getString(1)
                        val name = rs.getString(2)
                        val value = decryptChromiumValue(rs.getBytes(3), hostKey) ?: continue
                        if (name.isNotBlank()) pairs += "$name=$value"
                    }
                    if (pairs.isEmpty()) return null
                    return pairs.joinToString("; ")
                }
            }
        }
    }

    /**
     * Chromium encrypted_value：
     * - "v10" 前缀 + DPAPI 载荷 → CryptUnprotectData 解密；
     * - "v20" 前缀（应用绑定加密，Chrome 127+）→ 返回 null（无法解密，跳过后整体提示）；
     * - 无前缀（个别旧版）→ 直接按 DPAPI 尝试。
     */
    private fun decryptChromiumValue(bytes: ByteArray, hostKey: String): String? {
        if (bytes.size < 3) return null
        var offset = 0
        if (bytes[0] == 'v'.code.toByte() &&
            bytes[1] in '0'.code.toByte()..'9'.code.toByte() &&
            bytes[2] in '0'.code.toByte()..'9'.code.toByte()
        ) {
            // v10 / v20 等版本前缀
            val version = (bytes[1] - '0'.code.toByte()) * 10 + (bytes[2] - '0'.code.toByte())
            if (version >= 20) return null // 应用绑定加密，无法解密
            offset = 3
        }
        val payload = if (offset > 0) bytes.copyOfRange(offset, bytes.size) else bytes
        if (Platform.isLinux) {
            for (password in linuxSafeStoragePasswords()) {
                decryptChromiumLinux(payload, hostKey, password)?.let { return it }
            }
            return null
        }
        return runCatching {
            val plain = Crypt32Util.cryptUnprotectData(payload)
            String(plain, Charsets.UTF_8)
        }.getOrNull()
    }

    /**
     * Linux Chromium v10：AES-128-CBC，PBKDF2-HMAC-SHA1(password="peanuts", salt="saltysalt", 1 轮, 128 bit)，
     * IV 为 16 个空格；明文前 32 字节是 SHA-256(host_key) 校验前缀（新版 Chrome），需要去掉。
     * v20（应用绑定 AES-GCM）已在调用方跳过。
     */
    private fun decryptChromiumLinux(payload: ByteArray, hostKey: String, password: String): String? = runCatching {
        val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA1")
            .generateSecret(PBEKeySpec(password.toCharArray(), "saltysalt".toByteArray(), 1, 128)).encoded
        val iv = ByteArray(16) { ' '.code.toByte() }
        val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding")
        cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), IvParameterSpec(iv))
        val plain = cipher.doFinal(payload)
        val digest = MessageDigest.getInstance("SHA-256").digest(hostKey.toByteArray(Charsets.UTF_8))
        val body = if (plain.size > 32 && plain.copyOfRange(0, 32).contentEquals(digest)) {
            plain.copyOfRange(32, plain.size)
        } else {
            plain
        }
        String(body, Charsets.UTF_8)
    }.getOrNull()

    /**
     * Linux Chrome/Chromium v10 的候选口令：优先从 Secret Service 读「Chrome Safe Storage」
     * （Chrome 用 libsecret 属性 application=chrome 存取；secret-tool 属于 libsecret-tools），
     * 读不到再退回 Chrome 在无 keyring 时使用的固定口令 "peanuts"。
     * 不记录口令本身；每次调用一次进程级缓存。
     */
    @Volatile
    private var cachedSafeStoragePasswords: List<String>? = null

    private fun linuxSafeStoragePasswords(): List<String> {
        cachedSafeStoragePasswords?.let { return it }
        val out = mutableListOf<String>()
        runCatching {
            val process = ProcessBuilder("secret-tool", "lookup", "application", "chrome")
                .redirectErrorStream(false)
                .start()
            process.outputStream.close()
            if (!process.waitFor(2, java.util.concurrent.TimeUnit.SECONDS)) {
                process.destroyForcibly()
                return@runCatching
            }
            val value = process.inputStream.bufferedReader().readText().trim()
            if (value.isNotEmpty()) out += value
        }
        out += "peanuts"
        cachedSafeStoragePasswords = out
        return out
    }

    /** Chromium 配置目录里的 Cookie 库：新版在 `<profile>/Network/Cookies`，Linux 老/部分版本在 `<profile>/Cookies` */
    private fun cookiesFileFor(root: File): File {
        val network = File(File(root, "Network"), "Cookies")
        return if (network.isFile) network else File(root, "Cookies")
    }

    // ---------- Firefox ----------

    private fun importFirefox(browser: BrowserInfo, domains: List<String>): FoundCookies? {
        for (profile in browser.profileDirs) {
            val dbFile = File(profile, "cookies.sqlite")
            if (!dbFile.exists()) continue
            val copy = File(AppContext.cacheDir, "ff-cookies-${System.nanoTime()}.db")
            try {
                dbFile.copyTo(copy, overwrite = true)
                val cookie = extractFirefox(copy, domains) ?: continue
                return FoundCookies(browser.displayName, cookie, cookie.split(';').size)
            } catch (e: Exception) {
                Log.w(TAG, "读取 Firefox Cookie 失败: ${e.message}")
            } finally {
                runCatching { copy.delete() }
            }
        }
        return null
    }

    private fun extractFirefox(dbFile: File, domains: List<String>): String? {
        Class.forName("org.sqlite.JDBC")
        DriverManager.getConnection("jdbc:sqlite:${dbFile.absolutePath}").use { conn ->
            val likeClause = domains.joinToString(" OR ") { "host LIKE ?" }
            conn.prepareStatement(
                "SELECT host, name, value FROM moz_cookies WHERE $likeClause"
            ).use { st ->
                domains.forEachIndexed { i, d -> st.setString(i + 1, "%$d%") }
                st.executeQuery().use { rs ->
                    val pairs = mutableListOf<String>()
                    while (rs.next()) {
                        val name = rs.getString(2)
                        val value = rs.getString(3)
                        if (name.isNotBlank()) pairs += "$name=$value"
                    }
                    if (pairs.isEmpty()) return null
                    return pairs.joinToString("; ")
                }
            }
        }
    }
}
