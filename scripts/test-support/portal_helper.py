#!/usr/bin/env python3
"""持久 D-Bus 连接的 XDG Portal 文件选择器 helper。

Java 侧通过单个 argv（JSON）传入请求；本进程保持一条 session bus 连接：
先订阅 Request.Response，再调 FileChooser.OpenFile/SaveFile，等待 Response 后输出 JSON。
解决了 gdbus 一次性连接无法接收 portal 定向 Response 的问题。
"""

import json
import os
import sys

import dbus
import dbus.mainloop.glib
from gi.repository import GLib

REQUEST_TIMEOUT_MS = 300000


def emit(payload):
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def main():
    if len(sys.argv) < 2:
        emit({"error": "missing request json"})
        return 2
    request = json.loads(sys.argv[1])
    mode = request.get("mode", "open")
    title = request.get("title", "Open File")
    save_as = request.get("saveAs")
    multiple = bool(request.get("multiple", False))
    directory = bool(request.get("directory", False))
    filters = request.get("filters", [])

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    unique = bus.get_unique_name().replace(":", "").replace(".", "_")
    token = "yunx" + str(os.getpid())
    predicted_path = "/org/freedesktop/portal/desktop/request/" + unique + "/" + token

    state = {"done": False, "response": None, "uris": []}

    def on_response(response, results):
        state["done"] = True
        state["response"] = int(response)
        uris = results.get("uris", [])
        state["uris"] = [str(u) for u in uris]
        loop.quit()

    bus.add_signal_receiver(
        on_response,
        signal_name="Response",
        dbus_interface="org.freedesktop.portal.Request",
        path=predicted_path,
    )

    options = dbus.Dictionary({}, signature="sv")
    options["handle_token"] = dbus.String(token)
    if save_as is not None:
        options["current_name"] = dbus.String(save_as)
    else:
        options["multiple"] = dbus.Boolean(multiple)
        options["directory"] = dbus.Boolean(directory)
    if filters:
        dbus_filters = []
        for item in filters:
            name = str(item.get("name", ""))
            patterns = [
                dbus.Struct((dbus.UInt32(0), dbus.String(str(p))), signature="us")
                for p in item.get("patterns", [])
            ]
            dbus_filters.append(
                dbus.Struct(
                    (dbus.String(name), dbus.Array(patterns, signature="(us)")),
                    signature="sa(us)",
                )
            )
        options["filters"] = dbus.Array(dbus_filters, signature="(sa(us))")

    portal = bus.get_object(
        "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop"
    )
    chooser = dbus.Interface(portal, "org.freedesktop.portal.FileChooser")
    method = chooser.SaveFile if save_as is not None else chooser.OpenFile
    loop = GLib.MainLoop()

    try:
        handle = method("", title, options)
    except Exception as exc:  # noqa: BLE001
        emit({"error": "portal call failed: " + str(exc)})
        return 1

    timer = GLib.timeout_add(REQUEST_TIMEOUT_MS, lambda: (loop.quit() or False))
    loop.run()
    GLib.source_remove(timer)

    if not state["done"]:
        emit({"error": "portal response timeout", "handle": str(handle)})
        return 1
    emit({"response": state["response"], "uris": state["uris"]})
    return 0


if __name__ == "__main__":
    sys.exit(main())
