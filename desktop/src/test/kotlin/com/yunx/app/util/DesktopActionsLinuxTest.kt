package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Linux 关机命令构造（真实关机需实机 systemd/polkit，容器内不执行）。 */
class DesktopActionsLinuxTest {

    @Test
    fun immediateShutdownUsesSystemctlNoBlock() {
        assumeTrue(Platform.isLinux)
        assertEquals(
            listOf("systemctl", "poweroff", "--no-block"),
            DesktopActions.linuxShutdownCommand(0)
        )
    }

    @Test
    fun runCommandSuccessChecksExitCode() {
        assumeTrue(Platform.isLinux)
        assertEquals(true, DesktopActions.runCommandSuccess(listOf("/bin/true"), 3))
        assertEquals(false, DesktopActions.runCommandSuccess(listOf("/bin/false"), 3))
        assertEquals(false, DesktopActions.runCommandSuccess(listOf("/nonexistent/definitely-not-a-command"), 3))
    }

    @Test
    fun delayedShutdownUsesMinutesCeiling() {
        assumeTrue(Platform.isLinux)
        assertEquals(listOf("shutdown", "-h", "+1"), DesktopActions.linuxShutdownCommand(30))
        assertEquals(listOf("shutdown", "-h", "+2"), DesktopActions.linuxShutdownCommand(90))
    }
}
