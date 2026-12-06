package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** 真实 gdbus 路径测试：mock Portal Settings 提供 Read 与 SettingChanged。 */
class LinuxColorSchemePortalTest {

    @Test
    fun readsAndWatchesColorScheme() {
        assumeTrue(Platform.isLinux)
        assumeTrue(System.getenv("YUNX_PORTAL_SETTINGS_TEST") == "1")
        assertEquals(true, LinuxColorScheme.systemPrefersDark())
        val latch = CountDownLatch(1)
        assertTrue("gdbus monitor 应启动", LinuxColorScheme.startWatching { dark -> if (dark == true) latch.countDown() })
        try {
            assertTrue("应收到 SettingChanged", latch.await(6, TimeUnit.SECONDS))
        } finally {
            LinuxColorScheme.stopWatching()
        }
    }
}
