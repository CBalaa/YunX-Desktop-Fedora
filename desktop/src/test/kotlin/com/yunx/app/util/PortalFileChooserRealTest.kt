package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * 真实 xdg-desktop-portal + gtk 后端的文件选择器端到端测试：
 * 由 scripts/test-portal-real.sh 启动 Xvfb + portal 服务，并用 xdotool 在 GTK 对话框中选文件。
 */
class PortalFileChooserRealTest {

    @Test
    fun realPortalOpensAndReturnsFile() {
        assumeTrue(Platform.isLinux)
        assumeTrue(System.getenv("YUNX_REAL_PORTAL") == "1")
        val outcome = PortalFileChooser.choose(
            title = "Open File",
            filters = listOf("Text" to "*.txt"),
            timeoutMs = 30000
        )
        assertNotNull("真实 Portal 应返回结果", outcome)
        assertFalse("不应取消", outcome!!.cancelled)
        val path = PortalFileChooser.uriToPath(outcome.uris.first())
        assertEquals("/tmp/portal-real.txt", path)
    }
}
