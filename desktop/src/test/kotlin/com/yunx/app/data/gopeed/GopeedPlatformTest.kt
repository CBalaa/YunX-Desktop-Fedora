package com.yunx.app.data.gopeed

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Linux 上 Gopeed 官方内核资产名 / 可执行文件名必须与官方命名一致（plan §3.4）。 */
class GopeedPlatformTest {

    @Test
    fun `Linux 资产名使用 linux-amd64`() {
        assumeTrue(Platform.isLinux)
        val name = GopeedKernelProvisioner.assetName("v2.0.0")
        assertEquals("gopeed-web-v2.0.0-linux-amd64.zip", name)
    }

    @Test
    fun `Linux 内核可执行文件无 exe 后缀`() {
        assumeTrue(Platform.isLinux)
        val exe = GopeedEngine.exeFile()
        assertTrue("Linux 内核文件名应为 gopeed: ${exe.name}", exe.name == "gopeed")
        assertTrue("内核应位于 bin/ 下", exe.parentFile.name == "bin")
    }
}
