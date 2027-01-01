#!/usr/bin/env bash
#
# Enforces the second half of CLAUDE.md invariant 100: a rotation changes every end of a secret at once, carries it to
# every plane, shows the old value to its plane and is refused, and is finished wherever it stopped; and `keys rekey`
# starts custody and its witness from new roots with everything of the old ones moved aside.
#
# HOW
#   The real install.sh runs on a scratch box. docker, chown, date, sleep and the like are stubs; the docker one keeps a
#   small model of the box: each plane with the environment and the files it read when it started, the policy database
#   with a password of its own, custody whose state opens only under the root that wrapped it, its volumes as
#   directories. A plane answers a key by what it holds, so a half rotation shows as a plane that still takes the old
#   value or refuses the new one.
#     list       says internal, external and agree, and changes nothing
#     rotate     the whole class and one name; odd values around it; ends that do not agree; an external name
#     stops      a plane that does not come back, Docker that does not say, a full disk, a broken policy.yaml, a
#                console that makes no key, a link in a directory's place, a second run, an install in the middle
#     rekey      the plan and the word, custody dead, no witness, an unfinished key change, twice, held calls
#     back       a rekey that stopped before it empties a volume is undone by the commands it printed
#     crash      killed at calls to docker and at every rename and sync, and `resume` ends in the same place
#
# SECRETS_ALL=1 kills a run at twice as many renames and at every second call to docker. A sample is the default.
# SECRETS_SHARD=I/N takes every Nth of them, for .github/workflows/secrets-every-stop.yml.
# SECRETS_ONLY=REGEX runs the parts whose name matches, for the mutants in gates-have-teeth.sh.
#
# AND IT REFUSES TO REPORT OK ON NOTHING: no `# secrets:` block, or no part that ran, fails.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
if [ ! -f install.sh ] || [ ! -f compose.yaml ]; then
  echo "FAIL: no install.sh or compose.yaml, so nothing was measured"
  exit 1
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/secrets-verb.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
py="$(python3 -c 'import sys; print(sys.executable)')" || { echo "FAIL: no python3, so nothing was measured"; exit 1; }
{ printf '#!%s -IS\n' "$py"; cat <<'STUB'; } >"$work/bin/docker"
import hashlib, json, os, re, shutil, signal, subprocess, sys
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
def end(text="", code=0, to=sys.stdout):
    save()
    die_here("after")
    to.write(text)
    to.flush()
    sys.exit(code)
def err(text, code=1):
    end(text, code, sys.stderr)
# FLAKY: {"ps": [after, times]}: Docker does not answer so many times, after so many answers.
def flaky(what):
    f = S["flaky"].get(what)
    if f and f[0] > 0:
        f[0] -= 1
    elif f and f[1] > 0:
        f[1] -= 1
        err("Cannot connect to the Docker daemon.\n")
now = int(open(W + "/now").read())
iso = lambda t: datetime.fromtimestamp(t, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S") + ".123456789Z"
vol = lambda n: W + "/vols/" + n
def read(p):
    try:
        return open(p).read()
    except OSError:
        return None
def jread(p):
    t = read(p)
    return json.loads(t) if t else None
def custody():
    return jread(vol("keyryxstate") + "/state.json")
def put_custody(c):
    json.dump(c, open(vol("keyryxstate") + "/state.json", "w"))
HALVES = {"keyryx.delegation-root": ["keyryx.delegation-root.es384", "keyryx.delegation-root.ml-dsa-65"]}
halves = lambda n: HALVES.get(n, [n])
def key(c, name, state="active"):
    S["serial"] += 1
    kid = f"K{S['serial']:02d}_".ljust(43, "x")
    if name.endswith("ml-dsa-65"):
        kid = "mldsa65:" + kid
    c["keys"].append(dict(name=name, kid=kid, state=state, created=now))
    return kid
def announce(type_, kid):
    open(vol("events") + "/keyryx-custody.ndjson", "a").write(json.dumps({"type": type_, "data": {"kid": kid}}, separators=(",", ":")) + "\n")
runs = lambda s: S["box"].get(s, {}).get("up") and not S["box"][s].get("down")
# The witness signs a head once a minute over what the stream holds.
if runs("keyryx-witness") and now - S["head_at"] >= 60:
    S["head_at"] = now
    size = os.path.getsize(vol("events") + "/keyryx-custody.ndjson")
    open(vol("keyryxwitness") + "/log.ndjson", "a").write('{"kind":"stream","stream":"keyryx-custody.ndjson","bytes":%d,"prefix":"x"}\n' % size)
    n = len(open(vol("keyryxwitness") + "/log.ndjson").readlines())
    open(vol("keyryxwitness") + "/heads.ndjson", "a").write('{"size":%d,"root":"r"}\n' % n)
save()
die_here("before")

ENV = json.load(open(W + "/env.json"))    # service: {the container's name: [the names of .env it is made of]}
MOUNTS = json.load(open(W + "/mounts.json"))
def env_file():
    v = {}
    for l in open(".env", errors="surrogateescape"):
        m = re.match(r"\s*(?:export\s+)?([A-Z_0-9]+)=(.*)$", l.rstrip("\n"))
        if m:
            v[m.group(1)] = m.group(2)[1:-1] if m.group(2)[:1] == "'" else m.group(2)
    for n in list(v):  # compose: a variable of the shell wins over a line of .env
        v[n] = os.environ.get(n, v[n])
    return v
def rendered(svc):
    e = env_file()
    return {k: ",".join(x for x in (e.get(n, "") for n in names) if x) for k, names in ENV[svc].items()}
def files(svc):
    return {f: read(f) for f in MOUNTS.get(svc, [])}
sha = lambda t: hashlib.sha256((t or "").encode()).hexdigest()
def start(svc):
    c = S["box"][svc]
    S["serial"] += 1
    c.update(up=True, down=False, started=now, files=files(svc), log="started\n")
    S["starts"].append(svc)
    if svc in S["broken"]:
        c["down"] = True
    if svc == "keyryx":
        root, st = c["files"]["keyryx/root.key"], custody()
        if st is None and root:
            st = dict(root=root, keys=[])
            for n in ("wardryx-approval", "trailryx-root", "keyryx.delegation-root.es384", "keyryx.delegation-root.ml-dsa-65", "vouchryx"):
                key(st, n)
            put_custody(st)
        if not root or st["root"] != root:
            c["down"] = True  # its keys do not open under this root
    if svc == "keyryx-witness":
        root, st = c["files"]["keyryx/witness-root.key"], jread(vol("keyryxwitness") + "/state.json")
        if st is None and root:
            st = dict(root=root)
            json.dump(st, open(vol("keyryxwitness") + "/state.json", "w"))
            for f in ("log", "heads"):
                open(vol("keyryxwitness") + f"/{f}.ndjson", "a").close()
        if not root or st["root"] != root:
            c["down"] = True
    if svc == "wardryx":
        if S["policy_bad"] or f":{S['db']}@" not in c["env"]["WARDRYX_DB"]:
            c["down"] = True
    st = custody()
    act = lambda n: [k["kid"] for h in halves(n) for k in (st or {"keys": []})["keys"] if k["name"] == h and k["state"] == "active"]
    if svc == "record-seal":
        ok = c["env"]["TRAILRYX_KEYRYX_KID"] in act("trailryx-root") and seal_known(c["files"]["keyryx/record-seal.key"])
        c["log"] = "keyryx signed 1 root(s)\ncheck it with somebody else's code: x\n" if ok else "trailryx-node: keyryx did not sign; 1 root(s) are queued\nnothing sealed here to pack yet\n"
    if svc == "vouchryx":
        c["ready"] = set(act("keyryx.delegation-root")) <= set(c["env"]["VOUCHRYX_KEYRYX_ROOT_PIN"].split(","))
def seal_known(v):
    return bool(v) and runs("keyryx") and ("sha256:" + sha(v)) in (S["box"]["keyryx"]["files"]["keyryx/policy.json"] or "")
def by_id(cid):
    return next((s for s, c in S["box"].items() if c["id"] == cid), None)
def served(name):
    return [k["kid"] for k in (custody() or {"keys": []})["keys"] if k["name"] in halves(name) and k["state"] != "revoked"]
jwks = lambda kids: json.dumps({"keys": [{"kty": "EC", "kid": k} for k in kids]})
def fetch(url):
    m = re.match(r"http://([a-z0-9.-]+):\d+(/.*)$", url)
    svc, path = m.group(1), m.group(2)
    if not runs("keyryx-witness" if svc == "127.0.0.1" else svc) or svc in S["silent"]:
        end("", 1)
    if svc == "127.0.0.1":
        end(json.dumps({"witness_of": jread(vol("keyryxwitness") + "/state.json")["root"][:8]}))
    if svc == "keyryx" and path == "/v1/keys":
        end(json.dumps({"keys": custody()["keys"]}, separators=(",", ":")))
    if svc == "keyryx":
        end(jwks(served(path.rsplit("/", 1)[1])))
    if svc == "vouchryx":
        if path == "/healthz":
            end("", 0 if S["box"][svc].get("ready") else 1)
        end(jwks(served("vouchryx")))
    end("")
# What a plane says to a request, by what it holds itself.
def door(host, raw):
    e = S["box"][host]["env"]
    head, _, body = raw.partition("\r\n\r\n")
    h = {l.split(":", 1)[0].lower(): l.split(":", 1)[1].strip() for l in head.split("\r\n")[1:]}
    path = head.split(" ")[1]
    key_ = h.get("authorization", "").replace("Bearer ", "", 1) or h.get("x-fuse-key") or h.get("x-scopyx-key") or h.get("x-typryx-key") or ""
    S["shown"].append([host, path, key_ or h.get("x-fuse-declassify-key", "")])
    items = lambda n, sep=",": [x for x in e.get(n, "").split(sep) if x]
    first = lambda n, s: [x.split(s)[0] for x in items(n)]
    keep = S["keeps"].get(host, [])  # a plane that goes on taking what it took before
    known = lambda vals: key_ != "" and (key_ in vals or key_ in keep)
    if host == "tokenfuse-cloud":
        return 200 if known(first("TOKENFUSE_CLOUD_KEYS", ":")) else 401, ""
    if host == "wardryx":
        role = {x.split(":")[0]: x.split(":")[2] for x in items("WARDRYX_KEYS")}
        if not known(role):
            return 401, ""
        if path == "/v1/approvals":
            return 200, json.dumps(S["approvals"], separators=(",", ":"))
        return (200 if role.get(key_, "admin") == "admin" else 403), "[]"
    if host == "tokenfuse-gateway":
        if path.endswith("declassify"):
            ok = h.get("x-fuse-declassify-key") == e["TOKENFUSE_DECLASSIFY_KEY"] or h.get("x-fuse-declassify-key") in keep
            return 200, '{"error":"%s"}' % ("run_id is required: a clearance is about one run" if ok else "x-fuse-declassify-key is required on this gateway and did not match")
        if path == "/v1/runs":
            return 200 if known([e["TOKENFUSE_ADMIN_KEYS"]]) else 401, ""
        return 402 if known(first("TOKENFUSE_CLIENT_KEYS", ":")) else 401, ""
    if host == "scopyx":
        return 200 if known(first("SCOPYX_KEYS", "=")) else 401, ""
    if host == "typryx":
        return 200 if known(first("TYPRYX_KEYS", "=")) else 401, ""
    if host == "tokenfuse-mcp-broker":
        return 200 if known(first("TOKENFUSE_MCP_KEYS", ":")) else 401, ""
    if host == "vouchryx":
        return 400 if known(items("VOUCHRYX_REVOKE_KEYS")) else 401, ""
    if host == "keyryx":
        return 400 if seal_known(key_) or key_ in keep else 401, ""
    return 404, ""

# Docker starts a container that fell over again and again, so what was mended comes back by itself.
for n_, c_ in S["box"].items():
    if c_["up"] and c_.get("down") and n_ not in S["broken"]:
        start(n_)
a = args
if a[:2] == ["compose", "version"]:
    end("v2\n")
if a[0] == "compose":
    a = a[1:]
    while a[0] == "--profile":
        a = a[2:]
    if a[:5] == ["exec", "-T", "keyryx", "keyryx", "admin"]:
        if not runs("keyryx"):
            err("service keyryx is not running\n")
        if a[5] == "revoke":
            st = custody()
            k = next(k for k in st["keys"] if k["kid"] == a[6])
            if ":" in a[6].removeprefix("" if S.get("colon") else "mldsa65:"):  # keyryx 0.2.4; "colon": 0.2.3
                err('keyryx admin: "%s" is not a key name or a kid\n' % a[6])
            was, k["state"], k["revoked"] = k["state"], "revoked", now
            announce("key_revoked", a[6])
            if was == "active":
                key(st, k["name"])
            put_custody(st)
            end("{}\n")
        err("usage: keyryx admin rotate NAME | keyryx admin revoke KID\n", 2)
    if a[:3] == ["up", "-d", "--no-deps"]:
        flaky("up")
        for svc in a[3:]:
            if svc not in S["box"]:
                err(f"no such service: {svc}\n")
            c, new = S["box"][svc], rendered(svc)
            if new != c["env"] or not c["up"]:
                if new != c["env"]:
                    S["serial"] += 1
                    c["id"] = f"n{S['serial']}"
                c["env"] = new
                start(svc)
        end()
    if a[:3] == ["up", "--no-start", "--no-deps"]:
        flaky("nostart")
        for svc in a[3:]:
            c, new = S["box"][svc], rendered(svc)
            if new != c["env"]:
                S["serial"] += 1
                c.update(id=f"n{S['serial']}", env=new, up=False)
        end()
    err("stub: compose %r\n" % a)
if a[0] == "ps":
    flaky("ps")
    lab = [x.split("=", 2) for x in a if x.startswith("label=")]
    if any(x[1].endswith(".oneoff") and x[2] == "True" for x in lab):
        end("".join(f"{n} {n}\n" for n in S["oneoffs"]))
    svc = next((x[2] for x in lab if x[1].endswith(".service")), None)
    late = [s for s, n in S["listed"].items() if n > 0 and svc in (None, s) and not S["box"][s]["up"]]
    for s in late:
        S["listed"][s] -= 1
    got = [(s, c) for s, c in S["box"].items() if (svc in (None, s)) and (c["up"] or s in late or "-aq" in a or "-a" in a)]
    state = lambda c: (" running" if c["up"] else " exited") if ".State}}" in " ".join(a) else ""
    end("".join((f"{s} {c['id']}{state(c)}\n" if "--format" in a else c["id"] + "\n") for s, c in got))
if a[0] == "restart":
    start(by_id(a[1]))
    end()
if a[0] == "stop":
    svc = by_id(a[1])
    # LINGERS: {service: n}: Docker lists it so many times more after its stop. RISES: {service: another}: that one is
    # up again, once, when this one is stopped.
    if S["box"][svc]["up"]:
        S["listed"][svc] = S["lingers"].pop(svc, 0)
    S["box"][svc]["up"] = False
    S["stops"].append(svc)
    if svc in S["rises"]:
        start(S["rises"].pop(svc))
    end()
if a[0] == "logs":
    end(S["box"][by_id(a[3])]["log"])
if a[0] == "inspect":
    flaky("inspect")
    if a[3] in S["oneoffs"]:
        end("".join(f"{k}={v}\n" for k, v in S["oneoffs"][a[3]].items()) + "PATH=/bin\n")
    c, t = S["box"][by_id(a[3])], a[2]
    if "println" in t:
        end("".join(f"{k}={v}\n" for k, v in c["env"].items()) + "PATH=/bin\n")
    if ".Config.Env" in t:
        want = re.search(r'eq \. "([^"]*)"', t).group(1)
        end("yes\n" if want in [f"{k}={v}" for k, v in c["env"].items()] else "\n")
    if ".Config.Image" in t:
        end(by_id(a[3]) + "-image\n")
    if c.get("down"):
        c["started"] = now  # Docker starts it again and again
    t = t.replace("{{if .State.Health}}{{.State.Health.Status}}{{else}}healthy{{end}}", "healthy")
    end(t.replace("{{.State.Status}}", "running").replace("{{.State.StartedAt}}", iso(c["started"])) + "\n")
if a[0] == "exec":
    data = sys.stdin.read()
    svc = by_id(a[2])
    if svc != "policy-db":
        err("stub: exec in another container\n", 125)
    if S["box"][svc].get("down"):
        err("psql: could not connect\n", 2)
    if "-h" in " ".join(a):
        if data == S["db"] + "\n" or data.strip() in S["keeps"].get("policy-db", []):
            end("1\n")
        err('psql: error: FATAL:  password authentication failed for user "wardryx"\n', 2)
    S["db"] = re.search(r"ALTER ROLE wardryx PASSWORD '([^']*)'", data).group(1)
    end()
if a[0] == "run":
    if "-i" in a:
        raw = sys.stdin.read()
        host = a[-3]
        if not runs(host) or host in S["silent"]:
            end("")
        code, body = door(host, raw)
        end(f"HTTP/1.1 {code} X\r\nContent-Type: application/json\r\n\r\n{body}")
    url = next((x for x in a if x.startswith("http://")), None)
    if url:
        fetch(url)
    mounts = [(m.split(":")[0], m.split(":")[1], m.endswith(":ro")) for i, m in enumerate(a) if a[i - 1] == "-v"]
    if "approver-jwks" in a:
        if S["no_console"]:
            err("no\n")
        end(jwks(["A" + sha(read(mounts[0][0]))[:20]]))
    if "preview-key" in a:
        S["serial"] += 1
        open(mounts[0][0] + "/preview.key", "w").write(f"hpke-private:647a:P{S['serial']}_private\n")
        end(f"hpke:647a:R{S['serial']}_public-half\n")
    if "check" in a:
        flaky("check")
        if S["policy_bad"]:
            err("policy.yaml: line 3: cannot parse\n")
        end()
    if "sh" in a and mounts:
        where = {dst: (vol(src[len("agent-stack_"):]) if src.startswith("agent-stack_") else src) for src, dst, _ in mounts}
        cmd = a[a.index("sh"):]
        flaky("volume")
        if "/v" in where and "/r" in where:
            S["moved_under"] += [s for s in ("record-seal", "vouchryx", "wardryx", "keyryx-witness", "keyryx") if runs(s)]
        cmd = [re.sub(r"(?<![\w./*])(/[verw])(?=/|\s|$|\")", lambda m: where.get(m.group(1), m.group(1)), x) for x in cmd]
        r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        open(W + "/volumes.log", "a").write(r.stderr)
        end(r.stdout, r.returncode)
err("stub: docker %r\n" % args, 125)
STUB
{ printf '#!%s -IS\n' "$py"; cat <<'STUB'; } >"$work/bin/flock"
import fcntl, sys
try:
    fcntl.flock(int(sys.argv[-1]), fcntl.LOCK_EX | fcntl.LOCK_NB)
except OSError:
    sys.exit(1)
STUB
cat >"$work/bin/sleep" <<'STUB'
#!/bin/sh
read -r n <"$WORLD/now"
echo $((n + 4 * $1)) >"$WORLD/now"
STUB
{ printf '#!%s -IS\n' "$py"; cat <<'STUB'; } >"$work/bin/date"
import os, sys
from datetime import datetime, timezone
a = sys.argv[1:]
t = int(open(os.environ["WORLD"] + "/now").read())
if "-d" in a:
    t = int(a[a.index("-d") + 1].lstrip("@"))
print(datetime.fromtimestamp(t, timezone.utc).strftime(next(x for x in a if x.startswith("+"))[1:]))
STUB
printf '#!/bin/sh\n[ -n "${NOT_ROOT:-}" ] && echo 1000 || echo 0\n' >"$work/bin/id"
printf '#!/bin/sh\necho "$*" >>"$WORLD/chowns"\n' >"$work/bin/chown"
# A rename and a sync are where the box changes with no call to docker, so a run is killed at each of them too.
for tool in mv sync; do
  real=/bin/$tool
  [ "$tool" = mv ] || real=/usr/bin/true
  cat >"$work/bin/$tool" <<STUB
#!/bin/sh
echo $tool >>"\$WORLD/moves"
echo "$tool \$*" >>"\$WORLD/moves.args"
n="\$(wc -l <"\$WORLD/moves" | tr -d ' ')"
if [ "\${CRASH_MOVE:-}" = "\$n:before" ]; then kill -9 "\$RUN_PID"; exit 137; fi
if [ -n "\${NO_MOVE:-}" ] && [ "\$n" -ge "\${NO_MOVE_FROM:-0}" ]; then case "\$*" in *\$NO_MOVE*) echo "mv: No space left on device" >&2; exit 1 ;; esac; fi
$real "\$@"; rc=\$?
if [ "\${CRASH_MOVE:-}" = "\$n:after" ]; then kill -9 "\$RUN_PID"; exit 137; fi
exit \$rc
STUB
done
chmod +x "$work/bin/"*

SECRETS_WORK="$work" python3 - <<'PY'
import hashlib, json, os, re, shutil, stat, subprocess, sys, threading, time
from concurrent.futures import ThreadPoolExecutor
W, ROOT, ONLY = os.environ["SECRETS_WORK"], os.getcwd(), os.environ.get("SECRETS_ONLY", "")
problems, ran, parts, lock = [], [], [], threading.Lock()
src = open("install.sh").read()
def fail(msg):
    problems.append(msg)
    print("FAIL:", msg, flush=True)
def part(name):
    def wrap(f):
        if re.search(ONLY, name):
            parts.append((name, f))
        return f
    return wrap
def measure(name, f):
    try:
        t = time.time()
        f()
        ran.append(name)
        if os.environ.get("SECRETS_TIMES"):
            print(f"   {name}: {time.time() - t:.0f}s", flush=True)
    except Exception as e:
        fail(f"{name}: could not be measured: {type(e).__name__}: {e}")
tail = lambda out: " / ".join(l.strip() for l in out.strip().splitlines()[-4:])[-420:]
m = re.search(r"^# secrets: begin$.*?^# secrets: end$", src, re.M | re.S)
if not m:
    print("FAIL: install.sh has no '# secrets: begin' .. '# secrets: end' block: there is no `secrets` command, so a secret is changed by hand, one end at a time.")
    sys.exit(1)
block = m.group(0)

T = 1_800_000_000
ENV = {
    "policy-db": {"POSTGRES_PASSWORD": ["POLICY_DB_PASSWORD"]},
    "tokenfuse-cloud": {"TOKENFUSE_CLOUD_KEYS": ["CLOUD_KEYS"]},
    "wardryx": {"WARDRYX_KEYS": ["WARDRYX_KEYS"], "WARDRYX_DB": ["POLICY_DB_DSN"], "WARDRYX_APPROVAL_SECRET": ["APPROVAL_SECRET"], "WARDRYX_PREVIEW_RECIPIENT": ["WARDRYX_PREVIEW_RECIPIENT"]},
    "scopyx": {"SCOPYX_KEYS": ["SCOPYX_KEYS"], "SCOPYX_WARDRYX_KEY": ["SCOPYX_WARDRYX_KEY"]},
    "scopyx-browser": {"SCOPYX_KEYS": ["SCOPYX_KEYS"], "SCOPYX_WARDRYX_KEY": ["SCOPYX_WARDRYX_KEY"]},
    "typryx": {"TYPRYX_KEYS": ["TYPRYX_KEYS"]},
    "tokenfuse-mcp-broker": {"TOKENFUSE_MCP_KEYS": ["TOKENFUSE_MCP_KEYS"], "TOKENFUSE_MCP_SECRETS": ["TOKENFUSE_MCP_SECRETS"], "TOKENFUSE_WARDRYX_KEY": ["WARDRYX_GATEWAY"]},
    "vouchryx": {"VOUCHRYX_REVOKE_KEYS": ["VOUCHRYX_REVOKE_KEYS", "CONSOLE_REVOKE_KEY"], "VOUCHRYX_KEYRYX_ROOT_PIN": ["VOUCHRYX_KEYRYX_ROOT_PIN"]},
    "tokenfuse-gateway": {"TOKENFUSE_ADMIN_KEYS": ["GATEWAY_ADMIN"], "TOKENFUSE_DECLASSIFY_KEY": ["GATEWAY_DECLASSIFY_KEY"], "TOKENFUSE_CLOSURE_SECRET": ["CLOSURE_SECRET"], "TOKENFUSE_CLOUD_KEY": ["CLOUD_ADMIN"], "TOKENFUSE_WARDRYX_KEY": ["WARDRYX_GATEWAY"], "TOKENFUSE_CLIENT_KEYS": ["GATEWAY_CLIENT_KEYS"]},
    "tokenfuse-gateway-openai": {"TOKENFUSE_ADMIN_KEYS": ["GATEWAY_ADMIN"], "TOKENFUSE_DECLASSIFY_KEY": ["GATEWAY_DECLASSIFY_KEY"], "TOKENFUSE_CLOUD_KEY": ["CLOUD_ADMIN"], "TOKENFUSE_WARDRYX_KEY": ["WARDRYX_GATEWAY"]},
    "costcrew-run": {"ANTHROPIC_API_KEY": ["GATEWAY_COSTCREW_KEY"]},
    "console": {"TOKENFUSE_CLOUD_ADMIN_KEY": ["CLOUD_ADMIN"], "TOKENFUSE_GATEWAY_ADMIN_KEY": ["GATEWAY_ADMIN"], "WARDRYX_ADMIN_KEY": ["WARDRYX_ADMIN"], "GENARYX_COPILOT_FUSE_KEY": ["GENARYX_COPILOT_FUSE_KEY"]},
    "record-seal": {"TRAILRYX_KEYRYX_KID": ["TRAILRYX_KEYRYX_KID"]},
    "keyryx-witness": {"KEYRYX_WITNESS_DELEGATION_ROOT_PIN": ["KEYRYX_WITNESS_DELEGATION_ROOT_PIN"]},
    "keyryx": {},
}
MOUNTS = {"keyryx": ["keyryx/root.key", "keyryx/policy.json"], "keyryx-witness": ["keyryx/witness-root.key"], "record-seal": ["keyryx/record-seal.key"], "wardryx": ["approver-public/approver-jwks.json"],
          "console": ["approver/approver.pem", "console-revoke/revoke.key", "closure/secret", "preview/preview.key"], "tokenfuse-mcp-broker": ["broker/key"]}
FILES = {"CLOSURE_SECRET": "closure/secret", "CONSOLE_REVOKE_KEY": "console-revoke/revoke.key", "GATEWAY_BROKER_KEY": "broker/key"}
ODD = r"a b$c`d\e&f\1%s\"g#h=" + "\u00e9"
PINS = ("TRAILRYX_KEYRYX_KID", "VOUCHRYX_KEYRYX_ROOT_PIN", "KEYRYX_WITNESS_DELEGATION_ROOT_PIN")
VOLS = ("keyryxstate", "keyryxwitness", "keyryxattest")
word = lambda tag, n=40: (tag + hashlib.sha256(tag.encode()).hexdigest() * 2)[:n]

class Box:
    count = 0
    def __init__(self, **flags):
        with lock:
            Box.count += 1
            self.dir = f"{W}/box{Box.count}"
        self.stack = self.dir + "/stack"
        off = flags.pop("off", []) + ["costcrew-run"]  # a run of its own, which leaves no container
        asleep = flags.pop("asleep", [])
        own = flags.pop("own_keys", False)
        os.makedirs(self.stack)
        for v in VOLS + ("events", "records"):
            os.makedirs(f"{self.dir}/vols/{v}")
        s = self.old = {n: word(n) for n in ("CLOUDS", "WADMIN", "WGATE", "GADMIN", "GDECL", "SCOPYX", "SCOPYXAGENT", "TYPRYX", "MCP", "DRILLB", "VREVOKE", "CREVOKE", "FELYX", "DRILLS", "BROKER")}
        s["DB"], s["APPR"], s["CLOS"], s["SEAL"] = word("DB", 32), word("APPR", 64), word("CLOS", 48), word("SEAL", 48)
        self.outside = {n: word(n) for n in ("OPERATORSCOPYX", "OPERATORMCP", "OPERATORREVOKE", "OPERATORVAULT", "OPERATORVIEW", "OPENAIDOOR", "AGENTKEY", "NAMEDKEY")}
        o = self.outside
        kid = lambda n, ml=False: ("mldsa65:" if ml else "") + f"K{n:02d}_".ljust(43, "x")
        self.env0 = [
            "# a line of the operator's", f"POLICY_DB_PASSWORD={s['DB']}", f"POLICY_DB_DSN=postgres://wardryx:{s['DB']}@policy-db:5432/wardryx?sslmode=disable", f"APPROVAL_SECRET={s['APPR']}",
            f"CLOUD_KEYS={s['CLOUDS']}:default:admin,{o['OPERATORVIEW']}:default:viewer", f"CLOUD_ADMIN={s['CLOUDS']}", f"WARDRYX_KEYS={s['WADMIN']}:default:admin,{s['WGATE']}:default:pep", f"WARDRYX_ADMIN={s['WADMIN']}", f"WARDRYX_GATEWAY={s['WGATE']}",
            f"GATEWAY_ADMIN={s['GADMIN']}", f"GATEWAY_DECLASSIFY_KEY={s['GDECL']}", f"SMTP_PASS='{ODD}'",
            f"SCOPYX_KEYS='{s['SCOPYX']}=agent://local.invalid/default-agent,{o['OPERATORSCOPYX']}=agent://mine/a,{s['SCOPYXAGENT']}=agent://local/agents/operator'", f"SCOPYX_WARDRYX_KEY='{s['WGATE']}'",
            f"TYPRYX_KEYS={s['TYPRYX']}=agent://local.invalid/default-agent", f"TOKENFUSE_MCP_KEYS={s['MCP']}:stack-single,{o['OPERATORMCP']}:mine,{s['DRILLB']}:drills-broker",
            f"TOKENFUSE_MCP_SECRETS='typryx_key={s['TYPRYX']},scopyx_key_operator={s['SCOPYXAGENT']},crm_key={o['OPERATORVAULT']}'", "TOKENFUSE_MCP_SECRET_SCOPES='typryx_key=tools:ask|ask_freeform|list_questions'",
            f"VOUCHRYX_REVOKE_KEYS={s['VREVOKE']},{o['OPERATORREVOKE']}", f"OPENAI_DOOR_CLIENT_KEYS='{o['OPENAIDOOR']}:chat'", f"CONSOLE_REVOKE_KEY={s['CREVOKE']}", f"CLOSURE_SECRET={s['CLOS']}", "GATEWAY_BIND=127.0.0.1", f"# was {s['WGATE']}x before", f"# and {s['WGATE']}_x, y-{s['WGATE']}",
            f"GENARYX_COPILOT_FUSE_KEY='{s['FELYX']}'", f"GATEWAY_AGENT_KEY='{o['AGENTKEY']}'", f"GATEWAY_DRILLS_KEY='{s['DRILLS']}'", f"GATEWAY_BROKER_KEY='{s['BROKER']}'", f"GATEWAY_AGENT_KEYS='{o['NAMEDKEY']}:agent-recon'",
            f"GATEWAY_CLIENT_KEYS='{s['FELYX']}:felyx,{o['AGENTKEY']}:agents,{s['DRILLS']}:drills,{s['BROKER']}:broker,{s['MCP']}:stack-single,{s['DRILLB']}:drills-broker,{o['NAMEDKEY']}:agent-recon'",
            "WARDRYX_PREVIEW_RECIPIENT='hpke:647a:R0_public-half'", "VOUCHRYX_SIGNER='keyryx'", "VOUCHRYX_ISSUER='https://issuer.example'", f"TRAILRYX_KEYRYX_KID={kid(2)}", f"VOUCHRYX_KEYRYX_ROOT_PIN='{kid(3)},{kid(4, True)}'"]
        if not own:
            self.env0.append("GATEWAY_IDENTITY_MINTED='1'")
        self.write(".env", "\n".join(self.env0) + "\n")
        shutil.copy("compose.yaml", self.stack)
        self.write("policy.yaml", "rules: []\n")
        self.files0 = {"closure/secret": s["CLOS"], "console-revoke/revoke.key": s["CREVOKE"], "broker/key": s["BROKER"], "drills/broker.key": s["DRILLB"], "agent-key": o["AGENTKEY"] + "\n",
                       "keyryx/record-seal.key": s["SEAL"], "keyryx/root.key": "a" * 64, "keyryx/witness-root.key": "b" * 64, "keyryx/policy.json": '{"digest":"sha256:%s"}' % hashlib.sha256(s["SEAL"].encode()).hexdigest(),
                       "approver/approver.pem": "old approver key\n", "approver-public/approver-jwks.json": '{"keys":[{"kid":"Aold"}]}', "preview/preview.key": "hpke-private:647a:P0_private\n", "preview-public/recipient": "hpke:647a:R0_public-half\n"}
        for f, t in self.files0.items():
            self.write(f, t)
        keys = [dict(name=n, kid=kid(i + 1, "ml-dsa" in n), state="active", created=T - 9000) for i, n in enumerate(["wardryx-approval", "trailryx-root", "keyryx.delegation-root.es384", "keyryx.delegation-root.ml-dsa-65", "vouchryx"])]
        self.kids = [k["kid"] for k in keys]
        self.vol("keyryxstate", "state.json", json.dumps(dict(root="a" * 64, keys=keys)))
        self.vol("keyryxwitness", "state.json", json.dumps(dict(root="b" * 64)))
        self.vol("keyryxwitness", "log.ndjson", '{"kind":"stream","stream":"wardryx.ndjson","bytes":9}\n')
        self.vol("keyryxwitness", "heads.ndjson", '{"size":1,"root":"r"}\n')
        self.vol("keyryxattest", "acme.att", "attested by the old witness\n")
        self.vol("events", "keyryx-custody.ndjson", "")
        self.vols0 = {v: self.tree(f"{self.dir}/vols/{v}") for v in VOLS}
        json.dump(ENV, open(self.dir + "/env.json", "w")); json.dump(MOUNTS, open(self.dir + "/mounts.json", "w"))
        open(self.dir + "/now", "w").write(str(T)); open(self.dir + "/calls", "w").close(); open(self.dir + "/moves", "w").close()
        self.put(dict(serial=20, calls=0, db=s["DB"], box={}, flaky={}, silent=[], broken=[], keeps={}, oneoffs={}, approvals=[], policy_bad=False, no_console=False, head_at=T, starts=[], stops=[], shown=[], lingers={}, listed={}, rises={}, moved_under=[]))
        st, e = self.get(), self.env()
        for i, svc in enumerate(ENV):
            if svc in off:
                continue
            env = {k: ",".join(x for x in (e.get(n, "") for n in names) if x) for k, names in ENV[svc].items()}
            st["box"][svc] = dict(id=f"c{i}", up=svc not in asleep, down=False, started=T - 5000, env=env, ready=True, files={f: self.read(f) for f in MOUNTS.get(svc, [])}, log="nothing sealed here to pack yet\n")
        st.update(flags)
        self.put(st)
    def write(self, f, t):
        p = f"{self.stack}/{f}"
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, "w").write(t); os.chmod(p, 0o600)
    def read(self, f):
        p = f"{self.stack}/{f}"
        return open(p).read() if os.path.isfile(p) else None
    def vol(self, v, f, t):
        open(f"{self.dir}/vols/{v}/{f}", "w").write(t)
    def tree(self, d):
        return {os.path.relpath(os.path.join(p, f), d): open(os.path.join(p, f)).read() for p, _, fs in os.walk(d) for f in fs}
    def get(self):
        return json.load(open(self.dir + "/state.json"))
    def put(self, s):
        json.dump(s, open(self.dir + "/state.json", "w"))
    def set(self, **kw):
        s = self.get(); s.update(kw); self.put(s)
    def env(self):
        return {l.split("=", 1)[0]: l.split("=", 1)[1].strip("'") for l in (self.read(".env") or "").splitlines() if "=" in l and not l.startswith("#")}
    def journal(self):
        return self.read(".secrets-history") or ""
    def marks(self):
        return [l.split()[1] for l in self.journal().splitlines()]
    def retired(self, kind):
        return sorted(f for f in os.listdir(self.stack) if f.startswith(kind + ".retired-"))
    def custody(self):
        return json.loads(open(f"{self.dir}/vols/keyryxstate/state.json").read())["keys"]
    def look(self):  # all a refused command must leave alone
        s = self.get()
        return json.dumps([{f: t for f, t in self.tree(self.stack).items() if f not in (".keys-lock",)}, {v: self.tree(f"{self.dir}/vols/{v}") for v in VOLS}, s["db"], {k: [c["id"], c["up"], c["started"]] for k, c in s["box"].items() if not c["down"]}])
    def run(self, *args, **env):
        e = dict(PATH=f"{W}/bin:/usr/bin:/bin:/usr/sbin:/sbin", WORLD=self.dir, STACK_DIR=self.stack, HOME=self.dir, TMPDIR=self.dir)
        e.update({k: str(v) for k, v in env.items()})
        for _ in range(60):
            r = subprocess.run(["bash", "-c", 'umask "${BOX_UMASK:-022}"; export RUN_PID=$$; exec "$BASH" "$0" "$@"', ROOT + "/install.sh", *args], env=e, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
            r.stdout = r.stdout.decode("utf-8", "replace")
            if r.returncode in (-11, 139):  # bash itself fell over
                continue
            if "another install.sh" not in r.stdout or env.get("HELD"):
                break
            time.sleep(0.05)
        values = set(self.old.values()) | set(self.outside.values()) | {ODD, "a" * 64, "b" * 64}
        now = self.env()
        for n in ("POLICY_DB_PASSWORD", "APPROVAL_SECRET", "CLOUD_ADMIN", "WARDRYX_ADMIN", "WARDRYX_GATEWAY", "GATEWAY_ADMIN", "GENARYX_COPILOT_FUSE_KEY", "CLOSURE_SECRET", "CONSOLE_REVOKE_KEY"):
            values.add(now.get(n) or ODD)
        values.add(self.read("keyryx/record-seal.key") or ODD)
        for where, text in (("a message", r.stdout), ("the journal", self.journal()), ("an argument of docker", open(self.dir + "/calls").read())):
            if any(v in text for v in values):
                fail(f"{' '.join(args[:3])}: a secret reached {where}")
        return r.returncode, r.stdout
    def settled(self, what, untouched=(), pins_too=False, asleep=()):
        """Where every finished rotation ends: one value at each end, in each file and in each plane, and the old one refused."""
        s, e = self.get(), self.env()
        old = {n: v for n, v in self.old.items() if n not in untouched}
        for n, v in old.items():
            hits = [l.split("=")[0] for l in (self.read(".env") or "").splitlines() if re.search(rf"(?<![A-Za-z0-9_-]){v}(?![A-Za-z0-9_-])", l)]
            if hits:
                fail(f"{what}: .env still holds the old {n} in {hits}")
        w = e["WARDRYX_KEYS"].split(",")
        ends = {"POLICY_DB_DSN": f":{e['POLICY_DB_PASSWORD']}@" in e["POLICY_DB_DSN"], "CLOUD_KEYS": e["CLOUD_KEYS"].startswith(e["CLOUD_ADMIN"] + ":default:admin,"), "WARDRYX_KEYS": w == [e["WARDRYX_ADMIN"] + ":default:admin", e["WARDRYX_GATEWAY"] + ":default:pep"],
                "SCOPYX_WARDRYX_KEY": e["SCOPYX_WARDRYX_KEY"] == e["WARDRYX_GATEWAY"], "TOKENFUSE_MCP_SECRETS": e["TOKENFUSE_MCP_SECRETS"].startswith("typryx_key=" + e["TYPRYX_KEYS"].split("=")[0] + ","),
                "GATEWAY_CLIENT_KEYS": all(x in e["GATEWAY_CLIENT_KEYS"].split(",") for x in [e["GENARYX_COPILOT_FUSE_KEY"] + ":felyx", e["GATEWAY_DRILLS_KEY"] + ":drills", e["GATEWAY_BROKER_KEY"] + ":broker"] + [x for x in e["TOKENFUSE_MCP_KEYS"].split(",") if not x.endswith(":mine")])}
        for n, ok in ends.items():
            if not ok:
                fail(f"{what}: {n} does not hold the value of its other end")
        for v in self.outside.values():
            if v not in self.read(".env"):
                fail(f"{what}: a key of somebody outside the box was changed")
        if f"SMTP_PASS='{ODD}'" not in self.read(".env").splitlines() or f"# was {self.old['WGATE']}x before" not in self.read(".env").splitlines() or f"# and {self.old['WGATE']}_x, y-{self.old['WGATE']}" not in self.read(".env").splitlines():
            fail(f"{what}: a line of .env that holds no rotated secret was changed")
        if [l.split("=")[0] for l in self.env0 if l.split("=")[0] not in PINS] != [l.split("=")[0] for l in self.read(".env").splitlines() if l.split("=")[0] not in PINS]:
            fail(f"{what}: a line of .env is gone, or in another place")
        if stat.S_IMODE(os.stat(self.stack + "/.env").st_mode) != 0o600:
            fail(f"{what}: .env is not 0600")
        if e["POLICY_DB_PASSWORD"] != s["db"]:
            fail(f"{what}: the database keeps another password than .env")
        for n, f in FILES.items():
            if self.read(f) != e[n]:
                fail(f"{what}: {f} does not hold {n}")
        if self.read("drills/broker.key") + ":drills-broker" not in e["TOKENFUSE_MCP_KEYS"].split(","):
            fail(f"{what}: the drills' key file is not the broker's")
        for svc, c in s["box"].items():
            if svc in asleep and c["up"]:
                fail(f"{what}: {svc} was stopped, and was started")
            if svc not in asleep and (not c["up"] or c["down"]):
                fail(f"{what}: {svc} does not run")
            want = {k: ",".join(x for x in (e.get(n, "") for n in names) if x) for k, names in ENV[svc].items()}
            if c["env"] != want:
                fail(f"{what}: {svc} {'is stopped' if svc in asleep else 'runs'} with another value than .env: {[k for k in want if c['env'].get(k) != want[k]]}")
            if svc not in asleep and c["files"] != {f: self.read(f) for f in MOUNTS.get(svc, [])}:
                fail(f"{what}: {svc} started before a file it reads was changed: {[f for f in c['files'] if c['files'][f] != self.read(f)]}")
        if s["box"].get("record-seal") and "record-seal" not in asleep and "keyryx signed" not in s["box"]["record-seal"]["log"] and ("SEAL" not in untouched or pins_too):
            fail(f"{what}: custody did not sign for the record seal")
        if [m for m in self.marks() if m == "intent"] and self.marks().count("intent") != self.marks().count("good") + self.marks().count("dropped"):
            fail(f"{what}: the journal is left open: {self.marks()}")
        for d in self.retired("secrets") + self.retired("keyryx"):
            if stat.S_IMODE(os.stat(f"{self.stack}/{d}").st_mode) != 0o700:
                fail(f"{what}: {d} is not 0700")
        for f, t in self.tree(self.stack).items():
            if "secrets.retired" in f and (f.endswith("/values") or "/new/" in f):
                fail(f"{what}: old values are left behind in {f}")
            if re.search(r"\.keys\.|keys-room", f):
                fail(f"{what}: a copy is left behind: {f}")
    def rekeyed(self, what, old_tree=None):
        got = self.retired("keyryx")
        if not got:
            return fail(f"{what}: no keyryx.retired directory")
        d = f"{self.stack}/{got[0]}"
        for f in ("keyryx/root.key", "keyryx/witness-root.key", "keyryx/record-seal.key"):
            if not os.path.exists(f"{d}/{f}") or open(f"{d}/{f}").read() != self.files0[f]:
                fail(f"{what}: the old {f} is not in {got[0]}")
            if self.read(f) in (None, self.files0[f]):
                fail(f"{what}: {f} is not new")
        for v in VOLS:
            have = self.tree(f"{d}/volumes/{v}") if os.path.isdir(f"{d}/volumes/{v}") else {}
            for f, t in self.vols0[v].items():
                if f not in have or (f not in ("state.json", "log.ndjson", "heads.ndjson") and have[f] != t):
                    fail(f"{what}: {v}/{f} of the old custody is not in {got[0]}")
        moved = [k["kid"] for k in json.loads(open(f"{d}/volumes/keyryxstate/state.json").read())["keys"]] if os.path.exists(f"{d}/volumes/keyryxstate/state.json") else []
        if set(self.kids) - set(moved):
            fail(f"{what}: the old custody's keys are not in what was moved")
        now = {k["name"]: k["kid"] for k in self.custody() if k["state"] == "active"}
        if set(k["kid"] for k in self.custody()) & set(self.kids):
            fail(f"{what}: the new custody holds an old key")
        e = self.env()
        root = [now["keyryx.delegation-root.es384"], now["keyryx.delegation-root.ml-dsa-65"]]
        for pin, want in ((PINS[0], now["trailryx-root"]), (PINS[1], ",".join(root)), (PINS[2], ",".join(sorted(root)))):
            if e.get(pin) != want:
                fail(f"{what}: {pin} is not the new custody's")
ALL = ("secrets", "rotate", "--class", "internal", "--why", "test")
REKEY = ("keys", "rekey", "--why", "test")
W_ = dict(REKEY_WORD="rekey")

@part("static")
def _():
    code = "\n".join(l for l in block.split("\n") if not l.lstrip().startswith("#"))
    if src.count("\nkeys_lock_install\nrollback_floor_check\nsecrets_install_guard\n") != 2:
        fail("an install does not stop at a rotation that is open each time it takes the lock")
    if re.search(r"rm -rf? [^\n]*retired-\$stamp\"?(?:\s|$)|rm -rf \"\$\(rekey_dir|docker volume rm", code):
        fail("the block deletes what was to be moved aside")
    # The model's table of who holds what against compose.yaml, which is what a box runs.
    ends = {e for l in re.search(r"^SECRETS_TABLE='(.*?)'$", src, re.M | re.S).group(1).split("\n") if l.split("|")[1] in ("internal", "minted") for e in l.split("|")[2].split()}
    svc, pairs = None, 0
    for l in open("compose.yaml"):
        m = re.match(r"  ([a-z][a-z0-9-]*):\s*$", l)
        svc = m.group(1) if m else svc
        r = None if l.lstrip().startswith("#") else re.match(r"\s+([A-Z][A-Z0-9_]*):", l)
        for var in re.findall(r"(?<!\$)\$\{([A-Z][A-Z0-9_]*)", l) if r else []:
            if var in ends:
                pairs += 1
                if var not in ENV.get(svc, {}).get(r.group(1), []):
                    fail(f"compose hands {var} to {svc} and the model does not know")
    if pairs < 25:
        fail(f"only {pairs} rotated values were read from compose.yaml, so this measured nothing")
    for want in ("internal|", "secrets_judge", "secrets_stale"):
        if want not in code:
            fail(f"the block has no {want}, so this measured nothing")

@part("list")
def _():
    b = Box()
    before = b.look()
    rc, out = b.run("secrets", "list")
    if rc != 0 or b.look() != before:
        fail(f"list: ended {rc} or changed something: {tail(out)}")
    for want in (r"WARDRYX_GATEWAY +internal +agree", r"GATEWAY_AGENT_KEY +external", r"CUSTODY_ROOT +custody", r"RECORD_SEAL_KEY +internal +agree", r"UPSTREAM_KEYS\n +make a new key at the model provider", r"TUNNEL_SERVER_KEY\n +\S.*agent-stack_wgstate", r"TLS_KEYS\n +\S.*agent-stack_caddydata"):
        if not re.search(want, out):
            fail(f"list: does not show {want}")
    for want in (r"OPENAI_DOOR_CLIENT_KEYS\n +\S", r"SCOPYX_KEYS: agent://mine/a\n", r"TOKENFUSE_MCP_KEYS: mine\n", r"VOUCHRYX_REVOKE_KEYS: entry 2\n", r"TOKENFUSE_MCP_SECRETS: crm_key\n", r"CLOUD_KEYS: default:viewer\n"):
        if not re.search(want, out):
            fail(f"list: an entry the operator added, or the second door's keys, is not named: {want}")
    for not_mine in ("drills-broker\n", ": default:pep", ": stack-single", "SCOPYX_KEYS: agent://local"):
        if not_mine in out:
            fail(f"list: a key the rotation changes is called the operator's: {not_mine!r}")
    b.write("closure/secret", word("another"))
    b.write(".env", b.read(".env").replace("CLOUD_KEYS=" + b.old["CLOUDS"], "CLOUD_KEYS=" + word("hand")))
    rc, out = b.run("secrets", "list")
    for n, w in (("CLOSURE_SECRET", "closure/secret"), ("CLOUD_ADMIN", "CLOUD_KEYS in .env")):
        if not re.search(rf"{n} +internal +differ .*\n +{re.escape(w)} does not hold it", out):
            fail(f"list: two ends of {n} that differ are not named: {tail(out)}")
    b = Box(own_keys=True)
    rc, out = b.run("secrets", "list")
    if not re.search(r"GENARYX_COPILOT_FUSE_KEY +external", out) or "your own keys file" not in out:
        fail("list: a box with its own keys file is told that the box changes its client keys")

@part("rotate the class")
def _():
    b = Box()
    rc, out = b.run(*ALL)
    if rc != 0:
        fail(f"rotate the class: ended {rc}: {tail(out)}")
    b.settled("rotate the class")
    for want in ("agent calls are refused", "approvals already given", "docker logs"):
        if want not in out.split("every new value is in place")[0]:
            fail(f"rotate the class: what stops is not said before it starts: {want}")
    shown = {v for _, _, v in b.get()["shown"]}
    for n in b.old:
        if n not in ("DB", "APPR", "CLOS", "SCOPYXAGENT") and b.old[n] not in shown:
            fail(f"rotate the class: the old {n} was not shown to its plane")
    d = b.retired("secrets")
    if len(d) != 1 or b.read(f"{d[0]}/old/approver.pem") != "old approver key\n" or b.read(f"{d[0]}/old/preview.key") != b.files0["preview/preview.key"]:
        fail("rotate the class: the old key files were not moved aside")
    if b.custody() != json.loads(b.vols0["keyryxstate"]["state.json"])["keys"]:
        fail("rotate the class: custody's keys were changed")
    before = b.env()
    rc, out = b.run("secrets", "resume")
    if rc != 0 or "no rotation is unfinished" not in out or b.env() != before:
        fail(f"rotate the class: resume after the end: {rc}: {tail(out)}")
    rc, out = b.run(*ALL)
    if rc != 0:
        fail(f"rotate the class twice: ended {rc}: {tail(out)}")
    b.settled("rotate the class twice")
    if b.env()["GATEWAY_ADMIN"] == before["GATEWAY_ADMIN"]:
        fail("rotate the class twice: the second one changed nothing")

@part("rotate one name")
def _():
    b = Box()
    rc, out = b.run("secrets", "rotate", "WARDRYX_GATEWAY", "--why", "test")
    if rc != 0:
        fail(f"rotate one: ended {rc}: {tail(out)}")
    b.settled("rotate one", untouched=[n for n in b.old if n != "WGATE"])
    if any(b.old[n] not in b.read(".env") for n in b.old if n not in ("WGATE", "SEAL")):
        fail("rotate one: another secret was changed as well")
    if "console" in b.get()["starts"]:
        fail("rotate one: a plane that does not hold it was started again")
    b = Box(off=["scopyx", "record-seal", "vouchryx"])
    rc, out = b.run(*ALL)
    if rc != 0 or "scopyx is not running" not in out:
        fail(f"rotate with planes off: ended {rc}: {tail(out)}")
    b.settled("rotate with planes off")
    b = Box(own_keys=True)
    rc, out = b.run(*ALL)
    if rc != 0:
        fail(f"rotate with the operator's keys: ended {rc}: {tail(out)}")
    b.settled("rotate with the operator's keys", untouched=("FELYX", "DRILLS", "BROKER", "MCP", "DRILLB"))
    if any(b.old[n] not in b.read(".env") for n in ("FELYX", "DRILLS", "BROKER", "MCP", "DRILLB")):
        fail("rotate with the operator's keys: a key of the operator's own file was changed on the box alone")

@part("one value under two names")
def _():
    for args in (ALL, REKEY):
        b = Box()
        b.write(".env", b.read(".env").replace(b.old["GADMIN"], b.old["CLOUDS"]))
        before = b.look()
        rc, out = b.run(*args, **W_)
        if rc == 0 or "hold one value" not in out or "Nothing was changed" not in out or b.look() != before or b.journal():
            fail(f"one value under two names, {args[1]}: ended {rc} or changed something: {tail(out)}")

@part("a one-off")
def _():
    b = Box()
    b.set(oneoffs={"agent-stack-drill-run-1": {"KEY": b.old["DRILLS"]}, "agent-stack-drill-run-2": {"KEY": "nothing-of-ours"}})
    rc, out = b.run(*ALL)
    if rc != 0 or "docker rm agent-stack-drill-run-1" not in out or "drill-run-2" in out:
        fail(f"a one-off with an old value is not named, or another is: {rc}: {tail(out)}")

@part("a stopped plane")
def _():
    # `docker start` brings a stopped container back with the environment it was made with.
    asleep = ("scopyx", "console", "tokenfuse-mcp-broker", "record-seal")
    for what, args in (("rotate", ALL), ("rekey", REKEY)):
        b = Box(asleep=asleep)
        rc, out = b.run(*args, **W_)
        if rc != 0:
            fail(f"a stopped plane, {what}: ended {rc}: {tail(out)}")
        b.settled(f"a stopped plane, {what}", asleep=asleep, pins_too=what == "rekey")
    for what, f in (("cannot be made again", {"nostart": [0, 1]}), ("is not shown by Docker", {"inspect": [5, 14]})):
        b = Box(asleep=["scopyx"], flaky=f)
        rc, out = b.run("secrets", "rotate", "SCOPYX_KEYS", "--why", "x")
        if f.get("nostart") and (rc == 0 or "good" in b.marks() or "scopyx" not in out or "secrets resume" not in out):
            fail(f"a stopped plane that {what}: ended {rc} with {b.marks()}: {tail(out)}")
        rc, out = b.run("secrets", "resume")
        if rc != 0:
            fail(f"a stopped plane that {what}: resume ended {rc}: {tail(out)}")
        b.settled(f"a stopped plane that {what}", untouched=[n for n in b.old if n not in ("SCOPYX", "SCOPYXAGENT")], asleep=["scopyx"])

    # The gateway does not answer while a plane it needs is stopped: the message says which are.
    b = Box(asleep=["tokenfuse-cloud"], silent=["tokenfuse-gateway"])
    rc, out = b.run("secrets", "rotate", "GATEWAY_ADMIN", "--why", "x")
    if rc == 0 or "Stopped on this box, which another plane can need: tokenfuse-cloud." not in out:
        fail(f"a stopped plane another needs is not named: {rc}: {tail(out)}")

@part("refused")
def _():
    secret = "SEKRET-what-was-typed"
    for what, args, env, want in [
        ("no reason", ("secrets", "rotate", "WARDRYX_ADMIN"), {}, "usage"), ("a bad reason", ("secrets", "rotate", "WARDRYX_ADMIN", "--why", 'a"b'), {}, "--why"),
        ("an unknown name", ("secrets", "rotate", secret, "--why", "x"), {}, "no secret of that name"), ("another class", ("secrets", "rotate", "--class", secret, "--why", "x"), {}, "usage"),
        ("a root", ("secrets", "rotate", "CUSTODY_ROOT", "--why", "x"), {}, "keys rekey"), ("not root", ALL, dict(NOT_ROOT=1), "run as root"),
        ("rekey, no terminal", REKEY, {}, "REKEY_WORD=rekey"), ("rekey, another word", REKEY, dict(REKEY_WORD="yes"), "not the word"), ("rekey, no reason", ("keys", "rekey"), {}, "usage")]:
        b = Box()
        before = b.look()
        rc, out = b.run(*args, **env)
        if rc == 0 or want not in out or "Nothing was changed" not in out or b.look() != before or b.journal():
            fail(f"refused, {what}: ended {rc} or changed something: {tail(out)}")
        if secret in out:
            fail(f"refused, {what}: what was typed is repeated")
    b = Box()
    before = b.look()
    rc, out = b.run("secrets", "rotate", "GATEWAY_AGENT_KEY", "--why", "x")
    if rc != 0 or "give the operator's agent the new key" not in out or b.look() != before:
        fail(f"an external one: ended {rc} or changed something: {tail(out)}")
    b = Box()
    b.write(".env", b.read(".env").replace("CLOUD_KEYS=" + b.old["CLOUDS"], "CLOUD_KEYS=" + word("hand")))
    before = b.look()
    rc, out = b.run(*ALL)
    if rc == 0 or "CLOUD_KEYS in .env does not hold it" not in out or b.look() != before:
        fail(f"ends that do not agree: ended {rc} or changed something: {tail(out)}")

@part("a broken policy.yaml")
def _():
    for args in (ALL, REKEY):
        b = Box(policy_bad=True)
        before = b.look()
        rc, out = b.run(*args, **W_)
        if rc == 0 or "does not load policy.yaml" not in out or b.look() != before:
            fail(f"a broken policy.yaml, {args[1]}: ended {rc} or changed something: {tail(out)}")
    b = Box(policy_bad=True)
    rc, out = b.run("secrets", "rotate", "GATEWAY_ADMIN", "--why", "x")
    if rc != 0:
        fail(f"a broken policy.yaml and a secret wardryx does not hold: ended {rc}: {tail(out)}")

@part("nothing is made")
def _():
    b = Box(no_console=True)
    before = {f: t for f, t in b.tree(b.stack).items()}
    rc, out = b.run(*ALL)
    after = {f: t for f, t in b.tree(b.stack).items() if f not in (".keys-lock", ".secrets-history")}
    if rc == 0 or "Nothing was changed" not in out or after != before or b.marks() != ["intent", "dropped"]:
        fail(f"a console that makes no key: ended {rc} with {b.marks()}: {tail(out)}")
    b.set(no_console=False)
    rc, out = b.run(*ALL)
    if rc != 0:
        fail(f"after a console that made no key: ended {rc}: {tail(out)}")
    b.settled("after a console that made no key")

def stops(what, args, out_has, heal, untouched=(), rekey=False, box=None, env=None):
    b = box
    rc, out = b.run(*args, **dict(W_, **(env or {})))
    if rc == 0 or b.marks()[-1:] == ["good"] or "secrets resume" not in out or not re.search(out_has, out):
        fail(f"{what}: ended {rc} with {b.marks()}: {tail(out)}")
    heal(b)
    first = b.env() if "swapped" in b.marks() else None
    rc, out = b.run("secrets", "resume")
    if first and not rekey and b.env() != first:
        fail(f"{what}: resume ended with a value the first run did not make: {[k for k, v in b.env().items() if first.get(k) != v]}")
    if rc != 0:
        fail(f"{what}: resume ended {rc}: {tail(out)}")
    b.settled(what, untouched, pins_too=rekey)
    if rekey:
        b.rekeyed(what)

@part("a plane that does not come back")
def _():
    def mend(b):
        b.set(broken=[])
    for svc in ("wardryx", "policy-db", "tokenfuse-gateway"):
        stops(f"{svc} does not come back", ALL, "did not come back|did not take its new password", mend, box=Box(broken=[svc]))
    for svc in ("keyryx", "vouchryx"):
        stops(f"rekey, {svc} does not come back", REKEY, "did not come back|does not answer", mend, rekey=True, box=Box(broken=[svc]))

@part("the old value is still taken")
def _():
    for svc, n in (("wardryx", "WGATE"), ("tokenfuse-gateway", "GDECL"), ("policy-db", "DB"), ("keyryx", "SEAL")):
        b = Box()
        b.set(keeps={svc: [b.old[n]]})
        stops(f"{svc} keeps the old value", ALL, "STILL TAKES the old value", lambda b: b.set(keeps={}), box=b)
    stops("a plane that says nothing", ALL, r"did not take the new value of TYPRYX_KEYS and refuse the old one \(new: unknown, old: unknown\)", lambda b: b.set(silent=[]), box=Box(silent=["typryx"]))

@part("Docker does not say")
def _():
    for what, f in (("once", [2, 1]), ("ten times", [6, 10])):
        for k in ("ps", "inspect"):
            b = Box(flaky={k: f})
            rc, out = b.run(*ALL)
            if rc != 0 and "Nothing was changed" in out:
                rc, out = b.run(*ALL)
            if rc != 0:
                fail(f"Docker does not say ({k}, {what}): ended {rc}: {tail(out)}")
            b.settled(f"Docker does not say ({k}, {what})")
    stops("Docker does not say for a minute", ALL, "Docker did not show what", lambda b: b.set(flaky={}), box=Box(flaky={"inspect": [5, 14]}))
    stops("a volume that cannot be copied", REKEY, "could not be copied", lambda b: b.set(flaky={}), rekey=True, box=Box(flaky={"volume": [3, 1]}))
    stops("a volume that cannot be emptied", REKEY, "could not be emptied", lambda b: b.set(flaky={}), rekey=True, box=Box(flaky={"volume": [6, 1]}))

@part("a full disk")
def _():
    for what, pat in (("at .env", "stack/.env"), ("at a key file", "approver/approver.pem"), ("at the journal's last line", None)):
        b = Box()
        if pat is None:
            probe = Box(); probe.run(*ALL)
            n = len(open(probe.dir + "/moves").read().split())
            # The last rename of a run is the journal's.
            moves = open(probe.dir + "/moves").read().split()
            last = max(i for i, x in enumerate(moves) if x == "mv") + 1
            b.run(*ALL, CRASH_MOVE=f"{last}:before")
            if b.marks()[-1] == "good":
                fail("a full disk at the last line: the journal says good")
            rc, out = b.run("secrets", "resume")
            if rc != 0:
                fail(f"a full disk {what}: resume ended {rc}: {tail(out)}")
            b.settled(f"a full disk {what}")
            continue
        rc, out = b.run(*ALL, NO_MOVE=pat)
        if rc == 0 or "good" in b.marks() or "secrets resume" not in out and "Nothing was changed" not in out:
            fail(f"a full disk {what}: ended {rc} with {b.marks()}: {tail(out)}")
        rc, out = b.run("secrets", "resume")
        if rc != 0:
            fail(f"a full disk {what}: resume ended {rc}: {tail(out)}")
        if "intent" in b.marks():
            b.settled(f"a full disk {what}")

@part("a full disk inside a rekey")
def _():
    # The rotation that is a part of a rekey begins when custody is new already.
    probe = Box(); probe.run(*REKEY, **W_)
    room = [i + 1 for i, l in enumerate(open(probe.dir + "/moves.args")) if l.startswith("mv ") and l.rstrip().endswith(".keys-room")]
    b = Box()
    rc, out = b.run(*REKEY, NO_MOVE=".keys-room", NO_MOVE_FROM=room[-1], **W_)
    if len(room) != 2 or rc == 0 or "secrets resume" not in out or "Nothing was changed" in out:
        fail(f"a full disk inside a rekey: ended {rc} and says that nothing was changed, or not how to go on: {tail(out)}")
    rc, out = b.run("secrets", "resume")
    if rc != 0:
        fail(f"a full disk inside a rekey: resume ended {rc}: {tail(out)}")
    b.settled("a full disk inside a rekey", pins_too=True); b.rekeyed("a full disk inside a rekey")

@part("a link in a directory's place")
def _():
    b = Box()
    os.rename(b.stack + "/keyryx", b.dir + "/elsewhere"); os.symlink(b.dir + "/elsewhere", b.stack + "/keyryx")
    before = b.tree(b.dir + "/elsewhere")
    rc, out = b.run(*REKEY, **W_)
    if rc == 0 or "is a link" not in out or b.tree(b.dir + "/elsewhere") != before or b.journal():
        fail(f"keyryx is a link: ended {rc}: {tail(out)}")
    b = Box()
    os.rename(b.stack + "/approver", b.dir + "/elsewhere"); os.symlink(b.dir + "/elsewhere", b.stack + "/approver")
    before = b.tree(b.dir + "/elsewhere")
    rc, out = b.run(*ALL)
    if rc == 0 or "is a link" not in out or b.tree(b.dir + "/elsewhere") != before:
        fail(f"approver is a link: ended {rc}: {tail(out)}")

@part("one at a time")
def _():
    b = Box()
    b.run(*ALL, CRASH_AT="60:before")
    if b.marks()[-1:] == ["good"]:
        fail("one at a time: the run was not cut off, so this measured nothing")
    before = b.look()
    for args in (ALL, REKEY, ("keys", "rotate", "trailryx-root", "--why", "x")):
        rc, out = b.run(*args, **W_)
        if rc == 0 or "is not finished" not in out or b.look() != before:
            fail(f"one at a time, {args[:2]} over an open rotation: ended {rc}: {tail(out)}")
    rc, out = b.run("secrets", "resume")
    b.settled("one at a time")
    b = Box()
    b.run(*REKEY, CRASH_AT="60:before", **W_)
    rc, out = b.run("keys", "revoke", b.kids[1], "--why", "x")
    if rc == 0 or "rekey of custody" not in out:
        fail(f"one at a time, a revocation in a rekey: ended {rc}: {tail(out)}")
    rc, out = b.run("keys", "resume")
    if rc != 0:
        fail(f"one at a time, keys resume over a rekey: ended {rc}: {tail(out)}")
    b.settled("keys resume over a rekey", pins_too=True); b.rekeyed("keys resume over a rekey")
    # The lock: held by somebody else for the whole run.
    b = Box()
    f = open(b.stack + "/.keys-lock", "w"); os.chmod(b.stack + "/.keys-lock", 0o600)
    import fcntl
    fcntl.flock(f, fcntl.LOCK_EX)
    before = b.look()
    rc, out = b.run(*ALL, HELD=1)
    if rc == 0 or "another install.sh" not in out or b.look() != before:
        fail(f"one at a time, the lock is held: ended {rc}: {tail(out)}")
    # A line nobody can read stops the command, and an unfinished key change does.
    for f, t, want in ((".secrets-history", "half a li", "line 1 of"), (".keys-history", "2027-01-01T00:00:00Z intent id=1 op=rotate key=trailryx-root kid=- before=%s set=- why=\"x\"\n" % Box().kids[1], "keys resume")):
        b = Box()
        b.write(f, t)
        before = b.look()
        rc, out = b.run(*ALL)
        if rc == 0 or want not in out or b.look() != before:
            fail(f"one at a time, {f}: ended {rc}: {tail(out)}")

@part("rekey")
def _():
    held = [dict(approval_id="ap-7", agent_id="agent://x", decision="", pending=True, context={"tool": "wire", "approval_id": "not-this"}), dict(approval_id="ap-8", pending=False, context={}), dict(approval_id="ap-9", pending=True, context={})]
    b = Box(approvals=held)
    rc, out = b.run(*REKEY, **W_)
    if rc != 0:
        fail(f"rekey: ended {rc}: {tail(out)}")
    b.settled("rekey", pins_too=True); b.rekeyed("rekey")
    if not re.search(r"2 held call\(s\).*\n +ap-7\n +ap-9\n", out) or "not-this" in out:
        fail("rekey: the held calls whose preview is lost are not counted and named")
    if out.index("held call(s)") > out.index("custody revoked"):
        fail("rekey: the held calls are named after the change began")
    if "a peer site that pins this site's key set still takes the old root" not in out or "https://issuer.example/.well-known/jwks.json" not in out:
        fail("rekey: a peer is not told")
    if "docker logs" not in out.split("custody revoked")[0]:
        fail("rekey: the plan does not say that the planes lose their logs")
    if not re.search(r"SMTP_PASS\n.*GATEWAY_AGENT_KEY|GATEWAY_AGENT_KEY\n", out) or "after-a-compromise.md" not in out:
        fail("rekey: the secrets outside the box are not listed at the end")
    ev = open(f"{b.dir}/vols/events/keyryx-custody.ndjson").read()
    for k in b.kids:
        if f'"key_revoked","data":{{"kid":"{k}"' not in ev:
            fail(f"rekey: {k} was not revoked in the stream the witness watches")
    if "covers the revocations" not in out:
        fail("rekey: the witness was not waited for before it was stopped")
    d = b.retired("keyryx")[0]
    if b.kids[1] not in (b.read(f"{d}/before/trailryx-root.jwks.json") or ""):
        fail("rekey: the public half of the old record key is not kept, so what it signed cannot be checked")
    if '"witness_of": "bbbbbbbb"' not in (b.read(f"{d}/before/witness-keys.json") or ""):
        fail("rekey: the old witness's public keys are not kept, so its log cannot be checked")
    b.kids, first = [k["kid"] for k in b.custody()], b.tree(f"{b.stack}/{d}")
    rc, out = b.run(*REKEY, **W_)
    if rc != 0 or len(b.retired("keyryx")) != 2 or b.tree(f"{b.stack}/{d}") != first:
        fail(f"rekey twice: ended {rc}, or the first set of old keys was changed: {tail(out)}")
    b.settled("rekey twice", pins_too=True)

@part("a plane that is slow to stop")
def _():
    # Killed at the end of its ten seconds, a container is listed for a moment more.
    for n in (1, 2):
        b = Box(lingers={"keyryx-witness": n})
        rc, out = b.run(*REKEY, **W_)
        if rc != 0:
            fail(f"a plane Docker lists {n} time(s) after its stop: rekey ended {rc}: {tail(out)}")
        b.settled("a plane that is slow to stop", pins_too=True); b.rekeyed("a plane that is slow to stop")
    b = Box(rises={"keyryx": "record-seal"})
    rc, out = b.run(*REKEY, **W_)
    if rc != 0:
        fail(f"a plane that is up again: rekey ended {rc}: {tail(out)}")
    if b.get()["moved_under"]:
        fail(f"a plane that is up again: the volumes were moved under {b.get()['moved_under']}")
    b.settled("a plane that is up again", pins_too=True); b.rekeyed("a plane that is up again")
    b = Box(lingers={"keyryx-witness": 10 ** 6})
    stops("a plane that never stops", REKEY, r"keyryx-witness still runs\.", lambda b: b.set(listed={}), rekey=True, box=b)

@part("modes are not the umask's")
def _():
    def shape(b):
        modes = {}
        for p, ds, fs in os.walk(b.stack):
            for n in ds + fs:
                modes[os.path.relpath(os.path.join(p, n), b.stack)] = "%04o" % stat.S_IMODE(os.lstat(os.path.join(p, n)).st_mode)
        owners = open(b.dir + "/chowns").read() if os.path.exists(b.dir + "/chowns") else ""
        return modes, sorted(re.sub(r"\.(tmp|keys)\.[A-Za-z0-9]+|\.preview-mint\.\w+", ".tmp", re.sub(r"\S*/box\d+", "", l)) for l in owners.splitlines())
    # What a container's uid enters or reads, and a wrapper's `umask 077` would close.
    for args in (REKEY, ("secrets", "rotate", "--class", "internal", "--why", "ci"), ("keys", "revoke", "K05_".ljust(43, "x"), "--why", "ci")):
        what, seen = " ".join(args[:2]), {}
        for mask in ("022", "077"):
            b = Box()
            rc, out = b.run(*args, BOX_UMASK=mask, **W_)
            if rc != 0:
                fail(f"modes: {what} under umask {mask} ended {rc}: {tail(out)}")
            seen[mask] = shape(b)
        (m2, o2), (m7, o7) = seen["022"], seen["077"]
        other = sorted(f"{f} {m2.get(f)}/{m7.get(f)}" for f in set(m2) | set(m7) if m2.get(f) != m7.get(f))
        if other:
            fail(f"modes: {what} leaves other modes under umask 077 than under 022 (022/077): {other[:8]}")
        if o2 != o7:
            fail(f"modes: {what} gives other owners under umask 077 than under 022: {sorted(set(o2) ^ set(o7))[:6]}")
        if args == REKEY and m7.get("keyryx/sock") != "0755":
            fail(f"modes: keys rekey under umask 077 leaves keyryx/sock {m7.get('keyryx/sock')}, and custody goes through it")
    # A first install runs none of the above, and no box here can be installed: it is held by the line that decides.
    head = open("install.sh").read().split("\nSTACK_VERSION=")[0]
    if not re.search(r"(?m)^umask 022$", head):
        fail("modes: install.sh does not set `umask 022` before it makes anything, so a first install under 077 closes what the containers read")

@part("rekey with an older custody")
def _():
    b = Box(colon=True)
    rc, out = b.run(*REKEY, **W_)
    if rc != 0:
        fail(f"rekey, older custody: ended {rc}: {tail(out)}")
    if "older than keyryx 0.2.4" not in out or "1 ML-DSA-65" not in out or "KEYRYX_IMAGE" not in out:
        fail(f"rekey, older custody: it does not say which keys custody would not revoke, and why: {tail(out)}")
    b.settled("rekey, older custody", pins_too=True); b.rekeyed("rekey, older custody")

@part("rekey with custody dead, with no witness, over an open change")
def _():
    b = Box()
    b.vol("keyryxstate", "state.json", b.vols0["keyryxstate"]["state.json"].replace("a" * 64, "c" * 64))
    s = b.get(); s["box"]["keyryx"].update(down=True); b.put(s)
    rc, out = b.run(*REKEY, **W_)
    if rc != 0 or "custody does not answer" not in out:
        fail(f"rekey, custody dead: ended {rc}: {tail(out)}")
    b.settled("rekey, custody dead", pins_too=True); b.rekeyed("rekey, custody dead")
    b = Box()  # custody answers, and every key it has is revoked
    st = json.loads(b.vols0["keyryxstate"]["state.json"])
    for k in st["keys"]:
        k["state"] = "revoked"
    b.vol("keyryxstate", "state.json", json.dumps(st))
    rc, out = b.run(*REKEY, **W_)
    if rc != 0:
        fail(f"rekey, every key revoked: ended {rc}: {tail(out)}")
    b = Box(off=["keyryx-witness"])
    rc, out = b.run(*REKEY, **W_)
    if rc != 0 or "no witness ran on this box" not in out:
        fail(f"rekey, no witness: ended {rc}: {tail(out)}")
    b.settled("rekey, no witness", pins_too=True); b.rekeyed("rekey, no witness")
    b = Box()
    b.write(".keys-history", '2027-01-01T00:00:00Z intent id=1 op=rotate key=trailryx-root kid=- before=%s set=- why="x"\n' % b.kids[1])
    rc, out = b.run(*REKEY, **W_)
    if rc != 0 or "the rotation of trailryx-root is not finished. It ends with the old custody" not in out:
        fail(f"rekey over an open change: ended {rc}: {tail(out)}")
    if b.read(".keys-history") is not None or "op=rotate" not in (b.read(b.retired("keyryx")[0] + "/keys-history") or ""):
        fail("rekey over an open change: the journal of the old custody was not moved aside with it")
    b.settled("rekey over an open change", pins_too=True)
    b = Box(silent=["wardryx"])
    rc, out = b.run(*REKEY, REKEY_WORD="no")
    if "NOT KNOWN" not in out:
        fail("rekey: held calls wardryx did not list are not said to be unknown")

@part("back by hand")
def _():
    probe = Box(); probe.run(*REKEY, **W_)
    calls = [json.loads(l) for l in open(probe.dir + "/calls")]
    stop = [i + 1 for i, c in enumerate(calls) if c[0] == "stop"][-1]
    b = Box(flaky={"volume": [4, 1]})
    rc, out = b.run(*REKEY, **W_)
    m = re.search(r"Or go back:.*?\n(.*)\Z", out, re.S)
    if rc == 0 or not m:
        return fail(f"back by hand: a rekey that stopped early does not say how to undo it: {rc}: {tail(out)}")
    script = "set -e\n" + "\n".join(l.strip() for l in m.group(1).splitlines() if l.strip() and "./install.sh" not in l)
    r = subprocess.run(["bash", "-c", script.replace("sed -i -E", "sed -i.bak -E")], capture_output=True, text=True)
    if r.returncode != 0:
        fail(f"back by hand: the printed commands fail: {r.stderr[:200]}")
    for f in ("keyryx/root.key", "keyryx/record-seal.key"):
        if b.read(f) != b.files0[f]:
            fail(f"back by hand: {f} is not back")
    if json.loads(open(f"{b.dir}/vols/keyryxstate/state.json").read())["root"] != b.read("keyryx/root.key"):
        fail("back by hand: custody's state does not open under the root that was put back")
    if b.journal() or any(p in b.env() for p in PINS):
        fail("back by hand: the box is still held by the open rekey, or keeps a pin of a revoked key")
    # A run that was killed prints nothing, so the list and status say it.
    b = Box()
    b.run(*REKEY, CRASH_AT=f"{stop + 1}:before", **W_)
    rc, out = b.run("secrets", "list")
    if "emptied" in b.marks() or "Or go back" not in out or "mv .secrets-history" not in out:
        fail(f"back by hand: a rekey that was killed early does not say how to undo it: {b.marks()}: {tail(out)}")
    rc, out = b.run("keys", "list")
    if "NOT FINISHED: the rekey of custody" not in out:
        fail(f"back by hand: keys list does not name the open rekey: {tail(out)}")
    # Past the point of no return nothing offers a way back.
    b = Box(flaky={"volume": [6, 1]})
    rc, out = b.run(*REKEY, **W_)
    if rc == 0 or "Or go back" in out:
        fail(f"back by hand: a way back is offered after a volume was emptied: {tail(out)}")

@part("an install and status")
def _():
    b = Box()
    b.run(*ALL, CRASH_AT="60:before")
    before = b.look()
    fn = lambda name: re.search(rf"^{name}\(\) \{{.*?^\}}$", src, re.M | re.S).group(0)
    top = src[:src.index("\n# keys: begin")]
    script = fn("rollback_reason_ok") + "\n" + re.search(r"^# env-read: begin$.*?^# env-read: end$", src, re.M | re.S).group(0) + "\n" + re.search(r"^# keys: begin$.*?^# keys: end$", src, re.M | re.S).group(0) + "\n" + block + '\ndie() { echo "!! $*"; exit 1; }\nnote() { echo "$*"; }\nif [ "$1" = install ]; then secrets_install_guard; else secrets_unfinished; fi\n'
    open(b.dir + "/lift.sh", "w").write("set -euo pipefail\n" + script)
    env = dict(PATH=f"{W}/bin:/usr/bin:/bin", STACK_DIR=b.stack, WORLD=b.dir, TOOL_HOLD_ON="")
    r = subprocess.run(["bash", b.dir + "/lift.sh", "install"], env=env, capture_output=True, text=True)
    if r.returncode == 0 or "secrets resume" not in r.stdout:
        fail(f"an install starts planes in the middle of a rotation: {r.returncode}: {tail(r.stdout + r.stderr)}")
    def install(b, **more):
        shutil.copy(lift, b.dir + "/lift.sh")
        r = subprocess.run(["bash", b.dir + "/lift.sh", "install"], env=dict(env, STACK_DIR=b.stack, WORLD=b.dir, **more), capture_output=True, text=True)
        return r.returncode, r.stdout + r.stderr
    lift = b.dir + "/lift.sh.0"
    shutil.copy(b.dir + "/lift.sh", lift)
    if "swapped" not in b.marks():
        fail(f"an install over an open rotation: it was cut off too early to measure: {b.marks()}")
    for reason, ok in (("a plane needs the fixed image", True), ('a "bad" one', False)):
        rc, out = install(b, SECRETS_UNFINISHED_OK=reason)
        if (rc == 0) != ok or (ok and (reason not in out or "secrets resume" not in out)):
            fail(f"an install over an open rotation, with the reason {reason!r}: ended {rc}: {tail(out)}")
    early = Box(); early.run(*ALL, CRASH_AT="12:before")
    rc, out = install(early, SECRETS_UNFINISHED_OK="x y")
    if rc == 0 or "swapped" in early.marks() or not early.marks():
        fail(f"an install went on over a rotation that has not reached .env: {early.marks()}")
    half = Box(); half.run(*REKEY, CRASH_AT="60:before", **W_)
    rc, out = install(half, SECRETS_UNFINISHED_OK="x y")
    if rc == 0 or not half.marks():
        fail(f"an install went on over an open rekey: {half.marks()}")
    done = Box(); done.run("secrets", "rotate", "GATEWAY_BROKER_KEY", "--why", "x")
    left = done.retired("secrets")[0] + "/values"
    done.write(left, "old\tvalues\n")
    rc, out = install(done)
    if rc != 0 or done.read(left) is not None:
        fail(f"an install leaves the old values of a finished rotation on the disk: {rc}")
    r = subprocess.run(["bash", b.dir + "/lift.sh", "status"], env=env, capture_output=True, text=True)
    if r.returncode != 0 or "NOT FINISHED" not in r.stdout or b.look() != before:
        fail(f"status does not name an open rotation: {r.returncode}: {tail(r.stdout + r.stderr)}")

def crashes(what, args, step, rekey):
    probe = Box(); probe.run(*args, **W_)
    n = len(open(probe.dir + "/calls").readlines())
    moves = len(open(probe.dir + "/moves").read().split())
    if n < 60 or moves < 15:
        return fail(f"{what}: only {n} calls and {moves} renames, so this measured nothing")
    # Every point is its own box, so a run takes a sample of them that covers each step; SECRETS_ALL=1 takes them all.
    every = bool(os.environ.get("SECRETS_ALL"))
    side = lambda i: "before" if i % 2 else "after"
    points = [dict(CRASH_AT=f"{i}:{side(i // step)}") for i in range(1, n + 1, 2 if every else step)]
    points += [dict(CRASH_MOVE=f"{i}:{s}") for i in range(1, moves + 1) for s in ("before", "after") if every or s == side(i)]
    part_, of = map(int, os.environ.get("SECRETS_SHARD", "1/1").split("/"))
    points = points[part_ - 1::of]
    print(f"   {what}: {n} calls to docker, {moves} renames and syncs, {len(points)} points", flush=True)
    def one(p):
        b = Box()
        rc, out = b.run(*args, **W_, **p)
        name = f"{what}, killed at {p}"
        rc, out = b.run("secrets", "resume")
        if rc != 0:
            return fail(f"{name}: resume ended {rc}: {tail(out)}")
        if not b.journal() or b.marks()[-1:] == ["dropped"]:
            return
        b.settled(name, pins_too=rekey)
        if rekey:
            b.rekeyed(name)
        shutil.rmtree(b.dir, ignore_errors=True)
    with ThreadPoolExecutor(8) as ex:
        list(ex.map(lambda p: measure(what, lambda: one(p)), points))

@part("crash in a rotation")
def _():
    crashes("crash in a rotation", ALL, 11, False)

@part("crash in a rekey")
def _():
    crashes("crash in a rekey", REKEY, 13, True)

with ThreadPoolExecutor(4) as ex:
    list(ex.map(lambda p: measure(*p), parts))
if not parts:
    fail("no part ran, so nothing was measured")
if problems:
    print(f"{len(problems)} problem(s)")
    sys.exit(1)
print(f"OK: {len(parts)} part(s) on {Box.count} scratch boxes: a rotation changes both ends, every plane refuses the old value, and what stops half way is finished")
PY
