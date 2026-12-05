package com.yunx.app.data.preview

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

/**
 * Linux 上必须能**定位系统 ffmpeg/ffplay**（plan §3.3：系统包优先，缺失才降级）。
 * 容器内装了 ffmpeg-free，因此这里能真实验证 PATH 探测。
 */
class FfplayManagerLinuxTest {

    @Test
    fun `能定位系统 ffmpeg 与 ffplay`() {
        assumeTrue(Platform.isLinux)
        val ffmpeg = FfplayManager.locateFfmpeg(forceRefresh = true)
        assertNotNull("Linux 容器内应能通过 PATH 找到 ffmpeg", ffmpeg)
        assertTrue("ffmpeg 必须是可执行文件", ffmpeg!!.canExecute())
        assertTrue("ffmpeg 路径应指向系统目录或私有目录: ${ffmpeg.absolutePath}", ffmpeg.isFile)
        val ffplay = FfplayManager.locate(forceRefresh = true)
        assertNotNull("Linux 容器内应能通过 PATH 找到 ffplay", ffplay)
        val ffprobe = FfplayManager.locateFfprobe(forceRefresh = true)
        assertNotNull("Linux 容器内应能通过 PATH 找到 ffprobe", ffprobe)
    }

    @Test
    fun `Linux 下不下载 Windows ffmpeg 构建`() {
        assumeTrue(Platform.isLinux)
        // 非 Windows 必须显式失败并给出"用发行版包管理器"的提示，而不是悄悄下载 Windows zip
        val result = kotlinx.coroutines.runBlocking { FfplayManager.download() }
        assertTrue("Linux 下 download() 不应成功", result.isFailure)
        val text = result.exceptionOrNull()?.message.orEmpty()
        assertTrue("失败原因必须说明 Linux 用发行版 ffmpeg：$text", text.contains("发行版") || text.contains("Linux"))
    }

    @Test
    fun `ffplay 命令行在 Linux 不带 Windows 离屏参数`() {
        assumeTrue(Platform.isLinux)
        val exe = FfplayManager.locate(forceRefresh = true) ?: return
        val cmd = FfplayManager.buildCommand(exe, "http://example.com/a.m3u8", emptyMap(), "测试", 0L)
        assertEquals("首个参数必须是 ffplay 路径", exe.absolutePath, cmd.first())
        assertTrue("Linux 不应带 -left 离屏参数", cmd.none { it == "-left" })
        assertTrue("Linux 不应带 -top 离屏参数", cmd.none { it == "-top" })
    }
}
