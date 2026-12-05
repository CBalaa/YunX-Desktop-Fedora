package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

/**
 * 真实 Chromium Cookies 库端到端测试（需要外部生成的真实 profile）：
 * 由 scripts/test-cookie-real.sh 用官方 Chromium 158 生成 `Default/Cookies`（真实 schema），
 * 再注入 v10 Cookie；测试检查 Linux 浏览器发现 + 解密 + 域名匹配。
 * 未设置 YUNX_REAL_BROWSER_DIR 时自动跳过（普通 CI 不依赖 Chromium）。
 */
class RealBrowserCookieImportTest {

    @Test
    fun `真实 Chromium Cookies 库发现并导入`() {
        assumeTrue(Platform.isLinux)
        val rootPath = System.getenv("YUNX_REAL_BROWSER_DIR")
        assumeTrue("未设置 YUNX_REAL_BROWSER_DIR，跳过真实浏览器测试", !rootPath.isNullOrBlank())
        val root = File(rootPath!!)
        assumeTrue("真实浏览器目录不存在：$root", root.isDirectory)

        val browsers = BrowserCookieImporter.discoverBrowsers()
        val chromium = browsers.firstOrNull { it.kind == BrowserCookieImporter.Kind.CHROMIUM }
        assertTrue("应在 XDG_CONFIG_HOME 下发现 Chromium，实际：${browsers.map { it.displayName }}", chromium != null)

        val found = BrowserCookieImporter.importFrom(chromium!!, BrowserCookieImporter.domainSuffixes("QUARK"))
        assertNotNull("真实 Chromium v10 Cookie 应可解密", found)
        assertTrue("应包含 SID=abc123，实际：${found!!.cookie}", found.cookie.contains("SID=abc123"))
        assertEquals(1, found.count)
    }
}
