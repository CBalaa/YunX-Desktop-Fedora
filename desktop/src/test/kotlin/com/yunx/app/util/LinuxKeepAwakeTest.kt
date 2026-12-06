package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

/** LinuxKeepAwake 成功/失败路径：用假 systemd-inhibit 替换 PATH（不触碰真实 logind）。 */
class LinuxKeepAwakeTest {

    private fun inhibitProcess(): Process? {
        val field = LinuxKeepAwake::class.java.getDeclaredField("process")
        field.isAccessible = true
        return field.get(LinuxKeepAwake) as Process?
    }

    @Test
    fun acquiresAndReleasesInhibitProcess() {
        assumeTrue(Platform.isLinux)
        assumeTrue(System.getenv("YUNX_KEEP_AWAKE_TEST") == "1")
        File("/tmp/inhibit-mode").writeText("success")
        LinuxKeepAwake.acquire()
        val proc = inhibitProcess()
        assertNotNull("应启动抑制进程", proc)
        assertTrue("抑制进程应存活", proc!!.isAlive)
        assertTrue("假 systemd-inhibit 应被调用", File("/tmp/inhibit-marker").readText().contains("started"))
        LinuxKeepAwake.release()
        assertFalse("release 后进程应结束", proc.isAlive)
        assertTrue(inhibitProcess() == null)
    }

    @Test
    fun failedInhibitDoesNotReportRunning() {
        assumeTrue(Platform.isLinux)
        assumeTrue(System.getenv("YUNX_KEEP_AWAKE_TEST") == "1")
        File("/tmp/inhibit-mode").writeText("fail")
        LinuxKeepAwake.acquire()
        val marker = File("/tmp/inhibit-marker").readText()
        assertTrue("假 inhibit 应收到失败模式调用", marker.contains("failed"))
        assertTrue("失败后不应保留抑制进程", inhibitProcess() == null)
        LinuxKeepAwake.release()
    }
}
