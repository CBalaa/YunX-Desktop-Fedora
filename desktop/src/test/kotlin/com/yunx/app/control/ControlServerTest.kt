package com.yunx.app.control

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.net.StandardProtocolFamily
import java.net.UnixDomainSocketAddress
import java.nio.ByteBuffer
import java.nio.channels.SocketChannel

/**
 * 控制接口协议单测：验证 status/tasks/add 参数校验/未知命令，且不依赖 UI/窗口。
 * 通过真实 Unix socket 往返，覆盖 ControlServer 的监听、解析与响应格式。
 */
class ControlServerTest {

    @Test
    fun `控制协议_基础命令与输入校验`() {
        assumeTrue(Platform.isLinux)
        val calls = mutableListOf<String>()
        val controller = object : ControlServer.Controller {
            override fun statusJson(): String = "{\"running\":true,\"marker\":\"test\"}"
            override fun tasksJson(): String = "[]"
            override fun addLink(url: String, saveDir: String): String {
                calls += url
                return "{\"id\":42}"
            }
            override fun pause(id: Long): Boolean = false
            override fun resume(id: Long): Boolean = false
            override fun pauseAll(): Int = 0
            override fun resumeAll(): Int = 0
            override fun openDownloadDir(): Boolean = false
        }
        ControlServer.attach(controller)
        ControlServer.start()
        try {
            assertEquals("{\"running\":true,\"marker\":\"test\"}", callWithRetry("status"))
            assertEquals("[]", callWithRetry("tasks"))
            assertEquals("error: unknown command", callWithRetry("nope"))
            assertEquals("error: missing task id", callWithRetry("pause abc"))
            assertEquals(
                "error: only http/https, magnet:, ed2k: or existing .torrent file inputs are accepted",
                callWithRetry("add file:///etc/passwd")
            )
            assertEquals("{\"id\":42}", callWithRetry("add https://example.com/a.bin"))
            assertTrue("add 应把 URL 交给控制器", "https://example.com/a.bin" in calls)
        } finally {
            ControlServer.stop()
            ControlServer.detach(controller)
        }
    }

    private fun callWithRetry(command: String): String {
        val path = UnixDomainSocketAddress.of(ControlServer.socketFile().toPath())
        var lastError: Throwable? = null
        for (attempt in 0 until 50) {
            try {
                SocketChannel.open(StandardProtocolFamily.UNIX).use { channel ->
                    channel.connect(path)
                    channel.write(ByteBuffer.wrap((command + "\n").toByteArray(Charsets.UTF_8)))
                    val buf = ByteBuffer.allocate(4096)
                    channel.read(buf)
                    buf.flip()
                    return Charsets.UTF_8.decode(buf).toString().trim()
                }
            } catch (t: Throwable) {
                lastError = t
                Thread.sleep(50)
            }
        }
        throw IllegalStateException("控制接口不可用：$lastError")
    }
}
