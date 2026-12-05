package com.yunx.app.util

import com.yunx.app.platform.Platform

/** 下载期间阻止系统休眠的平台分发：Windows 用 SetThreadExecutionState，Linux 用 systemd-inhibit。 */
object SystemKeepAwake {
    fun acquire() {
        if (Platform.isLinux) LinuxKeepAwake.acquire() else WindowsKeepAwake.acquire()
    }

    fun release() {
        if (Platform.isLinux) LinuxKeepAwake.release() else WindowsKeepAwake.release()
    }
}
