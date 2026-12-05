package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest
import java.sql.DriverManager
import javax.crypto.Cipher
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * Linux 浏览器 Cookie 导入单测：验证 Chromium v10（AES-128-CBC + peanuts 密钥 + SHA256 host 前缀）解密、
 * Firefox 明文读取，以及路径布局（<profile>/Network/Cookies）。
 */
class BrowserCookieImporterLinuxTest {

    @Test
    fun `Chromium v10 Linux 解密并匹配域名`() {
        assumeTrue(Platform.isLinux)
        Class.forName("org.sqlite.JDBC")
        val tempDir = createTempDir(prefix = "yunx-cookie-test")
        try {
            val profile = File(tempDir, "Default")
            File(profile, "Network").mkdirs()
            val db = File(profile, "Network/Cookies")
            DriverManager.getConnection("jdbc:sqlite:${db.absolutePath}").use { conn ->
                conn.createStatement().use { st ->
                    st.execute("CREATE TABLE cookies (host_key TEXT, name TEXT, encrypted_value BLOB)")
                }
                conn.prepareStatement("INSERT INTO cookies (host_key, name, encrypted_value) VALUES (?, ?, ?)").use { ps ->
                    ps.setString(1, ".quark.cn")
                    ps.setString(2, "SID")
                    ps.setBytes(3, encryptV10(".quark.cn", "abc123"))
                    ps.executeUpdate()
                }
            }
            val browser = BrowserCookieImporter.BrowserInfo(
                id = "chromium-Google Chrome",
                displayName = "Google Chrome",
                kind = BrowserCookieImporter.Kind.CHROMIUM,
                profileDirs = listOf(profile)
            )
            val found = BrowserCookieImporter.importFrom(browser, listOf(".quark.cn"))
            assertNotNull("Linux Chromium v10 应能解密", found)
            assertEquals("Google Chrome", found!!.browserName)
            assertTrue("应包含 SID=abc123，实际：${found.cookie}", found.cookie.contains("SID=abc123"))
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun `Firefox Linux 明文 Cookie 读取`() {
        assumeTrue(Platform.isLinux)
        val tempDir = createTempDir(prefix = "yunx-ff-cookie-test")
        try {
            val profile = File(tempDir, "profile")
            profile.mkdirs()
            val db = File(profile, "cookies.sqlite")
            DriverManager.getConnection("jdbc:sqlite:${db.absolutePath}").use { conn ->
                conn.createStatement().use { st ->
                    st.execute("CREATE TABLE moz_cookies (host TEXT, name TEXT, value TEXT)")
                }
                conn.prepareStatement("INSERT INTO moz_cookies (host, name, value) VALUES (?, ?, ?)").use { ps ->
                    ps.setString(1, ".115.com")
                    ps.setString(2, "UID")
                    ps.setString(3, "ff-cookie-value")
                    ps.executeUpdate()
                }
            }
            val browser = BrowserCookieImporter.BrowserInfo(
                id = "firefox",
                displayName = "Firefox",
                kind = BrowserCookieImporter.Kind.FIREFOX,
                profileDirs = listOf(profile)
            )
            val found = BrowserCookieImporter.importFrom(browser, listOf(".115.com"))
            assertNotNull(found)
            assertTrue(found!!.cookie.contains("UID=ff-cookie-value"))
        } finally {
            tempDir.deleteRecursively()
        }
    }

    /** 按 Chrome Linux v10 规则加密：AES-128-CBC(peanuts/saltysalt/1轮/128bit)，明文=SHA256(host)+value。 */
    private fun encryptV10(hostKey: String, value: String): ByteArray {
        val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA1")
            .generateSecret(PBEKeySpec("peanuts".toCharArray(), "saltysalt".toByteArray(), 1, 128)).encoded
        val iv = ByteArray(16) { ' '.code.toByte() }
        val digest = MessageDigest.getInstance("SHA-256").digest(hostKey.toByteArray(Charsets.UTF_8))
        val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding")
        cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), IvParameterSpec(iv))
        val encrypted = cipher.doFinal(digest + value.toByteArray(Charsets.UTF_8))
        return byteArrayOf('v'.code.toByte(), '1'.code.toByte(), '0'.code.toByte()) + encrypted
    }
}
