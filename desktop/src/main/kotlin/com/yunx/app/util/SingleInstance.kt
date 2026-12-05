package com.yunx.app.util

import com.sun.jna.platform.win32.User32
import com.sun.jna.platform.win32.WinUser
import com.yunx.app.AppContext
import com.yunx.app.platform.Platform
import com.yunx.app.platform.XdgDirs
import java.io.File
import java.io.RandomAccessFile
import java.net.StandardProtocolFamily
import java.net.UnixDomainSocketAddress
import java.nio.ByteBuffer
import java.nio.channels.FileLock
import java.nio.channels.ServerSocketChannel
import java.nio.channels.SocketChannel
import java.nio.file.Files

/**
 * 单实例保护：同一份数据目录只允许一个进程在跑。
 *
 * 为什么需要：两个实例会共用同一个数据目录，其中 **CEF 的用户数据目录（cache/jcef）也会撞车**。
 * Chromium 是单例进程模型，第二个实例抢不到 profile 锁时会走它自己的「已有实例」处理，
 * 实测后果是第一个实例的渲染 / 网络子进程被杀（jcef.log 里能看到 Tab Killed、Network service crashed），
 * 个别机器上还会被 Chromium 反向拉起系统里注册的浏览器（那个浏览器自己的启动命令若带
 * --no-sandbox，就会看到「不受支持的命令行标记」提示条）。
 *
 * 做法：
 * - Windows：数据目录上对 `yunx-instance.lock` 加独占文件锁，第二个实例用 FindWindow 唤醒已有窗口（保持上游行为）；
 * - Linux（ADR-009）：锁放 `$XDG_RUNTIME_DIR/yunx-desktop.lock`，第二个实例连 `$XDG_RUNTIME_DIR/yunx-desktop.sock`
 *   发一条 activate 消息，第一个实例收到后把主窗口还原到前台（不依赖 X11/Wayland 专用 API）。
 *
 * 文件锁由操作系统在进程退出时自动释放；socket 残留文件在下次启动（持锁成功后）清理。
 */
object SingleInstance {

    private const val TAG = "YunX-SingleInstance"

    /** 主窗口标题：与 Main.kt 里 Compose Window(title = ...) 保持一致 */
    private const val WINDOW_TITLE = "云析 YunX-Desktop"

    private const val ACTIVATE_MESSAGE = "activate"

    private var holder: RandomAccessFile? = null
    private var lock: FileLock? = null

    @Volatile
    private var server: ServerSocketChannel? = null

    @Volatile
    private var listenerClosed = false

    private var listenerThread: Thread? = null

    /** 单实例锁文件：Linux 放 XDG_RUNTIME_DIR（会话级），Windows 放数据目录（保持上游行为） */
    private fun lockFile(): File {
        if (!Platform.isLinux) return File(AppContext.dataDir, "yunx-instance.lock")
        val runtime = XdgDirs.runtimeDir
        runtime.mkdirs()
        return if (runtime.isDirectory) File(runtime, "yunx-desktop.lock")
        else File(AppContext.dataDir, "yunx-instance.lock")
    }

    /** Linux 本地唤醒 socket 路径（Windows 返回 null） */
    private fun socketFile(): File? = if (Platform.isLinux) File(XdgDirs.runtimeDir, "yunx-desktop.sock") else null

    /**
     * 尝试成为唯一实例。
     * @return true = 本进程是第一个实例，继续启动；false = 已有实例在跑，调用方应退出
     */
    fun acquire(): Boolean {
        val file = lockFile()
        return try {
            file.parentFile?.mkdirs()
            val raf = RandomAccessFile(file, "rw")
            val acquired = raf.channel.tryLock()
            if (acquired == null) {
                raf.close()
                false
            } else {
                holder = raf
                lock = acquired
                true
            }
        } catch (t: Throwable) {
            // 锁文件不可用（权限 / 被占用）时宁可放行：不能因为保护机制让应用起不来
            Log.w(TAG, "单实例锁不可用，按多实例放行: ${t.message}")
            true
        }
    }

    /**
     * 第一个实例启动后调用（Linux）：监听本地 socket，收到第二个实例的 activate 后
     * 通过 [WindowActivation] 唤醒主窗口。Windows 不做任何事（保持 FindWindow 方案）。
     */
    fun startActivationListener() {
        if (!Platform.isLinux) return
        val file = socketFile() ?: return
        val path = file.toPath()
        runCatching { Files.createDirectories(path.parent) }
            .onFailure { Log.w(TAG, "创建 socket 目录失败：${it.message}") }
        // 本进程已持锁成功 —— 残留 socket 一定是上次异常退出留下的，直接删
        runCatching { Files.deleteIfExists(path) }
            .onFailure { Log.w(TAG, "清理残留 socket 失败：${it.message}") }

        val thread = Thread({
            try {
                // ★ 必须显式指定 UNIX 协议族：默认 ServerSocketChannel 是 INET 族，绑定 Unix 地址会抛
                //   UnsupportedAddressTypeException（message 为 null，很容易误判成"莫名失败"）
                val channel = ServerSocketChannel.open(StandardProtocolFamily.UNIX)
                channel.bind(UnixDomainSocketAddress.of(path))
                server = channel
                Log.i(TAG, "单实例唤醒 socket 已监听：${path}")
                while (true) {
                    val client = channel.accept()
                    client.use { ch ->
                        val buf = ByteBuffer.allocate(64)
                        runCatching { ch.read(buf) }
                        buf.flip()
                        val text = Charsets.UTF_8.decode(buf).toString()
                        if (text.contains(ACTIVATE_MESSAGE)) {
                            Log.i(TAG, "收到第二个实例的窗口唤醒请求")
                            WindowActivation.request()
                        }
                    }
                }
            } catch (t: Throwable) {
                if (listenerClosed || Thread.currentThread().isInterrupted) {
                    Log.i(TAG, "单实例唤醒监听已停止")
                } else {
                    Log.w(TAG, "单实例唤醒监听异常退出：$t")
                }
            }
        }, "yunx-activation-listener")
        thread.isDaemon = true
        listenerThread = thread
        thread.start()
    }

    /** 进程退出前调用：关闭监听、清理 socket 文件（锁由 JVM/OS 释放） */
    fun dispose() {
        listenerClosed = true
        runCatching { server?.close() }
        listenerThread?.interrupt()
        socketFile()?.let { runCatching { Files.deleteIfExists(it.toPath()) } }
    }

    /**
     * 把已有实例的主窗口还原并拉到前台（第二个实例启动时调用）。
     * Windows：FindWindow + ShowWindow/SetForegroundWindow，找不到窗口时短暂重试；
     * Linux：连本地 socket 发 activate，第二个实例启动时第一个实例可能还在初始化，故重试等待。
     */
    fun focusExistingWindow() {
        if (Platform.isLinux) {
            focusViaSocket()
            return
        }
        repeat(6) { attempt ->
            val hwnd = runCatching { User32.INSTANCE.FindWindow(null, WINDOW_TITLE) }.getOrNull()
            if (hwnd != null) {
                runCatching {
                    if (!User32.INSTANCE.IsWindowVisible(hwnd)) {
                        User32.INSTANCE.ShowWindow(hwnd, WinUser.SW_SHOW)
                    }
                    User32.INSTANCE.ShowWindow(hwnd, WinUser.SW_RESTORE)
                    User32.INSTANCE.SetForegroundWindow(hwnd)
                }
                Log.i(TAG, "已有实例在运行，已还原其窗口")
                return
            }
            if (attempt < 5) Thread.sleep(200L)
        }
        Log.w(TAG, "已有实例在运行，但没找到主窗口（可能仍在启动）")
    }

    /** Linux：向第一个实例的 socket 发送唤醒消息（socket 尚未就绪时最多等 10 秒） */
    private fun focusViaSocket() {
        val file = socketFile() ?: return
        val path = UnixDomainSocketAddress.of(file.toPath())
        for (attempt in 0 until 50) {
            try {
                SocketChannel.open(path).use { ch ->
                    ch.write(ByteBuffer.wrap("activate\n".toByteArray(Charsets.UTF_8)))
                }
                Log.i(TAG, "已有实例在运行，已发送窗口唤醒请求")
                return
            } catch (t: Throwable) {
                if (attempt == 49) {
                    Log.w(TAG, "唤醒已有实例失败（socket 不可用，可能仍在启动）：${t.message}")
                } else {
                    Thread.sleep(200L)
                }
            }
        }
    }
}
