package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** SNI 托盘 Java 集成测试：mock watcher 下启动 helper、注册服务并响应 Activate。 */
class SniTrayTest {

    private fun runGdbus(vararg args: String): String = runCatching {
        val process = ProcessBuilder(listOf("gdbus") + args).redirectErrorStream(true).start()
        process.waitFor(3, TimeUnit.SECONDS)
        process.inputStream.bufferedReader().readText()
    }.getOrDefault("")

    @Test
    fun registersAndHandlesActivate() {
        assumeTrue(Platform.isLinux)
        assumeTrue(System.getenv("YUNX_SNI_TRAY_TEST") == "1")
        val shown = AtomicBoolean(false)
        val quit = AtomicBoolean(false)
        assertTrue("SniTray 应启动", SniTray.start(onShow = { shown.set(true) }, onQuit = { quit.set(true) }))
        try {
            var service = SniTray.serviceName
            for (i in 0 until 50) {
                service = SniTray.serviceName
                if (service != null) break
                Thread.sleep(100)
            }
            assertTrue("helper 应输出 ready 服务名", service != null)
            val serviceName = service ?: ""
            val registered = File(System.getenv("YUNX_SNI_REGISTERED_FILE") ?: "/tmp/sni-registered.json")
            assertTrue("mock watcher 应记录注册", registered.isFile && registered.readText().contains(serviceName))
            val gdbus = ProcessBuilder(
                "gdbus", "call", "--session", "--dest", serviceName, "--object-path", "/StatusNotifierItem",
                "--method", "org.kde.StatusNotifierItem.Activate", "0", "0"
            ).start()
            gdbus.waitFor(3, TimeUnit.SECONDS)
            for (i in 0 until 50) {
                if (shown.get()) break
                Thread.sleep(100)
            }
            assertTrue("Activate 应回调 onShow", shown.get())

            val iconPixmap = runGdbus(
                "call", "--session", "--dest", serviceName, "--object-path", "/StatusNotifierItem",
                "--method", "org.freedesktop.DBus.Properties.Get",
                "org.kde.StatusNotifierItem", "IconPixmap"
            )
            assertTrue("IconPixmap 应有 22x22 数据", iconPixmap.contains("22") && iconPixmap.length > 200)

            shown.set(false)
            runGdbus(
                "call", "--session", "--dest", serviceName, "--object-path", "/MenuBar",
                "--method", "com.canonical.dbusmenu.Event", "1", "clicked", "<''>", "0"
            )
            for (i in 0 until 50) {
                if (shown.get()) break
                Thread.sleep(100)
            }
            assertTrue("菜单 clicked 应回调 onShow", shown.get())

            runGdbus(
                "call", "--session", "--dest", serviceName, "--object-path", "/MenuBar",
                "--method", "com.canonical.dbusmenu.Event", "2", "clicked", "<''>", "0"
            )
            for (i in 0 until 50) {
                if (quit.get()) break
                Thread.sleep(100)
            }
            assertTrue("菜单退出应回调 onQuit", quit.get())
        } finally {
            SniTray.stop()
        }
        assertFalse(SniTray.serviceName != null)
    }
}
