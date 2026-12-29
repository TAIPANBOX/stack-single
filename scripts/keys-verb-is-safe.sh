#!/usr/bin/env bash
#
# Enforces CLAUDE.md invariant 99: a key custody holds is changed with one command, which moves this box's own
# pins, asks every verifier, and ends only when the witness's signed head covers the event; and that command,
# stopped anywhere, is finished by `./install.sh keys resume`.
#
# WHAT IT CHECKS
#   A. STATIC. The block asks custody on its admin socket and nothing else, names no private key, reads no
#      container environment out of docker, and an install takes the same lock. The witness is given its pin.
#   B. BEHAVIOUR. The real install.sh runs on a scratch box. docker, flock, id, sleep and sync are stubs; the
#      docker one keeps a small model of the box: custody with its publish-ahead, its event stream, the witness
#      that signs a head once a minute, and each plane with the environment and the start time it has. So a pin
#      taken too early, or from the wrong key, shows as a plane that refuses its key.
#        list      says agree and differ, and changes nothing
#        rotate    each of the three names; a lost answer; a rotation begun by hand
#        revoke    a working key, a retired one, one of vouchryx's, one half of the root
#        refused   hostile names and kids, no reason, an older box: nothing is changed, and what was typed is
#                  not repeated
#        stops     the witness down, a plane that does not come back, a policy.yaml wardryx refuses, a full
#                  disk, a second run: no `good`, the box is whole, and `resume` finishes
#        crash     the run is killed before and after EVERY call it makes to docker, one run for each, and
#                  `resume` ends in the same place each time
#
# KEYS_ONLY=REGEX runs the parts whose name matches, for the mutants in gates-have-teeth.sh.
#
# AND IT REFUSES TO REPORT OK ON NOTHING: no `# keys:` block, or no part that ran, fails.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

if [ ! -f install.sh ] || [ ! -f compose.yaml ]; then
  echo "FAIL: no install.sh or compose.yaml, so nothing was measured"
  exit 1
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/keys-verb.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"

# The interpreter itself and not `env`: a run is some thirty calls, and there are a few hundred runs.
py="$(python3 -c 'import sys; print(sys.executable)')" || { echo "FAIL: no python3, so nothing was measured"; exit 1; }
{ printf '#!%s -IS\n' "$py"; cat <<'STUB'; } >"$work/bin/docker"
# A box with one custody, one witness and the planes that hold its keys. State: $WORLD/state.json.
import json, os, re, signal, subprocess, sys
from datetime import datetime, timezone
W = os.environ["WORLD"]
args = sys.argv[1:]
S = json.load(open(W + "/state.json"))
calls = S["calls"] = S["calls"] + 1
open(W + "/calls", "a").write(json.dumps(args) + "\n")
crash = os.environ.get("CRASH_AT", "")

def die_here(side):
    if crash == f"{calls}:{side}":
        os.kill(int(os.environ["RUN_PID"]), signal.SIGKILL)
        os._exit(137)

def save():
    json.dump(S, open(W + "/state.tmp", "w"))
    os.replace(W + "/state.tmp", W + "/state.json")

def out(text, code=0):
    save()
    die_here("after")
    sys.stdout.write(text)
    sys.stdout.flush()
    sys.exit(code)

def err(text, code=1):
    save()
    die_here("after")
    sys.stderr.write(text)
    sys.stderr.flush()
    sys.exit(code)

now = int(open(W + "/now").read())
iso = lambda t: datetime.fromtimestamp(t, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S") + ".123456789Z"
HALVES = {"keyryx.delegation-root": ["keyryx.delegation-root.es384", "keyryx.delegation-root.ml-dsa-65"]}
halves = lambda n: HALVES.get(n, [n])

def key(name, state, **kw):
    S["serial"] += 1
    kid = f"K{S['serial']:02d}_".ljust(43, "x")
    if name.endswith("ml-dsa-65"):
        kid = "mldsa65:" + kid
    k = dict(name=name, alg="ML-DSA-65" if "ml-dsa" in name else "ES384", kid=kid, mode="held", state=state, created=now, **kw)
    S["keys"].append(k)
    return k

def one(name, state):
    return next((k for k in S["keys"] if k["name"] == name and k["state"] == state), None)

def announce(type_, k, **prev):
    S["outbox"].append([now + 7, json.dumps({"v": 1, "type": type_, "data": {"alg": k["alg"], "kid": k["kid"], "name": k["name"], **prev}}, separators=(",", ":"))])

# ---- time passes ----
for k in S["keys"]:
    if k["state"] == "next" and now >= k["activate_at"] and not S["stuck"]:
        a = one(k["name"], "active")
        if a:
            a.update(state="retired", retired=k["activate_at"])
        k["state"] = "active"
due = [e for e in S["outbox"] if e[0] <= now]
S["outbox"] = [e for e in S["outbox"] if e[0] > now]
with open(W + "/e/keyryx-custody.ndjson", "a") as f:
    for e in due:
        f.write(e[1] + "\n")
if S["witness"] and now - S["head_at"] >= 60:
    S["head_at"] = now
    size = os.path.getsize(W + "/e/keyryx-custody.ndjson")
    with open(W + "/w/log.ndjson", "a") as f:
        f.write('{"kind":"stream","seen_at":%d,"stream":"wardryx.ndjson","lines":1,"bytes":99999999,"prefix":"x"}\n' % now)
        f.write('{"kind":"stream","seen_at":%d,"stream":"keyryx-custody.ndjson","lines":1,"bytes":%d,"prefix":"x"}\n' % (now, size))
    n = len(open(W + "/w/log.ndjson").readlines())
    # A head that is signed after the entry: a tick ends with it. LATE leaves the newest entries unsigned.
    open(W + "/w/heads.ndjson", "a").write('{"size":%d,"root":"r","at":%d}\n' % (n - (2 if S["late"] else 0), now))
save()
die_here("before")

active = lambda name: [one(h, "active")["kid"] for h in halves(name)]
root_ok = lambda c: set(active("keyryx.delegation-root")) <= set(c["env"].get("VOUCHRYX_KEYRYX_ROOT_PIN", "").split(","))

def env_file():
    v = {}
    for l in open(".env"):
        m = re.match(r"\s*(?:export\s+)?([A-Z_]+)=(.*)$", l.rstrip("\n"))
        if m:
            v[m.group(1)] = m.group(2).strip("'")
    for n in list(v):
        v[n] = os.environ.get(n, v[n])
    return v

def start(svc):
    c = S["box"][svc]
    c["id"] = c["id"].split("-")[0] + f"-{calls}"
    c["started"] = now
    S["starts"].append(svc)
    if svc == "record-seal":
        pin = c["env"].get("TRAILRYX_KEYRYX_KID")
        if pin != active("trailryx-root")[0]:
            c["log"] = "trailryx-node: keyryx did not sign; 1 root(s) are queued and the plane carries on\nnothing sealed here to pack yet\n"
            S["refused"].append(["record-seal", pin])
        else:
            c["log"] = "keyryx signed 1 root(s)\ncheck it with somebody else's code: trailryx-verify x\n"
    if svc == "vouchryx":
        old = one("vouchryx", "active")
        if root_ok(c):
            n = key("vouchryx", "active")
            c["ready"] = now + 120
            if old:
                old.update(state="retired", retired=now)
        else:
            c["ready"] = None
            S["refused"].append(["vouchryx", c["env"].get("VOUCHRYX_KEYRYX_ROOT_PIN")])
    if svc == "wardryx" and S["policy_bad"]:
        c["down"] = True

def by_id(cid):
    return next((s for s, c in S["box"].items() if c["id"] == cid), None)

def admin(op, arg):
    S["asked"].append([op, arg])
    if S["refuse"]:
        err("keyryx admin: custody refused the %s: 500 Internal Server Error; the reason is in custody's log\n" % op)
    if op == "rotate":
        hs = halves(arg)
        if not one(hs[0], "active") and not one(hs[0], "next"):
            err("keyryx admin: custody refused the rotate: 404 Not Found; the reason is in custody's log\n")
        owed = [h for h in hs if S["turns"].get(h, 0) < max(S["turns"].get(x, 0) for x in hs)]
        todo = owed or hs
        if any(one(h, "next") for h in todo):
            err("keyryx admin: custody refused the rotate: 409 Conflict; the reason is in custody's log\n")
        for i, h in enumerate(todo):
            a = one(h, "active")
            announce("key_rotated", key(h, "next", activate_at=now + 120), previous_kid=a["kid"])
            S["turns"][h] = S["turns"].get(h, 0) + 1
            if S["half"] and i == 0 and len(todo) > 1:
                S["half"] = False
                err("keyryx admin: custody refused the rotate: 500 Internal Server Error; the reason is in custody's log\n")
    else:
        k = next((k for k in S["keys"] if k["kid"] == arg), None)
        if not k:
            err("keyryx admin: custody refused the revoke: 404 Not Found; the reason is in custody's log\n")
        if k["state"] != "revoked":
            was, name = k["state"], k["name"]
            k.update(state="revoked", revoked=now)
            announce("key_revoked", k)
            if was == "active" and name != "vouchryx":
                n = one(name, "next")
                if n:
                    n.update(state="active", activate_at=now)
                else:
                    n = key(name, "active")
                announce("key_rotated", n, previous_kid=arg)
                if name.startswith("keyryx.delegation-root"):
                    S["turns"][name] = S["turns"].get(name, 0) + 1
    if S["lost"]:
        S["lost"] = False
        err("keyryx admin: custody's admin socket /var/lib/keyryx/admin.sock did not answer: EOF\n")
    out('{"kid":"public"}\n')

def jwks(kids):
    return json.dumps({"keys": [{"kty": "EC", "alg": "ES384", "kid": k} for k in kids]})

def fetch(url):
    box = S["box"]
    published = lambda names: [k["kid"] for k in S["keys"] if k["name"] in names and k["state"] in ("active", "next", "retired")]
    if url == "http://keyryx:4340/v1/keys":
        if S["mute"]:
            out("", 1)
        out(json.dumps({"keys": [{x: y for x, y in k.items() if y} for k in S["keys"]]}, separators=(",", ":")))
    m = re.match(r"http://keyryx:4340/v1/jwks/(.+)$", url)
    if m:
        out(jwks(published(halves(m.group(1)))))
    if url.startswith("http://vouchryx:4310/"):
        ready = box["vouchryx"].get("ready")
        if url.endswith("/healthz"):
            out("", 0 if ready and now >= ready else 1)
        out(jwks(published(["vouchryx"])))
    if url == "http://wardryx:8090/readyz":
        out("", 1 if box["wardryx"].get("down") else 0)
    out("", 1)

a = args
if a[:2] == ["compose", "version"]:
    out("v2\n")
if a[0] == "compose":
    a = a[1:]
    profile = None
    if a[0] == "--profile":
        profile, a = a[1], a[2:]
    if a[:5] == ["exec", "-T", "keyryx", "keyryx", "admin"]:
        if S["old"]:
            err('keyryx: unknown command "admin"\n', 2)
        if a[5] not in ("rotate", "revoke"):
            err("usage: keyryx admin rotate NAME | keyryx admin revoke KID\n", 2)
        admin(a[5], a[6])
    if a[:3] == ["up", "-d", "--no-deps"]:
        svc = a[3]
        want = {"record-seal": "record", "vouchryx": "delegation"}.get(svc)
        if want != profile:
            err(f"no such service: {svc}\n")
        c, e = S["box"][svc], env_file()
        new = {n: (e.get(n, "") if not S["override"] else "somebody-elses") for n in c["env"]}
        if new != c["env"]:
            c["env"] = new
            start(svc)
        out("")
    err("stub: compose %r\n" % a)
if a[0] == "ps":
    svc = next(x for x in a if "service=" in x).split("service=")[1]
    c = S["box"].get(svc)
    out(c["id"] + "\n" if c else "")
if a[0] == "restart":
    start(by_id(a[1]))
    out(a[1] + "\n")
if a[0] == "logs":
    out(S["box"][by_id(a[3])].get("log", "started\n"))
if a[0] == "inspect":
    svc = by_id(a[3])
    if not svc:
        err("no such object\n")
    c, t = S["box"][svc], a[2]
    if ".Config.Env" in t:
        want = re.search(r'eq \. "([^"]*)"', t).group(1)
        out("yes\n" if want in [f"{x}={y}" for x, y in c["env"].items()] else "\n")
    if ".Config.Image" in t:
        out("wardryx-that-runs:v1\n")
    # A plane that cannot start is running now and then, with a new start each time.
    if c.get("down"):
        c["started"] = now
    t = t.replace("{{if .State.Health}}{{.State.Health.Status}}{{else}}healthy{{end}}", "healthy")
    out(t.replace("{{.State.Status}}", "running").replace("{{.State.StartedAt}}", iso(c["started"])) + "\n")
if a[0] == "run":
    url = next((x for x in a if x.startswith("http://")), None)
    if url:
        fetch(url)
    if "check" in a:
        if "wardryx-that-runs:v1" not in a:
            err("stub: the wrong wardryx was asked\n", 125)
        if S["policy_bad"]:
            err("policy.yaml: line 3: cannot parse\n")
        out("")
    if "--network" in a and a[a.index("--network") + 1] == "none":
        if not all(m.endswith(":ro") for i, m in enumerate(a) if a[i - 1] == "-v"):
            err("stub: a volume of the box is mounted to be written\n", 125)
        cmd = [x.replace("/e/", W + "/e/").replace("/w/", W + "/w/") for x in a[next(i for i, x in enumerate(a) if x.startswith("busybox")) + 1:]]
        r = subprocess.run(cmd, stdout=subprocess.PIPE, text=True)
        out(r.stdout, r.returncode)
err("stub: docker %r\n" % args, 125)
STUB
{ printf '#!%s -IS\n' "$py"; cat <<'STUB'; } >"$work/bin/flock"
import fcntl, sys
try:
    fcntl.flock(int(sys.argv[-1]), fcntl.LOCK_EX | fcntl.LOCK_NB)
except OSError:
    sys.exit(1)
STUB
# The clock of the box is a number, and only sleep moves it: four seconds for each one asked for.
cat >"$work/bin/sleep" <<'STUB'
#!/bin/sh
read -r n <"$WORLD/now"
echo $((n + 4 * $1)) >"$WORLD/now"
STUB
printf '#!/bin/sh\n[ -n "${NOT_ROOT:-}" ] && echo 1000 || echo 0\n' >"$work/bin/id"
printf '#!/bin/sh\nexit 0\n' >"$work/bin/sync"
# A disk with room for so many more files.
cat >"$work/bin/mktemp" <<'STUB'
#!/bin/sh
case "$1" in *.keys.*)
  if [ -n "${ROOM:-}" ]; then
    echo x >>"$WORLD/made"
    [ "$(wc -l <"$WORLD/made")" -le "$ROOM" ] || { echo "mktemp: No space left on device" >&2; exit 1; }
  fi ;;
esac
exec /usr/bin/mktemp "$@"
STUB
chmod +x "$work/bin/"*

KEYS_WORK="$work" python3 - <<'PY'
import json, os, re, shutil, stat, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
W = os.environ["KEYS_WORK"]
ROOT = os.getcwd()
ONLY = os.environ.get("KEYS_ONLY", "")
problems, ran, parts, lock = [], [], [], threading.Lock()
src = open("install.sh").read()

def fail(msg):
    problems.append(msg)
    print("FAIL:", msg)

def part(name):
    def wrap(f):
        if re.search(ONLY, name):
            parts.append((name, f))
        return f
    return wrap

def measure(name, f):
    try:
        f()
        ran.append(name)
    except Exception as e:  # a part that could not run measured nothing, and that is a failure
        fail(f"{name}: could not be measured: {type(e).__name__}: {e}")

m = re.search(r"^# keys: begin$.*?^# keys: end$", src, re.M | re.S)
if not m:
    print("FAIL: install.sh has no '# keys: begin' .. '# keys: end' block: there is no `keys` command, so a key is changed by hand and its pin is left behind.")
    sys.exit(1)
block = m.group(0)
code = "\n".join(l for l in block.split("\n") if not l.lstrip().startswith("#"))

SECRET = "SEKRET-value-no-message-may-hold"
NAMES = ["wardryx-approval", "trailryx-root", "keyryx.delegation-root"]
PINS = {"TRAILRYX_KEYRYX_KID": "trailryx-root", "VOUCHRYX_KEYRYX_ROOT_PIN": "keyryx.delegation-root", "KEYRYX_WITNESS_DELEGATION_ROOT_PIN": "keyryx.delegation-root"}
HALF = {"keyryx.delegation-root": ["keyryx.delegation-root.es384", "keyryx.delegation-root.ml-dsa-65"]}

class Box:
    count = 0
    def __init__(self, **flags):
        with lock:
            Box.count += 1
            self.dir = f"{W}/box{Box.count}"
        self.stack = self.dir + "/stack"
        os.makedirs(self.stack); os.makedirs(self.dir + "/e"); os.makedirs(self.dir + "/w")
        t = 1_800_000_000
        keys, n = [], 0
        def k(name, state, **kw):
            nonlocal n
            n += 1
            kid = ("mldsa65:" if "ml-dsa" in name else "") + f"K{n:02d}_".ljust(43, "x")
            keys.append(dict(name=name, alg="ML-DSA-65" if "ml-dsa" in name else "ES384", kid=kid, mode="held", state=state, created=t - 90000, **kw))
            return kid
        # A retired key stays published, and is the first of its set.
        self.retired = {}
        for name in ["wardryx-approval", "trailryx-root"]:
            self.retired[name] = k(name, "retired", retired=t - 80000)
            k(name, "active")
        for h in HALF["keyryx.delegation-root"]:
            k(h, "active")
        self.retired["vouchryx"] = k("vouchryx", "retired", retired=t - 70000)
        k("vouchryx", "active")
        by = {x["name"]: x["kid"] for x in keys if x["state"] == "active"}
        root = ",".join(by[h] for h in HALF["keyryx.delegation-root"])
        # A box as the installer leaves it: the witness has no pin until the first change of the root.
        self.env_lines = [f"WARDRYX_ADMIN='{SECRET}'", "RECORD_TRUST_DOMAIN='example.org'", "VOUCHRYX_SIGNER='keyryx'",
                          f"TRAILRYX_KEYRYX_KID={by['trailryx-root']}", f"VOUCHRYX_KEYRYX_ROOT_PIN='{root}'", "# a line of the operator's", f"SMTP_PASS='{SECRET}'"]
        open(self.stack + "/.env", "w").write("\n".join(self.env_lines) + "\n")
        os.chmod(self.stack + "/.env", 0o600)
        shutil.copy("compose.yaml", self.stack)
        open(self.stack + "/policy.yaml", "w").write("rules: []\n")
        c = lambda **env: dict(started=t - 60000, env=env)
        box = {"keyryx": c(), "keyryx-witness": c(KEYRYX_WITNESS_DELEGATION_ROOT_PIN=""), "wardryx": c(), "record-seal": c(TRAILRYX_KEYRYX_KID=by["trailryx-root"]),
               "vouchryx": dict(c(VOUCHRYX_KEYRYX_ROOT_PIN=root), ready=1), "tokenfuse-gateway": c(), "tokenfuse-mcp-broker": c()}
        box["record-seal"]["log"] = "nothing sealed here to pack yet\n"
        for i, s in enumerate(box):
            box[s]["id"] = f"c{i}-0"
        open(self.dir + "/now", "w").write(str(t))
        state = dict(serial=n, calls=0, keys=keys, outbox=[], witness=True, head_at=0, late=False, stuck=False, refuse=False, half=False, lost=False, mute=False,
                     old=False, override=False, policy_bad=False, turns={}, box=box, starts=[], asked=[], refused=[])
        off = flags.pop("off", [])
        for s in off:
            del box[s]
        state.update(flags)
        self.put(state)
        open(self.dir + "/e/keyryx-custody.ndjson", "w").write('{"v":1,"type":"key_rotated","data":{"kid":"before","name":"x","previous_kid":""}}\n')
        open(self.dir + "/w/log.ndjson", "w").close()
        open(self.dir + "/calls", "w").close()
        open(self.dir + "/w/heads.ndjson", "w").write('{"size":0,"root":"r","at":0}\n')
    def get(self):
        return json.load(open(self.dir + "/state.json"))
    def put(self, s):
        json.dump(s, open(self.dir + "/state.json", "w"))
    def set(self, **kw):
        s = self.get(); s.update(kw); self.put(s)
    def fix(self, svc, **kw):
        s = self.get(); s["box"][svc].update(kw); self.put(s)
    def active(self, name):
        return ",".join(k["kid"] for h in HALF.get(name, [name]) for k in self.get()["keys"] if k["name"] == h and k["state"] == "active")
    def env(self):
        return open(self.stack + "/.env").read()
    def pin(self, name):
        got = re.findall(rf"^{name}=(.*)$", self.env(), re.M)
        return got[0].strip("'") if len(got) == 1 else got
    def journal(self):
        p = self.stack + "/.keys-history"
        return open(p).read() if os.path.exists(p) else ""
    def events(self):
        return [l.split()[1] for l in self.journal().splitlines()]
    def look(self):  # everything a refused command must leave alone
        s = self.get()
        files = {f: open(f"{self.stack}/{f}").read() for f in sorted(os.listdir(self.stack))}
        return json.dumps([files, s["keys"], s["box"], s["asked"]])
    def run(self, *args, **env):
        e = dict(PATH=f"{W}/bin:/usr/bin:/bin", WORLD=self.dir, STACK_DIR=self.stack, HOME=self.dir, TMPDIR=self.dir)
        e.update({k: str(v) for k, v in env.items()})
        for _ in range(50):
            r = subprocess.run(["bash", "-c", 'export RUN_PID=$$; exec "$BASH" "$0" "$@"', ROOT + "/install.sh", *args], env=e, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            # A killed run's last child holds the lock for the moment it takes to end.
            if "another install.sh" not in r.stdout or env.get("HELD"):
                break
            time.sleep(0.05)
        if SECRET in r.stdout or SECRET in self.journal() or SECRET in open(self.dir + "/calls").read():
            fail(f"{' '.join(args[:2])}: a value of .env reached a message, the journal or an argument list")
        return r.returncode, r.stdout
    def settled(self, what, *names):
        """Where every finished change ends: pins, planes, journal and .env agree with custody."""
        s = self.get()
        for pin, name in PINS.items():
            if names and name not in names:
                continue
            want = self.active(name)
            if self.pin(pin) != want:
                fail(f"{what}: {pin} in .env is {self.pin(pin)}, and custody signs with {want}")
            for svc, c in s["box"].items():
                if pin in c["env"] and c["env"][pin] != want:
                    fail(f"{what}: {svc} runs with {pin}={c['env'][pin]}, and custody signs with {want}")
        others = [l for l in self.env_lines if l.split("=")[0] not in PINS]
        if [l for l in self.env().splitlines() if l.split("=")[0] not in PINS] != others:
            fail(f"{what}: a line of .env that is no pin was changed")
        if stat.S_IMODE(os.stat(self.stack + "/.env").st_mode) != 0o600:
            fail(f"{what}: .env has mode {oct(os.stat(self.stack + '/.env').st_mode)}")
        ids = re.findall(r" intent id=(\d+)", self.journal())
        ends = re.findall(r" (?:good|refused) id=(\d+)", self.journal())
        if not ids or sorted(ids) != sorted(ends):
            fail(f"{what}: the journal opened {ids} and closed {ends}")
        left = [f for f in os.listdir(self.stack) if ".keys." in f or "keys-room" in f]
        if left:
            fail(f"{what}: a copy is left behind: {left}")

def tail(out):
    return " / ".join(l.strip() for l in out.strip().splitlines()[-6:])

def rotate(b, name, **env):
    return b.run("keys", "rotate", name, "--why", "the quarterly change", **env)

def revoke(b, kid, **env):
    return b.run("keys", "revoke", kid, "--why", "a laptop was lost", **env)

@part("static")
def _():
    if re.search(r"KEYRYX_ADMIN_KEYS|root\.key|signing\.pem|record-seal\.key", code):
        fail("static: the keys block names a network admin key or a private key")
    if not re.search(r'exec -T keyryx keyryx admin "\$1" "\$2"', code):
        fail("static: the keys block does not ask custody on its admin socket")
    if re.search(r"json \.Config|println|\{\{\.Config\.Env\}\}", code) or re.search(r"docker inspect (?!-f)", code):
        fail("static: a container's whole environment, secrets included, leaves docker")
    if not re.search(r'^if \[ "\$\{1:-\}" = keys \]; then keys_main "\$@"; fi$', src, re.M):
        fail("static: install.sh does not start `keys` on a line of its own")
    i, j = src.find("\nenv_preflight\n"), src.find("\nrollback_floor_check\n")
    if not 0 < i < src.find("\n  keys_lock || die", i) < j:
        fail("static: an install does not take the lock a key change holds, so it can write an old pin back into .env")
    if not re.search(r"^      KEYRYX_WITNESS_DELEGATION_ROOT_PIN: \$\{KEYRYX_WITNESS_DELEGATION_ROOT_PIN:-\}$", open("compose.yaml").read(), re.M):
        fail("static: compose.yaml does not hand the witness its pin of the delegation root")

@part("list")
def _():
    b = Box()
    was = b.look()
    rc, out = b.run("keys", "list")
    if rc != 0:
        fail(f"list: ended {rc}: {tail(out)}")
    if b.look() != was:
        fail("list: changed the box")
    for k in b.get()["keys"]:
        if not re.search(re.escape(k["name"]) + r"\s+" + re.escape(k["kid"]) + r"\s+" + k["state"] + r"\s+20", out):
            fail(f"list: does not show {k['name']} {k['kid']} {k['state']}")
    if not re.search(r"TRAILRYX_KEYRYX_KID\s+agree", out) or not re.search(r"VOUCHRYX_KEYRYX_ROOT_PIN\s+agree", out) or not re.search(r"KEYRYX_WITNESS_DELEGATION_ROOT_PIN\s+not set", out):
        fail(f"list: a pin that names the key that signs is not shown to agree: {out}")
    if '"type":"key_rotated"' not in out:
        fail("list: does not show what custody announced last")
    # The retired key is still in the set, and a pin of it is the fault this word is for.
    env = b.env().replace(b.active("trailryx-root"), b.retired["trailryx-root"])
    open(b.stack + "/.env", "w").write(env)
    if not re.search(r"TRAILRYX_KEYRYX_KID\s+differ", b.run("keys", "list")[1]):
        fail("list: a pin of the retired key is not shown to differ")

for name in NAMES:
    @part(f"rotate {name}")
    def _(name=name):
        b = Box()
        was = b.active(name)
        rc, out = rotate(b, name)
        what = f"rotate {name}"
        if rc != 0:
            return fail(f"{what}: ended {rc}: {tail(out)}")
        s = b.get()
        if set(was.split(",")) & set(b.active(name).split(",")):
            fail(f"{what}: the key that signs is the one from before")
        if [["rotate", name]] != s["asked"]:
            fail(f"{what}: custody was asked {s['asked']}")
        b.settled(what, *([name] if name in PINS.values() else ["nothing"]))
        if s["refused"]:
            fail(f"{what}: a plane was started with a pin custody does not sign under: {s['refused']}")
        if b.events() != ["intent", "asked", "good"] or f"now={b.active(name)}" not in b.journal():
            fail(f"{what}: the journal reads {b.journal()}")
        want = {"wardryx-approval": {"wardryx"}, "trailryx-root": {"record-seal"}, "keyryx.delegation-root": {"vouchryx", "keyryx-witness"}}[name]
        if set(s["starts"]) != want:
            fail(f"{what}: started {s['starts']}, and the planes that hold this key are {sorted(want)}")
        if name == "wardryx-approval":
            act = next(k for k in s["keys"] if k["kid"] == b.active(name))["activate_at"]
            if s["box"]["wardryx"]["started"] < act:
                fail(f"{what}: wardryx was restarted before the new key signs")
        rc, out = b.run("keys", "resume")
        if rc != 0 or "no key change is unfinished" not in out:
            fail(f"{what}: resume after a finished change: {rc}: {tail(out)}")

@part("rotate twice, and with the planes off")
def _():
    b = Box(off=["record-seal", "vouchryx"])
    for name in ("trailryx-root", "keyryx.delegation-root"):
        for _ in range(2):
            rc, out = rotate(b, name)
            if rc != 0:
                fail(f"planes off, rotate {name}: ended {rc}: {tail(out)}")
    b.settled("planes off")

@part("rotate with a lost answer")
def _():
    b = Box(lost=True)
    rc, out = rotate(b, "trailryx-root")
    if rc != 0:
        fail(f"lost answer: ended {rc}: {tail(out)}")
    if len(b.get()["asked"]) != 1:
        fail(f"lost answer: custody had rotated and was asked again: {b.get()['asked']}")
    b.settled("lost answer", "trailryx-root")

@part("rotate finishes what was begun by hand")
def _():
    b = Box()
    subprocess.run([f"{W}/bin/docker", "compose", "exec", "-T", "keyryx", "keyryx", "admin", "rotate", "trailryx-root"], env=dict(os.environ, WORLD=b.dir), stdout=subprocess.DEVNULL, check=True)
    rc, out = rotate(b, "trailryx-root")
    if rc != 0:
        fail(f"by hand: ended {rc}: {tail(out)}")
    if len(b.get()["asked"]) != 1:
        fail("by hand: a rotation that waits to sign was asked for a second time")
    b.settled("by hand", "trailryx-root")

@part("rotate a root of which one half moved")
def _():
    b = Box(half=True)
    was = b.active("keyryx.delegation-root").split(",")
    rc, out = rotate(b, "keyryx.delegation-root")
    if rc == 0 or b.events() != ["intent"] or "keys resume" not in out:
        fail(f"half a root: ended {rc} with {b.events()}: {tail(out)}")
    rc, out = b.run("keys", "resume")
    if rc != 0:
        fail(f"half a root: resume ended {rc}: {tail(out)}")
    if set(was) & set(b.active("keyryx.delegation-root").split(",")):
        fail("half a root: one half still signs with its old key")
    b.settled("half a root")

@part("custody refuses")
def _():
    b = Box(refuse=True)
    env = b.env()
    rc, out = rotate(b, "trailryx-root")
    if rc == 0 or b.events() != ["intent", "refused"] or b.env() != env or b.get()["starts"]:
        fail(f"custody refuses: ended {rc} with {b.events()}: {tail(out)}")
    b.set(refuse=False)
    rc, out = rotate(b, "trailryx-root")
    if rc != 0:
        fail(f"custody refuses: the next rotation ended {rc}: {tail(out)}")

@part("revoke the key that signs")
def _():
    for name in ("wardryx-approval", "trailryx-root"):
        b = Box()
        kid = b.active(name)
        rc, out = revoke(b, kid)
        if rc != 0:
            fail(f"revoke {name}: ended {rc}: {tail(out)}")
        s = b.get()
        gone = next(k for k in s["keys"] if k["kid"] == kid)
        if gone["state"] != "revoked" or b.active(name) == kid:
            fail(f"revoke {name}: custody still signs with it")
        if name == "wardryx-approval" and s["box"]["wardryx"]["started"] < gone["revoked"]:
            fail(f"revoke {name}: wardryx still runs with the set from before the revocation")
        b.settled(f"revoke {name}", *([name] if name in PINS.values() else ["nothing"]))

@part("revoke a retired key")
def _():
    b = Box()
    kid = b.retired["wardryx-approval"]
    was = b.active("wardryx-approval")
    rc, out = revoke(b, kid)
    s = b.get()
    at = next(k for k in s["keys"] if k["kid"] == kid).get("revoked", 0)
    if rc != 0 or not at:
        fail(f"revoke retired: ended {rc}: {tail(out)}")
    if s["box"]["wardryx"]["started"] < at:
        fail("revoke retired: wardryx still runs with a set that holds the revoked key")
    if b.active("wardryx-approval") != was:
        fail("revoke retired: the key that signs changed")
    # A second time it is the same end, and custody is not asked again.
    rc, out = revoke(b, kid)
    if rc != 0 or len(b.get()["asked"]) != 1:
        fail(f"revoke retired, twice: ended {rc}, custody asked {b.get()['asked']}")

@part("revoke a key of vouchryx")
def _():
    b = Box()
    kid = b.active("vouchryx")
    rc, out = revoke(b, kid)
    if rc != 0:
        return fail(f"revoke vouchryx: ended {rc}: {tail(out)}")
    s = b.get()
    at = next(k for k in s["keys"] if k["kid"] == kid)["revoked"]
    for svc in ("vouchryx", "tokenfuse-gateway", "tokenfuse-mcp-broker", "wardryx"):
        if s["box"][svc]["started"] < at:
            fail(f"revoke vouchryx: {svc} still runs with the set from before the revocation")
    if s["starts"][:1] != ["vouchryx"] or s["box"]["tokenfuse-gateway"]["started"] < s["box"]["vouchryx"]["ready"]:
        fail(f"revoke vouchryx: a door was restarted before vouchryx serves a new key: {s['starts']}")
    b.settled("revoke vouchryx", "nothing")

@part("revoke one half of the root, then replace the other")
def _():
    b = Box()
    es, ml = b.active("keyryx.delegation-root").split(",")
    rc, out = revoke(b, es)
    if rc != 0 or "keys rotate keyryx.delegation-root" not in out:
        fail(f"revoke a half: ended {rc}: {tail(out)}")
    b.settled("revoke a half", "keyryx.delegation-root")
    rc, out = rotate(b, "keyryx.delegation-root")
    if rc != 0:
        fail(f"revoke a half, then rotate: ended {rc}: {tail(out)}")
    if ml in b.active("keyryx.delegation-root"):
        fail("revoke a half, then rotate: the other half was not replaced")
    b.settled("revoke a half, then rotate", "keyryx.delegation-root")

@part("refused before anything changes")
def _():
    b = Box()
    kid, why = b.active("trailryx-root"), ["--why", "x"]
    evil = ["../../admin", "trailryx-root/rotate", "trailryx-root;id", "$(id)", "a b", "-rf", "trailryx-root\nx", "\x1b[2J", "wardryx-approval ", SECRET[7:], ""]
    cases = [["rotate", x, *why] for x in evil] + [["revoke", x, *why] for x in evil + [kid + "/revoke", kid[:-1], "trailryx-root"]]
    cases += [["rotate", "trailryx-root"], ["revoke", kid], ["rotate", "trailryx-root", "--why"], ["rotate", "trailryx-root", "--because", "x"], ["rotate"], [], ["forget"], ["resume", "x"], ["list", "x"]]
    cases += [["rotate", "trailryx-root", "--why", w] for w in ("", "  ", 'a "quote"', "two\nlines", "y" * 301, "back\\slash")]
    cases += [["rotate", "vouchryx", *why], ["revoke", "Z" * 43, *why], ["revoke", b.active("keyryx.delegation-root").split(",")[1], *why]]
    was = b.look()
    for c in cases:
        rc, out = b.run("keys", *c)
        if rc == 0 or "Nothing was changed" not in out:
            fail(f"refused: keys {c!r} ended {rc}: {tail(out)}")
        if b.look() != was:
            return fail(f"refused: keys {c!r} changed the box")
        # What was typed is not repeated: a key pasted by mistake would be.
        if len(c) > 1 and c[1] in evil and len(c[1]) > 6 and c[1].strip() not in NAMES and c[1] in out:
            fail(f"refused: keys {c[0]} repeats what was typed: {c[1]!r}")
    for flags, env, say in ((dict(old=True), {}, "Run ./install.sh first"), (dict(mute=True), {}, "did not answer"), (dict(off=["keyryx"]), {}, "not running"), ({}, dict(NOT_ROOT=1), "run as root")):
        b = Box(**flags)
        was = b.look()
        rc, out = rotate(b, "trailryx-root", **env)
        if rc == 0 or say not in out or "Nothing was changed" not in out or b.look() != was:
            fail(f"refused: a box with {flags or env} ended {rc}: {tail(out)}")
    b = Box()
    old = open(b.stack + "/compose.yaml").read().replace("KEYRYX_WITNESS_DELEGATION_ROOT_PIN", "SOMETHING_ELSE")
    open(b.stack + "/compose.yaml", "w").write(old)
    was = b.look()
    rc, out = rotate(b, "trailryx-root")
    if rc == 0 or "older version" not in out or b.look() != was:
        fail(f"refused: a box installed by an older version ended {rc}: {tail(out)}")
    os.remove(b.stack + "/.env")
    if "no .env there" not in rotate(b, "trailryx-root")[1]:
        fail("refused: a directory with no .env is not told so")

def stops(what, b, act, word, mend, finish=("keys", "resume"), closed=("nothing",)):
    rc, out = act()
    if rc == 0 or "good" in b.events():
        fail(f"{what}: ended {rc} and the journal reads {b.events()}")
    if word not in out or "keys resume" not in out:
        fail(f"{what}: does not say what happened and how to go on: {tail(out)}")
    mend()
    rc, out = b.run(*finish)
    if rc != 0:
        fail(f"{what}: resume ended {rc}: {tail(out)}")
    b.settled(what, *closed)

@part("the witness is down")
def _():
    b = Box(witness=False)
    stops("the witness is down", b, lambda: rotate(b, "trailryx-root"), "the witness has not covered it", lambda: b.set(witness=True), closed=["trailryx-root"])
    # An entry after the newest signed head is one the witness has not signed.
    b = Box(late=True)
    rc, out = rotate(b, "trailryx-root")
    if rc == 0 and "covers it" in out:
        n = len(open(b.dir + "/w/log.ndjson").readlines())
        size = json.loads(open(b.dir + "/w/heads.ndjson").readlines()[-1])["size"]
        log = [json.loads(l) for l in open(b.dir + "/w/log.ndjson").readlines()[:size]]
        end = os.path.getsize(b.dir + "/e/keyryx-custody.ndjson")
        if max([l["bytes"] for l in log if l["stream"] == "keyryx-custody.ndjson"] or [0]) < end:
            fail(f"the witness is late: `good` with {n - size} entries after the signed head")

@part("the new key never signs")
def _():
    b = Box(stuck=True)
    env = b.env()
    def mend():
        if b.env() != env:
            fail("the new key never signs: the pin moved to a key that does not sign")
        b.set(stuck=False)
    stops("the new key never signs", b, lambda: rotate(b, "trailryx-root"), "within 5 minutes", mend, closed=["trailryx-root"])

@part("a plane does not come back")
def _():
    for name, svc in (("trailryx-root", "record-seal"), ("keyryx.delegation-root", "vouchryx"), ("wardryx-approval", "wardryx")):
        b = Box()
        b.fix(svc, down=True)
        stops(f"{svc} does not come back", b, lambda: rotate(b, name), svc, lambda: b.fix(svc, down=False), closed=[name if name in PINS.values() else "nothing"])
    b = Box(override=True)
    stops("an override sets the pin", b, lambda: rotate(b, "trailryx-root"), "override", lambda: b.set(override=False), closed=["trailryx-root"])

@part("policy.yaml is broken")
def _():
    b = Box(policy_bad=True)
    was = b.look()
    rc, out = rotate(b, "wardryx-approval")
    if rc == 0 or "policy.yaml" not in out or b.look() != was:
        fail(f"broken policy: a rotation ended {rc}: {tail(out)}")
    # A revocation does not wait for it, and wardryx is left running.
    def mend():
        if b.active("wardryx-approval") == kid:
            fail("broken policy: the key was not revoked")
        if b.get()["starts"]:
            fail("broken policy: wardryx was restarted on a policy.yaml it refuses")
        b.set(policy_bad=False)
    kid = b.active("wardryx-approval")
    stops("broken policy", b, lambda: revoke(b, kid), "policy.yaml", mend)

@part("a full disk")
def _():
    for name in ("trailryx-root", "keyryx.delegation-root"):
        for room in range(0, 5):
            b = Box()
            env = b.env()
            rc, out = rotate(b, name, ROOM=room)
            os.path.exists(b.dir + "/made") and os.remove(b.dir + "/made")
            if rc == 0:
                fail(f"full disk ({room}): ended 0")
            if "Nothing was changed" in out and (b.env() != env or b.get()["asked"] or b.journal()):
                fail(f"full disk ({room}): says nothing was changed, and something was")
            for l in b.env_lines:
                if l.split("=")[0] not in PINS and l not in b.env():
                    fail(f"full disk ({room}): .env lost a line")
            if len(b.env().splitlines()) < len(b.env_lines):
                fail(f"full disk ({room}): .env is cut short")
            rc, out = b.run("keys", "resume") if b.journal() else rotate(b, name)
            if rc != 0:
                fail(f"full disk ({room}): with room again it ended {rc}: {tail(out)}")
            b.settled(f"full disk ({room})", name)
    b = Box()
    rc, out = revoke(b, b.active("trailryx-root"), ROOM=0)
    if rc == 0 or "keyryx admin revoke" not in out:
        fail(f"full disk: a revocation that cannot start does not say how to take the key away by hand: {tail(out)}")

@part("a second run")
def _():
    import fcntl
    b = Box()
    fd = os.open(b.stack, os.O_RDONLY)
    fcntl.flock(fd, fcntl.LOCK_EX)
    was = b.look()
    for args in (["keys", "rotate", "trailryx-root", "--why", "x"], ["keys", "resume"], []):
        rc, out = b.run(*args, HELD=1)
        if rc == 0 or "another install.sh is changing this box" not in out or b.look() != was:
            fail(f"a second run: {args or 'an install'} beside a key change ended {rc}: {tail(out)}")
    if b.run("keys", "list", HELD=1)[0] != 0:
        fail("a second run: list waits for the lock")
    os.close(fd)

@part("an open change")
def _():
    b = Box(witness=False)
    rotate(b, "trailryx-root")
    was = b.look()
    rc, out = rotate(b, "wardryx-approval")
    if rc == 0 or "keys resume" not in out or "Nothing was changed" not in out or b.look() != was:
        fail(f"an open change: another rotation ended {rc}: {tail(out)}")
    if "not finished" not in b.run("keys", "list")[1]:
        fail("an open change: list does not show it")
    b.set(witness=True)
    # A revocation does not wait for it, not even one of the key it was about.
    kid = b.active("trailryx-root")
    rc, out = revoke(b, kid)
    if rc != 0 or "still not finished" not in out:
        fail(f"an open change: a revocation beside it ended {rc}: {tail(out)}")
    rc, out = b.run("keys", "resume")
    if rc != 0:
        fail(f"an open change: resume ended {rc}: {tail(out)}")
    b.settled("an open change", "trailryx-root")
    for line in ("half a li", "2026-12-29T00:00:00Z good id=9"):
        with open(b.stack + "/.keys-history", "a") as f:
            f.write(line + "\n")
        was = b.look()
        for args in (["resume"], ["rotate", "trailryx-root", "--why", "x"]):
            rc, out = b.run("keys", *args)
            if rc == 0 or "cannot be read" not in out or b.look() != was:
                fail(f"an unreadable journal line {line!r}: keys {args[0]} ended {rc}: {tail(out)}")

@part("a pin set twice, and a reason in another alphabet")
def _():
    b = Box()
    with open(b.stack + "/.env", "a") as f:
        f.write("export TRAILRYX_KEYRYX_KID='old'\n")
    b.env_lines.append("export TRAILRYX_KEYRYX_KID='old'")
    b.env_lines = [l for l in b.env_lines if "TRAILRYX_KEYRYX_KID" not in l]
    rc, out = b.run("keys", "rotate", "trailryx-root", "--why", "щоквартальна зміна", LC_ALL="C")
    if rc != 0 or "щоквартальна зміна" not in b.journal():
        fail(f"a pin set twice: ended {rc}: {tail(out)}")
    b.settled("a pin set twice", "trailryx-root")
    if b.run("keys", "resume", LC_ALL="en_US.UTF-8")[0] != 0:
        fail("a reason in another alphabet is not read back")

def sweep(what, act, *names, step=1):
    b = Box()
    if act(b)[0] != 0:
        return fail(f"{what}: does not end without a crash")
    total = b.get()["calls"]
    if total < 15:
        return fail(f"{what}: only {total} calls to docker, so there was nothing to interrupt")
    def cut(at, side):
        b = Box()
        env = b.env()
        rc, out = act(b, CRASH_AT=f"{at}:{side}")
        if rc not in (137, -9):
            return fail(f"{what}: the run was not cut off at call {at} ({side}): {rc}")
        if "good" in b.events():
            return
        if b.journal():
            rc, out = b.run("keys", "resume")
        else:
            if b.env() != env or b.get()["asked"]:
                fail(f"{what}: cut off at call {at} ({side}), the box was changed and the journal does not know")
            rc, out = act(b)
        if rc != 0:
            return fail(f"{what}: cut off at call {at} ({side}), resume ended {rc}: {tail(out)}")
        b.settled(f"{what}, cut off at call {at} ({side})", *names)
        if b.get()["refused"]:
            fail(f"{what}, cut off at call {at} ({side}): a plane was started with a pin custody does not sign under")
    each([(f"{what} at {at} {side}", lambda at=at, side=side: cut(at, side)) for at in range(1, total + 1, step) for side in ("before", "after")])

def each(jobs):
    with ThreadPoolExecutor(os.cpu_count() or 2) as pool:
        for name, f in jobs:
            pool.submit(measure, name, f)

@part("crash: rotate trailryx-root")
def _():
    sweep("crash in rotate trailryx-root", lambda b, **e: rotate(b, "trailryx-root", **e), "trailryx-root")

@part("crash: rotate the delegation root")
def _():
    sweep("crash in rotate the root", lambda b, **e: rotate(b, "keyryx.delegation-root", **e), "keyryx.delegation-root", step=3)

@part("crash: revoke")
def _():
    sweep("crash in revoke", lambda b, **e: revoke(b, "K04_".ljust(43, "x"), **e), "trailryx-root", step=2)

quick = [p for p in parts if not p[0].startswith("crash")]
each(quick)
for p in parts:
    if p not in quick:
        measure(*p)
if not parts or len(ran) < len(parts):
    fail(f"{len(ran)} of {len(parts)} part(s) ran with KEYS_ONLY={ONLY!r}, so not everything was measured")
if problems:
    print(f"\n{len(problems)} problem(s). See CLAUDE.md invariant 99.")
    sys.exit(1)
print(f"OK: a key is changed with one command, and the change is finished wherever it stops ({len(parts)} parts, {Box.count} boxes).")
PY
