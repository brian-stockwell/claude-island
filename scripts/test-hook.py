#!/usr/bin/env python3
"""Black-box tests + timing for hooks/island-hook (the script Claude Code runs on every event).

Everything happens in a scratch support dir; nothing under ~/Library or ~/.claude is touched.
Scenarios (folded in from the round-1 audit probes):
  down    : no app (pid file names a dead pid)        -> exit 0, no output, no spool file
  up      : app "running" and draining the spool       -> exit 0, file delivered intact
  hung    : app pid alive but nobody drains the spool  -> files capped at 100, then dropped
  6mb     : 6 MB payload with app up                   -> delivered intact, bounded time
  9mb     : 9 MB payload                               -> first 8 MiB kept (app salvages the head)
  par50   : 50 hooks at once                           -> all exit 0 with no output, all 50 delivered
  binary / empty / no-newline / shell-metachar input   -> exit 0, no output, no side effects
Usage: scripts/test-hook.py [runs]   (default 30 runs per timing row)
"""
import os, subprocess, sys, time, statistics, tempfile, shutil, json, atexit

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOOK = os.path.join(ROOT, "hooks", "island-hook")
RUNS = int(sys.argv[1]) if len(sys.argv) > 1 else 30
fails = []

def check(cond, msg):
    print(("  ok   " if cond else "  FAIL ") + msg)
    if not cond: fails.append(msg)

CHILDREN = []
TEMPS = []
FAKE_APP = None

def fake_app_binary():
    """A copy of /bin/sleep named ClaudeIsland: the hook only spools for a live pid whose
    executable is called ClaudeIsland."""
    global FAKE_APP
    if FAKE_APP is None:
        d = tempfile.mkdtemp(prefix="island-fakeapp-")
        FAKE_APP = os.path.join(d, "ClaudeIsland")
        # (a copied /bin/sleep is killed by code signing, so compile a tiny one)
        src = os.path.join(d, "app.c")
        with open(src, "w") as f: f.write("#include <unistd.h>\nint main(void){for(;;)pause();}\n")
        subprocess.run(["cc", "-o", FAKE_APP, src], check=True)
    return FAKE_APP

def make_support(alive, binary=None):
    d = tempfile.mkdtemp(prefix="island-hooktest-")
    TEMPS.append(d)
    os.makedirs(os.path.join(d, "spool"))
    if alive:   # stands in for the app's pid
        p = subprocess.Popen([binary, "600"] if binary else [fake_app_binary()], stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        CHILDREN.append(p)
    else:
        p = subprocess.Popen(["true"]); p.wait()          # a pid that is now dead
    with open(os.path.join(d, "app.pid"), "w") as f: f.write(f"{p.pid}\n")
    return d, p

def cleanup():
    for c in CHILDREN:
        if c.poll() is None:
            c.kill()
        c.wait()
    for t in TEMPS:
        shutil.rmtree(t, ignore_errors=True)
    if FAKE_APP:
        shutil.rmtree(os.path.dirname(FAKE_APP), ignore_errors=True)
atexit.register(cleanup)

def run(support, data):
    env = {**os.environ, "CLAUDE_ISLAND_SUPPORT": support}
    t = time.perf_counter()
    r = subprocess.run([HOOK], input=data, env=env, capture_output=True, timeout=10)
    return (time.perf_counter() - t) * 1000, r

def spooled(support):
    s = os.path.join(support, "spool")
    return sorted(f for f in os.listdir(s) if f.startswith("ev-"))

def drain(support):
    for f in spooled(support): os.remove(os.path.join(support, "spool", f))

def payload(n_bytes, sid="s1"):
    head = {"session_id": sid, "hook_event_name": "PostToolUse", "tool_name": "Read", "cwd": "/a b/\"q\""}
    base = json.dumps(head)[:-1] + ', "tool_response": {"content": "'
    pad = max(0, n_bytes - len(base) - 3)
    return (base + "x" * pad + '"}}').encode()

rows = []   # extra table rows (one-off measurements)
small = b'{"session_id":"s1","hook_event_name":"Stop","cwd":"/tmp"}'

print("app down")
d, p = make_support(False)
ms, r = run(d, small)
check(r.returncode == 0 and r.stdout == b"" and r.stderr == b"", "exit 0, no output")
check(spooled(d) == [], "no spool file written")
os.rename(os.path.join(d, "app.pid"), os.path.join(d, "gone"))
ms, r = run(d, small); check(r.returncode == 0 and spooled(d) == [], "no pid file: exit 0, nothing written")
with open(os.path.join(d, "app.pid"), "w") as f: f.write("12; rm -rf /tmp/x\n")
ms, r = run(d, small); check(r.returncode == 0 and spooled(d) == [], "garbage pid file: exit 0, nothing written")
shutil.rmtree(d)

print("stale pid reused by another program")
d, p = make_support(True, binary="/bin/sleep")
ms, r = run(d, small)
check(r.returncode == 0 and not r.stdout and not r.stderr, "exit 0, no output")
check(spooled(d) == [], "live pid that is not ClaudeIsland: nothing written")
p.kill(); p.wait(); shutil.rmtree(d)

print("app up")
d, p = make_support(True)
ms, r = run(d, small)
files = spooled(d)
check(r.returncode == 0 and not r.stdout and not r.stderr, "exit 0, no output")
check(len(files) == 1 and open(os.path.join(d, "spool", files[0]), "rb").read() == small, "event delivered byte-exact")
check(files and files[0].split("-")[1] == str(os.getpid()), "file name carries the caller's pid ($PPID)")
check(not [f for f in os.listdir(os.path.join(d, "spool")) if f.startswith(".tmp")], "no temp files left")
drain(d)
big = payload(6_000_000)
ms, r = run(d, big)
files = spooled(d)
check(len(files) == 1 and os.path.getsize(os.path.join(d, "spool", files[0])) == len(big), "6 MB payload delivered intact")
drain(d)
huge = payload(9_000_000)
ms, r = run(d, huge)
files = spooled(d)
check(r.returncode == 0 and len(files) == 1 and os.path.getsize(os.path.join(d, "spool", files[0])) == 8 * 1024 * 1024,
      "9 MB payload truncated to 8 MiB (head kept; app salvages fields)")
drain(d)
for name, data in [("binary", os.urandom(4096)), ("empty", b""), ("no-newline", b'{"session_id":"n"}'),
                   ("shell metachars", b'{"session_id":"$(touch /tmp/PWNED)","prompt":"`id`"}')]:
    ms, r = run(d, data)
    check(r.returncode == 0 and not r.stdout and not r.stderr, f"{name}: exit 0, no output")
    check(not os.path.exists("/tmp/PWNED"), f"{name}: no command execution")
    drain(d)
check(spooled(d) == [], "empty input writes nothing")

print("50 in parallel")
t = time.perf_counter()
env = {**os.environ, "CLAUDE_ISLAND_SUPPORT": d}
procs = [subprocess.Popen([HOOK], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env) for _ in range(50)]
outs = [pr.communicate(b'{"session_id":"c%d","hook_event_name":"Stop"}' % i, timeout=30) for i, pr in enumerate(procs)]
wall = (time.perf_counter() - t) * 1000
check(all(pr.returncode == 0 for pr in procs) and all(o == (b"", b"") for o in outs), "all 50 exit 0 with no output")
check(len(spooled(d)) == 50, f"all 50 delivered as separate files (got {len(spooled(d))})")
rows.append(f"| {'50 parallel (one batch)':<28} | {1:>3} | {wall:7.1f} | {'':>7} | {wall:7.1f} |")
drain(d)
p.kill(); p.wait(); shutil.rmtree(d)

print("app hung (alive, not draining)")
d, p = make_support(True)
for i in range(130):
    run(d, small)
check(len(spooled(d)) == 100, f"spool capped at 100 files (got {len(spooled(d))})")
p.kill(); p.wait(); shutil.rmtree(d)



# ---- timing: all scenarios interleaved round-robin, so machine load hits every row equally ----
print(f"\ntiming ({RUNS} rounds, interleaved)...")
dn, pdn = make_support(False)
up, pup = make_support(True)
hg, phg = make_support(True)
for i in range(100): run(hg, small)            # fill the hung spool
scen = [
    ("app down, small", lambda: run(dn, small)),
    ("app down, 6 MB", lambda: run(dn, big)),
    ("app up, small", lambda: (run(up, small), drain(up))[0]),
    ("app up, 1 MB", lambda: (run(up, payload(1_000_000)), drain(up))[0]),
    ("app up, 6 MB", lambda: (run(up, big), drain(up))[0]),
    ("app hung (spool full), small", lambda: run(hg, small)),
    ("app hung (spool full), 6 MB", lambda: run(hg, big)),
]
def floor(data):
    t = time.perf_counter()
    r = subprocess.run(["/bin/sh", "-c", "cat >/dev/null"], input=data, capture_output=True)
    return (time.perf_counter() - t) * 1000, r
scen += [("floor: sh 'cat', small", lambda: floor(small)), ("floor: sh 'cat', 6 MB", lambda: floor(big))]
res = {k: [] for k, _ in scen}
for _ in range(RUNS):
    for k, f in scen:
        ms, r = f()
        assert r.returncode == 0 and not r.stdout and not r.stderr, (k, r.returncode, r.stderr[:200])
        res[k].append(ms)
pup.kill(); phg.kill(); pup.wait(); phg.wait()
for x in (dn, up, hg): shutil.rmtree(x)
print("\n| scenario                     |   n |  median |     p95 |     max |   ms wall clock per hook run")
print("|------------------------------|-----|---------|---------|---------|")
for k, _ in scen:
    ts = sorted(res[k]); p95 = ts[min(len(ts) - 1, int(round(0.95 * (len(ts) - 1))))]
    print(f"| {k:<28} | {len(ts):>3} | {statistics.median(ts):7.1f} | {p95:7.1f} | {max(ts):7.1f} |")
for r_ in rows: print(r_)
print(f"\nload average: {os.getloadavg()[0]:.1f}")
print("PASS" if not fails else f"{len(fails)} FAILED")
sys.exit(1 if fails else 0)
