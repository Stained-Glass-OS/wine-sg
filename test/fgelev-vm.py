#!/usr/bin/env python3
"""One foreground for the person's whole session (GitHub #36), in a signed-in QA VM: what test/fgelev-gate.sh cannot
show without sg-session and sg-compositor.

  fgelev-vm.py QMP-SOCKET SSH...    SSH...: the command that runs its last argument in the VM as root

Real keys and clicks (QMP, a 1920x1080 display); who has the keyboard is the compositor's word (sg-lockctl WINDOWS). The
person signed in answers the consent prompt with Alt+Y. Rows:
  - a program just consented to comes in front with the keyboard; a console program too, and over another
    administrator's window
  - the person's programs cannot bring one forward, minimize it or take its keyboard through the control socket
  - the taskbar's button brings it forward, minimizes it and brings it back
  - Alt+Tab from it and back to it, Win+E and the Windows key from it
  - a desktop the person made under an elevated program's name is not one
Mutants: SG_MUTANT_FG_NO_CONSENT_GRANT, SG_MUTANT_ELEVATED_BY_NAME (server), SG_MUTANT_ALTTAB_NO_ELEVATED, SG_MUTANT_TAB_ELEVATED_LAST, SG_MUTANT_TAB_STALE, SG_MUTANT_MINIMIZED_LEAVES_NONE (explorer), SG_MUTANT_ALT_UNSEEN and
SG_MUTANT_COMMANDS_OPEN (sg-compositor)."""
import json, os, socket, subprocess, sys, tempfile, time

qmp, ssh = sys.argv[1], sys.argv[2:]
bad = 0

def say(ok, text):
    global bad
    bad += not ok
    print(('PASS  ' if ok else 'FAIL  ') + text, flush=True)

class Qmp:
    def __init__(self, path):
        self.s = socket.socket(socket.AF_UNIX); self.s.connect(path); self.f = self.s.makefile('rw')
        self.f.readline(); self.cmd('qmp_capabilities')
    def cmd(self, name, **args):
        self.f.write(json.dumps({'execute': name, 'arguments': args}) + '\n'); self.f.flush()
        while True:
            r = json.loads(self.f.readline())
            if 'return' in r or 'error' in r: return r
    def key(self, code, down): self.cmd('input-send-event', events=[{'type': 'key', 'data': {'down': down, 'key': {'type': 'qcode', 'data': code}}}])
    def keys(self, *codes):
        for c in codes: self.key(c, True); time.sleep(.12)
        for c in reversed(codes): self.key(c, False); time.sleep(.05)
    def click(self, x, y):
        self.cmd('input-send-event', events=[{'type': 'abs', 'data': {'axis': a, 'value': v}} for a, v in (('x', x * 32767 // 1919), ('y', y * 32767 // 1079))])
        time.sleep(.3)
        for d in (True, False): self.cmd('input-send-event', events=[{'type': 'btn', 'data': {'down': d, 'button': 'left'}}]); time.sleep(.08)

vm = Qmp(qmp)
def run(cmd): return subprocess.run(ssh + [cmd], capture_output=True, text=True, errors='replace').stdout.strip()
HELP = r'''
P=$(pgrep -f "explorer.exe /desktop" | while read p; do [ "$(ps -o uid= -p $p)" -ge 1000 ] && echo $p; done | head -1)
U=$(ps -o user= -p $P)
as() { ( eval "$(tr '\0' '\n' < /proc/$P/environ | grep -E '^(DISPLAY|HOME|WINEPREFIX|WINEDLLOVERRIDES|SG_[A-Z_]*|XDG_RUNTIME_DIR|PATH|WAYLAND_DISPLAY|DBUS_SESSION_BUS_ADDRESS)=' | sed "s/'/'\\\\''/g; s/=/='/; s/\$/'/; s/^/export /")"; cd /tmp; exec setpriv --reuid $U --regid $(id -g $U) --init-groups "$@" ) ; }
'''
def user(cmd): return run(HELP + cmd)
def windows():
    return [l.split(None, 8) for l in user('as /usr/libexec/stained-glass/sg-lockctl WINDOWS').split('\n') if l and l != 'END']
def front():
    """the administrator window with the keyboard: its display number, or None"""
    return next((w[0] for w in windows() if w[7] == 'focused'), None)
def wait(want, secs=12):
    end = time.time() + secs
    while time.time() < end:
        if want(): return True
        time.sleep(.5)
    return False
def consent(program, args=''):
    before = {w[0] for w in windows()}
    user('as setsid nohup wine C:\\\\users\\\\Public\\\\fgelev-runas.exe "%s" "%s" >/dev/null 2>&1 &' % (program, args))
    time.sleep(10); vm.keys('alt', 'y')
    wait(lambda: {w[0] for w in windows()} - before, 30); time.sleep(3)
    return next(iter({w[0] for w in windows()} - before), None)

# only an ordinary account's elevated programs run as that person, with the right the consent gives (server/process.c,
# uid 1000 and up); a lab image's system account is none
if user('echo $U') in ('', 'sgsystem'): print('SKIP: nobody with an ordinary account (uid 1000 or more) is signed in'); sys.exit(77)

tmp = tempfile.mkdtemp()
open(tmp + '/r.c', 'w').write('''#include <windows.h>
#include <shellapi.h>
int main( int c, char **v ) { return (INT_PTR)ShellExecuteA( 0, "runas", v[1], c > 2 && v[2][0] ? v[2] : 0, 0, SW_SHOWNORMAL ) > 32 ? 0 : 1; }''')
subprocess.run(['x86_64-w64-mingw32-gcc', '-O2', '-o', tmp + '/fgelev-runas.exe', tmp + '/r.c', '-lshell32'], check=True)
subprocess.run(['x86_64-w64-mingw32-gcc', '-O2', '-o', tmp + '/fgelev-probe.exe', os.path.dirname(os.path.abspath(__file__)) + '/fgelev-probe.c', '-lgdi32'], check=True)
for exe in ('fgelev-runas.exe', 'fgelev-probe.exe'):
    there = '/var/lib/stained-glass/prefix/drive_c/users/Public/' + exe
    subprocess.run(ssh + ['cat > %s; chmod 755 %s' % (there, there)], input=open(tmp + '/' + exe, 'rb').read())

def probe(name, x, y, station=''):
    user('as env FGELEV_DIR="C:\\\\users\\\\Public" %s setsid nohup wine C:\\\\users\\\\Public\\\\fgelev-probe.exe win %s %d %d >/dev/null 2>&1 &'
         % ("SG_WINSTATION='WinSta0\\sg-elevated-99'" if station else '', name, x, y)); time.sleep(6)
a = consent('notepad.exe')
say(a is not None and front() == a, 'a program just consented to comes in front with the keyboard (display %s)' % a)
if a is None: sys.exit(1)
xid = next((w[1] for w in windows() if w[0] == a), '0')
r = [user('as /usr/libexec/stained-glass/sg-lockctl %s' % c) for c in ('MINIMIZE %s %s' % (a, xid), 'XDESKTOP')]
say(front() == a, 'the control socket neither minimizes it nor takes its keyboard (%s)' % r)
# (Notepad with a last session's file on a share that is gone reads nothing for five seconds; a program busy as the key
# comes is fgelev-gate.sh's)
time.sleep(4); vm.keys('meta_l', 'e'); say(wait(lambda: front() is None), 'Win+E from it: File Explorer opens with the keyboard')
time.sleep(4)
user('as /usr/libexec/stained-glass/sg-lockctl ACTIVATE %s %s' % (a, xid)); time.sleep(1)
say(front() is None, 'the control socket does not bring it forward')
bar = None
for x in (250, 470, 690):
    if front() != a: vm.click(x, 1060); time.sleep(2); bar = x if front() == a else bar
say(bar is not None, "the taskbar's button brings it forward")
if bar:
    # from the wallpaper: the taskbar is the session's active window then
    vm.click(1600, 700); time.sleep(3); vm.click(bar, 1060); say(wait(lambda: front() == a), 'and from the wallpaper'); time.sleep(3)
    vm.click(bar, 1060); say(wait(lambda: any(w[0] == a and w[6] == 'minimized' for w in windows())), 'and minimizes it')
    time.sleep(2); c = user('as wine C:\\\\users\\\\Public\\\\fgelev-probe.exe front 2>/dev/null').strip()
    say(c == 'ExplorerWClass', 'File Explorer under it is the active window then (%s)' % c)
    vm.click(bar, 1060); say(wait(lambda: front() == a), 'and brings it back')
time.sleep(2); vm.keys('alt', 'tab'); say(wait(lambda: front() is None, 4), 'Alt+Tab from it goes to the session window before it')
def session_top():
    order = [l for l in user('as /usr/libexec/stained-glass/sg-lockctl STACK').split('\n') if l.startswith('elevated') or (' shown' in l and 'topmost' not in l)]
    return bool(order) and order[-1].startswith('session')
# (the switcher has the keyboard first; it closes a second later when it missed Alt's release)
say(wait(session_top, 4), 'which comes over it')
time.sleep(2); vm.keys('alt', 'tab'); say(wait(lambda: front() == a, 4), 'Alt+Tab goes back to it')
# a second session window beside File Explorer: the one used last is still the next one, also before the taskbar has
# read the compositor's list (at once: tabelev-gate.sh)
probe('OwnThird', 1300, 650); vm.click(1400, 750)
say(wait(lambda: front() is None), 'a second session window, clicked, takes the keyboard (%s)' % user('as wine C:\\\\users\\\\Public\\\\fgelev-probe.exe front 2>/dev/null').strip()); time.sleep(3)
vm.keys('alt', 'tab'); say(wait(lambda: front() == a, 4), 'and Alt+Tab from it goes back to the administrator window, not to File Explorer')
time.sleep(3); vm.keys('alt', 'tab'); left = wait(lambda: front() is None, 4); time.sleep(1.3); vm.keys('alt', 'tab')
say(left and wait(lambda: front() == a, 4), 'and there and back within two seconds')
# Alt held for seconds on the way to the third window: the switcher's keyboard is no visit to the session
time.sleep(4); vm.key('alt', True); vm.keys('tab'); time.sleep(3); vm.keys('tab'); vm.key('alt', False); left = wait(lambda: front() is None, 4)
time.sleep(4); vm.keys('alt', 'tab')
say(left and wait(lambda: front() == a, 4), 'with Alt held for seconds and Tab twice, the third window comes; the administrator window is the last used still')
b = consent('cmd.exe')
say(b is not None and front() == b, "a console program consented to comes in front too, over another administrator's window (display %s)" % b)
# a desktop of the person's own with an elevated program's name (CreateDesktop): their windows on it are theirs
def ask(name, what):
    d = '/var/lib/stained-glass/prefix/drive_c/users/Public/' + name
    return user('as sh -c "rm -f %s.out; echo %s > %s.new; mv %s.new %s.cmd"; sleep 2; tail -1 %s.out' % (d, what, d, d, d, d)).strip()
def row(name): return next((l for l in user('as wine C:\\\\users\\\\Public\\\\fgelev-probe.exe list 2>/dev/null').replace('\r', '').split('\n') if l.endswith(' ' + name)), '')
probe('OwnFake', 900, 500, True); probe('OwnSes', 900, 700)
f = row('OwnFake')
say(f.startswith('sg-elevated-99 ') and front() == b, "a person's own desktop named like an elevated program's: its window takes nothing (%s)" % f)
own, other = ask('OwnFake', 'setfg'), ask('OwnSes', 'setfg %s' % (f.split() + ['', '0'])[1])
say((own, other) == ('1', '0') and front() == b, 'nor when it comes forward there, and another program cannot bring it (%s, %s)' % (own, other))
say(' flash=0 ' in row('OwnFake'), "and it is not taken for an administrator's in the rules (%s)" % row('OwnFake'))
vm.keys('meta_l'); say(wait(lambda: front() is None, 4), 'the Windows key from it opens Start'); vm.keys('esc')
sys.exit(bad > 0)
