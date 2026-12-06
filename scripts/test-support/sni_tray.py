#!/usr/bin/env python3
"""StatusNotifierItem 托盘 helper（python3-dbus 持久连接）。

被 Java 应用作为子进程启动：own org.kde.StatusNotifierItem-<pid>-1，向
org.kde.StatusNotifierWatcher 注册；提供 com.canonical.dbusmenu 菜单。
点击/菜单事件以 JSON 行输出到 stdout（Java 读取并触发窗口唤醒/退出）。
"""

import json
import os
import signal
import sys

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GdkPixbuf, GLib

ICON_NAME = "yunx-desktop"
TITLE = "云析 YunX-Desktop"
MENU_SHOW = 1
MENU_QUIT = 2


def build_icon_pixmap(path):
    if not path:
        return dbus.Array([], signature="(iiay)")
    try:
        pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(path), 22, 22, True)
        width = pixbuf.get_width()
        height = pixbuf.get_height()
        channels = pixbuf.get_n_channels()
        rowstride = pixbuf.get_rowstride()
        pixels = pixbuf.get_pixels()
        data = []
        for y in range(height):
            for x in range(width):
                offset = y * rowstride + x * channels
                r = pixels[offset]
                g = pixels[offset + 1]
                b = pixels[offset + 2]
                a = pixels[offset + 3] if channels == 4 else 255
                # SNI ARGB32：按网络字节序 A,R,G,B
                data.extend([a, r, g, b])
        return dbus.Array(
            [dbus.Struct((dbus.Int32(width), dbus.Int32(height), dbus.Array(data, signature="y")), signature="iiay")],
            signature="(iiay)",
        )
    except Exception as exc:
        print("IconPixmap build failed: " + repr(exc), file=sys.stderr)
        return dbus.Array([], signature="(iiay)")


def emit(payload):
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


class Menu(dbus.service.Object):
    def __init__(self, bus, path):
        super().__init__(bus, path)
        self.revision = 1

    def _item_props(self, item_id):
        if item_id == 0:
            return {"children-display": dbus.String("submenu")}
        if item_id == MENU_SHOW:
            return {"label": dbus.String("显示主窗口"), "enabled": dbus.Boolean(True)}
        if item_id == MENU_QUIT:
            return {"label": dbus.String("退出"), "enabled": dbus.Boolean(True)}
        return {}

    def _children(self):
        return [MENU_SHOW, MENU_QUIT]

    @dbus.service.method("com.canonical.dbusmenu", in_signature="iias", out_signature="u(ia{sv}av)")
    def GetLayout(self, parent_id, recursion_depth, property_names):
        entries = []
        if parent_id == 0:
            entries.append(
                dbus.Struct(
                    (
                        dbus.Int32(0),
                        dbus.Dictionary(self._item_props(0), signature="sv"),
                        dbus.Array([], signature="v"),
                    ),
                    signature="ia{sv}av",
                )
            )
            for item_id in self._children():
                entries.append(
                    dbus.Struct(
                        (
                            dbus.Int32(item_id),
                            dbus.Dictionary(self._item_props(item_id), signature="sv"),
                            dbus.Array([], signature="v"),
                        ),
                        signature="ia{sv}av",
                    )
                )
        return dbus.UInt32(self.revision), dbus.Struct(
            (
                dbus.Int32(0 if parent_id != 0 else 0),
                dbus.Dictionary({}, signature="sv"),
                dbus.Array([], signature="v"),
            ),
            signature="ia{sv}av",
        ) if False else dbus.Struct(
            (dbus.Int32(0), dbus.Dictionary({}, signature="sv"), dbus.Array(entries, signature="(ia{sv}av)")),
            signature="ia{sv}av",
        )

    @dbus.service.method("com.canonical.dbusmenu", in_signature="aias", out_signature="a(ia{sv})")
    def GetGroupProperties(self, ids, property_names):
        result = []
        for item_id in ids:
            if item_id in (0, MENU_SHOW, MENU_QUIT):
                result.append(dbus.Struct((dbus.Int32(item_id), dbus.Dictionary(self._item_props(item_id), signature="sv")), signature="ia{sv}"))
        return dbus.Array(result, signature="(ia{sv})")

    @dbus.service.method("com.canonical.dbusmenu", in_signature="isvu", out_signature="")
    def Event(self, item_id, event_id, data, timestamp):
        if str(event_id) == "clicked":
            if int(item_id) == MENU_SHOW:
                emit({"event": "show"})
            elif int(item_id) == MENU_QUIT:
                emit({"event": "quit"})

    @dbus.service.method("com.canonical.dbusmenu", in_signature="", out_signature="")
    def AboutToShow(self, item_id):
        pass

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="ss", out_signature="v")
    def Get(self, interface, prop):
        if interface == "com.canonical.dbusmenu":
            if prop == "Version":
                return dbus.UInt32(3)
            if prop == "Status":
                return dbus.String("normal")
            if prop == "TextDirection":
                return dbus.String("ltr")
        raise dbus.exceptions.DBusException("Unknown property " + prop)

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface == "com.canonical.dbusmenu":
            return dbus.Dictionary({"Version": dbus.UInt32(3), "Status": dbus.String("normal"), "TextDirection": dbus.String("ltr")}, signature="sv")
        return dbus.Dictionary({}, signature="sv")


class SniItem(dbus.service.Object):
    def __init__(self, bus, path, menu_path, icon_path=None):
        super().__init__(bus, path)
        self.menu_path = menu_path
        self.icon_pixmap = build_icon_pixmap(icon_path)

    def _props(self):
        return {
            "Category": dbus.String("ApplicationStatus"),
            "Id": dbus.String("yunx-desktop"),
            "Title": dbus.String(TITLE),
            "Status": dbus.String("Active"),
            "IconName": dbus.String(ICON_NAME),
            "Menu": dbus.ObjectPath(self.menu_path),
            "ItemIsMenu": dbus.Boolean(True),
            "IconPixmap": self.icon_pixmap,
            "ToolTip": dbus.Struct((dbus.String(ICON_NAME), dbus.Array([], signature="(iiay)"), dbus.String(TITLE), dbus.String("云析下载")), signature="sa(iiay)ss"),
        }

    @dbus.service.method("org.kde.StatusNotifierItem", in_signature="ii", out_signature="")
    def Activate(self, x, y):
        emit({"event": "show"})

    @dbus.service.method("org.kde.StatusNotifierItem", in_signature="ii", out_signature="")
    def SecondaryActivate(self, x, y):
        emit({"event": "show"})

    @dbus.service.method("org.kde.StatusNotifierItem", in_signature="ii", out_signature="")
    def ContextMenu(self, x, y):
        emit({"event": "context-menu"})

    @dbus.service.method("org.kde.StatusNotifierItem", in_signature="is", out_signature="")
    def Scroll(self, delta, orientation):
        pass

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="ss", out_signature="v")
    def Get(self, interface, prop):
        if interface == "org.kde.StatusNotifierItem":
            if prop in self._props():
                return self._props()[prop]
        raise dbus.exceptions.DBusException("Unknown property " + prop)

    @dbus.service.method("org.freedesktop.DBus.Properties", in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface == "org.kde.StatusNotifierItem":
            return dbus.Dictionary(self._props(), signature="sv")
        return dbus.Dictionary({}, signature="sv")


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    service_name = "org.kde.StatusNotifierItem-" + str(os.getpid()) + "-1"
    bus_name = dbus.service.BusName(service_name, bus)
    menu = Menu(bus, "/MenuBar")
    icon_path = sys.argv[1] if len(sys.argv) > 1 else None
    item = SniItem(bus, "/StatusNotifierItem", "/MenuBar", icon_path)
    watcher = bus.get_object("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher")
    watcher_iface = dbus.Interface(watcher, "org.kde.StatusNotifierWatcher")
    watcher_iface.RegisterStatusNotifierItem(dbus.String(service_name))
    emit({"event": "ready", "service": service_name})
    signal.signal(signal.SIGTERM, lambda *_: loop.quit())
    signal.signal(signal.SIGINT, lambda *_: loop.quit())
    GLib.MainLoop().run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
