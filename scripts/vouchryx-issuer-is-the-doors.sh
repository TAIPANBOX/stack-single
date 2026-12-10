#!/usr/bin/env bash
#
# Enforces CLAUDE.md invariant 88: this site's vouchryx issuer is its own, and it is the
# issuer every door trusts.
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
# It refuses to report OK when compose.yaml, docker compose, any of the four services,
# install.sh or the block is missing.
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
BLOCK="$(sed -n '/^# vouchryx-issuer: begin$/,/^# vouchryx-issuer: end$/p' install.sh)"
if [ -z "$BLOCK" ]; then
  fail "C. install.sh has no '# vouchryx-issuer: begin' .. 'end' block, so this gate measured NOTHING of it"
else
  printf '%s\n' "$BLOCK" >"$scratch/block.sh"
  # run NAME ENVFILE_CONTENT FUNCTION [VAR=VALUE ...]: run FUNCTION in a scratch STACK_DIR
  # whose .env holds ENVFILE_CONTENT (none when it is "-"), with die and note as stubs.
  # Prints the exit code, then what was said, then the .env afterwards.
  run() {
    local name="$1" content="$2" fn="$3" box="$scratch/box-$1"
    shift 3
    rm -rf "$box"
    mkdir -p "$box"
    [ "$content" = "-" ] || printf '%s' "$content" >"$box/.env"
    env -i PATH="$PATH" STACK_DIR="$box" "$@" bash -c '
      die() { printf "DIE: %s\n" "$*"; exit 3; }
      note() { printf "NOTE: %s\n" "$*"; }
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

  # The receiving side's settings belong to the cluster launcher.
  for v in VOUCHRYX_PEER_ISSUER VOUCHRYX_PEER_JWKS_FILE VOUCHRYX_PEER_AGENTS; do
    run "recv-$v" "X='1'"$'\n' "$RA" AGENT_TOKENS_ON=1 VOUCHRYX_ISSUER="$OWN" "$v=x"
    expect_die "recv-$v" "$v" 'cluster launcher'
  done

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
fi

if [ "$problems" -gt 0 ]; then
  echo
  echo "$problems problem(s). See CLAUDE.md invariant 88."
  exit 1
fi
echo "OK: vouchryx issues as this site's own issuer, the gateway, the broker and wardryx trust exactly that issuer, and a site with a peer has an issuer of its own."
