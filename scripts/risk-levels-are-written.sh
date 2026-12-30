#!/usr/bin/env bash
# CLAUDE.md invariant 107: `idryx serve` gives every agent one risk level and writes it to a journal of its own, from
# the evidence this box feeds it and no other, and an approval has an address that opens in this box's console.
#
# WHY
#
# A level says what an agent was found doing and what was not looked at. A box that feeds one of six planes of evidence
# and does not say so gets `unknown` for every agent, and one that hides the gap gets an all-clear nobody checked. The
# journal is written by one process, read by heraldyx under one name, and refused by older releases of either. And an
# address that leads to a console with no such page, or to one where nobody can sign, helps no one.
#
# WHAT IT HOLDS
#
#   A. compose.yaml, resolved by Docker Compose with every profile on: the idryx service is pinned at 1.6.0 or later and
#      has IDRYX_RISK_EVENTS on the bus it mounts, the trust domain idryx-detect has, IDRYX_RISK_PLANES equal to the
#      planes its --load flags feed, and IDRYX_RISK_QUIET only for a journal it loads beside another; `serve` has neither
#      --db nor --refresh, with which idryx refuses to start. heraldyx is pinned at 0.11.0 or later, the first with words
#      for a level;
#   B. the broker's TOKENFUSE_APPROVAL_URL_BASE is the origin the console signs passkeys for, with no path, and the
#      console is pinned at genaryx 0.4.0 or later, the first with a page for one approval;
#   C. the record seal is pinned at trailryx-node 1.10.0 or later and hands it every journal of the bus, a run a file;
#   D. .github/risk-levels.py, the walk CI makes on an installed box, ends OK on a true stand-in and stops, by name, at
#      each fault of a list; the install workflow runs it; docs/what-does-not-run.md names the planes nobody reads here.
#
# It refuses to report OK when it measured nothing: no compose render, no service, no walk.
#
# Scenarios: features/every-agent-has-a-risk-level.feature.
# Teeth: scripts/gates-have-teeth.sh, cases named "risk-levels".
set -euo pipefail
cd "$(dirname "$0")/.."

command -v docker >/dev/null 2>&1 || { echo "FAIL: docker is needed to resolve compose.yaml, so this measured NOTHING"; exit 1; }
[ -f .github/risk-levels.py ] || { echo "FAIL: no .github/risk-levels.py, so this measured NOTHING"; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/risk-levels.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
failures=0
fail() { printf 'FAIL: %s\n' "$*"; failures=$((failures + 1)); }

# ---- A to C. what compose.yaml says --------------------------------------------------
python3 - "$scratch" <<'PY' || failures=$((failures + 1))
import json, os, re, subprocess, sys

scratch, root, bad = sys.argv[1], os.getcwd(), []
BUS = "/var/lib/stack/events"
envfile = os.path.join(scratch, ".env")
with open(envfile, "w") as f:
    for n in sorted(set(re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*):\?", open("compose.yaml").read()))):
        f.write("%s=placeholder\n" % n)
    f.write("CONSOLE_DOMAIN=console.acme.example\nRECORD_TRUST_DOMAIN=acme.example\nALERT_CONSOLE_URL=http://localhost:17420/x\n")
clean = {k: v for k, v in os.environ.items()
         if not k.startswith(("COMPOSE_", "IDRYX_", "TOKENFUSE_", "GENARYX_", "HERALDYX_", "ALERT_", "CONSOLE_", "RECORD_"))}
r = subprocess.run(["docker", "compose", "--project-directory", root, "--env-file", envfile, "-f",
                    os.path.join(root, "compose.yaml"), "--profile", "*", "config", "--format", "json"],
                   capture_output=True, text=True, env=clean)
if r.returncode != 0:
    print("FAIL: docker compose config failed, so this measured NOTHING: " + (r.stderr.strip().splitlines() or ["?"])[-1])
    sys.exit(1)
svc = json.loads(r.stdout)["services"]
for name in ("idryx", "idryx-detect", "heraldyx", "console", "tokenfuse-mcp-broker", "record-seal"):
    if name not in svc:
        print("FAIL: compose.yaml has no %s, so this measured NOTHING" % name)
        sys.exit(1)
env = {n: d.get("environment") or {} for n, d in svc.items()}


def least(name, repo, want, why):
    m = re.search(r"/%s:v(\d+)\.(\d+)\.(\d+)@sha256:" % repo, svc[name].get("image", ""))
    if not m or tuple(map(int, m.groups())) < want:
        bad.append("%s runs %s; %s %s is the first %s" % (name, svc[name].get("image", "").split("@")[0], repo, ".".join(map(str, want)), why))


# the planes a source feeds (idryx internal/risk/planes.go, planeSources)
FEEDS = {"agents": {"registry", "permissions"}, "passport": {"registry"}, "aws_iam": {"permissions"}, "gcp_iam": {"permissions"},
         "azure": {"permissions"}, "tokenfuse": {"spend_firewall"}, "egress": {"egress"}, "mcp": {"mcp"}, "skills": {"skills"}}
e, cmd = env["idryx"], [str(c) for c in svc["idryx"].get("command") or []]
loads = [cmd[i + 1].split(":", 1) for i, c in enumerate(cmd[:-1]) if c == "--load"]
if not loads:
    print("FAIL: idryx serve loads nothing, so its planes measured NOTHING")
    sys.exit(1)
least("idryx", "idryx", (1, 6, 0), "that writes risk levels")
least("heraldyx", "heraldyx", (0, 11, 0), "with words for a risk level")
if e.get("IDRYX_RISK_EVENTS") != BUS + "/idryx-risk.ndjson":
    bad.append("idryx's IDRYX_RISK_EVENTS is %r, not idryx-risk.ndjson on the bus, so no level leaves idryx" % e.get("IDRYX_RISK_EVENTS"))
if e.get("IDRYX_EVENTS"):
    bad.append("idryx serve is given IDRYX_EVENTS: the findings are idryx-detect's to write")
if not e.get("IDRYX_TRUST_DOMAIN") or e.get("IDRYX_TRUST_DOMAIN") != env["idryx-detect"].get("IDRYX_TRUST_DOMAIN"):
    bad.append("idryx's trust domain is %r and idryx-detect's is %r: one agent would have two names on the bus"
               % (e.get("IDRYX_TRUST_DOMAIN"), env["idryx-detect"].get("IDRYX_TRUST_DOMAIN")))
fed = set().union(*(FEEDS.get(s, set()) for s, _ in loads))
said = {p.strip() for p in str(e.get("IDRYX_RISK_PLANES") or "").split(",") if p.strip()}
if said != fed:
    bad.append("IDRYX_RISK_PLANES counts %s and idryx is fed %s: a plane nobody feeds makes every agent unknown, and one left out hides evidence"
               % (sorted(said) or "all six", sorted(fed)))
files = [os.path.basename(p) for _, p in loads]
quiet = [q.strip() for q in str(e.get("IDRYX_RISK_QUIET") or "").split(",") if q.strip()]
if quiet != ["tokenfuse-openai.ndjson"]:
    bad.append("IDRYX_RISK_QUIET is %s, not the OpenAI door's journal alone, which is empty on a box without that door" % (quiet or "unset"))
for q in quiet:
    if q not in files:
        bad.append("%s is declared quiet and idryx does not load it" % q)
for flag in ("--db", "--refresh"):
    if any(c == flag or c.startswith(flag + "=") for c in cmd):
        bad.append("idryx serve has %s beside the risk journal, and idryx refuses to start with it" % flag)

base, origin = env["tokenfuse-mcp-broker"].get("TOKENFUSE_APPROVAL_URL_BASE"), env["console"].get("GENARYX_WEB_ORIGIN")
if not origin:
    bad.append("the console has no GENARYX_WEB_ORIGIN, so nothing says where an approval is signed")
elif base != origin:
    bad.append("the broker sends a person to %r and the console signs approvals at %r alone" % (base, origin))
if base and not re.fullmatch(r"https://[A-Za-z0-9.-]+(:\d+)?", base):
    bad.append("TOKENFUSE_APPROVAL_URL_BASE is %r, not an https origin with no path" % base)
least("console", "genaryx", (0, 4, 0), "with a page for one approval")

least("record-seal", "trailryx-node", (1, 10, 0), "that seals a risk level; an older one counts it as unknown and moves past it for good")
loop = "\n".join(map(str, svc["record-seal"].get("command") or []))
takes = re.search(r'for f in "\$+events"/\*\.ndjson; do\n(?:(?!\n *done).)*?trailryx-node events --file "\$+f"', loop, re.S)
if not takes:
    bad.append("the record seal does not take every journal on the bus, one run a file, so the levels are not in the record")
if bad:
    for b in bad:
        print("FAIL: " + b)
    sys.exit(1)
PY

# ---- D. the walk, against a stand-in --------------------------------------------------
cat >"$scratch/standin.py" <<'PY'
# Stands in for `docker compose exec -T console`, `restart idryx` and `logs heraldyx` over three files in $BOX. FAULT bends one.
import json, os, sys
box, fault, a = os.environ["BOX"], os.environ.get("FAULT", ""), sys.argv[1:]
AGENTS = {"agent://local/a": "high", "agent://local/b": "elevated"}
OUT = ["registry", "permissions", "egress", "mcp", "skills"]
def level(agent, lv, **data):
    return json.dumps({"source": "idryx", "type": "agent_risk", "agent_id": agent, "data": dict({"level": lv, "reasons": [], "refresh": False}, **data)})
if a[0] == "cat":
    name = os.path.basename(a[1])
    if name == "tokenfuse.ndjson":
        out = [json.dumps({"source": "tokenfuse", "type": "budget_block", "agent_id": x}) for x in AGENTS]
    elif name == "idryx-risk.ndjson":
        out = [level(x, lv) for x, lv in AGENTS.items()]
        if fault == "not-written": out = out[:1]
        if fault == "other-level": out[1] = level("agent://local/b", "baseline")
        if fault == "second-writer": out.append(json.dumps({"source": "idryx", "type": "identity_finding", "agent_id": "agent://local/a", "data": {}}))
        if os.path.exists(box + "/restarted"):
            out += [level(x, lv, refresh=fault != "repeats") for x, lv in AGENTS.items()]
    else:
        out = []
    print("\n".join(out))
elif a[0] == "python3":
    if fault == "old-idryx": sys.exit("urllib.error.HTTPError: HTTP Error 404: Not Found")
    print(json.dumps({"schema": "idryx.risk/v1", "declared_out": OUT[:-1] if fault == "skills-counted" else OUT,
        "planes": [{"plane": "spend_firewall", "state": "stale" if fault == "not-fed" else "read", "why": []}],
        "agents": [] if fault == "no-agents" else [{"agent": x, "level": lv} for x, lv in AGENTS.items()]}))
elif a[0] == "restart":
    open(box + "/restarted", "w").close()
elif a[0] == "logs":
    print("heraldyx: watching" + ("\nheraldyx: idryx-risk.ndjson: unknown stream" if fault == "unknown-stream" else ""))
PY
walk() { # FAULT
	rm -rf "$scratch/box"
	mkdir "$scratch/box"
	rc=0
	BOX="$scratch/box" FAULT="$1" RELAY="python3 $scratch/standin.py" COMPOSE="python3 $scratch/standin.py" PATIENCE=0 SETTLE=0 \
		python3 .github/risk-levels.py "$scratch/box" --restart >"$scratch/out" 2>&1 || rc=$?
}
walk ""
[ "$rc" = 0 ] || fail "D. the walk stops on a box where every agent has its level: $(tail -1 "$scratch/out")"
while IFS='|' read -r fault want; do
	walk "$fault"
	if [ "$rc" = 0 ]; then
		fail "D. $fault: the walk ends OK where it must stop"
	elif ! grep -qF "$want" "$scratch/out"; then
		fail "D. $fault: the walk stops for another reason: $(tail -1 "$scratch/out")"
	fi
done <<'CASES'
old-idryx|idryx does not answer /api/risk
no-agents|idryx gives none a level
skills-counted|the planes declared out are
not-fed|spend_firewall, the one plane this box feeds, is stale
not-written|the bus has no level for it
other-level|and the bus says baseline
second-writer|holds a identity_finding of idryx
repeats|twice, and nothing changed in between
unknown-stream|heraldyx does not take idryx-risk.ndjson
CASES

grep -qE '^ +sudo python3 "\$GITHUB_WORKSPACE/\.github/risk-levels\.py" /opt/agent-stack' .github/workflows/install.yml \
	|| fail "D. the install workflow does not look at the levels on the box it installs"
doc="$(sed -n '/^### The risk level of an agent$/,/^###* /p' docs/what-does-not-run.md | tr '\n' ' ')"
for says in registry permissions egress mcp skills spend_firewall unknown; do
	grep -qF "\`$says\`" <<<"$doc" || fail "D. docs/what-does-not-run.md does not tell the operator about \`$says\`"
done

if [ "$failures" -gt 0 ]; then
	echo "See CLAUDE.md invariant 107."
	exit 1
fi
echo "OK: risk-levels-are-written (invariant 107): one plane fed and counted, one writer, a level an old reader never meets, an address where a person can sign, and the walk stops at each of 9 faults"
