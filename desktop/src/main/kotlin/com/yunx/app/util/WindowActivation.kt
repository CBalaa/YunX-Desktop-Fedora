package com.yunx.app.util

import java.util.concurrent.CopyOnWriteArrayList

/**
 * 窗口唤醒请求（单实例 / Linux 本地 socket 用）：第二个实例通过 socket 通知第一个实例，
 * 第一个实例注册的监听器负责把主窗口还原到前台。
 *
 * 线程模型：请求可能来自 socket 监听线程（非 UI 线程），监听器实现必须自行切到 UI 线程
 * （Main.kt 里用 SwingUtilities.invokeLater 更新 Compose 状态）。
 */
object WindowActivation {

    private val listeners = CopyOnWriteArrayList<() -> Unit>()

    /** 注册监听器；返回注销函数（Compose DisposableEffect 用） */
    fun register(listener: () -> Unit): () -> Unit {
        listeners += listener
        return { listeners -= listener }
    }

    /** 请求把主窗口还原到前台（无监听器时静默忽略） */
    fun request() {
        listeners.forEach { runCatching { it() } }
    }
}
