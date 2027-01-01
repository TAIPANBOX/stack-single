#!/usr/bin/env bash
#
# Enforces CLAUDE.md invariant 90: the Bedrock door is the OpenAI door forwarding to
# Amazon Bedrock's OpenAI-compatible route, opt-in, with a key and a trace of its own.
#
# WHAT THIS IS ABOUT
#
# Bedrock serves the OpenAI chat-completions wire at
# https://bedrock-runtime.<region>.amazonaws.com/openai/v1/chat/completions, with a
# Bedrock API key as the bearer. The OpenAI door (invariant 32) already speaks that wire
# to any upstream, so `BEDROCK_DOOR=1 ./install.sh` is a mode of that door, not a third
# gateway: the installer names the upstream from the region, the door reads the Bedrock
# key from a directory of its own, and it writes its trace into a directory of its own,
# so the FinOps console sees Bedrock spend as Bedrock spend. @decided 2026-12-09
# (paraphrased): a Bedrock door in eu-central-1, its key from the launcher's existing
# secrets mechanism, off by default, its spend in a `gateway-bedrock` FOCUS folder.
#
# WHAT THIS CHECKS
#
#   A. RESOLVED. `docker compose config` with the door's profile: with no provider line
#      the door keeps `traces/gateway-openai` and mounts `./upstream/openai` at
#      /run/upstream read only; with OPENAI_DOOR_PROVIDER=bedrock it writes
#      `traces/gateway-bedrock` and mounts `./upstream/bedrock` there instead, so a
#      Bedrock key is never in the door while it forwards to OpenAI, nor an OpenAI key
#      while it forwards to Bedrock; no other service mounts `./upstream/bedrock`.
#      init-volumes makes `traces/gateway-bedrock` for the door's uid, and verdryx-slo
#      reads it beside the other two doors.
#   B. THE INSTALLER, `# bedrock-door: begin` .. `end` lifted out with the upstream-key
#      and openai-door blocks it uses, run in a scratch STACK_DIR: nothing set changes
#      nothing; BEDROCK_DOOR=1 with a key file turns the door on toward the region's
#      route (eu-central-1 unless BEDROCK_REGION names another) and writes the key to
#      `upstream/bedrock/key` alone; a re-run keeps it; every malformed region, a missing
#      or unusable key file, an OPENAI_DOOR_UPSTREAM, OPENAI_DOOR=0 or OPENAI_KEY_FILE
#      beside it, a Bedrock setting with the mode off, a Bedrock host named as an OpenAI
#      upstream, and a bad saved provider are refused, and no refusal prints what it was
#      given; BEDROCK_DOOR=0 turns the door off and forgets the Bedrock route, so a later
#      OPENAI_DOOR=1 cannot hand an OpenAI key to AWS.
#   C. ORDER, in install.sh: bedrock_resolve before door_resolve and before the first
#      package install; bedrock_apply after door_apply and before upstream_apply.
#
# The FOCUS folder and the console's reading of it are judged by
# scripts/costcrew-reads-the-gateway-spend.sh. Refuses to report OK when there is no
# block, no door service or no Docker to resolve compose.yaml.
#
# Scenarios: features/the-bedrock-door.feature. Teeth: scripts/gates-have-teeth.sh,
# cases named "bedrock-door".
set -euo pipefail
cd "$(dirname "$0")/.."

problems=0
fail() { echo "FAIL bedrock-door: $*"; problems=$((problems + 1)); }

if ! command -v docker >/dev/null 2>&1; then
  echo "bedrock-door: docker is needed to resolve compose.yaml; measured nothing" >&2
  exit 2
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/bedrock-door.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# ---- A. resolved configuration -------------------------------------------------------
python3 - "$work" <<'PY' || problems=$((problems + 1))
import json, os, re, subprocess, sys

work = sys.argv[1]
root = os.getcwd()
bad = []
text = open("compose.yaml").read()
required = sorted(set(re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*):\?", text)))
clean = {k: v for k, v in os.environ.items() if not k.startswith("COMPOSE_")}

def resolve(extra):
    env = os.path.join(work, "a.env")
    with open(env, "w") as f:
        for n in required:
            f.write("%s=placeholder\n" % n)
        f.write(extra)
    r = subprocess.run(["docker", "compose", "--project-directory", root, "--env-file", env,
                        "-f", os.path.join(root, "compose.yaml"), "--profile", "*",
                        "config", "--format", "json"],
                       capture_output=True, text=True, env=clean, cwd=root)
    if r.returncode != 0:
        print("FAIL bedrock-door: docker compose config failed: %s" % ((r.stderr.strip().splitlines() or ["?"])[-1]))
        sys.exit(1)
    return json.loads(r.stdout)["services"]

door = "tokenfuse-gateway-openai"
for label, extra, provider in (("no provider line", "", "openai"),
                               ("OPENAI_DOOR_PROVIDER=openai", "OPENAI_DOOR_PROVIDER=openai\n", "openai"),
                               ("OPENAI_DOOR_PROVIDER=bedrock", "OPENAI_DOOR_PROVIDER=bedrock\n", "bedrock")):
    s = resolve(extra)
    if door not in s:
        print("FAIL bedrock-door: no %s service in the resolved configuration; measured nothing" % door)
        sys.exit(1)
    d = s[door]
    data = (d.get("environment") or {}).get("TOKENFUSE_DATA_DIR")
    if data != "/var/lib/stack/traces/gateway-%s" % provider:
        bad.append("with %s the door writes its trace to %r, not traces/gateway-%s" % (label, data, provider))
    keys = [v for v in d.get("volumes", []) if isinstance(v, dict) and v.get("target") == "/run/upstream"]
    if len(keys) != 1:
        bad.append("with %s the door mounts %d directories at /run/upstream, not one" % (label, len(keys)))
    else:
        k = keys[0]
        if not str(k.get("source", "")).endswith("/upstream/" + provider) or k.get("read_only") is not True:
            bad.append("with %s the door mounts %s at /run/upstream (read_only %s), not ./upstream/%s read only"
                       % (label, k.get("source"), k.get("read_only"), provider))
    for name, svc in s.items():
        if name == door:
            continue
        for v in svc.get("volumes", []):
            if isinstance(v, dict) and str(v.get("source", "")).endswith("/upstream/bedrock"):
                bad.append("with %s %s mounts ./upstream/bedrock, which only the door may hold" % (label, name))

s = resolve("")
init = " ".join(s.get("init-volumes", {}).get("command") or [])
if not re.search(r"mkdir -p [^\n;]*/vol/traces/gateway-bedrock", init):
    bad.append("init-volumes does not make /vol/traces/gateway-bedrock, so the door writes no trace there on a fresh box")
if not re.search(r"own 20011:10001 /vol/traces/gateway-bedrock", init):
    bad.append("init-volumes does not give /vol/traces/gateway-bedrock to the door's uid 20011")
slo = " ".join(s.get("verdryx-slo", {}).get("command") or [])
m = re.search(r"for door in ([^;]*);", slo)
if not m or "gateway-bedrock" not in m.group(1).split():
    bad.append("verdryx-slo does not read traces/gateway-bedrock, so a Bedrock agent's spent budget holds nobody")

for b in bad:
    print("FAIL bedrock-door: A. " + b)
sys.exit(1 if bad else 0)
PY

# ---- B. the installer block, run -----------------------------------------------------
UP="$(sed -n '/^# upstream-key: begin$/,/^# upstream-key: end$/p' install.sh)"
[ -z "$UP" ] || UP="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$UP"
DOOR="$(sed -n '/^# openai-door: begin$/,/^# openai-door: end$/p' install.sh)"
[ -z "$DOOR" ] || DOOR="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$DOOR"
BLOCK="$(sed -n '/^# bedrock-door: begin$/,/^# bedrock-door: end$/p' install.sh)"
[ -z "$BLOCK" ] || BLOCK="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$BLOCK"
if [ -z "$BLOCK" ] || [ -z "$UP" ] || [ -z "$DOOR" ]; then
  echo "FAIL bedrock-door: install.sh has no '# bedrock-door:' block (or no upstream-key or openai-door block) to run; measured nothing"
  exit 1
fi
{
  cat <<'STUB'
set -euo pipefail
note() { printf 'NOTE %s\n' "$*"; }
die()  { printf 'DIE %s\n' "$*" >&2; exit 1; }
identity_env_get() { local v; [ -f "$STACK_DIR/.env" ] || return 0; v="$(sed -n "/^$1=/{s///p;q;}" "$STACK_DIR/.env")"; v="${v#\'}"; v="${v%\'}"; printf '%s' "$v"; }
identity_env_set() { local t; t="$(mktemp)"; { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$t"; printf "%s='%s'\n" "$1" "$2" >>"$t"; cat "$t" >"$STACK_DIR/.env"; rm -f "$t"; }
mint_env_forget() { local t; t="$(mktemp)"; { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$t"; cat "$t" >"$STACK_DIR/.env"; rm -f "$t"; }
chown() { printf '%s\n' "$*" >>"$STACK_DIR/.chowns"; }
STUB
  printf '%s\n' "$UP" "$DOOR" "$BLOCK"
} >"$work/lib.sh"

GOODKEY="$work/bedrock.key"
printf 'fixture-bedrock-key-not-real-0123' >"$GOODKEY"
SPACEKEY="$work/space.key"
printf 'secret with spaces' >"$SPACEKEY"

# box NAME [ENVLINES]: a fresh scratch STACK_DIR with an .env holding ENVLINES.
box() { rm -rf "${work:?}/$1"; mkdir -p "$work/$1"; printf '%s' "${2:-}" >"$work/$1/.env"; }

# run NAME VAR=VAL...: resolve, then apply the door, the Bedrock mode and the keys, as
# install.sh does, in box NAME. Output in $work/NAME.out, status in $rc.
run() {
  local b="$1"; shift
  set +e
  env -i PATH="$PATH" HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" STACK_DIR="$work/$b" "$@" bash -c '
    . "$1"
    bedrock_resolve
    door_resolve
    upstream_resolve
    door_apply
    bedrock_apply
    upstream_apply
    printf "BEDROCK_ON=%s DOOR_ON=%s DOOR_UPSTREAM=%s PROVIDER=%s\n" "$BEDROCK_ON" "$DOOR_ON" "$DOOR_UPSTREAM" "$DOOR_PROVIDER"
  ' _ "$work/lib.sh" >"$work/$b.out" 2>&1
  rc=$?
  set -e
}
envline() { sed -n "/^$2=/{s///p;q;}" "$work/$1/.env"; }
said() { cat "$work/$1.out"; }

DOOR_FILES="OPENAI_DOOR_CLIENT_KEYS='aaaaaaaaaaaaaaaaaaaaaaaaaaaa:door'
OPENAI_DOOR_IDENTITY_MAP='/etc/tokenfuse/identity/identity.json'
"
EU='https://bedrock-runtime.eu-central-1.amazonaws.com/openai/v1/chat/completions'

# 1. nothing set: nothing changes.
box plain "$DOOR_FILES"
run plain
[ "$rc" = 0 ] || fail "B1. a run with nothing set stopped: $(said plain | tail -1)"
grep -q "PROVIDER=openai" "$work/plain.out" || fail "B1. a run with nothing set did not leave the door's provider at openai"
[ -z "$(envline plain OPENAI_DOOR_PROVIDER)$(envline plain BEDROCK_REGION)$(envline plain OPENAI_DOOR)" ] \
  || fail "B1. a run with nothing set wrote a Bedrock or door line into .env"

# 2. BEDROCK_DOOR=1 with a key file: on, toward eu-central-1, key in upstream/bedrock only.
box on "$DOOR_FILES"
run on BEDROCK_DOOR=1 BEDROCK_KEY_FILE="$GOODKEY"
if [ "$rc" != 0 ]; then
  fail "B2. BEDROCK_DOOR=1 with a key file stopped: $(said on | tail -1)"
else
  [ "$(envline on OPENAI_DOOR)" = "'1'" ] || fail "B2. BEDROCK_DOOR=1 did not turn the OpenAI door on (.env OPENAI_DOOR=$(envline on OPENAI_DOOR))"
  [ "$(envline on OPENAI_DOOR_UPSTREAM)" = "'$EU'" ] || fail "B2. BEDROCK_DOOR=1 left the door's upstream at $(envline on OPENAI_DOOR_UPSTREAM), not Bedrock's eu-central-1 route"
  [ "$(envline on OPENAI_DOOR_PROVIDER)" = "'bedrock'" ] || fail "B2. BEDROCK_DOOR=1 did not write OPENAI_DOOR_PROVIDER='bedrock', so compose keeps the OpenAI key and trace directories"
  [ "$(envline on BEDROCK_REGION)" = "'eu-central-1'" ] || fail "B2. BEDROCK_DOOR=1 did not record the region eu-central-1"
  [ "$(cat "$work/on/upstream/bedrock/key" 2>/dev/null)" = "$(cat "$GOODKEY")" ] || fail "B2. the Bedrock key is not in upstream/bedrock/key"
  [ ! -e "$work/on/upstream/openai/key" ] || fail "B2. the Bedrock key was written to upstream/openai/key, the OpenAI provider's directory"
  [ "$(envline on OPENAI_DOOR_UPSTREAM_KEY_FILE)" = "'/run/upstream/key'" ] || fail "B2. the door is not told to read its key file"
  grep -q "20011:10001 $work/on/upstream/bedrock/" "$work/on/.chowns" 2>/dev/null || fail "B2. the Bedrock key was not given to the door's uid 20011"
  ! grep -qF "$(cat "$GOODKEY")" "$work/on.out" || fail "B2. the run printed the Bedrock key"
fi

# 3. a re-run with nothing set keeps it.
cp "$work/on/.env" "$work/on.env.before"
run on
[ "$rc" = 0 ] || fail "B3. a re-run of a Bedrock box with nothing set stopped: $(said on | tail -1)"
grep -q "BEDROCK_ON=1 DOOR_ON=1 DOOR_UPSTREAM=$EU PROVIDER=bedrock" "$work/on.out" || fail "B3. a re-run with nothing set did not keep the Bedrock door: $(tail -1 "$work/on.out")"
cmp -s "$work/on/.env" "$work/on.env.before" || fail "B3. a re-run with nothing set changed .env"

# 4. another region.
box us "$DOOR_FILES"
run us BEDROCK_DOOR=1 BEDROCK_KEY_FILE="$GOODKEY" BEDROCK_REGION=us-east-1
[ "$(envline us OPENAI_DOOR_UPSTREAM)" = "'https://bedrock-runtime.us-east-1.amazonaws.com/openai/v1/chat/completions'" ] \
  || fail "B4. BEDROCK_REGION=us-east-1 left the upstream at $(envline us OPENAI_DOOR_UPSTREAM)"

# 5. refusals, each with .env untouched and nothing it was given echoed.
refuse() { # LABEL ECHO-NEEDLE VAR=VAL...
  local label="$1" needle="$2"; shift 2
  box ref "$DOOR_FILES"
  cp "$work/ref/.env" "$work/ref.env.before"
  run ref "$@"
  if [ "$rc" = 0 ]; then
    fail "B5. $label was accepted"
    return
  fi
  grep -q '^DIE ' "$work/ref.out" || fail "B5. $label stopped without saying why: $(said ref | tail -1)"
  cmp -s "$work/ref/.env" "$work/ref.env.before" || fail "B5. $label changed .env before refusing"
  [ ! -e "$work/ref/upstream/bedrock/key" ] || fail "B5. $label wrote a key before refusing"
  if [ -n "$needle" ] && grep -qF -- "$needle" "$work/ref.out"; then
    fail "B5. $label printed what it was given"
  fi
}
for r in 'eu-central-1;rm -rf /' 'EU-CENTRAL-1' 'eu central 1' '../../etc' 'eu-central-1.evil.example' 'eu-central-123'; do
  refuse "BEDROCK_REGION='$r'" "$r" BEDROCK_DOOR=1 BEDROCK_KEY_FILE="$GOODKEY" BEDROCK_REGION="$r"
done
refuse "BEDROCK_DOOR=1 with no key file and none kept" "" BEDROCK_DOOR=1
refuse "BEDROCK_KEY_FILE naming no file" "" BEDROCK_DOOR=1 BEDROCK_KEY_FILE="$work/nothing-here"
refuse "BEDROCK_KEY_FILE holding spaces" "secret with spaces" BEDROCK_DOOR=1 BEDROCK_KEY_FILE="$SPACEKEY"
refuse "BEDROCK_DOOR=1 with OPENAI_DOOR_UPSTREAM" "api.openai.example" BEDROCK_DOOR=1 BEDROCK_KEY_FILE="$GOODKEY" OPENAI_DOOR_UPSTREAM=https://api.openai.example/v1/chat/completions
refuse "BEDROCK_DOOR=1 with OPENAI_DOOR=0" "" BEDROCK_DOOR=1 BEDROCK_KEY_FILE="$GOODKEY" OPENAI_DOOR=0
refuse "BEDROCK_DOOR=1 with OPENAI_KEY_FILE" "" BEDROCK_DOOR=1 BEDROCK_KEY_FILE="$GOODKEY" OPENAI_KEY_FILE="$GOODKEY"
refuse "BEDROCK_DOOR=2" "" BEDROCK_DOOR=2
refuse "BEDROCK_KEY_FILE with the Bedrock door off" "" BEDROCK_KEY_FILE="$GOODKEY"
refuse "BEDROCK_REGION with the Bedrock door off" "" BEDROCK_REGION=eu-central-1
refuse "a Bedrock host named as an OpenAI upstream" "" OPENAI_DOOR=1 OPENAI_DOOR_UPSTREAM="$EU"
refuse "a Bedrock host in capitals named as an OpenAI upstream" "" OPENAI_DOOR=1 OPENAI_DOOR_UPSTREAM='https://BEDROCK-RUNTIME.eu-central-1.amazonaws.com/openai/v1/chat/completions'
refuse "a Bedrock FIPS host named as an OpenAI upstream" "" OPENAI_DOOR=1 OPENAI_DOOR_UPSTREAM='https://bedrock-runtime-fips.us-east-1.amazonaws.com/openai/v1/chat/completions'

# a saved provider that is neither openai nor bedrock.
box saved "${DOOR_FILES}OPENAI_DOOR_PROVIDER='../anthropic'
"
run saved
[ "$rc" != 0 ] || fail "B5. a .env OPENAI_DOOR_PROVIDER of '../anthropic' was accepted, and compose would mount ./upstream/../anthropic into the door"

# 6. BEDROCK_DOOR=0 on a Bedrock box: off, the Bedrock route forgotten, the key kept.
cp -R "$work/on" "$work/off"
run off BEDROCK_DOOR=0
if [ "$rc" != 0 ]; then
  fail "B6. BEDROCK_DOOR=0 on a Bedrock box stopped: $(said off | tail -1)"
else
  grep -q "BEDROCK_ON=0 DOOR_ON=0" "$work/off.out" || fail "B6. BEDROCK_DOOR=0 did not turn the door off: $(tail -1 "$work/off.out")"
  [ -z "$(envline off OPENAI_DOOR_PROVIDER)" ] || fail "B6. BEDROCK_DOOR=0 kept OPENAI_DOOR_PROVIDER"
  [ -z "$(envline off OPENAI_DOOR)" ] || fail "B6. BEDROCK_DOOR=0 kept OPENAI_DOOR on"
  case "$(envline off OPENAI_DOOR_UPSTREAM)" in
    *bedrock-runtime*) fail "B6. BEDROCK_DOOR=0 kept Bedrock's route as the door's upstream, so a later OPENAI_DOOR=1 would hand an OpenAI key to AWS" ;;
  esac
  [ -f "$work/off/upstream/bedrock/key" ] || fail "B6. BEDROCK_DOOR=0 deleted the Bedrock key; keys are never deleted by the installer"
fi
cp -R "$work/on" "$work/off2"
cp "$work/off2/.env" "$work/off2.env.before"
run off2 BEDROCK_DOOR=0 OPENAI_DOOR=1
[ "$rc" != 0 ] || fail "B6. BEDROCK_DOOR=0 OPENAI_DOOR=1 with no OPENAI_DOOR_UPSTREAM was accepted, leaving the door on Bedrock's route as an OpenAI door"
cmp -s "$work/off2/.env" "$work/off2.env.before" || fail "B6. BEDROCK_DOOR=0 OPENAI_DOOR=1 changed .env before refusing"

cp -R "$work/on" "$work/off3"
run off3 OPENAI_DOOR=0
[ "$rc" != 0 ] || fail "B6. OPENAI_DOOR=0 on a Bedrock box was accepted while the door stayed on Bedrock"
grep -q 'BEDROCK_DOOR=0' "$work/off3.out" || fail "B6. OPENAI_DOOR=0 on a Bedrock box was refused without naming BEDROCK_DOOR=0, the way off: $(said off3 | tail -1)"

# 7. an OpenAI door with a Bedrock key on the box reads no key file it was not given.
cp -R "$work/on" "$work/back"
run back BEDROCK_DOOR=0 OPENAI_DOOR=1 OPENAI_DOOR_UPSTREAM=https://api.openai.example/v1/chat/completions
if [ "$rc" != 0 ]; then
  fail "B7. moving a Bedrock box back to an OpenAI upstream stopped: $(said back | tail -1)"
else
  [ -z "$(envline back OPENAI_DOOR_UPSTREAM_KEY_FILE)" ] || fail "B7. an OpenAI door with only a Bedrock key on the box is told to read a key file"
fi

# ---- C. order in install.sh ----------------------------------------------------------
line() { grep -n -m1 -E "$1" install.sh | cut -d: -f1; }
res="$(line '^bedrock_resolve$')"; dres="$(line '^door_resolve$')"; apt="$(line 'apt-get (update|install)')"
app="$(line '^bedrock_apply$')"; dapp="$(line '^door_apply$')"; uapp="$(line '^upstream_apply$')"
if [ -z "$res" ] || [ -z "$app" ]; then
  fail "C. install.sh does not call bedrock_resolve and bedrock_apply"
else
  [ "$res" -lt "$dres" ] || fail "C. bedrock_resolve (line $res) runs after door_resolve (line $dres), which then reads no Bedrock upstream"
  [ "$res" -lt "$apt" ] || fail "C. bedrock_resolve (line $res) runs after the first package install (line $apt)"
  [ "$app" -gt "$dapp" ] || fail "C. bedrock_apply (line $app) runs before door_apply (line $dapp)"
  [ "$app" -lt "$uapp" ] || fail "C. bedrock_apply (line $app) runs after upstream_apply (line $uapp), which then picks the wrong key directory"
fi

if [ "$problems" -gt 0 ]; then
  exit 1
fi
echo "OK: bedrock-door (invariant 90): the OpenAI door forwards to Bedrock only when asked, with its key in upstream/bedrock and its trace in traces/gateway-bedrock; refusals print nothing given; off forgets the route"
