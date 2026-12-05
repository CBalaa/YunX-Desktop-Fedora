package com.yunx.app.platform

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * Secret Service 的**降级契约**：不可用时只返回 false/null，绝不抛异常、绝不伪造"已保护"。
 * 容器/Xvfb 环境没有密钥环（这正是要覆盖的场景）；有密钥环的桌面上也只做幂等断言。
 */
class SecretServiceTest {

    @Test
    fun `可用性探测稳定且不抛异常`() {
        assumeTrue(Platform.isLinux)
        assertEquals("同一进程内探测结果必须稳定", SecretService.isAvailable(), SecretService.isAvailable())
    }

    @Test
    fun `不存在或不可用时查询返回 null`() {
        assumeTrue(Platform.isLinux)
        assertNull("未知条目必须返回 null 而不是抛异常", SecretService.lookup("does-not-exist"))
    }
}
