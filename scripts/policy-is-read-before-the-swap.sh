#!/usr/bin/env bash
#
# Enforces invariant 95 of CLAUDE.md: the wardryx a run is about to start reads policy.yaml
# before any container is replaced, and a file it refuses stops the run with wardryx's own words.
#
# WHAT THIS IS ABOUT
#
# policy.yaml is the operator's file, and wardryx reads it once, at start. A line it does not
# accept is a wardryx that never starts, and the doors fail closed, so every agent call on the
# box is refused. Without this the first sign was one FAIL line, "wardryx answers inside", with
# the old container already gone. Three things are held:
#
#   A. the order: the question is asked once, after the last block that writes policy.yaml and
#      before anything starts or restarts a container;
#   B. the answers, on a stub docker: read, refused, and not asked;
#   C. the real thing: the pinned image on the starter file and on four files it refuses.
#
# WHAT THIS DOES NOT SEE
#
# A running box. CI's default install leg breaks the file under a live stack and reads that the
# same wardryx container still answers.
#
# AND IT REFUSES TO REPORT OK ON NOTHING
#
# No block, no pin, no starter file or no Docker: each fails, and says what was not measured.
#
# (teeth cases: scripts/gates-have-teeth.sh, "policy-is-read-before-the-swap: ...";
#  scenarios: features/the-policy-file-is-read-before-the-swap.feature)
set -euo pipefail
cd "$(dirname "$0")/.."

status=0
fail() {
	printf 'FAIL: %s\n' "$*"
	status=1
}

BLOCK="$(sed -n '/^# tool-hold: begin$/,/^# tool-hold: end$/p' install.sh)"
if ! grep -q '^policy_file_check() {' <<<"$BLOCK"; then
	printf 'FAIL: install.sh has no policy_file_check, so nothing reads policy.yaml before wardryx is replaced, and this measured NOTHING.\n'
	exit 1
fi
PIN="$(sed -nE 's/^ +image: \$\{WARDRYX_IMAGE:-(.*)\}$/\1/p' compose.yaml)"
STARTER="$(sed -n "/cat > policy.yaml <<'EOF'/,/^EOF\$/p" install.sh | sed '1d;$d')"
if [ -z "$PIN" ] || [ -z "$STARTER" ]; then
	printf 'FAIL: no wardryx pin in compose.yaml or no starter policy in install.sh, so this measured NOTHING.\n'
	exit 1
fi

# ---- A. the order ----------------------------------------------------------------------
first() { grep -n -m1 -E "$1" install.sh | cut -d: -f1 || true; } # no line is an answer the checks below name
ask="$(first '^policy_file_check$')"
[ "$(grep -c '^policy_file_check$' install.sh || true)" = 1 ] || fail "A: install.sh does not ask exactly once"
for writer in typed_risk_policy_apply tool_hold_policy_apply slo_policy_apply; do
	at="$(first "^$writer\$")"
	[ -n "$at" ] && [ "$at" -lt "${ask:-0}" ] || fail "A: $writer writes policy.yaml after the question, so the file wardryx starts with is not the one it read"
done
keep="$(first '^policy_file_keep$')"
[ -n "$keep" ] && [ "$keep" -lt "$(first '^typed_risk_policy_apply$')" ] || fail "A: the file is not kept before the first block that writes it, so a stopped run leaves it changed"
user="$(sed -n '/^  wardryx:$/,/^  [a-z]/s/^    user: "\(.*\)"$/\1/p' compose.yaml)"
[ -n "$user" ] || fail "A: compose.yaml names no user for wardryx, so the reader was NOT measured"
for starter in '^"\$\{COMPOSE\[@\]\}" .*up -d' '^trailryx_pin_apply$' '^ +"\$\{COMPOSE\[@\]\}" .*(restart|up -d) '; do
	at="$(first "$starter")"
	[ -n "$at" ] || { fail "A: install.sh has no line matching $starter, so the order was NOT measured"; continue; }
	[ "${ask:-999999}" -lt "$at" ] || fail "A: a container is started or restarted at line $at, before policy.yaml is read"
done

# ---- B. the answers, on a stub ---------------------------------------------------------
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/bin"
{
	cat <<'SH'
set -euo pipefail
say() { printf '>> %s\n' "$*"; }
note() { printf '   %s\n' "$*"; }
die() { printf 'die: %s\n' "$*"; exit 1; }
compose_image() { printf '%s' "${STUB_IMAGE-example/wardryx:this-run}"; }
SH
	printf '%s\n' "$BLOCK"
} >"$scratch/lib.sh"
cat >"$scratch/bin/docker" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LOG"
[ -z "${SAYS:-}" ] || printf '%b\n' "$SAYS" >&2
exit "${ANSWER:-0}"
STUB
chmod +x "$scratch/bin/docker"
asked() { # ENV...: one question about a file with one line in it
	rm -rf "$scratch/box"
	mkdir -p "$scratch/box"
	printf 'mine\n' >"$scratch/box/policy.yaml"
	env PATH="$scratch/bin:$PATH" STACK_DIR="$scratch/box" LOG="$scratch/box/log" "$@" \
		bash -c ". '$scratch/lib.sh'; policy_file_check; printf 'went on\n'" 2>&1 || printf 'stopped\n'
}
out="$(asked)"
grep -q '^went on$' <<<"$out" || fail "B1: a file wardryx reads stopped the run: $out"
grep -q 'example/wardryx:this-run check ' "$scratch/box/log" || fail "B1: the image asked is not the one this run starts"
grep -q -- "$scratch/box/policy.yaml:/etc/wardryx/policy.yaml:ro" "$scratch/box/log" || fail "B1: the file asked about is not the box's, read only"
grep -q -- "--user $user " "$scratch/box/log" || fail "B1: the file is not read as the user compose runs wardryx as, so a file only that user can or cannot read is answered wrong"
grep -q -- '--network none' "$scratch/box/log" || fail "B1: the question is asked with a network"

out="$(asked ANSWER=1 SAYS='wardryx: load policy: policy: parse /etc/wardryx/policy.yaml: document 2: yaml: unmarshal errors:\n  line 7: field deny_tols not found')"
grep -q '^stopped$' <<<"$out" || fail "B2: a file wardryx refuses did not stop the run"
grep -qF 'field deny_tols not found' <<<"$out" || fail "B2: the stop does not say what wardryx said, to its last line"
grep -qF "parse $scratch/box/policy.yaml" <<<"$out" || fail "B2: the stop names a path inside the container and not the operator's file"
grep -qi 'no container was replaced' <<<"$out" || fail "B2: the stop does not say that what was running still runs"
[ "$(cat "$scratch/box/policy.yaml")" = mine ] || fail "B2: the stop changed the operator's file"

# Docker's own failure (125 to 127) is not wardryx's answer: a run must not stop on it, or say it read the file.
out="$(asked ANSWER=125 SAYS='docker: no such image')"
grep -q '^went on$' <<<"$out" || fail "B3: a question docker could not put stopped the run"
grep -q 'could not be asked' <<<"$out" || fail "B3: a question docker could not put passes with no word"

# On a box whose hold is not in the file yet, the operator's own broken line must not be blamed on the hold.
out="$(
	rm -rf "$scratch/box"
	mkdir -p "$scratch/box"
	printf 'mine\n' >"$scratch/box/policy.yaml"
	env PATH="$scratch/bin:$PATH" STACK_DIR="$scratch/box" LOG="$scratch/box/log" ANSWER=1 SAYS='wardryx: load policy: line 3' TOOL_HOLD_ON=1 \
		bash -c ". '$scratch/lib.sh'; TOOL_HOLD_ON=1; tool_hold_policy_apply" 2>&1 || true
)"
grep -q 'does not load the tool hold' <<<"$out" && fail "B4: a file wardryx refuses without the hold is blamed on the hold, with the advice to turn it off"
grep -qF 'line 3' <<<"$out" || fail "B4: the stop does not say what wardryx said"

# A wardryx too old for the hold, and an operator's file it does load: that one is the hold's to say.
cat >"$scratch/bin/docker" <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in *:/etc/wardryx/policy.yaml:ro)
	grep -q "$REFUSE" "${a%%:*}" || exit 0
	printf 'wardryx: load policy: %s\n' "$REFUSE" >&2
	exit 1 ;; esac; done
STUB
blocks() { # REFUSE SCRIPT: the blocks run over a box with one line of the operator's
	rm -rf "$scratch/box"
	mkdir -p "$scratch/box"
	printf 'mine\n' >"$scratch/box/policy.yaml"
	env PATH="$scratch/bin:$PATH" STACK_DIR="$scratch/box" REFUSE="$1" \
		bash -c ". '$scratch/lib.sh'; TOOL_HOLD_ON=1; policy_file_keep; $2" 2>&1 || true
}
out="$(blocks when_no_grant tool_hold_policy_apply)"
grep -q 'does not load the tool hold' <<<"$out" || fail "B5: a wardryx that refuses the hold alone is not said to: $out"

# A stopped run gives the file back as it was. A block left in it would read as nothing to do on the next
# run, and wardryx would go on with the policy it started with.
out="$(blocks mine 'tool_hold_reads() { :; }; tool_hold_policy_apply; grep -c "^# tool-hold: begin" "$STACK_DIR/policy.yaml"; policy_file_check')"
grep -qx 1 <<<"$out" || fail "B6: the block was not written, so putting the file back was NOT measured: $out"
[ "$(cat "$scratch/box/policy.yaml")" = mine ] || fail "B6: a stopped run leaves its own block in policy.yaml, and the next run does not restart wardryx for it"
[ "$(ls "$scratch/box")" = policy.yaml ] || fail "B6: a stopped run leaves a file beside policy.yaml"

# ---- C. the pinned image ---------------------------------------------------------------
if ! docker info >/dev/null 2>&1; then
	fail "C: no Docker here, so the pinned image was NOT asked"
	exit 1
fi
docker image inspect "$PIN" >/dev/null 2>&1 || docker pull -q "$PIN" >/dev/null
real() { # TEXT: the pinned image's answer about it
	rm -rf "$scratch/box"
	mkdir -p "$scratch/box"
	chmod 0755 "$scratch" "$scratch/box"
	printf '%s\n' "$1" >"$scratch/box/policy.yaml"
	chmod 0644 "$scratch/box/policy.yaml"
	STACK_DIR="$scratch/box" STUB_IMAGE="$PIN" bash -c ". '$scratch/lib.sh'; policy_file_check; printf 'went on\n'" 2>&1 || printf 'stopped\n'
}
out="$(real "$STARTER")"
grep -q '^went on$' <<<"$out" || fail "C: the pinned wardryx refuses the starter file: $out"
grep -q 'could not be asked' <<<"$out" && fail "C: the pinned image was not asked: $out"
refuses() { # NAME LINES WORDS
	out="$(real "$STARTER"$'\n'"$2")"
	grep -q '^stopped$' <<<"$out" || fail "C: $1 did not stop the run: $out"
	grep -qF -- "$3" <<<"$out" || fail "C: $1: the stop does not say '$3': $out"
}
refuses 'a deny_tool of blanks' $'- name: mine\n  target: "*"\n  deny_tool: [""]' 'deny_tool holds only blank entries'
refuses 'a misspelled field' $'- name: mine\n  target: "*"\n  deny_tols: [rm]' 'deny_tols'
refuses 'a line that is not YAML' $'- name: mine\n  target: "*\n' 'yaml'
refuses 'a rule with no target' $'- name: mine\n  deny_tool: [rm]' 'target is required'

if [ "$status" = 0 ]; then
	printf 'OK: policy.yaml is read by the wardryx this run starts, after its last change and before any container is replaced, and a refusal says what wardryx said (invariant 95).\n'
fi
exit "$status"
