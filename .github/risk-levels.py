#!/usr/bin/env python3
"""The risk level of every agent of a real box, from the gateways' streams to the bus (CLAUDE.md invariant 107).

`idryx serve` gives each agent one level and writes it to idryx-risk.ndjson. This asks the box whether that is so: every
agent the gateways' streams name has a level, the bus says the same level as idryx's own answer, the planes of evidence
this box does not feed are declared out by name, nothing but levels is in that file, and heraldyx takes the file for
idryx's. With --restart it then restarts idryx and looks again: a level that did not change is not written twice.

  sudo python3 risk-levels.py /opt/agent-stack [--restart]

scripts/risk-levels-are-written.sh runs it against a stand-in with one fault at a time (RELAY, COMPOSE, PATIENCE, SETTLE).
Python's standard library, nothing to install.
"""
import json
import os
import subprocess
import sys
import time

args = [a for a in sys.argv[1:] if a != "--restart"]
BOX = args[0] if args else "/opt/agent-stack"
COMPOSE = os.environ.get("COMPOSE", "docker compose").split()
RELAY = os.environ.get("RELAY", " ".join(COMPOSE) + " exec -T console").split()
PATIENCE = float(os.environ.get("PATIENCE", "150"))  # idryx counts anew once a minute at most, and reads every 15 s
SETTLE = float(os.environ.get("SETTLE", "80"))
BUS = "/var/lib/stack/events/"
OUT = {"registry", "permissions", "egress", "mcp", "skills"}
GET = "import sys, urllib.request; print(urllib.request.urlopen(sys.argv[1], timeout=20).read().decode())"


def stop(why):
    print("::error::" + why)
    sys.exit(1)


def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True, cwd=BOX, timeout=120)
    return r.returncode, r.stdout, r.stderr


def lines(name):
    rc, out, err = run(RELAY + ["cat", BUS + name])
    if rc != 0:
        stop("%s could not be read from the console container: %s" % (name, err.strip()[-200:]))
    try:
        return [json.loads(x) for x in out.splitlines() if x.strip()]
    except ValueError:
        stop("%s holds a line that is not JSON" % name)


def document():
    rc, out, err = run(RELAY + ["python3", "-c", GET, "http://idryx:8081/api/risk"])
    if rc != 0:
        return None, "idryx does not answer /api/risk: " + (err.strip().splitlines() or ["?"])[-1][:200]
    try:
        d = json.loads(out)
    except ValueError:
        return None, "idryx's answer is not JSON"
    return d, None


def compare():
    """What is not yet as it has to be, or None; and the levels."""
    doc, why = document()
    if why:
        return why, {}
    if doc.get("schema") != "idryx.risk/v1":
        stop("the document is %r, not idryx.risk/v1" % doc.get("schema"))
    if set(doc.get("declared_out") or []) != OUT:
        stop("the planes declared out are %s, not %s" % (sorted(doc.get("declared_out") or []), sorted(OUT)))
    levels = {a["agent"]: a["level"] for a in doc["agents"] if a["agent"].startswith("agent://")}
    if named and not levels:
        return "the gateways' streams name %d agent(s) and idryx gives none a level" % len(named), levels
    spend = {p["plane"]: p for p in doc["planes"]}.get("spend_firewall") or {}
    if named and spend.get("state") != "read":
        return "spend_firewall, the one plane this box feeds, is %s: %s" % (spend.get("state"), spend.get("why")), levels
    said = {}
    for e in lines("idryx-risk.ndjson"):
        if e.get("source") != "idryx" or e.get("type") != "agent_risk":
            stop("idryx-risk.ndjson holds a %s of %s: idryx serve is its one writer, and it writes levels" % (e.get("type"), e.get("source")))
        said[e["agent_id"]] = e["data"]["level"]
    for agent, level in sorted(levels.items()):
        if agent not in said:
            return "%s is %s and the bus has no level for it" % (agent, level), levels
        if said[agent] != level:
            return "%s is %s and the bus says %s" % (agent, level, said[agent]), levels
    return None, levels


def settled():
    until = time.monotonic() + PATIENCE
    while True:
        why, levels = compare()
        if why is None:
            return levels
        if time.monotonic() > until:
            stop(why)
        time.sleep(min(5, PATIENCE / 5))


named = {e.get("agent_id") for f in ("tokenfuse.ndjson", "tokenfuse-openai.ndjson") for e in lines(f)
         if str(e.get("agent_id", "")).startswith("agent://")}
levels = settled()
count = {}
for level in levels.values():
    count[level] = count.get(level, 0) + 1
print("agents with a level: %d (%s), the same on the bus" % (len(levels), ", ".join("%s %d" % x for x in sorted(count.items())) or "none"))

if "--restart" in sys.argv:
    rc, _, err = run(COMPOSE + ["restart", "idryx"])
    if rc != 0:
        stop("idryx did not restart: " + err.strip()[-200:])
    time.sleep(SETTLE)
    settled()
    last = {}
    for e in lines("idryx-risk.ndjson"):
        now = (e["data"]["level"], sorted(e["data"].get("reasons") or []))
        if last.get(e["agent_id"]) == now and not e["data"].get("refresh"):
            stop("%s is written as %s twice, and nothing changed in between" % (e["agent_id"], now[0]))
        last[e["agent_id"]] = now
    print("idryx was restarted and repeated no level")

rc, out, err = run(COMPOSE + ["logs", "--no-log-prefix", "heraldyx"])
if rc != 0:
    stop("heraldyx's log could not be read: " + err.strip()[-200:])
for line in (out + err).splitlines():
    if "idryx-risk" in line:
        stop("heraldyx does not take idryx-risk.ndjson for idryx's: " + line[:300])
print("OK: every agent has a risk level, on the bus as in idryx")
