#!/usr/bin/env bash
#
# Enforces CLAUDE.md invariant 88: this site's vouchryx issuer is its own, and it is the
# issuer every door trusts; and invariant 91: a peer site's agents come in only bound to it.
#
# WHAT THIS IS ABOUT
#
# vouchryx puts VOUCHRYX_ISSUER on every token it mints as `iss`, and checks every DPoP
# proof's `htu` against it. The gateway and the MCP broker (TOKENFUSE_DELEGATION_ISSUER)
# and wardryx (WARDRYX_AGENT_TOKEN_ISSUER) accept a token only from the issuer they name.
# Until 1.16.0 compose.yaml wrote vouchryx's issuer as the literal http://vouchryx:4310 and
# install.sh wrote the doors' as a second copy of that literal: every site of this estate,
# the cluster launcher included, minted tokens under one `iss`, so a peer vouchryx
# (vouchryx invariant 34, `|peer`) could not tell one site from another, and an issuer
# changed in one place would have left the doors trusting the old one.
#
# WHAT THIS CHECKS
#
#   A. COMPOSE, RESOLVED. vouchryx's VOUCHRYX_ISSUER is the .env line, http://vouchryx:4310
#      when there is none; the gateway's and the broker's TOKENFUSE_DELEGATION_ISSUER and
#      wardryx's WARDRYX_AGENT_TOKEN_ISSUER are each their .env line and carry no literal
#      issuer of their own.
#   B. THE INSTALLER, STATICALLY. The door issuers are written from "$VX_ISSUER" and
#      nowhere from a literal; the allowed audiences carry the peer audience; the
#      resolve runs after agent_tokens_resolve and before the first package install,
#      the apply before agent_tokens_apply, and the startup check after the delegation
#      block and before the first `up -d`.
#   C. THE INSTALLER, RUN. `# vouchryx-issuer: begin` .. `end` lifted out and run in
#      scratch boxes: the default, an issuer of this site's own kept across a re-run,
#      every malformed issuer refused and never echoed, a peer audience refused while
#      the issuer is the default, when it is this site's own (a trailing slash too),
#      with agent tokens off, and malformed; a good peer kept and `none` forgetting it;
#      the receiving side's settings refused; and the startup check refusing a door
#      that names another issuer, a peer beside the default issuer or beside itself,
#      and a malformed issuer in .env, while passing a box whose doors agree.
#
#   D. THE RECEIVING SIDE (CLAUDE.md invariant 91). A peer site's vouchryx trusted as a
#      `|peer` workload issuer and its agents enrolled from ./delegation/agents: the
#      resolved configuration with no peer (both variables empty) and with one, the
#      ./delegation mount read only into vouchryx alone, the call order and the status
#      check; the blocks run for a good peer, a byte-for-byte re-run, `none`, a box with
#      no peer, and every refusal (issuer, key set, agents list, settings alone, agent
#      tokens off, a trusted peer, a second site as audience), never printing the value;
#      and the check at start and in status on boxes tampered after a good run.
#
# It refuses to report OK when compose.yaml, docker compose, any of the four services,
# install.sh or either block is missing.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 1

problems=0
fail() { printf 'FAIL: %s\n' "$*"; problems=$((problems + 1)); }
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

if [ ! -f compose.yaml ] || [ ! -f install.sh ]; then
  echo "vouchryx-issuer-is-the-doors: no compose.yaml or install.sh, so this gate measured NOTHING"
  exit 1
fi
DEFAULT='http://vouchryx:4310'
OWN='https://vouchryx.forge.example'
PEER='https://vouchryx.cloud.example'

# ---- A. compose, resolved -----------------------------------------------------------------------
if ! docker compose version >/dev/null 2>&1; then
  fail "A. no docker compose here, so the issuers could not be read from the resolved configuration. This gate does not pass on a box that cannot run it."
else
  cdir="$scratch/cfg"
  mkdir -p "$cdir"
  cp compose.yaml "$cdir/compose.yaml"
  grep -v '^[[:space:]]*#' compose.yaml | grep -o '\${[A-Z_]*:?' | tr -d '${:?' | sort -u | sed 's/$/=fake-not-a-secret/' >"$cdir/.env.none"
  cp "$cdir/.env.none" "$cdir/.env.own"
  printf '%s\n' "VOUCHRYX_ISSUER=$OWN" 'TOKENFUSE_DELEGATION_ISSUER=door-gateway-line' 'WARDRYX_AGENT_TOKEN_ISSUER=door-wardryx-line' >>"$cdir/.env.own"
  ok=1
  for which in none own; do
    docker compose --project-directory "$cdir" --env-file "$cdir/.env.$which" -f "$cdir/compose.yaml" \
        --profile delegation --profile typed config --format json >"$cdir/$which.json" 2>"$cdir/err" \
      || { fail "A. docker compose config refused the compose file ($which): $(head -1 "$cdir/err")"; ok=0; }
  done
  if [ "$ok" = 1 ]; then
    python3 - "$cdir/none.json" "$cdir/own.json" "$DEFAULT" "$OWN" <<'PY' || problems=$((problems + 1))
import json
import sys

none = json.load(open(sys.argv[1]))["services"]
own = json.load(open(sys.argv[2]))["services"]
default, mine = sys.argv[3], sys.argv[4]
problems = []
for cfg in (none, own):
    for name in ("vouchryx", "tokenfuse-gateway", "tokenfuse-mcp-broker", "wardryx"):
        if name not in cfg:
            print("FAIL: A. the resolved configuration has no %s service, so this gate measured NOTHING about it" % name)
            sys.exit(1)


def env(cfg, svc, var):
    return (cfg[svc].get("environment") or {}).get(var)


if env(none, "vouchryx", "VOUCHRYX_ISSUER") != default:
    problems.append("A. with no VOUCHRYX_ISSUER in .env, vouchryx issues as %r, not %s" % (env(none, "vouchryx", "VOUCHRYX_ISSUER"), default))
if env(own, "vouchryx", "VOUCHRYX_ISSUER") != mine:
    problems.append("A. vouchryx issues as %r with VOUCHRYX_ISSUER=%s in .env: its issuer is not this site's .env line" % (env(own, "vouchryx", "VOUCHRYX_ISSUER"), mine))
for svc, var, line in (("tokenfuse-gateway", "TOKENFUSE_DELEGATION_ISSUER", "door-gateway-line"),
                       ("tokenfuse-mcp-broker", "TOKENFUSE_DELEGATION_ISSUER", "door-gateway-line"),
                       ("wardryx", "WARDRYX_AGENT_TOKEN_ISSUER", "door-wardryx-line")):
    if env(own, svc, var) != line:
        problems.append("A. %s resolves %s as %r, not its .env line: a literal issuer in compose.yaml would outlive a change of VOUCHRYX_ISSUER" % (svc, var, env(own, svc, var)))
    if (env(none, svc, var) or "") != "":
        problems.append("A. %s has a default %s baked into compose.yaml (%r): the door's issuer comes from install.sh, from VOUCHRYX_ISSUER" % (svc, var, env(none, svc, var)))
for p in problems:
    print("FAIL: " + p)
sys.exit(1 if problems else 0)
PY
  fi
fi

# ---- B. install.sh, statically ------------------------------------------------------------------
live="$(grep -v '^[[:space:]]*#' install.sh)"
for var in TOKENFUSE_DELEGATION_ISSUER WARDRYX_AGENT_TOKEN_ISSUER; do
  writes="$(grep -E "^[[:space:]]*(identity_env_set|add_env_default|typed_set_env|vx_env_set|door_env_set)[[:space:]]+$var([[:space:]]|$)" <<<"$live")"
  [ -n "$writes" ] || fail "B. install.sh never writes $var, so the door trusts no issuer this installer chose"
  while IFS= read -r w; do
    [ -n "$w" ] || continue
    grep -qE "$var \"\\\$VX_ISSUER\"[[:space:]]*$" <<<"$w" \
      || fail "B. install.sh writes $var from something other than \"\$VX_ISSUER\": $(sed 's/^[[:space:]]*//' <<<"$w")"
  done <<<"$writes"
  if grep -E "$var[=:[:space:]]+['\"]?https?://" <<<"$live" >/dev/null; then
    fail "B. install.sh writes $var as a literal URL: a second copy of the issuer drifts from VOUCHRYX_ISSUER"
  fi
done
grep -qF 'identity_env_set VOUCHRYX_ALLOWED_AUDIENCES "$AGENT_AUDIENCE${VX_PEER_AUDIENCE:+,$VX_PEER_AUDIENCE}"' <<<"$live" \
  || fail "B. VOUCHRYX_ALLOWED_AUDIENCES does not carry VOUCHRYX_PEER_AUDIENCE: an agent here could not ask for a token addressed to the peer"

line_of() { grep -n -E "$1" install.sh | head -1 | cut -d: -f1; }
l_atr="$(line_of '^agent_tokens_resolve$')"
l_res="$(line_of '^vx_issuer_resolve$')"
l_apt="$(line_of 'apt-get (update|install)')"
l_app="$(line_of '^vx_issuer_apply$')"
l_ata="$(line_of '^agent_tokens_apply$')"
l_del="$(line_of '^if \[ "\$\{DELEGATION_ON:-0\}" = 1 \]; then$')"
l_chk="$(line_of '^vx_doors_issuer_check$')"
l_up="$(line_of '^"\$\{COMPOSE\[@\]\}" .*up -d')"
if [ -z "$l_res" ]; then fail "B. install.sh never calls vx_issuer_resolve, so a malformed issuer or a peer beside the default is not refused"
elif [ -z "$l_atr" ] || [ "$l_res" -lt "$l_atr" ]; then fail "B. vx_issuer_resolve runs before agent_tokens_resolve, so it cannot know whether agent tokens are on"
elif [ -z "$l_apt" ] || [ "$l_res" -gt "$l_apt" ]; then fail "B. vx_issuer_resolve runs after the first package install: a refusal would leave the box half changed"
fi
if [ -z "$l_app" ]; then fail "B. install.sh never calls vx_issuer_apply, so this site's issuer never reaches .env"
elif [ -z "$l_ata" ] || [ "$l_app" -gt "$l_ata" ]; then fail "B. vx_issuer_apply runs after agent_tokens_apply, which writes the doors from the issuer"
fi
if [ -z "$l_chk" ]; then fail "B. install.sh never calls vx_doors_issuer_check: nothing compares the doors' issuer with vouchryx's before the stack starts"
elif [ -z "$l_del" ] || [ "$l_chk" -lt "$l_del" ]; then fail "B. vx_doors_issuer_check runs before the delegation block, which writes TOKENFUSE_DELEGATION_ISSUER too"
elif [ -z "$l_up" ] || [ "$l_chk" -gt "$l_up" ]; then fail "B. vx_doors_issuer_check runs after the first 'up -d': a door with another issuer would already be running"
fi

# ---- C. the installer block, run ----------------------------------------------------------------
# Both blocks: `# vouchryx-read:` (the read-only helpers and the peer check, defined before
# stack_checks so `status` can run the check) and `# vouchryx-issuer:` (resolve and apply).
READ_BLOCK="$(sed -n '/^# vouchryx-read: begin$/,/^# vouchryx-read: end$/p' install.sh)"
[ -z "$READ_BLOCK" ] || READ_BLOCK="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$READ_BLOCK"
BLOCK="$(sed -n '/^# vouchryx-issuer: begin$/,/^# vouchryx-issuer: end$/p' install.sh)"
[ -z "$BLOCK" ] || BLOCK="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$BLOCK"
if [ -z "$BLOCK" ] || [ -z "$READ_BLOCK" ]; then
  fail "C. install.sh has no '# vouchryx-read:' or no '# vouchryx-issuer:' begin .. end block, so this gate measured NOTHING of it"
else
  printf '%s\n%s\n' "$READ_BLOCK" "$BLOCK" >"$scratch/block.sh"
  # run NAME ENVFILE_CONTENT FUNCTION [VAR=VALUE ...]: run FUNCTION in a scratch STACK_DIR
  # whose .env holds ENVFILE_CONTENT (none when it is "-"), with die, note and chown as stubs.
  # ENVFILE_CONTENT "@OTHER" starts from a copy of box OTHER, its files included, and PRE, when
  # set, runs in the box before FUNCTION (to tamper with what an earlier run left).
  # Prints the exit code, then what was said, then the .env afterwards.
  run() {
    local name="$1" content="$2" fn="$3" box="$scratch/box-$1"
    shift 3
    rm -rf "$box"
    case "$content" in
      @*) cp -R "$scratch/box-${content#@}" "$box"; rm -f "$box/out" "$box/rc" "$box/.chown" ;;
      *) mkdir -p "$box"; [ "$content" = "-" ] || printf '%s' "$content" >"$box/.env" ;;
    esac
    if [ -n "${PRE:-}" ]; then (cd "$box" && eval "$PRE"); fi
    env -i PATH="$PATH" STACK_DIR="$box" "$@" bash -c '
      die() { printf "DIE: %s\n" "$*"; exit 3; }
      note() { printf "NOTE: %s\n" "$*"; }
      chown() { printf "%s\n" "$*" >>"$STACK_DIR/.chown"; }
      . "$1"
      '"$fn"'
    ' _ "$scratch/block.sh" >"$box/out" 2>&1
    echo "$?" >"$box/rc"
  }
  rc() { cat "$scratch/box-$1/rc"; }
  out() { cat "$scratch/box-$1/out"; }
  envf() { cat "$scratch/box-$1/.env" 2>/dev/null; }
  expect_ok() { [ "$(rc "$1")" = 0 ] || fail "C. $1: $2 (exit $(rc "$1"): $(out "$1" | head -2 | tr '\n' ' '))"; }
  expect_die() {
    if [ "$(rc "$1")" != 3 ]; then fail "C. $1: $2 was not refused (exit $(rc "$1"))"; return; fi
    grep -q "$3" <<<"$(out "$1")" || fail "C. $1: refused, but not for the reason the case is about (wanted '$3'): $(out "$1" | head -1)"
  }
  RA='vx_issuer_resolve && vx_issuer_apply'

  # The default: no .env line, nothing given.
  run default "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1
  expect_ok default "a box that names nothing"
  grep -qx "VOUCHRYX_ISSUER='$DEFAULT'" <<<"$(envf default)" || fail "C. default: .env does not carry VOUCHRYX_ISSUER='$DEFAULT', so the doors and vouchryx do not read one line"

  # An issuer of this site's own, then a re-run that names nothing keeps it.
  run own "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="$OWN"
  expect_ok own "an issuer of this site's own"
  grep -qx "VOUCHRYX_ISSUER='$OWN'" <<<"$(envf own)" || fail "C. own: VOUCHRYX_ISSUER=$OWN was not written to .env"
  run rerun "$(envf own)" "$RA" AGENT_TOKENS_ON=1
  expect_ok rerun "a re-run that names nothing"
  [ "$(grep -c '^VOUCHRYX_ISSUER=' <<<"$(envf rerun)")" = 1 ] && grep -qx "VOUCHRYX_ISSUER='$OWN'" <<<"$(envf rerun)" \
    || fail "C. rerun: a re-run that names nothing did not keep this site's issuer as one line"
  run move "$(envf own)" "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="https://vouchryx.other.example"
  expect_ok move "a run that moves the issuer"
  grep -q 'issuer is now' <<<"$(out move)" || fail "C. move: a moved issuer is not said out loud, though every client's htu moves with it"

  # Malformed issuers, each refused and never echoed.
  i=0
  for bad in 'ftp://vouchryx.example' 'https://user:pw@vouchryx.example' 'https://vouchryx.example?x=1' \
      'https://vouchryx.example#frag' 'vouchryx:4310' 'https://' 'https://vouchryx.example/a b' \
      'https://vouchryx.example/$(id)' "https://vouchryx.example/'x" \
      'http://VOUCHRYX:4310' 'http://vouchryx:04310' 'http://vouchryx.:4310' 'https://Vouchryx.Forge.example' \
      'https://vouchryx..example' 'https://-vouchryx.example' "https://$(printf 'a%.0s' $(seq 1 260)).example"; do
    i=$((i + 1))
    run "bad$i" "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="$bad"
    expect_die "bad$i" "the malformed issuer '$bad'" 'must be an absolute http or https URL'
    grep -qF -- "$bad" <<<"$(out "bad$i")" && fail "C. bad$i: the refused issuer was echoed back"
    grep -q '^VOUCHRYX_ISSUER=' <<<"$(envf "bad$i")" && fail "C. bad$i: a refused issuer still reached .env"
  done
  run badsaved "X='1'"$'\n'"VOUCHRYX_ISSUER='ftp://saved.example'"$'\n' "$RA" AGENT_TOKENS_ON=1
  expect_die badsaved "a malformed issuer kept in .env" 'must be an absolute http or https URL'

  # A run with agent tokens off over a box whose doors were written under the old issuer:
  # the doors already in .env follow the new issuer, so the startup check does not stop
  # every later run with "run the installer again".
  run stuck "X='1'"$'\n'"TOKENFUSE_DELEGATION_ISSUER='$DEFAULT'"$'\n'"WARDRYX_AGENT_TOKEN_ISSUER='$DEFAULT'"$'\n' \
    "$RA && vx_doors_issuer_check" AGENT_TOKENS_ON=0 VOUCHRYX_ISSUER="$OWN"
  expect_ok stuck "a new issuer over doors an earlier run wrote, with agent tokens off"
  grep -qx "TOKENFUSE_DELEGATION_ISSUER='$OWN'" <<<"$(envf stuck)" && grep -qx "WARDRYX_AGENT_TOKEN_ISSUER='$OWN'" <<<"$(envf stuck)" \
    || fail "C. stuck: the door lines an earlier run wrote did not follow the new issuer"
  run stucknone "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=0 VOUCHRYX_ISSUER="$OWN"
  grep -q '^TOKENFUSE_DELEGATION_ISSUER=\|^WARDRYX_AGENT_TOKEN_ISSUER=' <<<"$(envf stucknone)" \
    && fail "C. stucknone: a door line was written on a box that had none"

  # A peer audience.
  run peershared "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="$OWN" VOUCHRYX_PEER_AUDIENCE="$DEFAULT"
  expect_die peershared "a peer that is the issuer every site starts with" 'the issuer every site of this estate starts with'
  run peerdefault "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_AUDIENCE="$PEER"
  expect_die peerdefault "a peer beside the default issuer" 'every site of this estate starts with'
  run peerself "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="$OWN" VOUCHRYX_PEER_AUDIENCE="$OWN"
  expect_die peerself "a peer that is this site's own issuer" "this site's own VOUCHRYX_ISSUER"
  run peerslash "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="$OWN" VOUCHRYX_PEER_AUDIENCE="$OWN/"
  expect_die peerslash "a peer that is this site's own issuer with a trailing slash" "this site's own VOUCHRYX_ISSUER"
  run peeroff "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=0 VOUCHRYX_ISSUER="$OWN" VOUCHRYX_PEER_AUDIENCE="$PEER"
  expect_die peeroff "a peer with agent tokens off" 'agent tokens are off'
  run peerbad "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="$OWN" VOUCHRYX_PEER_AUDIENCE='https://cloud.example?x'
  expect_die peerbad "a malformed peer audience" "peer site's VOUCHRYX_ISSUER exactly"
  run peer "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="$OWN" VOUCHRYX_PEER_AUDIENCE="$PEER"
  expect_ok peer "a peer beside an issuer of this site's own"
  grep -qx "VOUCHRYX_PEER_AUDIENCE='$PEER'" <<<"$(envf peer)" || fail "C. peer: the peer audience was not written to .env"
  run peerkeep "$(envf peer)" "$RA" AGENT_TOKENS_ON=1
  expect_ok peerkeep "a re-run with the peer kept"
  grep -qx "VOUCHRYX_PEER_AUDIENCE='$PEER'" <<<"$(envf peerkeep)" || fail "C. peerkeep: a re-run that names nothing dropped the peer"
  run peerdrop "$(envf peer)" "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_AUDIENCE=none
  expect_ok peerdrop "VOUCHRYX_PEER_AUDIENCE=none"
  grep -q '^VOUCHRYX_PEER_AUDIENCE=' <<<"$(envf peerdrop)" && fail "C. peerdrop: VOUCHRYX_PEER_AUDIENCE=none left the peer in .env"
  # The peer kept in .env, then the issuer moved back to the default: the resolve sees both.
  run peerback "$(envf peer)" "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="$DEFAULT"
  expect_die peerback "a peer kept in .env while the issuer goes back to the default" 'every site of this estate starts with'

  # The receiving side (CLAUDE.md invariant 91) is section D below.

  # The startup check, on .env as compose will read it.
  run chkok "VOUCHRYX_ISSUER='$OWN'"$'\n'"TOKENFUSE_DELEGATION_ISSUER='$OWN'"$'\n'"WARDRYX_AGENT_TOKEN_ISSUER='$OWN'"$'\n' vx_doors_issuer_check
  expect_ok chkok "doors that name this site's issuer"
  # The doors compare iss exactly, so a door line that differs by a trailing slash refuses
  # every token: the check compares exactly too.
  run chkslash "VOUCHRYX_ISSUER='$OWN'"$'\n'"TOKENFUSE_DELEGATION_ISSUER='$OWN'"$'\n'"WARDRYX_AGENT_TOKEN_ISSUER='$OWN/'"$'\n' vx_doors_issuer_check
  expect_die chkslash "a door that names the issuer with a trailing slash" 'WARDRYX_AGENT_TOKEN_ISSUER'
  # compose and the shell take the LAST of two lines: two lines of one name are refused.
  run chkdup "VOUCHRYX_ISSUER='$OWN'"$'\n'"WARDRYX_AGENT_TOKEN_ISSUER='$OWN'"$'\n'"WARDRYX_AGENT_TOKEN_ISSUER='$PEER'"$'\n' vx_doors_issuer_check
  expect_die chkdup "two WARDRYX_AGENT_TOKEN_ISSUER lines, the last another site's" 'more than once'
  run chkdupown "VOUCHRYX_ISSUER='$OWN'"$'\n'"VOUCHRYX_ISSUER='$PEER'"$'\n' vx_doors_issuer_check
  expect_die chkdupown "two VOUCHRYX_ISSUER lines" 'more than once'
  run chknone "X='1'"$'\n' vx_doors_issuer_check
  expect_ok chknone "a box with no door issuer and the default vouchryx issuer"
  run chkdefault "TOKENFUSE_DELEGATION_ISSUER='$DEFAULT'"$'\n' vx_doors_issuer_check
  expect_ok chkdefault "a door naming the default issuer on a box that names none"
  run chkgw "VOUCHRYX_ISSUER='$OWN'"$'\n'"TOKENFUSE_DELEGATION_ISSUER='$DEFAULT'"$'\n'"WARDRYX_AGENT_TOKEN_ISSUER='$OWN'"$'\n' vx_doors_issuer_check
  expect_die chkgw "a gateway that still trusts the default issuer" 'TOKENFUSE_DELEGATION_ISSUER'
  run chkwd "VOUCHRYX_ISSUER='$OWN'"$'\n'"TOKENFUSE_DELEGATION_ISSUER='$OWN'"$'\n'"WARDRYX_AGENT_TOKEN_ISSUER='$PEER'"$'\n' vx_doors_issuer_check
  expect_die chkwd "wardryx trusting another site's issuer" 'WARDRYX_AGENT_TOKEN_ISSUER'
  grep -qF -- "$PEER" <<<"$(out chkwd)" && fail "C. chkwd: the refusal printed the door line from .env, which may hold anything"
  run chkpeerdefault "VOUCHRYX_PEER_AUDIENCE='$PEER'"$'\n' vx_doors_issuer_check
  expect_die chkpeerdefault "a peer in .env beside the default issuer" 'every site of this estate starts with'
  run chkpeerself "VOUCHRYX_ISSUER='$OWN'"$'\n'"VOUCHRYX_PEER_AUDIENCE='$OWN'"$'\n' vx_doors_issuer_check
  expect_die chkpeerself "a peer in .env that is this site's own issuer" "this site's own issuer"
  run chkbad "VOUCHRYX_ISSUER='ftp://x.example'"$'\n' vx_doors_issuer_check
  expect_die chkbad "a malformed issuer in .env" 'not an absolute http or https URL'

  # ---- D. the receiving side, run (CLAUDE.md invariant 91) ----------------------------------------
  # A peer site's vouchryx trusted as a `|peer` workload issuer, its public key set copied into
  # ./delegation, and its agents enrolled beside this site's own through VOUCHRYX_AGENTS_FILE.
  TD='home.example'
  ENR="agent://$TD/agents/operator|agents|local|sha256:$(printf 'a%.0s' $(seq 1 64))"
  SPEC="agent://peer.$TD/forge-bot=agent://forge.example/agents/operator, agent://peer.$TD/two = agent://forge.example/agents/two"
  WANT_FILE="$ENR
agent://peer.$TD/forge-bot|peer|local|workload:$PEER#agent://forge.example/agents/operator
agent://peer.$TD/two|peer|local|workload:$PEER#agent://forge.example/agents/two"
  WL="$PEER|$OWN|/etc/vouchryx/peer.jwks.json|peer"
  J="$scratch/jwks"
  mkdir -p "$J"
  printf '{"keys":[{"kty":"EC","crv":"P-256","x":"f83OJ3D2xF1Bg8vub9tLe1gHMzV76e8Tus9uPHvRVEU","y":"x_FEzRu9m36HLN_tue659LNpXW6pCyStikYjKIWI5a0","kid":"forge-1","alg":"ES256","use":"sig"}]}\n' >"$J/good.json"
  printf 'hello\n' >"$J/junk.json"
  printf '{"issuer":"x"}\n' >"$J/nokeys.json"
  printf '{"keys": [ ]}\n' >"$J/empty.json"
  printf '{"keys":[{"kty":"EC","crv":"P-256","x":"a","y":"b","d":"secret-scalar"}]}\n' >"$J/private.json"
  printf '{"keys":[{"kty":"oct","k":"c2VjcmV0"}]}\n' >"$J/sym.json"
  { printf '{"keys":[{"kty":"EC","x":"'; head -c 70000 /dev/zero | tr '\0' 'A'; printf '"}]}\n'; } >"$J/big.json"
  printf '{"keys":[{"kty":"EC","x":"a\001b"}]}\n' >"$J/bin.json"
  mkdir -p "$J/dir.json"
  printf '{"keys":[{"kty":"EC","crv":"P-256","x":"a","y":"b"}]}\n' >"$J/nokid.json"
  printf '{"keys":[{"kty":"EC","x":"a","y":"b","kid":"k1"},{"kty":"EC","x":"c","y":"d"}]}\n' >"$J/onekid.json"
  printf '{"keys":[{"kty":"","kid":"k1"}]}\n' >"$J/nokty.json"
  printf '{"keys":[{"kty":"EC","x":"a","y":"b","kid":"k1","\\u0064":"secret-scalar"}]}\n' >"$J/esc.json"
  printf '{"keys":[{"kty":"EC","crv":"P-256","x":"WbbaSStuffItIsPublicOnlyAAAAAAAAAAAAAAAAAAA","y":"x_FEzRu9m36HLN_tue659LNpXW6pCyStikYjKIWI5a0","kid":"forge-2","alg":"ES256"}]}\n' >"$J/good2.json"
  # Identity maps an operator gives (CLAUDE.md invariant 91, a peer unit's budget).
  M="$scratch/maps"
  mkdir -p "$M"
  printf '{"units": [{"id": "agents"}, {"id": "peer", "name": "the peer", "budget_usd_month": 40}], "keys": []}\n' >"$M/withpeer.json"
  printf '{"units": [{"id": "agents"}], "keys": [{"key_id": "peer", "unit": "agents", "agents": ["agent://x/*"]}]}\n' >"$M/nopeer.json"
  printf '{"units": [{"id": "peer", "budget_usd_month": 0}]}\n' >"$M/zero.json"
  printf '{"units": [{"id": "peer", "name": "no budget"}]}\n' >"$M/nobudget.json"
  printf '{"units": [{"id": "agents", "budget_usd_month": 5}, {"id": "peer"}]}\n' >"$M/other.json"
  BASE="RECORD_TRUST_DOMAIN='$TD'"$'\n'"VOUCHRYX_ISSUER='$OWN'"$'\n'
  # agent_tokens_apply writes the enrolled line on every run with agent tokens on; the peer's
  # apply runs after it and moves that line into the agents file.
  RP='vx_issuer_resolve && vx_issuer_apply && vx_env_set VOUCHRYX_AGENTS "'"$ENR"'" && vx_peer_apply && vx_peer_commit'
  afile() { cat "$scratch/box-$1/delegation/agents" 2>/dev/null; }
  noecho() { grep -qF -- "$2" <<<"$(out "$1")" && fail "D. $1: the refused value was printed back"; }
  untouched() {
    grep -q '^VOUCHRYX_PEER_ISSUER=\|^VOUCHRYX_WORKLOAD_ISSUERS=\|^VOUCHRYX_AGENTS_FILE=' <<<"$(envf "$1")" \
      && fail "D. $1: a refused peer still reached .env"
    [ -e "$scratch/box-$1/delegation/agents" ] && fail "D. $1: a refused peer still wrote the agents file"
  }

  # A peer, its key set and two agents: the workload line, the agents file and the audience.
  run pgood "$BASE" "$RP && vx_doors_issuer_check && printf 'AUD=%s\n' \"\$VX_PEER_AUDIENCE\"" AGENT_TOKENS_ON=1 \
    VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$SPEC" VOUCHRYX_PEER_BUDGET_USD=25
  expect_ok pgood "a peer with its key set and two agents, beside an issuer of this site's own"
  grep -qx "VOUCHRYX_PEER_ISSUER='$PEER'" <<<"$(envf pgood)" || fail "D. pgood: the peer issuer was not kept in .env"
  grep -qxF "VOUCHRYX_PEER_AGENTS='$SPEC'" <<<"$(envf pgood)" || fail "D. pgood: the peer agents were not kept in .env"
  grep -qxF "VOUCHRYX_WORKLOAD_ISSUERS='$WL'" <<<"$(envf pgood)" \
    || fail "D. pgood: VOUCHRYX_WORKLOAD_ISSUERS is not exactly '<peer>|<this issuer>|<the mounted key set>|peer': $(grep '^VOUCHRYX_WORKLOAD_ISSUERS=' <<<"$(envf pgood)")"
  grep -qx "VOUCHRYX_AGENTS_FILE='/etc/vouchryx/agents'" <<<"$(envf pgood)" || fail "D. pgood: VOUCHRYX_AGENTS_FILE does not name the mounted agents file"
  grep -q '^VOUCHRYX_AGENTS=' <<<"$(envf pgood)" && fail "D. pgood: VOUCHRYX_AGENTS is still in .env beside VOUCHRYX_AGENTS_FILE, and vouchryx refuses to start with both"
  [ "$(afile pgood)" = "$WANT_FILE" ] || fail "D. pgood: the agents file is not this site's agent and the peer's, each bound workload:<peer>#<sub> in unit peer: $(afile pgood | tr '\n' ';')"
  case "$(ls -ln "$scratch/box-pgood/delegation/agents" 2>/dev/null | cut -c1-10)" in
    -r--r--r--) ;;
    *) fail "D. pgood: the agents file is not 0444: whoever can write it enrols an agent" ;;
  esac
  cmp -s "$J/good.json" "$scratch/box-pgood/delegation/peer.jwks.json" || fail "D. pgood: the peer's key set was not copied into ./delegation"
  [ "$(grep -c '^0:0 ' "$scratch/box-pgood/.chown" 2>/dev/null)" = 2 ] || fail "D. pgood: the agents file and the key set copy are not both given to root"
  grep -qx "VOUCHRYX_PEER_BUDGET_USD='25'" <<<"$(envf pgood)" || fail "D. pgood: the peer unit's budget was not kept in .env, so the minted map gives the peer's agents no budget"
  grep -qx "AUD=$PEER" <<<"$(out pgood)" || fail "D. pgood: the peer's issuer is not an audience agents here may ask for (the two sites name each other)"
  # A re-run that names nothing keeps every byte.
  run prerun "@pgood" "$RP && vx_doors_issuer_check" AGENT_TOKENS_ON=1
  expect_ok prerun "a re-run that names nothing over a box with a peer"
  [ "$(envf prerun)" = "$(envf pgood)" ] || fail "D. prerun: a re-run that names nothing changed .env"
  [ "$(afile prerun)" = "$WANT_FILE" ] || fail "D. prerun: a re-run that names nothing changed the agents file"
  # The peer with no agents: trusted, nobody bound, this site's agent alone in the file.
  run pnoagents "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_ok pnoagents "a peer with no agents named"
  [ "$(afile pnoagents)" = "$ENR" ] || fail "D. pnoagents: the agents file is not this site's agent alone"
  grep -q '^VOUCHRYX_PEER_AGENTS=' <<<"$(envf pnoagents)" && fail "D. pnoagents: an empty peer-agents line was written"
  grep -q '^VOUCHRYX_PEER_BUDGET_USD=' <<<"$(envf pnoagents)" && fail "D. pnoagents: a peer budget line was written for no agents"
  # The peer audience of invariant 88 naming the same peer is one peer.
  run paudsame "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_AUDIENCE="$PEER" VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_ok paudsame "VOUCHRYX_PEER_AUDIENCE and VOUCHRYX_PEER_ISSUER naming one peer"
  # none takes it all away, and this site's agent is back in VOUCHRYX_AGENTS.
  run pnone "@pgood" "$RP && vx_doors_issuer_check" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER=none
  expect_ok pnone "VOUCHRYX_PEER_ISSUER=none"
  grep -q '^VOUCHRYX_PEER_ISSUER=\|^VOUCHRYX_PEER_AGENTS=\|^VOUCHRYX_WORKLOAD_ISSUERS=\|^VOUCHRYX_AGENTS_FILE=' <<<"$(envf pnone)" \
    && fail "D. pnone: VOUCHRYX_PEER_ISSUER=none left a peer line in .env"
  [ -e "$scratch/box-pnone/delegation/agents" ] || [ -e "$scratch/box-pnone/delegation/peer.jwks.json" ] \
    && fail "D. pnone: VOUCHRYX_PEER_ISSUER=none left the agents file or the key set copy"
  grep -qxF "VOUCHRYX_AGENTS='$ENR'" <<<"$(envf pnone)" || fail "D. pnone: this site's own agent is not back in VOUCHRYX_AGENTS"
  # A box with no peer, as every box before this: nothing of the peer written, VOUCHRYX_AGENTS kept.
  run pplain "$BASE" "$RP && vx_doors_issuer_check" AGENT_TOKENS_ON=1
  expect_ok pplain "a box that names no peer"
  grep -qxF "VOUCHRYX_AGENTS='$ENR'" <<<"$(envf pplain)" || fail "D. pplain: a box with no peer lost VOUCHRYX_AGENTS"
  untouched pplain
  # A peer kept, its key set copy gone: the re-run stops rather than trusting a peer by no key.
  PRE='rm -f delegation/peer.jwks.json' run pkeptgone "@pgood" "$RP" AGENT_TOKENS_ON=1
  expect_die pkeptgone "a kept peer whose key set copy is gone" 'VOUCHRYX_PEER_JWKS_FILE'
  # A peer kept, its key set copy replaced by another (valid) set: it may be another site's keys.
  PRE="rm -f delegation/peer.jwks.json && cp '$J/good2.json' delegation/peer.jwks.json" run pkeptswap "@pgood" "$RP" AGENT_TOKENS_ON=1
  expect_die pkeptswap "a kept peer whose key set copy is not the one recorded with it" 'VOUCHRYX_PEER_JWKS_SHA256'
  grep -q "^VOUCHRYX_PEER_JWKS_SHA256='[0-9a-f]\{64\}'$" <<<"$(envf pgood)" || fail "D. pgood: .env does not record the key set copy's digest"

  # Refused before anything is written, the value never printed.
  run pdefault "RECORD_TRUST_DOMAIN='$TD'"$'\n' "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die pdefault "a peer beside the default issuer" 'issuer of its own'; untouched pdefault
  run pself "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$OWN" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die pself "a peer that is this site's own issuer" "this site's own"; untouched pself
  run pshared "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$DEFAULT" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die pshared "a peer that is the default issuer" 'every site of this estate starts with'; untouched pshared
  i=0
  for bad in "$PEER|x" "$PEER#frag" "$PEER'" "$PEER\"" "$PEER"$'\n'"VOUCHRYX_AGENTS=x" "$PEER,https://evil.example" \
      'ftp://vouchryx.cloud.example' 'https://Vouchryx.Cloud.example' 'https://u:p@vouchryx.cloud.example' "$PEER?a=1" "$PEER/\$(id)" \
      "$PEER/%zz" "$PEER/" "$PEER/a+b" "$PEER/a%2Fb" 'https://[::1]:4310'; do
    i=$((i + 1))
    run "pbad$i" "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$bad" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
    expect_die "pbad$i" "the malformed peer issuer '$bad'" 'VOUCHRYX_PEER_ISSUER'; noecho "pbad$i" "$bad"; untouched "pbad$i"
  done
  run pnojwks "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER"
  expect_die pnojwks "a peer with no key set" 'needs VOUCHRYX_PEER_JWKS_FILE'; untouched pnojwks
  for k in junk nokeys empty private sym big bin dir missing nokid onekid nokty esc; do
    case "$k" in
      junk) why='not one JSON object' ;; nokeys) why='no "keys" list' ;; empty) why='holds no key' ;;
      nokid|onekid|nokty) why='no kty or no kid' ;; esc) why='escape' ;;
      private|sym) why='private or symmetric' ;; big) why='64 KiB' ;; bin) why='not text' ;; *) why='not a readable regular file' ;;
    esac
    run "pj$k" "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/$k.json"
    expect_die "pj$k" "a peer key set that is $k" "$why"; untouched "pj$k"
  done
  noecho pjprivate 'secret-scalar'
  noecho pjesc 'secret-scalar'
  run pjalone "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die pjalone "a key set with no peer" 'needs VOUCHRYX_PEER_ISSUER'
  run paalone "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_AGENTS="$SPEC"
  expect_die paalone "peer agents with no peer" 'needs VOUCHRYX_PEER_ISSUER'
  run pnoneplus "@pgood" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER=none VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die pnoneplus "none with a key set beside it" 'takes the peer away'
  run poff "$BASE" "$RP" AGENT_TOKENS_ON=0 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die poff "a peer with agent tokens off" 'enrols a peer'; untouched poff
  run ptrusted "$BASE""VOUCHRYX_TRUSTED_ISSUERS='$PEER|stack-single|/etc/vouchryx/idp.jwks.json'"$'\n' "$RP" AGENT_TOKENS_ON=1 \
    VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die ptrusted "a peer that is also a trusted issuer" 'VOUCHRYX_TRUSTED_ISSUERS'; untouched ptrusted
  run paudother "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_AUDIENCE='https://vouchryx.third.example' \
    VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die paudother "a peer audience naming another site than the peer" 'one peer'; untouched paudother
  # Each malformed list, and the rule it breaks: the refusal must name that rule.
  pa() {
    run "$1" "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$2"
    expect_die "$1" "the peer agents '$2'" "$3"; noecho "$1" "$2"; untouched "$1"
  }
  S1="agent://forge.example/agents/a"
  pa pa1 "agent://peer.$TD/x" "is not a '<local id>=<peer subject>' pair"
  pa pa2 "agent://peer.$TD/x=$S1=b" "is not one '<local id>=<peer subject>' pair"
  pa pa3 "agent://$TD/agents/x=$S1" "peer namespace"
  pa pa4 "agent://peer.other.example/x=$S1" "peer namespace"
  pa pa5 "agent://peer.$TD/x=https://forge.example/a" "is not an agent id"
  pa pa6 "agent://peer.$TD/x=$S1|agents" "carries a character"
  pa pa7 "agent://peer.$TD/x=$S1"$'\n'"agent://peer.$TD/y|agents|local|sha256:00" "carries a character"
  pa pa8 "agent://peer.$TD/x=$S1'" "carries a character"
  pa pa9 "agent://peer.$TD/x=$S1#b" "carries a character"
  pa pa10 "agent://peer.$TD/x=$S1,agent://peer.$TD/x=agent://forge.example/agents/b" "local id an earlier entry names"
  pa pa11 "agent://peer.$TD/x=$S1,agent://peer.$TD/y=$S1" "peer subject an earlier entry binds"
  pa pa12 ',, ,' "names no pair"
  pa pa13 "agent://peer.$TD/=$S1" "a name of lower-case letters"
  pa pa14 "agent://peer.$TD/x y=$S1" "a name of lower-case letters"
  pa pa15 "agent://peer.$TD/x=agent://Forge.example/agents/a" "is not an agent id"
  pa pa16 "agent://peer.$TD/Forge-Bot=$S1" "lower-case"
  pa pa17 "agent://peer.$TD/x=agent://forge.example/agents/Two" "is not an agent id"
  # vouchryx enrols no agent id with an upper-case letter, and the local id is in this site's trust domain.
  run ptdupper "RECORD_TRUST_DOMAIN='Home.example'"$'\n'"VOUCHRYX_ISSUER='$OWN'"$'\n' "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" \
    VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="agent://peer.Home.example/x=$S1" VOUCHRYX_PEER_BUDGET_USD=25
  expect_die ptdupper "peer agents under an upper-case trust domain" 'RECORD_TRUST_DOMAIN'; untouched ptdupper

  # The peer's key set rotated, the same peer named and no agents: the kept list stays, the new set is in.
  run prot "@pgood" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good2.json"
  expect_ok prot "the peer's key set rotated with the same peer and no agents named"
  [ "$(afile prot)" = "$WANT_FILE" ] || fail "D. prot: rotating the peer's key set dropped its agents: $(afile prot | tr '\n' ';')"
  grep -qxF "VOUCHRYX_PEER_AGENTS='$SPEC'" <<<"$(envf prot)" || fail "D. prot: rotating the peer's key set forgot VOUCHRYX_PEER_AGENTS"
  cmp -s "$J/good2.json" "$scratch/box-prot/delegation/peer.jwks.json" || fail "D. prot: the rotated key set was not copied in"
  # The empty list only by its word.
  run pagnone "@pgood" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS=none
  expect_ok pagnone "VOUCHRYX_PEER_AGENTS=none with the peer named"
  [ "$(afile pagnone)" = "$ENR" ] || fail "D. pagnone: VOUCHRYX_PEER_AGENTS=none left a peer agent in the agents file"
  grep -q '^VOUCHRYX_PEER_AGENTS=\|^VOUCHRYX_PEER_BUDGET_USD=' <<<"$(envf pagnone)" && fail "D. pagnone: VOUCHRYX_PEER_AGENTS=none left the agents or their budget in .env"
  # Another peer over a kept list: the kept agents are the old peer's subjects, so the run says which.
  run pmove "@pgood" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER='https://vouchryx.third.example' VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die pmove "another peer named over a kept agents list" 'VOUCHRYX_PEER_AGENTS'
  # A hub that names a peer and VOUCHRYX_PEER_AUDIENCE=none: a contradiction, refused.
  run paudnone "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_AUDIENCE=none VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die paudnone "VOUCHRYX_PEER_AUDIENCE=none beside a peer" 'VOUCHRYX_PEER_AUDIENCE=none'; untouched paudnone
  run paudnonekept "@pgood" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_AUDIENCE=none
  expect_die paudnonekept "VOUCHRYX_PEER_AUDIENCE=none beside a kept peer" 'VOUCHRYX_PEER_AUDIENCE=none'
  # The peer unit's budget: required with peer agents, a positive figure, on a box whose map the installer mints.
  run pnobudget "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$SPEC"
  expect_die pnobudget "peer agents with no unit budget" 'which is not set'; untouched pnobudget
  i=0
  for b in 0 0.00 -1 abc 1.234 1e3 "25'" " 25"; do
    i=$((i + 1))
    run "pbudget$i" "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" \
      VOUCHRYX_PEER_AGENTS="$SPEC" VOUCHRYX_PEER_BUDGET_USD="$b"
    expect_die "pbudget$i" "the peer budget '$b'" 'VOUCHRYX_PEER_BUDGET_USD'; untouched "pbudget$i"
  done
  run pbudgetalone "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_BUDGET_USD=25
  expect_die pbudgetalone "a peer budget with no peer agents" 'no peer agents'; untouched pbudgetalone
  # A box whose map is the operator's: the map carries unit peer with a budget, and no budget variable.
  run pmapok "$BASE" "$RP" AGENT_TOKENS_ON=1 MINT_ON=0 IDENTITY_MAP_FILE="$M/withpeer.json" VOUCHRYX_PEER_ISSUER="$PEER" \
    VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$SPEC"
  expect_ok pmapok "an operator's map with unit peer and a budget"
  grep -q '^VOUCHRYX_PEER_BUDGET_USD=' <<<"$(envf pmapok)" && fail "D. pmapok: a budget line was written beside the operator's own map"
  for m in nopeer zero nobudget other; do
    run "pmap$m" "$BASE" "$RP" AGENT_TOKENS_ON=1 MINT_ON=0 IDENTITY_MAP_FILE="$M/$m.json" VOUCHRYX_PEER_ISSUER="$PEER" \
      VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$SPEC"
    expect_die "pmap$m" "an operator's map ($m) with no unit peer budget" 'unit peer'; untouched "pmap$m"
  done
  PRE="mkdir -p identity && cp '$M/nopeer.json' identity/identity.json" run pmapkept "$BASE" "$RP" AGENT_TOKENS_ON=1 MINT_ON=0 \
    VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$SPEC"
  expect_die pmapkept "the kept operator map with no unit peer budget" 'unit peer'; untouched pmapkept
  run pmapvar "$BASE" "$RP" AGENT_TOKENS_ON=1 MINT_ON=0 IDENTITY_MAP_FILE="$M/withpeer.json" VOUCHRYX_PEER_ISSUER="$PEER" \
    VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$SPEC" VOUCHRYX_PEER_BUDGET_USD=25
  expect_die pmapvar "a budget variable beside the operator's own map" 'your identity map'; untouched pmapvar
  # none over a kept peer line nobody checked: the note prints no unchecked value.
  PRE="sed 's#^VOUCHRYX_PEER_ISSUER=.*#VOUCHRYX_PEER_ISSUER=\x27https://x.example/\x1b[31mred\x27#' .env >e && cat e >.env && rm e" \
    run pnoneodd "@pgood" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER=none
  expect_ok pnoneodd "VOUCHRYX_PEER_ISSUER=none over a hand-edited peer line"
  grep -q $'\x1b' <<<"$(out pnoneodd)" && fail "D. pnoneodd: the note printed the unchecked .env value, escape bytes and all"
  PRE="sed 's#^VOUCHRYX_PEER_AGENTS=.*#VOUCHRYX_PEER_AGENTS=\x27agent://peer.$TD/x=nope\x27#' .env >e && cat e >.env && rm e" \
    run pakept "@pgood" "$RP" AGENT_TOKENS_ON=1
  expect_die pakept "malformed peer agents kept in .env" 'VOUCHRYX_PEER_AGENTS'

  # The check at start and in status, on what an earlier run left, tampered.
  chk() {
    PRE="$2" run "$1" "@pgood" vx_peer_check; expect_die "$1" "$3" "$4"
    PRE="$2" run "$1-status" "@pgood" "vx_check 'peer settings' vx_peer_check"
    grep -q '^   FAIL  peer settings$' <<<"$(out "$1-status")" || fail "D. $1-status: status did not print FAIL for $3"
    grep -q "^          .*$4" <<<"$(out "$1-status")" || fail "D. $1-status: status printed no reason under its FAIL for $3 (wanted '$4')"
  }
  run chkpeerok "@pgood" vx_peer_check
  expect_ok chkpeerok "the check over the box a good run left"
  chk chkextra "chmod u+w delegation/agents && printf '%s\n' 'agent://peer.$TD/evil|peer|local|workload:https://evil.example#agent://evil.example/a' >>delegation/agents" \
    "an agents file with a line binding another issuer" 'agents file'
  chk chkenr "chmod u+w delegation/agents && sed 's/|agents|local|/|agents|other|/' delegation/agents >a && cat a >delegation/agents && rm a" \
    "an agents file whose own agent is not this site's" 'agents file'
  chk chkmode "chmod 0666 delegation/agents" "an agents file others can write" 'writable'
  chk chklink "rm -f delegation/agents && ln -s ../.env delegation/agents" "an agents file that is a link" 'agents file'
  chk chkboth "printf '%s\n' \"VOUCHRYX_AGENTS='$ENR'\" >>.env" "VOUCHRYX_AGENTS beside VOUCHRYX_AGENTS_FILE" 'both'
  chk chkwl "sed 's#|$OWN|#|https://vouchryx.third.example|#' .env >e && cat e >.env && rm e" \
    "a workload line whose audience is not this site's issuer" 'VOUCHRYX_WORKLOAD_ISSUERS'
  chk chkjgone "rm -f delegation/peer.jwks.json" "a peer whose key set copy is gone" 'key set'
  chk chkjswap "rm -f delegation/peer.jwks.json && cp '$J/good2.json' delegation/peer.jwks.json" "a key set copy that is not the recorded one" 'not the one recorded'
  chk chkdig "grep -v '^VOUCHRYX_PEER_JWKS_SHA256=' .env >e && cat e >.env && rm e" "a peer with no key set digest recorded" 'not the one recorded'
  chk chkjpriv "rm -f delegation/peer.jwks.json && cp '$J/private.json' delegation/peer.jwks.json" "a key set copy with a private member" 'private or symmetric'
  chk chktwice "printf '%s\n' \"VOUCHRYX_PEER_ISSUER='https://vouchryx.third.example'\" >>.env" "two VOUCHRYX_PEER_ISSUER lines" 'more than once'
  chk chktrusted "printf '%s\n' \"VOUCHRYX_TRUSTED_ISSUERS='$PEER|x|/etc/vouchryx/idp.jwks.json'\" >>.env" \
    "a peer that is also a trusted issuer" 'VOUCHRYX_TRUSTED_ISSUERS'
  chk chkorphan "grep -v '^VOUCHRYX_PEER_ISSUER=' .env >e && cat e >.env && rm e" "a workload line and an agents file with no peer" 'no VOUCHRYX_PEER_ISSUER'
  chk chkupper "chmod u+w delegation/agents && sed 's#peer.$TD/two#peer.$TD/Two#' delegation/agents >a && cat a >delegation/agents && rm a" \
    "an agents file with an upper-case local id" 'agents file'

  # The running vouchryx takes what the files say (vx_registry_ok), asked of vouchryx itself and
  # never read from its log: a stub docker answers inspect with the container's image and
  # environment and run with what vouchryx's own image would print over the live files, and records
  # every call, so a check that read the log, or ran another image, is seen. A rotated or empty log
  # changes nothing: the stub's logs answers nothing at all.
  VXB="$scratch/vxbin"
  mkdir -p "$VXB"
  cat >"$VXB/docker" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >>"$VXCALLS"
case "$1" in
  inspect) case "$3" in '{{.Image}}') printf '%s\n' "$VXIMG" ;; *) printf '%b' "$VXENV" ;; esac ;;
  logs) exit 0 ;;
  run) printf '%b\n' "$VXRUN"; exit "$VXRC" ;;
  *) exit 0 ;;
esac
STUB
  chmod +x "$VXB/docker"
  printf '#!/bin/sh\nprintf "%%s\\n" "dc $*" >>"$VXCALLS"\n[ -z "$VXCID" ] || printf "%%s\\n" "$VXCID"\n' >"$scratch/vxdc"
  chmod +x "$scratch/vxdc"
  NAG="$(grep -c . "$scratch/box-pgood/delegation/agents")"
  VXOK="vouchryx: the client_credentials grant is open: $NAG agent(s) enrolled, 1 workload issuer(s)\nvouchryx: listen tcp: address 65536: invalid port"
  VXENV_OK="PATH=/x\nVOUCHRYX_ISSUER=$OWN\nVOUCHRYX_AGENTS_FILE=/etc/vouchryx/agents\nVOUCHRYX_WORKLOAD_ISSUERS=$WL\n"
  # rr NAME [VAR=VALUE...]: vx_registry_ok on a copy of the good peer box, the stub's answers from the VARs.
  rr() {
    local n="$1"
    shift
    : >"$scratch/vxcalls-$n"
    run "$n" "@pgood" vx_registry_ok PATH="$VXB:$PATH" DC="$scratch/vxdc" VXCALLS="$scratch/vxcalls-$n" \
      VXCID=c0ffee VXIMG=sha256:vximage VXENV="$VXENV_OK" VXRUN="$VXOK" VXRC=1 "$@"
  }
  calls() { cat "$scratch/vxcalls-$1"; }
  rr rrgood
  [ "$(rc rrgood)" = 0 ] || fail "D. rrgood: the registry check failed on a vouchryx whose own image takes the live files: $(out rrgood | head -1)"
  c="$(calls rrgood)"
  grep -q '^logs' <<<"$c" && fail "D. rrgood: the registry check read vouchryx's log, which a rotation empties"
  grep -q ' logs ' <<<"$c" && fail "D. rrgood: the registry check read vouchryx's log through compose, which a rotation empties"
  runl="$(grep '^run ' <<<"$c")"
  [ -n "$runl" ] || fail "D. rrgood: the registry check never ran vouchryx's image over the live files"
  for want in "--rm" "--network none" "--read-only" "--cap-drop ALL" "--user 20002:10001" \
    "-v $scratch/box-rrgood/delegation:/etc/vouchryx:ro" "VOUCHRYX_ADDR=127.0.0.1:65536" \
    "VOUCHRYX_AGENTS_FILE=/etc/vouchryx/agents" "VOUCHRYX_WORKLOAD_ISSUERS=$WL" "VOUCHRYX_ISSUER=$OWN" "VOUCHRYX_SIGNER=file"; do
    grep -qF -- "$want" <<<"$runl" || fail "D. rrgood: vouchryx's image was run without '$want': $runl"
  done
  [ "${runl##* }" = "sha256:vximage" ] || fail "D. rrgood: the registry check ran an image other than the one the running container runs: $runl"
  # A log that was rotated away, or never kept, is neither a fault nor health: the stub keeps no log
  # and the check above is held to never asking for one. What fails is what vouchryx says of the files.
  rrcase() { # NAME what VAR=VALUE...: must fail
    local n="$1" what="$2"
    shift 2
    rr "$n" "$@"
    [ "$(rc "$n")" != 0 ] || fail "D. $n: the registry check passed on $what"
  }
  rrcase rrcount "a vouchryx that enrols another number of agents than the agents file holds" \
    VXRUN="vouchryx: the client_credentials grant is open: $((NAG + 1)) agent(s) enrolled, 1 workload issuer(s)"
  rrcase rrrefused "a vouchryx that refuses the live agents file" \
    VXRUN="vouchryx: refusing to start: VOUCHRYX_AGENTS_FILE: line 2: no such org" VXRC=2
  rrcase rrnorun "a docker that could not run vouchryx's image" VXRUN="docker: Error response from daemon" VXRC=125
  rrcase rrnocont "a box where vouchryx is not running" VXCID=
  rrcase rrnoimg "a container whose image could not be read" VXIMG=
  rrcase rrenvaf "a container that runs with no agents file" \
    VXENV="VOUCHRYX_ISSUER=$OWN\nVOUCHRYX_WORKLOAD_ISSUERS=$WL\n"
  rrcase rrenvwl "a container that runs with another workload issuer line than .env names" \
    VXENV="VOUCHRYX_ISSUER=$OWN\nVOUCHRYX_AGENTS_FILE=/etc/vouchryx/agents\nVOUCHRYX_WORKLOAD_ISSUERS=https://vouchryx.third.example|$OWN|/etc/vouchryx/peer.jwks.json|peer\n"
  rrcase rrnoiss "a container with no issuer" \
    VXENV="VOUCHRYX_AGENTS_FILE=/etc/vouchryx/agents\nVOUCHRYX_WORKLOAD_ISSUERS=$WL\n"
  PRE="rm -f delegation/agents" rrcase rrnofile "a box whose agents file is gone"
  : >"$scratch/vxcalls-rrnopeer"
  run rrnopeer "$BASE" vx_registry_ok PATH="$VXB:$PATH" DC="$scratch/vxdc" VXCALLS="$scratch/vxcalls-rrnopeer" VXCID= VXIMG= VXENV= VXRUN= VXRC=1
  [ "$(rc rrnopeer)" = 0 ] || fail "D. rrnopeer: the registry check failed on a box with no peer, whose vouchryx reads no agents file"
  [ -s "$scratch/vxcalls-rrnopeer" ] && fail "D. rrnopeer: the registry check asked docker about a box with no peer: $(calls rrnopeer | head -1)"
  # An agents file of no agents is vouchryx's valid fail-closed state from v0.11.0 (issue #222): it starts, says the
  # grant refuses every agent and prints no `grant is open` line, which is not a failed reload.
  PRE="chmod u+w delegation/agents; : >delegation/agents" rr rrzero \
    VXRUN="vouchryx: the agents file /etc/vouchryx/agents enrols no agent, so the client_credentials grant refuses every agent\nvouchryx: listen tcp: address 65536: invalid port"
  [ "$(rc rrzero)" = 0 ] || fail "D. rrzero: the registry check failed on a vouchryx that starts with an agents file of no agents, its valid fail-closed state: $(out rrzero | head -1)"
  PRE="chmod u+w delegation/agents; : >delegation/agents" rrcase rrzerobad "an agents file of no agents that vouchryx still reads as enrolling an agent" \
    VXRUN="vouchryx: the client_credentials grant is open: 1 agent(s) enrolled, 1 workload issuer(s)"
fi

# ---- D, continued: compose and the installer's order for the receiving side (invariant 91) -----
if docker compose version >/dev/null 2>&1; then
  ddir="$scratch/dcfg"
  mkdir -p "$ddir"
  cp compose.yaml "$ddir/compose.yaml"
  grep -v '^[[:space:]]*#' compose.yaml | grep -o '\${[A-Z_]*:?' | tr -d '${:?' | sort -u | sed 's/$/=fake-not-a-secret/' >"$ddir/.env.none"
  cp "$ddir/.env.none" "$ddir/.env.peer"
  printf '%s\n' "VOUCHRYX_ISSUER=$OWN" "VOUCHRYX_WORKLOAD_ISSUERS='$PEER|$OWN|/etc/vouchryx/peer.jwks.json|peer'" \
    "VOUCHRYX_AGENTS_FILE=/etc/vouchryx/agents" >>"$ddir/.env.peer"
  dok=1
  for which in none peer; do
    docker compose --project-directory "$ddir" --env-file "$ddir/.env.$which" -f "$ddir/compose.yaml" \
        --profile '*' config --format json >"$ddir/$which.json" 2>"$ddir/err" \
      || { fail "D. docker compose config refused the compose file ($which): $(head -1 "$ddir/err")"; dok=0; }
  done
  if [ "$dok" = 1 ]; then
    python3 - "$ddir/none.json" "$ddir/peer.json" "$PEER|$OWN|/etc/vouchryx/peer.jwks.json|peer" <<'PY' || problems=$((problems + 1))
import json
import sys

none = json.load(open(sys.argv[1]))["services"]
peer = json.load(open(sys.argv[2]))["services"]
line = sys.argv[3]
problems = []
if "vouchryx" not in none:
    print("FAIL: D. the resolved configuration has no vouchryx service, so this gate measured NOTHING about the peer")
    sys.exit(1)


def env(cfg, var):
    return (cfg["vouchryx"].get("environment") or {}).get(var)


for var in ("VOUCHRYX_WORKLOAD_ISSUERS", "VOUCHRYX_AGENTS_FILE"):
    if env(none, var) not in ("",):
        problems.append("D. with no peer in .env, vouchryx's %s resolves to %r, not empty: a box with no peer must read as before" % (var, env(none, var)))
if env(peer, "VOUCHRYX_WORKLOAD_ISSUERS") != line:
    problems.append("D. vouchryx's VOUCHRYX_WORKLOAD_ISSUERS is not the .env line: %r" % env(peer, "VOUCHRYX_WORKLOAD_ISSUERS"))
if env(peer, "VOUCHRYX_AGENTS_FILE") != "/etc/vouchryx/agents":
    problems.append("D. vouchryx's VOUCHRYX_AGENTS_FILE is not the .env line: %r" % env(peer, "VOUCHRYX_AGENTS_FILE"))
mounts = [v for v in (none["vouchryx"].get("volumes") or []) if v.get("type") == "bind" and v.get("target") == "/etc/vouchryx"]
if len(mounts) != 1 or not str(mounts[0].get("source", "")).endswith("/delegation") or not mounts[0].get("read_only"):
    problems.append("D. vouchryx does not mount ./delegation read only at /etc/vouchryx, where the agents file and the peer's key set are read: %r" % mounts)
for name, svc in none.items():
    if name == "vouchryx":
        continue
    for v in svc.get("volumes") or []:
        if v.get("type") == "bind" and str(v.get("source", "")).endswith("/delegation"):
            problems.append("D. %s mounts ./delegation, which holds vouchryx's signing key and its agent registry" % name)
for p in problems:
    print("FAIL: " + p)
sys.exit(1 if problems else 0)
PY
  fi
fi
# ---- D, vouchryx's own parser over the files a run stages (CLAUDE.md invariant 91) ---------------
# The shell rules above are a copy of vouchryx's grammar, and a copy drifts. So the pinned vouchryx
# image reads what vx_peer_apply staged, in a throwaway container with no network, before anything is
# put in place: a file vouchryx would refuse never reaches the running one. Needs Docker; CI has it.
VXIMG="$(awk '/^  vouchryx:$/{s=1;next} s&&/^  [^ ]/{s=0} s&&/^    image: /{print;exit}' compose.yaml | sed -E 's/.*:-([^}]*)\}.*/\1/')"
if [ -z "${BLOCK:-}" ]; then :
elif ! docker info >/dev/null 2>&1; then
  fail "D. no Docker here, so vouchryx's own parser never read the files a run stages: this gate measured NOTHING of that (CI runs it)"
elif [ -z "$VXIMG" ]; then
  fail "D. compose.yaml names no vouchryx image, so this gate measured NOTHING with vouchryx's own parser"
else
  DK=(HOME="$HOME")
  [ -z "${DOCKER_HOST:-}" ] || DK+=(DOCKER_HOST="$DOCKER_HOST")
  PPA='vx_issuer_resolve && vx_issuer_apply && vx_env_set VOUCHRYX_AGENTS "'"$ENR"'" && vx_peer_apply'
  PPC=' && vx_peer_parse_check "'"$VXIMG"'"'
  pp() { # NAME TAMPER: stage, run TAMPER over the staged files, then vouchryx's own parser
    run "$1" "$BASE" "$PPA && cd \"\$STACK_DIR/delegation\" && { $2; } && cd - >/dev/null$PPC" AGENT_TOKENS_ON=1 "${DK[@]}" \
      VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$SPEC" VOUCHRYX_PEER_BUDGET_USD=25
  }
  pp ppgood ':'
  expect_ok ppgood "vouchryx's own parser over the files a good run stages"
  pp ppupper "chmod u+w agents.next && sed 's#peer.$TD/two#peer.$TD/Two#' agents.next >a && cat a >agents.next && rm a"
  expect_die ppupper "a staged agents file vouchryx refuses (an upper-case local id)" 'vouchryx itself'
  noecho ppupper "$(printf 'a%.0s' $(seq 1 64))"
  [ -e "$scratch/box-ppupper/delegation/agents" ] && fail "D. ppupper: a staged agents file vouchryx refused was still put in place"
  grep -qE '^VOUCHRYX_(PEER_ISSUER|WORKLOAD_ISSUERS|AGENTS_FILE|PEER_JWKS_SHA256)=' "$scratch/box-ppupper/.env" \
    && fail "D. ppupper: .env took the peer although vouchryx refused its files, so .env and the files disagree"
  # vouchryx quotes a malformed digest back in its refusal: the reason printed must not carry it.
  pp ppdigest "chmod u+w agents.next && sed '1s#sha256:\\([0-9a-f]*\\)#sha256:\\1b#' agents.next >a && cat a >agents.next && rm a"
  expect_die ppdigest "a staged agents file whose own digest vouchryx refuses and quotes back" 'vouchryx itself'
  noecho ppdigest "$(printf 'a%.0s' $(seq 1 64))"
  pp ppkid "chmod u+w peer.jwks.next && cat '$J/nokid.json' >peer.jwks.next"
  expect_die ppkid "a staged key set vouchryx refuses (a key with no kid)" 'vouchryx itself'
  pp ppurl "chmod u+w agents.next && sed 's#workload:$PEER#workload:$PEER/%zz#' agents.next >a && cat a >agents.next && rm a"
  expect_die ppurl "a staged workload issuer vouchryx cannot parse ('%zz')" 'vouchryx itself'
fi
for c in "VX_PEER_JWKS_PATH='/etc/vouchryx/peer.jwks.json'" "VX_AGENTS_PATH='/etc/vouchryx/agents'"; do
  grep -qxF "$c" install.sh || fail "D. install.sh does not carry $c, the path inside the ./delegation mount this gate checks"
done
l_pap="$(line_of '^vx_peer_apply$')"
if [ -z "$l_pap" ]; then fail "D. install.sh never calls vx_peer_apply, so a peer never reaches vouchryx"
elif [ -z "$l_ata" ] || [ "$l_pap" -lt "$l_ata" ]; then fail "D. vx_peer_apply runs before agent_tokens_apply, which writes the enrolled agent it moves into the agents file"
elif [ -z "$l_chk" ] || [ "$l_pap" -gt "$l_chk" ]; then fail "D. vx_peer_apply runs after the startup check, so the check judges a box the run has not finished"
fi
# With no vouchryx image resolved, a peer stops the run rather than skipping vouchryx's own read.
if [ -n "${BLOCK:-}" ]; then
  run ppnoimg "$BASE" 'vx_issuer_resolve && vx_issuer_apply && vx_env_set VOUCHRYX_AGENTS "'"$ENR"'" && vx_peer_apply && vx_peer_parse_check ""' \
    AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$SPEC" VOUCHRYX_PEER_BUDGET_USD=25
  expect_die ppnoimg "a peer with no vouchryx image resolved to read its staged files" 'no vouchryx image'
fi
grep -qxF 'if [ "${DELEGATION_ON:-0}" = 1 ]; then VX_PARSE_IMAGE="$(compose_image vouchryx --profile delegation)"; fi' install.sh \
  || fail "D. install.sh does not resolve vouchryx's own image (VX_PARSE_IMAGE) under the delegation profile for the read of a peer's staged files"
grep -qxF 'vx_peer_parse_check "$VX_PARSE_IMAGE"' install.sh \
  || fail "D. install.sh does not hand vx_peer_parse_check the vouchryx image it resolved (VX_PARSE_IMAGE)"
# The peer's files are staged, read by vouchryx's own image, put in place, then checked: after the
# images are pulled (3c) and before the first up.
l_pull="$(line_of '^# ---- 3c\. the images, pulled')"
l_ppc="$(line_of '^vx_peer_parse_check ')"
l_pcm="$(line_of '^vx_peer_commit$')"
l_pck="$(line_of '^vx_peer_check$')"
if [ -z "$l_ppc" ] || [ -z "$l_pcm" ] || [ -z "$l_pck" ]; then
  fail "D. install.sh does not call vx_peer_parse_check, vx_peer_commit and vx_peer_check: the peer's files reach vouchryx unread by vouchryx's own parser"
elif [ -z "$l_pull" ] || [ "$l_ppc" -lt "$l_pull" ]; then fail "D. vx_peer_parse_check runs before section 3c pulls vouchryx's image"
elif [ "$l_pcm" -lt "$l_ppc" ]; then fail "D. vx_peer_commit puts the peer's files in place before vouchryx's own parser read them"
elif [ "$l_pck" -lt "$l_pcm" ]; then fail "D. vx_peer_check runs before vx_peer_commit, so it judges the files of the last run"
elif [ -z "$l_up" ] || [ "$l_pck" -gt "$l_up" ]; then fail "D. the peer's files are checked after the first 'up -d'"
fi
SC="$(sed -n '/^stack_checks() {$/,/^# ---- status: /p' install.sh)"
grep -qE '^[[:space:]]*vx_check "[^"]*" vx_peer_check$' <<<"$SC" \
  || fail "D. stack_checks has no vx_check that runs vx_peer_check, so status says nothing (or no reason) of a peer vouchryx would refuse"
grep -qE '^[[:space:]]*install_only check "[^"]*" "vx_hup"$' <<<"$SC" \
  || fail "D. stack_checks does not make vouchryx read its files again before the registry check (install only)"
grep -qE '^[[:space:]]*check "[^"]*" "vx_registry_ok"$' <<<"$SC" \
  || fail "D. stack_checks has no check that vouchryx takes the agents file and the peer's key set, so a refused re-read keeps the old registry while every check is green"
grep -qE 'vx_reload_ok' <<<"$SC" \
  && fail "D. stack_checks still reads vouchryx's log for its registry (vx_reload_ok), which a rotation empties"
grep -qE 'logs' <<<"$(sed -n '/^vx_registry_ok() {/,/^}$/p;/^vx_registry_read() {/,/^}$/p;/^vx_hup() {/,/^}$/p' install.sh)" \
  && fail "D. vx_registry_ok, vx_registry_read or vx_hup reads a log, so status and the install depend on a log a rotation empties"
grep -q '\$to docker run' <<<"$(sed -n '/^vx_registry_read() {/,/^}$/p' install.sh)" \
  || fail "D. vx_registry_read runs docker with no time bound, so a vouchryx that could listen would keep an install and status waiting for ever"
grep -q 'vx_registry_says "\$want" "\$out"' <<<"$(sed -n '/^vx_peer_parse_check() {$/,/^}$/p' install.sh)" \
  || fail "D. vx_peer_parse_check does not read vouchryx's words through vx_registry_says, so it does not know an agents file of no agents"
grep -qE '^[[:space:]]*\[ -z "\$\{VX_PEER_BUDGET:-\}" \] \|\| printf .*"id": "peer".*"budget_usd_month": %s.* "\$VX_PEER_BUDGET"$' <<<"$(sed -n '/^mint_prepare() {$/,/^}$/p' install.sh)" \
  || fail "D. the identity map this installer mints gives unit peer no budget_usd_month from VOUCHRYX_PEER_BUDGET_USD, so a peer's agents spend here with no unit limit"
l_rb="$(line_of '^# vouchryx-read: begin$')"
l_sc="$(line_of '^stack_checks\(\) \{$')"
{ [ -n "$l_rb" ] && [ -n "$l_sc" ] && [ "$l_rb" -lt "$l_sc" ]; } \
  || fail "D. the '# vouchryx-read:' block is not defined before stack_checks, so status (which runs before the rest of install.sh is read) has no vx_peer_check"

if [ "$problems" -gt 0 ]; then
  echo
  echo "$problems problem(s). See CLAUDE.md invariants 88 and 91."
  exit 1
fi
echo "OK: vouchryx issues as this site's own issuer, the gateway, the broker and wardryx trust exactly that issuer, a site with a peer has an issuer of its own, and a peer's agents come in only bound to it."
