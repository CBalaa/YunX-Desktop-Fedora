#!/usr/bin/env python3
"""Mock XDG Portal Settings（测试 LinuxColorScheme Read/SettingChanged 用）。"""

import sys
import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib


class Settings(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, "/org/freedesktop/portal/desktop")

    @dbus.service.method("org.freedesktop.portal.Settings", in_signature="ss", out_signature="v")
    def Read(self, namespace, key):
        if namespace == "org.freedesktop.appearance" and key == "color-scheme":
            return dbus.UInt32(1)
        raise dbus.exceptions.DBusException("Unknown setting " + namespace + "/" + key)

    @dbus.service.signal("org.freedesktop.portal.Settings", signature="ssv")
    def SettingChanged(self, namespace, key, value):
        pass

    def emit_color_scheme(self):
        self.SettingChanged("org.freedesktop.appearance", "color-scheme", dbus.UInt32(1))


dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
name = dbus.service.BusName("org.freedesktop.portal.Desktop", bus)
settings = Settings(bus)
GLib.timeout_add_seconds(1, lambda: (settings.emit_color_scheme() or True))
print("mock portal settings ready", flush=True)
GLib.MainLoop().run()
