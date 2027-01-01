#!/usr/bin/env bash
#
# Enforces the other half of the delegation plane's own invariant: the
# signing key and the revocation key are generated once and REUSED on a
# re-run, never regenerated and never dropped. Installer second-run faults
# are a known class in this estate (see the `installer-second-run-faults`
# lore this repository's own CLAUDE.md invariant 2 names): a key that gets a
# fresh value on every run silently invalidates every token already issued
# and every revocation already recorded under the old one.
#
# WHAT THIS DOES
#
# The exact slice of install.sh from its `add_env_default VOUCHRYX_REVOKE_KEYS`
# line (VOUCHRYX_REVOKE_KEYS is generated unconditionally, like every other
# opt-in plane's own key, so it sits just above the delegation section proper)
# through the `# ---- 3c. the images, pulled` marker is sourced TWICE in a
# scratch directory, with `docker` and `chown` stubbed so nothing here needs
# root or the network, and WITH_DELEGATION=1 WITH_DELEGATION_DEMO_ISSUER=1 so
# both keys are actually minted on the first run. Between the two runs:
#
#   - signing.pem and idp.pem must be byte-identical (their sha256 unchanged)
#   - VOUCHRYX_REVOKE_KEYS in .env must be the same value both times
#   - VOUCHRYX_TRUSTED_ISSUERS in .env must be the same value both times
#
# AND THE ORIGIN IT MINTS FOLLOWS THE BIND THE BOX HAS
#
# A third run, in a box of its own, starts from a `.env` that already names a
# GATEWAY_BIND (192.168.1.10) while the run itself was given none (so its own
# default, loopback, is what the top of install.sh computed the probe from). The
# slice's `. ./.env` is what tells it the real bind, and the origin the gateway
# is told to check a hand-off proof against, TOKENFUSE_DELEGATION_URL, has to be
# built from that one. Minted from the stale probe it would name loopback on a
# gateway published on one other address (CLAUDE.md invariant 11).
#
# AND THE IMAGE THAT MINTS IS CHECKED FIRST
#
# The key generator runs before section 3c, so docker would pull its image there
# with nobody asking who signed it. A fourth run has the signature refused, and
# no key may be minted by that image (CLAUDE.md invariant 44). The same on a build from source, which
# does not build vouchryx, and with an image from another registry that is not on the box.
#
# AND IT REFUSES TO REPORT OK ON NOTHING
#
# The slice's own anchors moved, or the stub docker was never invoked on the
# first run at all (nothing was minted, so "unchanged" would be vacuously
# true), or install.sh has no `# gateway-probe:` block or no `# gen:` block to
# run the slice with: each is reported and fails.
set -uo pipefail
umask 022   # a .env its group can write is refused (CLAUDE.md invariant 101)
cd "$(dirname "$0")/.." || exit 1

start=$(grep -n 'add_env_default VOUCHRYX_REVOKE_KEYS' install.sh | head -1 | cut -d: -f1)
end=$(grep -n '^# ---- 3c\. the images, pulled' install.sh | head -1 | cut -d: -f1)
if [ -z "$start" ] || [ -z "$end" ] || [ "$end" -le "$start" ]; then
  echo "FAIL: the delegation section's own anchors (the add_env_default"
  echo "      VOUCHRYX_REVOKE_KEYS line ... # ---- 3c. the images, pulled) are not"
  echo "      both in install.sh, so this gate measured NOTHING."
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sed -n "${start},$((end - 1))p" install.sh >"$work/slice.sh"
# What the top of install.sh does with GATEWAY_BIND, lifted so the slice runs with
# the same function the real run has (the slice calls it after `. ./.env`).
sed -n '/^# gateway-probe: begin$/,/^# gateway-probe: end$/p' install.sh >"$work/probe.sh"
# And what reads .env as text before the slice sources it (CLAUDE.md invariant 101).
sed -n '/^# env-judge: begin$/,/^# env-judge: end$/p' install.sh >>"$work/probe.sh"
# What makes custody's roots stands above the commands, beside the `secrets` command that makes new ones (invariant 100).
sed -n '/^keyryx_root_key() {/,/^}$/p; /^# record-signer: begin$/,/^# record-signer: end$/p; /^# keyryx-prepare: begin$/,/^# keyryx-prepare: end$/p' install.sh >>"$work/probe.sh"
if ! grep -q '^gateway_probe_resolve()' "$work/probe.sh"; then
  echo "FAIL: install.sh has no '# gateway-probe: begin' .. 'end' block defining"
  echo "      gateway_probe_resolve, so the slice cannot be run as the real script runs it"
  echo "      and this gate measured NOTHING."
  exit 1
fi

# install.sh's secret generator, lifted the same way, so the slice mints with
# the function the real run has rather than a copy that can drift from it.
sed -n '/^# gen: begin$/,/^# gen: end$/p' install.sh >"$work/gen.sh"
if ! grep -q '^gen()' "$work/gen.sh"; then
  echo "FAIL: install.sh has no '# gen: begin' .. 'end' block defining gen, so the"
  echo "      slice cannot mint its keys as the real script does and this gate"
  echo "      measured NOTHING."
  exit 1
fi

# This site's vouchryx issuer (CLAUDE.md invariant 88): the slice writes the gateway's issuer
# from it and checks every door against it before anything starts, so the block is lifted too.
sed -n '/^# env-read: begin$/,/^# env-read: end$/p; /^# vouchryx-read: begin$/,/^# vouchryx-read: end$/p; /^# vouchryx-issuer: begin$/,/^# vouchryx-issuer: end$/p' install.sh >"$work/vx.sh"
if ! grep -q '^vx_issuer_resolve()' "$work/vx.sh"; then
  echo "FAIL: install.sh has no '# vouchryx-issuer: begin' .. 'end' block, so the slice"
  echo "      cannot resolve the issuer it writes and this gate measured NOTHING."
  exit 1
fi

# The rule for an image from another registry (CLAUDE.md invariant 44), run as it is.
sed -n '/^# env-read: begin$/,/^# env-read: end$/p; /^# image-verify: begin$/,/^# image-verify: end$/p; /^# local-images: begin$/,/^# local-images: end$/p' install.sh >"$work/images.sh"
if ! grep -q '^image_outside()' "$work/images.sh"; then
  echo "FAIL: install.sh has no image-verify block defining image_outside, so what mints the keys"
  echo "      measured NOTHING."
  exit 1
fi

mkdir -p "$work/bin"
# A stub docker that understands only the one shape the slice actually runs:
# `docker run --rm --user 0:0 -v <host>:/out --entrypoint vouchryx-demo <image>
# keygen -out /out/<prefix> [-kid <kid>]`. It mints believable stand-ins for
# vouchryx-demo's own output (a 0600 "private key" file and a "public JWKS"
# file) rather than pulling a real image, which is the whole point of a gate
# that needs no network and no root.
cat >"$work/bin/docker" <<'EOF'
#!/usr/bin/env bash
# No image is on this box: what the slice runs, it would pull.
if [ "${1:-} ${2:-}" = "image inspect" ]; then exit 1; fi
if [ "${1:-}" != run ]; then exit 0; fi
shift
hostdir=""
prefix=""
prev=""
for a in "$@"; do
  case "$prev" in
    -v) hostdir="${a%%:*}" ;;
    -out) prefix="${a#/out/}" ;;
  esac
  prev="$a"
done
[ -n "$hostdir" ] && [ -n "$prefix" ] || exit 1
# A fresh value every invocation, on purpose: a REAL keygen mints a fresh key
# every time it runs too, and the whole point of "reused on a re-run" is that
# install.sh must not let a second invocation happen at all when the file is
# already there. A stub that wrote the same bytes every time would pass this
# gate even with the `[ ! -f ... ]` guard removed entirely.
printf 'stub private key %s %s\n' "$(date +%s%N)" "$RANDOM$RANDOM" >"$hostdir/$prefix.pem"
chmod 600 "$hostdir/$prefix.pem"
printf '{"keys":[],"minted":"%s"}\n' "$(date +%s%N)" >"$hostdir/$prefix.jwks.json"
EOF
# chown to a uid this test does not have permission for on most machines;
# a no-op stub is the same trade apt-never-removes-docker.sh already makes
# for privileged operations it does not need to actually perform to prove the
# SHELL LOGIC around them.
cat >"$work/bin/chown" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$work/bin/docker" "$work/bin/chown"

cat >"$work/run.sh" <<'EOF'
set -euo pipefail
say()  { :; }
note() { :; }
die()  { printf 'die: %s\n' "$*" >&2; exit 1; }
. "$5"
# The signature check is images-are-verified.sh's subject. Here it passes, or refuses when told to.
cosign_install() { :; }
# The names of local builds are that gate's subject too.
local_images_settle() { :; }
image_verify() { [ -z "${STUB_VERIFY_FAILS:-}" ] || die "no signature"; }
# install.sh's own gen, lifted ($3), so the secrets here are minted the way
# the real run mints them and nothing reads /dev/urandom without a bound (an
# unbounded tr never exits on macOS when SIGPIPE is ignored, as under git's
# pre-push hook).
. "$3"
sq_() { printf "'%s'" "${1:-}"; }
add_env_default() {
  grep -q "^${1}=" .env 2>/dev/null && return 0
  printf '%s=%s\n' "$1" "$2" >>.env
}
identity_env_set() {
  { grep -v "^${1}=" .env || true; } >.env.tmp
  printf "%s='%s'\n" "$1" "$2" >>.env.tmp
  mv -f .env.tmp .env
}
# As the top of install.sh has it: the run's own bind (its default), the probe
# worked out from it. $2 is the lifted gateway-probe block.
GATEWAY_BIND="${GATEWAY_BIND:-127.0.0.1}"
. "$2"
gateway_probe_resolve
BUILD_FROM_SOURCE="${STUB_BUILD:-}"
WITH_DELEGATION=1
DELEGATION_ON=1
WITH_DELEGATION_DEMO_ISSUER=1
STACK_DIR="$PWD"
if [ -s .env ] && [ -z "${NO_PRESOURCE:-}" ]; then
  # shellcheck disable=SC1091
  . ./.env
fi
. "$4"
vx_issuer_resolve
. "$1"
EOF

sandbox="$work/box"
mkdir -p "$sandbox"
cd "$sandbox" || exit 1
printf 'WG_ENDPOINT_HOST=192.0.2.1\n' >.env

run_once() {
  PATH="$work/bin:$PATH" bash "$work/run.sh" "$work/slice.sh" "$work/probe.sh" "$work/gen.sh" "$work/vx.sh" "$work/images.sh"
}

if ! run_once >"$work/run1.log" 2>&1; then
  echo "FAIL: the first run of the delegation slice did not complete:"
  sed 's/^/      /' "$work/run1.log"
  exit 1
fi
[ -f delegation/signing.pem ] && [ -f delegation/idp.pem ] || {
  echo "FAIL: after the first run, delegation/signing.pem and delegation/idp.pem should both"
  echo "      exist (WITH_DELEGATION_DEMO_ISSUER=1 mints both), so this gate measured NOTHING"
  echo "      about reuse: there was nothing minted to prove unchanged."
  exit 1
}
sig1="$(sha256sum delegation/signing.pem | cut -d' ' -f1)"
idp1="$(sha256sum delegation/idp.pem | cut -d' ' -f1)"
revoke1="$(sed -n 's/^VOUCHRYX_REVOKE_KEYS=//p' .env | head -1)"
trusted1="$(sed -n 's/^VOUCHRYX_TRUSTED_ISSUERS=//p' .env | head -1)"
[ -n "$revoke1" ] || { echo "FAIL: .env has no VOUCHRYX_REVOKE_KEYS after the first run, so this measured NOTHING"; exit 1; }

if ! run_once >"$work/run2.log" 2>&1; then
  echo "FAIL: the second run of the delegation slice did not complete:"
  sed 's/^/      /' "$work/run2.log"
  exit 1
fi
sig2="$(sha256sum delegation/signing.pem | cut -d' ' -f1)"
idp2="$(sha256sum delegation/idp.pem | cut -d' ' -f1)"
revoke2="$(sed -n 's/^VOUCHRYX_REVOKE_KEYS=//p' .env | head -1)"
trusted2="$(sed -n 's/^VOUCHRYX_TRUSTED_ISSUERS=//p' .env | head -1)"

problems=0
if [ "$sig1" != "$sig2" ]; then
  echo "FAIL: signing.pem changed between the first and second run: a re-run regenerated the signing key"
  problems=$((problems + 1))
fi
if [ "$idp1" != "$idp2" ]; then
  echo "FAIL: idp.pem changed between the first and second run: a re-run regenerated the demo issuer key"
  problems=$((problems + 1))
fi
if [ "$revoke1" != "$revoke2" ]; then
  echo "FAIL: VOUCHRYX_REVOKE_KEYS changed between the first and second run: a re-run rotated the revocation key, which orphans every revocation already recorded under the old one"
  problems=$((problems + 1))
fi
if [ "$trusted1" != "$trusted2" ]; then
  echo "FAIL: VOUCHRYX_TRUSTED_ISSUERS changed between the first and second run"
  problems=$((problems + 1))
fi

# The origin minted from the bind the box has. A box of its own: a `.env` that
# names GATEWAY_BIND, a run that was given none and does NOT pre-source it, so
# the only thing that can tell the slice the real bind is its own `. ./.env`.
sandbox3="$work/box3"
mkdir -p "$sandbox3"
cd "$sandbox3" || exit 1
printf 'GATEWAY_BIND=192.168.1.10\nWG_ENDPOINT_HOST=192.0.2.1\n' >.env
if ! env -u GATEWAY_BIND NO_PRESOURCE=1 PATH="$work/bin:$PATH" bash "$work/run.sh" "$work/slice.sh" "$work/probe.sh" "$work/gen.sh" "$work/vx.sh" "$work/images.sh" >"$work/run3.log" 2>&1; then
  echo "FAIL: the delegation slice did not complete on a box whose .env names its bind:"
  sed 's/^/      /' "$work/run3.log"
  exit 1
fi
url3="$(sed -n 's/^TOKENFUSE_DELEGATION_URL=//p' .env | head -1)"
if [ -z "$url3" ]; then
  echo "FAIL: .env has no TOKENFUSE_DELEGATION_URL after the run, so this measured NOTHING about the origin"
  exit 1
fi
if [ "$url3" != "http://192.168.1.10:4100" ]; then
  echo "FAIL: TOKENFUSE_DELEGATION_URL was minted as $url3 on a box whose .env says GATEWAY_BIND=192.168.1.10:"
  echo "      the probe was not recomputed after the slice read .env, so a hand-off proof would be"
  echo "      checked against an origin the gateway is not published on"
  problems=$((problems + 1))
fi

# The image that mints is checked before it runs. A box of its own for each refusal.
refused() { # N, WHAT, the refusal's words, env assignments
  local n="$1" what="$2" words="$3"
  shift 3
  mkdir -p "$work/box$n"
  cd "$work/box$n" || exit 1
  printf 'WG_ENDPOINT_HOST=192.0.2.1\n' >.env
  if (export "$@"; run_once) >"$work/run$n.log" 2>&1; then
    echo "FAIL: the delegation slice went on after $what"
    problems=$((problems + 1))
  elif ! grep -qF "$words" "$work/run$n.log"; then
    echo "FAIL: run $n stopped before the image was judged, so this measured NOTHING about $what"
    problems=$((problems + 1))
  fi
  if [ -e delegation/signing.pem ] || [ -e delegation/idp.pem ]; then
    echo "FAIL: a key was minted after $what"
    problems=$((problems + 1))
  fi
}
refused 4 "the signature of the image that mints its keys was refused" "no signature" STUB_VERIFY_FAILS=1
refused 5 "an image from another registry, not on the box, was named to mint" "is not on this box" VOUCHRYX_IMAGE=registry.example/x
refused 6 "that signature was refused on a build from source" "no signature" STUB_VERIFY_FAILS=1 STUB_BUILD=1

if [ "$problems" -gt 0 ]; then
  echo
  echo "$problems problem(s). See CLAUDE.md invariants 15, 11 and 44."
  exit 1
fi

echo "OK: signing.pem, idp.pem, VOUCHRYX_REVOKE_KEYS and VOUCHRYX_TRUSTED_ISSUERS are all"
echo "    unchanged across a second run of the delegation section, and its origin follows the bind in .env,"
echo "    and no key is minted by an image whose signature was refused."
