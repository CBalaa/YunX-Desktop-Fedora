#!/usr/bin/env python3
"""最小 mock XDG Desktop Portal：实现 FileChooser.Open/SaveFile 并延时发出成功 Response。"""

import sys

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

FILE_URI = sys.argv[1] if len(sys.argv) > 1 else "file:///tmp/portal-ok.txt"


class Portal(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, "/org/freedesktop/portal/desktop")

    @dbus.service.method(
        "org.freedesktop.portal.FileChooser",
        in_signature="ssa{sv}",
        out_signature="o",
        sender_keyword="sender",
    )
    def Open(self, parent, title, options, sender=None):
        return self._schedule(sender, options)

    @dbus.service.method(
        "org.freedesktop.portal.FileChooser",
        in_signature="ssa{sv}",
        out_signature="o",
        sender_keyword="sender",
    )
    @dbus.service.method(
        "org.freedesktop.portal.FileChooser",
        in_signature="ssa{sv}",
        out_signature="o",
        sender_keyword="sender",
    )
    def OpenFile(self, parent, title, options, sender=None):
        return self._schedule(sender, options)

    @dbus.service.method(
        "org.freedesktop.portal.FileChooser",
        in_signature="ssa{sv}",
        out_signature="o",
        sender_keyword="sender",
    )
    def SaveFile(self, parent, title, options, sender=None):
        return self._schedule(sender, options)

    def _schedule(self, sender, options):
        token = str(options.get("handle_token", "yunx-token"))
        sender_part = sender[1:].replace(".", "_")
        path = "/org/freedesktop/portal/desktop/request/" + sender_part + "/" + token
        GLib.timeout_add(800, self._respond, sender, path)
        return dbus.ObjectPath(path)

    def _respond(self, sender, path):
        message = dbus.lowlevel.SignalMessage(path, "org.freedesktop.portal.Request", "Response")
        message.append(0, signature="u")
        message.append({"uris": [FILE_URI]}, signature="a{sv}")
        self.connection.send_message(message)
        return False


dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
bus_name = dbus.service.BusName("org.freedesktop.portal.Desktop", bus)
portal = Portal(bus)
print("mock portal ready " + FILE_URI, flush=True)
GLib.MainLoop().run()
