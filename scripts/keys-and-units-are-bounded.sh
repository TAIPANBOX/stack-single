#!/usr/bin/env bash
#
# Enforces invariant 93 of CLAUDE.md: a rate on every key and a monthly budget on every unit the
# installer mints.
#
# WHY
#
# One key per agent (invariant 92) splits who a key speaks for. It does not bound what a key can
# spend: a leaked agent key, or an agent in a loop, could call as fast as the gateway answers, and
# its unit carried no monthly budget (the minted map was attribution only). The run ceiling does not
# help, because the run id is the caller's: a caller that names a new run per call gets a new
# ceiling's worth each time. tokenfuse reads a per-key rate (TOKENFUSE_KEY_RPS, _BURST,
# _CONCURRENCY) and a unit's budget_usd_month; this launcher set neither.
#
# WHAT THIS CHECKS
#
#   A. COMPOSE. Every service that runs the tokenfuse gateway (the image, no subcommand) sets
#      TOKENFUSE_KEY_RPS, TOKENFUSE_KEY_BURST and TOKENFUSE_KEY_CONCURRENCY from KEY_RPS, KEY_BURST
#      and KEY_CONCURRENCY with the defaults 2, 10 and 8.
#   B. THE INSTALLER'S CHECK. The `# key-limits:` block, run in scratch boxes: good values pass and
#      are kept in .env by key_limits_apply; a value tokenfuse would refuse (0, a word, a burst under
#      1, a fraction of a call in flight) and every malformed UNIT_BUDGETS (empty, an empty entry, no
#      `=`, unit peer, an unknown unit, a unit twice, 0, a word) stop the run before .env is touched,
#      never echoing the value; a bad line kept in .env stops it too.
#   C. THE MINTED MAP. The identity-mint block, run with agent tokens and a crew ceiling: every unit
#      carries a monthly budget above 0, the defaults are the ones named in install.sh, and
#      UNIT_BUDGETS moves only the units it names.
#   D. THE WORDS. README names the four settings and says the run id stays the caller's.
#
# AND IT REFUSES TO REPORT OK ON NOTHING: no gateway service, no block, or a map with no unit.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

problems=0
fail() { printf 'FAIL: %s\n' "$*"; problems=$((problems + 1)); }
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

[ -f compose.yaml ] && [ -f install.sh ] || { fail "compose.yaml or install.sh is not there, so this gate measured NOTHING"; exit 1; }

# ---- A. compose ------------------------------------------------------------------------------------
python3 - compose.yaml <<'PY' || problems=$((problems + 1))
import re
import sys

text = open(sys.argv[1]).read()
blocks = {}
section = None
current = None
for line in text.split("\n"):
    if re.match(r"^\S", line):
        section = line.rstrip(":")
        current = None
        continue
    if section != "services":
        continue
    m = re.match(r"^  ([A-Za-z0-9_.-]+):\s*$", line)
    if m:
        current = m.group(1)
        blocks[current] = []
        continue
    if current:
        blocks[current].append(line)
want = {
    "TOKENFUSE_KEY_RPS": "${KEY_RPS:-2}",
    "TOKENFUSE_KEY_BURST": "${KEY_BURST:-10}",
    "TOKENFUSE_KEY_CONCURRENCY": "${KEY_CONCURRENCY:-8}",
}
gateways = []
bad = 0
for name, lines in blocks.items():
    body = "\n".join(lines)
    if not re.search(r"^\s+image:\s*\S*ghcr\.io/taipanbox/tokenfuse:", body, re.M):
        continue
    cm = re.search(r"^\s+command:\s*(.*)$", body, re.M)
    if cm and cm.group(1).strip() not in ('["/usr/local/bin/tokenfuse"]', "/usr/local/bin/tokenfuse"):
        continue
    gateways.append(name)
    for var, val in want.items():
        m = re.search(r"^\s+" + var + r":\s*(\S+)\s*$", body, re.M)
        if not m:
            print(f"FAIL: A. {name} sets no {var}, so a key there calls as fast as the gateway answers")
            bad += 1
        elif m.group(1) != val:
            print(f"FAIL: A. {name} sets {var} to {m.group(1)}, not {val}")
            bad += 1
if not gateways:
    print("FAIL: A. compose.yaml runs no tokenfuse gateway, so this gate measured NOTHING about the per-key limits")
    bad += 1
sys.exit(1 if bad else 0)
PY

# ---- B. the installer's check ------------------------------------------------------------------------
KL="$(sed -n '/^# key-limits: begin$/,/^# key-limits: end$/p' install.sh)"
[ -z "$KL" ] || KL="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$KL"
GEN="$(sed -n '/^# gen: begin$/,/^# gen: end$/p' install.sh)"
IDB="$(sed -n '/^# identity-files: begin$/,/^# identity-files: end$/p' install.sh)"
# The .env readers the block calls are defined above stack_checks (invariant 96), so they are lifted with it.
[ -z "$IDB" ] || IDB="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$IDB"
MINT="$(sed -n '/^# identity-mint: begin$/,/^# identity-mint: end$/p' install.sh)"
[ -z "$MINT" ] || MINT="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$MINT"
TOK="$(sed -n '/^# agent-tokens: begin$/,/^# agent-tokens: end$/p' install.sh)"
[ -z "$TOK" ] || TOK="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$TOK"
DRL="$(sed -n '/^# drills-broker-key: begin$/,/^# drills-broker-key: end$/p' install.sh)"
for pair in "KL:key-limits" "GEN:gen" "IDB:identity-files" "MINT:identity-mint" "TOK:agent-tokens" "DRL:drills-broker-key"; do
  v="${pair%%:*}"
  [ -n "${!v}" ] || fail "install.sh has no '# ${pair#*:}: begin' .. 'end' block, so this gate measured NOTHING about the bounds"
done
for fn in key_limits_resolve key_limits_apply; do
  grep -q "^$fn()" <<<"$KL" || fail "the key-limits block defines no $fn, so this gate measured NOTHING about the bounds"
done
for fn in unit_budgets_why mint_budgets_resolve; do
  grep -q "^$fn()" <<<"$MINT" || fail "the identity-mint block defines no $fn, so this gate measured NOTHING about UNIT_BUDGETS"
done
grep -q '^unit_budget_of()' <<<"$MINT" || fail "the identity-mint block defines no unit_budget_of, so the minted units were given NOTHING"
[ "$problems" -eq 0 ] || { printf 'keys-and-units-are-bounded: %d problem(s)\n' "$problems"; exit 1; }

grep -q '^  mint_budgets_resolve$' <<<"$(sed -n '/^mint_resolve() {/,/^}$/p' install.sh)" \
  || fail "mint_resolve never calls mint_budgets_resolve, so UNIT_BUDGETS is taken unchecked and a bad figure reaches the minted map"
[ "$problems" -eq 0 ] || { printf 'keys-and-units-are-bounded: %d problem(s)\n' "$problems"; exit 1; }

# The copy of .env, which holds every secret of the box, is made by env_keep alone, in the 0600 file mktemp makes.
if grep -qE 'mktemp|cp |>"' <<<"$(sed -n '/^key_limits_apply() {/,/^}$/p' <<<"$KL")" \
  || ! grep -qE '^  tmp="\$\(mktemp "\$env\.keys\.XXXXXX"\)"' <<<"$(sed -n '/^env_keep() {/,/^}$/p' install.sh)"; then
  fail "key_limits_apply copies .env, which holds every secret of the box, by itself, or env_keep makes its copy without mktemp: a copy made with the default umask is readable by every local user"
fi
[ "$problems" -eq 0 ] || { printf 'keys-and-units-are-bounded: %d problem(s)\n' "$problems"; exit 1; }

# kl DIR [VAR=VALUE...]: key_limits_resolve and mint_budgets_resolve (UNIT_BUDGETS lives with the units it budgets),
# then key_limits_apply, over DIR/.env.
kl() {
  local d="$1"
  shift
  env -i PATH="$PATH" HOME="$d" STACK_DIR="$d" KL="$KL" MINT="$MINT" "$@" bash -c '
    set -euo pipefail
    note() { :; }
    die() { printf "die: %s\n" "$*"; exit 1; }
    eval "$KL"; eval "$MINT"
    key_limits_resolve
    mint_budgets_resolve
    key_limits_apply
    echo APPLIED' 2>&1
}
mkbox() { local d; d="$(mktemp -d "$scratch/kl.XXXXXX")"; printf 'GATEWAY_BIND=127.0.0.1\n' >"$d/.env"; printf '%s' "$d"; }

d="$(mkbox)"
out="$(kl "$d")"
grep -qx APPLIED <<<"$out" || fail "B. a box that names no limit was refused: $(grep '^die' <<<"$out")"
d="$(mkbox)"
out="$(kl "$d" KEY_RPS=0.5 KEY_BURST=3 KEY_CONCURRENCY=4 UNIT_BUDGETS=agents=7.25,drills=1)"
if ! grep -qx APPLIED <<<"$out"; then
  fail "B. good limits and budgets were refused: $(grep '^die' <<<"$out")"
else
  for line in "KEY_RPS='0.5'" "KEY_BURST='3'" "KEY_CONCURRENCY='4'" "UNIT_BUDGETS='agents=7.25,drills=1'"; do
    grep -qxF "$line" "$d/.env" || fail "B. key_limits_apply did not keep $line in .env for the next run"
  done
fi
for bad in "KEY_RPS=0" "KEY_RPS=zz9secret" "KEY_RPS=2000000" "KEY_RPS=-1" "KEY_BURST=0.5" "KEY_BURST=zz9secret" \
           "KEY_CONCURRENCY=0" "KEY_CONCURRENCY=1.5" "KEY_CONCURRENCY=zz9secret" \
           "UNIT_BUDGETS=" "UNIT_BUDGETS=agents=1,,drills=1" "UNIT_BUDGETS=agents" "UNIT_BUDGETS=peer=5" \
           "UNIT_BUDGETS=zz9secret=5" "UNIT_BUDGETS=agents=1,agents=2" "UNIT_BUDGETS=agents=0" "UNIT_BUDGETS=agents=zz9secret"; do
  d="$(mkbox)"
  cp "$d/.env" "$d/env.before"
  out="$(kl "$d" "$bad")"
  if grep -qx APPLIED <<<"$out"; then
    fail "B. $bad was taken: tokenfuse refuses to start on it, or a unit would carry no budget"
  else
    grep -q zz9secret <<<"$out" && fail "B. the refusal of $bad printed the value it was given"
    cmp -s "$d/.env" "$d/env.before" || fail "B. $bad changed .env before it was refused"
  fi
done
d="$(mkbox)"
out="$(kl "$d" UNIT_BUDGETS=peer=5)"
grep -q VOUCHRYX_PEER_BUDGET_USD <<<"$out" || fail "B. UNIT_BUDGETS naming unit peer is refused without pointing at VOUCHRYX_PEER_BUDGET_USD, where a peer site's budget is set"
d="$(mkbox)"; printf "KEY_RPS='0'\n" >>"$d/.env"
out="$(kl "$d")"
grep -qx APPLIED <<<"$out" && fail "B. a KEY_RPS of 0 kept in .env was taken, and the gateway would refuse to start on it"
d="$(mkbox)"; printf "UNIT_BUDGETS='peer=5'\n" >>"$d/.env"
out="$(kl "$d")"
grep -qx APPLIED <<<"$out" && fail "B. a UNIT_BUDGETS kept in .env naming unit peer was taken"

# ---- C. the minted map --------------------------------------------------------------------------------
fx() { local s; s="$(head -c 4096 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9')"; printf '%s' "${s:0:40}"; }
mint() { # DIR [VAR=VALUE...]
  local d="$1"
  shift
  env -i PATH="$PATH" HOME="$d" STACK_DIR="$d" GEN="$GEN" IDB="$IDB" MINT="$MINT" TOK="$TOK" DRL="$DRL" "$@" bash -c '
    set -euo pipefail
    note() { :; }
    die() { printf "die: %s\n" "$*"; exit 1; }
    eval "$GEN"; eval "$IDB"; eval "$MINT"; eval "$TOK"; eval "$DRL"
    identity_door main
    MINT_ON=1; MINT_DOMAIN=local; AGENT_TOKENS_ON=1; COSTCREW_CEILING_SET=5; MINT_AGENT_NAMES=""
    STATIC_KEY_IDS_LIST=""; EXISTING_GATEWAY_IDS=""; EXISTING_MCP_IDS=""
    mint_prepare
    cp "$IDENTITY_MAP_SRC" "$STACK_DIR/map.seen"
    echo MINTED' 2>&1
}
mkmint() {
  local d; d="$(mktemp -d "$scratch/mint.XXXXXX")"
  {
    printf "GENARYX_COPILOT_FUSE_KEY='%s'\n" "$(fx)"
    printf "GATEWAY_AGENT_KEY='%s'\n" "$(fx)"
    printf "GATEWAY_DRILLS_KEY='%s'\n" "$(fx)"
    printf "GATEWAY_BROKER_KEY='%s'\n" "$(fx)"
    printf "GATEWAY_COSTCREW_KEY='%s'\n" "$(fx)"
    printf "GATEWAY_KEYS_PER_AGENT='1'\n"
    printf 'TOKENFUSE_MCP_KEYS=%s:stack-single\n' "$(fx)"
  } >"$d/.env"
  printf '%s' "$d"
}
defaults="$(sed -n 's/^KEY_LIMITS_DEFAULT_BUDGETS="\(.*\)"$/\1/p' install.sh)"
[ -n "$defaults" ] || fail "C. install.sh names no KEY_LIMITS_DEFAULT_BUDGETS, so the minted budgets were compared with NOTHING"
judge() { # MAP LABEL WANT(unit=usd,...)
  python3 - "$1" "$2" "$3" <<'PY' || problems=$((problems + 1))
import json
import sys

m = json.load(open(sys.argv[1]))
label, want = sys.argv[2], dict(e.split("=") for e in sys.argv[3].split(","))
units = m.get("units", [])
bad = 0
if not units:
    print(f"FAIL: C. {label}: the minted map declares no unit, so this measured NOTHING")
    sys.exit(1)
for u in units:
    uid, b = u.get("id"), u.get("budget_usd_month")
    if uid == "peer":
        continue
    if not isinstance(b, (int, float)) or isinstance(b, bool) or b <= 0:
        print(f"FAIL: C. {label}: unit {uid} carries no monthly budget above 0")
        bad += 1
    elif uid in want and float(want[uid]) != float(b):
        print(f"FAIL: C. {label}: unit {uid} carries {b}, not {want[uid]}")
        bad += 1
    elif uid not in want:
        print(f"FAIL: C. {label}: unit {uid} is minted and has no default budget in install.sh")
        bad += 1
sys.exit(1 if bad else 0)
PY
}
d="$(mkmint)"
out="$(mint "$d")"
if grep -qx MINTED <<<"$out"; then judge "$d/map.seen" "the defaults" "$defaults"; else fail "C. a minted box was refused: $(grep '^die' <<<"$out")"; fi
d="$(mkmint)"
out="$(mint "$d" UNIT_BUDGETS=agents=7.25)"
if grep -qx MINTED <<<"$out"; then
  judge "$d/map.seen" "UNIT_BUDGETS=agents=7.25" "$(sed 's/agents=[0-9.]*/agents=7.25/' <<<"$defaults")"
else
  fail "C. a minted box with UNIT_BUDGETS was refused: $(grep '^die' <<<"$out")"
fi

# ---- D. the words ---------------------------------------------------------------------------------------
for w in KEY_RPS KEY_BURST KEY_CONCURRENCY UNIT_BUDGETS; do
  grep -q "$w" docs/what-comes-up.md || fail "D. README (docs/what-comes-up.md) does not name $w"
done
grep -qi 'run id stays the caller' docs/what-comes-up.md || fail "D. README (docs/what-comes-up.md) does not say the run id stays the caller's, and what bounds it"

if [ "$problems" -eq 0 ]; then
  echo "OK: keys-and-units-are-bounded (invariant 93): every gateway rates each key (2, 10, 8 by default), the installer refuses a limit or budget tokenfuse would refuse without echoing it, and every minted unit carries a monthly budget"
else
  printf 'keys-and-units-are-bounded: %d problem(s)\n' "$problems"
  exit 1
fi
