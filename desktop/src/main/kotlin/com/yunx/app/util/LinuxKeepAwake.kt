package com.yunx.app.util

import com.yunx.app.platform.Platform
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * 下载期间阻止系统休眠（Linux）：用 `systemd-inhibit` 起一个 block 型抑制进程，
 * 释放时结束该进程。依据 plan §5.7。
 *
 * 没有 systemd/logind（容器、非 systemd 发行版）或 inhibit 失败时只记日志、绝不抛异常：
 * 阻止休眠是增强能力，不能因此让下载失败。
 */
object LinuxKeepAwake {

    private const val TAG = "YunX-KeepAwake"

    private val inhibitExe: String? by lazy { which("systemd-inhibit") }

    @Volatile
    private var process: Process? = null

    @Synchronized
    fun acquire() {
        val running = process?.isAlive == true
        if (running) return
        if (!Platform.isLinux) return
        val exe = inhibitExe
        if (exe == null) {
            Log.i(TAG, "systemd-inhibit 不存在，跳过阻止休眠（不影响下载）")
            return
        }
        runCatching {
            process = ProcessBuilder(
                exe,
                "--what=sleep",
                "--mode=block",
                "--who=YunX-Desktop",
                "--why=下载任务进行中",
                "sleep", "infinity"
            ).redirectErrorStream(true).start().also { proc ->
                // 后台消费输出，避免管道写满阻塞抑制进程
                Thread({
                    runCatching {
                        proc.inputStream.bufferedReader().forEachLine { line ->
                            Log.d(TAG, "systemd-inhibit: $line")
                        }
                    }
                }, "yunx-inhibit-log").apply { isDaemon = true }.start()
            }
            // systemd-inhibit 在没有 logind/权限时会立即退出；短暂等待以区分“真的在抑制”与“启动即失败”
            Thread.sleep(300)
            val proc = process
            if (proc == null || !proc.isAlive) {
                process = null
                Log.w(TAG, "systemd-inhibit 启动后立即退出（无 logind/权限？），本次未阻止休眠")
                return@runCatching
            }
            Log.i(TAG, "已阻止系统休眠（下载进行中）")
        }.onFailure { Log.w(TAG, "启动 systemd-inhibit 失败：${it.message}") }
    }

    @Synchronized
    fun release() {
        val proc = process ?: return
        process = null
        runCatching {
            if (proc.isAlive) {
                proc.destroy()
                if (!proc.waitFor(3, TimeUnit.SECONDS)) proc.destroyForcibly()
            }
            Log.i(TAG, "已恢复系统休眠策略")
        }.onFailure { Log.w(TAG, "结束 systemd-inhibit 失败：${it.message}") }
    }

    private fun which(name: String): String? {
        val path = System.getenv("PATH").orEmpty().split(File.pathSeparator)
        for (dir in path) {
            if (dir.isBlank()) continue
            val file = File(dir, name)
            if (file.isFile && file.canExecute()) return file.absolutePath
        }
        return null
    }
}
