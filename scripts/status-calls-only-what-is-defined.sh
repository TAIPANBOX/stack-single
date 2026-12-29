#!/usr/bin/env bash
# Enforces that every function `./install.sh status` calls is defined by the time it runs.
#
# WHY
#
# install.sh is read from top to bottom, and `status` runs and exits in the middle of it. A
# function defined below that line does not exist for status, although the install, which
# reaches the same check at the end of the file, finds it. broker_callers_status read .env
# through identity_env_get, defined some 2800 lines lower: status printed `identity_env_get:
# command not found`, took the empty answer for "agent tokens are not required", skipped the
# check of invariant 75 and ended `every check passed` (measured 2026-12-22 on a box running
# 1.19.1 and then 1.20.0). check() sends a check's stderr to /dev/null, so the same fault
# inside one shows no message at all.
#
# HOW
#
#   A. RUN. The real `install.sh status` runs over scratch boxes with agent tokens required, on a
#      PATH whose docker and curl are stubs. bash's own command_not_found_handle, exported into the
#      run, writes down every name bash could not find, whatever the caller did with stderr.
#        A1. a box whose broker keys are the gateway's: no name is missing, and status prints the
#            `ok` line of the callers' check, so the check ran rather than returned early;
#        A2. a box with one key the gateway lacks, one with another secret and one off its static
#            list: status names each id, prints no secret, and counts three failed checks more
#            than it does on A1 (the stub stack fails some checks of its own on both).
#   B. READ. A stub box does not take every branch. So bash itself prints the functions it holds at
#      the line where status starts (declare -f, which drops comments), and every function reachable
#      from status_main, from tool_hold_main (agent-allow, agent-deny and agent-list leave at the
#      next line) or from keys_main (the line after that), is searched for the name of one install.sh defines only later. It reads names, not
#      calls: a message or a local that spells a later function's name fails too, and is reworded.
#
# Not covered: a variable set only later, and a function name built at run time.
#
# It refuses to report OK when the handler records nothing, when an entry point is gone, or when
# the functions status starts from cannot be read.
#
# (teeth cases: scripts/gates-have-teeth.sh, "status-calls-only-what-is-defined: ...")
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"

problems=0
fail() { printf 'FAIL: %s\n' "$*"; problems=$((problems + 1)); }

# shellcheck disable=SC2016  # the line as install.sh spells it, not an expansion
ENTRY='if [ "${1:-}" = status ]; then status_main; fi'
if [ ! -f install.sh ] || [ ! -f compose.yaml ]; then
  echo "FAIL: install.sh or compose.yaml is not there, so this gate measured NOTHING about status."
  exit 1
fi
if [ "$(grep -cxF "$ENTRY" install.sh)" != 1 ]; then
  echo "FAIL: install.sh does not start status on exactly one line of its own, so this gate measured NOTHING about status."
  exit 1
fi

# shellcheck disable=SC2016  # the line as install.sh spells it, not an expansion
if ! grep -q '^case "\${1:-}" in agent-allow|agent-deny|agent-list) tool_hold_main "\$@" ;; esac$' install.sh; then
  echo "FAIL: install.sh does not start the agent-* commands on a line of their own, so this gate measured NOTHING about them."
  exit 1
fi

# shellcheck disable=SC2016  # the line as install.sh spells it, not an expansion
if ! grep -qxF 'if [ "${1:-}" = keys ]; then keys_main "$@"; fi' install.sh; then
  echo "FAIL: install.sh does not start keys on a line of its own, so this gate measured NOTHING about it."
  exit 1
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/status-defined.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"

# ---- the recorder ------------------------------------------------------------
export MISSING="$work/missing"
# shellcheck disable=SC2329  # called by bash itself, in the run below
command_not_found_handle() {
  printf '%s\n' "$1" >>"$MISSING"
  printf '%s: command not found\n' "$1" >&2
  return 127
}
export -f command_not_found_handle
: >"$MISSING"
bash -c '(a_function_nobody_defined) >/dev/null 2>&1' || true
if ! grep -qx a_function_nobody_defined "$MISSING"; then
  echo "FAIL: this bash records no missing command (command_not_found_handle needs bash 4), so this gate measured NOTHING about status."
  exit 1
fi

# ---- the stubs: a healthy stack that runs every service compose.yaml declares --
grep -E '^  [a-z0-9-]+:$' compose.yaml | sed -E 's/^  //; s/:$//' | sort -u >"$work/services"
export SERVICES_FILE="$work/services"
cat >"$work/logs" <<'EOF'
tokenfuse: NDJSON export enabled
tokenfuse: run budget ceiling: a caller-declared or default budget is clamped to it
tokenfuse: client auth: ON (3 key(s))
tokenfuse: client auth: ON (0 key(s))
tokenfuse: identity map: ON (3 binding(s))
tokenfuse: serving one door on /v1/chat/completions
genaryx-web: bus LIVE
PASS wardryx.ndjson
EOF
export LOGS_FILE="$work/logs"
cat >"$work/bin/docker" <<'STUB'
#!/usr/bin/env bash
case " $* " in *" -i "*) cat >/dev/null ;; esac
case "${1:-} ${2:-}" in
  "compose ps") case " $* " in *" --services "*) cat "$SERVICES_FILE" ;; *) echo abc123 ;; esac ;;
  "compose logs") cat "$LOGS_FILE" ;;
  "compose port" | "port "*) echo 127.0.0.1:4100 ;;
  "run "*) echo "HTTP/1.0 200 OK" ;;
esac
exit 0
STUB
cat >"$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
echo '{"configured":true}'
STUB
chmod +x "$work/bin/docker" "$work/bin/curl"

# box NAME GATEWAY_KEYS GATEWAY_STATIC BROKER_KEYS BROKER_STATIC: a scratch box with agent tokens required
box() {
  mkdir -p "$work/$1"
  cat >"$work/$1/.env" <<EOF
GATEWAY_BIND='127.0.0.1'
GATEWAY_ADMIN='admin-for-the-gate'
WARDRYX_ADMIN='wardryx-admin-for-the-gate'
WARDRYX_GATEWAY='wardryx-gateway-for-the-gate'
CONSOLE_DOMAIN='console.example.internal'
GATEWAY_IDENTITY_MAP=/etc/tokenfuse/identity/identity.json
TOKENFUSE_AGENT_TOKENS='require'
GATEWAY_CLIENT_KEYS='$2'
TOKENFUSE_AGENT_TOKENS_STATIC_KEYS='$3'
TOKENFUSE_MCP_KEYS='$4'
TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS='$5'
EOF
}
# run_status NAME: status over that box; its words in NAME.out, what bash could not find in $MISSING
run_status() {
  : >"$MISSING"
  (cd "$ROOT" && PATH="$work/bin:$PATH" STACK_DIR="$work/$1" bash ./install.sh status) >"$work/$1.out" 2>&1
  rc=$?
  if ! grep -qE '^(every check passed|[0-9]+ check\(s\) (failed|could not measure))$' "$work/$1.out"; then
    fail "box $1: status ended $rc with no verdict, so it did not reach the end of its checks:"
    tail -n 5 "$work/$1.out" | sed 's/^/        /'
  fi
  if [ -s "$MISSING" ]; then
    fail "box $1: status ran and bash found no such function or command: $(sort -u "$MISSING" | paste -sd ' ' -)"
  fi
}

# ---- A1. the broker's keys are the gateway's -----------------------------------
box sound 'fixture-one:agents,fixture-two:stack-single,fixture-three:drills-broker' 'agents,stack-single,drills-broker' \
  'fixture-two:stack-single,fixture-three:drills-broker' 'stack-single,drills-broker'
run_status sound
grep -qF '   ok    MCP broker: every static key it admits (stack-single,drills-broker) is a gateway key' "$work/sound.out" \
  || fail "box sound: agent tokens are required and status printed no line about the broker's callers, so invariant 75 was not checked"

# ---- A2. three broker keys, each wrong in its own way ----------------------------
box broken 'fixture-one:agents,fixture-two:other-secret,fixture-three:off-the-list' 'agents,other-secret' \
  'fixture-four:not-held,fixture-five:other-secret,fixture-three:off-the-list' 'not-held,other-secret,off-the-list'
run_status broken
[ "$rc" -eq 1 ] || fail "box broken: status ended $rc over three broker keys the gateway refuses, not 1"
failed_of() { sed -n 's/^\([0-9][0-9]*\) check(s) failed$/\1/p' "$work/$1.out"; }
[ "$(failed_of broken)" = "$(($(failed_of sound) + 3))" ] \
  || fail "box broken: status counts $(failed_of broken) failed check(s) and $(failed_of sound) on the sound box: the three broker keys must add three, or the verdict does not hear them"
for want in \
  'MCP broker: admits the static key(s) not-held that the gateway does not hold' \
  'MCP broker: the gateway holds the key(s) other-secret with another secret' \
  'MCP broker: the gateway holds the key(s) off-the-list but its static list does not name them'; do
  grep -qF "   FAIL  $want" "$work/broken.out" || fail "box broken: status did not say: $want"
done
if grep -q 'fixture-' "$work/broken.out" "$work/sound.out"; then
  fail "status printed the secret of a key it judged"
fi

# ---- B. every branch, read off the functions bash holds when status starts --------
export DUMP="$work/functions"
python3 - "$ENTRY" "$work/install.sh" <<'PY'
import sys
entry, out = sys.argv[1:3]
text = open("install.sh").read()
# One function at a time, each between NULs, so no line inside a body can be taken for its end.
dump = 'for f in $(compgen -A function); do printf "%s\\0" "$f"; declare -f "$f"; printf "\\0"; done >"$DUMP"; exit 0'
open(out, "w").write(text.replace("\n" + entry + "\n", '\nif [ "${1:-}" = status ]; then ' + dump + "; fi\n", 1))
PY
STACK_DIR="$work/sound" bash "$work/install.sh" status >/dev/null 2>&1
python3 - "$DUMP" <<'PY' || problems=$((problems + 1))
import os
import re
import sys

parts = open(sys.argv[1]).read().split("\0") if os.path.exists(sys.argv[1]) else []
held = dict(zip(parts[0::2], parts[1::2]))
roots = ["status_main", "tool_hold_main", "keys_main"]
gone = [n for n in roots + ["stack_checks"] if n not in held]
if gone:
    print(f"FAIL: bash holds no {' and no '.join(gone)} where status starts, so what it calls was not read and this measured NOTHING.")
    sys.exit(1)
# Every way bash spells a definition: name(), name (), function name.
defs = re.compile(r"^[ \t]*(?:function[ \t]+([\w.:-]+)|([\w.:-]+)[ \t]*\(\))", re.M)
everything = {a or b for a, b in defs.findall(open("install.sh").read())}
odd = sorted(n for n in everything if not re.fullmatch(r"[A-Za-z_]\w*", n))
if odd:
    print(f"FAIL: install.sh defines {' '.join(odd)}: a name that is not a plain word cannot be followed here, so rename it")
    sys.exit(1)
word = re.compile(r"(?<![\w$./{-])[A-Za-z_]\w*(?![\w=-])")
queue = list(roots)
nested = set()
for name in queue:
    nested |= {a or b for a, b in defs.findall(held[name].split("\n", 1)[1])}
    for w in sorted(set(word.findall(held[name]))):
        if w in held and w not in queue:
            queue.append(w)
later = everything - set(held) - nested
if not later:
    print("FAIL: install.sh defines nothing after status starts, so this measured NOTHING.")
    sys.exit(1)
bad = 0
for name in queue:
    for w in sorted(set(word.findall(held[name])) & later):
        print(f"FAIL: {name}, which status, keys or an agent-* command reaches, names {w}, and install.sh defines {w} only after they have run and exited: move the definition above stack_checks")
        bad += 1
print(f"      read {len(queue)} functions status, keys and the agent-* commands reach; {len(later)} are defined after them")
sys.exit(1 if bad else 0)
PY

if [ "$problems" -ne 0 ]; then
  printf 'status-calls-only-what-is-defined: %d problem(s)\n' "$problems"
  exit 1
fi
echo "OK: every function status and the agent-* commands call is defined before it runs, and it judges the broker's callers"
