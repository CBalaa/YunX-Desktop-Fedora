package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assume.assumeTrue
import org.junit.Test

class PortalFileChooserMockTest {

    @Test
    fun testMockPortalReturnsUri() {
        assumeTrue(Platform.isLinux)
        assumeTrue(System.getenv("YUNX_MOCK_PORTAL") == "1")
        val outcome = PortalFileChooser.choose(
            title = "选择文件",
            filters = listOf("所有文件" to "*"),
            timeoutMs = 10000
        )
        assertNotNull(outcome)
        assertFalse(outcome!!.cancelled)
        assertEquals(listOf("file:///tmp/portal-ok.txt"), outcome.uris)
    }
}
