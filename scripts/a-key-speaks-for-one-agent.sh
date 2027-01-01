#!/usr/bin/env bash
#
# Enforces invariant 92 of CLAUDE.md: every client key the installer mints speaks for
# one agent, and the few that one process uses for many agents say "shared": true and
# name exactly the agents that process speaks for.
#
# WHAT THIS IS ABOUT
#
# tokenfuse's invariant 159 (its next release after v1.29.0): an identity-map keys[]
# entry that can speak as more than one agent (a pattern ending in `*`, more than one
# agent, or no agents list) stops the gateway and the MCP broker at start, exit 2,
# unless the entry says "shared": true. The reason: with one key bound to
# agent://<td>/agents/*, any agent holding it could name any other agent under agents/
# and spend under that agent's identity and budget. Until this change the installer
# minted exactly that key (`agents`), and `broker`, `drills`, `costcrew` and
# `drills-broker` were prefixes too, so the next tokenfuse would not start on any box
# this installer had keyed. tokenfuse v1.29.0 read `shared` as an unknown field and
# ignored it, so the map this gate requires works on both; v1.30.0, the pin since 1.17.0, enforces it.
#
# WHAT THIS CHECKS
#
#   A. THE MINTED MAP, the `# identity-mint:` block run in scratch boxes (fresh, with
#      agent tokens, the broker's callers, a CostCrew ceiling and a peer site's agents):
#      every entry names one literal agent and says nothing of shared, or it is one of
#      drills, drills-broker, costcrew, says "shared": true and names exactly
#      the agents its process speaks for: the drills' own ids (drills, drills-broker),
#      the crew (costcrew). The operator's key `agents` and the broker's key `broker`
#      name agent://<td>/agents/operator alone, and no key names a peer site's agent
#      (its token carries unit peer, which a key in another unit contradicts). An entry
#      the next tokenfuse would refuse is named as such.
#   B. THE UPGRADE: a .env an earlier release minted (the agents' key bound to every
#      agent) gets a new agents' key, once, written to agent-key, and the marker; the
#      other minted secrets stay; a second run changes nothing; nothing printed holds a
#      secret.
#   C. AGENT_NAMES: one key per named agent, agent-<name>, bound to that agent alone,
#      each in agent-keys/<name> (0600, in a 0700 directory); kept by a re-run that
#      names nothing; a name dropped loses its key and its file; `none` drops all; bad
#      names, `operator`, a name twice and AGENT_NAMES on a box with the operator's own
#      keys are refused before .env is touched, never echoing the value. A named agent's
#      key stays off the static allow-list unless STATIC_KEY_IDS names it.
#   D. THE NEXT GATEWAY'S REFUSAL: identity_check against a stand-in image that answers
#      what tokenfuse prints for invariant 159 stops the run, says nothing was changed,
#      and tells the operator to give each agent its own key or say shared.
#   E. WIRING: the MCP broker reads the gateway's identity map, read only (the release
#      notes' third step); install.sh tells no operator to bind a key to agents/*; the
#      forward check of an operator's map runs after the gateway image read it.
#   F. WITH DOCKER (CI): the pinned gateway image reads each minted map; the drills'
#      lists are exactly the agent_id values of the pinned mockryx image's scenarios
#      (and the box's own copy); the forward check names a prefix key in an operator's
#      map and is silent on a shared one.
#
# AND IT REFUSES TO REPORT OK ON NOTHING
#
# No mint block, no function, no map composed, no Docker: each is reported and fails.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

problems=0
fail() { printf 'FAIL: %s\n' "$*"; problems=$((problems + 1)); }
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

GEN="$(sed -n '/^# gen: begin$/,/^# gen: end$/p' install.sh)"
IDB="$(sed -n '/^# identity-files: begin$/,/^# identity-files: end$/p' install.sh)"
# The .env readers the block calls are defined above stack_checks (invariant 96), so they are lifted with it.
[ -z "$IDB" ] || IDB="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$IDB"
MINT="$(sed -n '/^# identity-mint: begin$/,/^# identity-mint: end$/p' install.sh)"
[ -z "$MINT" ] || MINT="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$MINT"
TOK="$(sed -n '/^# agent-tokens: begin$/,/^# agent-tokens: end$/p' install.sh)"
[ -z "$TOK" ] || TOK="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$TOK"
DRL="$(sed -n '/^# drills-broker-key: begin$/,/^# drills-broker-key: end$/p' install.sh)"
for pair in "GEN:gen" "IDB:identity-files" "MINT:identity-mint" "TOK:agent-tokens" "DRL:drills-broker-key"; do
  v="${pair%%:*}"
  [ -n "${!v}" ] || fail "install.sh has no '# ${pair#*:}: begin' .. 'end' block, so this gate measured NOTHING about the keys it mints"
done
for fn in mint_resolve mint_prepare mint_apply mint_key_entry static_keep_ok identity_many_warn; do
  grep -q "^$fn()" <<<"$MINT$TOK$IDB" || fail "install.sh defines no $fn, so this gate measured NOTHING about one key per agent"
done
[ "$problems" -eq 0 ] || { printf 'a-key-speaks-for-one-agent: %d problem(s)\n' "$problems"; exit 1; }

fx() { local s; s="$(head -c 4096 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9')"; printf '%s' "${s:0:40}"; }
mode_of() { if stat -c %a "$1" >/dev/null 2>&1; then stat -c %a "$1"; else stat -f %Lp "$1"; fi; }
envv() { sed -n "s/^$2=//p" "$1/.env" | tail -1 | sed "s/^'//; s/'\$//"; }

# run DIR [VAR=VALUE...]: sections 0f, 3 and 3e of a minted box: identity_resolve, mint_resolve,
# mint_prepare, identity_apply's write of the spec, mint_apply. GATE_TOKENS=1 turns agent tokens on.
run() {
  local d="$1"
  shift
  env -i PATH="$PATH" HOME="$d" STACK_DIR="$d" GEN="$GEN" IDB="$IDB" MINT="$MINT" TOK="$TOK" DRL="$DRL" "$@" bash -c '
    set -euo pipefail
    note() { printf "note: %s\n" "$*"; }
    die() { printf "die: %s\n" "$*"; exit 1; }
    eval "$GEN"; eval "$IDB"; eval "$MINT"; eval "$TOK"; eval "$DRL"
    identity_door main
    identity_resolve
    mint_resolve
    AGENT_TOKENS_ON="${GATE_TOKENS:-0}"; COSTCREW_CEILING_SET="${GATE_CEILING:-0}"
    VX_PEER_SPEC="${GATE_PEER_SPEC:-}"; VX_PEER_BUDGET="${GATE_PEER_BUDGET:-}"
    STATIC_KEY_IDS_LIST="${GATE_STATIC:-}"; EXISTING_GATEWAY_IDS=""; EXISTING_MCP_IDS=""; REMOVED_STATIC_IDS=""
    mint_prepare
    [ -z "$IDENTITY_MAP_SRC" ] || cp "$IDENTITY_MAP_SRC" "$STACK_DIR/map.seen"
    [ "$(identity_env_get GATEWAY_CLIENT_KEYS)" = "$IDENTITY_KEYS_NEW" ] || identity_env_set GATEWAY_CLIENT_KEYS "$IDENTITY_KEYS_NEW"
    mint_apply
    [ -z "${GATE_NOTE:-}" ] || { IDENTITY_MINTED=1; mint_reach_note; echo; }
    printf "spec=%s\n" "$IDENTITY_KEYS_NEW"' 2>&1
  printf 'rc=%s\n' "$?"
}
rc_of() { sed -n 's/^rc=//p' <<<"$1" | tail -1; }

mk() { # [tokens]: a box whose .env holds only what earlier blocks of a run write
  local d; d="$(mktemp -d "$scratch/box.XXXXXX")"
  printf 'SENTINEL=1\n' >"$d/.env"
  if [ "${1:-}" = tokens ]; then
    printf "GATEWAY_BROKER_KEY='%s'\n" "$(fx)" >>"$d/.env"
    printf 'TOKENFUSE_MCP_KEYS=%s:stack-single,%s:drills-broker\n' "$(fx)" "$(fx)" >>"$d/.env"
  fi
  printf '%s' "$d"
}

DRILLS_GW="$(bash -c "$MINT"$'\nprintf "%s" "$MINT_DRILL_AGENTS"' 2>/dev/null)"
DRILLS_MCP="$(bash -c "$MINT"$'\nprintf "%s" "$MINT_DRILLS_BROKER_AGENTS"' 2>/dev/null)"
[ -n "$DRILLS_GW" ] || fail "A. the identity-mint block sets no MINT_DRILL_AGENTS, the agent ids the fire drills speak as at the gateway"
[ -n "$DRILLS_MCP" ] || fail "A. the identity-mint block sets no MINT_DRILLS_BROKER_AGENTS, the agent ids the fire drills speak as at the broker"

# judge MAPFILE LABEL EXPECT_JSON: each entry against invariant 159 and against what it must name.
judge() {
  python3 - "$1" "$2" "$3" <<'PY' || problems=$((problems + 1))
import json
import sys

m = json.load(open(sys.argv[1]))
label = sys.argv[2]
expect = json.loads(sys.argv[3])
keys = {}
bad = 0


def no(msg):
    global bad
    print(f"FAIL: {label}: {msg}")
    bad += 1


SHARED_OK = {"drills", "drills-broker", "costcrew"}
for k in m.get("keys", []):
    kid = k.get("key_id")
    if kid in keys:
        no(f"keys[] names {kid} twice")
    keys[kid] = k
    agents = k.get("agents")
    many = not (isinstance(agents, list) and len(agents) == 1 and isinstance(agents[0], str) and "*" not in agents[0])
    shared = k.get("shared") is True
    if many and not shared:
        no(f"keys[] {kid} names {agents!r}, more than one agent, and does not say \"shared\": true: the next tokenfuse "
           f"refuses this map at start (its invariant 159), and whoever holds the key can speak as any of them")
    if shared and not many:
        no(f"keys[] {kid} says shared for one agent, which makes the gateway warn on every start for nothing")
    if shared and kid not in SHARED_OK:
        no(f"keys[] {kid} says shared, and only the drills and the crew's runner are one process speaking for many")
    # A peer site's agent comes in with a token whose unit is peer (CLAUDE.md invariant 91). The gateway refuses that
    # token 403 unit_contradicts_map once any key of the map names the agent in another unit, so no key names one.
    for a in agents if isinstance(agents, list) else []:
        if isinstance(a, str) and a.startswith("agent://peer."):
            no(f"keys[] {kid} names {a}, a peer site's agent: its token carries unit peer, and a key naming it in "
               f"unit {k.get('unit')!r} makes the gateway refuse that token 403 unit_contradicts_map")
for kid, want in expect.items():
    if want is None:
        if kid in keys:
            no(f"keys[] binds {kid}, which this box should not have")
        continue
    if kid not in keys:
        no(f"the minted map does not bind {kid}")
        continue
    got = keys[kid].get("agents") or []
    if sorted(got) != sorted(want):
        no(f"keys[] {kid} names {got!r}, not exactly {sorted(want)!r}")
for kid in keys:
    if kid not in expect:
        no(f"the minted map binds {kid}, which this gate did not expect")
sys.exit(1 if bad else 0)
PY
}
ids_json() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1].split()))' "$1"; }

# ---- A. the minted map -----------------------------------------------------------------------------
d="$(mk)"
out="$(run "$d")"
if [ "$(rc_of "$out")" != 0 ]; then
  fail "A. a box given no keys was refused: $(grep '^die' <<<"$out")"
elif [ ! -s "$d/map.seen" ]; then
  fail "A. the installer composed no identity map, so this gate measured NOTHING"
else
  judge "$d/map.seen" "A. a fresh box" "{\"felyx\": [\"agent://local/genaryx/felyx\"], \"agents\": [\"agent://local/agents/operator\"], \"drills\": $(ids_json "$DRILLS_GW")}"
fi

d="$(mk tokens)"
PEER_SPEC='agent://peer.local/forge-bot=agent://home.example/agents/forge-bot,agent://peer.local/two=agent://home.example/agents/two'
out="$(run "$d" GATE_TOKENS=1 GATE_CEILING=5 GATE_PEER_SPEC="$PEER_SPEC" GATE_PEER_BUDGET=25)"
if [ "$(rc_of "$out")" != 0 ]; then
  fail "A. a box with agent tokens, a crew ceiling and a peer was refused: $(grep '^die' <<<"$out")"
elif [ ! -s "$d/map.seen" ]; then
  fail "A. the installer composed no identity map with agent tokens on, so this gate measured NOTHING"
else
  judge "$d/map.seen" "A. agent tokens, a crew and a peer" "{\"felyx\": [\"agent://local/genaryx/felyx\"], \"agents\": [\"agent://local/agents/operator\"], \"drills\": $(ids_json "$DRILLS_GW"), \"broker\": [\"agent://local/agents/operator\"], \"costcrew\": [\"agent://local/costcrew/*\"], \"stack-single\": [\"agent://local.invalid/install-check\"], \"drills-broker\": $(ids_json "$DRILLS_MCP")}"
fi
d="$(mk tokens)"
out="$(run "$d" GATE_TOKENS=1)"
[ "$(rc_of "$out")" = 0 ] && [ -s "$d/map.seen" ] \
  && judge "$d/map.seen" "A. agent tokens and no peer" "{\"felyx\": [\"agent://local/genaryx/felyx\"], \"agents\": [\"agent://local/agents/operator\"], \"drills\": $(ids_json "$DRILLS_GW"), \"broker\": [\"agent://local/agents/operator\"], \"stack-single\": [\"agent://local.invalid/install-check\"], \"drills-broker\": $(ids_json "$DRILLS_MCP")}" \
  || fail "A. a box with agent tokens and no peer was refused or composed no map: $(grep '^die' <<<"$out")"
for id in $DRILLS_GW $DRILLS_MCP; do
  case "$id" in
    agent://mockryx.local/*\**|*\**) fail "A. a drills' agent id is a pattern ($id): the drills key would speak for any agent under it" ;;
    agent://mockryx.local/?*|agent://ungranted.invalid/?*) ;;
    *) fail "A. a drills' agent id ($id) is outside the drills' own domains, so the drills key could speak as an agent of this box" ;;
  esac
done

# ---- B. the upgrade: the agents' key an earlier release bound to every agent -----------------------
d="$(mk tokens)"
OLD_AGENTS="$(fx)"; OLD_FELYX="$(fx)"; OLD_DRILLS="$(fx)"
printf "GENARYX_COPILOT_FUSE_KEY='%s'\nGATEWAY_AGENT_KEY='%s'\nGATEWAY_DRILLS_KEY='%s'\nGATEWAY_IDENTITY_MINTED='1'\n" "$OLD_FELYX" "$OLD_AGENTS" "$OLD_DRILLS" >>"$d/.env"
printf '%s\n' "$OLD_AGENTS" >"$d/agent-key"
chmod 0600 "$d/agent-key"
out="$(run "$d" GATE_TOKENS=1)"
if [ "$(rc_of "$out")" != 0 ]; then
  fail "B. an upgrade from a box whose agents' key spoke for every agent was refused: $(grep '^die' <<<"$out")"
else
  nk="$(envv "$d" GATEWAY_AGENT_KEY)"
  [[ "$nk" =~ ^[A-Za-z0-9]{40}$ ]] || fail "B. the upgrade left no 40-character agents' key in .env"
  [ "$nk" != "$OLD_AGENTS" ] || fail "B. the upgrade kept the agents' key every agent under agents/ may hold, so any of them can now speak as the operator's agent: it must be minted again"
  [ "$(cat "$d/agent-key" 2>/dev/null)" = "$nk" ] || fail "B. agent-key does not hold the new agents' key"
  [ "$(envv "$d" GENARYX_COPILOT_FUSE_KEY)" = "$OLD_FELYX" ] || fail "B. the upgrade changed Felyx's key, which only the console holds"
  [ "$(envv "$d" GATEWAY_DRILLS_KEY)" = "$OLD_DRILLS" ] || fail "B. the upgrade changed the drills' key, which no agent holds"
  [ "$(envv "$d" GATEWAY_KEYS_PER_AGENT)" = 1 ] || fail "B. the upgrade did not write GATEWAY_KEYS_PER_AGENT=1, so the next run would mint the agents' key again"
  grep -q '^note: .*agents.*minted again' <<<"$out" || fail "B. the upgrade did not say the agents' key was minted again (its holders need the new one)"
  for s in "$OLD_AGENTS" "$nk"; do grep -qF -- "$s" <<<"$(grep -v '^spec=' <<<"$out")" && fail "B. a secret appears in what the upgrade printed"; done
  cp "$d/.env" "$scratch/env1"; cp "$d/map.seen" "$scratch/map1"; cp "$d/agent-key" "$scratch/key1"
  out="$(run "$d" GATE_TOKENS=1)"
  { cmp -s "$d/.env" "$scratch/env1" && cmp -s "$d/map.seen" "$scratch/map1" && cmp -s "$d/agent-key" "$scratch/key1"; } \
    || fail "B. a second run after the upgrade changed .env, the map or agent-key: the agents' key must be minted again once"
  grep -q 'minted again' <<<"$out" && fail "B. a second run after the upgrade minted the agents' key again"
fi
d="$(mk)"
run "$d" >/dev/null
k1="$(envv "$d" GATEWAY_AGENT_KEY)"
[ "$(envv "$d" GATEWAY_KEYS_PER_AGENT)" = 1 ] || fail "B. a fresh box was not marked GATEWAY_KEYS_PER_AGENT=1, so its first re-run would mint its agents' key again"
run "$d" >/dev/null
[ "$(envv "$d" GATEWAY_AGENT_KEY)" = "$k1" ] || fail "B. a re-run of a fresh box minted its agents' key again"

# ---- C. AGENT_NAMES ----------------------------------------------------------------------------------
d="$(mk)"
out="$(run "$d" AGENT_NAMES=support-bot,recon)"
if [ "$(rc_of "$out")" != 0 ]; then
  fail "C. AGENT_NAMES=support-bot,recon was refused: $(grep '^die' <<<"$out")"
else
  judge "$d/map.seen" "C. two named agents" "{\"felyx\": [\"agent://local/genaryx/felyx\"], \"agents\": [\"agent://local/agents/operator\"], \"drills\": $(ids_json "$DRILLS_GW"), \"agent-support-bot\": [\"agent://local/agents/support-bot\"], \"agent-recon\": [\"agent://local/agents/recon\"]}"
  spec="$(sed -n 's/^spec=//p' <<<"$out")"
  for n in support-bot recon; do
    f="$d/agent-keys/$n"
    if [ ! -f "$f" ]; then fail "C. no key file agent-keys/$n for the named agent $n"; continue; fi
    [ "$(mode_of "$f")" = 600 ] || fail "C. agent-keys/$n is mode $(mode_of "$f"), not 600"
    s="$(cat "$f")"
    [[ "$s" =~ ^[A-Za-z0-9]{40}$ ]] || fail "C. agent-keys/$n does not hold a 40-character key"
    case ",$spec," in *",$s:agent-$n,"*) ;; *) fail "C. the gateway's keys do not carry agent-keys/$n as agent-$n" ;; esac
    grep -qF -- "$s" <<<"$(grep -v '^spec=' <<<"$out")" && fail "C. the key of $n appears in what the installer printed"
  done
  [ "$(mode_of "$d/agent-keys")" = 700 ] || fail "C. agent-keys/ is mode $(mode_of "$d/agent-keys"), not 700"
  [ "$(envv "$d" GATEWAY_AGENT_NAMES)" = "support-bot,recon" ] || fail "C. .env does not keep the names as GATEWAY_AGENT_NAMES"
  rk="$(cat "$d/agent-keys/recon" 2>/dev/null)"
  cp "$d/.env" "$scratch/envc"
  run "$d" >/dev/null
  cmp -s "$d/.env" "$scratch/envc" || fail "C. a re-run that names no agents changed .env"
  [ "$(cat "$d/agent-keys/recon" 2>/dev/null)" = "$rk" ] || fail "C. a re-run that names no agents changed recon's key"
  out="$(run "$d" AGENT_NAMES=recon)"
  [ -e "$d/agent-keys/support-bot" ] && fail "C. support-bot's key file stayed after AGENT_NAMES dropped it"
  grep -q 'agent-support-bot' <<<"$(sed -n 's/^spec=//p' <<<"$out")" && fail "C. support-bot's key stayed in the gateway's keys after AGENT_NAMES dropped it"
  [ "$(cat "$d/agent-keys/recon" 2>/dev/null)" = "$rk" ] || fail "C. dropping support-bot changed recon's key"
  out="$(run "$d" AGENT_NAMES=none)"
  [ -e "$d/agent-keys/recon" ] && fail "C. AGENT_NAMES=none left recon's key file"
  grep -q 'agent-recon' <<<"$(sed -n 's/^spec=//p' <<<"$out")" && fail "C. AGENT_NAMES=none left recon's key in the gateway's keys"
  grep -q '^GATEWAY_AGENT_NAMES=' "$d/.env" && fail "C. AGENT_NAMES=none left GATEWAY_AGENT_NAMES in .env"
fi
BAD='Bad_Name-zzzzzzzzzzzzzzzzzz'
for c in "upper:$BAD" "op:operator" "twice:recon,recon" "empty:recon,,x" "dot:a.b" "dash:-recon"; do
  d="$(mk)"
  cp "$d/.env" "$scratch/envr"
  out="$(run "$d" AGENT_NAMES="${c#*:}")"
  [ "$(rc_of "$out")" != 0 ] && grep -q '^die: .*AGENT_NAMES' <<<"$out" || fail "C. AGENT_NAMES=${c#*:} (${c%%:*}) was not refused naming AGENT_NAMES"
  cmp -s "$d/.env" "$scratch/envr" || fail "C. a refused AGENT_NAMES (${c%%:*}) still changed .env"
done
grep -qF "$BAD" <<<"$(run "$(mk)" AGENT_NAMES="$BAD")" && fail "C. a refused AGENT_NAMES was echoed"
d="$(mk)"
printf '%s:mine\n' "$(fx)" >"$scratch/keys.txt"
printf '{"units":[{"id":"u"}],"keys":[{"key_id":"mine","unit":"u","agents":["agent://x/a"]}]}\n' >"$scratch/map.json"
out="$(run "$d" AGENT_NAMES=recon CLIENT_KEYS_FILE="$scratch/keys.txt" IDENTITY_MAP_FILE="$scratch/map.json")"
[ "$(rc_of "$out")" != 0 ] && grep -q '^die: .*AGENT_NAMES' <<<"$out" || fail "C. AGENT_NAMES on a box given its own keys file was not refused (the installer mints no key there)"
for c in "agent-recon:1" "agent-recon:0:agent-recon" "agents:1" "felyx:0"; do
  IFS=: read -r id want named <<<"$c"
  got="$(env -i PATH="$PATH" TOK="$TOK" bash -c 'eval "$TOK"; STATIC_KEY_IDS_LIST=" $2 "; static_keep_ok "$1" && echo 0 || echo 1' _ "$id" "${named:-}" 2>/dev/null)"
  [ "$got" = "$want" ] || fail "C. static_keep_ok $id with STATIC_KEY_IDS '${named:-}' answered ${got:-nothing}, not $want: a named agent's key stays off the static list unless STATIC_KEY_IDS names it"
done

# ---- C, continued. Refusals the first review found missing, and what the closing report says ------------
# Each refused before .env is touched, never echoing the value.
for c in "none-in-list:none,a" "newline:$(printf 'a\nb')" "sixty-five:$(printf 'n%d,' $(seq 1 65) | sed 's/,$//')"; do
  d="$(mk)"
  cp "$d/.env" "$scratch/envr"
  out="$(run "$d" AGENT_NAMES="${c#*:}")"
  [ "$(rc_of "$out")" != 0 ] && grep -q '^die: .*AGENT_NAMES' <<<"$out" || fail "C. AGENT_NAMES (${c%%:*}) was not refused naming AGENT_NAMES"
  cmp -s "$d/.env" "$scratch/envr" || fail "C. a refused AGENT_NAMES (${c%%:*}) still changed .env"
done
d="$(mk)"
printf "GATEWAY_AGENT_NAMES='Bad_Name'\n" >>"$d/.env"
out="$(run "$d")"
[ "$(rc_of "$out")" != 0 ] && grep -q '^die: .*GATEWAY_AGENT_NAMES in .env' <<<"$out" || fail "C. a GATEWAY_AGENT_NAMES kept in .env that is not a list of agent names was taken"
d="$(mk)"
sec="$(fx)"
printf "GATEWAY_KEYS_PER_AGENT='1'\nGATEWAY_AGENT_NAMES='a,b'\nGATEWAY_AGENT_KEYS='%s:agent-a,%s:agent-b'\n" "$sec" "$sec" >>"$d/.env"
out="$(run "$d")"
[ "$(rc_of "$out")" != 0 ] && grep -q 'hold the same secret' <<<"$out" || fail "C. one secret held by two named agents was taken, so one of them could speak as the other"
d="$(mk)"
printf "GATEWAY_KEYS_PER_AGENT='1'\nGATEWAY_AGENT_KEY='%s'\nGATEWAY_AGENT_NAMES='a'\nGATEWAY_AGENT_KEYS='%s:agent-a'\n" "$sec" "$sec" >>"$d/.env"
out="$(run "$d")"
[ "$(rc_of "$out")" != 0 ] && grep -q 'hold the same secret' <<<"$out" || fail "C. a named agent's secret equal to the operator agent's was taken"
d="$(mk)"
mkdir -p "$scratch/elsewhere"
ln -s "$scratch/elsewhere" "$d/agent-keys"
out="$(run "$d" AGENT_NAMES=recon)"
[ "$(rc_of "$out")" != 0 ] && grep -q 'is a link' <<<"$out" || fail "C. agent-keys as a link was followed: the named agents' keys would be written, and others removed, where the link points"
[ -z "$(ls -A "$scratch/elsewhere")" ] || fail "C. a key was written through the agent-keys link"
d="$(mk)"
mkdir -p "$d/agent-keys/recon"
out="$(run "$d" AGENT_NAMES=recon)"
[ "$(rc_of "$out")" != 0 ] && grep -q 'is a directory' <<<"$out" || fail "C. agent-keys/recon as a directory was taken, so the run ended well with the key inside it"
d="$(mk)"
out="$(run "$d" RECORD_TRUST_DOMAIN=ungranted.invalid)"
[ "$(rc_of "$out")" != 0 ] && grep -q 'ungranted.invalid' <<<"$out" || fail "C. RECORD_TRUST_DOMAIN=ungranted.invalid was taken, though the broker drill that must be refused lives there"

# The closing report says which of a box's static keys are admitted (agent tokens admit one only by name).
d="$(mk)"
out="$(run "$d" AGENT_NAMES=recon GATE_TOKENS=1 GATE_NOTE=1)"
grep -q 'agent-keys/recon.*not admitted' <<<"$out" || fail "C. with agent tokens on the closing report does not say that a named agent's key is not admitted until STATIC_KEY_IDS names it"
grep -q 'MCP broker has keys of its own' <<<"$out" || fail "C. with agent tokens on the closing report does not say that a named agent's key does not open the MCP broker"
d="$(mk)"
out="$(run "$d" AGENT_NAMES=recon GATE_TOKENS=1 GATE_NOTE=1 GATE_STATIC=agent-recon)"
grep -q 'agent-keys/recon.*admitted: STATIC_KEY_IDS names it' <<<"$out" || fail "C. the closing report does not say that a named agent's key is admitted when STATIC_KEY_IDS names it"
d="$(mk)"
out="$(run "$d" AGENT_NAMES=recon GATE_NOTE=1)"
grep -q 'not admitted' <<<"$out" && fail "C. with agent tokens off the closing report talks of keys not being admitted"

# status reads the named agents' key files (self-contained: status runs before the rest of install.sh is read).
ANK="$(awk '/^agent_named_keys_ok\(\) \{/,/^\}$/' install.sh)"
grep -qE '^[[:space:]]*check "[^"]*" "agent_named_keys_ok"$' <<<"$(sed -n '/^stack_checks() {$/,/^# ---- status: /p' install.sh)" \
  || fail "C. stack_checks never runs agent_named_keys_ok, so status checks nothing of the named agents' key files"
if [ -z "$ANK" ]; then
  fail "C. install.sh defines no agent_named_keys_ok, so status checks nothing of the named agents' key files"
else
  mkdir -p "$scratch/statbin"
  printf '#!/bin/sh\npython3 -c %s "$3"\n' "'import os,sys; print(format(os.stat(sys.argv[1]).st_mode & 0o777, \"o\"))'" >"$scratch/statbin/stat"
  chmod +x "$scratch/statbin/stat"
  ank() { # NAME EXPECT(0|1) [setup]
    local b="$scratch/ank-$1" k; k="$(fx)"
    mkdir -p "$b/agent-keys"; printf '%s\n' "$k" >"$b/agent-keys/recon"; chmod 600 "$b/agent-keys/recon"
    [ -z "${3:-}" ] || (cd "$b" && eval "$3")
    env -i PATH="$scratch/statbin:$PATH" STACK_DIR="$b" GATEWAY_AGENT_NAMES=recon GATEWAY_AGENT_KEYS="$k:agent-recon" ANK="$ANK" bash -c 'eval "$ANK"; agent_named_keys_ok'
    [ "$?" = "$2" ] || fail "C. agent_named_keys_ok on '$1' answered $?, not $2"
  }
  ank good 0
  ank readable 1 'chmod 644 agent-keys/recon'
  ank other 1 'printf "x\n" >agent-keys/recon'
  ank missing 1 'rm agent-keys/recon'
fi

# The docs give the drills' broker entry exactly as the installer writes it.
RM="$(grep -F '"key_id": "drills-broker"' docs/what-comes-up.md)"
[ -n "$RM" ] || fail "C. docs/what-comes-up.md has no keys[] entry for drills-broker, which an operator with their own map has to write"
for id in $DRILLS_MCP; do
  grep -qF "\"$id\"" <<<"$RM" || fail "C. README's drills-broker entry (docs/what-comes-up.md) does not name $id, so a drill the installer lets through is refused identity_mismatch at the broker on an operator's map"
done
grep -qF 'mockryx.local/*"' <<<"$RM" && fail "C. README's drills-broker entry is a pattern, which the next tokenfuse refuses unless it is shared, and which lets the key speak as any agent of the drills' domain"

# ---- D. the next gateway refuses a key that speaks for many: the run stops and says what to do ------
STUB_LOG='tokenfuse: TOKENFUSE_IDENTITY_MAP: invalid identity map: keys[].key_id "agents" names every agent under "agent://x/agents/", so whoever holds the key can speak as any of those agents and spend under its identity and budget; bind it to exactly one literal agent id (one key per agent), or add "shared": true to the entry if one key for many agents is intended (invariant 159)'
d="$(mk)"
printf '%s:agents\n' "$(fx)" >"$scratch/k2.txt"
printf '{"units":[{"id":"u"}],"keys":[{"key_id":"agents","unit":"u","agents":["agent://x/agents/*"]}]}\n' >"$scratch/m2.json"
# A stub docker on PATH, not a shell function (shell-lint refuses a function named after a real command).
mkdir -p "$scratch/stubbin"
printf '#!/bin/sh\ncase "$1" in run) echo stub ;; logs) printf "%%s\\n" "$STUB_LOG" ;; inspect) echo exited ;; *) : ;; esac\n' >"$scratch/stubbin/docker"
chmod +x "$scratch/stubbin/docker"
out="$(env -i PATH="$scratch/stubbin:$PATH" HOME="$d" STACK_DIR="$d" IDB="$IDB" STUB_LOG="$STUB_LOG" CLIENT_KEYS_FILE="$scratch/k2.txt" IDENTITY_MAP_FILE="$scratch/m2.json" bash -c '
  set -euo pipefail
  note() { :; }; die() { printf "die: %s\n" "$*"; exit 1; }
  eval "$IDB"
  identity_door main
  identity_resolve
  identity_check stand-in/tokenfuse:next
  echo PASSED' 2>&1)"
grep -q '^PASSED' <<<"$out" && fail "D. a map the next gateway refuses (a key for every agent under a prefix) passed the installer's check"
grep -q '^die: .*Nothing was changed' <<<"$out" || fail "D. the refusal of a key that speaks for many did not say nothing was changed: $(grep '^die' <<<"$out")"
grep -q 'its own key' <<<"$out" && grep -q '"shared": true' <<<"$out" \
  || fail "D. the refusal did not tell the operator to give each agent its own key, or to say \"shared\": true where one process speaks for many"

# ---- E. wiring ----------------------------------------------------------------------------------------
BROKER="$(awk '/^  tokenfuse-mcp-broker:$/{s=1;print;next} s&&/^  [^ ]/{exit} s' compose.yaml)"
[ -n "$BROKER" ] || fail "E. compose.yaml has no tokenfuse-mcp-broker service, so this measured NOTHING about the broker's map"
grep -qE '^      TOKENFUSE_IDENTITY_MAP: \$\{GATEWAY_IDENTITY_MAP:-\}$' <<<"$BROKER" \
  || fail "E. the MCP broker is not handed the gateway's identity map (TOKENFUSE_IDENTITY_MAP: \${GATEWAY_IDENTITY_MAP:-}), so a static key at the broker can name any agent"
grep -qE '^      - \./identity:/etc/tokenfuse/identity:ro$' <<<"$BROKER" \
  || fail "E. the MCP broker does not mount ./identity read only at /etc/tokenfuse/identity, where the map it is told about lives"
RESTART="$(sed -n '/^if \[ "\$IDENTITY_MAP_CHANGED" = 1 \]; then$/,/^fi$/p' install.sh)"
{ grep -q 'com.docker.compose.service=tokenfuse-mcp-broker' <<<"$RESTART" && grep -q 'docker restart "\$BROKER_CID"' <<<"$RESTART"; } \
  || fail "E. install.sh does not restart the MCP broker when it installs a new identity map, so the broker keeps the old bindings until something else restarts it"
live="$(grep -v '^[[:space:]]*#' install.sh)"
if grep -qE '(bound|bind|agents)[^"]*agent://\$td/agents/\*' <<<"$live"; then
  fail "E. install.sh tells an operator to bind a key to agent://<td>/agents/*, a key the next tokenfuse refuses: $(grep -nE '(bound|bind|agents)[^"]*agent://\$td/agents/\*' <<<"$live" | head -1 | cut -c1-160)"
fi
l_chk="$(grep -n '^identity_check "\$IDENTITY_IMAGE"$' install.sh | cut -d: -f1)"
l_warn="$(grep -n '^identity_many_warn ' install.sh | head -1 | cut -d: -f1)"
l_app="$(grep -n '^identity_apply$' install.sh | cut -d: -f1)"
if [ -z "$l_warn" ]; then fail "E. install.sh never calls identity_many_warn, so an operator's map the next tokenfuse refuses goes unmentioned"
elif [ -z "$l_chk" ] || [ -z "$l_app" ] || [ "$l_warn" -lt "$l_chk" ] || [ "$l_warn" -gt "$l_app" ]; then
  fail "E. identity_many_warn does not run between the gateway image's read of the map and identity_apply"
fi

# ---- F. with Docker: the pinned images -----------------------------------------------------------------
if ! docker info >/dev/null 2>&1; then
  fail "F. no Docker here, so the pinned gateway never read a minted map and the drills' lists were never compared with mockryx's scenarios: this gate measured NOTHING of that (CI runs it)"
else
  img_of() { awk -v s="  $1:" '$0==s{f=1;next} f&&/^  [^ ]/{exit} f&&/^    image: /{print;exit}' compose.yaml | sed -E 's/.*:-([^}]*)\}.*/\1/'; }
  GW_IMG="$(img_of tokenfuse-gateway)"; MX_IMG="$(img_of mockryx-drill)"; CON_IMG="$(img_of console)"
  [ -n "$GW_IMG" ] && [ -n "$MX_IMG" ] && [ -n "$CON_IMG" ] || fail "F. compose.yaml names no gateway, mockryx or console image, so this measured NOTHING with them"
  # The pinned gateway reads a minted map with every kind of entry.
  d="$(mk tokens)"
  out="$(env -i PATH="$PATH" HOME="$HOME" ${DOCKER_HOST:+DOCKER_HOST="$DOCKER_HOST"} STACK_DIR="$d" GEN="$GEN" IDB="$IDB" MINT="$MINT" TOK="$TOK" DRL="$DRL" IMG="$GW_IMG" PEER_SPEC="$PEER_SPEC" AGENT_NAMES=recon bash -c '
    set -euo pipefail
    note() { :; }; die() { printf "die: %s\n" "$*"; exit 1; }
    eval "$GEN"; eval "$IDB"; eval "$MINT"; eval "$TOK"; eval "$DRL"
    identity_door main; identity_resolve; mint_resolve
    AGENT_TOKENS_ON=1; COSTCREW_CEILING_SET=5; VX_PEER_SPEC="$PEER_SPEC"; VX_PEER_BUDGET=25
    STATIC_KEY_IDS_LIST=""; EXISTING_GATEWAY_IDS=""; EXISTING_MCP_IDS=""
    mint_prepare
    identity_check "$IMG"
    echo "count=$IDENTITY_KEYS_COUNT map=$IDENTITY_MAP_ON"' 2>&1)"
  grep -q '^count=[0-9]* map=1$' <<<"$out" || fail "F. the pinned gateway ($GW_IMG) did not take the minted map with every kind of entry: $(grep -E '^die|tokenfuse:' <<<"$out" | head -3)"
  # The drills' lists against the pinned mockryx image's scenarios and the box's own copy.
  cid="$(docker create "$MX_IMG" 2>/dev/null)"
  if [ -z "$cid" ] || ! docker cp "$cid:/scenarios" "$scratch/mx" >/dev/null 2>&1; then
    fail "F. could not read /scenarios out of $MX_IMG, so the drills' lists were compared with NOTHING"
  else
    cp drill-scenarios/*.yaml "$scratch/mx/mcp/" 2>/dev/null
    ids() { find "$@" -name '*.yaml' -exec sed -n 's/^[[:space:]]*agent_id:[[:space:]]*//p' {} + | tr -d "\"'" | sort -u | tr '\n' ' '; }
    want_gw="$(find "$scratch/mx" -name '*.yaml' -not -path '*/mcp/*' -exec sed -n 's/^[[:space:]]*agent_id:[[:space:]]*//p' {} + | tr -d "\"'" | sort -u | tr '\n' ' ')"
    want_mcp="$(ids "$scratch/mx/mcp")"
    [ -n "$want_gw" ] && [ -n "$want_mcp" ] || fail "F. the scenarios in $MX_IMG carry no agent_id, so the drills' lists were compared with NOTHING"
    [ "$(tr ' ' '\n' <<<"$DRILLS_GW" | grep . | sort -u | tr '\n' ' ')" = "$want_gw" ] \
      || fail "F. MINT_DRILL_AGENTS is not the agent ids mockryx's gateway drills speak as (${want_gw% }): a drill named nowhere is refused 403, a stale id is a key for an agent nobody runs"
    [ "$(tr ' ' '\n' <<<"$DRILLS_MCP" | grep . | sort -u | tr '\n' ' ')" = "$want_mcp" ] \
      || fail "F. MINT_DRILLS_BROKER_AGENTS is not the agent ids the broker drills speak as (${want_mcp% })"
  fi
  [ -z "$cid" ] || docker rm -f "$cid" >/dev/null 2>&1
  # The forward check over an operator's map: a prefix key is named, a shared one is not.
  printf '{"units":[{"id":"u"}],"keys":[{"key_id":"ops","unit":"u","agents":["agent://x/ops/*"]},{"key_id":"relay","unit":"u","shared":true,"agents":["agent://x/a","agent://x/b"]},{"key_id":"one","unit":"u","agents":["agent://x/one"]}]}\n' >"$scratch/fw.json"
  out="$(env -i PATH="$PATH" HOME="$HOME" ${DOCKER_HOST:+DOCKER_HOST="$DOCKER_HOST"} IDB="$IDB" IMG="$CON_IMG" MAP="$scratch/fw.json" bash -c '
    note() { printf "note: %s\n" "$*"; }; die() { printf "die: %s\n" "$*"; exit 1; }
    eval "$IDB"; identity_many_warn "$IMG" "the gateway" "$MAP"; echo "rc=$?"' 2>&1)"
  # The ids it names, read from its own words ("key id(s) <ids> can each speak"), not from the rest of the
  # sentence, whose advice says "one" and "shared" in prose.
  named="$(sed -n 's/^note: .*key id(s) \(.*\) can each speak as more than one agent.*/\1/p' <<<"$out")"
  [ "$named" = ops ] || fail "F. the forward check named '${named}', not exactly the key ops (bound to a prefix with no shared), so it missed that key or named a shared or a one-agent one: $(head -2 <<<"$out")"
  grep -q '^rc=0$' <<<"$out" || fail "F. the forward check stopped the run; such a map runs on an older image of the operator's own, so it only warns"
fi

if [ "$problems" -eq 0 ]; then
  echo "OK: every key the installer mints names one agent, or says shared and names exactly the agents of its one process; the upgrade mints the agents' key again once; AGENT_NAMES gives each agent its own key; the next gateway's refusal stops the run"
else
  printf 'a-key-speaks-for-one-agent: %d problem(s)\n' "$problems"
  exit 1
fi
