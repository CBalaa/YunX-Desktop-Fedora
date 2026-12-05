package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

/**
 * 真实 Chromium Cookie 库 + Secret Service（Chrome Safe Storage）分支端到端测试。
 * 由 scripts/test-cookie-keyring.sh 启动 gnome-keyring、写入固定口令并注入 keyring 加密的 Cookie。
 */
class RealBrowserKeyringCookieImportTest {

    @Test
    fun `keyring 加密 Cookie 通过 Secret Service 口令解密`() {
        assumeTrue(Platform.isLinux)
        assumeTrue("未设置 YUNX_REAL_KEYRING_COOKIE_TEST，跳过", System.getenv("YUNX_REAL_KEYRING_COOKIE_TEST") == "1")
        val rootPath = System.getenv("YUNX_REAL_BROWSER_DIR")
        assumeTrue("未设置 YUNX_REAL_BROWSER_DIR", !rootPath.isNullOrBlank())
        val browsers = BrowserCookieImporter.discoverBrowsers()
        val chromium = browsers.firstOrNull { it.kind == BrowserCookieImporter.Kind.CHROMIUM }
        assertNotNull("应发现 Chromium", chromium)
        val found = BrowserCookieImporter.importFrom(chromium!!, listOf(".115.com"))
        assertNotNull("keyring 加密的 Cookie 应可解密", found)
        assertTrue("应包含 UID=keyring-cookie，实际：${found!!.cookie}", found.cookie.contains("UID=keyring-cookie"))
    }
}
