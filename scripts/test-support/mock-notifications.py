#!/usr/bin/env python3
"""Mock Freedesktop 通知守护：记录 notify-send 发出的通知（测试 LinuxNotifications 用）。"""

import sys
import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

OUT = sys.argv[1] if len(sys.argv) > 1 else "/tmp/notifications.log"


class Notifications(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, "/org/freedesktop/Notifications")
        self.next_id = 1

    @dbus.service.method("org.freedesktop.Notifications", in_signature="susssasa{sv}i", out_signature="u")
    def Notify(self, app_name, replaces_id, app_icon, summary, body, actions, hints, expire_timeout):
        with open(OUT, "a", encoding="utf-8") as handle:
            handle.write(str(app_name) + "\t" + str(summary) + "\t" + str(body) + "\n")
        notification_id = self.next_id
        self.next_id += 1
        return dbus.UInt32(notification_id)

    @dbus.service.method("org.freedesktop.Notifications", in_signature="u", out_signature="")
    def CloseNotification(self, notification_id):
        pass

    @dbus.service.method("org.freedesktop.Notifications", in_signature="", out_signature="as")
    def GetCapabilities(self):
        return dbus.Array(["body"], signature="s")

    @dbus.service.method("org.freedesktop.Notifications", in_signature="", out_signature="ssss")
    def GetServerInformation(self):
        return (dbus.String("mock-notifications"), dbus.String("yunx"), dbus.String("1.0"), dbus.String("1.2"))


dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
name = dbus.service.BusName("org.freedesktop.Notifications", bus)
daemon = Notifications(bus)
print("mock notifications ready", flush=True)
GLib.MainLoop().run()
