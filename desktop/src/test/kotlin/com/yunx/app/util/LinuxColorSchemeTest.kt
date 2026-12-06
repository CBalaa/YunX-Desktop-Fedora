package com.yunx.app.util

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LinuxColorSchemeTest {

    @Test
    fun parsesLightDarkAndDefault() {
        assertEquals(false, LinuxColorScheme.parseColorScheme("(<uint32 0>,)"))
        assertEquals(true, LinuxColorScheme.parseColorScheme("(<uint32 1>,)"))
        assertNull(LinuxColorScheme.parseColorScheme("(<uint32 2>,)"))
    }

    @Test
    fun parsesSettingChangedForColorSchemeOnly() {
        assertEquals(false, LinuxColorScheme.parseSettingChanged("... org.freedesktop.portal.Settings.SettingChanged (('org.freedesktop.appearance', 'color-scheme', <uint32 0>))"))
        assertEquals(true, LinuxColorScheme.parseSettingChanged("... SettingChanged (('org.freedesktop.appearance', 'color-scheme', <uint32 1>))"))
        assertNull(LinuxColorScheme.parseSettingChanged("... SettingChanged (('org.freedesktop.appearance', 'color-scheme', <uint32 2>))"))
        assertNull(LinuxColorScheme.parseSettingChanged("... SettingChanged (('org.freedesktop.appearance', 'accent-color', <uint32 1>))"))
        assertNull(LinuxColorScheme.parseSettingChanged("... SettingChanged (('org.gnome.desktop.interface', 'color-scheme', <uint32 1>))"))
        assertNull(LinuxColorScheme.parseSettingChanged("noise"))
    }

    @Test
    fun returnsNullForUnexpectedOutput() {
        assertNull(LinuxColorScheme.parseColorScheme(""))
        assertNull(LinuxColorScheme.parseColorScheme("Error: ..."))
        assertNull(LinuxColorScheme.parseColorScheme("(<uint32 9>,)"))
    }
}
