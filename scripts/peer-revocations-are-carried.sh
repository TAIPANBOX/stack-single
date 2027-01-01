#!/usr/bin/env bash
# CLAUDE.md invariant 94: a peer site's signed revocation list reaches vouchryx through a keyless carrier, vouchryx
# 1.0 gets the one line per peer it refuses to start without, and its operator journal sits on its private volume.
#
# WHY
#
# vouchryx 1.0 refuses to start with a `|peer` workload issuer that has no VOUCHRYX_PEER_REVOCATIONS line, and it
# reads the peer's revocations only from a file a carrier writes (the process that signs tokens keeps no route out).
# This launcher takes a peer (invariant 91), so without the line a box with a peer would stop on the upgrade, and
# without a carrier the line could only say `unread`. The audit journal (VOUCHRYX_AUDIT_PATH) must outlive the
# container, so it sits beside the revocation store and never on the bus.
#
# WHAT THIS CHECKS
#
#   A. the resolved configuration (docker compose config, every profile on): the carrier is in profile peer-sync
#      alone, runs vouchryx's own image as a uid of its own, is on the one network with a route out and no other,
#      holds no environment, mounts one volume (peerrev) and writes the file vouchryx reads; vouchryx mounts that
#      volume read only and no other service mounts it; vouchryx's journal path is on its own private volume;
#   B. the address rule, lifted from install.sh and run: none, kept, given, `none`, and the addresses it refuses;
#   C. install.sh writes `<peer>|unread` with no address and `<peer>|<file>` with one, checks it, starts the
#      profile only when an address is named, and keeps the profile in the installer-managed list.
#
# It refuses to report OK when it measured nothing: no carrier, no vouchryx, no function, no Docker.
#
# Scenarios: features/the-peers-revocations-are-carried.feature.
# Teeth: scripts/gates-have-teeth.sh, cases named "peer-revocations".
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v docker >/dev/null 2>&1; then
	echo "peer-revocations: docker is needed to resolve compose.yaml; measured nothing" >&2
	exit 2
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/peer-revocations.XXXXXX")"
trap 'rm -rf "$work"' EXIT

python3 - "$work" <<'PY'
import json, os, re, subprocess, sys

work = sys.argv[1]
root = os.getcwd()
problems = []
def bad(m): problems.append(m)
def stop(m):
    print("FAIL peer-revocations: " + m); sys.exit(1)

text = open("compose.yaml").read()
install = open("install.sh").read()
required = sorted(set(re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*):\?", text)))
clean = {k: v for k, v in os.environ.items() if not k.startswith("COMPOSE_")}

envfile = os.path.join(work, "env")
with open(envfile, "w") as f:
    for n in required:
        f.write("%s=placeholder\n" % n)
    f.write("VOUCHRYX_PEER_REVOCATIONS_URL=https://vouchryx.site-b.test/v1/revocations.jws\n")
r = subprocess.run(["docker", "compose", "--project-directory", root, "--env-file", envfile, "-f",
                    os.path.join(root, "compose.yaml"), "--profile", "*", "config", "--format", "json"],
                   capture_output=True, text=True, env=clean, cwd=root)
if r.returncode != 0:
    stop("docker compose config failed: %s" % ((r.stderr.strip().splitlines() or ["?"])[-1]))
svc = json.loads(r.stdout).get("services", {})
for need in ("vouchryx", "vouchryx-peer-sync"):
    if need not in svc:
        stop("no %s service in the resolved configuration; measured nothing" % need)
car, vx = svc["vouchryx-peer-sync"], svc["vouchryx"]

# ---- A ----------------------------------------------------------------------------------
if car.get("profiles") != ["peer-sync"]:
    bad("the carrier is in profiles %r, not peer-sync alone, so a plain `up` or another profile would start it" % car.get("profiles"))
if car.get("image") != vx.get("image"):
    bad("the carrier does not run vouchryx's own image: it must be the one pinned thing (its peer-sync subcommand), not another")
user = str(car.get("user", ""))
if not re.match(r"^2000[3-9]:10001$", user):
    bad("the carrier runs as %r, not a uid of its own in the bus family (2000x:10001)" % user)
if str(vx.get("user")).split(":")[0] == user.split(":")[0]:
    bad("the carrier and vouchryx share a uid; the one that signs must not be the one that carries")
nets = set((car.get("networks") or {}))
if nets != {"edge"}:
    bad("the carrier is on networks %s, not edge alone: it is the one part of the delegation plane with a route out, and it must reach nothing of the stack" % sorted(nets))
if "edge" in set((vx.get("networks") or {})):
    bad("vouchryx is on edge: the process that signs tokens must keep no route out")
if car.get("environment"):
    bad("the carrier has an environment (%s); it holds no key and needs none" % ",".join(sorted(car["environment"])))
if car.get("ports"):
    bad("the carrier publishes a port")
vols = [(v.get("type"), v.get("source"), v.get("target"), bool(v.get("read_only"))) for v in (car.get("volumes") or [])]
if len(vols) != 1 or vols[0][:2] != ("volume", "peerrev") or vols[0][3]:
    bad("the carrier must mount one writable volume, peerrev; it mounts %r" % vols)
cmd = list(car.get("command") or [])
if cmd[:1] != ["peer-sync"]:
    bad("the carrier's command is %r, not vouchryx's peer-sync subcommand" % cmd)
to = [c.split("=", 1)[1] for c in cmd if c.startswith("--to=")]
frm = [c for c in cmd if c.startswith("--from=")]
if len(frm) != 1 or frm[0] != "--from=https://vouchryx.site-b.test/v1/revocations.jws":
    bad("the carrier's --from is %r, not the address VOUCHRYX_PEER_REVOCATIONS_URL names" % frm)
rv = [v for v in (vx.get("volumes") or []) if v.get("source") == "peerrev"]
if len(rv) != 1 or not rv[0].get("read_only"):
    bad("vouchryx must mount peerrev exactly once and read only; it reads a file another process writes and must not be able to change it")
else:
    if len(to) != 1 or os.path.dirname(to[0]) != str(rv[0].get("target")).rstrip("/") + "":
        bad("the file the carrier writes (%r) is not inside the directory vouchryx mounts peerrev at (%r)" % (to, rv[0].get("target")))
    m = re.search(r"^VX_PEER_REV_PATH='([^']+)'", install, re.M)
    if not m or to != [m.group(1)]:
        bad("install.sh's VX_PEER_REV_PATH (%r) is not the file the carrier writes (%r)" % (m and m.group(1), to))
for s, d in svc.items():
    if s not in ("vouchryx", "vouchryx-peer-sync", "init-volumes") and any(v.get("source") == "peerrev" for v in (d.get("volumes") or [])):
        bad("%s mounts peerrev, the carrier's volume, which only the carrier writes and only vouchryx reads" % s)
venv = vx.get("environment") or {}
ap = str(venv.get("VOUCHRYX_AUDIT_PATH", ""))
priv = [v.get("target") for v in (vx.get("volumes") or []) if v.get("source") == "vouchryxdata"]
if not ap:
    bad("vouchryx has no VOUCHRYX_AUDIT_PATH, so an operator's revoke, ban or lift leaves no durable record")
elif not priv or os.path.dirname(ap) != str(priv[0]).rstrip("/"):
    bad("the audit journal %r is not on vouchryx's private volume (%r): it must not sit on the shared bus" % (ap, priv))
if "VOUCHRYX_PEER_REVOCATIONS" not in venv:
    bad("vouchryx is not handed VOUCHRYX_PEER_REVOCATIONS, so a peer's line never reaches it")

# ---- B ----------------------------------------------------------------------------------
fn = re.search(r"^vx_peer_sync_resolve\(\) \{\n.*?^\}\n", install, re.M | re.S)
rd = re.search(r"^# vouchryx-read: begin\n(.*?)^# vouchryx-read: end\n", install, re.M | re.S)
er = re.search(r"^# env-read: begin\n(.*?)^# env-read: end\n", install, re.M | re.S)
if not fn or not rd or not er or "vx_env_get()" not in rd.group(1):
    bad("install.sh has no vx_peer_sync_resolve() function, or no vouchryx-read block to lift beside it; measured nothing about the address rule")
else:
    def run(case, setv, kept_url="", kept_peer="https://vouchryx.site-b.test", peer="https://vouchryx.site-b.test"):
        d = os.path.join(work, case)
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, ".env"), "w") as f:
            if kept_url:
                f.write("VOUCHRYX_PEER_REVOCATIONS_URL='%s'\n" % kept_url)
            if kept_peer:
                f.write("VOUCHRYX_PEER_ISSUER='%s'\n" % kept_peer)
        script = ('die() { printf "!! %s\\n" "$*" >&2; exit 1; }\nPEER_SYNC_ON=0; VX_PEER_SYNC_URL=""; VX_PEER=' + json.dumps(peer) + '\n'
                  + er.group(1) + rd.group(1) + fn.group(0) + 'vx_peer_sync_resolve\nprintf "%s|%s\\n" "$PEER_SYNC_ON" "$VX_PEER_SYNC_URL"\n')
        env = dict(os.environ, STACK_DIR=d)
        env.pop("VOUCHRYX_PEER_REVOCATIONS_URL", None)
        if setv is not None:
            env["VOUCHRYX_PEER_REVOCATIONS_URL"] = setv
        return subprocess.run(["bash", "-c", script], env=env, capture_output=True, text=True)
    GOOD = "https://vouchryx.site-b.test/v1/revocations.jws"
    r = run("none", None)
    if r.returncode != 0 or r.stdout.strip() != "0|":
        bad("with no address given or kept the carrier is not off (got %r)" % (r.stdout + r.stderr).strip())
    r = run("given", GOOD)
    if r.returncode != 0 or r.stdout.strip() != "1|" + GOOD:
        bad("an address given does not turn the carrier on (got %r)" % (r.stdout + r.stderr).strip())
    r = run("kept", None, kept_url=GOOD)
    if r.returncode != 0 or r.stdout.strip() != "1|" + GOOD:
        bad("an address kept in .env is not kept by a bare re-run (got %r)" % (r.stdout + r.stderr).strip())
    r = run("word", "none", kept_url=GOOD)
    if r.returncode != 0 or r.stdout.strip() != "0|":
        bad("VOUCHRYX_PEER_REVOCATIONS_URL=none does not turn the carrier off (got %r)" % (r.stdout + r.stderr).strip())
    r = run("otherpeer", None, kept_url=GOOD, peer="https://vouchryx.site-c.test")
    if r.returncode == 0:
        bad("a new peer took the old peer's kept revocation list address")
    for i, badurl in enumerate([
            "ftp://vouchryx.site-b.test/v1/revocations.jws",
            "https://vouchryx.site-b.test/v1/revocations.json",
            "https://vouchryx.site-b.test/v1/revocations.jws?x=1",
            "https://vouchryx.site-b.test/v1/revocations.jws/",
            "https://Vouchryx.site-b.test/v1/revocations.jws",
            "https://user@vouchryx.site-b.test/v1/revocations.jws",
            "https://vouchryx.site-b.test/v1/revocations.jws $(id)",
            "https://vouchryx.site-b.test/v1/rev'ocations.jws",
            "https://vouchryx.site-b.test/%2e/v1/revocations.jws",
            "https://vouchryx.site-b.test/v1/revocations.jws\n--from=x"]):
        r = run("bad%d" % i, badurl)
        if r.returncode == 0:
            bad("the address %r was accepted" % badurl)
        if badurl in r.stdout + r.stderr:
            bad("a refusal printed the address it refused")

# ---- C ----------------------------------------------------------------------------------
if not re.search(r'vx_env_set VOUCHRYX_PEER_REVOCATIONS "\$VX_PEER\|\$VX_PEER_REV_PATH"', install):
    bad("install.sh does not write VOUCHRYX_PEER_REVOCATIONS as '<peer>|<file>' when an address is named")
if not re.search(r'vx_env_set VOUCHRYX_PEER_REVOCATIONS "\$VX_PEER\|unread"', install):
    bad("install.sh does not write VOUCHRYX_PEER_REVOCATIONS as '<peer>|unread' when no address is named, so vouchryx 1.0 would refuse a peer with no line")
if not re.search(r'^PROFILES_INSTALLED="[^"]*\bpeer-sync\b[^"]*"$', install, re.M):
    bad("peer-sync is not in PROFILES_INSTALLED, so a run that drops the peer would leave the carrier running")
if not re.search(r'if \[ "\$PEER_SYNC_ON" = 1 \]; then UP_PROFILES\+=\(--profile peer-sync\); fi', install):
    bad("install.sh does not start the peer-sync profile when an address is named")
if "VOUCHRYX_PEER_REVOCATIONS is not exactly the peer's line" not in install and "VOUCHRYX_PEER_REVOCATIONS in $STACK_DIR/.env is not exactly the peer's line" not in install:
    bad("vx_peer_check does not read the peer's revocations line back")
if not re.search(r"unset VOUCHRYX_PEER_REVOCATIONS|VOUCHRYX_PEER_REVOCATIONS_URL; do|VOUCHRYX_AGENTS_FILE VOUCHRYX_PEER_REVOCATIONS VOUCHRYX_PEER_REVOCATIONS_URL; do", install):
    bad("a run that drops the peer does not forget its revocation lines")

if problems:
    for p in problems:
        print("FAIL peer-revocations: " + p)
    sys.exit(1)
print("OK: peer-revocations (invariant 94): the carrier is keyless, on edge alone and writes one volume vouchryx reads "
      "read only; install.sh names a list or `unread` for every peer and starts the carrier only for a named address; "
      "the audit journal is on vouchryx's private volume")
PY
