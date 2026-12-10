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
BLOCK="$(sed -n '/^# vouchryx-issuer: begin$/,/^# vouchryx-issuer: end$/p' install.sh)"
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
  BASE="RECORD_TRUST_DOMAIN='$TD'"$'\n'"VOUCHRYX_ISSUER='$OWN'"$'\n'
  # agent_tokens_apply writes the enrolled line on every run with agent tokens on; the peer's
  # apply runs after it and moves that line into the agents file.
  RP='vx_issuer_resolve && vx_issuer_apply && vx_env_set VOUCHRYX_AGENTS "'"$ENR"'" && vx_peer_apply'
  afile() { cat "$scratch/box-$1/delegation/agents" 2>/dev/null; }
  noecho() { grep -qF -- "$2" <<<"$(out "$1")" && fail "D. $1: the refused value was printed back"; }
  untouched() {
    grep -q '^VOUCHRYX_PEER_ISSUER=\|^VOUCHRYX_WORKLOAD_ISSUERS=\|^VOUCHRYX_AGENTS_FILE=' <<<"$(envf "$1")" \
      && fail "D. $1: a refused peer still reached .env"
    [ -e "$scratch/box-$1/delegation/agents" ] && fail "D. $1: a refused peer still wrote the agents file"
  }

  # A peer, its key set and two agents: the workload line, the agents file and the audience.
  run pgood "$BASE" "$RP && vx_doors_issuer_check && printf 'AUD=%s\n' \"\$VX_PEER_AUDIENCE\"" AGENT_TOKENS_ON=1 \
    VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json" VOUCHRYX_PEER_AGENTS="$SPEC"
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

  # Refused before anything is written, the value never printed.
  run pdefault "RECORD_TRUST_DOMAIN='$TD'"$'\n' "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die pdefault "a peer beside the default issuer" 'issuer of its own'; untouched pdefault
  run pself "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$OWN/" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die pself "a peer that is this site's own issuer" "this site's own"; untouched pself
  run pshared "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$DEFAULT" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
  expect_die pshared "a peer that is the default issuer" 'every site of this estate starts with'; untouched pshared
  i=0
  for bad in "$PEER|x" "$PEER#frag" "$PEER'" "$PEER\"" "$PEER"$'\n'"VOUCHRYX_AGENTS=x" "$PEER,https://evil.example" \
      'ftp://vouchryx.cloud.example' 'https://Vouchryx.Cloud.example' 'https://u:p@vouchryx.cloud.example' "$PEER?a=1" "$PEER/\$(id)"; do
    i=$((i + 1))
    run "pbad$i" "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$bad" VOUCHRYX_PEER_JWKS_FILE="$J/good.json"
    expect_die "pbad$i" "the malformed peer issuer '$bad'" 'VOUCHRYX_PEER_ISSUER'; noecho "pbad$i" "$bad"; untouched "pbad$i"
  done
  run pnojwks "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER"
  expect_die pnojwks "a peer with no key set" 'needs VOUCHRYX_PEER_JWKS_FILE'; untouched pnojwks
  for k in junk nokeys empty private sym big bin dir missing; do
    case "$k" in
      junk) why='not one JSON object' ;; nokeys) why='no "keys" list' ;; empty) why='holds no key' ;;
      private|sym) why='private or symmetric' ;; big) why='64 KiB' ;; bin) why='not text' ;; *) why='not a readable regular file' ;;
    esac
    run "pj$k" "$BASE" "$RP" AGENT_TOKENS_ON=1 VOUCHRYX_PEER_ISSUER="$PEER" VOUCHRYX_PEER_JWKS_FILE="$J/$k.json"
    expect_die "pj$k" "a peer key set that is $k" "$why"; untouched "pj$k"
  done
  noecho pjprivate 'secret-scalar'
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
  pa pa13 "agent://peer.$TD/=$S1" "a name of letters"
  pa pa14 "agent://peer.$TD/x y=$S1" "a name of letters"
  pa pa15 "agent://peer.$TD/x=agent://Forge.example/agents/a" "is not an agent id"
  PRE="sed 's#^VOUCHRYX_PEER_AGENTS=.*#VOUCHRYX_PEER_AGENTS=\x27agent://peer.$TD/x=nope\x27#' .env >e && cat e >.env && rm e" \
    run pakept "@pgood" "$RP" AGENT_TOKENS_ON=1
  expect_die pakept "malformed peer agents kept in .env" 'VOUCHRYX_PEER_AGENTS'

  # The check at start and in status, on what an earlier run left, tampered.
  chk() { PRE="$2" run "$1" "@pgood" vx_doors_issuer_check; expect_die "$1" "$3" "$4"; PRE="$2" run "$1-status" "@pgood" vx_peer_check; expect_die "$1-status" "$3 (status)" "$4"; }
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
  chk chkjpriv "rm -f delegation/peer.jwks.json && cp '$J/private.json' delegation/peer.jwks.json" "a key set copy with a private member" 'private or symmetric'
  chk chktwice "printf '%s\n' \"VOUCHRYX_PEER_ISSUER='https://vouchryx.third.example'\" >>.env" "two VOUCHRYX_PEER_ISSUER lines" 'more than once'
  chk chktrusted "printf '%s\n' \"VOUCHRYX_TRUSTED_ISSUERS='$PEER|x|/etc/vouchryx/idp.jwks.json'\" >>.env" \
    "a peer that is also a trusted issuer" 'VOUCHRYX_TRUSTED_ISSUERS'
  chk chkorphan "grep -v '^VOUCHRYX_PEER_ISSUER=' .env >e && cat e >.env && rm e" "a workload line and an agents file with no peer" 'no VOUCHRYX_PEER_ISSUER'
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
for c in "VX_PEER_JWKS_PATH='/etc/vouchryx/peer.jwks.json'" "VX_AGENTS_PATH='/etc/vouchryx/agents'"; do
  grep -qxF "$c" install.sh || fail "D. install.sh does not carry $c, the path inside the ./delegation mount this gate checks"
done
l_pap="$(line_of '^vx_peer_apply$')"
if [ -z "$l_pap" ]; then fail "D. install.sh never calls vx_peer_apply, so a peer never reaches vouchryx"
elif [ -z "$l_ata" ] || [ "$l_pap" -lt "$l_ata" ]; then fail "D. vx_peer_apply runs before agent_tokens_apply, which writes the enrolled agent it moves into the agents file"
elif [ -z "$l_chk" ] || [ "$l_pap" -gt "$l_chk" ]; then fail "D. vx_peer_apply runs after the startup check, so the check judges a box the run has not finished"
fi
grep -qE '^[[:space:]]+vx_peer_check$' <<<"$(sed -n '/^vx_doors_issuer_check() {$/,/^}$/p' install.sh)" \
  || fail "D. vx_doors_issuer_check does not call vx_peer_check: a peer vouchryx would refuse is not stopped before the start"
grep -qE '^[[:space:]]*check "[^"]*" "vx_peer_check"$' <<<"$(sed -n '/^stack_checks() {$/,/^# ---- status: /p' install.sh)" \
  || fail "D. stack_checks has no check that runs vx_peer_check, so status says nothing of a peer vouchryx would refuse"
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
