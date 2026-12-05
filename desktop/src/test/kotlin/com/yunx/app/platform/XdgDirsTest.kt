package com.yunx.app.platform

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

/**
 * XDG 目录解析的不变量：路径来自规范环境变量/规范回退，且始终位于对应 XDG 根下。
 * 仅 Linux 生效（Windows 不使用 XDG）。
 */
class XdgDirsTest {

    @Test
    fun `应用数据目录位于 XDG_DATA_HOME 下`() {
        assumeTrue(Platform.isLinux)
        val dir = XdgDirs.dataDir("yunx-desktop")
        assertEquals(File(XdgDirs.dataHome, "yunx-desktop"), dir)
        assertTrue("数据目录必须位于 XDG_DATA_HOME", dir.path.startsWith(XdgDirs.dataHome.path))
    }

    @Test
    fun `缓存与配置目录位于对应 XDG 根下`() {
        assumeTrue(Platform.isLinux)
        assertEquals(File(XdgDirs.cacheHome, "yunx-desktop"), XdgDirs.cacheDir("yunx-desktop"))
        assertEquals(File(XdgDirs.configHome, "yunx-desktop"), XdgDirs.configDir("yunx-desktop"))
        assertTrue(XdgDirs.runtimeDir.path.isNotBlank())
    }

    @Test
    fun `偏好根目录被设置为 XDG_CONFIG_HOME 下`() {
        assumeTrue(Platform.isLinux)
        XdgDirs.applyPreferencesRoot()
        val root = System.getProperty("java.util.prefs.userRoot")
        assertTrue("java.util.prefs.userRoot 必须指向 XDG 配置目录", root.startsWith(XdgDirs.configHome.path))
    }
}
