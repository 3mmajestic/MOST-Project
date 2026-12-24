#!/usr/bin/env python3
"""The window, the tray icon and the start of the built Linux app.

Run inside a private session bus and X server:
  dbus-run-session -- xvfb-run -a python3 linux/app/test/shell_test.py <program>
It plays the desktop's side of the tray itself and uses settings of its own.
"""
import ctypes
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time

from gi.repository import Gio, GLib

WATCHER = 'org.kde.StatusNotifierWatcher'
WATCHER_XML = f'''<node><interface name="{WATCHER}">
<method name="RegisterStatusNotifierItem"><arg type="s" direction="in"/></method>
<property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
</interface></node>'''
MENU = 'com.canonical.dbusmenu'

program = os.path.abspath(sys.argv[1])
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
items = []
host = True


def called(_bus, sender, _path, _interface, _method, arguments, call):
    items.append((sender, arguments.unpack()[0]))
    call.return_value(None)


bus.register_object('/StatusNotifierWatcher', Gio.DBusNodeInfo.new_for_xml(WATCHER_XML).interfaces[0],
                    called, lambda *_: GLib.Variant('b', host), None)


def desktop(shows_tray):
    method, arguments = ('RequestName', GLib.Variant('(su)', (WATCHER, 0))) if shows_tray \
        else ('ReleaseName', GLib.Variant('(s)', (WATCHER,)))
    bus.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', method,
                  arguments, None, Gio.DBusCallFlags.NONE, 5000)


def wait(what, check, seconds=20):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        GLib.MainContext.default().iteration(False)
        value = check()
        if value:
            print('ok:', what, flush=True)
            return value
        time.sleep(0.02)
    sys.exit(f'FAILED: {what}')


def windows():
    found = subprocess.run(['xdotool', 'search', '--onlyvisible', '--name', '^Flit$'],
                           capture_output=True, text=True).stdout.split()
    return [int(w) for w in found]


x11 = ctypes.CDLL('libX11.so.6')
x11.XOpenDisplay.restype = ctypes.c_void_p
x11.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
x11.XInternAtom.restype = ctypes.c_ulong
x11.XSendEvent.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_long, ctypes.c_void_p]
x11.XFlush.argtypes = [ctypes.c_void_p]
display = x11.XOpenDisplay(None)


def press_close(window):
    """What a window manager sends when the x button is pressed."""
    event = (ctypes.c_long * 24)()
    event[0], event[4] = 33, window  # ClientMessage
    event[5], event[6] = x11.XInternAtom(display, b'WM_PROTOCOLS', 0), 32
    event[7] = x11.XInternAtom(display, b'WM_DELETE_WINDOW', 0)
    x11.XSendEvent(display, window, 0, 0, event)
    x11.XFlush(display)


def call(owner, path, interface, method, arguments):
    # Without blocking: the app may be asking this script something meanwhile.
    result = []
    bus.call(owner, path, interface, method, arguments, None, Gio.DBusCallFlags.NONE, 5000, None,
             lambda source, reply: result.append(source.call_finish(reply)))
    wait(method, lambda: result)
    return result[0].unpack()


def start(environment):
    return subprocess.Popen([program], env=environment)


def closed(process, what):
    wait(what, lambda: process.poll() is not None)
    if process.returncode != 0:
        sys.exit(f'FAILED: exit code {process.returncode}')


with tempfile.TemporaryDirectory() as home:
    environment = {**os.environ, 'XDG_DATA_HOME': f'{home}/data', 'XDG_CACHE_HOME': f'{home}/cache'}
    settings = pathlib.Path(home, 'data/most/shared_preferences.json')
    settings.parent.mkdir(parents=True)
    version = subprocess.run([str(pathlib.Path(__file__).parents[1] / 'version.sh'), 'version'],
                             capture_output=True, text=True, check=True).stdout.strip()
    settings.write_text(json.dumps({
        'flutter.onboarded': True, 'flutter.autoDiscover': False, 'flutter.language': 'pl',
        'flutter.riskAccepted': version, 'flutter.newsSeen': version,
        'flutter.toTray': True, 'flutter.notices': True}))

    def saved(name):
        try:
            return json.loads(settings.read_text())['flutter.' + name]
        except ValueError:
            return None  # The app is writing the file right now.

    desktop(True)
    app = start(environment)
    first = wait('the window opens', windows)[0]
    owner, _ = wait('the tray icon is there', lambda: items)[0]
    path = '/org/ayatana/NotificationItem/pl_majestic_most'
    menu = path + '/Menu'

    def entries():
        # (revision, (id, properties, [(id, properties, children), ...]))
        layout = call(owner, menu, MENU, 'GetLayout', GLib.Variant('(iias)', (0, -1, [])))
        return {child[1].get('label'): child[0] for child in layout[1][2]}

    def choose(label):
        call(owner, menu, MENU, 'Event',
             GLib.Variant('(isvu)', (entries()[label], 'clicked', GLib.Variant('i', 0), 0)))

    names = entries()
    if 'Otwórz Flit' not in names or 'Zakończ Flit' not in names:
        sys.exit(f'FAILED: menu {names}')

    closed(start(environment), 'a second start ends by itself')
    if windows() != [first]:
        sys.exit('FAILED: a second window')

    press_close(first)
    wait('the close button hides the window', lambda: not windows())
    closed(start(environment), 'a second start while hidden ends by itself')
    wait('and shows the window', windows)

    press_close(windows()[0])
    wait('hidden again', lambda: not windows())
    choose('Otwórz Flit')
    wait('the menu shows the window', windows)

    press_close(windows()[0])
    wait('hidden once more', lambda: not windows())
    desktop(False)
    wait('the window returns when the tray goes away', windows)
    if app.poll() is not None:
        sys.exit('FAILED: the app ended')
    desktop(True)
    press_close(windows()[0])
    wait('hidden with the tray back', lambda: not windows())
    host = False
    bus.emit_signal(None, '/StatusNotifierWatcher', WATCHER, 'StatusNotifierHostUnregistered', None)
    wait('the window returns when only the panel goes away', windows)
    host = True
    press_close(windows()[0])
    wait('hidden with the panel back', lambda: not windows())
    choose('Zakończ Flit')
    closed(app, 'the menu ends the app')

    desktop(False)
    app = start(environment)
    wait('the window opens without a tray', windows)
    wait('the tray setting is off again', lambda: saved('toTray') is False)
    wait('and notifications are still on', lambda: saved('notices'))
    press_close(windows()[0])
    closed(app, 'the close button ends the app')
    if (settings.parent.stat().st_mode & 0o777) != 0o700:
        sys.exit('FAILED: the settings folder is open to others')
print('All good.')
