package com.yunx.app.platform

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test

/**
 * 机器标识的**稳定性**不变量：同一进程内多次读取必须一致（否则解包主密钥会随机失败）。
 * 跨平台都跑：Windows 读 MachineGuid，Linux 读 /etc/machine-id（或用户级兜底文件）。
 */
class MachineIdentityTest {

    @Test
    fun `机器标识可读且稳定`() {
        val first = MachineIdentity.stableId()
        assertNotNull("受支持系统上应能读到机器标识", first)
        assertEquals("多次读取必须一致", first, MachineIdentity.stableId())
        assertEquals("同一进程内重复读取必须一致", MachineIdentity.stableId(), first)
    }
}
