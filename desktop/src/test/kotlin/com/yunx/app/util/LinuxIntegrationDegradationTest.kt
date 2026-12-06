package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

/** 无宿主/无会话总线时的降级：不能崩溃、不能伪造能力。 */
class LinuxIntegrationDegradationTest {

    @Test
    fun sniTrayUnavailableWithoutWatcher() {
        assumeTrue(Platform.isLinux)
        assumeTrue(System.getenv("YUNX_SNI_TRAY").isNullOrBlank())
        assumeTrue(System.getenv("YUNX_SNI_TRAY_TEST") == null)
        assumeTrue(System.getenv("YUNX_SNI_TRAY_HELPER") == null)
        assertFalse("无 SNI watcher 时应降级", SniTray.isSupported())
        assertFalse("start 应返回 false", SniTray.start(onShow = {}, onQuit = {}))
        assertNull(SniTray.serviceName)
    }

    @Test
    fun notificationsUnavailableWithoutSessionBus() {
        assumeTrue(Platform.isLinux)
        assumeTrue(System.getenv("YUNX_NOTIFICATIONS_TEST") == null)
        assumeTrue(System.getenv("DBUS_SESSION_BUS_ADDRESS").isNullOrBlank())
        assertFalse("无会话总线时通知应不可用", LinuxNotifications.isAvailable())
        LinuxNotifications.notify("标题", "正文") // 仅应静默降级，不抛异常
    }
}
