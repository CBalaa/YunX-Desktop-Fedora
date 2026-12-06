package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

/** 通知发送集成测试：mock 通知守护 + notify-send。 */
class LinuxNotificationsTest {

    @Test
    fun sendsNotificationThroughNotifySend() {
        assumeTrue(Platform.isLinux)
        assumeTrue(System.getenv("YUNX_NOTIFICATIONS_TEST") == "1")
        assertTrue("notify-send + 会话总线应可用", LinuxNotifications.isAvailable())
        LinuxNotifications.notify("YunX 集成通知", "来自 mock 守护")
        val file = File(System.getenv("YUNX_NOTIFICATIONS_FILE") ?: "/tmp/notifications.log")
        var content = ""
        for (i in 0 until 50) {
            content = if (file.isFile) file.readText() else ""
            if (content.contains("YunX 集成通知") && content.contains("来自 mock 守护")) break
            Thread.sleep(100)
        }
        assertTrue("mock 守护应收到通知：" + content, content.contains("YunX 集成通知") && content.contains("来自 mock 守护"))
    }
}
