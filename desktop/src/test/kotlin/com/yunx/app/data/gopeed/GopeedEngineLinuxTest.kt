package com.yunx.app.data.gopeed

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * Gopeed Linux 内核导入的离线单测：验证官方 linux-amd64 包内的无后缀可执行文件能被识别、
 * 解包后补可执行位、空包/缺文件时明确失败；不访问网络（真实引擎启动见 scripts/test-gopeed-linux.sh）。
 */
class GopeedEngineLinuxTest {

    @Test
    fun `导入官方 linux 包_可执行文件无后缀且补执行位`() {
        assumeTrue(Platform.isLinux)
        val tmpDir = createTempDir(prefix = "yunx-gopeed-test")
        try {
            val zip = File(tmpDir, "gopeed-web-v9.9.9-linux-amd64.zip")
            ZipOutputStream(zip.outputStream()).use { out ->
                out.putNextEntry(ZipEntry("gopeed-web-v9.9.9-linux-amd64/gopeed"))
                out.write(ByteArray(64) { it.toByte() })
                out.closeEntry()
            }
            GopeedEngine.uninstall()
            val target = GopeedEngine.installFromArchive(zip)
            assertEquals("Linux 内核文件名必须无 .exe 后缀", "gopeed", target.name)
            assertTrue("内核应写入 bin/ 目录", target.parentFile.name == "bin")
            assertTrue("解包后必须补可执行位", target.canExecute())
            GopeedEngine.syncInstalledState()
            assertTrue("导入后状态应为已安装", GopeedEngine.isInstalled())
        } finally {
            GopeedEngine.uninstall()
            tmpDir.deleteRecursively()
        }
    }

    @Test
    fun `缺可执行文件的压缩包必须明确失败`() {
        assumeTrue(Platform.isLinux)
        val tmpDir = createTempDir(prefix = "yunx-gopeed-bad")
        try {
            val zip = File(tmpDir, "bad.zip")
            ZipOutputStream(zip.outputStream()).use { out ->
                out.putNextEntry(ZipEntry("readme.txt"))
                out.write("no binary".toByteArray())
                out.closeEntry()
            }
            val consumed = runCatching { GopeedEngine.installFromArchive(zip) }
            assertTrue("缺 gopeed 时不应静默成功", consumed.isFailure)
            assertTrue("错误信息应包含 gopeed", consumed.exceptionOrNull()?.message?.contains("gopeed") == true)
            assertFalse(GopeedEngine.isInstalled())
        } finally {
            GopeedEngine.uninstall()
            tmpDir.deleteRecursively()
        }
    }
}
