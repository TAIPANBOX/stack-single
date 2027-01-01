#!/usr/bin/env bash
#
# Enforces invariant 66 of CLAUDE.md: an agent whose error budget is spent is held
# for a person, on a box where nobody chose anything.
#
# WHAT THIS IS ABOUT
#
# wardryx 2.5.0 can hold an agent while verdryx says its budget is spent, and for
# two releases no stack set the variable that reads the file, ran anything that
# wrote it, or carried a rule that read the signal. Every check was green, because
# each half was true on its own. Four things have to hold together, and any one of
# them gone leaves a box that reports `signal_events: ok` and never holds anybody:
#
#   A. the routine: `verdryx-slo` runs in its profile on the console's image with
#      the image's entrypoint replaced, on no network, read only, reading the
#      traces read only, under a uid nothing else runs as, and it names the event
#      file and sets holds apart (a hold must not spend the budget that caused it);
#   B. the file: init-volumes pre-creates it under that uid, mode 0640, so only the
#      routine can write it and wardryx, in the bus group, can read it;
#   C. the reader: wardryx is handed WARDRYX_SIGNAL_EVENTS and its age from .env;
#   D. the installer: lifted and run in scratch boxes. By default it writes the path
#      and one managed rule; a second run changes nothing; SLO_HOLD_TARGET narrows
#      the rule, `none` leaves it out and keeps the measuring; SLO_SIGNAL=0 removes
#      both; a bad value is refused; the operator's lines stay byte for byte; and
#      with the risk hold's block on the same box, a second run moves neither.
#
# It also holds the routine's sibling to the same shape: verdryx-drift ran the
# console's image with no entrypoint, so the console server refused /bin/sh as an
# argument and the routine could never have started.
#
# WHAT THIS DOES NOT SEE
#
# Whether the pinned image can read a trace. That is pyarrow in the image, and
# stack-k8s's console-image workflow runs it where the image is built.
#
# AND IT REFUSES TO REPORT OK ON NOTHING
#
# No compose.yaml, no such service, no slo-signal block in install.sh, or no starter
# policy: each fails.
set -euo pipefail
cd "$(dirname "$0")/.."

status=0
fail() {
	printf 'FAIL: %s\n' "$*"
	status=1
}

[ -f compose.yaml ] || {
	printf 'FAIL: compose.yaml is not there, so this measured NOTHING.\n'
	exit 1
}

python3 - compose.yaml <<'PY' || status=1
import re
import sys

text = open(sys.argv[1]).read()
blocks, section, current = {}, None, None
for line in text.split("\n"):
    top = re.match(r"^([a-z-]+):\s*$", line)
    if top:
        section, current = top.group(1), None
        continue
    m = re.match(r"^  ([a-z0-9-]+):\s*$", line)
    if m and section == "services":
        current = m.group(1)
        blocks[current] = []
        continue
    if section == "services" and current is not None and not line.lstrip().startswith("#"):
        blocks[current].append(line)

bad = []
FILE = "/var/lib/stack/events/verdryx.ndjson"
slo = "\n".join(blocks.get("verdryx-slo", []))
if not slo:
    print("FAIL: compose.yaml has no verdryx-slo service, so this measured NOTHING.")
    sys.exit(1)
wants = {
    'profiles: ["slo-signal"]': "it is not in the slo-signal profile",
    'entrypoint: ["/bin/sh", "-c"]': "it does not replace the console image's entrypoint, which refuses /bin/sh as an argument",
    "VERDRYX_EVENTS_PATH: " + FILE: "it does not name " + FILE,
    "network_mode: none": "it has a network, and it calls nothing",
    "read_only: true": "its root is writable",
    "- traces:/var/lib/stack/traces:ro": "it can write the traces it reads",
    "- events:/var/lib/stack/events": "it cannot reach the bus",
    "--holds-spend-no-budget": "a hold would spend the budget that caused it, and a working agent could never earn it back",
    "--window": "it names no window, so a budget measured here is not the one the docs describe",
    "gateway-openai": "it measures the Anthropic door alone",
}
for want, why in wants.items():
    if want not in slo:
        bad.append(f"verdryx-slo: {why} (no `{want}`)")
if "|| true" in slo:
    bad.append("verdryx-slo: a failed measurement is swallowed, and a routine that cannot measure then looks like a fleet with nothing to report")

m = re.search(r'user: "(\d+):(\d+)"', slo)
uid = m.group(1) if m else None
if not m:
    bad.append("verdryx-slo: it names no user, so the file is not its alone")
elif m.group(2) != "10001":
    bad.append("verdryx-slo: its group is not the bus group")
else:
    for name, block in blocks.items():
        if name != "verdryx-slo" and any(re.search(rf'user: "{uid}:', l) for l in block):
            bad.append(f"verdryx-slo: {name} runs as the same uid {uid}, so the file is not the routine's alone")

init = "\n".join(blocks.get("init-volumes", []))
if "/vol/events/verdryx.ndjson ] || : > /vol/events/verdryx.ndjson" not in init:
    bad.append("init-volumes: it does not pre-create verdryx.ndjson, and the routine cannot create in the bus")
if uid and f"chown {uid}:10001 /vol/events/verdryx.ndjson; chmod 0640 /vol/events/verdryx.ndjson" not in init:
    bad.append(f"init-volumes: verdryx.ndjson is not {uid}:10001 0640, so the routine alone does not hold it")

ward = "\n".join(blocks.get("wardryx", []))
if "WARDRYX_SIGNAL_EVENTS: ${WARDRYX_SIGNAL_EVENTS:-}" not in ward:
    bad.append("wardryx: it is not handed WARDRYX_SIGNAL_EVENTS, so nothing reads the budget")
if "WARDRYX_SIGNAL_EVENTS_MAX_AGE: ${WARDRYX_SIGNAL_EVENTS_MAX_AGE:-}" not in ward:
    bad.append("wardryx: it is not handed WARDRYX_SIGNAL_EVENTS_MAX_AGE, so the operator cannot set how long an event signals")
if "- events:/var/lib/stack/events" not in ward:
    bad.append("wardryx: it does not mount the bus, so it cannot read the file")

drift = "\n".join(blocks.get("verdryx-drift", []))
if 'entrypoint: ["/bin/sh", "-c"]' not in drift:
    bad.append("verdryx-drift: it does not replace the console image's entrypoint, so it cannot start")

for b in bad:
    print("FAIL: " + b)
sys.exit(1 if bad else 0)
PY

BLOCK="$(sed -n '/^# slo-signal: begin$/,/^# slo-signal: end$/p' install.sh)"
[ -z "$BLOCK" ] || BLOCK="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$BLOCK"
STARTER="$(sed -n "/cat > policy.yaml <<'EOF'/,/^EOF\$/p" install.sh | sed '1d;$d')"
if [ -z "$BLOCK" ] || ! grep -q '^slo_policy_apply()' <<<"$BLOCK"; then
	printf 'FAIL: install.sh has no slo-signal block with slo_policy_apply, so the installer was NOT measured.\n'
	exit 1
fi
if [ -z "$STARTER" ]; then
	printf 'FAIL: install.sh has no starter policy.yaml, so the rule has nothing to be written into and NOTHING was measured.\n'
	exit 1
fi
for call in slo_resolve slo_apply slo_policy_apply; do
	grep -q "^$call\$" install.sh || fail "install.sh never calls $call"
done
grep -q 'then UP_PROFILES+=(--profile slo-signal); fi' install.sh || fail "install.sh never starts the slo-signal profile"
grep -q '^PROFILES_INSTALLED=.* slo-signal' install.sh || fail "install.sh does not list slo-signal as a profile it starts and removes"
grep -q 'SLO_POLICY_CHANGED:-0}" = 1' install.sh || fail "a run that changes the rule does not restart wardryx, and wardryx reads policy.yaml at start"

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
starter_file="$scratch/starter.yaml"
printf '%s\n' "$STARTER" >"$starter_file"
run() { # DIR ENV...: resolve, apply and manage the policy in DIR
	local d="$1"
	shift
	(
		cd "$d" || exit 99
		env -i PATH="$PATH" HOME="$d" STACK_DIR="$d" BLOCK="$BLOCK" "$@" bash -c '
			set -euo pipefail
			note() { :; }
			die() { printf "die: %s\n" "$*"; exit 1; }
			typed_set_env() {
				local tmp; tmp="$(mktemp)"
				{ grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$tmp"
				printf "%s=\x27%s\x27\n" "$1" "$2" >>"$tmp"
				cat "$tmp" >"$STACK_DIR/.env"; rm -f "$tmp"
			}
			eval "$BLOCK"
			slo_resolve
			slo_apply
			slo_policy_apply
			printf "on=%s changed=%s\n" "$SLO_SIGNAL_ON" "${SLO_POLICY_CHANGED:-0}"'
		printf 'rc=%s\n' "$?"
	) 2>&1
}
box() {
	local d
	d="$(mktemp -d "$scratch/box.XXXXXX")"
	printf 'SENTINEL=1\n' >"$d/.env"
	cp "$starter_file" "$d/policy.yaml"
	printf '%s' "$d"
}
rc_of() { sed -n 's/^rc=//p' <<<"$1" | tail -1; }
envval() { sed -n "s/^$2='\(.*\)'\$/\1/p" "$1/.env"; }

# D1. nothing said: on, the path, one rule on every agent.
d="$(box)"
out="$(run "$d")"
[ "$(rc_of "$out")" = 0 ] || fail "D1: a run with nothing said was refused: $out"
[ "$(envval "$d" WARDRYX_SIGNAL_EVENTS)" = /var/lib/stack/events/verdryx.ndjson ] || fail "D1: .env does not hand wardryx the file"
[ "$(grep -c '^- name: slo-burn-hold$' "$d/policy.yaml" || true)" = 1 ] || fail "D1: policy.yaml does not carry exactly one slo-burn-hold rule"
rule="$(sed -n '/^# slo-burn-hold: begin/,/^# slo-burn-hold: end/p' "$d/policy.yaml")"
grep -q '^  target: "\*"$' <<<"$rule" || fail "D1: the rule does not cover every agent, one whose id has no agent:// included"
[ "$(envval "$d" SLO_HOLD_TARGET)" = 'agent://*' ] || fail "D1: .env does not keep every agent as agent://*, the form an earlier release reads after a rollback"
for every in '*' 'agent://*'; do
	d2="$(box)"; out="$(run "$d2" SLO_HOLD_TARGET="$every")"
	grep -q '^  target: "\*"$' "$d2/policy.yaml" || fail "D1: SLO_HOLD_TARGET='$every' is not every agent: $out"
done
grep -q '^    name: slo_burn$' <<<"$rule" || fail "D1: the rule reads no slo_burn signal"
grep -q 'values: \[exhausted, fast_burn\]' <<<"$rule" || fail "D1: the rule does not hold on exhausted and fast_burn"
grep -q 'min_probability: 1$' <<<"$rule" || fail "D1: the rule names no probability, and wardryx does nothing with a rule that has none"
grep -q 'when_absent' <<<"$rule" && fail "D1: the rule sets when_absent, and a broken file would then hold every tool call on the box"
head -n "$(wc -l <"$starter_file")" "$d/policy.yaml" | cmp -s - "$starter_file" || fail "D1: the operator's lines changed"
grep -q '^SENTINEL=1$' "$d/.env" || fail "D1: a line of .env this block does not own went away"

# D2. the second run is the real test: nothing moves.
before="$(cat "$d/policy.yaml")"
out="$(run "$d")"
[ "$(rc_of "$out")" = 0 ] && grep -q 'changed=0' <<<"$out" || fail "D2: a second run changed policy.yaml: $out"
[ "$before" = "$(cat "$d/policy.yaml")" ] || fail "D2: a second run rewrote the rule"

# D3. a narrower target is written and survives a run that says nothing.
out="$(run "$d" SLO_HOLD_TARGET='agent://acme.example/*')"
grep -q 'changed=1' <<<"$out" || fail "D3: a new target did not change policy.yaml: $out"
grep -q 'target: "agent://acme.example/\*"' "$d/policy.yaml" || fail "D3: the rule does not carry the target it was given"
out="$(run "$d")"
grep -q 'target: "agent://acme.example/\*"' "$d/policy.yaml" || fail "D3: the target did not survive a re-run"
[ "$(grep -c '^- name: slo-burn-hold$' "$d/policy.yaml" || true)" = 1 ] || fail "D3: a re-run wrote a second rule"

# D3b. a list of globs is one rule per glob (wardryx takes one target a rule), each with the same signal
# body, the first keeping the name a single glob has always had. A re-run, with or without the variable,
# moves nothing, and a shorter list takes the extra rule away.
d="$(box)"
LIST='agent://a.example/slo/*,agent://a.example/lab/hermes-*'
out="$(run "$d" SLO_HOLD_TARGET="$LIST")"
[ "$(rc_of "$out")" = 0 ] || fail "D3b: a list of two globs was refused: $out"
[ "$(grep -c '^- name: slo-burn-hold' "$d/policy.yaml" || true)" = 2 ] || fail "D3b: two globs did not write two rules"
grep -q '^- name: slo-burn-hold$' "$d/policy.yaml" || fail "D3b: the first rule lost the name a single glob has"
grep -q '^- name: slo-burn-hold-2$' "$d/policy.yaml" || fail "D3b: the second rule is not slo-burn-hold-2"
grep -q 'target: "agent://a.example/slo/\*"' "$d/policy.yaml" || fail "D3b: the first glob is not a target"
grep -q 'target: "agent://a.example/lab/hermes-\*"' "$d/policy.yaml" || fail "D3b: the second glob is not a target"
[ "$(grep -c '^    name: slo_burn$' "$d/policy.yaml" || true)" = 2 ] || fail "D3b: a rule reads no slo_burn signal"
[ "$(grep -c 'values: \[exhausted, fast_burn\]' "$d/policy.yaml" || true)" = 2 ] || fail "D3b: a rule does not hold on exhausted and fast_burn"
[ "$(grep -c 'min_probability: 1$' "$d/policy.yaml" || true)" = 2 ] || fail "D3b: a rule names no probability"
grep -q 'when_absent' "$d/policy.yaml" && fail "D3b: a rule sets when_absent"
head -n "$(wc -l <"$starter_file")" "$d/policy.yaml" | cmp -s - "$starter_file" || fail "D3b: the operator's lines changed"
[ "$(envval "$d" SLO_HOLD_TARGET)" = "$LIST" ] || fail "D3b: .env does not keep the list"
before="$(cat "$d/policy.yaml")"
out="$(run "$d" SLO_HOLD_TARGET="$LIST")"
grep -q 'changed=0' <<<"$out" || fail "D3b: the same list on a re-run changed policy.yaml: $out"
out="$(run "$d")"
grep -q 'changed=0' <<<"$out" || fail "D3b: a re-run without the variable changed policy.yaml: $out"
[ "$before" = "$(cat "$d/policy.yaml")" ] || fail "D3b: a re-run moved the rules"
[ "$(envval "$d" SLO_HOLD_TARGET)" = "$LIST" ] || fail "D3b: a re-run lost the saved list"
out="$(run "$d" SLO_HOLD_TARGET='agent://a.example/slo/*')"
grep -q 'changed=1' <<<"$out" || fail "D3b: a shorter list did not change policy.yaml: $out"
grep -q 'slo-burn-hold-2' "$d/policy.yaml" && fail "D3b: a shorter list left the second rule"
[ "$(grep -c '^- name: slo-burn-hold$' "$d/policy.yaml" || true)" = 1 ] || fail "D3b: a shorter list lost the first rule"
# three globs
d="$(box)"
out="$(run "$d" SLO_HOLD_TARGET='agent://a/*,agent://b/*,agent://c/x-*')"
grep -q '^- name: slo-burn-hold-3$' "$d/policy.yaml" || fail "D3b: three globs did not write a third rule: $out"

# D3c. a bad list is refused with nothing changed: an empty entry, none beside a glob, every agent beside
# another glob, a repeated glob, a bad entry anywhere, a space, and more entries than a box needs.
many="$(printf 'agent://n%s/*,' {1..17})"
for bad in 'agent://a/*,,agent://b/*' 'agent://a/*,' ',agent://a/*' 'none,agent://a/*' 'agent://a/*,none' \
	'agent://*,agent://a/*' 'agent://a/*,agent://*' 'agent://a/*,agent://a/*' 'agent://a/*,everything' \
	'everything,agent://a/*' 'agent://a/*,agent://b"x' 'agent://a/*, agent://b/*' "${many%,}"; do
	d="$(box)"
	out="$(run "$d" SLO_HOLD_TARGET="$bad")"
	[ "$(rc_of "$out")" != 0 ] || fail "D3c: the list '$bad' was accepted"
	cmp -s "$d/policy.yaml" "$starter_file" || fail "D3c: the refused list '$bad' changed policy.yaml"
	grep -q '^SLO_HOLD_TARGET=' "$d/.env" && fail "D3c: the refused list '$bad' reached .env"
	grep -qF -- "$bad" <<<"${out//$'\n'/ }" && [ ${#bad} -gt 5 ] && fail "D3c: the refusal of '$bad' echoes it"
done

# D3d. exactly 16 globs are accepted, with a sixteenth rule, and a directory called `agent:` in the working
# directory and in the box changes nothing: a glob is a glob, never a pathname (reproduced on the first
# draft, which split the list with an unquoted expansion and wrote a rule per file it matched).
sixteen="$(printf 'agent://n%s/*,' {1..16})"
d="$(box)"
out="$(run "$d" SLO_HOLD_TARGET="${sixteen%,}")"
[ "$(rc_of "$out")" = 0 ] || fail "D3d: sixteen globs were refused: $out"
grep -q '^- name: slo-burn-hold-16$' "$d/policy.yaml" || fail "D3d: sixteen globs did not write a sixteenth rule"
[ "$(grep -c '^- name: slo-burn-hold' "$d/policy.yaml" || true)" = 16 ] || fail "D3d: sixteen globs did not write sixteen rules"
for sh in 1 2; do
	d="$(box)"
	mkdir -p "$d/agent:/acme.example"
	touch "$d/agent:/acme.example/other" "$d/agent:/acme.example/planted"
	if [ "$sh" = 1 ]; then want='agent://acme.example/*'; else want='agent://acme.example/*,agent://b.example/*'; fi
	out="$(run "$d" SLO_HOLD_TARGET="$want")"
	[ "$(rc_of "$out")" = 0 ] || fail "D3d: the glob with a planted directory was refused: $out"
	grep -q 'target: "agent://acme.example/other"' "$d/policy.yaml" && fail "D3d: a glob was expanded as a pathname"
	grep -q 'target: "agent://acme.example/\*"' "$d/policy.yaml" || fail "D3d: the glob did not stay a glob"
	[ "$(grep -c '^- name: slo-burn-hold' "$d/policy.yaml" || true)" = "$sh" ] || fail "D3d: $sh glob(s) did not write $sh rule(s) beside a planted directory"
done

# D3e. a list in another order is another policy, and says so: it is rewritten once and then stays.
d="$(box)"
run "$d" SLO_HOLD_TARGET='agent://a/*,agent://b/*' >/dev/null
out="$(run "$d" SLO_HOLD_TARGET='agent://b/*,agent://a/*')"
grep -q 'changed=1' <<<"$out" || fail "D3e: a list in another order did not rewrite policy.yaml: $out"
out="$(run "$d")"
grep -q 'changed=0' <<<"$out" || fail "D3e: the reordered list moved again on a re-run: $out"

# D4. none: measured and recorded, and nobody held.
d="$(box)"
out="$(run "$d" SLO_HOLD_TARGET=none)"
[ "$(rc_of "$out")" = 0 ] || fail "D4: SLO_HOLD_TARGET=none was refused: $out"
cmp -s "$d/policy.yaml" "$starter_file" || fail "D4: with none the policy is not the starter"
[ "$(envval "$d" WARDRYX_SIGNAL_EVENTS)" = /var/lib/stack/events/verdryx.ndjson ] || fail "D4: with none wardryx stopped reading the file"

# D5. off: the rule and the path are both gone, and the operator's rule stays.
d="$(box)"
run "$d" >/dev/null
printf -- '- name: mine\n  target: agent://x/*\n  deny_tool: [rm]\n' >>"$d/policy.yaml"
out="$(run "$d" SLO_SIGNAL=0)"
[ "$(rc_of "$out")" = 0 ] && grep -q 'on=0' <<<"$out" || fail "D5: SLO_SIGNAL=0 was refused: $out"
grep -q 'slo-burn-hold' "$d/policy.yaml" && fail "D5: with the flag off the rule stayed"
grep -q '^- name: mine$' "$d/policy.yaml" || fail "D5: turning the flag off took an operator's rule with it"
grep -q '^WARDRYX_SIGNAL_EVENTS=' "$d/.env" && fail "D5: with the flag off wardryx still reads the file"
out="$(run "$d")"
grep -q 'on=0' <<<"$out" || fail "D5: SLO_SIGNAL=0 did not survive a re-run: $out"

# D6. what cannot be written into a YAML rule, or is not a flag, is refused.
for bad in 'SLO_SIGNAL=2' 'SLO_HOLD_TARGET=everything' 'SLO_HOLD_TARGET=agent://a"b' $'SLO_HOLD_TARGET=agent://a\nb'; do
	d="$(box)"
	out="$(run "$d" "$bad")"
	[ "$(rc_of "$out")" != 0 ] || fail "D6: ${bad//$'\n'/\\n} was accepted"
	cmp -s "$d/policy.yaml" "$starter_file" || fail "D6: a refused value changed policy.yaml"
done

# D7. Both managed blocks on one box: a second run moves neither. Each block took itself out and went
# back at the end, so with two of them every run rewrote policy.yaml and restarted wardryx. Measured on
# forge 2026-11-07, on the second run of 1.6.3; a box with one block never shows it.
PBLOCK="$(sed -n '/^# typed-risk-policy: begin$/,/^# typed-risk-policy: end$/p' install.sh)"
if [ -z "$PBLOCK" ]; then
	fail "D7: install.sh has no typed-risk-policy block, so two blocks on one box were NOT measured"
else
	both() {
		(
			cd "$1" || exit 99
			env -i PATH="$PATH" HOME="$1" STACK_DIR="$1" BLOCK="$BLOCK" PBLOCK="$PBLOCK" bash -c '
				set -euo pipefail
				note() { :; }
				die() { printf "die: %s\n" "$*"; exit 1; }
				typed_set_env() { :; }
				eval "$PBLOCK"
				eval "$BLOCK"
				TYPED_RISK_ON=1
				slo_resolve
				typed_risk_policy_apply
				slo_policy_apply
				printf "typed=%s slo=%s\n" "$TYPED_RISK_POLICY_CHANGED" "$SLO_POLICY_CHANGED"'
		) 2>&1
	}
	d="$(box)"
	out="$(both "$d")"
	grep -q 'typed=1 slo=1' <<<"$out" || fail "D7: the first run did not write both blocks: $out"
	before="$(cat "$d/policy.yaml")"
	out="$(both "$d")"
	grep -q 'typed=0 slo=0' <<<"$out" || fail "D7: a second run with both blocks reports a change, so it restarts wardryx for nothing: $out"
	[ "$before" = "$(cat "$d/policy.yaml")" ] || fail "D7: a second run with both blocks moved them"
fi

[ "$status" = 0 ] || exit 1
echo "OK: the routine, the file, the reader and the rule are wired, on by default and off as a set"
