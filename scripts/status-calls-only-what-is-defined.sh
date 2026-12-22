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
#            list: status names each id, prints no secret, and ends 1.
#   B. READ. A stub box does not take every branch. So bash itself prints the functions it holds at
#      the line where status starts (declare -f, which drops comments), and every function reachable
#      from status_main is searched for the name of one install.sh defines only later.
#
# It refuses to report OK when the handler records nothing, when the entry point is gone, or when
# status_main cannot be read.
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
open(out, "w").write(text.replace("\n" + entry + "\n", '\nif [ "${1:-}" = status ]; then declare -f >"$DUMP"; exit 0; fi\n', 1))
PY
STACK_DIR="$work/sound" bash "$work/install.sh" status >/dev/null 2>&1
python3 - "$DUMP" <<'PY' || problems=$((problems + 1))
import os
import re
import sys

dump = open(sys.argv[1]).read() if os.path.exists(sys.argv[1]) else ""
# declare -f prints a top-level function as `name () ` at column 0 and ends it with `}` at column 0.
held = {m[1]: m[2] for m in re.finditer(r"^([A-Za-z_]\w*) \(\) *\n(.*?)^\}$", dump, re.M | re.S)}
if "status_main" not in held or "stack_checks" not in held:
    print("FAIL: bash holds no status_main or no stack_checks where status starts, so its functions were not read and this measured NOTHING.")
    sys.exit(1)
word = re.compile(r"(?<![\w$./{-])[A-Za-z_]\w*(?![\w=-])")
via = {"status_main": None}
queue = ["status_main"]
nested = set()
for name in queue:
    nested |= set(re.findall(r"^\s+(?:function )?([A-Za-z_]\w*) \(\)", held[name], re.M))
    for w in sorted(set(word.findall(held[name]))):
        if w in held and w not in via:
            via[w] = name
            queue.append(w)
everything = set(re.findall(r"^\s*([A-Za-z_]\w*)\(\) *[{(]", open("install.sh").read(), re.M))
later = everything - set(held) - nested
if not later:
    print("FAIL: install.sh defines nothing after status starts, so this measured NOTHING.")
    sys.exit(1)
bad = 0
for name in queue:
    for w in sorted(set(word.findall(held[name])) & later):
        print(f"FAIL: {name}, which status reaches, names {w}, and install.sh defines {w} only after status has run and exited: move the definition above stack_checks")
        bad += 1
print(f"      read {len(queue)} functions status reaches; {len(later)} are defined after it")
sys.exit(1 if bad else 0)
PY

if [ "$problems" -ne 0 ]; then
  printf 'status-calls-only-what-is-defined: %d problem(s)\n' "$problems"
  exit 1
fi
echo "OK: every function status calls is defined before it runs, and it judges the broker's callers"
