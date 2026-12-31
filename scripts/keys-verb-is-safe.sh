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
#        custody   answers no over a change it made, a half or an announcement it owes, as keyryx v0.2.4 does: what
#                  is owed is counted by the announcements in its outbox, not by the keys it made
#        stops     the witness down, a plane that does not come back, a policy.yaml wardryx refuses, a full
#                  disk, a second run: no `good`, the box is whole, and `resume` finishes
#        Docker    does not say whether a plane runs, once or for good: that is no "it does not run"
#        waiting   a key whose revocation is open is in no approved set and in no pin
#        planted   a key of the root nobody here made, before a change, during it and while it is open
#        install   copies the files of its tree by name, so nothing of another box comes with it
#        lock      a piped install, whose parent and child both reach the lock; a link in the lock's place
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

# FLAKY: {"ps:wardryx": [after, times]}: Docker does not answer that question so many times, after so many answers.
def flaky(what):
    f = S["flaky"].get(what)
    if f and f[0] > 0:
        f[0] -= 1
    elif f and f[1] > 0:
        f[1] -= 1
        err("Cannot connect to the Docker daemon at unix:///var/run/docker.sock.\n")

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

def has(type_, kid):
    return [type_, kid] in [x[:2] for x in S["said"]]

def announce(type_, k, **prev):  # False is an outbox that did not take it: 503 announce_failed, and the change stands
    if S["mute_bus"]:
        S["mute_bus"] -= 1
        return False
    S["said"].append([type_, k["kid"], k["name"]])
    S["outbox"].append([now + 7, json.dumps({"v": 1, "type": type_, "data": {"alg": k["alg"], "kid": k["kid"], "name": k["name"], **prev}}, separators=(",", ":"))])
    return True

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
    # LATE: the entry is written, and no head is signed over it.
    if not S["late"]:
        open(W + "/w/heads.ndjson", "a").write('{"size":%d,"root":"r","at":%d}\n' % (n, now))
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
    if svc == "record-seal" and S["seal_off"]:
        c["log"] = "trailryx-node: keyryx did not sign; 1 root(s) are queued and the plane carries on\nnothing sealed here to pack yet\n"
    if svc == "wardryx" and S["policy_bad"]:
        c["down"] = True

def by_id(cid):
    return next((s for s, c in S["box"].items() if c["id"] == cid), None)

def refuse(op, code):
    words = {404: "404 Not Found", 409: "409 Conflict", 500: "500 Internal Server Error", 503: "503 Service Unavailable"}
    err("keyryx admin: custody refused the %s: %s; the reason is in custody's log\n" % (op, words[code]))

# keyryx v0.2.4, internal/api/api.go: rotate, rotateRoot and revoke.
def admin(op, arg):
    S["asked"].append([op, arg])
    if S["plant"]:  # somebody puts a key of their own beside the ones this change makes
        key(S["plant"], "retired", retired=now)
        S["plant"] = ""
    if S["refuse"]:
        refuse(op, 500)
    def turn(h):
        if S["half"] and h.endswith("ml-dsa-65"):
            S["half"] -= 1
            refuse(op, 500)
        a = one(h, "active")
        if not announce("key_rotated", key(h, "next", activate_at=now + 120), previous_kid=a["kid"]):
            refuse(op, 503)
    def late(h):
        n = one(h, "next")
        if n and not has("key_rotated", n["kid"]) and not announce("key_rotated", n, previous_kid=one(h, "active")["kid"]):
            refuse(op, 503)
    if op == "rotate":
        hs = halves(arg)
        if not one(hs[0], "active"):
            refuse(op, 404)
        if len(hs) == 1:
            if one(arg, "next"):
                late(arg)
                refuse(op, 409)
            turn(arg)
        else:
            count = {h: sum(1 for x in S["said"] if x[0] == "key_rotated" and x[2] == h) for h in hs}
            due = [h for h in hs if count[h] < max(count.values()) and not one(h, "next")]
            if not due and any(one(h, "next") for h in hs):
                for h in hs:
                    late(h)
                refuse(op, 409)
            for h in due or hs:
                turn(h)
    else:
        k = next((k for k in S["keys"] if k["kid"] == arg), None)
        if not k:
            refuse(op, 404)
        was, name = k["state"], k["name"]
        if was != "revoked":
            k.update(state="revoked", revoked=now)
        if was == "active" and name != "vouchryx":
            n = one(name, "next")
            if n:
                n.update(state="active", activate_at=now)
            else:
                n = key(name, "active")
            S["replaced"][arg] = n["kid"]
        ok = has("key_revoked", arg) or announce("key_revoked", k)
        n = next((x for x in S["keys"] if x["kid"] == S["replaced"].get(arg)), None)
        if ok and n and not has("key_rotated", n["kid"]):
            ok = announce("key_rotated", n, previous_kid=arg)
        if not ok:
            refuse(op, 503)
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
        out(jwks([k for k in published(halves(m.group(1))) if not (S["unpublished"] and k in active(m.group(1)))]))
    if url.startswith("http://vouchryx:4310/"):
        ready = box["vouchryx"].get("ready")
        if url.endswith("/healthz"):
            out("", 0 if ready and now >= ready else 1)
        if S["empty"]:  # an answer that ended before its first byte
            out("")
        # STALE: it still answers with the set from before, whatever its registry says.
        out(jwks(published(["vouchryx"]) + ([k["kid"] for k in S["keys"] if k["name"] == "vouchryx" and k["state"] == "revoked"] if S["stale"] else [])))
    if url == "http://wardryx:8090/readyz":
        out("", 1 if box["wardryx"].get("down") else 0)
    out("", 1)

a = args
if a[0] == "compose" and "exec" in a and sys.stdin.read():  # compose exec reads stdin, which is the script in a piped run
    err("stub: compose exec was handed the caller's stdin\n", 125)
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
        if S["colon"] and a[5] == "revoke" and ":" in a[6]:  # keyryx 0.2.3, cmd/keyryx/admin.go, before the socket
            err('keyryx admin: "%s" is not a key name or a kid\n' % a[6], 2)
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
    flaky("ps:" + svc)
    c = S["box"].get(svc)
    out(c["id"] + "\n" if c else "")
if a[0] == "restart":
    start(by_id(a[1]))
    out(a[1] + "\n")
if a[0] == "logs":
    svc = by_id(a[3])
    # It reads its key sets once a minute, and each read that fails is a line. UNREAD: every one since it started.
    if svc == "wardryx" and S["unread"]:
        out("wardryx: approval key set from Keyryx not refreshed, keeping the set it has: timeout\nwardryx: agent-token sources not refreshed, keeping what they held: timeout\n")
    out(S["box"][svc].get("log", "started\n"))
if a[0] == "inspect":
    svc = by_id(a[3])
    if not svc:
        err("no such object\n")
    flaky("inspect:" + svc)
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
    if "-i" in a:
        sys.stdin.read()
    url = next((x for x in a if x.startswith("http://")), None)
    if url:
        fetch(url)
    if "check" in a:
        if "wardryx-that-runs:v1" not in a:
            err("stub: the wrong wardryx was asked\n", 125)
        if S["flaky"].get("check", [0, 0])[1]:
            S["flaky"]["check"][1] -= 1
            err("docker: Cannot connect to the Docker daemon.\n", 125)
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
SECRET_KID = "S" * 43  # base64url of 32 bytes: a secret can have the shape of a kid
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
        state = dict(serial=n, calls=0, keys=keys, outbox=[], witness=True, head_at=0, late=False, stuck=False, refuse=False, half=0, lost=False, mute=False,
                     old=False, colon=False, override=False, policy_bad=False, mute_bus=0, unpublished=False, stale=False, unread=False, seal_off=False, flaky={}, plant="", empty=False, said=[], replaced={}, box=box, starts=[], asked=[], refused=[])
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
    def served(self, name):  # what custody publishes for it, sorted: what keyryx's witness holds to its pin
        return ",".join(sorted(k["kid"] for h in HALF.get(name, [name]) for k in self.get()["keys"] if k["name"] == h and k["state"] != "revoked"))
    def want(self, pin):
        return self.served(PINS[pin]) if pin == "KEYRYX_WITNESS_DELEGATION_ROOT_PIN" else self.active(PINS[pin])
    def made(self, name):  # how many keys custody has made for it since the start
        return sum(1 for k in self.get()["keys"] if k["name"] == name and k["created"] >= 1_800_000_000)
    def plant(self, name="keyryx.delegation-root.es384", state="retired"):  # a key nobody on this box asked for
        s = self.get()
        s["serial"] += 1
        kid = f"K{s['serial']:02d}_".ljust(43, "x")
        s["keys"].append(dict(name=name, alg="ES384", kid=kid, mode="held", state=state, created=1, retired=2))
        self.put(s)
        return kid
    def custody(self, *args):  # custody's own command, typed by hand
        subprocess.run([f"{W}/bin/docker", "compose", "exec", "-T", "keyryx", "keyryx", "admin", *args], env=dict(os.environ, WORLD=self.dir), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, check=True)
    def later(self, seconds):
        t = int(open(self.dir + "/now").read())
        open(self.dir + "/now", "w").write(str(t + seconds))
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
        files = {f: open(f"{self.stack}/{f}").read() for f in sorted(os.listdir(self.stack)) if f != ".keys-lock"}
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
            want = self.want(pin)
            if self.pin(pin) != want:
                fail(f"{what}: {pin} in .env is {self.pin(pin)}, and it is to be {want}")
            for svc, c in s["box"].items():
                if pin in c["env"] and c["env"][pin] != want:
                    fail(f"{what}: {svc} runs with {pin}={c['env'][pin]}, and it is to be {want}")
        others = [l for l in self.env_lines if l.split("=")[0] not in PINS]
        if [l for l in self.env().splitlines() if l.split("=")[0] not in PINS] != others:
            fail(f"{what}: a line of .env that is no pin was changed")
        if stat.S_IMODE(os.stat(self.stack + "/.env").st_mode) != 0o600:
            fail(f"{what}: .env has mode {oct(os.stat(self.stack + '/.env').st_mode)}")
        ids = re.findall(r" intent id=(\d+)", self.journal())
        ends = re.findall(r" (?:good|refused|unannounced) id=(\d+)", self.journal())
        if not ids or sorted(ids) != sorted(ends):
            fail(f"{what}: the journal opened {ids} and closed {ends}")
        left = [f for f in os.listdir(self.stack) if ".keys." in f or "keys-room" in f or ".kept" in f]
        if left:
            fail(f"{what}: a copy is left behind: {left}")

def _probe_calls(name="trailryx-root"):  # the docker calls of one whole rotation, to find the ask among them
    b = Box()
    rotate(b, name)
    return b.dir + "/calls"

def hash_even(text):
    return sum(text.encode()) % 2 == 0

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
    # The first is for a box that has a directory: before anything that keeps what .env says, and after the piped
    # install has handed over to its child. The second is for the directory a first install has just made.
    calls = [m.start() for m in re.finditer(r"^keys_lock_install$", src, re.M)]
    boot, typed, made = (src.find(x) for x in ('\ntree_bootstrap "$@"\n', "\n# typed-mode: begin\n", '\nmkdir -p "$STACK_DIR"\n'))
    if len(calls) != 2 or not 0 < boot < calls[0] < typed < made < calls[1] < made + 200:
        fail("static: an install does not take the lock a key change holds between its tree and the first read of .env, so it can write an old pin back")
    if "keys_lock ||" not in block.split("keys_lock_install() {")[1].split("\n}")[0]:
        fail("static: an install does not take the lock a key change holds")
    # The kid of an ML-DSA-65 half has a colon in it, and `keys` hands it to custody's command line: 0.2.4 takes it.
    pins = re.findall(r"keyryx:v(\d+)\.(\d+)\.(\d+)@sha256:", open("compose.yaml").read())
    if not pins:
        fail("static: compose.yaml pins no keyryx release, so the custody `keys` asks was measured NOTHING")
    for v in sorted({tuple(int(x) for x in v) for v in pins}):
        if v < (0, 2, 4):
            fail("static: keyryx is pinned at v%d.%d.%d, below v0.2.4, the first that takes the kid of an ML-DSA-65 half" % v)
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
    if b.made("trailryx-root") != 1:
        fail(f"lost answer: custody made {b.made('trailryx-root')} new keys")
    if b.events() != ["intent", "asked", "good"]:
        fail(f"lost answer: the journal reads {b.events()}")
    b.settled("lost answer", "trailryx-root")

@part("rotate finishes what was begun by hand")
def _():
    b = Box()
    subprocess.run([f"{W}/bin/docker", "compose", "exec", "-T", "keyryx", "keyryx", "admin", "rotate", "trailryx-root"], env=dict(os.environ, WORLD=b.dir), stdout=subprocess.DEVNULL, check=True)
    rc, out = rotate(b, "trailryx-root")
    if rc != 0:
        fail(f"by hand: ended {rc}: {tail(out)}")
    if b.made("trailryx-root") != 1:
        fail("by hand: a rotation that waited to sign was made a second time")
    b.settled("by hand", "trailryx-root")

@part("rotate a root of which one half moved")
def _():
    b = Box(half=99)
    was = b.active("keyryx.delegation-root").split(",")
    rc, out = rotate(b, "keyryx.delegation-root")
    if rc == 0 or b.events() != ["intent"] or "keys resume" not in out:
        fail(f"half a root: ended {rc} with {b.events()}: {tail(out)}")
    # The half that moved signs now, so vouchryx must hold it already: the change is open, and the box works.
    if b.pin("VOUCHRYX_KEYRYX_ROOT_PIN") != b.active("keyryx.delegation-root") or b.get()["box"]["vouchryx"]["env"]["VOUCHRYX_KEYRYX_ROOT_PIN"] != b.active("keyryx.delegation-root"):
        fail("half a root: vouchryx is left with a pin nobody signs under while the change is open")
    b.set(half=0)
    rc, out = b.run("keys", "resume")
    if rc != 0:
        fail(f"half a root: resume ended {rc}: {tail(out)}")
    if set(was) & set(b.active("keyryx.delegation-root").split(",")):
        fail("half a root: one half still signs with its old key")
    b.settled("half a root")
    # Refused once, it is healed in the same run. The first half's announcement fails as well: the ask after that
    # writes it and says 409, and only then is the other half owed.
    for what, flags in (("one refusal", dict(half=1)), ("an announcement and then a half", dict(mute_bus=1))):
        b = Box(**flags)
        was = b.active("keyryx.delegation-root").split(",")
        rc, out = rotate(b, "keyryx.delegation-root")
        if rc != 0 or b.events() != ["intent", "asked", "good"]:
            fail(f"half a root, {what}: ended {rc} with {b.events()}: {tail(out)}")
        if set(was) & set(b.active("keyryx.delegation-root").split(",")):
            fail(f"half a root, {what}: one half still signs with its old key")
        b.settled(f"half a root, {what}")

@part("custody does not announce at first")
def _():
    # 503 announce_failed over a key that was made: asked again while it waits, custody announces it.
    for name, n in (("trailryx-root", 1), ("trailryx-root", 3), ("keyryx.delegation-root", 2)):
        b = Box(mute_bus=n)
        rc, out = rotate(b, name)
        what = f"announced late ({name}, {n})"
        if rc != 0 or b.events() != ["intent", "asked", "good"]:
            fail(f"{what}: ended {rc} with {b.events()}: {tail(out)}")
        if name == "trailryx-root" and b.made(name) != 1:
            fail(f"{what}: custody made {b.made(name)} new keys")
        b.settled(what, name)
    for name in ("trailryx-root", "wardryx-approval"):
        b = Box(mute_bus=2)
        rc, out = revoke(b, b.active(name))
        if rc != 0 or [x[0] for x in b.get()["said"]] != ["key_revoked", "key_rotated"]:
            fail(f"revoked and announced late ({name}): ended {rc}, announced {b.get()['said']}: {tail(out)}")

@part("custody never announces")
def _():
    b = Box(mute_bus=999)
    rc, out = rotate(b, "trailryx-root")
    if rc == 0 or b.events() != ["intent", "unannounced"] or "closed as unannounced" not in out:
        fail(f"never announced: ended {rc} with {b.events()}: {tail(out)}")
    b.settled("never announced", "trailryx-root")
    # Closed, so no round without an end, and no block on the next one.
    rc, out = b.run("keys", "resume")
    if rc != 0 or "no key change is unfinished" not in out:
        fail(f"never announced: resume ended {rc}: {tail(out)}")
    b.set(mute_bus=0)
    rc, out = rotate(b, "trailryx-root")
    if rc != 0:
        fail(f"never announced: the next rotation ended {rc}: {tail(out)}")
    b.settled("never announced, the next one", "trailryx-root")
    # The run died with the new key made and not announced, and resume came a day later: it signs by then.
    b = Box(mute_bus=1)
    calls = [i + 1 for i, l in enumerate(open(_probe_calls()).read().splitlines()) if '"rotate"' in l]
    rotate(b, "trailryx-root", CRASH_AT=f"{calls[0]}:after")
    b.later(86400)
    rc, out = b.run("keys", "resume")
    if b.made("trailryx-root") != 1 or b.events() != ["intent", "unannounced"]:
        fail(f"a day later: custody made {b.made('trailryx-root')} new keys and the journal reads {b.events()}: {tail(out)}")
    b.settled("a day later", "trailryx-root")
    # A revocation it does not confirm: the planes let go first, and the change stays open.
    b = Box(mute_bus=999)
    kid = b.active("wardryx-approval")
    rc, out = revoke(b, kid)
    if rc == 0 or b.events() != ["intent"] or "does not confirm" not in out or b.get()["starts"] != ["wardryx"]:
        fail(f"revoked and never announced: ended {rc} with {b.events()}, started {b.get()['starts']}: {tail(out)}")
    b.set(mute_bus=0)
    rc, out = b.run("keys", "resume")
    if rc != 0 or b.events() != ["intent", "good"]:
        fail(f"revoked and never announced: resume ended {rc} with {b.events()}: {tail(out)}")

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
    # A second time it is the same end, and one announcement.
    rc, out = revoke(b, kid)
    if rc != 0 or [x[0] for x in b.get()["said"]] != ["key_revoked"]:
        fail(f"revoke retired, twice: ended {rc}, custody announced {b.get()['said']}")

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
    b = Box(stale=True)
    stops("vouchryx still serves the revoked key", b, lambda: revoke(b, b.active("vouchryx")), "still holds", lambda: b.set(stale=False))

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
    # The pin of the witness is the served set: a retired half that is revoked leaves it too.
    rc, out = rotate(b, "keyryx.delegation-root")
    b.settled("revoke a half, then rotate twice", "keyryx.delegation-root")
    rc, out = revoke(b, next(k["kid"] for k in b.get()["keys"] if k["name"].endswith("es384") and k["state"] == "retired"))
    if rc != 0:
        fail(f"revoke a retired half: ended {rc}: {tail(out)}")
    b.settled("revoke a retired half", "keyryx.delegation-root")
    if not re.search(r"KEYRYX_WITNESS_DELEGATION_ROOT_PIN\s+agree", b.run("keys", "list")[1]):
        fail("revoke a retired half: list does not show the witness's pin to agree")
    env = b.env().replace(b.served("keyryx.delegation-root"), b.active("keyryx.delegation-root"))
    open(b.stack + "/.env", "w").write(env)
    if not re.search(r"KEYRYX_WITNESS_DELEGATION_ROOT_PIN\s+differ", b.run("keys", "list")[1]):
        fail("list: a witness pin that is only the pair that signs is not shown to differ")

@part("revoke the ML-DSA half of the root")
def _():
    # keyryx 0.2.4 takes the kid of an ML-DSA-65 key, the colon in it too.
    b = Box()
    es, ml = b.active("keyryx.delegation-root").split(",")
    rc, out = revoke(b, ml)
    if rc != 0 or ["revoke", ml] not in b.get()["asked"] or "keys rotate keyryx.delegation-root" not in out:
        return fail(f"revoke the ML-DSA half: ended {rc}, custody was asked {b.get()['asked']}: {tail(out)}")
    if ml in b.active("keyryx.delegation-root") or es not in b.active("keyryx.delegation-root"):
        fail("revoke the ML-DSA half: it still signs, or the other half was moved")
    b.settled("revoke the ML-DSA half", "keyryx.delegation-root")
    # One somebody planted is taken away the same way.
    b = Box()
    s = b.get()
    kid = "mldsa65:" + "P" * 43
    s["keys"].append(dict(name="keyryx.delegation-root.ml-dsa-65", alg="ML-DSA-65", kid=kid, mode="held", state="retired", created=1, retired=2))
    b.put(s)
    rc, out = revoke(b, kid)
    if rc != 0:
        return fail(f"revoke a planted ML-DSA half: ended {rc}: {tail(out)}")
    b.settled("revoke a planted ML-DSA half", "keyryx.delegation-root")

@part("an older custody refuses the ML-DSA half")
def _():
    b = Box(colon=True)
    es, ml = b.active("keyryx.delegation-root").split(",")
    env = b.env()
    rc, out = revoke(b, ml)
    if rc == 0 or b.events() != ["intent", "refused"] or b.env() != env or b.get()["starts"]:
        fail(f"older custody: ended {rc} with {b.events()}: {tail(out)}")
    for say in ("older than keyryx 0.2.4", "./install.sh", f"keys revoke {es}", "keys rotate keyryx.delegation-root", "Nothing was changed"):
        if say not in out:
            fail(f"older custody: the refusal does not say {say!r}: {tail(out)}")
    rc, out = b.run("keys", "resume")
    if rc != 0 or "no key change is unfinished" not in out:
        fail(f"older custody: the refused revocation was left open: {rc}: {tail(out)}")

@part("refused before anything changes")
def _():
    b = Box()
    kid, why = b.active("trailryx-root"), ["--why", "x"]
    evil = ["../../admin", "trailryx-root/rotate", "trailryx-root;id", "$(id)", "a b", "-rf", "trailryx-root\nx", "\x1b[2J", "wardryx-approval ", SECRET[7:], ""]
    cases = [["rotate", x, *why] for x in evil] + [["revoke", x, *why] for x in evil + [kid + "/revoke", kid[:-1], "trailryx-root"]]
    cases += [["rotate", "trailryx-root"], ["revoke", kid], ["rotate", "trailryx-root", "--why"], ["rotate", "trailryx-root", "--because", "x"], ["rotate"], [], ["forget"], ["resume", "x"], ["list", "x"]]
    cases += [["rotate", "trailryx-root", "--why", w] for w in ("", "  ", 'a "quote"', "two\nlines", "y" * 301, "back\\slash")]
    cases += [["rotate", "vouchryx", *why], ["revoke", "Z" * 43, *why]]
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
    # The witness has read the event, and an entry after its newest signed head is one it has not signed.
    b = Box(late=True)
    stops("the witness signs no head", b, lambda: rotate(b, "trailryx-root"), "the witness has not covered it", lambda: b.set(late=False), closed=["trailryx-root"])
    b = Box(witness=False)
    stops("the witness is down in a revocation", b, lambda: revoke(b, b.active("trailryx-root")), "the witness has not covered it", lambda: b.set(witness=True), closed=["trailryx-root"])

@part("what a plane says is read")
def _():
    b = Box(seal_off=True)
    stops("the seal does not sign", b, lambda: rotate(b, "trailryx-root"), "roots were not signed", lambda: (b.set(seal_off=False), subprocess.run([f"{W}/bin/docker", "restart", b.get()["box"]["record-seal"]["id"]], env=dict(os.environ, WORLD=b.dir), stdout=subprocess.DEVNULL)), closed=["trailryx-root"])
    for op, act in (("rotate", lambda b: rotate(b, "wardryx-approval")), ("revoke", lambda b: revoke(b, b.active("wardryx-approval"))), ("revoke of vouchryx's", lambda b: revoke(b, b.active("vouchryx")))):
        b = Box(unread=True)
        stops(f"wardryx does not read its keys, {op}", b, lambda: act(b), "could not read its key set", lambda: b.set(unread=False))
    b = Box(unpublished=True)
    stops("custody does not publish the key that signs", b, lambda: rotate(b, "trailryx-root"), "does not publish", lambda: b.set(unpublished=False), closed=["trailryx-root"])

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
    # A revocation does not wait for it, and wardryx is left running: it reads its keys again every minute.
    for name in ("wardryx-approval", "vouchryx"):
        b = Box(policy_bad=True)
        kid = b.active(name)
        rc, out = revoke(b, kid)
        if rc != 0 or b.events() != ["intent", "good"] or "no longer accepts " + kid not in out or "policy.yaml" not in out:
            fail(f"broken policy, revoke {name}: ended {rc} with {b.events()}: {tail(out)}")
        if "wardryx" in b.get()["starts"]:
            fail("broken policy: wardryx was restarted on a policy.yaml it refuses")
        # When those reads fail the key is still good, and nothing may sound as if it were not.
        b = Box(policy_bad=True, unread=True)
        kid = b.active(name)
        rc, out = revoke(b, kid)
        if rc == 0 or "good" in b.events() or "STILL ACCEPTS " + kid not in out or "docker stop" not in out or "no longer accepts" in out:
            fail(f"broken policy and no read, revoke {name}: ended {rc} with {b.events()}: {tail(out)}")
        if "wardryx" in b.get()["starts"]:
            fail("broken policy: wardryx was restarted on a policy.yaml it refuses")
        b.set(policy_bad=False, unread=False)
        rc, out = b.run("keys", "resume")
        if rc != 0 or "wardryx" not in b.get()["starts"]:
            fail(f"broken policy and no read, revoke {name}: resume ended {rc}: {tail(out)}")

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
    b.run("keys", "resume")
    file = b.stack + "/.keys-lock"
    if not os.path.isfile(file) or stat.S_IMODE(os.stat(file).st_mode) != 0o600:
        return fail("a second run: the lock is not a file of mode 0600, so anybody who can open the directory can hold it")
    fd = os.open(file, os.O_RDWR)
    fcntl.flock(fd, fcntl.LOCK_EX)
    was = b.look()
    for args in (["keys", "rotate", "trailryx-root", "--why", "x"], ["keys", "resume"], ["keys", "revoke", SECRET_KID, "--why", "x"]):
        rc, out = b.run(*args, HELD=1)
        if rc == 0 or "another install.sh is changing this box" not in out or b.look() != was:
            fail(f"a second run: {args} beside a key change ended {rc}: {tail(out)}")
        if args[1] == "revoke" and ("keyryx admin revoke <kid>" not in out or SECRET_KID in out):
            fail(f"a second run: a revocation that waits does not say how to take the key away by hand, or repeats what was typed: {tail(out)}")
    if b.run("keys", "list", HELD=1)[0] != 0:
        fail("a second run: list waits for the lock")
    os.close(fd)
    # A lock on the directory, which anybody can take, holds nobody up.
    fd = os.open(b.stack, os.O_RDONLY)
    fcntl.flock(fd, fcntl.LOCK_EX)
    if b.run("keys", "resume", HELD=1)[0] != 0:
        fail("a second run: a lock on the stack's directory, which any user can take, stops a key change")
    os.close(fd)
    for kind in ("link", "directory"):
        b = Box()
        victim = b.dir + "/victim"
        open(victim, "w").write("mine\n"); os.chmod(victim, 0o644)
        os.symlink(victim, b.stack + "/.keys-lock") if kind == "link" else os.mkdir(b.stack + "/.keys-lock")
        rc, out = b.run("keys", "rotate", "trailryx-root", "--why", "x", HELD=1)
        if rc == 0 or "is a link or no plain file" not in out or b.get()["asked"] or open(victim).read() != "mine\n" or stat.S_IMODE(os.stat(victim).st_mode) != 0o644:
            fail(f"a second run: a {kind} in the lock's place ended {rc}, or was written through: {tail(out)}")

# install.sh's own lines in its own order, down to the lock and no further: the rest would change the machine.
def installer(extra=""):
    def cut(a, b):
        m = re.search(rf"^{re.escape(a)}$.*?^{re.escape(b)}$", src, re.M | re.S)
        return m.group(0)
    order = [l for l in src.replace(block, "").split("\n") if re.fullmatch(r'tree_bootstrap "\$@"|keys_lock_install|keys_lock \|\| die .*|  keys_lock \|\| die .*|keys_unfinished|mkdir -p "\$STACK_DIR"', l)]
    body = cut("# tree-bootstrap: begin", "# tree-bootstrap: end").replace('\ntree_bootstrap "$@"\n', "\n")
    fns = "\n".join(re.search(rf"^{f}\(\).*$", src, re.M).group(0) for f in ("say", "note"))
    return "\n".join(["set -euo pipefail", 'STACK_DIR="${STACK_DIR:-/opt/agent-stack}"', re.search(r"^SELF=.*$", src, re.M).group(0), re.search(r'^STACK_VERSION=.*$', src, re.M).group(0), fns,
                      'die() { printf "!! %s\\n" "$*" >&2; exit 1; }', block, body] + order + [extra, 'echo "THE INSTALL WENT ON with ${STACK_TREE_VERIFIED:-its own tree}"', ""])

@part("a piped install over a box")
def _():
    b = Box()
    tree = b.dir + "/tree/stack-single"
    os.makedirs(tree)
    open(tree + "/install.sh", "w").write(installer())
    shutil.copy("compose.yaml", tree)
    subprocess.run(["tar", "-czf", b.dir + "/main.tar.gz", "-C", b.dir + "/tree", "stack-single"], check=True)
    e = dict(PATH=f"{W}/bin:/usr/bin:/bin", WORLD=b.dir, STACK_DIR=b.stack, HOME=b.dir, TMPDIR=b.dir, INSTALL_FROM_MAIN="1", STACK_MAIN_TARBALL="file://" + b.dir + "/main.tar.gz")
    def piped():
        return subprocess.run(["bash", "-s"], env=e, input=installer(), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    r = piped()
    if r.returncode != 0 or r.stdout.count("THE INSTALL WENT ON with main-unsigned") != 1:
        fail(f"a piped install over a box: ended {r.returncode}: its child waits for a lock its parent holds, or never ran: {tail(r.stdout)}")
    import fcntl
    fd = os.open(b.stack + "/.keys-lock", os.O_RDWR)
    fcntl.flock(fd, fcntl.LOCK_EX)
    r = piped()
    if r.returncode == 0 or "another install.sh is changing this box" not in r.stdout or "WENT ON" in r.stdout:
        fail(f"a piped install beside a key change: ended {r.returncode}: {tail(r.stdout)}")
    os.close(fd)

@part("keys through a pipe")
def _():
    b = Box()
    e = dict(PATH=f"{W}/bin:/usr/bin:/bin", WORLD=b.dir, STACK_DIR=b.stack, HOME=b.dir, TMPDIR=b.dir)
    r = subprocess.run(["bash", "-s", "--", "keys", "rotate", "trailryx-root", "--why", "x"], env=e, input=src, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if r.returncode != 0 or b.events() != ["intent", "asked", "good"]:
        fail(f"keys through a pipe: ended {r.returncode} with {b.events()}: {tail(r.stdout)}")
    b.settled("keys through a pipe", "trailryx-root")

@part("Docker does not say")
def _():
    # No answer is not "it does not run": the plane can be there, with the key that was taken away.
    cases = [("wardryx-approval", ["wardryx"]), ("vouchryx", ["vouchryx", "tokenfuse-gateway", "wardryx"]), ("trailryx-root", ["record-seal"]), ("keyryx.delegation-root", ["vouchryx", "keyryx-witness"])]
    for name, planes in cases:
        for svc in planes:
            what = f"Docker does not say whether {svc} runs, revoke of {name}"
            b = Box(flaky={"ps:" + svc: [0, 9999]})
            stops(what, b, lambda: revoke(b, b.active(name).split(",")[0]), "Docker did not", lambda: b.set(flaky={}))
            if svc not in b.get()["starts"]:
                fail(f"{what}: {svc} was never started again")
            b = Box(flaky={"ps:" + svc: [0, 3], "inspect:" + svc: [1, 2]})
            rc, out = revoke(b, b.active(name).split(",")[0])
            if rc != 0 or svc not in b.get()["starts"] or f"{svc} is not running" in out:
                fail(f"{what}, three times: ended {rc}, started {b.get()['starts']}: {tail(out)}")
    # The same in the middle: each question about wardryx after the first ones.
    for policy_bad in (False, True):
        for after in range(1, 9):
            for q in ("ps:wardryx", "inspect:wardryx"):
                b = Box(policy_bad=policy_bad, flaky={q: [after, 9999]})
                rc, out = revoke(b, b.active("wardryx-approval"))
                if "not running" in out or (policy_bad and "wardryx" in b.get()["starts"]):
                    fail(f"Docker stops saying ({q} after {after}, policy broken {policy_bad}): ended {rc}: {tail(out)}")
                if rc != 0 and "good" in b.events():
                    fail(f"Docker stops saying ({q} after {after}): ended {rc} with {b.events()}")
    b = Box(policy_bad=True, flaky={"ps:wardryx": [4, 9999]})
    rc, out = revoke(b, b.active("wardryx-approval"))
    if rc == 0 or "good" in b.events() or "no longer accepts" in out:
        fail(f"Docker stops saying while wardryx reads again: ended {rc} with {b.events()}: {tail(out)}")
    # The question put to the image is no verdict either: a wardryx that would not come back is not restarted on it.
    b = Box(policy_bad=True, flaky={"check": [0, 9999]})
    rc, out = revoke(b, b.active("wardryx-approval"))
    if rc == 0 or b.get()["starts"] or "Docker did not" not in out:
        fail(f"Docker does not check policy.yaml: ended {rc}, started {b.get()['starts']}: {tail(out)}")
    for q in ({"ps:wardryx": [0, 9999]}, {"check": [0, 9999]}, {"ps:keyryx": [0, 9999]}):
        b = Box(flaky=q)
        was = b.look()
        rc, out = rotate(b, "wardryx-approval")
        if rc == 0 or "Docker did not" not in out or "Nothing was changed" not in out or b.look() != was:
            fail(f"Docker does not say before a rotation ({q}): ended {rc}: {tail(out)}")
    b = Box(empty=True)
    stops("vouchryx answers with nothing", b, lambda: revoke(b, b.active("vouchryx")), "still holds", lambda: b.set(empty=False))

ROOT_NAME, ES = "keyryx.delegation-root", "keyryx.delegation-root.es384"
WITNESS = "KEYRYX_WITNESS_DELEGATION_ROOT_PIN"

@part("a key of the root nobody here made")
def _():
    def pinned():
        b = Box()
        rc, out = rotate(b, ROOT_NAME)
        if rc != 0:
            fail(f"a planted key: the first rotation ended {rc}: {tail(out)}")
        return b, out
    b, out = pinned()
    if "first time" not in out or any(k not in out for k in b.served(ROOT_NAME).split(",") if k not in b.active(ROOT_NAME)):
        fail(f"the first pin of the witness: the set is not shown, or not called the first: {tail(out)}")
    if "first time" in rotate(b, ROOT_NAME)[1]:
        fail("the second pin of the witness is called the first")
    for state in ("retired", "next"):
        b, _ = pinned()
        kid = b.plant(state=state)
        if state == "next":
            s = b.get(); s["keys"][-1]["activate_at"] = 9_999_999_999; b.put(s)
        was = b.look()
        for act in (lambda: rotate(b, ROOT_NAME), lambda: revoke(b, b.active(ROOT_NAME).split(",")[0])):
            rc, out = act()
            if rc == 0 or kid not in out or "Nothing was changed" not in out or b.look() != was:
                fail(f"a planted key ({state}): it was taken over, or not named: ended {rc}: {tail(out)}")
        # It is taken away with the same command, and then the box goes on.
        rc, out = revoke(b, kid)
        if rc != 0:
            fail(f"a planted key ({state}): its own revocation ended {rc}: {tail(out)}")
        b.settled(f"a planted key ({state}), revoked", ROOT_NAME)
        rc, out = rotate(b, ROOT_NAME)
        if rc != 0:
            fail(f"a planted key ({state}), revoked: the next rotation ended {rc}: {tail(out)}")
    # One that is gone, by custody's own command.
    b, _ = pinned()
    old = next(k["kid"] for k in b.get()["keys"] if k["name"] == ES and k["state"] == "retired")
    b.custody("revoke", old)
    was = b.look()
    rc, out = rotate(b, ROOT_NAME)
    if rc == 0 or old not in out or "Nothing was changed" not in out or b.look() != was:
        fail(f"a key of the root that is gone: not named: ended {rc}: {tail(out)}")
    # What the refusal of a revocation tells: custody's own command first, and this one after it.
    b, _ = pinned()
    kid = b.active(ROOT_NAME).split(",")[0]
    b.custody("revoke", kid)
    rc, out = revoke(b, kid)
    if rc != 0:
        fail(f"a revocation begun by hand: ended {rc}: {tail(out)}")
    b.settled("a revocation begun by hand", ROOT_NAME)
    b, _ = pinned()
    open(b.stack + "/.env", "a").write("")
    env = re.sub(rf"^{WITNESS}=.*$", f"{WITNESS}='{SECRET_KID[1:]}'", b.env(), flags=re.M)
    open(b.stack + "/.env", "w").write(env)
    rc, out = rotate(b, ROOT_NAME)
    if rc == 0 or SECRET_KID[1:] in out or "Nothing was changed" not in out:
        fail(f"a witness pin that is no list of kids: ended {rc}, or it is repeated: {tail(out)}")

@part("a key planted during a change")
def _():
    for first in (True, False):
        for op in ("rotate", "revoke"):
            what = f"planted during a {op} (first pin {first})"
            b = Box()
            if not first:
                rotate(b, ROOT_NAME)
            pin = b.pin(WITNESS)
            b.set(plant=ES)
            rc, out = rotate(b, ROOT_NAME) if op == "rotate" else revoke(b, b.active(ROOT_NAME).split(",")[0])
            mine = [k["kid"] for k in b.get()["keys"] if k["name"] == ES and k["state"] == "retired" and k["kid"] not in b.journal()]
            if rc == 0 or b.events()[-1] == "good" or b.pin(WITNESS) != pin or not mine or not all(k in out for k in mine):
                fail(f"{what}: it was taken over, or not named: ended {rc} with {b.events()}: {tail(out)}")
                continue
            rc, out = b.run("keys", "resume")
            if rc == 0 or b.pin(WITNESS) != pin:
                fail(f"{what}: resume took it over: ended {rc}: {tail(out)}")
            rc, out = revoke(b, mine[0])
            if rc != 0:
                fail(f"{what}: its own revocation ended {rc}: {tail(out)}")
            rc, out = b.run("keys", "resume")
            if rc != 0:
                fail(f"{what}: resume after that ended {rc}: {tail(out)}")
            b.settled(what, ROOT_NAME)
    # Planted while the change was open: what was approved is in the journal, and not what custody serves by then.
    b = Box(witness=False)
    calls = [i + 1 for i, l in enumerate(open(_probe_calls(ROOT_NAME)).read().splitlines()) if '"rotate"' in l]
    rotate(b, ROOT_NAME, CRASH_AT=f"{calls[0]}:after")
    kid = b.plant()
    rc, out = b.run("keys", "resume")
    if rc == 0 or kid not in out or b.pin(WITNESS) != []:
        fail(f"planted while the change was open: resume took it over: ended {rc}: {tail(out)}")
    # Nor does another change make a first pin of it: there is no pin yet, and there is an approved set.
    other = b.active(ROOT_NAME).split(",")[0]
    was = b.look()
    rc, out = revoke(b, other)
    if rc == 0 or kid not in out or "first time" in out or b.look() != was:
        fail(f"planted while the change was open: a revocation of another key took it over: ended {rc}: {tail(out)}")
    b.set(witness=True)
    for args in (("keys", "revoke", kid, "--why", "x"), ("keys", "resume"), ("keys", "revoke", other, "--why", "x")):
        rc, out = b.run(*args)
        if rc != 0:
            fail(f"planted while the change was open: {args[1]} after that ended {rc}: {tail(out)}")
    b.settled("planted while the change was open", ROOT_NAME)

@part("two revocations of the root, and the first never reached custody")
def _():
    # A key that waits to be taken away is in no approved set and in no pin, planted or not.
    for pinned in (True, False):
        for planted in (True, False):
            what = f"two revocations (pinned {pinned}, planted {planted})"
            b = Box()
            rotate(b, ROOT_NAME)
            if not pinned:  # the witness has no pin, and the box has a retired key to take away
                env = "".join(l + "\n" for l in b.env().splitlines() if not l.startswith(WITNESS))
                open(b.stack + "/.env", "w").write(env)
            kid = b.plant() if planted else next(k["kid"] for k in b.get()["keys"] if k["name"] == ES and k["state"] == "retired")
            before = b.pin(WITNESS)
            calls = open(b.dir + "/calls").read().count("\n")
            probe = Box()
            rotate(probe, ROOT_NAME)
            n = open(probe.dir + "/calls").read().count("\n")
            revoke(probe, next(k["kid"] for k in probe.get()["keys"] if k["name"] == ES and k["state"] == "retired"))
            ask = next(i for i, l in enumerate(open(probe.dir + "/calls").read().splitlines()[n:]) if '"revoke"' in l) + 1
            revoke(b, kid, CRASH_AT=f"{calls + ask}:before")
            if b.events()[-1] != "intent" or kid not in b.served(ROOT_NAME):
                fail(f"{what}: the first one was not cut off before custody was asked: {b.events()}")
            other = b.active(ROOT_NAME).split(",")[0]
            rc, out = revoke(b, other)
            if other in b.served(ROOT_NAME):
                fail(f"{what}: the second one was held up: ended {rc}: {tail(out)}")
            if rc == 0 or b.pin(WITNESS) != before or kid not in out or "keys resume" not in out:
                fail(f"{what}: the pin moved while a key waits to be taken away, or it is not named: ended {rc}: {tail(out)}")
            if any(kid in re.search(r" set=(\S+)", l).group(1) for l in b.journal().splitlines() if " intent " in l and other in l):
                fail(f"{what}: a key that waits to be taken away is in the approved set of the next change")
            rc, out = b.run("keys", "resume")
            if rc != 0 or {kid, other} & set(b.served(ROOT_NAME).split(",")):
                fail(f"{what}: resume ended {rc}: {tail(out)}")
            b.settled(what, ROOT_NAME)
            # Revoked, closed, and served again: a custody that was put back from an old copy.
            s = b.get()
            next(k for k in s["keys"] if k["kid"] == kid).update(state="retired")
            b.put(s)
            rc, out = rotate(b, ROOT_NAME)
            if rc == 0 or kid not in out or "Nothing was changed" not in out:
                fail(f"{what}: a revoked key that is served again was taken over: ended {rc}: {tail(out)}")

@part("two revocations of the root, and the second never reached custody")
def _():
    b, probe = Box(), Box()
    for x in (b, probe):
        rotate(x, ROOT_NAME)
        x.set(witness=False)
        revoke(x, x.active(ROOT_NAME).split(",")[0])
        x.set(witness=True)
    kid = next(k["kid"] for k in b.get()["keys"] if k["name"] == ES and k["state"] == "retired")
    n = open(probe.dir + "/calls").read().count("\n")
    revoke(probe, kid)
    ask = next(i for i, l in enumerate(open(probe.dir + "/calls").read().splitlines()) if i >= n and '"revoke"' in l) + 1
    revoke(b, kid, CRASH_AT=f"{ask}:before")
    if b.events()[-2:] != ["intent", "intent"] or kid not in b.served(ROOT_NAME):
        fail(f"the second revocation was not cut off before custody was asked: {b.events()}")
    rc, out = b.run("keys", "resume")
    if rc != 0 or kid in b.served(ROOT_NAME):
        fail(f"two open revocations: resume of the first waits for the second for ever: ended {rc}: {tail(out)}")
    b.settled("two open revocations", ROOT_NAME)

@part("a rotation and a revocation of the root that overlap")
def _():
    calls = [i + 1 for i, l in enumerate(open(_probe_calls(ROOT_NAME)).read().splitlines()) if '"rotate"' in l]
    for at in (f"{calls[0]}:before", f"{calls[0]}:after", None):
        for pinned in (False, True):
            for which in ("old", "now"):
                what = f"overlap (cut at {at}, pinned {pinned}, revoke {which})"
                b = Box()
                if pinned:
                    rotate(b, ROOT_NAME)
                    calls2 = b.get()["calls"]
                old = b.active(ROOT_NAME).split(",")[0]
                if at:
                    n, side = at.split(":")
                    rotate(b, ROOT_NAME, CRASH_AT=f"{int(n) + (calls2 if pinned else 0)}:{side}")
                else:
                    b.set(witness=False)
                    rotate(b, ROOT_NAME)
                    b.set(witness=True)
                if b.events()[-1] == "good":
                    fail(f"{what}: the rotation was not cut off, so nothing overlapped")
                rc, out = revoke(b, old if which == "old" else b.active(ROOT_NAME).split(",")[0])
                if rc != 0:
                    fail(f"{what}: the revocation ended {rc}: {tail(out)}")
                rc, out = b.run("keys", "resume")
                if rc != 0:
                    fail(f"{what}: resume ended {rc}: {tail(out)}")
                b.settled(what, ROOT_NAME)

@part("an install copies its tree and nothing of a box")
def _():
    want = subprocess.run(["git", "ls-files"], stdout=subprocess.PIPE, text=True, check=True).stdout.split()
    m = re.search(r'^STACK_TREE_FILES="([^"]*)"$', src, re.M)
    fn = re.search(r"^tree_copy\(\) \{.*?^\}$", src, re.M | re.S)
    if not m or not fn or len(re.findall(r'^ *tree_copy "\$HERE" "\$STACK_DIR" \|\| die ', src, re.M)) != 1 or re.search(r'cp -a "\$HERE', src):
        return fail("an install copies whatever lies in its tree over the stack's directory, the files of another box with it")
    names = m.group(1).split()
    missing = [f for f in want if not any(f == n or f.startswith(n + "/") for n in names)]
    if missing or len(want) < 100:
        fail(f"an install does not copy {missing[:5]} of its own tree")
    b = Box()
    here = b.dir + "/tree"
    theirs = [".keys-history", ".keys-history.kept", ".keys-lock", ".keys-history.keys.AbCdEf", ".install-history", ".install-history.kept", ".local-images", ".env", ".env.keys.AbCdEf", "policy.yaml",
              "guests.txt", "guest-callbacks.txt", "compose.override.yaml", "console-password", "guest-door/callback/Caddyfile", "keyryx/root.key", "keyryx/record-seal.key", "approver/approver.pem", "preview/k",
              "closure/secret", "delegation/x", "delegation-public/x", "environments/single.json", "identity/map", "typed/x", "broker/x", "upstream/anthropic/key", "drills/broker.key", "src/x"]
    ignored = [l.strip().rstrip("/") for l in open(".gitignore") if l.strip() and not l.startswith("#") and "*" not in l and l.strip() != ".DS_Store"]
    theirs += [i for i in ignored if not any(t == i or t.startswith(i + "/") for t in theirs)]
    kept = [t for t in theirs if hash_even(t)]  # the box has these already, and has none of the others
    for f in ["compose.yaml", "install.sh", "docs/a.md", "guest-door/Caddyfile", ".github/x", *theirs]:
        os.makedirs(os.path.dirname(f"{here}/{f}"), exist_ok=True)
        open(f"{here}/{f}", "w").write("the tree's\n")
    shutil.rmtree(b.stack); os.makedirs(b.stack)
    for f in kept:
        os.makedirs(os.path.dirname(f"{b.stack}/{f}"), exist_ok=True)
        open(f"{b.stack}/{f}", "w").write("the box's\n")
    r = subprocess.run(["bash", "-c", "\n".join(["set -euo pipefail", m.group(0), fn.group(0), f'tree_copy "{here}" "{b.stack}"'])], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if r.returncode:
        fail(f"an install copies its tree: ended {r.returncode}: {r.stdout}")
    for f in theirs:
        got = open(f"{b.stack}/{f}").read() if os.path.exists(f"{b.stack}/{f}") else None
        if got != ("the box's\n" if f in kept else None):
            fail(f"an install put the tree's {f} on the box: {got!r}")
    for f in ["compose.yaml", "install.sh", "docs/a.md", "guest-door/Caddyfile", ".github/x"]:
        if not os.path.exists(f"{b.stack}/{f}"):
            fail(f"an install did not copy {f}")

@part("an install names what it leaves behind")
def _():
    files = re.search(r'^STACK_OPERATOR_FILES="([^"]*)"$', src, re.M)
    fn = re.search(r"^tree_left_behind\(\) \{.*?^\}$", src, re.M | re.S)
    if not files or not fn or not re.search(r'^    tree_copy "\$HERE" "\$STACK_DIR" [^\n]*\n    tree_left_behind "\$HERE" "\$STACK_DIR"$', src, re.M):
        return fail("an install does not say which of the operator's files in its tree it leaves behind")
    names = files.group(1).split()
    # Every name git ignores is the operator's, and named here, or is what the box itself writes.
    own = {".secrets-history*", "keyryx.retired-*", "secrets.retired-*", ".install-history", ".keys-history", ".keys-history.kept", ".keys-lock", ".local-images", "src", "identity", "identity.check.*", "pii", "guest-door/callback", ".DS_Store"}
    lost = [i for i in (l.strip().rstrip("/") for l in open(".gitignore")) if i and not i.startswith("#") and i not in own and i not in names]
    if lost or "compose.override.yaml" not in names:
        fail(f"an install leaves {lost or 'compose.override.yaml'} behind and never says so")
    b = Box()
    here = b.dir + "/tree"
    def put(where, name, text):
        path = f"{where}/{name}" + ("/a.json" if name == "environments" else "")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        open(path, "w").write(text)
    def said():
        return subprocess.run(["bash", "-c", "\n".join(["set -euo pipefail", "note() { printf '%s\\n' \"$*\"; }", files.group(0), fn.group(0), f'tree_left_behind "{here}" "{b.stack}"'])], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout.splitlines()
    os.makedirs(here); shutil.rmtree(b.stack); os.makedirs(b.stack)
    if said():
        fail("an install names a file its tree does not have")
    for state, text, want in (("only in the tree", None, 1), ("different on the box", "other\n", 1), ("the same on the box", SECRET + "\n", 0)):
        for name in names:
            put(here, name, SECRET + "\n")
            if text:
                put(b.stack, name, text)
        out = said()
        for name in names:
            got = [l for l in out if l.startswith(f"{name} in {here} is not copied") and b.stack in l]
            if len(got) != want:
                fail(f"left behind, {state}: {name} is named {len(got)} time(s), want {want}")
        if len(out) != want * len(names) or SECRET in "".join(out):
            fail(f"left behind, {state}: says more than the names: {out}")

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
    # An install and `status` say it in the same words.
    said = subprocess.run(["bash", "-c", "\n".join([f'STACK_DIR="{b.stack}"', block, "keys_unfinished"])], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout
    if "NOT FINISHED: the rotation of trailryx-root" not in said or "keys resume" not in said:
        fail(f"an open change: an install and status do not say it: {said!r}")
    if len(re.findall(r"^ *keys_unfinished$", src, re.M)) != 3 or "keys_unfinished" not in src.split("\nstatus_main() {")[1].split("\n}")[0]:
        fail("an open change: status, the start of an install and its end do not each say it")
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
    rc, out = b.run("keys", "rotate", "trailryx-root", "--why", "τριμηνιαία αλλαγή", LC_ALL="C")
    if rc != 0 or "τριμηνιαία αλλαγή" not in b.journal():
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
