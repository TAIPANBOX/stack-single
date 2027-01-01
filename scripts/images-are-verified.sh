#!/usr/bin/env bash
#
# Enforces invariant 44 of CLAUDE.md, the part that needs a run: every image of
# ours that the installer or compose can pull is checked against the release
# workflow of ITS OWN repository before it is pulled, an image nothing here maps
# to a signer is refused, a signature that does not check stops the install
# before the stack starts, and the cosign binary that does the checking is run only when its
# bytes match a SHA-256 pinned in install.sh.
#
# WHY
#
# A pinned digest says which bytes a box runs. It does not say who built them.
# The TAIPANBOX release workflows sign each image by digest with the job's
# GitHub OIDC identity, so the question "was this built by one of our release
# workflows" has an answer the installer can check before it starts anything.
# Until this gate existed no launcher checked it (the review's F-016).
#
# And "one of ours" is too wide a question. One identity for the whole account let
# the release workflow of any repository sign for any image name, so the right to
# release the smallest tool was the right to supply the gateway. Each image name
# is held to its own repository instead, the rule stack-k8s's admission policy
# (policy/image-policy.yaml) already keeps.
#
# WHAT THIS CHECKS
#
#   A. THE PINS, read from install.sh's `# image-verify: begin` .. `end` block.
#      The cosign version and the two SHA-256 values for the release binary are
#      the ones the release's own cosign_checksums.txt holds, and that file is
#      signed by the sigstore release identity (checked on 2026-10-19; see the
#      report). The signers are one table, image name to repository and workflow
#      file, equal to the second copy held here, and the issuer is GitHub's OIDC
#      issuer. A verify call that adds
#      --insecure-ignore-tlog or --insecure-ignore-sct, or that skips the check
#      with `|| true`, is a fault.
#   B. THE ORDER, in section 3c: the call to image_verify sits inside the
#      `ghcr.io/*)` branch of the pull loop, comes before `docker pull -q` for
#      the same image, and section 5 (`docker compose up`) comes after both. A
#      third-party image (busybox, postgres) is never named in that branch.
#      vouchryx's key generator, which runs before section 3c, is checked too.
#   S. THE TABLE, run: every ghcr.io image of compose.yaml and install.sh, optional
#      profiles included, resolves to a signer; each signer accepts the identity
#      read from that image's own certificate (2026-12-29) and refuses that of
#      every other repository, another workflow file, a branch and another
#      organisation; and a reference with no row, no digest or another namespace
#      resolves to none.
#   C. THE BEHAVIOUR, the same block lifted into a scratch directory and run with
#      stubs for curl, docker and cosign (no network, no Docker, no install):
#      a cosign download whose bytes differ from the pin is refused and never
#      installed; a signature cosign refuses stops the run before that image is
#      pulled, and nothing after it is pulled; every image that verifies is
#      verified once and pulled after its verification. Then section 3c itself,
#      lifted the same way with a stub compose: an image signed by a sibling
#      repository stops the run before its pull, in the core, in the drills and in
#      a profile this run does not start; and an image from another registry stops
#      it unless it is already on the box.
#   L. THE LOCAL NAMES. `stack/wardryx:dev`, the tag of a build on the box, is also a name
#      on Docker Hub, and docker pulls it when the image is gone. The block that settles
#      them is run on .env files of earlier versions: no line it leaves names anything
#      docker could pull, on the build path and on the way back to published images.
#      A tag is no evidence that this box built what it names: only the image id the
#      installer recorded after its own build is.
#
# WHAT IT DOES NOT CHECK
#
# That a live TAIPANBOX image verifies today. That is a measurement against the
# registry, which the install legs of CI make on every run, not a property of the
# text.
#
# AND IT REFUSES TO REPORT OK ON NOTHING
#
# No install.sh, no image-verify block, no section 3c, or no function in the
# block: each is reported and fails.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

problems=0
fail() { printf 'FAIL: %s\n' "$*"; problems=$((problems + 1)); }

if [ ! -f install.sh ]; then
  echo "FAIL: install.sh is not there, so this gate measured NOTHING."
  exit 1
fi

# ---- A and B: the text --------------------------------------------------------
python3 - install.sh <<'PY' || problems=$((problems + 1))
import re
import sys

text = open(sys.argv[1]).read()
lines = text.split("\n")
problems = []

def find_line(prefix, start=0):
    for i in range(start, len(lines)):
        if lines[i].startswith(prefix):
            return i
    return -1

begin = find_line("# image-verify: begin")
end = find_line("# image-verify: end", max(begin, 0))
if begin < 0 or end < 0 or end < begin:
    print("FAIL: install.sh has no `# image-verify: begin` .. `end` block, so this gate measured NOTHING about the check.")
    sys.exit(1)
block = "\n".join(lines[begin:end + 1])

for name in ("cosign_install()", "image_verify()"):
    if not re.search(r"^" + re.escape(name), block, re.M):
        problems.append(f"the image-verify block defines no {name}")

# The pins. The expected values are the release's own checksums, signed by the
# sigstore release identity, and held here as the second copy the review asked for.
EXPECT = {
    "COSIGN_VERSION": '"v3.1.3"',
    "COSIGN_SHA256_amd64": '"4629c757b7618056f8ddd7e2625ae9fdd94c0372a65049520bc7d9df9efc7f71"',
    "COSIGN_SHA256_arm64": '"c5d324e091826b0d7a78eb16fef316450b4eb9aaec045611c08ba06f5e73220a"',
    "TAIPANBOX_ISSUER": "'https://token.actions.githubusercontent.com'",
}
for var, want in EXPECT.items():
    m = re.search(r"^" + var + r"=(.*)$", block, re.M)
    if not m:
        problems.append(f"the image-verify block does not set {var}")
    elif m.group(1).strip() != want:
        problems.append(f"{var} is {m.group(1).strip()}, not the pinned value {want}")

# The one table of signers, held here as a second copy. It says what stack-k8s's
# policy/image-policy.yaml says for the same names.
WANT_ROWS = [
    "agent-conform agent-stack-go release.yml",
    "costcrew costcrew release.yml",
    "genaryx genaryx release.yml",
    "heraldyx heraldyx release.yml",
    "idryx idryx release.yml",
    "keyryx keyryx release.yml",
    "mockryx mockryx release.yml",
    "scopyx scopyx release.yml",
    "stack-caddy stack-k8s tunnel-images.yml",
    "stack-wg stack-k8s tunnel-images.yml",
    "tokenfuse tokenfuse release.yml",
    "tokenfuse-control-plane tokenfuse release.yml",
    "trailryx-node trailryx release.yml",
    "typryx typryx release.yml",
    "vouchryx vouchryx release.yml",
    "wardryx wardryx release.yml",
]
tm = re.search(r"^IMAGE_SIGNERS='\n(.*?)\n'$", block, re.M | re.S)
if not tm:
    problems.append("the image-verify block has no IMAGE_SIGNERS table, so no image is held to its own repository")
else:
    rows = tm.group(1).split("\n")
    for row in sorted(set(rows) - set(WANT_ROWS)):
        problems.append(f"IMAGE_SIGNERS has a row this gate does not know: {row}")
    for row in sorted(set(WANT_ROWS) - set(rows)):
        problems.append(f"IMAGE_SIGNERS lacks the row: {row}")
    if len(rows) != len(set(rows)):
        problems.append("IMAGE_SIGNERS has the same row twice")
if len(re.findall(r"\bIMAGE_SIGNERS=", text)) > 1 or "${IMAGE_SIGNERS:" in text:
    problems.append("IMAGE_SIGNERS is set in more than one place, or from the environment")
if "TAIPANBOX_SIGNER" in text:
    problems.append("install.sh still names TAIPANBOX_SIGNER, one identity for every image")
if len(re.findall(r'bin/cosign" verify ', text)) != 1:
    problems.append("install.sh runs `cosign verify` in a place other than image_verify, so the table is not the one mapping")

for forbidden in ("--insecure-ignore-tlog", "--insecure-ignore-sct", "--allow-insecure",
                  "--certificate-identity-regexp '.*'", "--certificate-identity-regexp \".*\"",
                  "|| true", "--certificate-oidc-issuer-regexp '.*'"):
    if forbidden in block:
        problems.append(f"the image-verify block contains {forbidden}, which weakens the check")

# The verify call itself must name the signer and the issuer the block pins.
verify_line = next((l for l in lines[begin:end + 1] if "verify --certificate-identity-regexp" in l), None)
if verify_line is None:
    problems.append("the image-verify block has no `cosign verify --certificate-identity-regexp` call")
elif '"$signer"' not in verify_line or '"$TAIPANBOX_ISSUER"' not in verify_line \
        or 'signer="$(image_signer_for "$ref")"' not in block:
    problems.append("the cosign verify call does not take what image_signer_for says for this image, and $TAIPANBOX_ISSUER")

# Section 3c: the call is in the ghcr.io/* branch, before the pull of the same image.
s3c = find_line("# ---- 3c.")
s3d = find_line("# ---- 3d.")
s5 = find_line("# ---- 5. up")
if s3c < 0 or s3d < 0:
    problems.append("install.sh has no section 3c (the image pull), so the order of the check cannot be judged")
else:
    region = lines[s3c:s3d]
    branch = next((i for i, l in enumerate(region) if re.match(r"^\s+ghcr\.io/\*\)\s*$", l)), -1)
    verify = next((i for i, l in enumerate(region) if re.match(r'^\s+image_verify "\$img"\s*$', l)), -1)
    pull = next((i for i, l in enumerate(region) if 'docker pull -q "$img"' in l), -1)
    if verify < 0:
        problems.append('section 3c never calls image_verify "$img", so no TAIPANBOX image is checked before its pull')
    if branch < 0:
        problems.append("section 3c has no `ghcr.io/*)` branch for the check to sit in")
    if pull < 0:
        problems.append('section 3c never runs docker pull -q "$img"')
    if verify >= 0 and branch >= 0 and not (branch < verify):
        problems.append("the image_verify call is not inside the ghcr.io/* branch of the pull loop")
    if verify >= 0 and pull >= 0 and not (verify < pull):
        problems.append("section 3c pulls before it verifies")
    if s5 >= 0 and s3c >= 0 and not (s3c < s5):
        problems.append("section 5 (docker compose up) comes before section 3c")

# vouchryx's key generator runs the image before section 3c, so docker would pull it there, unchecked.
runs = [i for i, l in enumerate(lines) if "--entrypoint vouchryx-demo" in l]
if not runs:
    problems.append("install.sh no longer runs vouchryx-demo, so the check before the key generator measured NOTHING")
for i in runs:
    before = "\n".join(lines[max(0, i - 3):i])
    if 'vx_keygen_image_check "$VX_KEYGEN_IMAGE"' not in before or '"$VX_KEYGEN_IMAGE"' not in lines[i]:
        problems.append(f"install.sh:{i + 1} runs vouchryx's key generator from an image whose signature was not checked first")

if problems:
    for p in problems:
        print("FAIL: " + p)
    sys.exit(1)
print("OK: the pins, the table of signers and the issuer are the pinned values, no weakening flag is present, and each TAIPANBOX image is verified inside the ghcr.io/* branch before its pull and before section 5.")
PY


# ---- C: the behaviour, the block lifted and run against stubs -----------------
# Nothing here touches the network, Docker or the install. The block is lifted out
# of install.sh and run in a scratch directory with stubs for curl, docker and
# cosign, and a sha256sum shim for macOS, where this runs. The installer runs on
# Debian or Ubuntu and uses coreutils' own; the shim reads and writes the same
# format.
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT INT TERM
mkdir -p "$scratch/bin" "$scratch/stack/bin"

awk '/^# image-verify: begin/{f=1} f{print} /^# image-verify: end/{f=0}' install.sh > "$scratch/block.sh"
# the download and retry helpers cosign_install and image_verify call
sed -n '/^# fetch: begin$/,/^# fetch: end$/p' install.sh >> "$scratch/block.sh"
if [ ! -s "$scratch/block.sh" ]; then
  echo "FAIL: the image-verify block could not be lifted, so the behaviour was not measured."
  exit 1
fi

cat > "$scratch/bin/sha256sum" <<'SHIM'
#!/usr/bin/env python3
import hashlib
import sys

args = sys.argv[1:]
if "-c" not in args:
    for path in args:
        print(hashlib.sha256(open(path, "rb").read()).hexdigest() + "  " + path)
    sys.exit(0)
quiet = "--status" in args
bad = 0
for line in sys.stdin:
    line = line.rstrip("\n")
    if not line:
        continue
    want, path = line.split("  ", 1)
    try:
        got = hashlib.sha256(open(path, "rb").read()).hexdigest()
    except OSError:
        got = ""
    if got != want:
        bad += 1
        if not quiet:
            print(path + ": FAILED")
    elif not quiet:
        print(path + ": OK")
sys.exit(1 if bad else 0)
SHIM

# sleep: the retries of a failed download wait for nothing here.
printf '#!/usr/bin/env bash\nexit 0\n' > "$scratch/bin/sleep"

# curl: writes the bytes in STUB_CURL_BYTES to the file named by -o.
cat > "$scratch/bin/curl" <<'SH'
#!/usr/bin/env bash
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    *) shift ;;
  esac
done
if [ -n "${STUB_CURL_ERR:-}" ]; then printf '%s\n' "$STUB_CURL_ERR" >&2; exit 6; fi
printf '%s' "${STUB_CURL_BYTES:-}" > "$out"
SH

# docker: logs each pull to STUB_LOG. `compose ... config --images` answers from the
# files in STUB_COMPOSE: core always, optional for --profile egress (one a person starts), typed for
# --profile typed (one the installer starts), override for --profile '*' (one only compose.override.yaml
# has), drill for the drill named on its own. An old compose knows no '*', so no name stands for another.
# `image inspect` knows the one reference in STUB_LOCAL, and the "REF ID" lines of
# STUB_IMAGES.
cat > "$scratch/bin/docker" <<'SH'
#!/usr/bin/env bash
case "$1" in
  pull) echo "pull $3" >> "$STUB_LOG" ;;
  image) grep -qxF -- "${*: -1}" <<<"${STUB_LOCAL:-}" || { [ -n "${STUB_IMAGES:-}" ] && awk -v r="${*: -1}" '$1 == r { print $2; f = 1 } END { exit !f }' "$STUB_IMAGES"; } || exit 1 ;;
  tag|rmi|build) echo "$*" >> "$STUB_LOG" ;;
  compose)
    case "$*" in
      *"config --images mockryx-drill") cat "$STUB_COMPOSE/drill" ;;
      *"config --images")
        cat "$STUB_COMPOSE/core"
        for p in "egress optional" "typed typed" "* override"; do
          case "$*" in *"--profile ${p% *} "*) cat "$STUB_COMPOSE/${p#* }" ;; esac
        done ;;
    esac ;;
esac
SH

# The identity in each image's own certificate, read from ghcr.io for every image compose.yaml pins:
# with cosign v3.1.3 on 2026-12-29, and for costcrew v0.15.0 and keyryx v0.2.4 with `gh attestation
# verify` (gh 2.108.0) on 2026-12-30.
# tokenfuse and tokenfuse-control-plane v1.41.0: `gh attestation verify` (gh 2.108.0) on 2026-12-30.
# tokenfuse and tokenfuse-control-plane v1.41.1: `gh attestation verify` (gh 2.108.0) on 2026-12-30.
# tokenfuse and tokenfuse-control-plane v1.42.0: `gh attestation verify` (gh 2.108.0) on 2026-12-31.
# tokenfuse and tokenfuse-control-plane v1.43.1: `gh attestation verify` (gh 2.108.0) on 2027-01-01.
cat > "$scratch/identities" <<'TXT'
agent-conform https://github.com/TAIPANBOX/agent-stack-go/.github/workflows/release.yml@refs/tags/v2.1.0
costcrew https://github.com/TAIPANBOX/costcrew/.github/workflows/release.yml@refs/tags/v0.15.0
genaryx https://github.com/TAIPANBOX/genaryx/.github/workflows/release.yml@refs/tags/v0.4.0
heraldyx https://github.com/TAIPANBOX/heraldyx/.github/workflows/release.yml@refs/tags/v0.11.0
idryx https://github.com/TAIPANBOX/idryx/.github/workflows/release.yml@refs/tags/v1.6.1
keyryx https://github.com/TAIPANBOX/keyryx/.github/workflows/release.yml@refs/tags/v0.2.4
mockryx https://github.com/TAIPANBOX/mockryx/.github/workflows/release.yml@refs/tags/v0.6.0
scopyx https://github.com/TAIPANBOX/scopyx/.github/workflows/release.yml@refs/tags/v1.3.2
stack-caddy https://github.com/TAIPANBOX/stack-k8s/.github/workflows/tunnel-images.yml@refs/tags/v1.8.1
stack-wg https://github.com/TAIPANBOX/stack-k8s/.github/workflows/tunnel-images.yml@refs/tags/v1.8.1
tokenfuse https://github.com/TAIPANBOX/tokenfuse/.github/workflows/release.yml@refs/tags/v1.43.1
tokenfuse-control-plane https://github.com/TAIPANBOX/tokenfuse/.github/workflows/release.yml@refs/tags/v1.43.1
trailryx-node https://github.com/TAIPANBOX/trailryx/.github/workflows/release.yml@refs/tags/v1.10.0
typryx https://github.com/TAIPANBOX/typryx/.github/workflows/release.yml@refs/tags/v0.7.2
vouchryx https://github.com/TAIPANBOX/vouchryx/.github/workflows/release.yml@refs/tags/v1.0.2
wardryx https://github.com/TAIPANBOX/wardryx/.github/workflows/release.yml@refs/tags/v2.11.0
TXT

# cosign: logs each verify to STUB_LOG and refuses the ref named in STUB_FAIL_REF. Like the
# real one it holds the certificate's identity to the regexp it was given. STUB_SIGNED_BY
# ("tokenfuse=wardryx") has the first image carry the second one's signature.
cat > "$scratch/cosign-stub" <<'STUB'
#!/usr/bin/env python3
import os
import re
import sys

args = sys.argv[1:]
ref = args[-1]
with open(os.environ["STUB_LOG"], "a") as log:
    log.write(f"verify {ref}\n")
err = os.environ.get("STUB_COSIGN_ERR", "")
if err:
    print(err, file=sys.stderr)
    sys.exit(1)
if ref == os.environ.get("STUB_FAIL_REF", ""):
    sys.exit(10)
name = re.split("[:@]", ref.rsplit("/", 1)[-1])[0]
victim, _, signer = os.environ.get("STUB_SIGNED_BY", "").partition("=")
if name == victim:
    name = signer
identities = dict(l.split() for l in open(os.environ["SCRATCH"] + "/identities"))
want = args[args.index("--certificate-identity-regexp") + 1]
issuer = args[args.index("--certificate-oidc-issuer") + 1]
got = identities.get(name, "nobody")
if issuer != "https://token.actions.githubusercontent.com" or not re.search(want, got):
    print("Error: no matching attestations: failed to verify certificate identity: no matching "
          f'CertificateIdentity found, last error: expected SAN value to match regex "{want}", got "{got}"', file=sys.stderr)
    sys.exit(1)
STUB
chmod +x "$scratch/bin"/* "$scratch/cosign-stub"

cat > "$scratch/refs.sh" <<'SH'
refs=(
  "ghcr.io/taipanbox/tokenfuse:v1.43.1@sha256:aa33ff7c7392bd198f982575875732ceacdf0faef765b68d47e5c72c5135bb95"
  "ghcr.io/taipanbox/wardryx:v2.11.0@sha256:5d15ceb8013e400eaffd20178295d70747fac4d6cee19c0af0dc63cafc9a79c5"
  "ghcr.io/taipanbox/vouchryx:v0.8.0@sha256:2e1848151118de3dd69d2d68918fd50eee29859fdc47fb6fd3092914fe73022a"
)
SH

# The driver runs the block as install.sh does, then the order section 3c uses for
# each TAIPANBOX image: verify, then pull. A refused check stops it (set -e).
cat > "$scratch/driver.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
die() { printf '!! %s\n' "$*" >&2; exit 1; }
note() { printf '   %s\n' "$*"; }
say() { printf '>> %s\n' "$*"; }
STACK_DIR="$SCRATCH/stack"
export PATH="$SCRATCH/bin:$PATH"
. "$SCRATCH/block.sh"
. "$SCRATCH/refs.sh"
if [ "${DRIVER_INSTALL:-0}" = 1 ]; then cosign_install; fi
for ref in "${refs[@]}"; do
  image_verify "$ref"
  docker pull -q "$ref"
done
SH

export SCRATCH="$scratch"

# A. a download whose bytes differ from the pin is refused, and nothing is installed.
out="$(DRIVER_INSTALL=1 STUB_CURL_BYTES='not the cosign release' bash "$scratch/driver.sh" 2>&1)"
rc=$?
if [ "$rc" -eq 0 ]; then
  fail "a cosign download whose bytes differ from the pinned SHA-256 was accepted"
elif [ -e "$scratch/stack/bin/cosign" ]; then
  fail "a cosign download whose bytes differ from the pinned SHA-256 was installed at bin/cosign"
elif ! grep -qF "does not match its pinned SHA-256" <<<"$out"; then
  fail "the cosign refusal does not say it does not match its pinned SHA-256: $(head -1 <<<"$out")"
fi

# G. a failed cosign download names the host that failed.
if out_g="$(DRIVER_INSTALL=1 STUB_CURL_ERR='curl: (6) Could not resolve host: release-assets.githubusercontent.com' bash "$scratch/driver.sh" 2>&1)"; then
  fail "a cosign download that failed was accepted"
elif ! grep -qF 'Could not resolve host: release-assets.githubusercontent.com' <<<"$out_g"; then
  fail "a failed cosign download does not name the host that failed: $(head -1 <<<"$out_g")"
fi

# Runs B and C use the stub as the installed cosign.
cp "$scratch/cosign-stub" "$scratch/stack/bin/cosign"

# B. every TAIPANBOX image verifies, is verified once, and is pulled after its check.
: > "$scratch/log"
STUB_LOG="$scratch/log" bash "$scratch/driver.sh" >/dev/null 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
  fail "every stub signature checks, yet the run stopped with $rc"
else
  n_verify=$(grep -c '^verify ' "$scratch/log" || true)
  n_pull=$(grep -c '^pull ' "$scratch/log" || true)
  if [ "$n_verify" -ne 3 ] || [ "$n_pull" -ne 3 ]; then
    fail "the run verified $n_verify and pulled $n_pull of the 3 TAIPANBOX images"
  fi
  for ref in "tokenfuse:v1.43.1" "wardryx:v2.11.0" "vouchryx:v0.8.0"; do
    v=$(grep -n "^verify .*taipanbox/$ref" "$scratch/log" | head -1 | cut -d: -f1)
    p=$(grep -n "^pull .*taipanbox/$ref" "$scratch/log" | head -1 | cut -d: -f1)
    if [ -z "$v" ] || [ -z "$p" ] || [ "$v" -ge "$p" ]; then
      fail "$ref was pulled before its signature was checked"
    fi
  done
fi

# C. a refused signature stops the run before that image is pulled, and nothing after it.
: > "$scratch/log"
STUB_LOG="$scratch/log" \
  STUB_FAIL_REF="ghcr.io/taipanbox/wardryx:v2.11.0@sha256:5d15ceb8013e400eaffd20178295d70747fac4d6cee19c0af0dc63cafc9a79c5" \
  bash "$scratch/driver.sh" >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 0 ]; then
  fail "a TAIPANBOX image whose signature cosign refused did not stop the install"
elif grep -q '^pull .*wardryx' "$scratch/log"; then
  fail "wardryx was pulled after cosign refused its signature"
elif grep -q '^pull .*vouchryx' "$scratch/log"; then
  fail "an image after the refused one was pulled, so the run did not stop at the refusal"
fi

# D. a refusal says why: a missing signature, an unreachable trust root and an
# unreachable registry are three different messages, and the host is named.
: > "$scratch/log"
out_d="$(STUB_LOG="$scratch/log" STUB_COSIGN_ERR='Error: setting up clients and keys: getting rekor public keys: tuf: failed to download 13.root.json: Get "https://tuf-repo-cdn.sigstore.dev/13.root.json": dial tcp: lookup tuf-repo-cdn.sigstore.dev: no such host' bash "$scratch/driver.sh" 2>&1)"
if ! grep -qF 'tuf-repo-cdn.sigstore.dev' <<<"$out_d" || ! grep -qF 'trust root' <<<"$out_d"; then
  fail "an unreachable Sigstore trust root is not named as one, with its host: $(head -1 <<<"$out_d")"
fi
out_e="$(STUB_LOG="$scratch/log" STUB_COSIGN_ERR='Error: no signatures found' bash "$scratch/driver.sh" 2>&1)"
if ! grep -qF 'has no signature from the release workflow of its own repository' <<<"$out_e"; then
  fail "an image with no signature is not reported as having none: $(head -1 <<<"$out_e")"
fi
out_f="$(STUB_LOG="$scratch/log" STUB_COSIGN_ERR='Error: ghcr.io: dial tcp: lookup ghcr.io: no such host' bash "$scratch/driver.sh" 2>&1)"
if ! grep -qF 'registry ghcr.io' <<<"$out_f"; then
  fail "an unreachable registry is not named as one: $(head -1 <<<"$out_f")"
fi

# ---- S: the table of signers, run ----------------------------------------------
cat > "$scratch/signers.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
. "$SCRATCH/block.sh"
while IFS= read -r ref; do
  if got="$(image_signer_for "$ref" 2>/dev/null)"; then printf '%s\t%s\n' "$ref" "$got"; else printf '%s\t-\n' "$ref"; fi
done
SH
python3 - "$scratch" <<'PY' || problems=$((problems + 1))
import os
import re
import subprocess
import sys

scratch = sys.argv[1]
found = set()
for path in ("compose.yaml", "install.sh"):
    for line in open(path):
        code = line.split("#", 1)[0]
        found.update(re.findall(r"ghcr\.io/[A-Za-z0-9._/-]+(?::[A-Za-z0-9._-]+)?(?:@sha256:[0-9a-f]+)?", code))
ours = sorted(r for r in found if "@sha256:" in r)
if not ours:
    print("FAIL: no ghcr.io image in compose.yaml or install.sh, so this gate measured NOTHING about the signers.")
    sys.exit(1)

d = "@sha256:" + "a" * 64
none = {
    "ghcr.io/taipanbox/nosuchimage:v1.0.0" + d: "a name with no row",
    "ghcr.io/taipanbox/tokenfuse-x:v1.0.0" + d: "a name that only starts like a row",
    "ghcr.io/taipanbox/token:v1.0.0" + d: "a name a row only starts with",
    "ghcr.io/taipanbox/trailryx:v1.0.0" + d: "a repository name that is no image here",
    "ghcr.io/taipanbox/nosuchimage:wardryx" + d: "a tag that is another image's name",
    "ghcr.io/taipanbox/x/wardryx:v1.0.0" + d: "a deeper path that ends in a known name",
    "ghcr.io/otherorg/wardryx:v1.0.0" + d: "another organisation's image",
    "docker.io/taipanbox/wardryx:v1.0.0" + d: "another registry's image",
    "ghcr.io/taipanbox/wardryx:v2.11.0": "a tag with no digest",
    "ghcr.io/taipanbox/wardryx:v2.11.0@sha256:abcd": "a digest cut short",
    "ghcr.io/taipanbox/*:v1" + d: "a glob",
    "ghcr.io/taipanbox/.*:v1" + d: "a pattern",
}
env = dict(os.environ, IMAGE_SIGNERS="nosuchimage wardryx release.yml")
run = subprocess.run(["bash", scratch + "/signers.sh"], input="\n".join(ours + list(none)) + "\n",
                     capture_output=True, text=True, env=env)
signer = dict(l.split("\t", 1) for l in run.stdout.splitlines() if "\t" in l)
identities = dict(l.split() for l in open(scratch + "/identities"))
problems = []
for ref in ours:
    name = re.split("[:@]", ref.rsplit("/", 1)[-1])[0]
    pattern = signer.get(ref, "-")
    if pattern == "-":
        problems.append(f"{ref.split('@')[0]} has no signer, so an install that needs it is refused")
        continue
    own = identities.get(name)
    if own is None:
        problems.append(f"this gate holds no certificate identity for {name}: read it from the registry and add it")
        continue
    if not re.search(pattern, own):
        problems.append(f"the signer of {name} refuses the release identity {own}")
    repo = own.split("/")[4]
    wf = own.split("/workflows/")[1].split("@")[0]
    base = "https://github.com/TAIPANBOX/"
    bad = {i: "a sibling repository" for i in identities.values() if i.split("/")[4] != repo}
    bad.update({
        f"{base}{repo}/.github/workflows/ci.yml@refs/tags/v1.0.0": "another workflow file",
        f"{base}{repo}/.github/workflows/{wf}@refs/heads/main": "a branch ref",
        f"{base}{repo}/.github/workflows/{wf}@refs/tags/latest": "a tag that is not a version",
        f"{base}{repo}/.github/workflows/{wf.replace('.', 'x')}@refs/tags/v1.0.0": "a file name a loose dot matches",
        f"{base}{repo}-x/.github/workflows/{wf}@refs/tags/v1.0.0": "a repository that starts the same",
        f"https://github.com/OTHERORG/{repo}/.github/workflows/{wf}@refs/tags/v1.0.0": "another organisation",
        f"https://evil.example/?u={base}{repo}/.github/workflows/{wf}@refs/tags/v1.0.0": "an address that holds ours",
    })
    if wf != "release.yml":
        bad[f"{base}{repo}/.github/workflows/release.yml@refs/tags/v1.0.0"] = "another workflow file"
        bad[f"{base}{repo}/.github/workflows/console-image.yml@refs/tags/v1.0.0"] = "another workflow file"
    for ident, what in bad.items():
        if re.search(pattern, ident):
            problems.append(f"the signer of {name} accepts {what}: {ident}")
for ref, what in none.items():
    if signer.get(ref) != "-":
        problems.append(f"image_signer_for answers for {what}, which has no signer: {ref[:70]}")
for p in problems:
    print("FAIL: " + p)
if problems:
    sys.exit(1)
print(f"OK: each of the {len(ours)} image references of compose.yaml and install.sh has one signer, its own repository's, and no other passes.")
PY

# ---- H: section 3c itself, lifted and run --------------------------------------
{
  sed -n '/^# profile-table: begin/,/^# profile-table: end/p' install.sh
  sed -n '/^# env-read: begin$/,/^# env-read: end$/p; /^# local-images: begin/,/^# local-images: end/p' install.sh
  awk '/^# ---- 3c\. the images, pulled/{f=1} /^# ---- 3c\. policy\.yaml/{f=0} f{print}' install.sh
} > "$scratch/pull.sh"
if ! grep -q 'config --images' "$scratch/pull.sh" || ! grep -q '^PROFILES_OPERATOR=' "$scratch/pull.sh"; then
  fail "section 3c or the profile table could not be lifted, so the pull loop measured NOTHING"
fi
cat > "$scratch/section.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
die() { printf '!! %s\n' "$*" >&2; exit 1; }
note() { printf '   %s\n' "$*"; }
say() { printf '>> %s\n' "$*"; }
STACK_DIR="$SCRATCH/stack"
export PATH="$SCRATCH/bin:$PATH"
. "$SCRATCH/block.sh"
cosign_install() { :; }
BUILD_FROM_SOURCE="${STUB_BUILD:-}" RECORD_ON=0 TYPED_PLANE=off TYPED_RISK_ON=0 PEER_SYNC_ON=0 SLO_SIGNAL_ON=0 VERDRYX_DRIFT_ON=0 DOOR_ON=0
COMPOSE=(docker compose)
. "$SCRATCH/pull.sh"
echo REACHED-THE-END
SH
export STUB_COMPOSE="$scratch/compose" STUB_LOG="$scratch/log"
mkdir -p "$STUB_COMPOSE"
hex="$(printf 'a%.0s' {1..64})"
img() { printf 'ghcr.io/taipanbox/%s@sha256:%s' "$1" "$hex"; }
section() { # NAME, env assignments: a fresh box, run once; its output in $out, its log in $STUB_LOG
  shift
  : > "$STUB_LOG"
  out="$(env "$@" bash "$scratch/section.sh" 2>&1)"
  rc=$?
}
compose_names() { # CORE_EXTRA OPTIONAL_EXTRA DRILL
  { img tokenfuse:v1; echo; img wardryx:v1; echo; echo "busybox:1.36@sha256:$hex"; echo "postgres:16-alpine@sha256:$hex"; [ -z "$1" ] || echo "$1"; } > "$STUB_COMPOSE/core"
  { img costcrew:v1; echo; img scopyx:v1; echo; [ -z "$2" ] || echo "$2"; } > "$STUB_COMPOSE/optional"
  { img typryx:v1; echo; } > "$STUB_COMPOSE/typed"
  { img agent-conform:v1; echo; } > "$STUB_COMPOSE/override"
  echo "${3:-$(img mockryx:v1)}" > "$STUB_COMPOSE/drill"
}
stopped() { # WHAT, NOT_PULLED: the run stopped, and NOT_PULLED was never pulled
  if [ "$rc" -eq 0 ] || grep -q REACHED-THE-END <<<"$out"; then fail "$1 did not stop the install"; fi
  if grep -qF "pull $2" "$STUB_LOG"; then fail "$1 was pulled"; fi
}

compose_names "" "" ""
section good STUB_LOCAL=
if [ "$rc" -ne 0 ]; then fail "every image is signed by its own repository, yet section 3c stopped: $(tail -1 <<<"$out")"; fi
for n in tokenfuse wardryx mockryx costcrew scopyx typryx agent-conform; do
  [ "$(grep -cF "verify $(img "$n:v1")" "$STUB_LOG")" = 1 ] || fail "section 3c did not check $n exactly once"
done
for n in costcrew scopyx typryx agent-conform; do
  if grep -qF "pull $(img "$n:v1")" "$STUB_LOG"; then fail "section 3c pulled $n, whose profile this run does not start"; fi
done
if grep -qE 'verify (busybox|postgres)' "$STUB_LOG"; then fail "a third-party image went to cosign"; fi

section sibling STUB_SIGNED_BY=tokenfuse=wardryx
stopped "a gateway image signed by wardryx's release workflow" "$(img tokenfuse:v1)"
grep -qF 'is signed, but not by the release workflow of its own repository' <<<"$out" || fail "a sibling's signature is not reported as one: $(grep '!!' <<<"$out" | head -1)"
section sibling-drill STUB_SIGNED_BY=mockryx=wardryx
stopped "a drill image signed by wardryx's release workflow" "$(img mockryx:v1)"
section sibling-optional STUB_SIGNED_BY=costcrew=wardryx
stopped "an image of a profile this run does not start, signed by a sibling," "$(img costcrew:v1)"

for ref in "$(img nosuchimage:v1)" "ghcr.io/otherorg/wardryx:v1@sha256:$hex"; do
  compose_names "$ref" "" ""
  section unmapped STUB_LOCAL="$ref"
  stopped "$ref, an image with no signer here," "$ref"
  grep -qF 'no signer is known for' <<<"$out" || fail "an image with no signer is not reported as one: $(grep '!!' <<<"$out" | head -1)"
done
for ref in "ghcr.io/taipanbox/x/wardryx:v1@sha256:$hex" "ghcr.io/taipanbox/Wardryx:v1@sha256:$hex"; do
  compose_names "$ref" "" ""
  section odd-name STUB_LOCAL="$ref"
  stopped "$ref, a name no image of ours has," "$ref"
  grep -qF 'no signer is known for' <<<"$out" || fail "$ref is refused for another reason than its name: $(grep '!!' <<<"$out" | head -1)"
done
compose_names "ghcr.io/taipanbox/wardryx:v2.11.0" "" ""
section undigested STUB_LOCAL=
stopped "an image of ours named by tag alone" "ghcr.io/taipanbox/wardryx:v2.11.0"
grep -qF 'names no digest' <<<"$out" || fail "a reference with no digest is not reported as one: $(grep '!!' <<<"$out" | head -1)"

for ref in "registry.example/gateway:v1@sha256:$hex" "GHCR.IO/taipanbox/tokenfuse:v1@sha256:$hex" "stack/x:dev" "registry.example/stack/tokenfuse:dev" "evil/busybox:1.36@sha256:$hex" "busybox:latest"; do
  compose_names "$ref" "" ""
  section elsewhere STUB_LOCAL=
  stopped "$ref, which is not ours and not on the box," "$ref"
  section on-the-box STUB_LOCAL="$ref"
  [ "$rc" -eq 0 ] || fail "$ref is on the box already, the operator's own build, and stopped the install"
  grep -qF "$ref is not one of ours, so its signature is not checked" <<<"$out" || fail "$ref ran with no word that its signature is not checked"
done
compose_names "" "" "registry.example/mockryx:v1"
section drill-elsewhere STUB_LOCAL=
stopped "a drill image from another registry" "registry.example/mockryx:v1"
compose_names "" "registry.example/costcrew:v1" ""
section optional-elsewhere STUB_LOCAL=
stopped "an optional profile's image from another registry" "registry.example/costcrew:v1"
for ref in "stack/scopyx-browser:dev" "stack/x:dev" "stack.invalid/x:dev"; do
  compose_names "" "$ref" ""
  section optional-unbuilt STUB_LOCAL=
  stopped "$ref, a local name of an optional profile that is not on the box," "$ref"
done

# A build from source pulls nothing here, and holds what it did not build to the same table.
compose_names "stack.invalid/tokenfuse:dev" "stack.invalid/scopyx-browser:dev" "registry.example/mockryx:v1"
echo "stack.invalid/tokenfuse:dev sha256:built" > "$scratch/images.built"
echo "tokenfuse sha256:built" > "$scratch/stack/.local-images"
section build STUB_BUILD=1 STUB_IMAGES="$scratch/images.built"
[ "$rc" -ne 0 ] || fail "a build from source ran with a drill image from another registry"
compose_names "stack.invalid/tokenfuse:dev

" "stack.invalid/scopyx-browser:dev" ""
section build STUB_BUILD=1 STUB_IMAGES="$scratch/images.built"
[ "$rc" -eq 0 ] || fail "a build from source without the browser stopped: $(tail -1 <<<"$out")"
if grep -q '^pull ' "$STUB_LOG"; then fail "a build from source pulled an image: $(grep '^pull ' "$STUB_LOG" | head -1)"; fi
for n in tokenfuse wardryx mockryx costcrew scopyx typryx agent-conform; do
  [ "$(grep -cF "verify $(img "$n:v1")" "$STUB_LOG")" = 1 ] || fail "a build from source did not check the published $n exactly once"
done
if ! grep -qE '^ *cosign_install$' <<<"$(awk '/^# ---- 3c\. the images, pulled/{f=1} /^# ---- 3c\. policy\.yaml/{f=0} f&&/^else$/{e=1} f&&e' install.sh)"; then
  fail "a build from source checks signatures and never installs cosign"
fi
for n in wardryx mockryx typryx; do
  section build-sibling STUB_BUILD=1 STUB_IMAGES="$scratch/images.built" STUB_SIGNED_BY="$n=vouchryx"
  stopped "a build from source beside a published $n signed by a sibling" "$(img "$n:v1")"
done
for ref in "stack/x:dev" "stack.invalid/x:dev" "stack/scopyx-browser:dev"; do
  compose_names "stack.invalid/tokenfuse:dev" "$ref" ""
  section build-made-up STUB_BUILD=1 STUB_IMAGES="$scratch/images.built"
  stopped "$ref, on a build from source," "$ref"
done

# An image under a local name counts by the recorded id, never by the name, on both paths.
for build in 1 ""; do
  what="${build:+a build from source}"; what="${what:-a run on published images}"
  compose_names "" "stack.invalid/scopyx-browser:dev" ""
  echo "stack.invalid/scopyx-browser:dev sha256:stranger" > "$scratch/images.built"
  for rec in "" "scopyx-browser sha256:built"; do
    printf '%s\n' "$rec" > "$scratch/stack/.local-images"
    section stranger STUB_BUILD="$build" STUB_IMAGES="$scratch/images.built"
    stopped "$what: an image under a local name that is not the recorded one" "stack.invalid/scopyx-browser:dev"
    grep -qF 'docker rmi stack.invalid/scopyx-browser:dev' <<<"$out" && grep -qF 'WITH_BROWSER=1' <<<"$out" \
      || fail "$what: the refusal of a local image with no record names no way out: $(grep '!!' <<<"$out" | head -1)"
  done
  echo "scopyx-browser sha256:stranger" > "$scratch/stack/.local-images"
  section recorded STUB_BUILD="$build" STUB_IMAGES="$scratch/images.built"
  [ "$rc" -eq 0 ] || fail "$what: an image this box built and recorded stopped the install: $(tail -1 <<<"$out")"
done
rm -f "$scratch/stack/.local-images"

# The older local names, however they are written, name an image on Docker Hub.
hub_refused() { # WHAT REF: stopped, never pulled, and nobody is told to pull it
  stopped "$1" "$2"
  grep -qF 'also a name on Docker Hub' <<<"$out" && grep -qF 'BUILD_FROM_SOURCE=1' <<<"$out" || fail "$1 is not refused as a Docker Hub name: $(grep '!!' <<<"$out" | head -1)"
  if grep -qF 'docker pull' <<<"$out"; then fail "$1: the refusal advises the very download it stops"; fi
}
# Section 3c, run on one of them; every other name and host goes to its judge directly.
for build in 1 ""; do
  compose_names "" "stack/wardryx:dev" ""
  for here in "stack/wardryx:dev" ""; do
    section hub STUB_BUILD="$build" STUB_LOCAL="$here"
    hub_refused "stack/wardryx:dev (build '$build', on the box '${here:+yes}')" "stack/wardryx:dev"
  done
done
sed -n '/^# env-read: begin$/,/^# env-read: end$/p; /^# local-images: begin/,/^# local-images: end/p' install.sh > "$scratch/pull-local.sh"
cat > "$scratch/judge.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
die() { printf 'die %s\n' "$*"; exit 1; }
note() { :; }
STACK_DIR="$SCRATCH/stack"
export PATH="$SCRATCH/bin:$PATH"
. "$SCRATCH/block.sh"
. "$SCRATCH/pull-local.sh"
while read -r ref; do
  export STUB_LOCAL="$ref"
  why="$(image_outside "$ref")" || true
  printf '%s\t%s\n' "$ref" "${why:-taken}"
done
SH
refs="$(for n in $(sed -nE 's/^[A-Z_]+_IMAGE ([a-z-]+)$/\1/p' "$scratch/pull.sh" | sort -u) genaryx-console; do echo "stack/$n:dev"; done)
$(for h in docker.io index.docker.io registry-1.docker.io DOCKER.IO docker.io:443; do echo "$h/stack/wardryx:dev"; done)
stack/wardryx:dev@sha256:$hex"
[ "$(wc -l <<<"$refs")" -ge 16 ] || fail "fewer than 16 older names were made, so they measured NOTHING"
judged="$(bash "$scratch/judge.sh" <<<"$refs" 2>&1)"
[ "$(wc -l <<<"$judged")" -eq "$(wc -l <<<"$refs")" ] || fail "the older names were not all judged: $(tail -1 <<<"$judged")"
while IFS=$'\t' read -r ref why; do
  case "$why" in
    *"docker pull"*) fail "$ref: the refusal advises the very download it stops" ;;
    *"also a name on Docker Hub"*"BUILD_FROM_SOURCE=1"*) ;;
    *) fail "$ref is not refused as a Docker Hub name: $why" ;;
  esac
done <<<"$judged"

# The bases a build pulls from ghcr.io end up in the image it makes, so they are held too.
cat > "$scratch/bases.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
die() { printf '!! %s\n' "$*" >&2; exit 1; }
note() { :; }
STACK_DIR="$SCRATCH/stack"
export PATH="$SCRATCH/bin:$PATH"
. "$SCRATCH/block.sh"
cosign_install() { :; }
. "$SCRATCH/pull-local.sh"
build_bases_verify "$SCRATCH/Dockerfile"
SH
printf '%s\n' "FROM golang:1 AS a" "FROM $(img wardryx:v1) AS w" "from --platform=linux/amd64 $(img tokenfuse:v1) AS t" \
  "COPY --chown=1:1 --from=$(img trailryx-node:v1) /a /b" "RUN --mount=type=bind,from=$(img idryx:v1),target=/x true" "ARG BASE=$(img keyryx:v1)" "# ghcr.io/taipanbox/nosuchimage:v1" > "$scratch/Dockerfile"
: > "$STUB_LOG"
if ! out="$(bash "$scratch/bases.sh" 2>&1)"; then fail "the bases of a build, each signed by its own repository, were refused: $(tail -1 <<<"$out")"; fi
for n in wardryx tokenfuse trailryx-node idryx keyryx; do
  [ "$(grep -cF "verify $(img "$n:v1")" "$STUB_LOG")" = 1 ] || fail "$n, a base of a build, was not checked exactly once"
done
if STUB_SIGNED_BY=tokenfuse=wardryx bash "$scratch/bases.sh" >/dev/null 2>&1; then fail "a base of a build signed by a sibling did not stop the install"; fi
python3 - <<'PY' || problems=$((problems + 1))
import re
s = open("install.sh").read()
builds = [m for m in re.finditer(r"^\s*docker build .*?-f (\S+)", s, re.M)]
bad = 0
for m in builds:
    before = s[:m.start()].rstrip().split("\n")
    if not any(l.strip() == "build_bases_verify " + m.group(1) for l in before[-3:]):
        print(f"FAIL: install.sh builds {m.group(1)} without checking the ghcr.io images it starts from")
        bad = 1
if len(builds) < 7:
    print("FAIL: fewer than 7 builds were read from install.sh, so their bases measured NOTHING")
    bad = 1
raise SystemExit(bad)
PY

# ---- L: the names of images built on the box -----------------------------------
# Every name the installer builds, read from its own `docker build -t` lines and its loop.
sed -n '/^# env-read: begin$/,/^# env-read: end$/p; /^# local-images: begin/,/^# local-images: end/p' install.sh > "$scratch/local.sh"
sed -n '/^typed_set_env() {/p; /^typed_forget_env() {/p' install.sh >> "$scratch/local.sh"
cat > "$scratch/settle.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
die() { printf '!! %s\n' "$*" >&2; exit 1; }
note() { printf '   %s\n' "$*"; }
export PATH="$SCRATCH/bin:$PATH"
STACK_DIR="$SCRATCH/box"
cd "$STACK_DIR"
BUILD_FROM_SOURCE="${STUB_BUILD:-}"
. "$SCRATCH/local.sh"
for n in ${STUB_BUILT:-}; do local_image_built "$n"; done
local_images_settle
SH
mkdir -p "$scratch/box"
export STUB_IMAGES="$scratch/images"
settle() { # BUILD, IMAGES, ENV, WHAT; the names in STUB_BUILT are built by this run
  printf '%s\n' "$2" > "$STUB_IMAGES"
  printf '%s\n' "$3" > "$scratch/box/.env"
  : > "$STUB_LOG"
  out="$(STUB_BUILD="$1" bash "$scratch/settle.sh" 2>&1)"
  rc=$?
  [ "$rc" -eq 0 ] || fail "$4: the local names could not be settled: $(tail -1 <<<"$out")"
  if [ "$4" != "the operator's own lines" ] && grep -qE "=['\"]?stack/" "$scratch/box/.env"; then
    fail "$4: .env still names an image docker would pull from Docker Hub: $(grep -E "=['\"]?stack/" "$scratch/box/.env" | head -1)"
  fi
  if grep -qE '^(tag|rmi) ' "$STUB_LOG"; then fail "$4: an image was given another name or removed: $(head -1 "$STUB_LOG")"; fi
}
fresh_box() { rm -f "$scratch/box/.local-images"; }
env_is() { grep -qxE "$1='?$2'?" "$scratch/box/.env"; }
built="$(sed -nE 's#^.*-t "?stack\.invalid/([a-z-]+):dev.*#\1#p' install.sh)
$(sed -nE 's/^  for pair in (.*); do$/\1/p' install.sh | tr ' ' '\n' | sed -nE 's#^([a-z]+):[a-z]+$#\1#p')"
[ "$(grep -c . <<<"$built")" -ge 10 ] || fail "fewer than 10 built images were read from install.sh, so the local names measured NOTHING"
if grep -nE '^[^#]*-t "?stack/' install.sh; then fail "install.sh builds an image under a name docker would pull from Docker Hub"; fi
for n in $built; do
  grep -qE "^[A-Z_]+_IMAGE $n\$" "$scratch/local.sh" || fail "install.sh builds $n and the table of local names has no row for it"
  # The loop records its own $name; every other build names itself.
  if grep -qE "for pair in .*\b$n:" install.sh; then rec='"\$name"'; else rec="$n"; fi
  grep -qE "^ *local_image_built $rec\$" install.sh || fail "install.sh builds $n and records no image id for it"
done
if grep -nE '^[^#]*add_env_default +[A-Z_]+_IMAGE +' install.sh; then fail "install.sh writes an image name into .env beside the one place that settles them"; fi

nobrowser="$(grep -v browser <<<"$built" | tr '\n' ' ')"
images="$(for n in $nobrowser; do echo "stack.invalid/$n:dev sha256:$n"; done)"
fresh_box
STUB_BUILT="$nobrowser" settle 1 "$images" "OTHER=kept" "a first build from source"
for v in WARDRYX:wardryx IDRYX:idryx HERALDYX:heraldyx SCOPYX:scopyx TOKENFUSE:tokenfuse TOKENFUSE_CLOUD:tokenfuse CONSOLE:genaryx TRAILRYX:trailryx CADDY:caddy WG:wg; do
  env_is "${v%%:*}_IMAGE" "stack.invalid/${v##*:}:dev" || fail "a build from source does not run its own ${v##*:}: ${v%%:*}_IMAGE is $(grep "^${v%%:*}_IMAGE=" "$scratch/box/.env" || echo unset)"
done
env_is SCOPYX_BROWSER_IMAGE stack.invalid/scopyx-browser:dev || fail "a browser nobody built is not held to a name docker cannot pull"
env_is OTHER kept || fail "settling the local names lost another line of .env"
grep -qF 'WITH_BROWSER=1' <<<"$out" || fail "a browser that was not built is passed over in silence"
mode="$(ls -l "$scratch/box/.local-images" 2>/dev/null | cut -c1-10)"
[ "$mode" = "-rw-------" ] || fail "the record of what this box built is not root's alone: ${mode:-no file}"
cp "$scratch/box/.env" "$scratch/env.1"; cp "$scratch/box/.local-images" "$scratch/record.1"
STUB_BUILT="$nobrowser" settle 1 "$images" "$(cat "$scratch/env.1")" "a second build from source"
cmp -s "$scratch/env.1" "$scratch/box/.env" || fail "a second run rewrote the local names in .env"
cmp -s "$scratch/record.1" "$scratch/box/.local-images" || fail "a second build of the same images changed the record"

# Back to published images: what this box built and recorded stays, under its own name.
settle "" "$images" "$(cat "$scratch/env.1")" "a run after a build from source"
env_is WARDRYX_IMAGE stack.invalid/wardryx:dev || fail "an image this box built and recorded is lost on the next run"
if grep -q '^SCOPYX_BROWSER_IMAGE=' "$scratch/box/.env"; then fail "SCOPYX_BROWSER_IMAGE names a build that is not on the box, and was not put back to the published pin"; fi
settle "" "stack.invalid/wardryx:dev sha256:other" "WARDRYX_IMAGE=stack.invalid/wardryx:dev" "a tag moved to another image"
if grep -q '^WARDRYX_IMAGE=' "$scratch/box/.env"; then fail "an image whose id is not the recorded one runs as built here"; fi

# A line of an earlier version. The image it names may have come from Docker Hub, so its being
# here says nothing: with no record it is neither renamed nor run, even beside a record of another.
old="SCOPYX_BROWSER_IMAGE=stack/scopyx-browser:dev
WARDRYX_IMAGE=stack/wardryx:dev
CONSOLE_IMAGE=stack/genaryx-console:dev
IDRYX_IMAGE='stack/idryx:dev'
HERALDYX_IMAGE=\"stack.invalid/heraldyx:dev\""
strangers="stack/wardryx:dev sha256:stranger
stack/genaryx-console:dev sha256:stranger
stack.invalid/heraldyx:dev sha256:stranger
stack/scopyx-browser:dev sha256:stranger"
fresh_box
settle "" "$strangers" "$old" "the way back to published images"
for v in SCOPYX_BROWSER WARDRYX CONSOLE IDRYX HERALDYX; do
  if grep -q "^${v}_IMAGE=" "$scratch/box/.env"; then fail "${v}_IMAGE names an image this box has no record of building, and was not put back to the published pin"; fi
  grep -q "${v}_IMAGE.*BUILD_FROM_SOURCE=1" <<<"$out" || fail "${v}_IMAGE is put back with no word on how to build it again"
done
fresh_box
settle 1 "$strangers" "$old" "a build from source over an earlier version's .env"
env_is CONSOLE_IMAGE stack.invalid/genaryx:dev || fail "the console's tag of before 1.15.0 stays in .env on a build from source"
[ ! -e "$scratch/box/.local-images" ] || fail "an image this run did not build was recorded as built here"

fresh_box
settle "" "" "WARDRYX_IMAGE=registry.example/w:v1
WARDRYX_IMAGE=stack/wardryx:dev" "the last of two lines, the one compose takes"
own="WARDRYX_IMAGE=registry.example/w:v1
SCOPYX_IMAGE=stack/x:dev
IDRYX_IMAGE=stack/wardryx:dev"
settle "" "" "$own" "the operator's own lines"
[ "$(cat "$scratch/box/.env")" = "$own" ] || fail "a line the installer never writes was changed: $(tr '\n' ' ' < "$scratch/box/.env")"
settle "" "" "OTHER=kept" "a stock box"
[ "$(cat "$scratch/box/.env")" = "OTHER=kept" ] || fail "a box that never built from source had its .env changed"

# Every way compose reads the same line. What counts is the image it resolves, so real compose is asked.
if ! docker compose version >/dev/null 2>&1; then
  fail "no docker compose here, so the spellings of an older name in .env measured NOTHING"
else
  mkdir -p "$scratch/real"
  printf 'services:\n  wardryx:\n    image: ${WARDRYX_IMAGE:-%s}\n' "$(img wardryx:v1)" > "$scratch/real/compose.yaml"
  resolved() { (cd "$scratch/real" && cp "$scratch/box/.env" .env && env -u WARDRYX_IMAGE docker compose -f compose.yaml config --images 2>/dev/null); }
  hub='^([A-Za-z0-9.-]*[Dd][Oo][Cc][Kk][Ee][Rr]\.[Ii][Oo]/)?stack/wardryx:dev$'
  while IFS= read -r line; do
    line="$(printf '%b' "$line")"
    printf '%s\n' "$line" > "$scratch/box/.env"
    ref="$(resolved)"
    [[ "$ref" =~ $hub ]] || fail "compose reads no Docker Hub name in '$line' ('$ref'), so this spelling measured NOTHING"
    for build in 1 ""; do
      fresh_box
      printf '%s sha256:stranger\n' "$ref" > "$STUB_IMAGES"
      printf '%s\n' "$line" > "$scratch/box/.env"
      STUB_BUILD="$build" bash "$scratch/settle.sh" >/dev/null 2>&1 || fail "'$line' (build '$build') could not be settled"
      now="$(resolved)"
      # Settled into a name docker cannot pull or the published pin: nothing is left to refuse.
      case "$now" in "stack.invalid/wardryx:dev"|"$(img wardryx:v1)") continue ;; esac
      compose_names "$now" "" ""
      section spelling STUB_BUILD="$build" STUB_IMAGES="$STUB_IMAGES"
      hub_refused "'$line' (build '$build')" "$now"
    done
  done <<'TXT'
WARDRYX_IMAGE=stack/wardryx:dev
WARDRYX_IMAGE=stack/wardryx:dev 
WARDRYX_IMAGE=stack/wardryx:dev # mine
WARDRYX_IMAGE=stack/wardryx:dev\r
export WARDRYX_IMAGE=stack/wardryx:dev
WARDRYX_IMAGE = stack/wardryx:dev
  WARDRYX_IMAGE=stack/wardryx:dev
WARDRYX_IMAGE="stack/wardryx:dev" # mine
WARDRYX_IMAGE='stack/wardryx:dev' # mine
WARDRYX_IMAGE: stack/wardryx:dev
N=wardryx\nWARDRYX_IMAGE=stack/${N}:dev
WARDRYX_IMAGE=docker.io/stack/wardryx:dev
WARDRYX_IMAGE=index.docker.io/stack/wardryx:dev
WARDRYX_IMAGE=registry-1.docker.io/stack/wardryx:dev
TXT
fi
if ! awk '/^local_images_settle$/{a=NR} /^# ---- 3b\. delegation/{b=NR} END{exit !(a&&b&&a<b)}' install.sh; then
  fail "install.sh does not settle the local names before the first image of this run is used"
fi

if [ "$problems" -gt 0 ]; then
  echo
  echo "$problems problem(s). See CLAUDE.md invariant 44."
  exit 1
fi
echo "OK: the cosign binary runs only when its SHA-256 matches the pin, each TAIPANBOX image is held to its own"
echo "    repository's release workflow before its pull, optional profiles included, and one with no signer, a"
echo "    sibling's signature or another registry stops the install before that image is pulled. A name of"
echo "    an image built on the box is one no registry can answer for."
