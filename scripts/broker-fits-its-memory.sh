#!/usr/bin/env bash
# CLAUDE.md invariant 106: the MCP broker's calls at once, times the most one of them can hold, fit its memory limit.
#
# WHY
#
# One call can hold its request and its upstream's answer at the same time. An array of the shortest values takes 16
# times its size once parsed (tokenfuse invariant 190). A call holds the most at one of three moments, and never at two:
#
#   - an answer is read again after something was masked in it. The broker holds each of the two parsed twice at most:
#     the arguments are cloned for the tool-call check, and the answer is parsed anew. As text each is there three
#     times: as it came, as it is scanned and as it goes out. That is 2 x 16 + 3 = 35 times the size of both;
#   - a scanner reads an answer (from tokenfuse 1.41.1 it reads the values of the document). The second parsed copies
#     are not there: the clone of the arguments is gone before the call is sent, and the answer is parsed anew only
#     when the scanner is done. What is there: the request parsed (16), the answer parsed and twice as text (18), the
#     scanner itself, at most 3.25 times the document and 13 MiB with every country's pack on (asserted in tokenfuse's
#     crates/core/tests/dlp_memory.rs), and what was found: at most 131,072 findings of 40 bytes (from 1.42.0) in a
#     document, 5 MiB, once for secrets and twice for personal data, which is sorted into what acts and what is only
#     recorded. With 2 MiB for the memory of the patterns that is 16 times the request, 22 times the answer and
#     30 MiB. While the arguments are scanned there is no answer yet, and it is 22 times the request and 30 MiB;
#   - in shadow, a document no scan could read to its end is read once more as plain text, and there the findings have
#     no number they may not pass: one in 4 bytes, 10 times the text, and twice. The scan before it is over, so that is
#     16 times the request, 38 times the answer and 7 MiB. It also keeps every match of every rule of the operator's
#     own, 32 bytes each: the sum holds for a file with up to two rules that can match the same text, and each further
#     one adds 8 times the answer (three are over the limit). This gate cannot see that file. Its compiled rules can
#     take all of the 64 MiB for the process, so they come out of what the sum leaves.
#
# stack-k8s does the same sum for its own broker (its invariant 115).
#
# WHAT IT HOLDS, on compose.yaml as Docker Compose resolves it with every profile on:
#
#   A. the three numbers are set on tokenfuse-mcp-broker, not left to tokenfuse's defaults (128 calls, 64 MiB an
#      answer, 16 MiB a request), and calls x the largest of the three moments + 64 MiB for the process is within mem_limit;
#   B. the request is no smaller than the 1 MiB typryx and scopyx take, so nothing they accept is refused on the way;
#   C. scopyx and scopyx-browser cut a page at half the answer or less, so a long page arrives cut and marked, and
#      not as an error. Half, because JSON writes some characters longer than the page does;
#   D. the broker is tokenfuse v1.41.0 or later: before it, a request was read before its caller was known, and those
#      requests were in no sum here.
#      Over the ceiling up to 64 KiB of an admitted caller's body is still held for at most 5 s, out of the room the
#      sum leaves under the limit.
#
# It refuses to report OK when it measured nothing: no compose render, or no such service.
#
# Scenarios: features/the-broker-fits-its-memory.feature.
# Teeth: scripts/gates-have-teeth.sh, cases named "broker-memory".
set -euo pipefail
cd "$(dirname "$0")/.."

command -v docker >/dev/null 2>&1 || { echo "FAIL: docker is needed to resolve compose.yaml, so this measured NOTHING"; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/broker-memory.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT

python3 - "$scratch" <<'PY'
import json, os, re, subprocess, sys

scratch, root, bad = sys.argv[1], os.getcwd(), []
MIB = 1 << 20
BROKER = "tokenfuse-mcp-broker"
envfile = os.path.join(scratch, ".env")
with open(envfile, "w") as f:
    for n in sorted(set(re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*):\?", open("compose.yaml").read()))):
        f.write("%s=placeholder\n" % n)
clean = {k: v for k, v in os.environ.items() if not k.startswith(("COMPOSE_", "TOKENFUSE_", "SCOPYX_"))}
r = subprocess.run(["docker", "compose", "--project-directory", root, "--env-file", envfile, "-f",
                    os.path.join(root, "compose.yaml"), "--profile", "*", "config", "--format", "json"],
                   capture_output=True, text=True, env=clean)
if r.returncode != 0:
    print("FAIL: docker compose config failed, so this measured NOTHING: " + (r.stderr.strip().splitlines() or ["?"])[-1])
    sys.exit(1)
svc = json.loads(r.stdout)["services"]
for name in (BROKER, "scopyx", "scopyx-browser"):
    if name not in svc:
        print("FAIL: compose.yaml has no %s, so this measured NOTHING" % name)
        sys.exit(1)


def number(service, name):
    v = str((svc[service].get("environment") or {}).get(name) or "")
    if not re.fullmatch(r"[1-9][0-9]*", v):
        bad.append("%s does not set %s to a whole number, so the image's own default stands" % (service, name))
        return None
    return int(v)


image = str(svc[BROKER].get("image") or "")
rel = re.search(r":v(\d+)\.(\d+)\.(\d+)@sha256:", image)
if not rel:
    bad.append("the broker's image names no release by tag and digest, so what the broker reads before it knows the caller measured NOTHING")
elif tuple(int(x) for x in rel.groups()) < (1, 41, 0):
    bad.append("the broker's image is tokenfuse v%s.%s.%s: below v1.41.0 the broker reads a request before it knows the caller, so requests waiting at the door are outside this sum" % rel.groups())
calls = number(BROKER, "TOKENFUSE_MCP_MAX_CONCURRENT_CALLS")
answer = number(BROKER, "TOKENFUSE_MCP_UPSTREAM_MAX_BODY_BYTES")
request = number(BROKER, "TOKENFUSE_MAX_BODY_BYTES")
limit = int(svc[BROKER].get("mem_limit") or 0)
if calls and answer and request:
    parsed_again = 35 * (answer + request)
    scanned = max(max(16 * request + 22 * answer, 22 * request) + 30 * MIB, max(16 * request + 38 * answer, 38 * request) + 7 * MIB)
    worst = calls * max(parsed_again, scanned) + 64 * MIB
    if worst > limit:
        bad.append("%d calls of %g MiB answers and %g MiB requests can take %d MiB, %s, over the broker's limit of %d MiB"
                   % (calls, answer / MIB, request / MIB, worst // MIB,
                      "most of it while a scanner reads" if scanned > parsed_again else "most of it as parsed JSON",
                      limit // MIB))
    if request < MIB:
        bad.append("the broker refuses a request of 1 MiB, which typryx and scopyx take")
for name in ("scopyx", "scopyx-browser"):
    page = number(name, "SCOPYX_MAX_BYTES")
    if page and answer and page * 2 > answer:
        bad.append("%s: a page of %g MiB can be over the broker's answer of %g MiB, and then the agent gets an error"
                   % (name, page / MIB, answer / MIB))
if bad:
    for b in bad:
        print("FAIL: " + b)
    sys.exit(1)
print("OK: broker-fits-its-memory (invariant 106): %d calls at once can take %d MiB of the broker's %d MiB, and a scopyx page fits an answer"
      % (calls, worst // MIB, limit // MIB))
PY
