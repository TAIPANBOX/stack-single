#!/usr/bin/env bash
#
# Enforces the retry part of CLAUDE.md invariants 44 and 84: a download the install depends on, and a
# signature check cosign could not finish, are tried again within a limit, and what is accepted does not change.
#
# HOW. The `# image-verify:` and `# tree-bootstrap:` blocks are lifted out of install.sh and run with a stub
# curl, a stub cosign, a stub sleep and the pinned cosign SHA-256 replaced by the stub's. Each stub follows a
# plan: one outcome a call, the last one repeating. No network, no Docker.
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
problems=0
bad() { printf 'FAIL downloads-are-retried: %s\n' "$*"; problems=$((problems + 1)); }

images="$(sed -n '/^# image-verify: begin$/,/^# image-verify: end$/p' install.sh)"
tree="$(sed -n '/^# tree-bootstrap: begin$/,/^# tree-bootstrap: end$/p' install.sh)"
for f in cosign_install image_verify; do
	grep -q "^$f() {" <<<"$images" || { bad "no $f() in the image-verify block: measured nothing"; exit 1; }
done
grep -q '^tree_bootstrap() {' <<<"$tree" || { bad "no tree_bootstrap() in the tree-bootstrap block: measured nothing"; exit 1; }

fx="$work/fx"
mkdir -p "$fx/bin" "$fx/src/stack-single"
printf 'services: {}\n' >"$fx/src/stack-single/compose.yaml"
printf 'STACK_VERSION="9.9.9"\necho "TREE RAN"\n' >"$fx/src/stack-single/install.sh"
(cd "$fx/src" && tar -czf "$fx/tree" stack-single)
cp "$fx/tree" "$fx/main"
printf 'GOOD\n' >"$fx/bundle"

cat >"$fx/bin/sha256sum" <<'STUB'
#!/usr/bin/env bash
hash() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1"; else /usr/bin/sha256sum "$1"; fi | cut -d' ' -f1; }
if [ "${1:-}" = -c ]; then
  read -r want file
  [ "$(hash "$file")" = "$want" ]
else
  printf '%s  %s\n' "$(hash "$1")" "$1"
fi
STUB
cat >"$fx/bin/sleep" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
# next KEY: the next outcome of KEY's plan, counting the call
cat >"$fx/bin/next" <<'STUB'
#!/usr/bin/env bash
echo "$1" >>"$CASE/calls"
n="$(grep -cx -- "$1" "$CASE/calls")"
read -r -a plan <<<"$(cat "$CASE/plan.$1" 2>/dev/null || echo ok)"
[ "$n" -le "${#plan[@]}" ] || n=${#plan[@]}
echo "${plan[$((n - 1))]}"
STUB
cat >"$fx/bin/curl" <<'STUB'
#!/usr/bin/env bash
out="" url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -w|--connect-timeout|--speed-limit|--speed-time|--retry|--retry-max-time) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
case "$url" in
  */cosign-linux-*) key=cosign ;;
  */releases/latest) key=latest ;;
  *.sigstore.json) key=bundle ;;
  */stack-single.tar.gz) key=tree ;;
  */main.tar.gz) key=main ;;
  *) echo "stub curl: unexpected $url" >&2; exit 3 ;;
esac
case "$(next "$key")" in
  ok) ;;
  cut) printf 'half' >"$out"; echo "curl: (18) transfer closed with bytes remaining" >&2; exit 18 ;;
  reset) echo "curl: (56) connection reset by peer" >&2; exit 56 ;;
  404) echo "curl: (22) The requested URL returned error: 404" >&2; exit 22 ;;
  tampered) if [ "$key" = cosign ]; then printf 'other bytes' >"$out"; else { cat "$FX/$key"; printf 'x'; } >"$out"; fi; exit 0 ;;
esac
if [ "$key" = latest ]; then
  : >"$out"
  printf '%s' "https://stub.invalid/releases/tag/v9.9.9"
  exit 0
fi
cp "$FX/$key" "$out"
STUB
cat >"$fx/cosign" <<'STUB'
#!/usr/bin/env bash
blob=""
[ "$1" != verify-blob ] || blob="${*: -1}"
case "$(next "$1")" in
  ok) ;;
  empty) echo "Error: no valid bundles exist in registry" >&2; exit 1 ;;
  tuf) echo "Error: getting trusted root: tuf: failed to fetch metadata" >&2; exit 1 ;;
  dial) echo 'Error: Get "https://ghcr.io/v2/": dial tcp: lookup ghcr.io: no such host' >&2; exit 1 ;;
  unsigned) echo "Error: no signatures found" >&2; exit 1 ;;
  wrongid) echo "Error: no matching CertificateIdentity found; no valid bundles exist in registry" >&2; exit 1 ;;
esac
if [ -n "$blob" ] && ! cmp -s "$blob" "$FX/tree"; then echo "Error: invalid signature when validating ASN.1 encoded signature" >&2; exit 1; fi
exit 0
STUB
chmod +x "$fx"/bin/* "$fx/cosign"
pin="$("$fx/bin/sha256sum" "$fx/cosign" | cut -d' ' -f1)"
images="$(sed -E "s/^(COSIGN_SHA256_[a-z0-9]+)=\"[0-9a-f]+\"/\1=\"$pin\"/" <<<"$images")"

harness() { # LAST_LINES TREE_BLOCK
	printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' 'SELF=""' 'STACK_VERSION="9.9.9"' \
		'say() { printf ">> %s\n" "$*"; }' 'note() { printf "   %s\n" "$*"; }' 'die() { printf "!! %s\n" "$*" >&2; exit 1; }' \
		"$images" "$2" "$1"
}
harness "" "$tree" >"$work/tree.sh"
harness 'image_verify "ghcr.io/taipanbox/wardryx:v1@sha256:'"$(printf 'a%.0s' $(seq 64))"'"; echo VERIFIED' \
	"$(grep -v '^tree_bootstrap "\$@"$' <<<"$tree")" >"$work/image.sh"

run() { # NAME SCRIPT [KEY=PLAN ...]; MAIN=1 for INSTALL_FROM_MAIN=1
	name="$1"
	local script="$2" p
	shift 2
	CASE="$work/case-$name"
	mkdir -p "$CASE/tmp" "$CASE/box/bin"
	: >"$CASE/calls"
	for p in "$@"; do printf '%s\n' "${p#*=}" >"$CASE/plan.${p%%=*}"; done
	[ "$script" != "$work/image.sh" ] || cp "$fx/cosign" "$CASE/box/bin/cosign"
	rc=0
	out="$(env -i PATH="$fx/bin:/usr/bin:/bin" HOME="$work" TMPDIR="$CASE/tmp" FX="$fx" CASE="$CASE" \
		STACK_DIR="$CASE/box" STACK_RELEASE_BASE=https://stub.invalid/releases \
		STACK_MAIN_TARBALL=https://stub.invalid/main.tar.gz INSTALL_FROM_MAIN="${MAIN:-}" \
		bash "$script" 2>&1 </dev/null)" || rc=$?
}
passes() { # WORD
	{ [ "$rc" = 0 ] && grep -q "$1" <<<"$out"; } || bad "$name: it did not pass (rc=$rc): $(tail -n 2 <<<"$out")"
}
refuses() { # WORDS
	{ [ "$rc" != 0 ] && grep -qF -- "$1" <<<"$out" && ! grep -qE 'TREE RAN|^VERIFIED' <<<"$out"; } \
		|| bad "$name: it was not refused with '$1' (rc=$rc): $(tail -n 2 <<<"$out")"
}
tries() { # KEY MIN MAX
	local n
	n="$(grep -cx -- "$1" "$work/case-$name/calls" || true)"
	{ [ "$n" -ge "$2" ] && [ "$n" -le "$3" ]; } || bad "$name: $1 was asked $n times, wanted $2 to $3"
}

# ---- downloads of a piped install -------------------------------------------------------------------
run clean "$work/tree.sh"; passes 'TREE RAN'
for key in latest tree bundle cosign; do
	run "cut-$key" "$work/tree.sh" "$key=cut ok"; passes 'TREE RAN'; tries "$key" 2 2
done
run reset-tree "$work/tree.sh" "tree=reset reset ok"; passes 'TREE RAN'; tries tree 3 3
MAIN=1 run cut-main "$work/tree.sh" "main=cut ok"; passes 'TREE RAN'; tries main 2 2
run dead-latest "$work/tree.sh" latest=cut; refuses 'which release is the latest. Nothing was changed'; tries latest 2 6
run dead-tree "$work/tree.sh" tree=cut; refuses 'could not fetch stack-single.tar.gz'; tries tree 2 6
run dead-cosign "$work/tree.sh" cosign=cut; refuses 'could not download cosign'; tries cosign 2 6
MAIN=1 run dead-main "$work/tree.sh" main=cut; refuses 'could not fetch the main branch'; tries main 2 6
run gone-bundle "$work/tree.sh" bundle=404; refuses 'carries no signature bundle'; tries bundle 1 1
run gone-cosign "$work/tree.sh" cosign=404; refuses 'could not download cosign'; tries cosign 1 1
run tampered-tree "$work/tree.sh" tree=tampered; refuses 'does not carry a signature'; tries tree 1 1; tries verify-blob 1 1
run tampered-cosign "$work/tree.sh" cosign=tampered; refuses 'does not match its pinned SHA-256'; tries cosign 1 1
run tree-trust-root "$work/tree.sh" "verify-blob=tuf ok"; passes 'TREE RAN'; tries verify-blob 2 2
run tree-wrong-identity "$work/tree.sh" verify-blob=wrongid; refuses 'does not carry a signature'; tries verify-blob 1 1

# ---- the signature of an image ------------------------------------------------------------------------
for t in empty dial tuf; do
	run "image-$t-then-good" "$work/image.sh" "verify=$t ok"; passes '^VERIFIED'; tries verify 2 2
done
run image-always-empty "$work/image.sh" verify=empty; refuses 'could not check the signature of ghcr.io/taipanbox/wardryx:v1'; tries verify 2 5
run image-always-tuf "$work/image.sh" verify=tuf; refuses 'could not reach the Sigstore trust root'; tries verify 2 5
run image-wrong-identity "$work/image.sh" verify=wrongid; refuses 'is signed, but not by the release workflow'; tries verify 1 1
run image-unsigned "$work/image.sh" verify=unsigned; refuses 'has no signature from the release workflow'; tries verify 1 1

# ---- no download goes round the one helper ------------------------------------------------------------
# A health probe (-m N) is not a download, and its answer installs nothing.
outside="$(sed '/^# fetch: begin$/,/^# fetch: end$/d' install.sh | grep -vE '^[[:space:]]*#' \
	| grep -E '(^|[;&|(!"[:space:]])curl[[:space:]]+-[A-Za-z]*[LI]' || true)"
[ -z "$outside" ] || bad "a download does not go through fetch: $outside"

[ "$problems" = 0 ] || exit 1
echo "OK: downloads-are-retried (invariants 44 and 84): a cut download and an unfinished signature check are tried again within a limit; a 404, another identity, an unsigned image and changed bytes are refused at once"
