#!/bin/sh
# Installs Keep awake for the current user. No root needed.
set -e
dest="$HOME/.local/share/keep-awake"
apps="$HOME/.local/share/applications"
/usr/bin/python3 -c 'import gi; gi.require_version("Gtk","3.0"); gi.require_version("AppIndicator3","0.1"); from gi.repository import Gtk, AppIndicator3' \
  || { echo "Missing Python GTK or AppIndicator support, nothing installed."; exit 1; }
mkdir -p "$dest/icons" "$apps"
cat > "$dest/keep-awake.py" <<'KEEPAWAKE_EOF'
#!/usr/bin/python3
"""Keep awake: tray toggle that stops the screen from dimming, locking, turning off or sleeping."""
import os
import signal

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("AppIndicator3", "0.1")
from gi.repository import AppIndicator3, Gio, GLib, GLibUnix, Gtk

HERE = os.path.dirname(os.path.abspath(__file__))
APP = ("Keep awake", "Kept awake by the user")
SERVICES = (
    ("org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver", "org.freedesktop.ScreenSaver"),
    ("org.freedesktop.PowerManagement", "/org/freedesktop/PowerManagement/Inhibit",
     "org.freedesktop.PowerManagement.Inhibit"),
)


class KeepAwake(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="local.keepawake")  # gives single instance
        self.cookies = []
        self.indicator = None

    def do_startup(self):
        Gtk.Application.do_startup(self)
        # Inhibitions are tied to this connection, so they vanish if the app dies.
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        self.indicator = AppIndicator3.Indicator.new(
            "keep-awake", "keep-awake-off", AppIndicator3.IndicatorCategory.APPLICATION_STATUS)
        self.indicator.set_icon_theme_path(os.path.join(HERE, "icons"))
        self.indicator.set_title("Keep awake: off")
        self.indicator.set_status(AppIndicator3.IndicatorStatus.ACTIVE)

        menu = Gtk.Menu()
        self.toggle = Gtk.CheckMenuItem(label="Keep screen on")
        self.toggle.connect("toggled", self.on_toggled)
        quit_item = Gtk.MenuItem(label="Quit")
        quit_item.connect("activate", lambda *_: self.quit())
        for item in (self.toggle, Gtk.SeparatorMenuItem(), quit_item):
            menu.append(item)
        menu.show_all()
        self.indicator.set_menu(menu)

        for sig in (signal.SIGINT, signal.SIGTERM):
            GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, sig, self.quit)
        self.hold()

    def do_activate(self):
        pass

    def call(self, service, method, args, reply=None):
        name, path, iface = service
        return self.bus.call_sync(name, path, iface, method, args, reply,
                                  Gio.DBusCallFlags.NONE, 5000, None)

    def release_all(self):
        for service, cookie in self.cookies:
            try:
                self.call(service, "UnInhibit", GLib.Variant("(u)", (cookie,)))
            except GLib.Error as e:
                print(f"UnInhibit failed: {e.message}")
        self.cookies = []

    def on_toggled(self, item):
        on = item.get_active()
        if on:
            try:
                for service in SERVICES:
                    result = self.call(service, "Inhibit", GLib.Variant("(ss)", APP),
                                       GLib.VariantType("(u)"))
                    self.cookies.append((service, result.unpack()[0]))
            except GLib.Error as e:
                print(f"Inhibit failed: {e.message}")
                item.set_active(False)  # never show "on" when it is not
                return
        else:
            self.release_all()
        state = "on" if on else "off"
        self.indicator.set_icon_full("keep-awake-on" if on else "keep-awake-off", f"Keep awake: {state}")
        self.indicator.set_title(f"Keep awake: {state}")


if __name__ == "__main__":
    KeepAwake().run()
KEEPAWAKE_EOF
cat > "$dest/icons/keep-awake-on.svg" <<'KEEPAWAKE_EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="22" height="22" viewBox="0 0 22 22">
<path d="M4 9h11v6a4 4 0 0 1-4 4H8a4 4 0 0 1-4-4z" fill="#ff9f1c"/>
<path d="M15 10.5h1a2.5 2.5 0 0 1 0 5h-1" fill="none" stroke="#ff9f1c" stroke-width="1.6"/>
<path d="M7 7c-1.5-1.500 1.500-2.500 0-4.500M12 7c-1.500-1.500 1.500-2.500 0-4.500" fill="none" stroke="#ff9f1c" stroke-width="1.5" stroke-linecap="round"/>
</svg>
KEEPAWAKE_EOF
cat > "$dest/icons/keep-awake-off.svg" <<'KEEPAWAKE_EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="22" height="22" viewBox="0 0 22 22">
<path d="M4 9h11v6a4 4 0 0 1-4 4H8a4 4 0 0 1-4-4z" fill="#8a8f94"/>
<path d="M15 10.5h1a2.5 2.5 0 0 1 0 5h-1" fill="none" stroke="#8a8f94" stroke-width="1.6"/>
</svg>
KEEPAWAKE_EOF
chmod +x "$dest/keep-awake.py"
cat > "$apps/keep-awake.desktop" <<EOT
[Desktop Entry]
Type=Application
Name=Keep awake
Comment=Keep the screen on
Exec="$dest/keep-awake.py"
Icon=$dest/icons/keep-awake-on.svg
Categories=Utility;
Terminal=false
EOT
echo "Installed. Start 'Keep awake' from the application menu."
