"""Ctrl+V in the built Linux app with a real X clipboard. By hand, because it
needs python3-gi:
    dbus-run-session -- xvfb-run -a -s '-screen 0 1280x860x24' \\
        python3 linux/app/test/clipboard_check.py PROGRAM [FOLDER FOR SCREENSHOTS]"""
import json, os, pathlib, random, subprocess, sys, tempfile, time
import gi
gi.require_version('Gtk', '3.0'); gi.require_version('Gdk', '3.0')
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk
program = os.path.abspath(sys.argv[1])
root = str(pathlib.Path(__file__).resolve().parents[3])
shots = sys.argv[2] if len(sys.argv) > 2 else None
board = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)

def wait(what, check, seconds=20):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        while GLib.MainContext.default().iteration(False): pass
        value = check()
        if value: print('ok:', what, flush=True); return value
        time.sleep(.02)
    shot('fail')
    sys.exit('FAILED: ' + what)

def idle(seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        GLib.MainContext.default().iteration(False); time.sleep(.01)

def key(k):
    p = subprocess.Popen(['xdotool', 'key', '--clearmodifiers', k]); wait('key ' + k, lambda: p.poll() is not None)

def shot(name):
    idle(1.5)
    if shots is None: return
    w = Gdk.get_default_root_window()
    Gdk.pixbuf_get_from_window(w, 0, 0, w.get_width(), w.get_height()).savev(f'{shots}/{name}.png', 'png', [], [])

class Owner:
    """Offers exact bytes under chosen names, like another program."""
    def __init__(self):
        self.window = Gtk.Invisible(); self.window.connect('selection-get', self.give); self.data = {}
    def give(self, _w, sel, _info, _t):
        name = sel.get_target().name()
        if name in self.data: sel.set(sel.get_target(), 8, self.data[name])
    def offer(self, data):
        self.data = data
        Gtk.selection_clear_targets(self.window, Gdk.SELECTION_CLIPBOARD)
        for n in data: Gtk.selection_add_target(self.window, Gdk.SELECTION_CLIPBOARD, Gdk.atom_intern(n, False), 0)
        Gtk.selection_owner_set(self.window, Gdk.SELECTION_CLIPBOARD, Gdk.CURRENT_TIME)

with tempfile.TemporaryDirectory() as home:
    env = {**os.environ, 'XDG_DATA_HOME': home + '/data', 'XDG_CACHE_HOME': home + '/cache'}
    settings = pathlib.Path(home, 'data/most/shared_preferences.json'); settings.parent.mkdir(parents=True)
    v = subprocess.run([root + '/linux/app/version.sh', 'version'], capture_output=True, text=True, check=True).stdout.strip()
    settings.write_text(json.dumps({'flutter.onboarded': True, 'flutter.autoDiscover': False, 'flutter.language': 'pl',
        'flutter.riskAccepted': v, 'flutter.newsSeen': v, 'flutter.deviceName': 'Laptop'}))
    app = subprocess.Popen([program], env=env)
    win = wait('window', lambda: subprocess.run(['xdotool', 'search', '--onlyvisible', '--name', '^Flit$'], capture_output=True, text=True).stdout.split())[0]
    idle(2); subprocess.run(['xdotool', 'windowfocus', win]); idle(.5)
    pasted = lambda: sorted(pathlib.Path(home, 'cache/most/MOST-zip').glob('paste-*/*.png'), key=lambda p: p.stat().st_mtime)
    owner = Owner()
    # 1. a screenshot tool: PNG bytes as they are, with a marker chunk
    # Noise does not compress: large enough to arrive in parts.
    pb = GdkPixbuf.Pixbuf.new_from_bytes(GLib.Bytes.new(random.Random(1).randbytes(1200 * 900 * 3)), 0, False, 8, 1200, 900, 3600)
    png = pb.save_to_bufferv('png', ['tEXt::Test'], ['marker'])[1]
    owner.offer({'image/png': png}); key('ctrl+v')
    first = wait('the screenshot is saved', pasted)[0]
    idle(.3); assert first.read_bytes() == png, 'bytes changed'
    assert pathlib.Path(home, 'cache/most').stat().st_mode & 0o777 == 0o700
    # 2. a picture that is not PNG
    bmp = pb.scale_simple(300, 200, 2).save_to_bufferv('bmp', [], [])[1]
    owner.offer({'image/bmp': bmp}); idle(1.1); key('ctrl+v')
    second = wait('another kind becomes PNG', lambda: len(pasted()) == 2 and pasted())[1]
    idle(.3); assert second.read_bytes()[:4] == b'\x89PNG'
    # 3. a photo stored on its side, with a note how to turn it
    jpeg = pb.scale_simple(300, 200, 2).save_to_bufferv('jpeg', [], [])[1]
    turn = b'Exif\0\0II*\0\x08\0\0\0\x01\0\x12\x01\x03\0\x01\0\0\0\x06\0\0\0\0\0\0\0'
    jpeg = jpeg[:2] + b'\xff\xe1' + (len(turn) + 2).to_bytes(2, 'big') + turn + jpeg[2:]
    owner.offer({'image/jpeg': jpeg}); idle(1.1); key('ctrl+v')
    third = wait('a photo becomes PNG', lambda: len(pasted()) == 3 and pasted())[2]
    idle(.3); assert third.read_bytes()[16:24] == (200).to_bytes(4, 'big') + (300).to_bytes(4, 'big'), 'not upright'
    # 4. more pixels than allowed: refused before the memory for them is taken
    big = GdkPixbuf.Pixbuf.new(0, False, 8, 9000, 9000); big.fill(0x336699ff)
    owner.offer({'image/jpeg': big.save_to_bufferv('jpeg', [], [])[1]}); del big
    memory = lambda: int(pathlib.Path(f'/proc/{app.pid}/status').read_text().split('VmHWM:')[1].split()[0]) >> 10
    pathlib.Path(f'/proc/{app.pid}/clear_refs').write_text('5')  # the peak starts again from now
    before = memory(); key('ctrl+v'); idle(1.5); shot('clip_large')
    print('the largest picture took', memory() - before, 'MiB', flush=True)
    assert len(pasted()) == 3 and memory() - before < 100, 'decoded before the check'
    # 5. a large GIF called JPEG: as a GIF it would stop the window for a minute,
    # and the next picture would not come in time
    gif = b'GIF89a\1\0\1\0\0\0\0!\xfe' + (b'\xfe' + bytes(254)) * 80000 + b'\0;'
    owner.offer({'image/jpeg': gif}); idle(1.1); key('ctrl+v'); idle(1)
    # 6. web address of an image plus the image
    owner.offer({'text/uri-list': b'https://example.com/a.png\r\n', 'image/png': png}); idle(1.1); key('ctrl+v')
    wait('a web address falls back to the picture', lambda: len(pasted()) == 4)
    # 7. files with odd names, and a folder
    d = pathlib.Path(home, 'pliki'); d.mkdir(); f = d / 'zażółć #1 %20 & co.jpg'; pb.savev(str(f), 'jpeg', [], [])
    owner.offer({'text/uri-list': (GLib.filename_to_uri(str(f)) + '\r\n').encode()}); key('ctrl+v'); idle(1.5)
    shot('clip_start')
    subprocess.run(['xdotool', 'mousemove', '--window', win, '300', '400', 'click', '1']); shot('clip_list')
    # 8. empty, then text
    owner.offer({'application/x-nothing': b'x'}); key('ctrl+v'); shot('clip_none')
    owner.offer({'UTF8_STRING': 'Długa 12, 17:30'.encode(), 'image/png': png}); key('ctrl+v'); shot('clip_text')
    assert len(pasted()) == 4 and app.poll() is None
    app.terminate(); app.wait()
print('All good.')
