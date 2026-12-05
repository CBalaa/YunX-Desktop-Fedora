package com.yunx.app.util

import com.yunx.app.platform.Platform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Portal URI → 本地路径转换（不依赖 portal 运行，Linux 专用）。 */
class PortalFileChooserUriTest {

    @Test
    fun fileUriDecoded() {
        assumeTrue(Platform.isLinux)
        assertEquals("/tmp/a b.txt", PortalFileChooser.uriToPath("file:///tmp/a%20b.txt"))
    }

    @Test
    fun invalidUriReturnsNull() {
        assumeTrue(Platform.isLinux)
        assertNull(PortalFileChooser.uriToPath("not a uri"))
    }
}
