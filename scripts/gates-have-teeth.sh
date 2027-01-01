#!/usr/bin/env bash
# Checks that the gates in `scripts/` still FAIL on the faults they exist to
# catch, still PASS on what they must not catch, and REFUSE to report success
# when they measured nothing at all.
#
# WHY
#
# Every gate here parses text, and a text parser does not break loudly: it
# stops matching and reports success. The mutants that proved each one existed
# as prose, in commit messages and in the `*(gate: ...)*` markers in CLAUDE.md,
# which is a record of what was true once. Nothing ran them again.
#
# A gate that has quietly stopped catching anything looks exactly like a gate
# with nothing to catch, and stays that way until the fault it guards ships.
#
# WHY THE THIRD PROPERTY IS SEPARATE FROM THE FIRST
#
# Because here too it found a real hole, the second in the estate on the same
# day, and the same shape as stack-k8s's.
#
# `build-context-complete.sh` printed "OK: 0 build-context path(s) across 5
# Dockerfiles, every one present" and exited 0 when no COPY or ADD source
# matched the `images/` prefix. The count was already only 1, so ONE Dockerfile
# refactor in stack-k8s emptied the check without touching this repository.
# That seam, between two repositories neither of which knows the other exists,
# is the exact thing the gate was written for. Fixed in the commit before this
# one; the case below is what keeps it fixed.
#
# None of the four gates here said anything about measuring nothing before
# today, which is why all four were checked by hand for that property rather
# than trusted.
#
# HOW IT MUTATES WITHOUT LEAVING A MESS
#
# It edits tracked files in place, so it refuses to start unless the tree is
# clean, restores with `git checkout` after every case, restores again from a
# trap on any exit path including a kill, and asserts the tree is clean before
# reporting success.
#
#
# A GATE THAT IS ALREADY FAILING CANNOT BE JUDGED
#
# No case proves anything if the gate was already failing before the mutation.
# So every case runs the gate on the UNMUTATED tree first and reports
# UNJUDGEABLE. Found on 2026-08-09 in it-rat, where one gate was legitimately
# red and a case against it would have been indistinguishable from a working
# one.
#
# It covered only the fail-cases at first, which left the mirror of the same
# bug: on a red gate a pass-case reports OVEREAGER, "the gate failed on
# something it must not catch", and sends the reader to look at a harmless
# mutation. The verdict was being given without the predicate it depends on.
#
# A MUTATION THAT DID NOT APPLY PROVES NOTHING
#
# Every edit asserts it changed the file. A case whose edit applied nothing is
# a failure here, not a pass. That is not hypothetical: five such mutations
# were caught across idryx and tokenfuse on 2026-08-09, and three of the five
# had been verified BY HAND against the same gate minutes earlier. The hand
# version and the harness version differ only in how many layers of quoting sit
# between the text and python, which is exactly the difference nobody sees.

# A running bash reads its script file as it goes. Some cases below edit this
# file and then `git reset` it, which replaces the file under the shell, so the
# run continues from a copy of itself that no case touches. The copy is removed
# on exit.
if [ "${TEETH_RUN_COPY:-}" != "$0" ]; then
	run_copy="$(mktemp)" || exit 1
	cp "$0" "$run_copy" || exit 1
	TEETH_RUN_COPY="$run_copy" exec "$BASH" "$run_copy" "$@"
fi
discard_copy() {
	if [ "${TEETH_RUN_COPY:-}" = "$0" ]; then
		rm -f "$0"
	fi
}
trap discard_copy EXIT

set -uo pipefail
# The one case of volumes-are-reowned.sh that is about size alone (200000 files): small here, where the gate runs once
# for each planted fault and none of them is about size. The gate's own run keeps the full number.
export REOWN_MANY=2000
cd "$(git rev-parse --show-toplevel)" || exit 1

# Two switches, read before anything else. Unset, a run is the whole list.
#
# TEETH_SHARD=i/N runs only the cases whose position k (1-based, in the order
# they are written) has (k - 1) % N == i - 1. CI runs the shards as parallel
# jobs; scripts/teeth-shards-cover-every-case.sh proves that together they run
# every case once.
#
# TEETH_LIST=1 prints each case name, one per line, and runs none of them. It
# mutates nothing, so it must not reset a tree that holds someone's work: the
# names go to fd 3, everything else to /dev/null, and restore() does nothing.
shard_i=""
shard_n=""
ran=0
if [ -n "${TEETH_SHARD:-}" ]; then
	shard_i="${TEETH_SHARD%/*}"
	shard_n="${TEETH_SHARD#*/}"
	if ! grep -Eq '^[0-9]+/[0-9]+$' <<<"$TEETH_SHARD" ||
		[ "$shard_i" -lt 1 ] || [ "$shard_i" -gt "$shard_n" ]; then
		printf 'TEETH_SHARD must be i/N with 1 <= i <= N, not "%s"\n' "$TEETH_SHARD"
		exit 1
	fi
fi
if [ "${TEETH_LIST:-}" = 1 ]; then
	exec 3>&1 1>/dev/null
fi

if [ "${TEETH_LIST:-}" != 1 ] && [ -n "$(git status --porcelain)" ]; then
	printf 'this script mutates tracked files, so it needs a clean tree.\n'
	printf 'commit or stash first; it restores with `git checkout` and cannot\n'
	printf 'tell your edits from its own.\n'
	exit 1
fi

# Untracked files too: a mutation may RENAME a tracked file, and `git checkout`
# restores the original while leaving the new name behind. And the INDEX, since
# a gate may read `git ls-files` rather than the disk, so a mutation has to move
# the file in both. Safe because this
# script refuses to start unless the tree is clean, so anything untracked
# during a run was created by the run. `-x` is deliberately absent: ignored
# build output is not ours to delete.
# Two cases mutate the stack-k8s TREE rather than this repository, because that
# is what build-context-complete.sh reads. The tree is resolved once here, the
# same three ways the gate itself resolves it, so a run costs at most one fetch
# and every case copies from the same base. On CI there is no sibling checkout,
# so this is the tarball path, which is also what the gate does there.
TEETH_BASE_SRC="${SRC:-}"
if [ -z "$TEETH_BASE_SRC" ] && [ -d ../stack-k8s/images ]; then
	TEETH_BASE_SRC="$(cd ../stack-k8s && pwd)"
fi
# A listing runs no case, so it fetches nothing.
if [ -z "$TEETH_BASE_SRC" ] && [ "${TEETH_LIST:-}" != 1 ]; then
	TEETH_BASE_SRC="$(mktemp -d)"
	if ! curl -fsSL "https://codeload.github.com/TAIPANBOX/stack-k8s/tar.gz/refs/heads/main" |
		tar -xz -C "$TEETH_BASE_SRC" --strip-components=1; then
		printf 'could not fetch the stack-k8s tree, and two cases here mutate it.\n'
		printf 'they would fail for that reason rather than the one they are about,\n'
		printf 'so this refuses rather than reporting on four gates and calling it\n'
		printf 'five. Pass SRC=/path/to/stack-k8s to use a local checkout.\n'
		exit 1
	fi
fi
export TEETH_BASE_SRC

restore() {
	if [ "${TEETH_LIST:-}" = 1 ]; then
		return 0
	fi
	git reset -q --hard HEAD 2>/dev/null
	git clean -fdq 2>/dev/null
}
baseline_dir="$(mktemp -d)"

# One trap for both, because a second `trap ... EXIT` REPLACES the first
# rather than adding to it. Writing them separately disarmed `restore` on
# every interrupt path, which would leave a mutated tree behind on Ctrl-C.
cleanup() {
	restore
	rm -rf "$baseline_dir"
	discard_copy
}
trap cleanup EXIT INT TERM


failures=0
cases=0

# run_case <name> <expect: fail|pass> <gate> <python edit> [required output]
#
# The needle separates "it failed" from "it failed for the reason this case is
# about". Without it, a case expecting failure is satisfied by any failure,
# including one this harness caused itself.
run_case() {
	local name="$1" expect="$2" gate="$3" edit="$4" needle="${5:-}"
	cases=$((cases + 1))

	# Position k of this case decides its shard (see the head). A case outside
	# this shard is neither run nor judged here; the shard that owns it runs it.
	if [ -n "$shard_i" ] && [ $(( (cases - 1) % shard_n )) -ne $((shard_i - 1)) ]; then
		return 0
	fi
	if [ "${TEETH_LIST:-}" = 1 ]; then
		printf '%s\n' "$name" >&3
		return 0
	fi
	# TEETH_ONLY=REGEX runs only the cases whose name matches REGEX (1.4.0): a change runs the cases it
	# touches. It changes no position, so the shards stay as they are; CI never sets it.
	if [ -n "${TEETH_ONLY:-}" ] && ! grep -q -E -- "$TEETH_ONLY" <<<"$name"; then
		return 0
	fi
	ran=$((ran + 1))

	# The baseline applies to EVERY case, not only the ones expecting a failure.
	# It was `fail`-only until 2026-08-09, which left the mirror of the bug it was
	# written for: on a gate that is already red, a `pass` case reports OVEREAGER,
	# "the gate failed on something it must not catch", and sends the reader to
	# look at a harmless mutation while the gate was failing without it. Neither
	# verdict means anything on a red gate, so neither is given.
	skip_baseline=0
	if [ "$expect" = fail_env ]; then
		# `fail` with the baseline skipped, for cases whose fault IS the command
		# rather than a mutation: red before and after is the point there.
		expect=fail
		skip_baseline=1
	fi

	if [ "$skip_baseline" = 0 ]; then
		local key base_out
		key="$baseline_dir/$(printf '%s' "$gate" | cksum | tr -d ' ')"
		if [ ! -f "$key" ]; then
			if eval "$gate" >/dev/null 2>&1; then printf 'green' >"$key"; else printf 'red' >"$key"; fi
		fi
		base_out="$(cat "$key")"
		if [ "$base_out" = red ]; then
			printf 'UNJUDGEABLE  %s\n             the gate is already failing on a clean tree, so neither a\n             failure nor a pass after the mutation would prove anything\n' "$name"
			failures=$((failures + 1))
			return
		fi
	fi

	if ! python3 -c "$edit"; then
		printf 'BROKEN  %s\n        its mutation did not apply, so this case proved nothing\n' "$name"
		failures=$((failures + 1))
		restore
		return
	fi

	local out rc
	out=$(eval "$gate" 2>&1)
	rc=$?
	restore

	# The wording is looked up in a here-string, not `printf | grep -q`: with
	# pipefail on, grep -q exits at its first match, printf can then die of
	# SIGPIPE, and a gate that failed for the right reason is reported as
	# failing for the wrong one (seen 2026-09-30, a pass and then a miss on the
	# same unchanged case).
	# Exit code first, then wording. Checking the needle before the expectation
	# turns "it did not fail at all" into "it failed for the wrong reason",
	# which sends the reader to look at prose when the gate is toothless.
	if [ "$expect" = fail ] && [ "$rc" -ne 0 ] && [ -n "$needle" ] &&
		! grep -qF -- "$needle" <<<"$out"; then
		printf 'WRONG REASON  %s\n              it failed, but not saying: %s\n' "$name" "$needle"
		failures=$((failures + 1))
		return
	fi
	if [ "$expect" = fail ] && [ "$rc" -eq 0 ]; then
		printf 'TOOTHLESS  %s\n           the gate passed on a fault it exists to catch\n' "$name"
		failures=$((failures + 1))
	elif [ "$expect" = pass ] && [ "$rc" -ne 0 ]; then
		printf 'OVEREAGER  %s\n           the gate failed on something it must not catch\n' "$name"
		failures=$((failures + 1))
		printf '%s\n' "$out" | head -4 | sed 's/^/           /'
	else
		printf 'ok  %-58s (%s)\n' "$name" "$expect"
	fi
}

# edit: the first occurrence. edit_all: every one, for a fault that has to reach
# both gateways (the OpenAI door, CLAUDE.md invariant 32, runs the same image and
# command). door: the first occurrence inside the OpenAI door's own block, for a
# fault on the door alone where the gateway carries the same line.
py() { printf 'def edit(p, a, b):\n    s = open(p).read()\n    assert a in s, "pattern not found in " + p\n    open(p, "w").write(s.replace(a, b, 1))\ndef within(p, f, a, b):\n    s = open(p).read()\n    i = s.index("\\n" + f + "() {")\n    j = s.index("\\n}\\n", i)\n    assert s[i:j].count(a) == 1, "not once in " + f\n    open(p, "w").write(s[:i] + s[i:j].replace(a, b) + s[j:])\ndef edit_all(p, a, b):\n    s = open(p).read()\n    assert a in s, "pattern not found in " + p\n    open(p, "w").write(s.replace(a, b))\ndef door(a, b):\n    s = open("compose.yaml").read()\n    i = s.index("  tokenfuse-gateway-openai:\\n")\n    assert a in s[i:], "pattern not found in the OpenAI door"\n    open("compose.yaml", "w").write(s[:i] + s[i:].replace(a, b, 1))\n%s\n' "$1"; }

echo "=== faults each gate must catch ==="

# invariant: the gateway binds loopback unless the operator says otherwise.
# Publishing by default makes a security decision on somebody's behalf.
run_case "closed-by-default: the gateway starts binding the world" fail \
	'./scripts/closed-by-default.sh' \
	"$(py 'edit("install.sh", "GATEWAY_BIND=\"${GATEWAY_BIND:-127.0.0.1}\"", "GATEWAY_BIND=\"${GATEWAY_BIND:-0.0.0.0}\"")')" \
	"FAIL"

# invariant: a fetch whose failure is not fatal leaves the machine half-built.
run_case "fail-before-half-the-job: a fetch loses its || die" fail \
	'./scripts/fail-before-half-the-job.sh' \
	"$(py 'edit("install.sh", "  || die \"could not fetch the image definitions from stack-k8s\"", "")')" \
	"|| die"

# invariant 5: every file an image copies is a file this installer fetched.
# This gate reads the stack-k8s TREE rather than install.sh, so the mutation
# copies that tree and removes one copied file. `.teeth-src` is untracked and
# `restore`\x27s `git clean` takes it away after the case.
run_case "build-context-complete: an image copies a file nobody fetched" fail \
	'SRC=$(cat .teeth-src) ./scripts/build-context-complete.sh' \
	"$(py 'import os, re, glob, shutil, tempfile, pathlib
src = os.environ["TEETH_BASE_SRC"]
assert os.path.isdir(src + "/images"), "the resolved stack-k8s tree has no images/"
tmp = tempfile.mkdtemp()
shutil.copytree(src + "/images", tmp + "/images")
removed = 0
for f in sorted(glob.glob(tmp + "/images/*.Dockerfile")):
    for m in re.finditer(r"(?im)^\s*(?:COPY|ADD)\s+(images/\S+)", open(f).read()):
        target = tmp + "/" + m.group(1)
        if os.path.exists(target):
            # A COPY source can be a directory (images/uapi-proxy is one), and
            # os.remove refuses those.
            shutil.rmtree(target) if os.path.isdir(target) else os.remove(target)
            removed += 1
            break
    if removed:
        break
assert removed, "no copied file under images/ to remove"
pathlib.Path(".teeth-src").write_text(tmp)')" \
	"is not in the stack-k8s tarball"

run_case "record-is-not-on-the-bus: the seal gets the bus writable" fail \
	'./scripts/record-is-not-on-the-bus.sh' \
	"$(py 'edit("compose.yaml",
     "# the mount says so rather than the code being trusted to.\n      - events:/var/lib/stack/events:ro",
     "# the mount says so rather than the code being trusted to.\n      - events:/var/lib/stack/events")')" \
	"WRITABLE"

# The failure this gate was actually written for, and the one that looks like
# nothing is wrong: the record kept on the volume its own inputs live in, where
# an operator clearing space on the bus deletes the evidence about it.
run_case "record-is-not-on-the-bus: the record is written to the bus volume" fail \
	'./scripts/record-is-not-on-the-bus.sh' \
	"$(py 'edit("compose.yaml", "      - records:/var/lib/stack/records\n      - ./keyryx/record-seal.key", "      - events:/var/lib/stack/records\n      - ./keyryx/record-seal.key")')" \
	"FAIL"

# Two writers of one store. It takes no cross-process lock, so this is not a
# race that shows up under load; it is two minters of one shard.
run_case "record-is-not-on-the-bus: a second service writes the record store" fail \
	'./scripts/record-is-not-on-the-bus.sh' \
	"$(py 'edit("compose.yaml",
     "      - records:/var/lib/stack/records:ro\n      - keyryxattest:",
     "      - records:/var/lib/stack/records\n      - keyryxattest:")')" \
	"is also written by"

# invariant 66: an agent whose error budget is spent is held for a person. Each half
# is true on its own, so each one gone is a box that says `ok` and never holds anybody.
run_case "slo-signal-is-wired: wardryx is not handed the file" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("compose.yaml", "      WARDRYX_SIGNAL_EVENTS: ${WARDRYX_SIGNAL_EVENTS:-}\n", "")')" \
	"nothing reads the budget"
run_case "slo-signal-is-wired: a hold spends the budget that caused it" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("compose.yaml", " --holds-spend-no-budget\n", "\n")')" \
	"could never earn it back"
run_case "slo-signal-is-wired: the routine keeps the console's entrypoint" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("compose.yaml", "    profiles: [\"slo-signal\"]\n    environment:\n      VERDRYX_EVENTS_PATH: /var/lib/stack/events/verdryx.ndjson\n      ROUTINE_SLO_INTERVAL: ${ROUTINE_SLO_INTERVAL:-21600}\n      ROUTINE_SLO_WINDOW: ${ROUTINE_SLO_WINDOW:-28d}\n    entrypoint: [\"/bin/sh\", \"-c\"]\n", "    profiles: [\"slo-signal\"]\n    environment:\n      VERDRYX_EVENTS_PATH: /var/lib/stack/events/verdryx.ndjson\n      ROUTINE_SLO_INTERVAL: ${ROUTINE_SLO_INTERVAL:-21600}\n      ROUTINE_SLO_WINDOW: ${ROUTINE_SLO_WINDOW:-28d}\n")')" \
	"refuses /bin/sh as an argument"
run_case "slo-signal-is-wired: verdryx-drift keeps the console's entrypoint" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("compose.yaml", "    entrypoint: [\"/bin/sh\", \"-c\"]\n    command:\n      - |\n        set -u\n        db=", "    command:\n      - |\n        set -u\n        db=")')" \
	"verdryx-drift: it does not replace"
run_case "slo-signal-is-wired: the routine shares a uid with another plane" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("compose.yaml", "user: \"20020:10001\"", "user: \"20001:10001\"")')" \
	"runs as the same uid"
run_case "slo-signal-is-wired: the file is not pre-created under the routine's uid" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("compose.yaml", "chown 20020:10001 /vol/events/verdryx.ndjson", "chown 10001:10001 /vol/events/verdryx.ndjson")')" \
	"the routine alone does not hold it"
run_case "slo-signal-is-wired: a failed measurement is swallowed" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("compose.yaml", " --holds-spend-no-budget\n", " --holds-spend-no-budget || true\n")')" \
	"a fleet with nothing to report"
run_case "slo-signal-is-wired: the routine reads one door" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 's = open("compose.yaml").read()
i = s.index("  verdryx-slo:\n")
j = s.index("for door in gateway gateway-openai gateway-bedrock; do", i)
open("compose.yaml", "w").write(s[:j] + "for door in gateway; do" + s[j + len("for door in gateway gateway-openai gateway-bedrock; do"):])')" \
	"the Anthropic door alone"
run_case "slo-signal-is-wired: the rule holds on a broken file" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "      \x27    min_probability: 1\x27\n  done\n", "      \x27    min_probability: 1\x27 \\\n      \x27    when_absent: hold\x27\n  done\n")')" \
	"a broken file would then hold every tool call"
run_case "slo-signal-is-wired: the flag off leaves wardryx reading" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "    slo_env_drop WARDRYX_SIGNAL_EVENTS\n", "    :\n")')" \
	"with the flag off wardryx still reads the file"
run_case "slo-signal-is-wired: a target is written into YAML unchecked" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "      agent://*[!A-Za-z0-9._~:/*-]*) die \"$msg\" ;;\n", "")')" \
	"was accepted"
run_case "slo-signal-is-wired: a repeated glob is accepted in the list" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "    case \"$seen\" in *\",$entry,\"*) die \"$msg\" ;; esac\n", "")')" \
	"was accepted"
run_case "slo-signal-is-wired: every agent beside another glob is accepted" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "    case \"$seen\" in *,agent://\\*,*) die \"$msg\" ;; esac\n", "    :\n")')" \
	"was accepted"
run_case "slo-signal-is-wired: a glob is split by an unquoted expansion" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "  for entry in \"${entries[@]}\"; do\n    n=$((n + 1))", "  for entry in $SLO_HOLD_RULE_TARGET; do\n    n=$((n + 1))")')" \
	"expanded as a pathname"
run_case "slo-signal-is-wired: the list ceiling moves" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "[ \"$n\" -le 16 ] || die \"$msg\"", "[ \"$n\" -le 15 ] || die \"$msg\"")')" \
	"sixteen globs were refused"
run_case "slo-signal-is-wired: a list writes only its first glob" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "    [ \"$n\" -eq 1 ] || name=\"slo-burn-hold-$n\"\n", "    [ \"$n\" -eq 1 ] || continue\n")')" \
	"did not write two rules"
run_case "slo-signal-is-wired: the risk block moves on every run" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "  if [ \"$TYPED_RISK_ON\" = 1 ] && [ \"$(sed -n \x27/^# typed-risk-hold: begin/,/^# typed-risk-hold: end/p\x27 policy.yaml)\" = \"$(typed_risk_policy_block)\" ]; then return 0; fi\n", "")')" \
	"restarts wardryx for nothing"
run_case "slo-signal-is-wired: no starter policy measured nothing" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "# slo-signal: begin\n", "# slo-signal: gone\n")')" \
	"NOT measured"
run_case "slo-signal-is-wired: the service is gone" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("compose.yaml", "  verdryx-slo:\n", "  verdryx-slow:\n")')" \
	"measured NOTHING"
run_case "slo-signal-is-wired: a comment naming the switch is not a fault" pass \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("compose.yaml", "  verdryx-slo:\n", "  # holds nothing by itself, || true is not used here\n  verdryx-slo:\n")')"


# invariant 70: a tool call nothing grants waits for a person, and an upgrade stops with the list.
# A seed too wide switches the control off with every check green, and a seed too narrow stops an
# agent with no word, so these are the mutants of a T3 change, each planted where it would be silent.
run_case "tool-hold-is-seeded: the block is never written" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\ntool_hold_policy_apply\ntool_hold_preview_say\n", "\ntool_hold_preview_say\n")')" \
	"never calls tool_hold_policy_apply"
run_case "tool-hold-is-seeded: the floor narrows to agent ids with a scheme" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "    \x27  target: \"*\"\x27\n  if tool_hold_preview_wanted", "    \x27  target: \"agent://*\"\x27\n  if tool_hold_preview_wanted")')" \
	"walks past it"
run_case "tool-hold-is-seeded: the floor is written as a word wardryx refuses" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\x27  when_no_grant: hold\x27", "\x27  when_no_grant: holds\x27")')" \
	"does not say when_no_grant: hold"
run_case "tool-hold-is-seeded: a seed grants every agent" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\x27  target: agent://mockryx.local/*\x27 \\\n    \x27  grant_tool: [\"*\"]\x27", "\x27  target: agent://*\x27 \\\n    \x27  grant_tool: [\"*\"]\x27")')" \
	"no trust domain"
run_case "tool-hold-is-seeded: the drills lose their seed" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "    \x27- name: grant-drills\x27 \\\n    \x27  target: agent://mockryx.local/*\x27 \\\n    \x27  grant_tool: [\"*\"]\x27 \\\n", "")')" \
	"fire drills would be held"
run_case "tool-hold-is-seeded: the install-check seed is gone" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "    \x27  target: agent://local.invalid/install-check\x27 \\\n", "    \x27  target: agent://local.invalid/other\x27 \\\n")')" \
	"its check would be held"
run_case "tool-hold-is-seeded: the drills' grant takes any identity source" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\x27  grant_tool: [\"*\"]\x27 \\\n    \x27  require_identity_source: [client-key]\x27 \\\n", "\x27  grant_tool: [\"*\"]\x27 \\\n")')" \
	"grant-drills does not name client-key"
run_case "tool-hold-is-seeded: the install-check seed asks for an agent token" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\x27  grant_tool: [ask]\x27 \\\n    \x27  require_identity_source: [client-key]\x27", "\x27  grant_tool: [ask]\x27 \\\n    \x27  require_identity_source: [agent-token]\x27")')" \
	"the installer's check through the broker's static key"
run_case "tool-hold-is-seeded: the web grant denies scopyx's question" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "*) printf \x27agent-token, none\x27 ;;", "*) printf \x27agent-token\x27 ;;")')" \
	"scopyx"
run_case "tool-hold-is-seeded: the web grant lets a static key borrow the name" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "*) printf \x27agent-token, none\x27 ;;", "*) printf \x27agent-token, client-key, none\x27 ;;")')" \
	"no static key"
run_case "tool-hold-is-seeded: the web grant is on every box" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  if tool_hold_web_wanted; then\n", "  if true; then\n")')" \
	"does not use"
run_case "tool-hold-is-seeded: felyx gets a grant it does not need" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "    \x27- name: grant-install-check\x27 \\\n", "    \x27- name: grant-felyx\x27 \\\n    \x27  target: agent://local/genaryx/felyx\x27 \\\n    \x27  grant_tool: [ask]\x27 \\\n    \x27- name: grant-install-check\x27 \\\n")')" \
	"model calls only"
run_case "tool-hold-is-seeded: TOOL_HOLD=0 leaves the block" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  tool_hold_render \"$file\" \"$tmp\" \"$TOOL_HOLD_ON\" ||", "  tool_hold_render \"$file\" \"$tmp\" 1 ||")')" \
	"leaves the block"
run_case "tool-hold-is-seeded: a broken marker costs the operator lines" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  tool_hold_markers_ok \"$file\" || die", "  true || die")')" \
	"B7"
run_case "tool-hold-is-seeded: a comment outside the markers is not a fault" pass \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "tool_hold_policy_apply() { # reads", "# when_no_grant and grant_tool in a comment mean nothing\ntool_hold_policy_apply() { # reads")')"
run_case "tool-hold-is-seeded: the block moves on every run" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  if [ \"$TOOL_HOLD_ON\" = 1 ] && [ \"$(sed -n \x27/^# tool-hold: begin/,/^# tool-hold: end/p\x27 \"$file\")\" = \"$(tool_hold_block)\" ]; then return 0; fi\n", "")')" \
	"B2"
run_case "tool-hold-is-seeded: a changed block does not restart wardryx" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", " || [ \"${TOOL_HOLD_POLICY_CHANGED:-0}\" = 1 ]; }", "; }")')" \
	"does not restart wardryx"
run_case "tool-hold-is-seeded: the replay check is gone" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\ntool_hold_resolve\ntool_hold_upgrade_check\n", "\ntool_hold_resolve\n")')" \
	"never calls tool_hold_upgrade_check"
run_case "tool-hold-is-seeded: the question comes after the journal's first line" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\ntool_hold_resolve\ntool_hold_upgrade_check\n", "\ntool_hold_resolve\n"); edit("install.sh", "cd \"$STACK_DIR\"\n\n# ---- 1a. the guests", "tool_hold_upgrade_check\ncd \"$STACK_DIR\"\n\n# ---- 1a. the guests")')" \
	"before the package step"
run_case "tool-hold-is-seeded: a stopped run keeps the image it pulled" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  if [ \"$pulled\" = 1 ]; then docker image rm \"$TOOL_HOLD_WARDRYX_IMAGE\" >/dev/null 2>&1 || true; fi\n", "")')" \
	"left the image it pulled"
run_case "tool-hold-is-seeded: the question leaves the seeds out" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\"$d/candidate/policy.yaml\" 1 ||", "\"$d/candidate/policy.yaml\" 0 ||")')" \
	"not about the policy this run would write"
run_case "tool-hold-is-seeded: unexamined decisions read as nothing to hold" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "    if [ -z \"$rows\" ] && [ \"$unexamined\" = 0 ]; then\n", "    if [ -z \"$rows\" ]; then\n")')" \
	"read as nothing to hold"
run_case "tool-hold-is-seeded: .env answers for a person" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  TOOL_HOLD_SAID=\"$on\"\n  [ -n \"$on\" ] || on=\"$(tool_hold_env_get TOOL_HOLD)\"\n", "  [ -n \"$on\" ] || on=\"$(tool_hold_env_get TOOL_HOLD)\"\n  TOOL_HOLD_SAID=\"$on\"\n")')" \
	"a line in .env answered for a person"
run_case "tool-hold-is-seeded: a hostile id is printed to paste" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "    if ! [[ \"$agent\" =~ ^agent://[A-Za-z0-9._~-]+(:[0-9]+)?(/[A-Za-z0-9._~:/-]*)?$ ]] || ! [[ \"$tool\" =~ ^[A-Za-z0-9._:/-]+$ ]]; then\n", "    if false; then\n")')" \
	"printed as a command to paste"
run_case "tool-hold-is-seeded: the store is left out of the question" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  [ -s \"$d/candidate/stored.json\" ] || rm -f \"$d/candidate/stored.json\"\n", "  rm -f \"$d/candidate/stored.json\"\n")')" \
	"not in the question"
run_case "tool-hold-is-seeded: what wardryx loaded is read off the bus again" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "docker logs \"${NET%_core}-wardryx-1\" 2>&1 | grep -F", "docker run --rm -v \"${NET%_core}_events:/e:ro\" busybox:1.36 cat /e/wardryx.ndjson 2>&1 | grep -F")')" \
	"start record does not say the floor is on"

run_case "tool-hold-is-seeded: an empty store breaks the question" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  [ -z \"$TOOL_HOLD_BODY\" ] || printf \x27%s\\n\x27 \"$TOOL_HOLD_BODY\"\n", "  printf \x27%s\\n\x27 \"$TOOL_HOLD_BODY\"\n")')" \
	"an empty store broke the question"
run_case "tool-hold-is-seeded: the admin key goes on a command line" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  TOOL_HOLD_STATUS=\"$(status_of \"$out\")\"\n", "  docker version --format \"$(tool_hold_env_get WARDRYX_ADMIN)\" >/dev/null 2>&1 || true\n  TOOL_HOLD_STATUS=\"$(status_of \"$out\")\"\n")')" \
	"a key reached a docker argument list"
run_case "tool-hold-is-seeded: agent-allow goes on with no reason" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  rollback_reason_ok \"$why\" \\\n    || die \"$cmd needs --why", "  true \\\n    || die \"$cmd needs --why")')" \
	"no --why"
run_case "tool-hold-is-seeded: a second grant replaces the first" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "tools=\"$(tr \x27,\x27 \x27\\n\x27 <<<\"$kept,$tools\" | sed", "tools=\"$(tr \x27,\x27 \x27\\n\x27 <<<\"$tools\" | sed")')" \
	"a second grant keeps the first"
run_case "tool-hold-is-seeded: agent-allow takes a target with no trust domain" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  [[ \"$agent\" =~ ^agent://[A-Za-z0-9._~-]+(:[0-9]+)?(/[A-Za-z0-9._~:/*-]*)?$ ]] \\\n", "  true \\\n")')" \
	"agent-allow took"
run_case "tool-hold-is-seeded: all gives no warning" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "    printf \x27\\n   WARNING: %s may now call", "    printf \x27\\n   Note: %s may now call")')" \
	"prints no warning"
run_case "tool-hold-is-seeded: status prints no line" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  secrets_unfinished\n  tool_hold_status\n", "  secrets_unfinished\n")')" \
	"status prints no line"
run_case "tool-hold-is-seeded: nothing reads what wardryx loaded" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  check \"policy plane: wardryx loaded the tool hold\"", "  true \"policy plane: wardryx loaded the tool hold\"")')" \
	"a file that says on is believed"
run_case "tool-hold-is-seeded: the question runs another image" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "TOOL_HOLD_WARDRYX_IMAGE=\"ghcr.io/taipanbox/wardryx:v2.11.0@sha256:5d15ceb8", "TOOL_HOLD_WARDRYX_IMAGE=\"ghcr.io/taipanbox/wardryx:v2.11.0@sha256:0001d23b")')" \
	"not the one compose.yaml pins"
run_case "tool-hold-is-seeded: a new box's floor does not ask for the preview" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  if tool_hold_preview_wanted; then printf \x27%s\\n\x27 \x27  require_preview: true\x27; fi\n", "")')" \
	"writes a floor with no require_preview"
run_case "tool-hold-is-seeded: a new box with previews off asks for one all the same" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "tool_hold_previews_on() { [ -n \"$(tool_hold_env_get WARDRYX_PREVIEW_RECIPIENT)\" ]; }", "tool_hold_previews_on() { :; }")')" \
	"with previews off asks for one"
run_case "tool-hold-is-seeded: a policy file that was there is rewritten to ask for the preview" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "2>/dev/null; then tool_hold_floor_asks; return; fi", "2>/dev/null; then tool_hold_previews_on; return; fi")')" \
	"a policy file that was there is rewritten"
run_case "tool-hold-is-seeded: a demand in a form the installer does not know is dropped" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "        else print \"unclear \" $0\n", "")')" \
	"loses the demand on the next run, without a word"
run_case "tool-hold-is-seeded: a rule that lets an id with no scheme by is not named" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\ntool_hold_schemeless_say\n", "\n")')" \
	"is not named in one line"
run_case "tool-hold-is-seeded: half a block is written" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  block=\"$(tool_hold_block)\" || return 1\n  case \"$block\" in \x27# tool-hold: begin\x27*$\x27\\n\x27\x27# tool-hold: end\x27) ;; *) return 1 ;; esac\n", "  block=\"$(tool_hold_block)\" || true\n")')" \
	"a block that was cut half way"
run_case "tool-hold-is-seeded: the hold turned off and on forgets that it asked" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\n  tool_hold_preview_keep\n", "\n")')" \
	"turned off and on again no longer asks"
run_case "tool-hold-is-seeded: a run that changed the file says it did not" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "[ \"$TOOL_HOLD_POLICY_CHANGED\" != 0 ] || kept=", "kept=")')" \
	"was not changed"
run_case "tool-hold-is-seeded: a box from an earlier release is not told what to add" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\ntool_hold_preview_say\n", "\n")')" \
	"is not told in one line what to add"
run_case "tool-hold-is-seeded: a first run cut short forgets that the box is new" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "typed_set_env TOOL_HOLD_PREVIEW 1", ":")')" \
	"a floor with no require_preview"
run_case "tool-hold-is-seeded: a person who took the preview off is asked on every run" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "|| [ -z \"$(tool_hold_env_get TOOL_HOLD_PREVIEW)\" ] || return 0", "|| true")')" \
	"is asked on every run to put it back"
run_case "tool-hold-is-seeded: a demand that is gone goes by without a word" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "    [ \"$was\" != 1 ] || TOOL_HOLD_PREVIEW_DROPPED=1\n", "")')" \
	"is not told what to add"
run_case "tool-hold-is-seeded: the preview key is made after the policy file" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "\npreview_key_apply\nif [ ! -f policy.yaml ]; then\n", "\nif [ ! -f policy.yaml ]; then\n") or edit("install.sh", "\napprover_jwks_apply\n", "\napprover_jwks_apply\npreview_key_apply\n")')" \
	"does not make the preview key before it writes a new policy.yaml"
run_case "tool-hold-is-seeded: the pin goes below 2.6.0" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("compose.yaml", "wardryx:v2.11.0@", "wardryx:v2.5.1@")')" \
	"older than 2.6.0"
run_case "tool-hold-is-seeded: a wardryx that refuses the file gets it anyway" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  if [ \"$TOOL_HOLD_ON\" = 1 ] && ! tool_hold_reads \"$tmp\"; then\n", "  if false; then\n")')" \
	"was given it"
run_case "tool-hold-is-seeded: the installer seeds CI's identity" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "    \x27  target: agent://local.invalid/install-check\x27 \\\n", "    \x27  target: agent://local.invalid/install-check\x27 \\\n    \x27# agent://local.invalid/ci\x27 \\\n")')" \
	"seeds CI"
run_case "tool-hold-is-seeded: no block measured nothing" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "# tool-hold: begin\n", "# tool-hold: gone\n")')" \
	"NOT measured"

# invariant 95: the wardryx a run starts reads policy.yaml before any container is replaced
run_case "policy-is-read-before-the-swap: nothing asks" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "\ntool_hold_schemeless_say\npolicy_file_check\n", "\ntool_hold_schemeless_say\n")')" \
	"does not ask exactly once"
run_case "policy-is-read-before-the-swap: the question comes before the last block" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "\nslo_policy_apply\ntool_hold_schemeless_say\npolicy_file_check\n", "\npolicy_file_check\nslo_policy_apply\n")')" \
	"writes policy.yaml after the question"
run_case "policy-is-read-before-the-swap: the question comes after the swap" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "\ntool_hold_schemeless_say\npolicy_file_check\n", "\ntool_hold_schemeless_say\n"); edit("install.sh", "\n\"${COMPOSE[@]}\" \"${UP_PROFILES[@]}\" up -d --remove-orphans\n", "\n\"${COMPOSE[@]}\" \"${UP_PROFILES[@]}\" up -d --remove-orphans\npolicy_file_check\n")')" \
	"before policy.yaml is read"
run_case "policy-is-read-before-the-swap: a refusal is a note" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "    1) policy_file_refused ;;\n", "    1) note refused ;;\n")')" \
	"did not stop the run"
run_case "policy-is-read-before-the-swap: a refusal keeps the first line alone" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "  printf \x27     %s\\n\x27 \"${why//", "  why=\"${why%%$\x27\\n\x27*}\"\n  printf \x27     %s\\n\x27 \"${why//")')" \
	"to its last line"
run_case "policy-is-read-before-the-swap: docker's own failure stops a run" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "  [ \"$rc\" -lt 125 ] || return 2\n", "")')" \
	"could not put stopped the run"
run_case "policy-is-read-before-the-swap: a stopped run keeps its block" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "  if [ -z \"${POLICY_BEFORE:-}\" ] || [", "  if true || [")')" \
	"leaves its own block"
run_case "policy-is-read-before-the-swap: the operator's line is blamed on the hold" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "    [ \"$rc\" != 1 ] || policy_file_refused\n", "")')" \
	"blamed on the hold"
run_case "policy-is-read-before-the-swap: the file is read as another user" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", " --user 20001:10001 --group-add 20001 -v \"$1:/etc", " --user 20001:10001 -v \"$1:/etc")')" \
	"as the user compose runs"
run_case "policy-is-read-before-the-swap: a comment that names the function is not a fault" pass \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "\npolicy_file_check\n", "\n# policy_file_check reads the file\npolicy_file_check\n")')"
run_case "policy-is-read-before-the-swap: a restart comes before the question" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "\npolicy_file_keep\n", "\n\"${COMPOSE[@]}\" restart wardryx\npolicy_file_keep\n")')" \
	"touched before policy.yaml is read"
run_case "policy-is-read-before-the-swap: a map is installed before the question" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "\nidentity_apply\n", "\n"); edit("install.sh", "\npolicy_file_keep\n", "\nidentity_apply\npolicy_file_keep\n")')" \
	"puts its files in place before"
run_case "policy-is-read-before-the-swap: the file comes back without its last newlines" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "POLICY_BEFORE=\"$(cat \"$STACK_DIR/policy.yaml\" && printf x)\"", "POLICY_BEFORE=\"$(cat \"$STACK_DIR/policy.yaml\")x\"")')" \
	"other bytes than it took"
run_case "policy-is-read-before-the-swap: the installer's block is blamed on the operator" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "  if [ \"$rc\" = 0 ]; then\n    die \"policy.yaml loads without", "  if false; then\n    die \"policy.yaml loads without")')" \
	"blamed on the operator"
run_case "policy-is-read-before-the-swap: the hold's stop keeps another block" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "    [ \"$rc\" != 1 ] || policy_file_refused\n    policy_file_restore\n", "    [ \"$rc\" != 1 ] || policy_file_refused\n")')" \
	"leaves another block"
run_case "policy-is-read-before-the-swap: no question measured nothing" fail \
	'./scripts/policy-is-read-before-the-swap.sh' \
	"$(py 'edit("install.sh", "\npolicy_file_check() {\n", "\npolicy_file_gone() {\n")')" \
	"measured NOTHING"

# invariant 10: the bus has a writer, and every volume a non-root service
# writes has an owner. Both faults were live on every install until 2026-09-13.
run_case "bus-has-a-writer: the gateway stops exporting events" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_EVENTS_PATH: /var/lib/stack/events/tokenfuse.ndjson\n", "")')" \
	"no TOKENFUSE_EVENTS_PATH"

# The control plane's half of the bus (#57): with no TOKENFUSE_EVENTS_PATH
# its detectors stay inside /v1/incidents, and the notifier and the record
# never hear of a budget gone.
run_case "bus-has-a-writer: the control plane stops exporting events" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_EVENTS_PATH: /var/lib/stack/events/tokenfuse-cloud.ndjson\n", "")')" \
	"tokenfuse-cloud sets no TOKENFUSE_EVENTS_PATH"

# Named but not pre-created: uid 10001 with gid 999 cannot create a file in a
# root:10001 2775 directory, the exporter swallows the error, and the variable
# reads as wired while the file never exists.
run_case "bus-has-a-writer: the control plane's file is not pre-created" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "        [ -e /vol/events/tokenfuse-cloud.ndjson ] || : > /vol/events/tokenfuse-cloud.ndjson\n", "")')" \
	"does not pre-create tokenfuse-cloud.ndjson"

# typryx joined the bus 2026-09-26; its writer entry has its own env var name
# (TYPRYX_EVENTS, not TOKENFUSE_EVENTS_PATH) and its own note text, so this
# proves the generalised table still catches its own fault rather than only
# the two money-plane ones it was written for first.
run_case "bus-has-a-writer: typryx stops exporting to the shared bus" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "      TYPRYX_EVENTS: /var/lib/stack/events/typryx.ndjson\n", "")')" \
	"typryx sets no TYPRYX_EVENTS"

# The reader and the writer name different files: idryx would load one file
# forever while the gateway fills another.
run_case "bus-has-a-writer: idryx loads a file the gateway does not write" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "      - tokenfuse:/var/lib/stack/events/tokenfuse.ndjson\n", "      - tokenfuse:/var/lib/stack/events/gateway.ndjson\n")')" \
	"reader and writer disagree"

# The fault as found: a volume a non-root profile writes, never mounted by
# init-volumes, so it comes up root:root 0755 and the service cannot write.
run_case "bus-has-a-writer: a written volume is not mounted by init-volumes" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "      - scopyxevents:/vol/scopyx\n", "")')" \
	"init-volumes never mounts it"

# Mounted but given to the wrong owner: the same symptom with a subtler cause.
run_case "bus-has-a-writer: a volume is owned by somebody else" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "own 65532:65532 /vol/scopyx", "chown 10001:10001 /vol/scopyx")')" \
	"neither the uid nor the gid matches"

# A read-only mount is not a write, and must not be asked for an owner.
run_case "bus-has-a-writer: a read-only mount is left alone" pass \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "      - keyryxalerts:/var/lib/keyryx-alerts:ro\n      - heraldyxstate:/var/lib/stack/heraldyx", "      - keyryxalerts:/var/lib/keyryx-alerts:ro\n      - pgdata:/var/lib/stack/pgdata-peek:ro\n      - heraldyxstate:/var/lib/stack/heraldyx")')"

# The subject taken away: no gateway service left, and the gate must say it
# measured nothing rather than report OK.
run_case "bus-has-a-writer: no gateway service left to judge" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = s.index("  tokenfuse-gateway:")
j = s.index("\n  # ---- the console")
assert i < j
open("compose.yaml", "w").write(s[:i] + s[j:])')" \
	"measured nothing"

# invariant 11: the operator's bind is honoured end to end. Check 1 probed
# loopback whatever GATEWAY_BIND said, and a healthy appliance bound to its
# tailscale address exited 1 twice (#54, measured 2026-09-17).
run_case "bind-is-honoured: the gateway check probes loopback again" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "http://\\$GATEWAY_PROBE:4100/healthz", "http://127.0.0.1:4100/healthz")')" \
	"probes 127.0.0.1:4100 whatever GATEWAY_BIND says"

# Every address includes loopback; probing http://0.0.0.0:4100 is a URL, not
# a place, and it happens to work on Linux, which is how it would go unnoticed.
run_case "bind-is-honoured: 0.0.0.0 stops mapping to loopback" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "0.0.0.0) GATEWAY_PROBE=127.0.0.1 ;;", "0.0.0.0) GATEWAY_PROBE=0.0.0.0 ;;")')" \
	"no \`0.0.0.0) GATEWAY_PROBE=127.0.0.1\` arm"

# The must-fail companion taken away: a gateway published wider than the
# operator decided would read as healthy again.
run_case "bind-is-honoured: the loopback refusal is gone" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "  *) check \"gateway is NOT on loopback\" \"! curl -fsS -m3 -o /dev/null http://127.0.0.1:4100/healthz\" ;;\n", "")')" \
	"never shown to refuse loopback"

# The refusal kept, but run for every bind: on the default box it would then
# fail on a gateway that is exactly where it should be.
run_case "bind-is-honoured: the loopback refusal runs for every bind" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "  127.0.0.1|localhost|::1|0.0.0.0) ;;\n  *) check \"gateway is NOT on loopback\"", "  localhost|::1) ;;\n  *) check \"gateway is NOT on loopback\"")')" \
	"no arm that skips both 127.0.0.1 and 0.0.0.0"

# The same invariant, on the host side (#56): a gateway bound to one address
# came back from a reboot as Exited (128) and was never retried, until
# ip_nonlocal_bind and a docker-after-tailscaled drop-in were written by hand.
run_case "bind-is-honoured: the sysctl for a reboot names the wrong key" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "net.ipv4.ip_nonlocal_bind = 1\\n", "net.ipv4.ip_forward = 1\\n")')" \
	"never writes net.ipv4.ip_nonlocal_bind"

# The write kept, the refusal dropped: a box that could not be prepared would
# look installed until its first reboot.
run_case "bind-is-honoured: the sysctl write stops refusing" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "      || die \"could not write /etc/sysctl.d/90-agent-stack-bind.conf: a gateway bound to $GATEWAY_BIND would not come back after a reboot\"", "      || true")')" \
	"has no \`|| die\`"

run_case "bind-is-honoured: docker is no longer ordered after tailscaled" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "[Unit]\\nAfter=tailscaled.service\\nWants=tailscaled.service\\n", "[Unit]\\nWants=tailscaled.service\\n")')" \
	"does not carry After=tailscaled.service"

# The host block run for every bind: the default box would get a sysctl and
# a drop-in it never needed, and a refusal on a box with no /etc/sysctl.d.
run_case "bind-is-honoured: the reboot block runs for every bind" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "  127.0.0.1|localhost|::1|0.0.0.0) ;;\n  *)\n    say \"bind on", "  localhost|::1) ;;\n  *)\n    say \"bind on")')" \
	"no arm that skips both 127.0.0.1 and 0.0.0.0"

# `Started` believed again: the check that asks Docker about the port is gone.
run_case "bind-is-honoured: Started is believed about the port" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "check \"gateway has a port mapping\"", "check \"gateway has a port\"")')" \
	"is believed"

# invariant 11, the probe follows the bind the box HAS (2026-10-13): GATEWAY_PROBE
# was worked out once, before .env was read, so a re-run with GATEWAY_BIND only in
# .env probed loopback on a healthy box published on one other address and
# minted TOKENFUSE_DELEGATION_URL from the same stale value.
run_case "bind-is-honoured: the probe is not recomputed after .env is first read" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "# given (see gateway_probe_resolve at the top).\ngateway_probe_resolve\n", "# given (see gateway_probe_resolve at the top).\n")')" \
	"reads .env and is not followed by gateway_probe_resolve"

run_case "bind-is-honoured: the probe is not recomputed after .env is read again" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", " Correct it there and run this again.\"\n  gateway_probe_resolve\n", " Correct it there and run this again.\"\n")')" \
	"reads .env and is not followed by gateway_probe_resolve"

run_case "bind-is-honoured: the probe is never worked out before .env is read" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "# gateway-probe: end\ngateway_probe_resolve\n", "# gateway-probe: end\n")')" \
	"before gateway_probe_resolve has ever been called"

run_case "bind-is-honoured: a second copy of the probe mapping appears" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "say()  {", "GATEWAY_PROBE=127.0.0.1\nsay()  {")')" \
	"assigns GATEWAY_PROBE outside gateway_probe_resolve"

run_case "bind-is-honoured: the probe function maps every bind to loopback" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "    *)       GATEWAY_PROBE=\"$GATEWAY_BIND\" ;;", "    *)       GATEWAY_PROBE=127.0.0.1 ;;")')" \
	"gateway_probe_resolve gave"

run_case "bind-is-honoured: the probe function keeps the first bind it saw" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "    *)       GATEWAY_PROBE=\"$GATEWAY_BIND\" ;;", "    *)       GATEWAY_PROBE=\"${GATEWAY_PROBE:-$GATEWAY_BIND}\" ;;")')" \
	"does not follow the bind the box has"

run_case "bind-is-honoured: the probe function is renamed away" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "gateway_probe_resolve() {", "gateway_probe_pick() {")')" \
	"install.sh has no gateway_probe_resolve()"

run_case "bind-is-honoured: the probe function has no markers to lift it by" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "# gateway-probe: begin\n", "# gateway-probe: start\n")')" \
	"no '# gateway-probe: begin'"

# invariant 12: the package step never takes Docker away, and never asks apt
# for what the box already has. On Debian 13 with Docker CE, the distro's
# docker-buildx resolves to `Remv docker-ce` (#55, measured 2026-09-17).
run_case "apt-never-removes-docker: an apt line loses --no-remove" fail \
	'./scripts/apt-never-removes-docker.sh' \
	"$(py 'edit("install.sh", "apt-get install -y -qq --no-remove git curl >/dev/null 2>&1 || true", "apt-get install -y -qq git curl >/dev/null 2>&1 || true")')" \
	"has no --no-remove"

# The guard taken away: buildx asked for on every box that has docker, which
# on a Docker CE box is the exact line that removes it.
run_case "apt-never-removes-docker: buildx is asked for though the box has it" fail \
	'./scripts/apt-never-removes-docker.sh' \
	"$(py 'edit("install.sh", "if ! docker buildx version >/dev/null 2>&1; then", "if true; then")')" \
	"though the box already has it"

# The repository choice taken away: a Docker CE box asked for the distro's
# package, which is the one that conflicts with docker-ce-cli.
run_case "apt-never-removes-docker: a Docker CE box is offered the distro's buildx" fail \
	'./scripts/apt-never-removes-docker.sh' \
	"$(py 'edit("install.sh", "apt-get install -y -qq --no-remove docker-buildx-plugin >/dev/null 2>&1 || true", "apt-get install -y -qq --no-remove docker-buildx >/dev/null 2>&1 || true")')" \
	"expected docker-buildx-plugin"

# invariant 13: the gateway's semantic cache is off, explicitly. Unset,
# tokenfuse defaults it to shadow mode, one global mutex and up to 10,000
# cosine-similarity comparisons on every call (tokenfuse#319).
run_case "gateway-cache-is-off: TOKENFUSE_CACHE goes missing" fail \
	'./scripts/gateway-cache-is-off.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_CACHE: \"off\"\n", "")')" \
	"sets no TOKENFUSE_CACHE"

# Turned on rather than removed: the same fault, a different way to arrive at
# it, and the gate has to read the value, not just its presence.
run_case "gateway-cache-is-off: TOKENFUSE_CACHE flips to on" fail \
	'./scripts/gateway-cache-is-off.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_CACHE: \"off\"", "TOKENFUSE_CACHE: \"on\"")')" \
	'not "off"'

# The subject taken away: the gateway service renamed out from under the
# check (its image and bare-binary command line are how the gate finds it),
# and it must say it measured nothing rather than report OK on an empty list.
run_case "gateway-cache-is-off: no gateway service left to judge" fail \
	'./scripts/gateway-cache-is-off.sh' \
	"$(py 'edit_all("compose.yaml", "command: [\"/usr/local/bin/tokenfuse\"]", "command: [\"/usr/local/bin/tokenfuse\", \"serve\"]")')" \
	"measured NOTHING"

# invariant 19: the gateway's declassify key is minted per install and reaches
# the container from .env. Unset, POST /v1/fuse/declassify is open to anything
# that reaches the port and records only `authenticated: false`.
run_case "declassify-is-keyed: TOKENFUSE_DECLASSIFY_KEY goes missing" fail \
	'./scripts/declassify-is-keyed.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DECLASSIFY_KEY: ${GATEWAY_DECLASSIFY_KEY:?set by install.sh}\n", "")')" \
	"sets no TOKENFUSE_DECLASSIFY_KEY"

# A literal in the compose file: a key committed to a public repository.
run_case "declassify-is-keyed: the key becomes a literal" fail \
	'./scripts/declassify-is-keyed.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_DECLASSIFY_KEY: ${GATEWAY_DECLASSIFY_KEY:?set by install.sh}", "TOKENFUSE_DECLASSIFY_KEY: change-me")')" \
	"which is not a"

# An empty default: the gateway starts with the endpoint open on any box whose
# .env lacks the variable, which is the fault the key exists to close.
run_case "declassify-is-keyed: the key gets an empty default" fail \
	'./scripts/declassify-is-keyed.sh' \
	"$(py 'edit("compose.yaml", "${GATEWAY_DECLASSIFY_KEY:?set by install.sh}", "${GATEWAY_DECLASSIFY_KEY:-}")')" \
	"which is not a"

# The other half: compose reads a variable nothing mints.
run_case "declassify-is-keyed: install.sh stops minting the key" fail \
	'./scripts/declassify-is-keyed.sh' \
	"$(py 'edit("install.sh", "add_env_default GATEWAY_DECLASSIFY_KEY \"$(gen 40)\"\n", "")')" \
	"never mints it"

# Minted, but not random: one key for every install is a published key.
run_case "declassify-is-keyed: install.sh mints a fixed key" fail \
	'./scripts/declassify-is-keyed.sh' \
	"$(py 'edit("install.sh", "add_env_default GATEWAY_DECLASSIFY_KEY \"$(gen 40)\"", "add_env_default GATEWAY_DECLASSIFY_KEY \"fixed-key\"")')" \
	"not with the gen helper"

# The subject taken away: the gateway service no longer has the shape the gate
# finds it by, and it must say it measured nothing, never OK.
run_case "declassify-is-keyed: no gateway service left to judge" fail \
	'./scripts/declassify-is-keyed.sh' \
	"$(py 'edit_all("compose.yaml", "command: [\"/usr/local/bin/tokenfuse\"]", "command: [\"/usr/local/bin/tokenfuse\", \"serve\"]")')" \
	"measured NOTHING"

# The second subject taken away: no installer to read the mint from.
run_case "declassify-is-keyed: no install.sh left to read" fail \
	'./scripts/declassify-is-keyed.sh' \
	"$(py 'import os
os.rename("install.sh", "install.sh.gone")')" \
	"measured NOTHING about"

# invariant: components.json says what this launcher actually installs.
#
# The compose half of the same idea stack-up carries. Two cases: ordinary drift,
# and the reader losing its subject.
run_case "manifest-is-true: a compose service is started and not declared" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'import json
p = "components.json"
d = json.load(open(p))
c = d["components"][0]["checked"]
before = len(c["installs_services"])
c["installs_services"] = [s for s in c["installs_services"] if s != "caddy"]
assert len(c["installs_services"]) == before - 1, "caddy was not in the declared list"
json.dump(d, open(p, "w"), indent=2)')" \
	"and components.json does not say so"

# The service keys are the names ABOVE the volumes block, so losing that block
# means the reader cannot tell a service from a volume. It must say it measured
# nothing rather than compare two lists it no longer understands.
run_case "manifest-is-true: compose.yaml loses the block that bounds the services" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'edit("compose.yaml", "\nvolumes:", "\nVOLUMES:")')" \
	"measured NOTHING"

# It declares that it schedules nothing, and that has to be checked rather than
# assumed: the day a routine arrives, this file has to say what it runs.
# It declared that it schedules nothing until 2026-08-28, and now declares four.
# Either way the check has to be able to see a routine arrive that the manifest
# does not claim: a governance routine running unrecorded is the same problem in
# both directions.
run_case "manifest-is-true: a routine arrives and the manifest does not claim it" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'edit("install.sh", "say \"building images", "say \"qryx-trend building images")')" \
	"does not"

# A pinned tag bumped in compose.yaml and nowhere else. This is the failure the
# pulls list exists for and it is not hypothetical: the estate has already spent
# a session where one launcher pulled a version another still named, and the
# symptom is a container that works until something restarts it. The mutation
# is one character in one tag, which is exactly how it would arrive.
run_case "manifest-is-true: a pulled tag moves in compose and not in the manifest" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/wardryx:v2.11.0", "ghcr.io/taipanbox/wardryx:v1.0.9")')" \
	"an image it pulls"

# invariant 15: the delegation plane's default is byte-for-byte what it was
# before this plane existed: vouchryx off, and the gateway's six
# TOKENFUSE_DELEGATION_* variables all defaulting to empty.
run_case "delegation-off-by-default: a delegation variable gets a literal default" fail \
	'./scripts/delegation-off-by-default.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_DELEGATION_AUDIENCE: ${TOKENFUSE_DELEGATION_AUDIENCE:-}", "TOKENFUSE_DELEGATION_AUDIENCE: stack-single")')" \
	"not the empty-default form"

run_case "delegation-off-by-default: the profile starts when DELEGATION_ON is not 1" fail \
	'./scripts/delegation-off-by-default.sh' \
	"$(py 'edit("install.sh", "if [ \"${DELEGATION_ON:-0}\" = 1 ]; then UP_PROFILES+=(--profile delegation); fi", "[ \"${DELEGATION_ON:-0}\" = 1 ] || UP_PROFILES+=(--profile delegation)")')" \
	"an inverted test that starts vouchryx on a default box"

run_case "delegation-off-by-default: DELEGATION_ON is set to 1 with no switch above it" fail \
	'./scripts/delegation-off-by-default.sh' \
	"$(py 'edit("install.sh", "DELEGATION_ON=0          # 1 when vouchryx runs this run: WITH_DELEGATION or agent tokens\n", "DELEGATION_ON=0          # 1 when vouchryx runs this run: WITH_DELEGATION or agent tokens\nDELEGATION_ON=1\n")')" \
	"sets DELEGATION_ON=1 with no WITH_DELEGATION or WITH_AGENT_TOKENS switch"

run_case "delegation-off-by-default: install.sh starts the profile unconditionally" fail \
	'./scripts/delegation-off-by-default.sh' \
	"$(py 'edit("install.sh", "if [ \"${DELEGATION_ON:-0}\" = 1 ]; then UP_PROFILES+=(--profile delegation); fi", "UP_PROFILES+=(--profile delegation)")')" \
	"no WITH_DELEGATION guard"

# invariant 26: closing a retained reservation is off by default, and on, the
# gateway and the console hold the same secret bytes, never printed.
run_case "closure-off-by-default: the gateway's secret gets a required form" fail \
	'./scripts/closure-off-by-default.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_CLOSURE_SECRET: ${CLOSURE_SECRET:-}", "TOKENFUSE_CLOSURE_SECRET: ${CLOSURE_SECRET:?set by install.sh}")')" \
	"not the empty-default form"

run_case "closure-off-by-default: the console's file gets a literal" fail \
	'./scripts/closure-off-by-default.sh' \
	"$(py 'edit("compose.yaml", "GENARYX_CLOSURE_SECRET_FILE: ${CLOSURE_SECRET_FILE:-}", "GENARYX_CLOSURE_SECRET_FILE: /run/closure/secret")')" \
	"not the empty-default"

run_case "closure-off-by-default: install.sh mints the secret unconditionally" fail \
	'./scripts/closure-off-by-default.sh' \
	"$(py 'edit("install.sh", "if [ \"${WITH_CLOSURE:-}\" = \"1\" ]; then", "if true; then")')" \
	"no WITH_CLOSURE guard"

run_case "closure-off-by-default: the console's copy gets a trailing newline" fail \
	'./scripts/closure-off-by-default.sh' \
	"$(py 'edit("install.sh", "printf \x27%s\x27 \"$closure_secret\" >closure/secret.tmp", "printf \x27%s\\n\x27 \"$closure_secret\" >closure/secret.tmp")')" \
	"other than printf"

run_case "closure-off-by-default: the secret is printed" fail \
	'./scripts/closure-off-by-default.sh' \
	"$(py 'edit("install.sh", "  note \"closing retained reservations is on: one secret, in .env and in ./closure/secret\"", "  note \"closing retained reservations is on: one secret, in .env and in ./closure/secret\"\n  note \"the secret is $closure_secret\"")')" \
	"which can print it"

run_case "closure-off-by-default: a comment near it is reworded" pass \
	'./scripts/closure-off-by-default.sh' \
	"$(py 'edit("install.sh", "# the console, with no trailing newline:", "# the console, without a trailing newline:")')"

run_case "closure-off-by-default: no console variable left to judge" fail \
	'./scripts/closure-off-by-default.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_CLOSURE_SECRET_FILE: ${CLOSURE_SECRET_FILE:-}\n", "")')" \
	"measured nothing"

# The signing key and the revoke key never reach a printed line.
run_case "delegation-key-not-printed: the revoke key is expanded into a print call" fail \
	'./scripts/delegation-key-not-printed.sh' \
	"$(py 'edit("install.sh", "add_env_default VOUCHRYX_REVOKE_KEYS \"$(gen 40)\"", "add_env_default VOUCHRYX_REVOKE_KEYS \"$(gen 40)\"\nnote \"debug: $VOUCHRYX_REVOKE_KEYS\"")')" \
	"expands \$VOUCHRYX_REVOKE_KEYS"

# The signing key and the revoke key are reused, never regenerated, on a
# re-run: installer second-run faults are a known class in this estate.
run_case "delegation-key-reused-on-rerun: the signing key is minted on every run" fail \
	'./scripts/delegation-key-reused-on-rerun.sh' \
	"$(py 'edit("install.sh", "if [ ! -f delegation/signing.pem ]; then", "if true; then")')" \
	"regenerated the signing key"

run_case "delegation-key-reused-on-rerun: a refused signature still mints a key" fail \
	'./scripts/delegation-key-reused-on-rerun.sh' \
	"$(py 'edit("install.sh", "ghcr.io/*) cosign_install; image_verify \"$1\" ;;", "ghcr.io/*) cosign_install ;;")')" \
	"a key was minted after the signature of the image that mints its keys was refused"

# The origin the delegation plane is told to check a hand-off proof against has
# to follow the bind in .env on a re-run, not the one the run started with.
run_case "delegation-key-reused-on-rerun: the delegation origin is minted from a stale probe" fail \
	'./scripts/delegation-key-reused-on-rerun.sh' \
	"$(py 'edit("install.sh", "# given (see gateway_probe_resolve at the top).\ngateway_probe_resolve\n", "# given (see gateway_probe_resolve at the top).\n")')" \
	"TOKENFUSE_DELEGATION_URL was minted as http://127.0.0.1:4100"

# invariant 18: typed answers come from the place the operator chose. Each
# case below breaks one thing a wrong default or a careless edit would break,
# and the gate has to say which.
run_case "typed-data-mode: jev stops refusing when it has no key file" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "die \"TYPED_MODE=jev needs TYPED_JEV_KEY_FILE=", "note \"TYPED_MODE=jev needs TYPED_JEV_KEY_FILE=")')" \
	"jev with no key file: it was accepted"

run_case "typed-data-mode: a missing or empty key file is believed" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "  [ -n \"$1\" ] && [ -f \"$1\" ] && [ -r \"$1\" ] && LC_ALL=C grep -q \x27[^[:space:]]\x27 \"$1\"", "  true")')" \
	"it was accepted"

run_case "typed-data-mode: a refusal echoes the key it was given" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "die \"TYPED_MODE=jev: TYPED_JEV_KEY_FILE does not name", "die \"TYPED_MODE=jev: TYPED_JEV_KEY_FILE=$TYPED_JEV_KEY_FILE does not name")')" \
	"echoed the key it was given"

run_case "no-key-in-a-message: a note names the client keys file by its contents" fail \
	'./scripts/no-key-in-a-message.sh' \
	"$(py 'edit("install.sh", "to the file named by CLIENT_KEYS_FILE (its mode is kept", "to $CLIENT_KEYS_FILE (its mode is kept")')" \
	"expands"

run_case "typed-data-mode: installing the key prints it" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "note \"key file installed at $dir/$2 (read only; its contents are never shown)\"", "note \"key file installed at $dir/$2: $(cat \"$1\")\"")')" \
	"bytes were printed"

run_case "typed-data-mode: the key becomes an environment value in .env" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "        [ -z \"${TYPED_JEV_KEY_FILE:-}\" ] || typed_install_key \"$TYPED_JEV_KEY_FILE\" jev-key\n", "        [ -z \"${TYPED_JEV_KEY_FILE:-}\" ] || typed_install_key \"$TYPED_JEV_KEY_FILE\" jev-key\n        typed_set_env TYPRYX_JEV_KEY \"$(cat \"$TYPED_JEV_KEY_FILE\")\"\n")')" \
	"bytes are in .env"

run_case "typed-data-mode: own-model accepts a URL that is not /v1" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "  [[ \"$1\" =~ $re ]]", "  true")')" \
	"a URL not ending in /v1: it was accepted"

run_case "typed-data-mode: own-model stops requiring a model name" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "|| die \"TYPED_MODE=own-model needs TYPED_MODEL_NAME", "|| note \"TYPED_MODE=own-model needs TYPED_MODEL_NAME")')" \
	"own-model with no model name: it was accepted"

# The default. A box that set nothing must not acquire a third-party-facing
# service because a default moved.
run_case "typed-data-mode: nothing set installs typryx" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "  else\n    mode=off\n  fi", "  else\n    mode=stub\n  fi")')" \
	"nothing set: the plane is"

# Back-compat: WITH_TYPED=1 alone was the stub and stays it.
run_case "typed-data-mode: WITH_TYPED=1 alone stops being the stub" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "    mode=stub\n  else", "    mode=off\n  else")')" \
	"WITH_TYPED=1 alone: the plane is"

run_case "typed-data-mode: the typed profile is brought up unconditionally" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "[ \"$TYPED_PLANE\" = off ]      || UP_PROFILES+=(--profile typed)", "UP_PROFILES+=(--profile typed)")')" \
	"TYPED_PLANE does not decide"

run_case "typed-data-mode: the key directory is mounted writable" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("compose.yaml", "      - ./typed:/run/typed:ro", "      - ./typed:/run/typed")')" \
	"not a read-only bind"

run_case "typed-data-mode: typryx leaves its profile and is in every install" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("compose.yaml", "    profiles: [\"typed\"]\n    image: ${TYPRYX_IMAGE", "    image: ${TYPRYX_IMAGE")')" \
	"typryx is in the default set"

# Invariant 2 for this block: a re-run that chose nothing must keep what the
# first run chose. A saved mode that is not read back turns the plane off on
# the next plain `./install.sh`, which looks like an upgrade that removed it.
run_case "typed-data-mode: a re-run forgets the saved mode" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "  elif [ \"$TYPED_SAVED_MODE\" = jev ] || [ \"$TYPED_SAVED_MODE\" = own-model ]; then", "  elif false; then")')" \
	"jev re-run with nothing set"

run_case "typed-data-mode: switching mode leaves the old mode's lines" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "        typed_forget_env \"${TYPED_OWNED[@]}\"\n        typed_set_env TYPED_MODE jev", "        typed_set_env TYPED_MODE jev")')" \
	"left the own-model lines"

# The stub is recorded, so a plain re-run keeps it (invariant 18). Each case plants
# the fault that would bring back the downgrade: the stub not written down, a
# saved stub not read back, an explicit off that does not stick, and the same
# read-back for own-model, which had none.
run_case "typed-data-mode: WITH_TYPED=1 stops recording the stub" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "        typed_set_env TYPED_MODE stub", "        :")')" \
	"WITH_TYPED=1 alone: TYPED_MODE='stub' is not the one line written to .env"

run_case "typed-data-mode: a plain re-run forgets a saved stub" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "  elif [ -n \"${WITH_TYPED:-}\" ] || [ \"$TYPED_SAVED_MODE\" = stub ]; then", "  elif [ -n \"${WITH_TYPED:-}\" ]; then")')" \
	"stub re-run with nothing set: the plane is"

run_case "typed-data-mode: an explicit TYPED_MODE=off does not stick over a stub" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "      [ \"$TYPED_EXPLICIT\" = 0 ] || typed_set_env TYPED_MODE off", "      :")')" \
	"TYPED_MODE=off over a stub box was not recorded"

run_case "typed-data-mode: a re-run forgets a saved own-model" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "  elif [ \"$TYPED_SAVED_MODE\" = jev ] || [ \"$TYPED_SAVED_MODE\" = own-model ]; then", "  elif [ \"$TYPED_SAVED_MODE\" = jev ]; then")')" \
	"own-model re-run with a new URL"

# The training log and the pin (typryx; the log needs v0.3.0 or later, and the
# risk-signal proxy v0.4.0, and v0.4.1 is the pin now). Each case plants the fault the
# matching check in scripts/typed-data-mode.sh exists for.
run_case "typed-data-mode: the training log is on when nobody asked" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "  case \"$TYPED_TRAIN\" in\n    1)\n      typed_set_env TYPRYX_TRAINING_DIR", "  case \"$TYPED_TRAIN\" in\n    \"\"|1)\n      typed_set_env TYPRYX_TRAINING_DIR")')" \
	"names a training log in .env"

run_case "typed-data-mode: training is accepted with typryx off" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "  if [ \"$TYPED_TRAIN\" = 1 ] && [ \"$mode\" = off ]; then", "  if false; then")')" \
	"it was accepted, and it must refuse"

run_case "typed-data-mode: a value that is not a switch is believed" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "    *) die \"TYPED_TRAINING must be 1 (log on) or 0 (log off). Nothing was installed.\" ;;", "    *) ;;")')" \
	"TYPED_TRAINING=yes"

run_case "typed-data-mode: TYPED_TRAINING=0 does not turn the log off" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "    0) typed_forget_env TYPRYX_TRAINING_DIR ;;", "    0) : ;;")')" \
	"left TYPRYX_TRAINING_DIR in .env"

run_case "typed-data-mode: switching mode drops the training log" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "TYPRYX_OPENAI_KEY_FILE TYPRYX_TIMEOUT_MS)", "TYPRYX_OPENAI_KEY_FILE TYPRYX_TIMEOUT_MS TYPRYX_TRAINING_DIR)")')" \
	"silently turned the training log off"

run_case "typed-data-mode: compose stops passing the training dir to typryx" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("compose.yaml", "      TYPRYX_TRAINING_DIR: ${TYPRYX_TRAINING_DIR:-}\n", "")')" \
	"would not reach typryx"

run_case "typed-data-mode: the volume the training log sits on is read only" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("compose.yaml", "      - typryxdata:/var/lib/typryx\n      # The shared bus, read-write", "      - typryxdata:/var/lib/typryx:ro\n      # The shared bus, read-write")')" \
	"not a writable volume"

run_case "typed-data-mode: the installer points the training log outside the volume" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "typed_set_env TYPRYX_TRAINING_DIR /var/lib/typryx/training", "typed_set_env TYPRYX_TRAINING_DIR /srv/training")')" \
	"did not write TYPRYX_TRAINING_DIR"

run_case "typed-data-mode: no volume is mounted where the training log lives" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("compose.yaml", "      - typryxdata:/var/lib/typryx\n      # The shared bus, read-write", "      - typryxdata:/var/lib/typryx-data\n      # The shared bus, read-write")')" \
	"no volume holds"

run_case "typed-data-mode: compose still pins a typryx older than the pin" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/typryx:v0.7.2@sha256:fff4a5e71df601422797615179747e08c486db74aa3039c9d34821429b0b8f0f}", "ghcr.io/taipanbox/typryx:v0.2.0}")')" \
	"compose.yaml pins typryx v0.2.0"

run_case "typed-data-mode: a request setting is not passed to typryx" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("compose.yaml", "      TYPRYX_OPENAI_REASONING_EFFORT: ${TYPRYX_OPENAI_REASONING_EFFORT:-}\n      TYPRYX_TIMEOUT_MS: ${TYPRYX_TIMEOUT_MS:-}\n      # @decided 2026-09-30", "      TYPRYX_TIMEOUT_MS: ${TYPRYX_TIMEOUT_MS:-}\n      # @decided 2026-09-30")')" \
	"reasoning_effort is None"

run_case "typed-risk-signal: the proxy misses a request setting typryx has" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "      TYPRYX_OPENAI_REASONING_EFFORT: ${TYPRYX_OPENAI_REASONING_EFFORT:-}\n      TYPRYX_TIMEOUT_MS: ${TYPRYX_TIMEOUT_MS:-}\n    volumes:", "      TYPRYX_TIMEOUT_MS: ${TYPRYX_TIMEOUT_MS:-}\n    volumes:")')" \
	"TYPRYX_OPENAI_REASONING_EFFORT differs"

run_case "typed-risk-signal: the proxy stops exporting its counters" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "      TYPRYX_PROXY_METRICS_ADDR: 0.0.0.0:4331\n", "")')" \
	"does not export its counters"
run_case "typed-risk-signal: the installer stops reading the proxy counters" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "check \"typed risk signal: the proxy exports its counters\" \\\n", "check \"typed risk signal: the proxy answers again\" \\\n")')" \
	"does not check that the proxy exports its counters"

run_case "typed-data-mode: components.json keeps the old typryx pin" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("components.json", "ghcr.io/taipanbox/typryx:v0.7.2", "ghcr.io/taipanbox/typryx:v0.2.0")')" \
	"components.json names typryx:v0.2.0"

run_case "typed-data-mode: the README names a typryx tag compose does not pin" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("docs/typed-answers.md", "this launcher pins typryx v0.7.2, so it is there", "this launcher pins ghcr.io/taipanbox/typryx:v0.2.0, so it is there")')" \
	"docs/typed-answers.md names typryx:v0.2.0"

# ---- run-budget-ceiling (invariant 20): tokenfuse 1.5.0's ceiling is OFF unless
# every gateway sets it, and nothing on a box says so when it is not set.
run_case "run-budget-ceiling: the gateway loses its ceiling" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MAX_RUN_BUDGET_USD: ${RUN_BUDGET_CEILING_USD:-5.00}\n", "")')" \
	"sets no TOKENFUSE_MAX_RUN_BUDGET_USD"

run_case "run-budget-ceiling: the ceiling becomes a literal" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MAX_RUN_BUDGET_USD: ${RUN_BUDGET_CEILING_USD:-5.00}", "TOKENFUSE_MAX_RUN_BUDGET_USD: \"5.00\"")')" \
	"A literal cannot be moved by the"

run_case "run-budget-ceiling: the ceiling reads a variable the installer does not set" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MAX_RUN_BUDGET_USD: ${RUN_BUDGET_CEILING_USD:-5.00}", "TOKENFUSE_MAX_RUN_BUDGET_USD: ${BUDGET_CEILING:-5.00}")')" \
	"A literal cannot be moved by the"

run_case "run-budget-ceiling: the default ceiling drifts" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("compose.yaml", "${RUN_BUDGET_CEILING_USD:-5.00}", "${RUN_BUDGET_CEILING_USD:-50.00}")')" \
	"defaults the ceiling to 50.00"

# Zero is a valid-looking default that tokenfuse refuses to start on.
run_case "run-budget-ceiling: the default ceiling is zero" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("compose.yaml", "${RUN_BUDGET_CEILING_USD:-5.00}", "${RUN_BUDGET_CEILING_USD:-0}")')" \
	"defaults the ceiling to 0"

run_case "run-budget-ceiling: the installer accepts zero" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("install.sh", " && [[ \"$1\" =~ [1-9] ]]\n", "\n")')" \
	"was accepted, and tokenfuse would exit 2 on it"

# No brace in the pattern: macOS bash 3.2 brace-expands a `{1,12}` inside
# "$(py '...')", the pattern is then not found and the case reads BROKEN.
run_case "run-budget-ceiling: the installer accepts an exponent" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("install.sh", "  [[ \"$1\" =~ ^[0-9]", "  [[ \"$1\" =~ ^[0-9eE.+-]+$ ]] && return 0\n  [[ \"$1\" =~ ^[0-9]")')" \
	"was accepted, and tokenfuse would exit 2 on it"

run_case "run-budget-ceiling: the refusal echoes the value" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("install.sh", "die \"RUN_BUDGET_CEILING_USD must be a positive number", "die \"RUN_BUDGET_CEILING_USD=$CEILING_SET must be a positive number")')" \
	"echoed the value"

run_case "run-budget-ceiling: a second figure is appended instead of replacing the first" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("install.sh", "&& ENV_HERE=\"${3:+$2}\" env_line drop \"$1\" >\"$tmp\"", "&& cat \"$env\" >\"$tmp\"")')" \
	"did not replace the first"

run_case "run-budget-ceiling: a bad ceiling left in .env is accepted" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"$saved\" ] && ! ceiling_valid \"$saved\"; then", "  if false; then")')" \
	"left in .env was accepted"

run_case "run-budget-ceiling: the installer never writes the figure" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("install.sh", "# The ceiling on a run budget (section 0c): written only when this run set it.\nceiling_apply\n", "# The ceiling on a run budget (section 0c): written only when this run set it.\n")')" \
	"never calls ceiling_resolve and ceiling_apply"

run_case "run-budget-ceiling: no gateway service left to judge" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit_all("compose.yaml", "    command: [\"/usr/local/bin/tokenfuse\"]\n", "    command: [\"/usr/local/bin/tokenfuse\", \"serve\"]\n")')" \
	"measured NOTHING about the run-budget"

run_case "run-budget-ceiling: the installer block is gone" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("install.sh", "# run-budget-ceiling: begin\n", "# run-budget-ceiling: start\n")')" \
	"measured nothing about the installer's half"

# ---- firewall-is-enforce (invariant 27): tokenfuse ignores a mode it does not
# know and runs shadow, which refuses nothing. Every gateway defaults the
# firewall to enforce, one installer value moves it, and nothing else may.
run_case "firewall-is-enforce: the gateway loses its firewall setting" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_FIREWALL: ${TOKENFUSE_FIREWALL:-enforce}\n", "")')" \
	"sets no TOKENFUSE_FIREWALL"

run_case "firewall-is-enforce: the default becomes shadow" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("compose.yaml", "${TOKENFUSE_FIREWALL:-enforce}", "${TOKENFUSE_FIREWALL:-shadow}")')" \
	"defaults the agent firewall to shadow"

run_case "firewall-is-enforce: the default becomes off" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("compose.yaml", "${TOKENFUSE_FIREWALL:-enforce}", "${TOKENFUSE_FIREWALL:-off}")')" \
	"defaults the agent firewall to off"

run_case "firewall-is-enforce: the setting becomes a literal" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_FIREWALL: ${TOKENFUSE_FIREWALL:-enforce}", "TOKENFUSE_FIREWALL: enforce")')" \
	"A literal cannot be moved by the one installer switch"

run_case "firewall-is-enforce: the setting reads another variable" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_FIREWALL: ${TOKENFUSE_FIREWALL:-enforce}", "TOKENFUSE_FIREWALL: ${FIREWALL_MODE:-enforce}")')" \
	"A literal cannot be moved by the one installer switch"

# A second start is the case a hard-coded name would miss: the subjects come
# from the file, so a new gateway service that defaults to shadow is judged.
run_case "firewall-is-enforce: a second gateway start defaults to shadow" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("compose.yaml", "  tokenfuse-gateway:\n    <<: [*restart, *baseline]\n", "  tokenfuse-gateway-canary:\n    image: ${TOKENFUSE_IMAGE:-ghcr.io/taipanbox/tokenfuse:v1.15.0}\n    command: [\"/usr/local/bin/tokenfuse\"]\n    environment:\n      TOKENFUSE_FIREWALL: ${TOKENFUSE_FIREWALL:-shadow}\n  tokenfuse-gateway:\n    <<: *restart\n")')" \
	"defaults the agent firewall to shadow"

run_case "firewall-is-enforce: no gateway service left to judge" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit_all("compose.yaml", "    command: [\"/usr/local/bin/tokenfuse\"]\n", "    command: [\"/usr/local/bin/tokenfuse\", \"serve\"]\n")')" \
	"measured NOTHING about the agent"

run_case "firewall-is-enforce: the installer accepts a value tokenfuse ignores" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("install.sh", "off|shadow|enforce) return 0 ;;\n    *) return 1 ;;", "off|shadow|enforce) return 0 ;;\n    *) return 0 ;;")')" \
	"was accepted, and tokenfuse would refuse to start on it"

run_case "firewall-is-enforce: the installer writes a second line instead of replacing" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("install.sh", "&& ENV_HERE=\"${3:+$2}\" env_line drop \"$1\" >\"$tmp\"", "&& cat \"$env\" >\"$tmp\"")')" \
	"did not replace the first"

run_case "firewall-is-enforce: a bad mode left in .env is accepted" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"$saved\" ] && ! firewall_valid \"$saved\"; then", "  if false; then")')" \
	"left in .env was accepted"

run_case "firewall-is-enforce: the refusal echoes the value" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("install.sh", "die \"TOKENFUSE_FIREWALL must be enforce", "die \"TOKENFUSE_FIREWALL=$FIREWALL_SET must be enforce")')" \
	"echoed the value"

run_case "firewall-is-enforce: the installer block is gone" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("install.sh", "# firewall-mode: begin\n", "# firewall-mode: start\n")')" \
	"measured nothing about the installer's half"

run_case "firewall-is-enforce: the installer never writes the mode" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("install.sh", "(section 0d): written only when this run set it.\nfirewall_apply\n", "(section 0d): written only when this run set it.\n")')" \
	"never calls firewall_resolve and firewall_apply"

# A comment that names the setting and a mode is not the setting.
run_case "firewall-is-enforce: a comment that names shadow is not the setting" pass \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_FIREWALL: ${TOKENFUSE_FIREWALL:-enforce}\n", "      # e.g. TOKENFUSE_FIREWALL: shadow in .env, see the README.\n      TOKENFUSE_FIREWALL: ${TOKENFUSE_FIREWALL:-enforce}\n")')"

# ---- pii-is-shadow (invariant 28): personal data is recorded in shadow by
# default, on the gateway and on the MCP broker, and one installer value moves
# both. tokenfuse refuses to start on an unknown value (v1.12.0 on), and the
# installer must refuse one before a box is touched.
run_case "pii-is-shadow: the gateway loses its PII setting" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}\n", "")')" \
	"sets no TOKENFUSE_DLP_PII"

run_case "pii-is-shadow: the gateway defaults PII detection to off" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}", "TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-off}")')" \
	"defaults PII detection to off"

run_case "pii-is-shadow: the gateway defaults PII detection to block" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}", "TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-block}")')" \
	"defaults PII detection to block"

run_case "pii-is-shadow: the gateway's setting becomes a literal" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}", "TOKENFUSE_DLP_PII: shadow")')" \
	"A literal cannot be moved by the one installer switch"

run_case "pii-is-shadow: the gateway's setting reads another variable" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}", "TOKENFUSE_DLP_PII: ${PII_MODE:-shadow}")')" \
	"A literal cannot be moved by the one installer switch"

run_case "pii-is-shadow: the broker loses its PII setting" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}\n", "")')" \
	"sets no TOKENFUSE_MCP_DLP_PII"

run_case "pii-is-shadow: the broker defaults PII detection to off" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}", "TOKENFUSE_MCP_DLP_PII: ${TOKENFUSE_DLP_PII:-off}")')" \
	"defaults PII detection to off"

run_case "pii-is-shadow: the broker reads its own switch, not the one the gateway reads" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}", "TOKENFUSE_MCP_DLP_PII: ${TOKENFUSE_MCP_DLP_PII:-shadow}")')" \
	"A literal cannot be moved by the one installer switch"

# A second gateway start is the case a hard-coded name would miss: the subjects
# come from the file, so a new gateway that defaults to off is judged.
run_case "pii-is-shadow: a second gateway start defaults to off" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "  tokenfuse-gateway:\n    <<: [*restart, *baseline]\n", "  tokenfuse-gateway-canary:\n    image: ${TOKENFUSE_IMAGE:-ghcr.io/taipanbox/tokenfuse:v1.15.0}\n    command: [\"/usr/local/bin/tokenfuse\"]\n    environment:\n      TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-off}\n  tokenfuse-gateway:\n    <<: *restart\n")')" \
	"defaults PII detection to off"

# Both subjects renamed away: nothing is judged, and the gate must say so.
run_case "pii-is-shadow: no gateway and no broker left to judge" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit_all("compose.yaml", "    command: [\"/usr/local/bin/tokenfuse\"]\n", "    command: [\"/usr/local/bin/tokenfuse\", \"serve\"]\n")
edit("compose.yaml", "    command: [\"mcp-broker\"]\n", "    command: [\"mcp-broker\", \"serve\"]\n")')" \
	"measured NOTHING"

run_case "pii-is-shadow: the installer accepts a value tokenfuse reads as off" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("install.sh", "off|shadow|mask|block) return 0 ;;\n    *) return 1 ;;", "off|shadow|mask|block) return 0 ;;\n    *) return 0 ;;")')" \
	"was accepted, and tokenfuse would refuse to start on it"

run_case "pii-is-shadow: the installer writes a second line instead of replacing" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("install.sh", "&& ENV_HERE=\"${3:+$2}\" env_line drop \"$1\" >\"$tmp\"", "&& cat \"$env\" >\"$tmp\"")')" \
	"did not replace the first"

run_case "pii-is-shadow: a bad value left in .env is accepted" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"$saved\" ] && ! pii_valid \"$saved\"; then", "  if false; then")')" \
	"left in .env was accepted"

run_case "pii-is-shadow: the first line of .env is judged, not the last" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("install.sh", "{ found++; got = v; here() }", "{ if (!found++) got = v; here() }")')" \
	"a bad last line after a good one"

run_case "pii-is-shadow: a line with export in front is passed over" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("install.sh", " sub(/^export[ \\t]+/, \"\", s)\n", "\n")')" \
	"a bad line with export in front"

run_case "pii-config: the run reads another PII line than compose does" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("install.sh", "\"$(pii_saved)\" = off", "\"$(sed -n s/^TOKENFUSE_DLP_PII=//p \"$STACK_DIR/.env\" | head -n 1)\" = off")')" \
	"the run reads another PII line than compose does"

run_case "pii-is-shadow: the refusal echoes the value" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("install.sh", "die \"TOKENFUSE_DLP_PII must be off", "die \"TOKENFUSE_DLP_PII=$PII_SET must be off")')" \
	"echoed the value"

run_case "pii-is-shadow: the installer block is gone" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("install.sh", "# pii-mode: begin\n", "# pii-mode: start\n")')" \
	"measured nothing about the installer's half"

run_case "pii-is-shadow: the installer never writes the value" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("install.sh", "# The PII switch (section 0e): written only when this run set it.\npii_apply\n", "# The PII switch (section 0e): written only when this run set it.\n")')" \
	"never calls pii_resolve and pii_apply"

# The refusal means nothing was installed only if the check runs before the
# first package install. Moved behind it, a refused value arrives too late.
run_case "pii-is-shadow: the validation runs after the first package install" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("install.sh", "# pii-mode: end\npii_resolve\n", "# pii-mode: end\n")
edit("install.sh", "  apt-get update -qq\n", "  apt-get update -qq\npii_resolve\n")')" \
	"runs after the first package install"

# A comment that names the setting and a mode is not the setting.
run_case "pii-is-shadow: a comment that names off is not the setting" pass \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}\n", "      # e.g. TOKENFUSE_DLP_PII: off in .env, see the README.\n      TOKENFUSE_DLP_PII: ${TOKENFUSE_DLP_PII:-shadow}\n")')"

# ---- dlp-unread (invariant 108): one word for the files no scanner reads, on every gateway, kept across upgrades.
run_case "dlp-unread: a gateway lets files go on by default" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_DLP_UNREAD: ${TOKENFUSE_DLP_UNREAD:-pictures}", "TOKENFUSE_DLP_UNREAD: ${TOKENFUSE_DLP_UNREAD:-note}")')" \
	"with tokenfuse's default, pictures"

run_case "dlp-unread: the second door is forgotten" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'p = "compose.yaml"; s = open(p).read(); l = "      TOKENFUSE_DLP_UNREAD: ${TOKENFUSE_DLP_UNREAD:-pictures}\n"; assert s.count(l) == 2; i = s.rindex(l); open(p, "w").write(s[:i] + s[i + len(l):])')" \
	"sets TOKENFUSE_DLP_UNREAD to nothing"

run_case "dlp-unread: the setting becomes a literal" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_DLP_UNREAD: ${TOKENFUSE_DLP_UNREAD:-pictures}", "TOKENFUSE_DLP_UNREAD: pictures")')" \
	"not to the one word of .env"

run_case "dlp-unread: a gateway runs a tokenfuse that does not know the word" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'import re; p = "compose.yaml"; s = open(p).read(); n = re.sub(r"/tokenfuse:v[0-9.]+@", "/tokenfuse:v1.41.1@", s); assert n != s; open(p, "w").write(n)')" \
	"runs a tokenfuse before v1.43.0"

run_case "dlp-unread: no gateway left to judge (measured nothing)" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit_all("compose.yaml", "    command: [\"/usr/local/bin/tokenfuse\"]\n", "    command: [\"/usr/local/bin/tokenfuse\", \"serve\"]\n")')" \
	"measured NOTHING"

run_case "dlp-unread: a mistyped word is taken" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "pictures|refuse|note) return 0 ;; *) return 1 ;; esac", "pictures|refuse|note) return 0 ;; *) return 0 ;; esac")')" \
	"the word 'notes' is taken"

run_case "dlp-unread: the refusal echoes the word" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "die \"TOKENFUSE_DLP_UNREAD must be exactly", "die \"TOKENFUSE_DLP_UNREAD=$DLP_UNREAD_SET must be exactly")')" \
	"the refusal echoes the value"

run_case "dlp-unread: a bad word left in .env is taken" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "  [ -z \"$saved\" ] || dlp_unread_valid \"$saved\" \\\n", "  true \\\n")')" \
	"left in .env is taken"

run_case "dlp-unread: a second line is written beside the first" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "&& ENV_HERE=\"${3:+$2}\" env_line drop \"$1\" >\"$tmp\"", "&& cat \"$env\" >\"$tmp\"")')" \
	"as the one line of its name"

run_case "dlp-unread: a run that says nothing takes the word away" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "  [ -z \"$DLP_UNREAD_SET\" ] || env_keep", "  DLP_UNREAD_SET=\"${DLP_UNREAD_SET:-pictures}\"\n  [ -z \"$DLP_UNREAD_SET\" ] || env_keep")')" \
	"a run that says nothing does not keep note"

run_case "dlp-unread: the run says that files go on where they are refused" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "    *)      said=\"are refused, pictures go on (TOKENFUSE", "    *)      said=\"all go on (TOKENFUSE")')" \
	"the run does not say what holds"

run_case "dlp-unread: the word is judged after the first package" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "# dlp-unread: end\ndlp_unread_resolve\n", "# dlp-unread: end\n"); edit("install.sh", "  apt-get update -qq\n", "  apt-get update -qq\ndlp_unread_resolve\n")')" \
	"before the first package is installed"

run_case "dlp-unread: the word is never written" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "\ndlp_unread_apply\n", "\n")')" \
	"never writes the word"

run_case "dlp-unread: install.sh does not read the name from .env" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "TOKENFUSE_DLP_PII TOKENFUSE_DLP_UNREAD TOKENFUSE_FIREWALL", "TOKENFUSE_DLP_PII TOKENFUSE_FIREWALL")')" \
	"is not a name install.sh reads from .env"

run_case "dlp-unread: the installer block is gone (measured nothing)" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "# dlp-unread: begin\n", "# dlp-unread: start\n")')" \
	"measured NOTHING of the installer"

run_case "dlp-unread: an image from before the setting is taken with refuse" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "  [ \"$DLP_UNREAD_NOW\" != refuse ] || return 1\n", "")')" \
	"an image from before the setting is taken with refuse"

run_case "dlp-unread: the gateway image is not asked" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "! dlp_unread_known \"$logs\"", "false \"$logs\"")')" \
	"an image from before the setting is taken with refuse"

run_case "dlp-unread: a first install does not ask the gateway image" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "\nmint_prepare\n", "\n"); edit("install.sh", "\nidentity_check \"$IDENTITY_IMAGE\"\n", "\nidentity_check \"$IDENTITY_IMAGE\"\nmint_prepare\n")')" \
	"a first install has no client key when the gateway image is asked"

run_case "dlp-unread: the line an image prints is looked for in other words" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "'"'"'documents that no scanner reads'"'"' <<<", "'"'"'files that no scanner reads'"'"' <<<")')" \
	"an image that reads the word is not taken with refuse"

run_case "dlp-unread: a line with export in front is passed over" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", " sub(/^export[ \\t]+/, \"\", s)\n", "\n")')" \
	"does not keep note as compose reads it from"

run_case "dlp-unread: install.sh writes the word past its block" fail \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("install.sh", "\ndlp_unread_apply\n", "\ndlp_unread_apply\nprintf \"TOKENFUSE_DLP_UNREAD=note\" >>\"$STACK_DIR/.env\"\n")')" \
	"outside its block"

run_case "dlp-unread: a comment names another word (must pass)" pass \
	'./scripts/dlp-unread-is-the-operators.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DLP_UNREAD: ${TOKENFUSE_DLP_UNREAD:-pictures}\n", "      # e.g. TOKENFUSE_DLP_UNREAD: note in .env\n      TOKENFUSE_DLP_UNREAD: ${TOKENFUSE_DLP_UNREAD:-pictures}\n")')"

# ---- pii-config (invariant 28): one file of countries for every gateway and the MCP broker, off until it is given.
run_case "pii-config: compose names a file nobody gave" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_PII_CONFIG: ${GATEWAY_PII_CONFIG:-}", "TOKENFUSE_PII_CONFIG: ${GATEWAY_PII_CONFIG:-/etc/tokenfuse/pii/x.json}")')" \
	"where .env says ''"

run_case "pii-config: the broker is not told of the file" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_PII_CONFIG: ${GATEWAY_PII_CONFIG:-}\n", "")')" \
	"tokenfuse-mcp-broker sets no TOKENFUSE_MCP_PII_CONFIG"

run_case "pii-config: the OpenAI door has no mount of it" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'door("      - ./pii:/etc/tokenfuse/pii:ro\n", "")')" \
	"tokenfuse-gateway-openai does not mount ./pii"

run_case "pii-config: a door can write to the file" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("compose.yaml", "./pii:/etc/tokenfuse/pii:ro", "./pii:/etc/tokenfuse/pii")')" \
	"does not mount ./pii read only"

run_case "pii-config: a door reads the path of the host" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'door("TOKENFUSE_PII_CONFIG: ${GATEWAY_PII_CONFIG:-}", "TOKENFUSE_PII_CONFIG: ${TOKENFUSE_PII_CONFIG:-}")')" \
	"/home/op/pii.json"

run_case "pii-config: a re-run loses the file" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("install.sh", "  if [ \"${TOKENFUSE_PII_CONFIG:-}\" = off ]; then PII_CONFIG_OFF=1", "  if [ \"${TOKENFUSE_PII_CONFIG:-off}\" = off ]; then PII_CONFIG_OFF=1")')" \
	"a re-run that names no file lost it"

run_case "pii-config: off leaves the file" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_prune", "    rm -f -- \"$f\"", "    : \"$f\"")')" \
	"off did not take the file away"

run_case "pii-config: a changed file changes nothing the doors have" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_apply", "    name=\"pii-$(pii_config_sum \"$PII_CONFIG_READ\").json\"", "    name=\"pii-$(printf %064d 0).json\"")')" \
	"leaves the doors on the old rules"

run_case "pii-config: the old file goes before the doors are made anew" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_apply", "    rm -rf -- \"$PII_CONFIG_TMP\"", "    pii_config_prune; rm -rf -- \"$PII_CONFIG_TMP\"")')" \
	"was removed before the doors were made anew"

run_case "pii-config: .env names the file before it is there" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_apply", "    [ \"$(identity_env_get GATEWAY_PII_CONFIG)\" = \"$PII_CONFIG_DIR/$name\" ] || identity_env_set GATEWAY_PII_CONFIG \"$PII_CONFIG_DIR/$name\"\n", "")
within("install.sh", "pii_config_apply", "    { cat \"$PII_CONFIG_READ\" >\"$d/new\" &&", "    [ \"$(identity_env_get GATEWAY_PII_CONFIG)\" = \"$PII_CONFIG_DIR/$name\" ] || identity_env_set GATEWAY_PII_CONFIG \"$PII_CONFIG_DIR/$name\"\n    { cat \"$PII_CONFIG_READ\" >\"$d/new\" &&")')" \
	".env names a file that is not in place yet"

run_case "pii-config: a run takes the file the doors run on" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_apply", "    { cat \"$PII_CONFIG_READ\" >\"$d/new\" &&", "    rm -f \"$d\"/pii-*; { cat \"$PII_CONFIG_READ\" >\"$d/new\" &&")')" \
	"took the file the doors run on"

run_case "pii-config: the operator's own file in pii/ goes too" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_prune", "    [[ \"${f##*/}\" =~", "    true || [[ \"${f##*/}\" =~")')" \
	"a file of the operator's own in pii/ was removed"

run_case "pii-config: every account of the host can read the file" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_apply", "chmod 0440 \"$d/new\"", "chmod 0444 \"$d/new\"")')" \
	"0440"

run_case "pii-config: the doors' group is not given the file" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_apply", "chown 0:10001 \"$d/new\" && ", "")')" \
	"a door cannot read it"

run_case "pii-config: a door runs in another group" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'door("    user: \"20011:10001\"\n", "    user: \"20011:20011\"\n")')" \
	"and not in group 10001"

run_case "pii-config: the check of the image cannot read the file" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("install.sh", "--network none --user 10001:10001 \\\n      -e \"TOKENFUSE_WIRE", "--network none \\\n      -e \"TOKENFUSE_WIRE")')" \
	"the gateway image was not given the file"

run_case "pii-config: a box with no client key skips the image" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("install.sh", "[ -n \"$spec$map${PII_CONFIG_READ:-}\" ]", "[ -n \"$spec$map\" ]")')" \
	"the gateway image is not asked about the file"

run_case "pii-config: the run says on where the PII mode is off" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_apply", "if [ \"$(pii_saved)\" = off ]", "if false")')" \
	"where the PII mode is off"

run_case "pii-config: the old files are removed before the doors are made anew" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("install.sh", "\npii_config_prune\n", "\n")
edit("install.sh", "\"${COMPOSE[@]}\" \"${UP_PROFILES[@]}\" up -d --remove-orphans\n", "pii_config_prune\n\"${COMPOSE[@]}\" \"${UP_PROFILES[@]}\" up -d --remove-orphans\n")')" \
	"a file is removed before the doors that read it are made anew"

run_case "pii-config: the file is read again after it was judged" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_apply", "{ cat \"$PII_CONFIG_READ\" >\"$d/new\"", "{ cat \"$TOKENFUSE_PII_CONFIG\" >\"$d/new\"")')" \
	"not the bytes that were judged"

run_case "pii-config: a file that is no JSON object is taken" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_resolve", "[ -n \"$why\" ] || why=\"$(pii_config_json_why", "[ -z \"$why\" ] || why=\"$(pii_config_json_why")')" \
	"a JSON list was taken"

run_case "pii-config: the refusal prints the file" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'within("install.sh", "pii_config_resolve", "die \"TOKENFUSE_PII_CONFIG $why.", "die \"TOKENFUSE_PII_CONFIG $why: $(cat \"$TOKENFUSE_PII_CONFIG\").")')" \
	"prints what the file holds"

run_case "pii-config: the file is checked after the first package install" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("install.sh", "\npii_config_resolve\n", "\n")
edit("install.sh", "  apt-get update -qq\n", "  apt-get update -qq\npii_config_resolve\n")')" \
	"refused after the first package install"

run_case "pii-config: the gateway image is not asked" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("install.sh", "=${PII_CONFIG_READ:+/etc/tokenfuse/identity/pii.json}", "=")')" \
	"the gateway image was not given the file"

run_case "pii-config: an image that does not know the setting is taken" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("install.sh", "grep -qF '"'"'packs of personal data'"'"'", "true")')" \
	"an image that does not know the setting was taken"

run_case "pii-config: the doors run a tokenfuse without it" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'import re
s = open("compose.yaml").read(); n = re.sub(r"/tokenfuse:v[0-9.]+@", "/tokenfuse:v1.41.2@", s); assert n != s
open("compose.yaml", "w").write(n)')" \
	"passes over the file without a word"

run_case "pii-config: no gateway and no broker (measured nothing)" fail \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit_all("compose.yaml", "    command: [\"/usr/local/bin/tokenfuse\"]\n", "    command: [\"/usr/local/bin/tokenfuse\", \"serve\"]\n")')" \
	"measured NOTHING"

run_case "pii-config: a comment names the setting (must pass)" pass \
	'./scripts/pii-config-reaches-every-door.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_PII_CONFIG: ${GATEWAY_PII_CONFIG:-}\n", "      # e.g. TOKENFUSE_PII_CONFIG: /x.json\n      TOKENFUSE_PII_CONFIG: ${GATEWAY_PII_CONFIG:-}\n")')"

# ---- identity-files-are-checked (invariant 29): client keys and the identity
# map come in as files, are read by the gateway image before anything restarts,
# and survive a re-run. Several cases run the real gateway image, so each takes
# a few seconds. A single quote inside a mutation is written \x27: the python
# sits inside a shell single-quoted string.
run_case "identity-files: the gateway loses its client keys setting" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:?set by install.sh, which mints them when no keys file is given}\n", "")')" \
	"sets no TOKENFUSE_CLIENT_KEYS"

# Invariant 35 turned this case around: the gateway every box runs requires its keys,
# so an empty default is the fault now (a box whose .env lost them would answer anyone).
run_case "identity-files: the gateway's client keys get an empty default" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:?set by install.sh, which mints them when no keys file is given}", "TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:-}")')" \
	"not \${GATEWAY_CLIENT_KEYS:?...}"

run_case "identity-files: the gateway loses its identity map setting" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'g = open("compose.yaml").read(); i = g.index("  tokenfuse-gateway:\n"); a = "      TOKENFUSE_IDENTITY_MAP: ${GATEWAY_IDENTITY_MAP:-}\n"; assert a in g[i:], "pattern not found in the gateway"; open("compose.yaml", "w").write(g[:i] + g[i:].replace(a, "", 1))')" \
	"sets no TOKENFUSE_IDENTITY_MAP"

run_case "identity-files: the map is mounted writable" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'g = open("compose.yaml").read(); i = g.index("  tokenfuse-gateway:\n"); a = "      - ./identity:/etc/tokenfuse/identity:ro\n"; assert a in g[i:], "pattern not found in the gateway"; open("compose.yaml", "w").write(g[:i] + g[i:].replace(a, "      - ./identity:/etc/tokenfuse/identity\n", 1))')" \
	"The gateway reads the map and must"

run_case "identity-files: another service is handed the client keys" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}\n", "      GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}\n      TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:-}\n")')" \
	"console names GATEWAY_CLIENT_KEYS"

run_case "identity-files: no gateway service left to judge" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit_all("compose.yaml", "    command: [\"/usr/local/bin/tokenfuse\"]\n", "    command: [\"/usr/local/bin/tokenfuse\", \"serve\"]\n")')" \
	"measured NOTHING about client keys"

run_case "identity-files: the map path in .env is not the file inside the mount" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "IDENTITY_MAP_PATH=/etc/tokenfuse/identity/identity.json  #", "IDENTITY_MAP_PATH=/etc/tokenfuse/identity.json  #")')" \
	"which is not the file inside"

run_case "identity-files: the installer accepts a short secret" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "elif [ \"${#secret}\" -lt 24 ]", "elif [ \"${#secret}\" -lt 2 ]")')" \
	"(a secret of 23 characters) was accepted"

run_case "identity-files: the installer lets a quote or a dollar into a secret" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "re_chars=\x27^[A-Za-z0-9._~+/=@:-]+$\x27", "re_chars=\x27^[^[:space:]]+$\x27")')" \
	"(a secret with a quote) was accepted"

run_case "identity-files: the installer keeps a secret given twice" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", ") die \"$ID_KEYS_FILE_VAR: line $n gives a secret", ") note \"$ID_KEYS_FILE_VAR: line $n gives a secret")')" \
	"(a secret given twice) was accepted"

run_case "identity-files: a refusal repeats the secret" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "die \"$ID_KEYS_FILE_VAR: line $n $why.", "die \"$ID_KEYS_FILE_VAR: line $n ($line) $why.")')" \
	"repeats the secret"

run_case "identity-files: a keys file of comments alone is accepted" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "[ \"$count\" -gt 0 ] || die", "[ \"$count\" -ge 0 ] || die")')" \
	"(comments and blank lines only) was accepted"

run_case "identity-files: a NUL byte in a file is let through" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "printf \x27names a file holding a NUL byte\x27; return 0;", ":;")')" \
	"(a NUL byte) was accepted"

run_case "identity-files: a map that is not a JSON object passes the first half" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "[ \"$first\" = \"{\" ] || die", "[ -n \"$first\" ] || die")')" \
	"(a JSON array, not an object) was accepted"

run_case "identity-files: a bad key left in .env is accepted on a re-run" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "[ -z \"$why\" ] || die \".env holds a $ID_KEYS_ENV whose", "[ -z \"$why\" ] || note \".env holds a $ID_KEYS_ENV whose")')" \
	"with a short secret was accepted"

run_case "identity-files: the gateway's own refusal is not heard" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "    *\"tokenfuse gateway listening\"*) ;;\n", "    *) ;;\n")')" \
	"refused, but not saying: not declared in units[]"

run_case "identity-files: a map that configures nothing is accepted" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "grep -qF \x27identity map: ON (\x27 <<<\"$logs\" || {", "true || {")')" \
	"a map that configures nothing ({}) was accepted"

run_case "identity-files: a map that binds a key with no secret is accepted" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"$orphans\" ]; then", "  if false; then")')" \
	"a map that binds a key id no client key carries was accepted"

run_case "identity-files: a client key the map does not bind is accepted" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"$unbound\" ]; then", "  if false; then")')" \
	"a client key the map does not bind was accepted"

run_case "identity-files: the keys are written into .env unquoted" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "  env_keep \"$1\" \"$1=\x27$2\x27\"", "  env_keep \"$1\" \"$1=$2\"")')" \
	"has to be quoted"

run_case "identity-files: a new file adds a second line instead of replacing" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "&& ENV_HERE=\"${3:+$2}\" env_line drop \"$1\" >\"$tmp\"", "&& cat \"$env\" >\"$tmp\"")')" \
	"did not REPLACE"

run_case "identity-files: a re-run that names no file loses the kept keys" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "[ \"$IDENTITY_KEYS_GIVEN\" = 1 ] || spec=\"$(identity_env_get \"$ID_KEYS_ENV\")\"", "[ \"$IDENTITY_KEYS_GIVEN\" = 1 ] || spec=\"\"")')" \
	"a re-run that names no file was refused"

run_case "identity-files: the same map again restarts the gateway" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "    if cmp -s \"$stage/identity.json\" \"$STACK_DIR/$ID_DIR/identity.json\"; then", "    if false; then")')" \
	"the same map given again was installed as a change"

run_case "identity-files: the map is installed writable" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "chmod 0444 \"$stage/identity.json\"", "chmod 0644 \"$stage/identity.json\"")')" \
	"the installed map is not 0444"

run_case "identity-files: the files are checked after a package is installed" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "door_resolve\nidentity_door main\nidentity_resolve\n", "door_resolve\nidentity_door main\n"); edit("install.sh", "|| die \"docker did not start.\"\n", "|| die \"docker did not start.\"\nidentity_resolve\n")')" \
	"runs after the first package install"

run_case "identity-files: the gateway reads the files after the stack starts" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "identity_check \"$IDENTITY_IMAGE\"\n", ""); edit("install.sh", "say \"verify\"\n", "identity_check \"$IDENTITY_IMAGE\"\nsay \"verify\"\n")')" \
	"runs after the stack starts"

run_case "identity-files: the installer never asks the gateway image" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "identity_check \"$IDENTITY_IMAGE\"\n", "\n")')" \
	"block is dead text"

run_case "identity-files: the check gives the image no command" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "\"$img\" /usr/local/bin/tokenfuse >/dev/null", "\"$img\" >/dev/null")')" \
	"the shape BUILD_FROM_SOURCE builds, could not check"

run_case "identity-files: a new map does not restart the gateway" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "\"${COMPOSE[@]}\" restart tokenfuse-gateway >/dev/null", "\"${COMPOSE[@]}\" ps tokenfuse-gateway >/dev/null")')" \
	"does not restart tokenfuse-gateway"

run_case "identity-files: section 8 stops asking the running gateway" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "check \"client keys: a call with no key is refused\"", "check \"client keys: configured\"")')" \
	"section 8 no longer asks"

run_case "identity-files: the end of the run stops naming the header" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "  x-fuse-key header (the secret", "  client key header (the secret")')" \
	"which headers an agent sends"

run_case "identity-files: the installer block is gone" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "# identity-files: begin\n", "# identity-files: start\n")')" \
	"measured nothing about the installer's half"

# A comment that names a required form of the setting is not the setting, and a
# reworded refusal still refuses.
run_case "identity-files: a comment that names another form of the setting is not the setting" pass \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:?set by install.sh, which mints them when no keys file is given}\n", "      # never TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:-}, which answers anyone.\n      TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:?set by install.sh, which mints them when no keys file is given}\n")')"

run_case "identity-files: a reworded refusal still refuses" pass \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "Each line is secret:key_id. Nothing was installed.", "Each line holds one secret:key_id. Nothing was installed.")')"

# invariant 30: a check reports the box, not which of a producer and its reader
# finished first. `grep -q` exits at its first match, `docker compose logs` is
# still writing, exits 255 on the closed pipe, and under pipefail a healthy box
# read FAIL (measured 2026-10-13) and a negated check read ok with the bad line
# present. Each case breaks one thing a careless edit would break.
run_case "checks-survive-a-closed-pipe: check() counts a producer's broken pipe again" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "( set +o pipefail; eval \"$2\" ) >/dev/null 2>&1; then printf \x27   ok    %s\\n\x27 \"$1\"; else", "eval \"$2\" >/dev/null 2>&1; then printf \x27   ok    %s\\n\x27 \"$1\"; else")')" \
	"reported ok although the log holds the line the install must refuse"

run_case "checks-survive-a-closed-pipe: check_log() counts a producer's broken pipe again" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "( set +o pipefail; eval \"$2\" ) >/dev/null 2>&1; then printf \x27   ok    %s\\n\x27 \"$1\"; return 0; fi", "eval \"$2\" >/dev/null 2>&1; then printf \x27   ok    %s\\n\x27 \"$1\"; return 0; fi")')" \
	"reported FAIL although its line is there"

# The over-correction: a "fix" that makes every check ok would pass a gate that
# only looked at healthy boxes.
run_case "checks-survive-a-closed-pipe: check() reports ok on anything" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "( set +o pipefail; eval \"$2\" ) >/dev/null 2>&1; then printf \x27   ok    %s\\n\x27 \"$1\"; else", "( set +o pipefail; eval \"$2\" || true ) >/dev/null 2>&1; then printf \x27   ok    %s\\n\x27 \"$1\"; else")')" \
	"reported ok although the log holds the line the install must refuse"

run_case "checks-survive-a-closed-pipe: check_log() reports ok on anything" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "( set +o pipefail; eval \"$2\" ) >/dev/null 2>&1; then printf \x27   ok    %s\\n\x27 \"$1\"; return 0; fi", "( set +o pipefail; eval \"$2\" || true ) >/dev/null 2>&1; then printf \x27   ok    %s\\n\x27 \"$1\"; return 0; fi")')" \
	"reported ok although the log holds nothing it looks for"

run_case "checks-survive-a-closed-pipe: compose_has pipes the list into grep again" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "  local out\n  out=\"$(\"${COMPOSE[@]}\" ps --services 2>/dev/null)\" || return 1\n  grep -qx -- \"$1\" <<<\"$out\"\n", "  \"${COMPOSE[@]}\" ps --services 2>/dev/null | grep -qx -- \"$1\"\n")')" \
	"compose_has console said"

run_case "checks-survive-a-closed-pipe: a service test goes back to the pipe" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "if compose_has tokenfuse-mcp-broker; then", "if \"${COMPOSE[@]}\" ps --services 2>/dev/null | grep -qx tokenfuse-mcp-broker; then")')" \
	"pipes \`compose logs\` or \`compose ps\` into an early-exit reader"

run_case "checks-survive-a-closed-pipe: a log check is added with no case" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "check \"cloud answers inside\"", "check_log \"extra log check\" \"$DC logs wardryx 2>&1 | grep -q x\"\ncheck \"cloud answers inside\"")')" \
	"has no case in this gate"

run_case "checks-survive-a-closed-pipe: a log check is renamed" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "check_log \"gateway exports agent events\"", "check_log \"gateway exports events\"")')" \
	"install.sh has no check named that any more"

run_case "checks-survive-a-closed-pipe: the check helpers have no markers to lift them by" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "# check-helpers: begin\n", "# check-helpers: start\n")')" \
	"measured nothing"

run_case "checks-survive-a-closed-pipe: compose_has has no markers to lift it by" fail \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "# compose-has: begin\n", "# compose-has: start\n")')" \
	"measured nothing"

# ---- gen-is-bounded (invariant 31): a secret is minted from a bounded read, so
# minting one ends on its own with SIGPIPE ignored, as under git's pre-push hook.
# The line install.sh had until 2026-10-14, put back.
run_case "gen-is-bounded: install.sh's gen reads /dev/urandom with no bound again" fail \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("install.sh", "v=\"$(head -c 4096 /dev/urandom | LC_ALL=C tr -dc \x27A-Za-z0-9\x27)\" || v=\"\"", "v=\"$( set +o pipefail; LC_ALL=C tr -dc \x27A-Za-z0-9\x27 </dev/urandom | head -c \"$n\" )\"")')" \
	"reads /dev/urandom with no bound"

# The copy delegation-key-reused-on-rerun.sh carried, which hung the hook.
run_case "gen-is-bounded: a gate mints with its own unbounded copy again" fail \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("scripts/delegation-key-reused-on-rerun.sh", "# pre-push hook).\n. \"$3\"\n", "# pre-push hook).\ngen() { LC_ALL=C tr -dc \x27A-Za-z0-9\x27 </dev/urandom | head -c \"${1:-40}\"; }\n")')" \
	"scripts/delegation-key-reused-on-rerun.sh:"

# Any reader taken to the end of a stream that has none, not only tr.
run_case "gen-is-bounded: the urandom read goes through cat" fail \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("install.sh", "v=\"$(head -c 4096 /dev/urandom | LC_ALL=C", "v=\"$(cat /dev/urandom | head -c 4096 | LC_ALL=C")')" \
	"reads /dev/urandom with no bound"

# A bound too small for the longest secret install.sh asks for.
run_case "gen-is-bounded: the read is too small for the longest secret" fail \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("install.sh", "v=\"$(head -c 4096 /dev/urandom |", "v=\"$(head -c 64 /dev/urandom |")')" \
	"could not generate"

run_case "gen-is-bounded: gen prints the same value every time" fail \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("install.sh", "  v=\"${v:0:$n}\"\n", "  v=\"$(printf \x27%*s\x27 \"$n\" \"\" | tr \" \" a)\"\n")')" \
	"the same value twice"

run_case "gen-is-bounded: gen leaves the alphabet" fail \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("install.sh", "LC_ALL=C tr -dc \x27A-Za-z0-9\x27)\" || v=\"\"", "LC_ALL=C tr -dc \x27A-Za-z0-9!\x27)\" || v=\"\"")')" \
	"not exactly"

run_case "gen-is-bounded: install.sh defines no gen" fail \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("install.sh", "# gen: begin\ngen() {", "# gen: begin\nmint() {")')" \
	"measured NOTHING"

run_case "gen-is-bounded: install.sh asks gen for no length" fail \
	'./scripts/gen-is-bounded.sh' \
	"$(py 's = open("install.sh").read()
assert "$(gen " in s, "no caller of gen in install.sh"
open("install.sh", "w").write(s.replace("$(gen ", "$(mint "))')" \
	"measured NOTHING"

run_case "delegation-key-reused-on-rerun: install.sh's gen has no markers to lift it by" fail \
	'./scripts/delegation-key-reused-on-rerun.sh' \
	"$(py 'edit("install.sh", "# gen: begin\n", "# gen: start\n")')" \
	"measured NOTHING"

# ---- chain-verifier (invariant 21): the account is the whole containment.
run_case "chain-verifier: the verifier gets a group_add" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "      - \"10001\"\n    command:\n      - watch-dir", "      - \"10001\"\n      - \"20010\"\n    command:\n      - watch-dir")')" \
	"group_add is"

run_case "chain-verifier: the verifier joins the bus group" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "    user: \"10002:10002\"", "    user: \"10002:10001\"")')" \
	"is the bus group"

run_case "chain-verifier: the verifier takes a plane's uid" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "    user: \"10002:10002\"", "    user: \"65532:10002\"")')" \
	"one of the bus's writer uids"

run_case "chain-verifier: its state moves onto the bus" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "      - /var/lib/agent-conform/state.json\n", "      - /var/lib/stack/events/state.json\n")')" \
	"is inside the bus directory"

run_case "chain-verifier: its stream is named for something else" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "      - /var/lib/stack/events/agent-conform.ndjson\n", "      - /var/lib/stack/events/verifier.ndjson\n")')" \
	"it must be a file named agent-conform.ndjson"

run_case "chain-verifier: init-volumes stops pre-creating its stream" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "        [ -e /vol/events/agent-conform.ndjson ] || : > /vol/events/agent-conform.ndjson\n", "")')" \
	"does not pre-create agent-conform.ndjson"

run_case "chain-verifier: its stream becomes group-writable" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "chmod 0640 /vol/events/agent-conform.ndjson", "chmod 0664 /vol/events/agent-conform.ndjson")')" \
	"writable by group or other"

run_case "chain-verifier: its stream is given to another uid" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "chown 10002:10001 /vol/events/agent-conform.ndjson", "chown 10001:10001 /vol/events/agent-conform.ndjson")')" \
	"gives agent-conform.ndjson to 10001:10001"

run_case "chain-verifier: its state volume has no owner" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "        own 10002:10002 /vol/conform; chmod 0775 /vol/conform\n", "")')" \
	"does not chown /vol/conform"

run_case "chain-verifier: another plane is told to write its stream" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "TYPRYX_EVENTS: /var/lib/stack/events/typryx.ndjson", "TYPRYX_EVENTS: /var/lib/stack/events/agent-conform.ndjson")')" \
	"names agent-conform.ndjson"

run_case "chain-verifier: its root filesystem becomes writable" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "    read_only: true\n    cap_drop:\n      - ALL\n    security_opt:\n      - no-new-privileges:true\n    volumes:\n      - events:/var/lib/stack/events\n      - conformstate", "    cap_drop:\n      - ALL\n    security_opt:\n      - no-new-privileges:true\n    volumes:\n      - events:/var/lib/stack/events\n      - conformstate")')" \
	"root filesystem is not read_only"

run_case "chain-verifier: its image is unpinned" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/agent-conform:v2.1.0@sha256:ba5227acc8609ffb57d1331b5f0a4f86db49f3ae59ee312e7aa56b1e301debbf}", "ghcr.io/taipanbox/agent-conform:latest}")')" \
	"is not pinned to a released"

run_case "chain-verifier: its loop is removed" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "      - -every\n      - 5m\n", "")')" \
	"-every is missing"

run_case "chain-verifier: no verifier service left to judge" fail \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "${AGENT_CONFORM_IMAGE:-ghcr.io/taipanbox/agent-conform:v2.1.0@sha256:ba5227acc8609ffb57d1331b5f0a4f86db49f3ae59ee312e7aa56b1e301debbf}", "${AGENT_CONFORM_IMAGE:-registry.invalid/agent-conform}")')" \
	"measured NOTHING about the chain verifier"

# The bus gate's own half: a shared volume is written through ONE FILE a service
# owns, so a file given to nobody it runs as is a volume nobody can write.
run_case "bus-has-a-writer: the verifier's stream is given to no one it runs as" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "chown 10002:10001 /vol/events/agent-conform.ndjson", "chown 10003:10003 /vol/events/agent-conform.ndjson")')" \
	"no file under it is given to 10002"

# ---- record-is-signed-by-keyryx (CLAUDE.md invariant 62) ------------------
run_case "record-is-signed-by-keyryx: the seal does not sign through keyryx" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("compose.yaml", "      TRAILRYX_SIGNER: keyryx\n", "")')" \
	"resolves TRAILRYX_SIGNER"

run_case "record-is-signed-by-keyryx: the witness reads no records" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("compose.yaml", "      KEYRYX_WITNESS_RECORDS: acme|/var/lib/stack/records\n", "")')" \
	"resolves KEYRYX_WITNESS_RECORDS"

run_case "record-is-signed-by-keyryx: the credential is readable by every user" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("install.sh", "chmod 0400 \"$key\"; }", "chmod 0444 \"$key\"; }")')" \
	"not set mode 0400"

run_case "record-is-signed-by-keyryx: the credential is written with a newline" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("install.sh", "printf '"'"'%s'"'"' \"$(gen 48)\"", "printf '"'"'%s\n'"'"' \"$(gen 48)\"")')" \
	"trailing newline"

run_case "record-is-signed-by-keyryx: the custody holds the socket, not the digest" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("install.sh", "\"key_digest\": \"__RECORD_SEAL_DIGEST__\"", "\"socket\": \"record-seal\"")')" \
	"digest is not the sha256"

run_case "record-is-signed-by-keyryx: the seal starts with no root pin" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("compose.yaml", "      TRAILRYX_KEYRYX_KID: ${TRAILRYX_KEYRYX_KID:-}\n", "")')" \
	"sets no TRAILRYX_KEYRYX_KID"

run_case "record-is-signed-by-keyryx: the seal reads the witness's whole volume" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("compose.yaml", "      # The witness'"'"'s attestations and nothing else of the witness'"'"'s, read only.\n      - keyryxattest:/run/keyryx/attestations:ro\n", "      # The witness'"'"'s attestations and nothing else of the witness'"'"'s, read only.\n      - keyryxwitness:/run/keyryx/attestations:ro\n")')" \
	"mounts the witness's own volume"

run_case "record-is-signed-by-keyryx: the witness keeps its attestations to itself" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("compose.yaml", "      - keyryxattest:/var/lib/keyryx-witness/attestations\n", "")')" \
	"does not write its attestations to keyryxattest"

run_case "record-is-signed-by-keyryx: a changed policy is never read" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("install.sh", "    \"${COMPOSE[@]}\" restart keyryx >/dev/null || return 1\n", "    :\n")')" \
	"is not restarted exactly once"

run_case "record-is-signed-by-keyryx: the policy's change is not recorded" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("install.sh", "|| KEYRYX_POLICY_CHANGED=1\n", "|| true\n")')" \
	"never records that the policy changed"

run_case "record-is-signed-by-keyryx: a kept pin skips custody's restart" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("install.sh", "    keyryx_up || die \"could not start keyryx, which holds trailryx-root for the record seal.\"\n", "")')" \
	"without keyryx_up"

run_case "record-is-signed-by-keyryx: the credential is printed when it is minted" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("install.sh", "mv -f \"$tmp\" \"$key\" || die \"could not put the record seal", "mv -f \"$tmp\" \"$key\" && cat \"$key\" || die \"could not put the record seal")')" \
	"prints the credential"

run_case "record-is-signed-by-keyryx: the seal mounts the attestations folder read-write" fail \
	'./scripts/record-is-signed-by-keyryx.sh' \
	"$(py 'edit("compose.yaml", "      # The witness'"'"'s attestations and nothing else of the witness'"'"'s, read only.\n      - keyryxattest:/run/keyryx/attestations:ro\n", "      # The witness'"'"'s attestations and nothing else of the witness'"'"'s, read only.\n      - keyryxattest:/run/keyryx/attestations\n")')" \
	"read only at /run/keyryx/attestations"

# ---- trailryx-root-is-pinned (CLAUDE.md invariant 63) --------------------
run_case "trailryx-root-is-pinned: the install never pins the root" fail \
	'./scripts/trailryx-root-is-pinned.sh' \
	"$(py 'edit("install.sh", "\ntrailryx_pin_apply\n\"${COMPOSE[@]}\" \"${UP_PROFILES[@]}\" up -d --remove-orphans", "\n\"${COMPOSE[@]}\" \"${UP_PROFILES[@]}\" up -d --remove-orphans")')" \
	"never calls trailryx_pin_apply"

run_case "trailryx-root-is-pinned: two ES384 keys are accepted" fail \
	'./scripts/trailryx-root-is-pinned.sh' \
	"$(py 'edit("install.sh", "  if [ \"$n\" != 1 ]; then", "  if [ \"$n\" -lt 1 ]; then")')" \
	"two ES384 keys was not refused"

run_case "trailryx-root-is-pinned: a re-run fetches the pin again" fail \
	'./scripts/trailryx-root-is-pinned.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"$kid\" ]; then\n    note \"record seal: keeps", "  if [ -n \"\" ]; then\n    note \"record seal: keeps")')" \
	"still fetched the key set"

run_case "trailryx-root-is-pinned: the key's body leaves the function" fail \
	'./scripts/trailryx-root-is-pinned.sh' \
	"$(py 'edit("install.sh", "  printf '"'"'%s\\n'"'"' \"$k\"", "  printf '"'"'%s\\n'"'"' \"$body\"")')" \
	"is not printed alone"

run_case "trailryx-root-is-pinned: compose stops reading the pin" fail \
	'./scripts/trailryx-root-is-pinned.sh' \
	"$(py 'edit("compose.yaml", "      TRAILRYX_KEYRYX_KID: ${TRAILRYX_KEYRYX_KID:-}\n", "")')" \
	"does not read TRAILRYX_KEYRYX_KID from .env"

# ---- door-origins-are-named (CLAUDE.md invariant 64) --------------------
run_case "door-origins-are-named: the gateway names the broker's origin" fail \
	'./scripts/door-origins-are-named.sh' \
	"$(py 'edit("install.sh", "identity_env_set TOKENFUSE_DELEGATION_ORIGINS \"http://tokenfuse-gateway:4100,http://$GATEWAY_PROBE:4100\"", "identity_env_set TOKENFUSE_DELEGATION_ORIGINS \"http://tokenfuse-gateway:4100,http://tokenfuse-mcp-broker:4200\"")')" \
	"does not write the gateway's own two origins"

run_case "door-origins-are-named: the broker's list follows GATEWAY_BIND" fail \
	'./scripts/door-origins-are-named.sh' \
	"$(py 'edit("install.sh", "http://tokenfuse-mcp-broker:4200,http://$GATEWAY_PROBE:4200\"\n", "http://tokenfuse-mcp-broker:4200,http://$GATEWAY_BIND:4200\"\n")')" \
	"does not write the broker's own two origins"

run_case "door-origins-are-named: wardryx misses the broker's bind" fail \
	'./scripts/door-origins-are-named.sh' \
	"$(py 'edit("install.sh", ",http://$GATEWAY_PROBE:4100,http://$GATEWAY_PROBE:4200\"", ",http://$GATEWAY_PROBE:4100\"")')" \
	"not exactly the union"

run_case "door-origins-are-named: the gateway's origins do not reach it" fail \
	'./scripts/door-origins-are-named.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DELEGATION_ORIGINS: ${TOKENFUSE_DELEGATION_ORIGINS:-}\n", "")')" \
	"tokenfuse-gateway resolves TOKENFUSE_DELEGATION_ORIGINS"

run_case "door-origins-are-named: the broker's proof door loses its list" fail \
	'./scripts/door-origins-are-named.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_PROOF_ORIGINS: ${MCP_BROKER_DELEGATION_ORIGINS:-}\n", "")')" \
	"tokenfuse-mcp-broker resolves TOKENFUSE_MCP_PROOF_ORIGINS"

run_case "door-origins-are-named: compose bakes in a default address" fail \
	'./scripts/door-origins-are-named.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DELEGATION_ORIGINS: ${TOKENFUSE_DELEGATION_ORIGINS:-}\n", "      TOKENFUSE_DELEGATION_ORIGINS: ${TOKENFUSE_DELEGATION_ORIGINS:-http://127.0.0.1:4100}\n")')" \
	"baked into compose.yaml"

run_case "door-origins-are-named: agent tokens off leaves the lists" fail \
	'./scripts/door-origins-are-named.sh' \
	"$(py 'edit("install.sh", " MCP_BROKER_DELEGATION_ORIGINS TOKENFUSE_DELEGATION_ORIGINS \\\n", " \\\n")')" \
	"WITH_AGENT_TOKENS=0 leaves"


# ---- drills-reach-the-broker (CLAUDE.md invariant 74) ---------------------
DRB='./scripts/drills-reach-the-broker.sh'
run_case "drills-broker: the drill leaves the manual profile" fail \
	"$DRB" \
	"$(py 'edit("compose.yaml", "    profiles: [\"manual\"]\n    environment:\n      MOCKRYX_MCP_BROKER:", "    environment:\n      MOCKRYX_MCP_BROKER:")')" \
	"not behind the manual profile"

run_case "drills-broker: the drill is handed the gateway's client key" fail \
	"$DRB" \
	"$(py 'edit("compose.yaml", "      MOCKRYX_MCP_BROKER_KEY_FILE: /run/drills/broker.key\n", "      MOCKRYX_MCP_BROKER_KEY_FILE: /run/drills/broker.key\n      MOCKRYX_CLIENT_KEY: ${GATEWAY_DRILLS_KEY:-}\n")')" \
	"the gateway's client key"

run_case "drills-broker: the drill runs the gateway drills too" fail \
	"$DRB" \
	"$(py 'edit("compose.yaml", "\"http://tokenfuse-gateway:4100\", \"/scenarios/mcp\"]", "\"http://tokenfuse-gateway:4100\", \"/scenarios\"]")')" \
	"does not run the broker drills"

run_case "drills-broker: the drill pins a mockryx that sends the broker no key" fail \
	"$DRB" \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/mockryx:v0.6.0@", "ghcr.io/taipanbox/mockryx:v0.4.0@")')" \
	"older than v0.5.0"

run_case "drills-broker: a newer mockryx pin still passes" pass \
	"$DRB" \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/mockryx:v0.6.0@", "ghcr.io/taipanbox/mockryx:v0.7.0@")')"

run_case "drills-broker: the drill's image is pulled unchecked" fail \
	"$DRB" \
	"$(py 'edit("install.sh", "    image_verify \"$drill_img\"\n", "")')" \
	"before it pulls the image"

run_case "drills-broker: the key is not on the broker's list" fail \
	"$DRB" \
	"$(py 'edit_all("install.sh", "  for id in stack-single \"$DRILLS_BROKER_ID\" ", "  for id in stack-single ")')" \
	"does not name the drills' key on the broker's list"

run_case "drills-broker: a re-run mints the key again" fail \
	"$DRB" \
	"$(py 'edit("install.sh", "      *\":$DRILLS_BROKER_ID\") n=$((n + 1)); secret=\"${item%\":$DRILLS_BROKER_ID\"}\" ;;\n", "")')" \
	"a second run rewrote .env"

run_case "drills-broker: the key file is left readable" fail \
	"$DRB" \
	"$(py 'edit("install.sh", "{ chown \"$DRILLS_BROKER_UID:10001\" \"$f\" && chmod 0400 \"$f\"; }", "{ chown \"$DRILLS_BROKER_UID:10001\" \"$f\" && chmod 0644 \"$f\"; }")')" \
	"is not mode 0400"

run_case "drills-broker: the secret is printed" fail \
	"$DRB" \
	"$(py 'edit("install.sh", "  secret=\"\"\n  note \"fire drills:", "  note \"key $secret\"\n  secret=\"\"\n  note \"fire drills:")')" \
	"printed the drills' secret"

run_case "drills-broker: a secret the gateway holds is accepted" fail \
	"$DRB" \
	"$(py 'edit("install.sh", "  case \"$gwkeys\" in\n", "  case \",nothing,\" in\n")')" \
	"a secret the gateway holds was not refused"

run_case "drills-broker: this box's tool-hold drill is not mounted" fail \
	"$DRB" \
	"$(py 'edit("compose.yaml", "      - ./drill-scenarios/mcp-ungranted-tool-held.yaml:/scenarios/mcp/mcp-ungranted-tool-held.yaml:ro\n", "")')" \
	"does not mount this box's tool-hold drill over the image's"

run_case "drills-broker: this box's drill asks for a result again" fail \
	"$DRB" \
	"$(py 'edit("drill-scenarios/mcp-ungranted-tool-held.yaml", "      error_code: -32008\n      error_contains: not scoped to agent\n", "      result: true\n")')" \
	"does not expect the vault's refusal"

run_case "drills-broker: this box's drill takes mockryx's own name" fail \
	"$DRB" \
	"$(py 'edit("drill-scenarios/mcp-ungranted-tool-held.yaml", "name: mcp-ungranted-tool-held-on-this-box\n", "name: mcp-ungranted-tool-held\n")')" \
	"carries mockryx's own scenario name"

run_case "drills-broker: the first call of this box's drill is not read as the hold" fail \
	"$DRB" \
	"$(py 'edit("drill-scenarios/mcp-ungranted-tool-held.yaml", "      error_contains: when_no_grant\n", "      error_contains: requires approval\n")')" \
	"does not read when_no_grant"

run_case "drills-broker: the broker's scopes admit search_notes" fail \
	"$DRB" \
	"$(py 'edit("compose.yaml", "${TOKENFUSE_MCP_SECRET_SCOPES:-typryx_key=tools:ask|ask_freeform|list_questions}", "${TOKENFUSE_MCP_SECRET_SCOPES:-typryx_key=tools:ask|ask_freeform|list_questions|search_notes}")')" \
	"admit search_notes"

run_case "drills-broker: a piped install does not fetch this box's drill" fail \
	"$DRB" \
	"$(py 'open(".gitattributes", "a").write("drill-scenarios export-ignore\n")')" \
	"a piped install does not fetch"

run_case "drills-broker: a bare .env line comes back quoted" fail \
	"$DRB" \
	"$(py 'edit("install.sh", "*[!A-Za-z0-9._:,-]*) identity_env_set TOKENFUSE_MCP_KEYS", "*) identity_env_set TOKENFUSE_MCP_KEYS")')" \
	"rewritten in another form"

run_case "drills-broker: the drill service is gone" fail \
	"$DRB" \
	"$(py 'edit("compose.yaml", "  mockryx-drill:\n    <<: *baseline\n", "  mockryx-drills:\n    <<: *baseline\n")')" \
	"so the drills' wiring measured nothing"

run_case "drills-broker: the key block is gone" fail \
	"$DRB" \
	"$(py 'edit("install.sh", "# drills-broker-key: begin\n", "")')" \
	"so the key measured nothing"


# ---- approver-key-is-wired (CLAUDE.md invariant 61) -----------------------
run_case "approver-key-is-wired: the approver key is not PKCS#8" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out \"$tmp\"", "openssl ecparam -name prime256v1 -genkey -noout -out \"$tmp\"")')" \
	"not PKCS#8"

run_case "approver-key-is-wired: the approver key is left world-readable" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "chmod 0600 \"$key\"; } || die", "chmod 0644 \"$key\"; } || die")')" \
	"is mode 644, not 600"

run_case "approver-key-is-wired: a re-run replaces the approver key" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  if [ -s \"$key\" ]; then", "  if false; then")')" \
	"replaced the approver key"

run_case "approver-key-is-wired: the key set is switched on without a console that can print it" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "2>/dev/null)\" \\\n     && grep -q '"'"'\"keys\"'"'"' <<<\"$json\"; then", "2>/dev/null; true)\" \\\n     ; then")')" \
	"turned the approver check on"

run_case "approver-key-is-wired: a pinned console that cannot print turns the check off quietly" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  [ -n \"$(typed_env_get CONSOLE_IMAGE)\" ] || [ -n \"${CONSOLE_IMAGE:-}\" ] \\\n    || die \"the pinned console image did not print", "  true || die \"the pinned console image did not print")')" \
	"let the install go on with the approver check off"

run_case "approver-key-is-wired: an older console keeps the key set" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  typed_forget_env WARDRYX_APPROVER_JWKS\n", "")')" \
	"keeps WARDRYX_APPROVER_JWKS"

run_case "approver-key-is-wired: the bare-key switch is set" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("compose.yaml", "      WARDRYX_APPROVER_JWKS: ${WARDRYX_APPROVER_JWKS:-}\n", "      WARDRYX_APPROVER_JWKS: ${WARDRYX_APPROVER_JWKS:-}\n      WARDRYX_ALLOW_KEY_APPROVALS: \"1\"\n")')" \
	"WARDRYX_ALLOW_KEY_APPROVALS"

run_case "approver-key-is-wired: wardryx is pinned back to 2.3.0" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit_all("compose.yaml", "wardryx:v2.11.0@sha256:5d15ceb8", "wardryx:v2.3.0@sha256:f9b86a82")')" \
	"older than v2.4.0"

run_case "approver-key-is-wired: the console loses its key mount" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("compose.yaml", "      - ./approver:/run/approver:ro\n", "")')" \
	"does not mount ./approver"

run_case "approver-key-is-wired: the private key reaches wardryx" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("compose.yaml", "      - ./approver-public:/etc/wardryx/approver:ro\n", "      - ./approver-public:/etc/wardryx/approver:ro\n      - ./approver:/run/approver:ro\n")')" \
	"private approver key reaches wardryx"

# The approver directory and the console's user (2026-11-12: the console could not reach its key, and
# refused every grant at start, when the directory was left to the umask).
run_case "approver-key-is-wired: the approver directory is left to the umask" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "{ chown 0:10001 \"$STACK_DIR/approver\" && chmod 0710 \"$STACK_DIR/approver\"; }", "true")')" \
	"cannot pass through it"

run_case "approver-key-is-wired: the approver directory is listable by others" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "chmod 0710 \"$STACK_DIR/approver\"", "chmod 0755 \"$STACK_DIR/approver\"")')" \
	"others can enter or list it"

run_case "approver-key-is-wired: the approver directory is not given the console's group" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "chown 0:10001 \"$STACK_DIR/approver\"", "chown 0:0 \"$STACK_DIR/approver\"")')" \
	"not root with the console's group"

run_case "approver-key-is-wired: the console's user is no longer pinned" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("compose.yaml", "(invariants 41 and 61).\n    user: \"10001:10001\"\n", "(invariants 41 and 61).\n")')" \
	"is not pinned"

run_case "approver-key-is-wired: the console runs as a uid the key is not given to" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("compose.yaml", "(invariants 41 and 61).\n    user: \"10001:10001\"\n", "(invariants 41 and 61).\n    user: \"20030:20030\"\n")')" \
	"not the console's user (20030:20030)"

run_case "approver-key-is-wired: a reworded comment on the approver directory is not a fault" pass \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "and nobody else may enter or list", "and no one else may enter or list")')"

# ---- preview-key-is-wired (CLAUDE.md invariant 78) -----------------------
run_case "preview-key-is-wired: the preview key is left readable by its group" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "chmod 0400 \"$key\"; } || die \"could not give the preview key", "chmod 0440 \"$key\"; } || die \"could not give the preview key")')" \
	"is mode 440, not 400"

run_case "preview-key-is-wired: a re-run makes a new preview key" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  if [ -s \"$key\" ] && [ -s \"$pub\" ]; then", "  if false; then")')" \
	"a re-run"

run_case "preview-key-is-wired: a half pair is repaired instead of refused" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  elif [ -e \"$key\" ] || [ -e \"$pub\" ]; then", "  elif false; then")')" \
	"half pair"

run_case "preview-key-is-wired: a pinned console that cannot make the key turns the preview off quietly" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  [ -n \"$(typed_env_get CONSOLE_IMAGE)\" ] || [ -n \"${CONSOLE_IMAGE:-}\" ] \\\n          || die \"the pinned console image did not make", "  true || die \"the pinned console image did not make")')" \
	"let the install go on with the preview off"

run_case "preview-key-is-wired: an older console keeps the recipient" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  typed_forget_env WARDRYX_PREVIEW_RECIPIENT\n", "")')" \
	"keeps WARDRYX_PREVIEW_RECIPIENT"

run_case "preview-key-is-wired: a kept pair is taken as previews on whatever console runs" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "    if [ -n \"$(typed_env_get CONSOLE_IMAGE)\" ] || [ -n \"${CONSOLE_IMAGE:-}\" ]; then", "    if false; then")')" \
	"without asking the console that runs"

run_case "preview-key-is-wired: a console that cannot show arguments leaves held calls nobody can grant" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  if tool_hold_strands; then", "  if false; then")')" \
	"held calls are left that nobody can grant"

run_case "preview-key-is-wired: the recipient is not handed to wardryx" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  typed_set_env WARDRYX_PREVIEW_RECIPIENT \"$recipient\"\n", "")')" \
	"is not set to the recipient"

run_case "preview-key-is-wired: the private key is printed" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "        note \"preview key minted at $key (X-Wing, never printed)\"", "        note \"preview key minted at $key: $(cat \"$key\")\"")')" \
	"printed the private preview key"

run_case "preview-key-is-wired: the mint directory is left behind" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "        rm -rf \"$tmp\"\n        if [ \"$(wc -l", "        if [ \"$(wc -l")')" \
	"mint directory was left behind"

run_case "preview-key-is-wired: the preview directory is listable by others" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "chmod 0710 \"$dir\"", "chmod 0755 \"$dir\"")')" \
	"others can enter or list it"

run_case "preview-key-is-wired: the preview directory is not given the console's group" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "chown 0:10001 \"$dir\"", "chown 0:0 \"$dir\"")')" \
	"not root with the console's group"

run_case "preview-key-is-wired: wardryx is pinned back to 2.6.2" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit_all("compose.yaml", "wardryx:v2.11.0@sha256:5d15ceb8", "wardryx:v2.6.2@sha256:f9b86a82")')" \
	"older than v2.7.0"

run_case "preview-key-is-wired: the console loses its preview key mount" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("compose.yaml", "      - ./preview:/run/preview:ro\n", "")')" \
	"does not mount ./preview"

run_case "preview-key-is-wired: the private preview key reaches wardryx" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("compose.yaml", "      - ./approver-public:/etc/wardryx/approver:ro\n", "      - ./approver-public:/etc/wardryx/approver:ro\n      - ./preview:/run/preview:ro\n")')" \
	"reaches another service"

run_case "preview-key-is-wired: wardryx gets a recipient by default" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("compose.yaml", "      WARDRYX_PREVIEW_RECIPIENT: ${WARDRYX_PREVIEW_RECIPIENT:-}\n", "      WARDRYX_PREVIEW_RECIPIENT: ${WARDRYX_PREVIEW_RECIPIENT:-hpke:647a:x}\n")')" \
	"not an empty default"

run_case "preview-key-is-wired: the key is made after the stack is up" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "\npreview_key_apply\nif [ ! -f policy.yaml ]; then\n", "\nif [ ! -f policy.yaml ]; then\n") or edit("install.sh", "\"${COMPOSE[@]}\" \"${UP_PROFILES[@]}\" up -d --remove-orphans\n", "\"${COMPOSE[@]}\" \"${UP_PROFILES[@]}\" up -d --remove-orphans\npreview_key_apply\n")')" \
	"before the up that starts the stack"

run_case "preview-key-is-wired: a recipient outside base64url is accepted" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "    [[ \"$recipient\" =~ ^hpke:647a:[A-Za-z0-9_-]+$ ]] || recipient=\"\"\n", "")')" \
	"outside base64url was accepted"

run_case "preview-key-is-wired: a link the container left is followed" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "        if [ ! -f \"$tmp/preview.key\" ] || [ -L \"$tmp/preview.key\" ] \\\n", "        if [ ! -e \"$tmp/preview.key\" ] \\\n")')" \
	"link left in place of the key"

run_case "preview-key-is-wired: a reworded comment on the preview key is not a fault" pass \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "A pair is never rewritten: a preview", "A pair is never replaced: a preview")')"

# ---- costcrew-runner-spends-through-the-gateway (CLAUDE.md invariant 60) -----
run_case "costcrew-runner-spends-through-the-gateway: the runner starts with the add-on's profile" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "profiles: [\"crew\"]", "profiles: [\"finops\", \"crew\"]")')" \
	"--profile finops renders the runner"

run_case "costcrew-runner-spends-through-the-gateway: the runner joins the edge network" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "    networks:\n      - agents\n    user: \"10003:10003\"\n    restart: \"no\"", "    networks:\n      - agents\n      - edge\n    user: \"10003:10003\"\n    restart: \"no\"")')" \
	"the runner is on"

run_case "costcrew-runner-spends-through-the-gateway: the runner holds a provider key" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      ANTHROPIC_API_KEY: ${GATEWAY_COSTCREW_KEY:-}\n", "      OPENROUTER_API_KEY: ${GATEWAY_COSTCREW_KEY:-}\n      ANTHROPIC_API_KEY: ${GATEWAY_COSTCREW_KEY:-}\n")')" \
	"a credential it must not hold"

run_case "costcrew-runner-spends-through-the-gateway: the runner loses its gateway" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      - -gateway\n      - http://tokenfuse-gateway:4100\n", "")')" \
	"would leave the box"

run_case "costcrew-runner-spends-through-the-gateway: the default ceiling spends" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "${COSTCREW_CEILING:-0}", "${COSTCREW_CEILING:-25}")')" \
	"must spend nothing"

run_case "costcrew-runner-spends-through-the-gateway: the runner only prices the work" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      - /var/lib/costcrew\n      - -live\n", "      - /var/lib/costcrew\n")')" \
	"does not pass -live"

run_case "costcrew-runner-spends-through-the-gateway: the door refuses the crew's key" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "named=\"felyx broker costcrew\"", "named=\"felyx broker\"")')" \
	"does not name costcrew on the static list"

run_case "costcrew-runner-spends-through-the-gateway: the runner writes the console's stream" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      - http://tokenfuse-gateway:4100\n      # No -stack-events", "      - http://tokenfuse-gateway:4100\n      - -stack-events\n      - /var/lib/stack/events/costcrew.ndjson\n      # No -stack-events")')" \
	"writes an events stream"

run_case "costcrew-runner-spends-through-the-gateway: the crew's key is minted on a zero ceiling" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "case \"${COSTCREW_CEILING_SET:-0}\" in *[1-9]*) costcrew_on=1 ;; esac", "costcrew_on=1")')" \
	"only when the ceiling is above 0"

run_case "costcrew-runner-spends-through-the-gateway: the crew's key is kept on a zero ceiling" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "mint_env_forget GATEWAY_COSTCREW_KEY", ":")')" \
	"drop GATEWAY_COSTCREW_KEY on a zero ceiling"

run_case "costcrew-runner-spends-through-the-gateway: the ceiling test accepts zero" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "*[1-9]*) costcrew_on=1", "*[0-9]*) costcrew_on=1")')" \
	"only when the ceiling is above 0"

run_case "costcrew-runner-spends-through-the-gateway: the ceiling accepts a sign" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "costcrew_ceiling_valid() { # VALUE", "costcrew_ceiling_valid() { return 0; # VALUE")')" \
	"is accepted"

run_case "costcrew-runner-spends-through-the-gateway: the crew's key is not minted" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "  mint_env_secret GATEWAY_COSTCREW_KEY\n", "")')" \
	"does not mint GATEWAY_COSTCREW_KEY"

run_case "costcrew-runner-spends-through-the-gateway: the crew's key is bound to every agent" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "mint_key_entry costcrew costcrew \"agent://$MINT_DOMAIN/costcrew/*\"", "mint_key_entry costcrew costcrew \"agent://$MINT_DOMAIN/*\"")')" \
	"does not bind the crew"

run_case "costcrew-runner-spends-through-the-gateway: the console is given a gateway" fail \
	'./scripts/costcrew-runner-spends-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      - -insecure-http\n", "      - -gateway\n      - http://tokenfuse-gateway:4100\n      - -insecure-http\n")')" \
	"the console carries -gateway"

# ---- console-password-is-not-printed (CLAUDE.md invariant 59) ----------------
run_case "console-password-is-not-printed: the password file is made without umask 077" fail \
	'./scripts/console-password-is-not-printed.sh' \
	"$(py 'edit("install.sh", "( umask 077; { gen 28", "( umask 022; { gen 28")')" \
	"does not make its file under umask 077"

run_case "console-password-is-not-printed: the password file is not set 0600" fail \
	'./scripts/console-password-is-not-printed.sh' \
	"$(py 'edit("install.sh", "{ chmod 0600 \"$tmp\"", "{ chmod 0644 \"$tmp\"")')" \
	"does not set its file 0600"

run_case "console-password-is-not-printed: the closing report names the value again" fail \
	'./scripts/console-password-is-not-printed.sh' \
	"$(py 'edit("install.sh", "      user      $CONSOLE_USER\n      file      $CONSOLE_SIGNIN_FILE", "      user      $CONSOLE_USER\n      password  $CONSOLE_PASSWORD\n      file      $CONSOLE_SIGNIN_FILE")')" \
	"still names CONSOLE_PASSWORD"

run_case "console-password-is-not-printed: set-password takes the password on an argument list" fail \
	'./scripts/console-password-is-not-printed.sh' \
	"$(py 'edit("install.sh", "set-password --username \"$CONSOLE_USER\" <\"$STACK_DIR/console-password\" >", "set-password --username \"$CONSOLE_USER\" \"$(cat \"$STACK_DIR/console-password\")\" >")')" \
	"passes a command substitution"

run_case "console-password-is-not-printed: the helper prints the password it writes" fail \
	'./scripts/console-password-is-not-printed.sh' \
	"$(py 'edit("install.sh", "{ chmod 0600 \"$tmp\" && mv -f \"$tmp\" \"$1\"; }", "{ chmod 0600 \"$tmp\" && mv -f \"$tmp\" \"$1\" && cat \"$1\"; }")')" \
	"printed the password on its own output"

# ---- typed-risk-signal (invariant 22).
run_case "typed-risk-signal: the signal is on when nobody asked" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "  TYPED_RISK=\"${TYPED_RISK_SIGNAL:-}\"", "  TYPED_RISK=\"${TYPED_RISK_SIGNAL:-1}\"")')" \
	"without the flag was refused"

run_case "typed-risk-signal: the flag is accepted with typed answers off" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "  if [ \"$TYPED_RISK\" = 1 ] && [ \"$mode\" = off ]; then", "  if false; then")')" \
	"it was accepted, and it must refuse"

run_case "typed-risk-signal: a value that is not a switch is believed" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "    *) die \"TYPED_RISK_SIGNAL must be 1 (signal on) or 0 (signal off). Nothing was installed.\" ;;", "    *) ;;")')" \
	"TYPED_RISK_SIGNAL=yes"

run_case "typed-risk-signal: TYPED_RISK_SIGNAL=0 does not turn it off" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "    0) typed_forget_env \"${TYPED_RISK_OWNED[@]}\" ;;", "    0) : ;;")')" \
	"did not remove the three lines"

run_case "typed-risk-signal: switching mode drops the signal" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "TYPRYX_OPENAI_KEY_FILE TYPRYX_TIMEOUT_MS)", "TYPRYX_OPENAI_KEY_FILE TYPRYX_TIMEOUT_MS TYPED_RISK_SIGNAL TYPED_RISK_WARDRYX_MODE TYPED_RISK_WARDRYX_URL)")')" \
	"switching mode lost the signal"

run_case "typed-risk-signal: the broker is pointed past the proxy" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "typed_set_env TYPED_RISK_WARDRYX_URL http://typryx-wardryx-proxy:4330", "typed_set_env TYPED_RISK_WARDRYX_URL http://wardryx:8090")')" \
	"does not point at the proxy"

run_case "typed-risk-signal: the proxy joins the default network" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "    networks:\n      - risk-signal\n    read_only: true", "    networks:\n      - default\n      - risk-signal\n    read_only: true")')" \
	"it must be on risk-signal and nowhere else"

run_case "typed-risk-signal: the proxy publishes a port" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "    command: [\"wardryx-proxy\"]\n", "    command: [\"wardryx-proxy\"]\n    ports:\n      - \"4330:4330\"\n")')" \
	"publishes a port"

run_case "typed-risk-signal: the proxy is given a key" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "      TYPRYX_ALLOW_OPEN_BIND: \"1\"\n", "      TYPRYX_ALLOW_OPEN_BIND: \"1\"\n      TYPRYX_KEYS: ${TYPRYX_KEYS:-}\n")')" \
	"has TYPRYX_KEYS"

run_case "typed-risk-signal: the LLM gateway is pointed at the proxy" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_WARDRYX_URL: http://wardryx:8090\n", "      TOKENFUSE_WARDRYX_URL: http://typryx-wardryx-proxy:4330\n")')" \
	"no longer asks wardryx directly"

run_case "typed-risk-signal: another service is pointed at the proxy" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "      WARDRYX_URL: http://wardryx:8090\n", "      WARDRYX_URL: http://typryx-wardryx-proxy:4330\n")')" \
	"names the proxy"

run_case "typed-risk-signal: a fourth service joins the proxy's network" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "      - edge\n      - core\n", "      - edge\n      - core\n      - risk-signal\n")')" \
	"the risk-signal network has members"

# No brace in the inserted text: macOS bash 3.2 expands `{name: a, values: [b]}`
# inside "$(py '...')" into several words and shifts the arguments.
run_case "typed-risk-signal: a hold_if_signal policy is seeded" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "  deny_tool:\n    - shell_exec\nEOF", "  deny_tool:\n    - shell_exec\n- name: x\n  target: agent://*\n  hold_if_signal:\n    name: a\n    values: [b]\n    min_probability: 0.5\nEOF")')" \
	"seeds a hold_if_signal policy"

run_case "typed-risk-signal: the seeded hold is written with the flag off" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "  if [ \"$TYPED_RISK_ON\" = 1 ]; then\n    if [ -s", "  if true; then\n    if [ -s")')" \
	"a rule was seeded without the flag"

run_case "typed-risk-signal: the managed hold survives the flag going off" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "awk \x27/^# typed-risk-hold: begin/ { skip = 1; next }", "awk \x27/^# typed-risk-hold: begin/ { skip = 0; next }")')" \
	"left the managed rule"

run_case "typed-risk-signal: the seeded hold holds a class that carries no risk" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "    '"'"'    values: [destructive, external_send, financial]'"'"' \\", "    '"'"'    values: [read_only, destructive, external_send, financial]'"'"' \\")')" \
	"must hold on destructive, external_send and financial"

run_case "typed-risk-signal: the seeded hold drops a high-risk class" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "values: [destructive, external_send, financial]", "values: [destructive, external_send]")')" \
	"must hold on destructive, external_send and financial"

run_case "typed-risk-signal: the seeded hold's threshold is lowered" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "min_probability: 0.8", "min_probability: 0.5")')" \
	"min_probability is not 0.8"

run_case "typed-risk-signal: the seeded hold narrows its target" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "target: \"*\"\x27 \\\n    \x27  hold_if_signal", "target: \"agent://*\"\x27 \\\n    \x27  hold_if_signal")')" \
	"does not target every agent"

run_case "typed-risk-signal: the hardened example passes an id with no scheme" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("examples/policy-hardened.yaml", "  target: \"*\"", "  target: agent://*")')" \
	"does not deny for every agent"

run_case "typed-risk-signal: the seeded hold does not hold on absence" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "when_absent: hold", "when_absent: allow")')" \
	"does not hold when the signal is absent"

run_case "typed-risk-signal: the policy block is gone" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "# typed-risk-policy: begin", "# typed-risk-policy: began")')" \
	"typed-risk-policy: begin"

run_case "typed-risk-signal: the README loses its example policy" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 's = open("docs/typed-answers.md").read()
assert "hold_if_signal" in s
open("docs/typed-answers.md", "w").write(s.replace("hold_if_signal", "hold_if_a_signal"))')" \
	"shows no hold_if_signal example"

run_case "typed-risk-signal: the README drops when_absent from its example" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 's = open("docs/typed-answers.md").read()
assert "when_absent: hold" in s
open("docs/typed-answers.md", "w").write(s.replace("when_absent: hold", "when_absent_gone: hold"))')" \
	"shows no when_absent: hold"

run_case "typed-risk-signal: typryx is pinned before the proxy existed" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/typryx:v0.7.2@sha256:fff4a5e71df601422797615179747e08c486db74aa3039c9d34821429b0b8f0f}", "ghcr.io/taipanbox/typryx:v0.3.0}")')" \
	"the proxy (wardryx-proxy) does not exist before it"

run_case "typed-risk-signal: wardryx is pinned before it read signals" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/wardryx:v2.11.0@sha256:5d15ceb8013e400eaffd20178295d70747fac4d6cee19c0af0dc63cafc9a79c5}", "ghcr.io/taipanbox/wardryx:v1.1.3}")')" \
	"hold_if_signal and signals on /v1/decide do not exist before it"

run_case "typed-risk-signal: wardryx is pinned before when_absent" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/wardryx:v2.11.0@sha256:5d15ceb8013e400eaffd20178295d70747fac4d6cee19c0af0dc63cafc9a79c5}", "ghcr.io/taipanbox/wardryx:v1.3.2}")')" \
	"needs v1.4.0 or later"

run_case "typed-risk-signal: tokenfuse is pinned before it sent the tool call" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/tokenfuse:v1.43.1@sha256:aa33ff7c7392bd198f982575875732ceacdf0faef765b68d47e5c72c5135bb95}", "ghcr.io/taipanbox/tokenfuse:v1.4.1}")')" \
	"the broker sends no tool_call to the policy plane before it"

run_case "typed-risk-signal: install.sh starts the proxy profile unconditionally" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "if [ \"$TYPED_PLANE\" != off ] && [ \"$TYPED_RISK_ON\" = 1 ]; then UP_PROFILES+=(--profile typed-risk-signal); fi", "UP_PROFILES+=(--profile typed-risk-signal)")')" \
	"not decided by both TYPED_PLANE and TYPED_RISK_ON"

run_case "typed-risk-signal: the broker's decide deadline is shorter than the proxy's ask" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_WARDRYX_TIMEOUT_MS: \"7000\"", "TOKENFUSE_MCP_WARDRYX_TIMEOUT_MS: \"250\"")')" \
	"decide deadline is shorter"

run_case "typed-risk-signal: the broker fails open" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_WARDRYX_FAILMODE: closed\n      # A decide that carries", "      TOKENFUSE_WARDRYX_FAILMODE: open\n      # A decide that carries")')" \
	"the broker fails open"

run_case "typed-risk-signal: no proxy service left to judge" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "  typryx-wardryx-proxy:\n    <<: [*restart, *baseline]", "  typryx-wardryx-prox:\n    <<: [*restart, *baseline]")')" \
	"so this measured nothing"

run_case "typed-risk-signal: a plain re-run of the stub turns the signal off" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "        typed_set_env TYPED_MODE stub", "        :")')" \
	"a re-run with nothing set changed the box or turned the signal off"

run_case "typed-risk-signal: the typed-mode block never reads the flag" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 's = open("install.sh").read()
b0, b1 = s.index("# typed-mode: begin\n"), s.index("# typed-mode: end\n")
blk = s[b0:b1]
assert "TYPED_RISK_SIGNAL" in blk
open("install.sh", "w").write(s[:b0] + blk.replace("TYPED_RISK_SIGNAL", "TYPED_RISK_FLAG") + s[b1:])')" \
	"never reads TYPED_RISK_SIGNAL"

# ---- bus-names (invariant 23).
run_case "bus-names: a writer's file is renamed to nothing anyone reads" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_EVENTS_PATH: /var/lib/stack/events/tokenfuse-mcp.ndjson", "TOKENFUSE_EVENTS_PATH: /var/lib/stack/events/mcp-events.ndjson")')" \
	"is not a stream name heraldyx 0.3.0 or idryx 1.1.0 know"

run_case "bus-names: wardryx writes a file named for another plane" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "      - /var/lib/stack/events/wardryx.ndjson\n", "      - /var/lib/stack/events/typryx.ndjson\n")')" \
	"claiming source \`wardryx\`, and that file may carry only ['typryx']"

run_case "bus-names: idryx loads a file for a source it does not carry" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "      - tokenfuse:/var/lib/stack/events/tokenfuse.ndjson", "      - wardryx:/var/lib/stack/events/tokenfuse.ndjson")')" \
	"loads wardryx:/var/lib/stack/events/tokenfuse.ndjson"

run_case "bus-names: init-volumes pre-creates a stream nobody accepts" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "        [ -e /vol/events/tokenfuse.ndjson ] || : > /vol/events/tokenfuse.ndjson\n", "        [ -e /vol/events/events.ndjson ] || : > /vol/events/events.ndjson\n        [ -e /vol/events/tokenfuse.ndjson ] || : > /vol/events/tokenfuse.ndjson\n")')" \
	"pre-creates events.ndjson on the bus"

run_case "bus-names: the heraldyx pin goes back before the risk levels" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/heraldyx:v0.11.0@", "ghcr.io/taipanbox/heraldyx:v0.10.1@")')" \
	"idryx-risk.ndjson is on this bus and compose.yaml pins heraldyx v0.10.1"

run_case "bus-names: a declaration widens the rule" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "      HERALDYX_STATE: /var/lib/stack/heraldyx/state.json\n", "      HERALDYX_STATE: /var/lib/stack/heraldyx/state.json\n      HERALDYX_STREAMS: events=tokenfuse|wardryx\n")')" \
	"sets HERALDYX_STREAMS"

run_case "bus-names: nothing loads a stream any more" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 's = open("compose.yaml").read()
assert "tokenfuse:/var/lib/stack/events/" in s
open("compose.yaml", "w").write(s.replace("tokenfuse:/var/lib/stack/events/", "/var/lib/stack/events/"))')" \
	"measured NOTHING about idryx"

# ---- features-are-bound: the binding is held both ways.
run_case "features-are-bound: a binding names a case that was renamed" fail \
	'./scripts/features-are-bound.sh' \
	"$(py 'edit("features/the-declassify-key-is-minted.feature", "declassify-is-keyed: install.sh stops minting the key\"", "declassify-is-keyed: install.sh stopped minting the key\"")')" \
	"has no such run_case"

run_case "features-are-bound: a scenario has no binding" fail \
	'./scripts/features-are-bound.sh' \
	"$(py 'open("features/the-declassify-key-is-minted.feature", "a").write("\n  Scenario: a promise with no test\n    Given a gate\n    When nothing runs it\n    Then nothing fails\n")')" \
	"is bound to no test"

run_case "features-are-bound: the feature files are gone" fail \
	'./scripts/features-are-bound.sh' \
	"$(py 'import os
os.rename("features", "feature-files")')" \
	"there is no features/*.feature"

echo
# ---- the OpenAI door (invariant 32): opt-in, a gateway like the first in every
# hardened setting, on keys and a map of its own, on the operator's bind. Several
# cases run the gateway and console images, so each takes a few seconds. A
# single quote inside a mutation is written \x27.
run_case "openai-door: the door loses its profile" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("    profiles: [\"openai-door\"]\n", "")')" \
	"starts on every box"

run_case "openai-door: the door serves the Anthropic wire" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("      TOKENFUSE_WIRE: openai\n", "      TOKENFUSE_WIRE: anthropic\n")')" \
	"not openai"

run_case "openai-door: the door's upstream gets a default" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("${OPENAI_DOOR_UPSTREAM:-}}}", "${OPENAI_DOOR_UPSTREAM:-https://api.openai.com/v1/chat/completions}}}")')" \
	"must be empty until the door's keys and map are set"

run_case "openai-door: the door's upstream no longer waits for its keys" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("      TOKENFUSE_UPSTREAM: ${OPENAI_DOOR_CLIENT_KEYS:+${OPENAI_DOOR_IDENTITY_MAP:+${OPENAI_DOOR_UPSTREAM:-}}}\n", "      TOKENFUSE_UPSTREAM: ${OPENAI_DOOR_UPSTREAM:-}\n")')" \
	"must be empty until the door's keys and map are set"

run_case "openai-door: the door is published on every address" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("      - \"${GATEWAY_BIND:-127.0.0.1}:4110:4100\"\n", "      - \"0.0.0.0:4110:4100\"\n")')" \
	"not exactly"

run_case "openai-door: the door loses its policy plane fail mode" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("      TOKENFUSE_WARDRYX_FAILMODE: closed\n", "")')" \
	"and the gateway sets 'closed'"

run_case "openai-door: the door's policy plane runs in shadow" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("      TOKENFUSE_WARDRYX_MODE: enforce\n", "      TOKENFUSE_WARDRYX_MODE: shadow\n")')" \
	"TOKENFUSE_WARDRYX_MODE 'shadow'"

run_case "openai-door: the door loses its admin key" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("      TOKENFUSE_ADMIN_KEYS: ${GATEWAY_ADMIN:?set by install.sh}\n", "")')" \
	"sets TOKENFUSE_ADMIN_KEYS None"

run_case "openai-door: the door's environment comes through a YAML anchor" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("      TOKENFUSE_CACHE: \"off\"\n", "      <<: *door-hardening\n")')" \
	"YAML anchor"

run_case "openai-door: the door carries delegation" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("      TOKENFUSE_WIRE: openai\n", "      TOKENFUSE_WIRE: openai\n      TOKENFUSE_DELEGATION_ISSUER: ${TOKENFUSE_DELEGATION_ISSUER:-}\n")')" \
	"Delegation and closure stay off"

run_case "openai-door: the door writes the gateway's stream" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("TOKENFUSE_EVENTS_PATH: /var/lib/stack/events/tokenfuse-openai.ndjson", "TOKENFUSE_EVENTS_PATH: /var/lib/stack/events/tokenfuse.ndjson")')" \
	"not /var/lib/stack/events/tokenfuse-openai.ndjson"

run_case "openai-door: the door shares the gateway's data directory" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway-${OPENAI_DOOR_PROVIDER:-openai}", "TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway")')" \
	"keeps too"

run_case "openai-door: the door reads the gateway's map" fail \
	'./scripts/openai-door.sh' \
	"$(py 'door("      - ./identity-openai:/etc/tokenfuse/identity:ro\n", "      - ./identity:/etc/tokenfuse/identity:ro\n")')" \
	"mounts too"

run_case "openai-door: install.sh opens the door with no keys file" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "|| die \"OPENAI_DOOR=1 needs OPENAI_DOOR_CLIENT_KEYS_FILE", "|| note \"OPENAI_DOOR=1 needs OPENAI_DOOR_CLIENT_KEYS_FILE")')" \
	"the door on with no keys file was accepted"

run_case "openai-door: install.sh opens the door with no upstream" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "  [ -n \"$DOOR_UPSTREAM\" ] || DOOR_UPSTREAM=\"$(door_env_get OPENAI_DOOR_UPSTREAM)\"\n", "  [ -n \"$DOOR_UPSTREAM\" ] || DOOR_UPSTREAM=\"$(door_env_get OPENAI_DOOR_UPSTREAM)\"\n  [ -n \"$DOOR_UPSTREAM\" ] || DOOR_UPSTREAM=https://api.openai.com/v1/chat/completions\n")')" \
	"the door on with no upstream was accepted"

run_case "openai-door: install.sh takes a base URL as the upstream" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "(/[A-Za-z0-9._~+-]+)*/chat/completions$\x27", "(/[A-Za-z0-9._~+-]+)*(/chat/completions)?$\x27")')" \
	"(a base URL, not the endpoint) was accepted"

run_case "openai-door: a refusal echoes the upstream" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "die \"OPENAI_DOOR_UPSTREAM must be an http or https URL", "die \"OPENAI_DOOR_UPSTREAM ($DOOR_UPSTREAM) must be an http or https URL")')" \
	"echoes it"

run_case "openai-door: two maps sharing a unit are accepted" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"$shared\" ]; then\n", "  if false; then\n")')" \
	"the unit would get its cap once on each door"

run_case "openai-door: two maps that cannot be compared are let through" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "  if ! shared=\"$(door_units_shared \"$2\" \"$a\" \"$b\")\"; then\n", "  if ! shared=\"$(door_units_shared \"$2\" \"$a\" \"$b\" || true)\"; then\n")')" \
	"could not be compared"

run_case "openai-door: the door's refusals come after a package install" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "bedrock_resolve\ndoor_resolve\n", "bedrock_resolve\n"); edit("install.sh", "|| die \"docker did not start.\"\n", "|| die \"docker did not start.\"\ndoor_resolve\n")')" \
	"does not run before the first package install"

run_case "openai-door: the door's profile is passed whatever DOOR_ON says" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "[ \"$DOOR_ON\" != 1 ] || UP_PROFILES+=(--profile openai-door)", "UP_PROFILES+=(--profile openai-door)")')" \
	"on a line DOOR_ON does not decide"

run_case "openai-door: the door is left running when it is turned off" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "\nprofiles_off_remove\n", "\n")')" \
	"does not remove tokenfuse-gateway-openai"

run_case "openai-door: a new door map does not restart the door" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "\"${COMPOSE[@]}\" --profile openai-door restart tokenfuse-gateway-openai >/dev/null", "\"${COMPOSE[@]}\" --profile openai-door ps tokenfuse-gateway-openai >/dev/null")')" \
	"does not restart tokenfuse-gateway-openai"

run_case "openai-door: section 8 stops asking the door for a key" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "check \"openai door: a call with no key is refused\"", "check \"openai door: configured\"")')" \
	"section 8 no longer asks the running door"

run_case "openai-door: the closing report stops saying who pays" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "a metered upstream bills whoever\x27s key that is.", "a metered upstream bills the caller.")')" \
	"who pays"

run_case "openai-door: no door service left to judge" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("compose.yaml", "  tokenfuse-gateway-openai:\n", "  tokenfuse-gateway-opena1:\n")')" \
	"measured NOTHING about the"

run_case "openai-door: the installer block is gone" fail \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "# openai-door: begin\n", "# openai-door: start\n")')" \
	"measured nothing about the installer's half"

run_case "openai-door: a comment beside the door's upstream is not a setting" pass \
	'./scripts/openai-door.sh' \
	"$(py 'door("      TOKENFUSE_UPSTREAM: ${OPENAI_DOOR_CLIENT_KEYS", "      # never TOKENFUSE_UPSTREAM: ${OPENAI_DOOR_UPSTREAM:-https://api.openai.com/v1/chat/completions}\n      TOKENFUSE_UPSTREAM: ${OPENAI_DOOR_CLIENT_KEYS")')"

run_case "openai-door: a reworded refusal still refuses" pass \
	'./scripts/openai-door.sh' \
	"$(py 'edit("install.sh", "Set OPENAI_DOOR=1 with it. Nothing was installed.", "Set OPENAI_DOOR=1 alongside it. Nothing was installed.")')"

# The door dimension of invariant 29's block, run once per door.
run_case "identity-files: the OpenAI door's check runs on the Anthropic wire" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "ID_WIRE=openai ID_ROUTE=/v1/chat/completions", "ID_WIRE=anthropic ID_ROUTE=/v1/chat/completions")')" \
	"did not serve its wire"

run_case "identity-files: switching doors loses the first door's state" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "      printf -v \"IDENTITY_${IDENTITY_DOOR}_$f\" \x27%s\x27 \"${!v}\"\n", "      :\n")')" \
	"lost the main door's own state"

run_case "identity-files: an unknown door is taken quietly" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "    *) die \"internal: identity_door was given", "    *) : \"internal: identity_door was given")')" \
	"accepts a door it does not know"

run_case "identity-files: a gateway that no door names" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'edit("install.sh", "ID_SERVICE=tokenfuse-gateway-openai", "ID_SERVICE=tokenfuse-gateway-ai")')" \
	"0 door(s) of install.sh's identity block name it"

run_case "identity-files: the door is handed the gateway's client keys" fail \
	'./scripts/identity-files-are-checked.sh' \
	"$(py 'door("      TOKENFUSE_CLIENT_KEYS: ${OPENAI_DOOR_CLIENT_KEYS:-}\n", "      TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:-}\n")')" \
	"tokenfuse-gateway-openai names GATEWAY_CLIENT_KEYS"

# The resolved halves read every gateway with the door's profile on; a door they
# cannot see is a failure, not a smaller subject.
run_case "firewall-is-enforce: the resolved read misses the OpenAI door" fail \
	'./scripts/firewall-is-enforce.sh' \
	"$(py 'door("    profiles: [\"openai-door\"]\n", "    profiles: [\"openai-doors\"]\n")')" \
	"not enforce on each of"

run_case "pii-is-shadow: the resolved read misses the OpenAI door" fail \
	'./scripts/pii-is-shadow.sh' \
	"$(py 'door("    profiles: [\"openai-door\"]\n", "    profiles: [\"openai-doors\"]\n")')" \
	"for the gateways, not shadow on each of"

run_case "run-budget-ceiling: the resolved read misses the OpenAI door" fail \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'door("    profiles: [\"openai-door\"]\n", "    profiles: [\"openai-doors\"]\n")')" \
	"not 5.00 on each of"

# The door's stream: written, pre-created, loaded, accepted.
run_case "bus-has-a-writer: idryx stops loading the OpenAI door's file" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit_all("compose.yaml", "      - --load\n      - tokenfuse:/var/lib/stack/events/tokenfuse-openai.ndjson\n", "")')" \
	"does not load tokenfuse:/var/lib/stack/events/tokenfuse-openai.ndjson"

run_case "bus-has-a-writer: the OpenAI door writes the gateway's file" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'door("TOKENFUSE_EVENTS_PATH: /var/lib/stack/events/tokenfuse-openai.ndjson", "TOKENFUSE_EVENTS_PATH: /var/lib/stack/events/tokenfuse.ndjson")')" \
	"name the same events path"

run_case "bus-has-a-writer: the OpenAI door's file is not pre-created" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "        [ -e /vol/events/tokenfuse-openai.ndjson ] || : > /vol/events/tokenfuse-openai.ndjson\n", "")')" \
	"does not pre-create tokenfuse-openai.ndjson"

run_case "bus-names: the idryx pin goes back before the OpenAI door's row" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit_all("compose.yaml", "ghcr.io/taipanbox/idryx:v1.6.1", "ghcr.io/taipanbox/idryx:v1.1.0")')" \
	"older than v1.2.0"

run_case "bus-names: the heraldyx pin goes back before the OpenAI door's row" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/heraldyx:v0.11.0", "ghcr.io/taipanbox/heraldyx:v0.4.0")')" \
	"older than v0.5.0"

echo "=== and what they must NOT catch ==="

# A shellcheck directive with its reason beside it is the documented way to
# silence a finding here. A gate that flagged one would be flagging the
# convention its own header describes.
run_case "shell-lint: another silenced finding with its reason" pass \
	'./scripts/shell-lint.sh' \
	"$(py 'edit("install.sh", "die()  {", "# shellcheck disable=SC2317  # reachable, called from a trap\ndie()  {")')"

# The sysctl file's own name is the installer's to choose; the key is not.
run_case "bind-is-honoured: the sysctl file is renamed" pass \
	'./scripts/bind-is-honoured.sh' \
	"$(py 's = open("install.sh").read()
a, b = "/etc/sysctl.d/90-agent-stack-bind.conf", "/etc/sysctl.d/90-agent-stack.conf"
assert s.count(a) >= 2, "expected the sysctl file named more than once"
open("install.sh", "w").write(s.replace(a, b))')"

# A quieter apt-get update changes nothing about what is installed or removed.
run_case "apt-never-removes-docker: apt-get update gets a different flag" pass \
	'./scripts/apt-never-removes-docker.sh' \
	"$(py 'edit("install.sh", "apt-get update -qq >/dev/null 2>&1 || true", "apt-get update -q >/dev/null 2>&1 || true")')"

# A longer timeout on the probe is a tuning, not a change of where it probes.
run_case "bind-is-honoured: the probe's timeout changes" pass \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "curl -fsS -m5 -o /dev/null \\\"http://\\$GATEWAY_PROBE", "curl -fsS -m9 -o /dev/null \\\"http://\\$GATEWAY_PROBE")')"

# focus-export runs the same image as the gateway, but as `tokenfuse
# focus-export`, a subcommand, never the bare serve binary. It must stay
# outside this gate's subject list whatever its own command line does.
run_case "gateway-cache-is-off: focus-export's command changes" pass \
	'./scripts/gateway-cache-is-off.sh' \
	"$(py 'edit("compose.yaml", "ROUTINE_INTERVAL: ${ROUTINE_INTERVAL:-3600}", "ROUTINE_INTERVAL: ${ROUTINE_INTERVAL:-7200}")')"

# tokenfuse-mcp-broker (2026-09-26) is the same image again, running the
# `mcp-broker` subcommand, never the bare gateway. It must stay outside this
# gate's subject list too, whatever its own configuration does.
run_case "gateway-cache-is-off: the mcp broker's configuration changes" pass \
	'./scripts/gateway-cache-is-off.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_ADDR: 0.0.0.0:4200", "TOKENFUSE_MCP_ADDR: 0.0.0.0:4201")')"

# The declassify gate's subject is the serve-mode gateway only: the broker
# runs the same image on a subcommand and never serves that route.
run_case "declassify-is-keyed: the mcp broker's configuration changes" pass \
	'./scripts/declassify-is-keyed.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_ADDR: 0.0.0.0:4200", "TOKENFUSE_MCP_ADDR: 0.0.0.0:4201")')"

# The message after `:?` is wording, not the rule. A gate that fired on it
# would be edited out by whoever hit it.
run_case "declassify-is-keyed: the required-variable message is reworded" pass \
	'./scripts/declassify-is-keyed.sh' \
	"$(py 'edit("compose.yaml", "${GATEWAY_DECLASSIFY_KEY:?set by install.sh}", "${GATEWAY_DECLASSIFY_KEY:?run install.sh first}")')"

# A wording change beside the delegation section is not a change to whether
# the profile is off by default, whether a secret is printed, or whether a
# key is reused.
run_case "delegation-off-by-default: a comment near it is reworded" pass \
	'./scripts/delegation-off-by-default.sh' \
	"$(py 'edit("compose.yaml", "root:10001 2775, and this is how it can append there.", "root:10001 2775, which is how it can append there.")')"

# Naming the variable in prose, with no $ in front of it, is not an expansion:
# it prints nothing but the sentence itself.
run_case "delegation-key-not-printed: a comment names the variable with no \$" pass \
	'./scripts/delegation-key-not-printed.sh' \
	"$(py 'edit("install.sh", "add_env_default VOUCHRYX_REVOKE_KEYS \"$(gen 40)\"", "# VOUCHRYX_REVOKE_KEYS is a bearer key, not a spec.\nadd_env_default VOUCHRYX_REVOKE_KEYS \"$(gen 40)\"")')"

run_case "delegation-dirs-are-split: the gateway mounts vouchryx's private directory" fail \
	'./scripts/delegation-dirs-are-split.sh' \
	"$(py 'edit("compose.yaml", "      - ./delegation-public:/etc/tokenfuse/delegation:ro", "      - ./delegation:/etc/tokenfuse/delegation:ro")')" \
	"that directory holds vouchryx's signing key"

run_case "delegation-dirs-are-split: ./delegation left to root" fail \
	'./scripts/delegation-dirs-are-split.sh' \
	"$(py 'import re
s = open("install.sh").read()
s = re.sub(r"(?m)^\s*chown 20002:20002 delegation\s*\n", "", s)
open("install.sh", "w").write(s)')" \
	"never gives ./delegation to uid 20002"

run_case "delegation-dirs-are-split: a comment in the gateway block changes" pass \
	'./scripts/delegation-dirs-are-split.sh' \
	"$(py 'edit("compose.yaml", "# ./delegation, which holds vouchryx", "# ./delegation, the directory that holds vouchryx")')"

run_case "env-reader: the first line of a name wins" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "{ found++; got = v; here() }", "{ if (!found++) got = v; here() }")')" \
	"two lines: env_get reads"

run_case "env-reader: a line with export is passed over" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", " sub(/^export[ \\t]+/, \"\", s)\n", "\n")')" \
	"export in front: env_get reads"

run_case "env-reader: a plain value keeps the CR of its line" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "sub(/\\r$/, \"\", s); ", "")')" \
	"a plain value in a file with CR LF: env_get reads"

run_case "env-reader: one reader of its own" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "slo_env_get() { env_get \"$1\"; }", "slo_env_get() { sed -n \"/^$1=/{s///p;q;}\" \"$STACK_DIR/.env\"; }")')" \
	"two lines: slo_env_get reads"

run_case "env-reader: a write leaves the old lines" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "&& ENV_HERE=\"${3:+$2}\" env_line drop \"$1\" >\"$tmp\"", "&& cat \"$env\" >\"$tmp\"")')" \
	"env_set leaves another file than it should"

run_case "env-reader: a .env that cannot be read is written over" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "cp -p \"$env\" \"$tmp\" && ENV_HERE=\"${3:+$2}\" env_line drop \"$1\" >\"$tmp\"; }", "cp -p \"$env\" \"$tmp\" && { ENV_HERE=\"${3:+$2}\" env_line drop \"$1\" >\"$tmp\" || true; }; }")')" \
	"goes on when .env could not be read"

run_case "env-reader: a default is added beside export" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "  env_has \"$name\" .env && return 0\n", "  grep -q \"^$name=\" .env && return 0\n")')" \
	"a default beside 'export SETTING=mine'"

run_case "env-reader: a default runs on from a last line with no line break" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "  [ -z \"$(tail -c 1 .env)\" ] || echo >>.env", "  :")')" \
	"a default after a last line with no line break"

run_case "env-reader: a new line looks a name up by itself" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "\nenv_preflight\n", "\nenv_preflight\nX=\"$(grep ^KEY_RPS= \"$STACK_DIR/.env\" | head -1)\"\n")')" \
	"looks .env up by itself"

run_case "env-reader: a write stands in .env before it is whole" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "&& mv -f \"$tmp\" \"$env\"; then", "&& cat \"$tmp\" >\"$env\" && mv -f \"$tmp\" \"$tmp\"; then")')" \
	"env_set"

run_case "env-reader: a value that ends in a backslash is written" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "|*\\\\) die \"the value for $1", ") die \"the value for $1")')" \
	"whose last backslash takes its quote"

run_case "env-reader: a TYPRYX_KEYS with no = is taken for a key" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", " *) TYPRYX_KEY_BARE=\"\" ;; esac", " esac")')" \
	"a value with no = in it is given to the broker"

run_case "env-sources-cleanly: a backslash and a letter in double quotes is let through" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if (two != \"\" && index(\"`abfnrtv\", two)) {", "if (0) {")')" \
	"compose and the shell read"

run_case "tool-hold: agent-list goes on with a .env compose reads another way" fail \
	'./scripts/tool-hold-is-seeded.sh' \
	"$(py 'edit("install.sh", "  EXPLAINED=1\n  env_preflight\n  if [ \"$cmd\" = agent-list ]", "  EXPLAINED=1\n  if [ \"$cmd\" = agent-list ]")')" \
	"goes on with a .env compose reads another way"

run_case "env-reader: the path of .env goes through a variable" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "\nenv_preflight\n", "\nenv_preflight\nf=\"$STACK_DIR/.env\"; X=\"$(sed -n 1p \"$f\")\"\n")')" \
	"looks .env up by itself"

run_case "env-reader: a line is appended to .env by itself" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "\nenv_preflight\n", "\nenv_preflight\nprintf \"KEY_RPS=5\\n\" >>\"$STACK_DIR/.env\"\n")')" \
	"looks .env up by itself"

run_case "env-reader: a loop reads .env" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "\nenv_preflight\n", "\nenv_preflight\nwhile read -r l; do :; done <\"$STACK_DIR/.env\"\n")')" \
	"looks .env up by itself"

run_case "env-reader: an allowed function looks a name up too" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "keys_pins_apply() {", "keys_pins_apply() {\n  grep ^KEY_RPS= \"$STACK_DIR/.env\"")')" \
	"looks .env up by itself"

run_case "wardryx-gateway-key: the migrated line moves to the end of .env" fail \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "\"WARDRYX_KEYS=$new\" here ", "\"WARDRYX_KEYS=$new\" ")')" \
	"FAIL"

run_case "env-reader: the block is gone (measured nothing)" fail \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "# env-read: begin\n", "# env-reads: begin\n")')" \
	"so nothing was measured"

run_case "env-reader: a comment names a grep of .env (must pass)" pass \
	'./scripts/env-has-one-reader.sh' \
	"$(py 'edit("install.sh", "\nenv_preflight\n", "\nenv_preflight\n# grep KEY_RPS= .env shows it\n")')"

run_case "env-sources-cleanly: the first .env is open while the secrets are written" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "  \x7b ( umask 077; : >>.env ) && chmod 0600 .env; \x7d || die \"could not create a private .env\"\n", "")')" \
	"while the secrets are written into it"
run_case "env-sources-cleanly: a default goes back to an unquoted pipe" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "add_env_default TOKENFUSE_MCP_SECRET_SCOPES \"$(sq_ \x27typryx_key=tools:ask|ask_freeform|list_questions\x27)\"", "add_env_default TOKENFUSE_MCP_SECRET_SCOPES \"typryx_key=tools:ask|ask_freeform|list_questions\"")')" \
	"writes an unquoted value the shell would act on"

run_case "env-sources-cleanly: a quote inside a value is written out as it is" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "substr(v, 1, k - 1) \"\\047\\\\\\047\\047\"", "substr(v, 1, k - 1) \"\\047\"")')" \
	"an escaped quote, as sq_ writes it"

run_case "env-sources-cleanly: the operator's file is sourced and not the one written from it" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "    . \"$ENV_TMP/settings\"\n", "    . \"./$1\"\n")')" \
	"reading .env ran a command: a name the shell evaluates"

run_case "env-sources-cleanly: a plain default added" pass \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "add_env_default ALERT_MIN_SEVERITY high\n", "add_env_default ALERT_MIN_SEVERITY high\nadd_env_default EXTRA_PLAIN value-1\n"); edit("install.sh", "ENV_SETTINGS=\"\n", "ENV_SETTINGS=\"\nEXTRA_PLAIN ")')"

run_case "env-sources-cleanly: the stop on a .env that is not values only removed" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "\nenv_load .env || die", "\nenv_load .env || true || die")')" \
	"goes on when it was refused"

run_case "env-sources-cleanly: status goes on with a .env that was refused" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "  env_load .env \\\n    || cannot_measure", "  env_load .env \\\n    || true || cannot_measure")')" \
	"goes on when it was refused"

run_case "env-sources-cleanly: a substitution in double quotes passes" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "(two == \"(\" || two == \"[\")", "(two == \"[\")")')" \
	"a substitution in double quotes"

run_case "env-sources-cleanly: old arithmetic passes" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "(two == \"(\" || two == \"[\")", "(two == \"(\")")')" \
	"old arithmetic"

run_case "env-sources-cleanly: the closing brace of a variable is not looked for" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "[A-Za-z0-9_]*[}]/)) {", "[A-Za-z0-9_]*/)) {")')" \
	"double quotes with a variable"

run_case "env-sources-cleanly: backticks in double quotes pass" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "else if (c == \"`\") {", "else if (0) {")')" \
	"backticks in double quotes"

run_case "env-sources-cleanly: a line that is no assignment passes" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "{ fault(\"it is not NAME=value\", \"write it so, or remove it\"); next }", "next")')" \
	"a second line that is a command"

run_case "env-sources-cleanly: a second word after a value passes" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "fault(\"more than one word, outside quotes\")", "n = 0")')" \
	"a command after a value"

run_case "env-sources-cleanly: a character the shell acts on passes outside quotes" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "index(\"|&;<>()`$\\\\\", c)", "index(\"|&<>()`$\\\\\", c)")')" \
	"a semicolon"

run_case "env-sources-cleanly: a line sets a name that is no setting" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if (index(known, \" \" name \" \")) {", "if (1) {")')" \
	"reaches a variable that is no setting"

run_case "env-sources-cleanly: a NUL byte is not looked for" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if ! LC_ALL=C tr -d \x27\\000\x27 <\"$1\" | cmp -s - \"$1\"; then echo", "if false; then echo")')" \
	"holds a NUL byte"

run_case "env-sources-cleanly: the judge prints the line it refuses" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "(fix == \"\" ? \"put the value between single quotes\" : fix); bad", "$0; bad")')" \
	"the refusal prints the value"

run_case "env-sources-cleanly: the lines of a value are run together" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "val = val \"\\n\"; next }", "next }")')" \
	"a value over three lines"

run_case "env-sources-cleanly: a comment after a value is refused" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "!~ /^[ \\t]+(#.*)?\\r?$/) fault", "!~ /^[ \\t]+\\r?$/) fault")')" \
	"a comment after a value"

run_case "env-sources-cleanly: the bare value an earlier release wrote is refused" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "ENV_BARE=\" TOKENFUSE_MCP_SECRET_SCOPES \"", "ENV_BARE=\" \"")')" \
	"does not read back the value that release left bare"

run_case "env-sources-cleanly: the service's answer is taken as it came" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if public_address \"$seen\" && outside", "if [ -n \"$seen\" ] && outside")')" \
	"the service answers an address and a command"

run_case "env-sources-cleanly: this host's own list is taken as it came" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if public_address \"$one\"; then PUBLIC_IP", "if [ -n \"$one\" ]; then PUBLIC_IP")')" \
	"list starts with something else"

run_case "env-sources-cleanly: an address may be followed by more" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "=~ ^$o\\.$o\\.$o\\.$o$ ]]", "=~ ^$o\\.$o\\.$o\\.$o ]]")')" \
	"which is not one address"

run_case "env-sources-cleanly: an IPv6 address of any length passes" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "[ \"$n\" -le 7 ] ;;", "true ;;")')" \
	"which is not one address"

run_case "env-sources-cleanly: a machine with no address stops the install" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "seen=\"$(hostname -I 2>/dev/null)\" || seen=\"\"", "seen=\"$(hostname -I 2>/dev/null)\"")')" \
	"offline with no hostname -I"

run_case "env-sources-cleanly: the run's own bind is written unjudged" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "host_or_address \"$GATEWAY_BIND\" || die \"GATEWAY_BIND must be", "true || die \"GATEWAY_BIND must be")')" \
	"nothing judged it first"

run_case "env-sources-cleanly: a device's endpoint is not judged" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "host_or_address \"$WG_ENDPOINT_HOST\" \\\n", "true \\\n")')" \
	"the preflight takes WG_ENDPOINT_HOST"

run_case "env-sources-cleanly: a name with a line break is a host name" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "=~ ^[][A-Za-z0-9._:%-]+$ ]]", "=~ ^[][A-Za-z0-9._:%-]+ ]]")')" \
	"host_or_address takes"

run_case "env-sources-cleanly: a writer takes a value that closes its quote" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "for an escape, and then refuses the whole file.\n  case", "for an escape, and then refuses the whole file.\n  : || case")')" \
	"door_env_set writes a value that closes its own quote"

run_case "env-sources-cleanly: a check carries a key's value" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "\\\"\\$WARDRYX_ADMIN\\\"", "\\x27$WARDRYX_ADMIN\\x27")')" \
	"with the value of \$WARDRYX_ADMIN in it"

run_case "env-sources-cleanly: a comment in the judge changes" pass \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "# A faulty line is judged once, and", "# A line with a fault is judged once, and")')"

run_case "root-temp-files: the first device's key goes to a name in /tmp again" fail \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit("install.sh", "2>\"$device_tmp/said\" ); then", "2>\"/tmp/issue-device.$$\" ); then")')" \
	"wrote through a link planted"

run_case "root-temp-files: a name beside a file mktemp made" fail \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit("install.sh", "  cat \"$tmp\" >.env || die", "  cp \"$tmp\" \"$tmp.n\"; cat \"$tmp\" >.env || die")')" \
	"writes beside the file mktemp made"

run_case "root-temp-files: the first device's step leaves its directory" fail \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit("install.sh", "      fi\n      rm -rf \"$device_tmp\"; device_tmp=\"\"\n    else\n", "      fi\n    else\n")')" \
	"leaves a file behind"

run_case "root-temp-files: a failed first device says nothing" fail \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit("install.sh", "        sed \x27s/^/   /\x27 \"$device_tmp/said\" >&2\n      else\n", "        :\n      else\n"); edit("install.sh", "\"$device_tmp/said\" || true; } | sed", "/dev/null || true; } | sed")')" \
	"does not show what the console said"

run_case "root-temp-files: the first device's key is printed where no terminal is" fail \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit("install.sh", "      if [ -t 2 ] || [ \"${SHOW_QR:-0}\" = 1 ]; then\n        cat ", "      if true; then\n        cat ")')" \
	"private key is printed"

run_case "root-temp-files: a failed first device prints the key into a log" fail \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit("install.sh", "grep -vE \x27█|▀|▄|PrivateKey\x27", "grep -vE \x27nothing-is-this\x27")')" \
	"prints a key where stderr is no terminal"

run_case "root-temp-files: SHOW_QR=1 shows nothing" fail \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit_all("install.sh", "[ \"${SHOW_QR:-0}\" = 1 ]", "[ \"${SHOW_QR:-0}\" = never ]")')" \
	"SHOW_QR=1 does not show"

run_case "root-temp-files: another private directory is not a fault" pass \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit("install.sh", "    device_tmp=\"$(mktemp -d)\" || die", "    device_tmp=\"$(mktemp -d \"${TMPDIR:-/tmp}/device.XXXXXXXX\")\" || die")')"

run_case "env-sources-cleanly: a line joined to the next by a backslash passes" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if (two == \"\") { fault(", "if (0) { fault(")')" \
	"a dollar joined to a substitution on the next line"

run_case "env-sources-cleanly: a variable nothing above sets is guessed" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if (!(v in vals)) {", "if (0) {")')" \
	"whose value cannot be told from the file"

run_case "env-sources-cleanly: a link is followed" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "  if [ -L \"$1\" ]; then echo \"it is a link", "  if false; then echo \"it is a link")')" \
	"a link is refused without saying so"

run_case "env-sources-cleanly: another user's file is read" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if [ \"$owner\" != 0 ] && [ \"$owner\" != \"$EUID\" ]; then", "if false; then")')" \
	"a .env of another user is read"

run_case "env-sources-cleanly: the preflight does not judge .env" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "firewall rule.\"\nenv_preflight\n", "firewall rule.\"\n")')" \
	"does not judge .env in its preflight"

run_case "env-sources-cleanly: the preflight does not judge the two addresses" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "    env_addresses \"Nothing was changed.\" )", "    true )")')" \
	"the preflight takes WG_ENDPOINT_HOST"

run_case "env-sources-cleanly: the installer's own image may be set in .env" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "ENV_SETTINGS=\"\n", "ENV_SETTINGS=\"\nBUSYBOX_IMAGE ")')" \
	"ENV_SETTINGS names BUSYBOX_IMAGE"

run_case "env-sources-cleanly: a setting compose reads is not in the list" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "WARDRYX_SIGNAL_EVENTS_MAX_AGE WG_BIND WG", "WARDRYX_SIGNAL_EVENTS_MAX_AGE WG")')" \
	"WG_BIND is a setting"

run_case "env-sources-cleanly: the private copy is left behind" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "  rm -rf \"$ENV_TMP\"\n  ENV_TMP=\"\"\n", "  ENV_TMP=\"\"\n")')" \
	"leaves its private copy behind"

run_case "env-sources-cleanly: a private address from outside is taken" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", " && outside_address \"$seen\"; then", "; then")')" \
	"which the internet cannot see"

run_case "env-sources-cleanly: a placeholder endpoint is not marked" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "[ \"$1\" = 1 ] || printf \x27%s\\n\x27 \"$WG_PLACEHOLDER\" >>.env", ":")')" \
	"that the endpoint is a placeholder"

run_case "env-sources-cleanly: an endpoint the operator set is rewritten" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "  grep -qxF -- \"$WG_PLACEHOLDER\" .env || return 0\n  tmp=", "  tmp=")')" \
	"an endpoint the operator set to loopback is rewritten"

run_case "env-sources-cleanly: the settings are sourced in the caller's locale" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "  local rc=0 LC_ALL=C\n", "  local rc=0\n")')" \
	"does not source the settings in the C locale"

run_case "env-sources-cleanly: the name is not compared with the open file" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if [ \"$open\" != \"$named\" ]; then", "if false; then")')" \
	"in place of the one that was opened is read"

run_case "env-sources-cleanly: a file others can write is read" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "if [ $((8#$mode & 8#022)) -ne 0 ]; then", "if false; then")')" \
	"a .env others can write"

run_case "env-sources-cleanly: a file that cannot be read is refused with no reason" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "[ -n \"$ENV_FAULTS\" ] || ENV_FAULTS=", "true || ENV_FAULTS=")')" \
	"is refused with no reason"

run_case "env-sources-cleanly: the CR of a line end stays in the value" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "        if (c == \"\\r\" && i == n) break\n", "")')" \
	"lines that end in CR LF"

run_case "env-sources-cleanly: a byte order mark is not taken off" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "      $0 = substr($0, 4)\n", "")')" \
	"a byte order mark before a comment"

run_case "env-sources-cleanly: a setting behind a byte order mark is read past" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "\\r?$/) { fault(\"a byte", "\\r?$/ && 0) { fault(\"a byte")')" \
	"a byte order mark stands before the first setting"

run_case "env-sources-cleanly: a refusal names a piece of a password" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", " \" \" v \" \")) ? \"$\" v : \"a $NAME\" }", " \" \" v \" \")) ? \"$\" v : \"$\" v }")')" \
	"says 'sekret'"

run_case "env-sources-cleanly: a quoted default may hold a quote" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "  case \"$value\" in \"\x27\"*", "  : || case \"$value\" in \"\x27\"*")')" \
	"add_env_default writes a value"

run_case "env-sources-cleanly: the answers are not judged when they are given" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "then env_quotable ALERT_TO", "then : ALERT_TO")')" \
	"does not judge the notification answers when"

run_case "env-sources-cleanly: typed_set_env takes a quote" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "for an escape, and then refuses the whole file.\n  case", "for an escape, and then refuses the whole file.\n  : || case")')" \
	"typed_set_env writes a value that closes its own quote"

run_case "env-sources-cleanly: the operator's own endpoint is called a placeholder" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "    grep -qxF -- \"$WG_PLACEHOLDER\" .env || return 0\n    note", "    note")')" \
	"is called a placeholder"

run_case "env-sources-cleanly: the environment's mail settings are not judged first" fail \
	'./scripts/env-sources-cleanly.sh' \
	"$(py 'edit("install.sh", "env_has ALERT_TO || env_quotable ALERT_TO", "env_has ALERT_TO || : ALERT_TO")')" \
	"notification settings in its preflight"

run_case "root-temp-files: a device is issued with loopback as its endpoint" fail \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit("install.sh", "elif loopback_host \"${WG_ENDPOINT_HOST:-}\"; then", "elif false; then")')" \
	"could reach nothing but itself"

run_case "root-temp-files: a run cut short leaves the device's key" fail \
	'./scripts/root-temp-files-are-private.sh' \
	"$(py 'edit("install.sh", "rc=$?; rm -rf ${ENV_TMP:+\"$ENV_TMP\"} ${device_tmp:+\"$device_tmp\"} ${PII_CONFIG_TMP:+\"$PII_CONFIG_TMP\"}; {", "rc=$?; {")')" \
	"when the run is cut short"

run_case "volumes-are-reowned: a plain file in a folder's place is not explained" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "[ ! -d \"/vol/$$d\" ]; then", "false; then")')" \
	"does not say what to do about it"

run_case "slo-signal-is-wired: every agent is only the ones with a scheme" fail \
	'./scripts/slo-signal-is-wired.sh' \
	"$(py 'edit("install.sh", "\x27agent://*\x27) target=\x27*\x27 ;; esac", "\x27*\x27) target=\x27agent://*\x27 ;; esac")')" \
	"one whose id has no agent:// included"

run_case "felyx-through-the-gateway: the base URL points past the gateway" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_COPILOT_BASE_URL: http://tokenfuse-gateway:4100\n", "      GENARYX_COPILOT_BASE_URL: https://api.anthropic.com\n")')" \
	"would not reach its model through this box's gateway"

run_case "felyx-through-the-gateway: the remote opt-in comes back" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_COPILOT_API_KEY_REF: env:GENARYX_COPILOT_FUSE_KEY\n", "      GENARYX_COPILOT_API_KEY_REF: env:GENARYX_COPILOT_FUSE_KEY\n      GENARYX_COPILOT_ALLOW_REMOTE: \"1\"\n")')" \
	"would skip the residency check"

run_case "felyx-through-the-gateway: Felyx's client key reference is dropped" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_COPILOT_FUSE_KEY_REF: env:GENARYX_COPILOT_FUSE_KEY\n", "")')" \
	"would not present its own gateway client key"

run_case "felyx-through-the-gateway: Felyx's client key is written into compose.yaml" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}\n", "      GENARYX_COPILOT_FUSE_KEY: planted\n")')" \
	"must be read from .env and empty by default"

run_case "felyx-through-the-gateway: Felyx's client key becomes required" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}\n", "      GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:?set it in .env}\n")')" \
	"must be read from .env and empty by default"

# The closing report's note about Felyx. It said "sends no x-fuse-key" whatever
# the box held, including on a box that had given Felyx a key.
run_case "felyx-through-the-gateway: the closing report says Felyx sends no key though it has one" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "  elif [ -n \"${GENARYX_COPILOT_FUSE_KEY:-}\" ]; then\n    printf \x27\\n  Felyx", "  elif false; then\n    printf \x27\\n  Felyx")')" \
	"although GENARYX_COPILOT_FUSE_KEY is set"

run_case "felyx-through-the-gateway: the closing report stops saying a keyless Felyx is refused" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "  are refused 401. To give it a key of its own", "  are turned away. To give it a key of its own")')" \
	"no longer says its calls are refused 401"

run_case "felyx-through-the-gateway: the closing report prints Felyx's key" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "    printf \x27  (README, \"Client keys and the identity map\").\x27\n  else", "    printf \x27  (README, \"Client keys and the identity map\"). key=%s\x27 \"$GENARYX_COPILOT_FUSE_KEY\"\n  else")')" \
	"printed the value of GENARYX_COPILOT_FUSE_KEY"

run_case "felyx-through-the-gateway: the closing report speaks of Felyx with client keys off" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "felyx_gateway_note() {\n  [ \"$IDENTITY_KEYS_COUNT\" -gt 0 ] || return 0\n", "felyx_gateway_note() {\n")')" \
	"with client keys off"

run_case "felyx-through-the-gateway: the closing report never calls the note" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "IDENTITY_REACH=\"$IDENTITY_REACH$(felyx_gateway_note)$(upstream_reach_note)$(agent_tokens_reach_note)$(profile_reach_note)$(tool_hold_reach_note)\"", "IDENTITY_REACH=\"$IDENTITY_REACH$(upstream_reach_note)$(agent_tokens_reach_note)$(profile_reach_note)$(tool_hold_reach_note)\"")')" \
	"does not call felyx_gateway_note exactly once"

run_case "felyx-through-the-gateway: a comment about Felyx changes" pass \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "# Felyx, the console\x27s copilot, talks to its model THROUGH", "# Felyx, the console\x27s copilot, reaches its model THROUGH")')"

run_case "delegation-key-reused-on-rerun: the reused-message wording changes" pass \
	'./scripts/delegation-key-reused-on-rerun.sh' \
	"$(py 'edit("install.sh", "vouchryx: signing key already present, reused", "vouchryx: signing key present already, reusing it")')"

# A comment inside the block changes nothing the gate is about.
run_case "typed-data-mode: a comment inside the typed block is left alone" pass \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "# typed-mode: begin\n", "# typed-mode: begin\n# a comment that changes no behaviour\n")')"

# The training log's own path is the ONE value a pin-style edit must not trip:
# moving the README's prose about the log around changes no behaviour.
run_case "typed-data-mode: a wording change in the training paragraph is left alone" pass \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("docs/typed-answers.md", "The log has no rotation or retention", "The log has no rotation and no retention")')"

run_case "run-budget-ceiling: the refusal is reworded" pass \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("install.sh", "RUN_BUDGET_CEILING_USD must be a positive number of US dollars with at most six decimals (5 or 2.50", "RUN_BUDGET_CEILING_USD has to be a positive number of US dollars with at most six decimals (5 or 2.50")')"

run_case "run-budget-ceiling: the broker's configuration changes" pass \
	'./scripts/run-budget-ceiling.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_ADDR: 0.0.0.0:4200", "      TOKENFUSE_MCP_ADDR: 0.0.0.0:4201")')"

run_case "chain-verifier: the interval changes" pass \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "      - -every\n      - 5m\n", "      - -every\n      - 10m\n")')"

run_case "chain-verifier: the state file is renamed" pass \
	'./scripts/chain-verifier-is-contained.sh' \
	"$(py 'edit("compose.yaml", "      - /var/lib/agent-conform/state.json\n", "      - /var/lib/agent-conform/memory.json\n")')"

run_case "typed-risk-signal: the broker's deadline is raised" pass \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_WARDRYX_TIMEOUT_MS: \"7000\"", "TOKENFUSE_MCP_WARDRYX_TIMEOUT_MS: \"9000\"")')"

run_case "typed-risk-signal: the proxy's ask deadline default moves" pass \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "${TYPED_RISK_ASK_TIMEOUT_MS:-3000}", "${TYPED_RISK_ASK_TIMEOUT_MS:-2000}")')"

run_case "bus-names: a comment in init-volumes changes" pass \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "# The chain verifier (agent-conform) runs 10002:10002, NEITHER of the", "# The chain verifier (agent-conform) runs as 10002:10002, NEITHER of the")')"

echo
echo "=== and the one this estate learned the hard way ==="
echo "    a gate whose subject is gone must SAY so, not report OK on nothing"

run_case "record-is-not-on-the-bus: no record-seal service left to judge" fail \
	'./scripts/record-is-not-on-the-bus.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = s.index("  record-seal:")
j = s.index("\nvolumes:")
assert i < j
open("compose.yaml", "w").write(s[:i] + s[j:])')" \
	"measured NOTHING"

# build-context-complete derives its subject list from install.sh since
# 2026-08-28. A derived list can derive to nothing: rename the invocations and
# the check sweeps an empty set. It used to be a hand-written list, with a
# comment claiming an unlisted image would be visible, and scopyx-browser had
# been missing from it for as long as both existed.
run_case "build-context-complete: install.sh stops naming its Dockerfiles" fail \
	'./scripts/build-context-complete.sh' \
	"$(py 's = open("install.sh").read()
a, b = "-f stack-k8s/images/", "-f stack-k8s/IMAGES/"
n = s.count(a)
assert n > 1, "expected several build invocations, found " + str(n)
open("install.sh", "w").write(s.replace(a, b))')" \
	"measured NOTHING"

# THE HOLE. Rewriting the COPY prefix in stack-k8s emptied this check while it
# reported every path present. This is the case that keeps the fix in place.
run_case "build-context-complete: no build-context path left to check" fail \
	'SRC=$(cat .teeth-src) ./scripts/build-context-complete.sh' \
	"$(py 'import os, re, glob, shutil, tempfile, pathlib
src = os.environ["TEETH_BASE_SRC"]
assert os.path.isdir(src + "/images"), "the resolved stack-k8s tree has no images/"
tmp = tempfile.mkdtemp()
shutil.copytree(src + "/images", tmp + "/images")
n = 0
for f in glob.glob(tmp + "/images/*.Dockerfile"):
    t = open(f).read()
    out = re.sub(r"(?im)^(\s*(?:COPY|ADD)\s+)images/", r"\1vendor/", t)
    if out != t:
        open(f, "w").write(out); n += 1
assert n, "no COPY under images/ to rewrite"
pathlib.Path(".teeth-src").write_text(tmp)')" \
	"measured nothing"

run_case "closed-by-default: the bind default is gone from install.sh" fail \
	'./scripts/closed-by-default.sh' \
	"$(py 'edit("install.sh", "GATEWAY_BIND=\"${GATEWAY_BIND:-127.0.0.1}\"", "GATEWAY_BIND_ADDR=\"127.0.0.1\"")')" \
	"could not find the GATEWAY_BIND default"

# The package step's own anchor renamed: the slice matches nothing, runs
# nothing, and would pass every assertion about what it did not ask for.
run_case "apt-never-removes-docker: the package step's anchor is gone" fail \
	'./scripts/apt-never-removes-docker.sh' \
	"$(py 'edit("install.sh", "say \"installing docker and git\"", "say \"installing docker, git\"")')" \
	"measured NOTHING"

run_case "bind-is-honoured: the gateway check itself is gone" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'import re
s = open("install.sh").read()
n = len(re.findall(r"(?m)^check \"gateway answers on .*\n", s))
assert n == 1, "expected one gateway check, found " + str(n)
open("install.sh", "w").write(re.sub(r"(?m)^check \"gateway answers on .*\n", "", s))')" \
	"measured nothing"

# A manual job an install starts is not one. The category has two halves and
# either alone is satisfiable while the job still comes up on somebody's box:
# it has to sit behind a profile, and no install may pass that profile.
#
# The job in question could not start at ALL until 2026-09-01. It was a shell
# loop on a distroless image, so any attempt gave `stat /bin/sh: no such file or
# directory`, and nothing noticed because the profile it sat behind was never
# enabled either. Two ways of being invisible at once.
run_case "manifest-is-true: a manual job stops sitting behind a profile" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'edit("compose.yaml", "    profiles: [\"manual\"]\n", "")')" \
	"sits behind no profile"

run_case "manifest-is-true: the installer starts the job a person should start" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'edit("install.sh", "say \"pulling published images\"", "say \"pulling images\" --profile manual")')" \
	"A manual job an install starts is not one"

run_case "manifest-is-true: a manual job with no reason beside it" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'import json, collections
p = "components.json"
d = json.load(open(p), object_pairs_hook=collections.OrderedDict)
d["components"][0]["checked"]["manual_jobs"]["mockryx-drill"] = ""
json.dump(d, open(p, "w"), indent=2)')" \
	"gives no reason"

run_case "delegation-off-by-default: no vouchryx service left to judge" fail \
	'./scripts/delegation-off-by-default.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = s.index("  vouchryx:")
j = s.index("\n  # ---- money: the control API")
assert i < j
open("compose.yaml", "w").write(s[:i] + s[j:])')" \
	"measured nothing about it"

run_case "delegation-key-not-printed: VOUCHRYX_REVOKE_KEYS is gone from install.sh" fail \
	'./scripts/delegation-key-not-printed.sh' \
	"$(py 'edit("install.sh", "add_env_default VOUCHRYX_REVOKE_KEYS \"$(gen 40)\"\n", "")')" \
	"measured nothing"

run_case "delegation-key-reused-on-rerun: both anchors are gone" fail \
	'./scripts/delegation-key-reused-on-rerun.sh' \
	"$(py 'edit("install.sh", "add_env_default VOUCHRYX_REVOKE_KEYS \"$(gen 40)\"", "VOUCHRYX_REVOKE_KEYS_LINE_REMOVED=1")')" \
	"measured NOTHING"

run_case "typed-data-mode: the typed-mode block is gone" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("install.sh", "# typed-mode: begin\n", "# typed-mode: start\n")')" \
	"measured nothing about the typed data mode"

run_case "typed-data-mode: install.sh passes no typed profile at all" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 's = open("install.sh").read()
assert "--profile typed" in s
open("install.sh", "w").write(s.replace("--profile typed", "--profile other"))')" \
	"measured nothing about how it is gated"

run_case "typed-data-mode: no typryx service left to read" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 'edit("compose.yaml", "  typryx:\n    <<: [*restart, *baseline]", "  typryz:\n    <<: [*restart, *baseline]")
edit("compose.yaml", "      typryx:\n        condition: service_started", "      typryz:\n        condition: service_started")')" \
	"so this measured nothing"

run_case "typed-data-mode: compose names no typryx image to read a pin from" fail \
	'./scripts/typed-data-mode.sh' \
	"$(py 's = open("compose.yaml").read()
a = "image: ${TYPRYX_IMAGE:-ghcr.io/taipanbox/typryx:v0.7.2@sha256:fff4a5e71df601422797615179747e08c486db74aa3039c9d34821429b0b8f0f}"
assert s.count(a) == 2, "expected the typryx service and the risk-signal proxy to name the image"
open("compose.yaml", "w").write(s.replace(a, "image: ${TYPRYX_IMAGE:-registry.invalid/typryx}"))')" \
	"names no ghcr.io/taipanbox/typryx"

echo
echo "=== the FinOps console (invariant 24): an add-on that leaves the core unchanged ==="

# A profile line alone holds none of the three things this add-on promises:
# that a box which never enables it runs what it ran without it, that as
# shipped it cannot spend, and that it can write exactly one file on the bus.
run_case "finops: the console leaves its profile" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    profiles: [\"finops\"]\n    image: ${COSTCREW_IMAGE", "    image: ${COSTCREW_IMAGE")')" \
	"is not behind"

run_case "finops: the one-shot leaves its profile" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "  costcrew-init:\n    profiles: [\"finops\"]\n", "  costcrew-init:\n")')" \
	"is not behind"

run_case "finops: a second profile starts the console too" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    profiles: [\"finops\"]\n    image: ${COSTCREW_IMAGE", "    profiles: [\"finops\", \"routines\"]\n    image: ${COSTCREW_IMAGE")')" \
	"is not behind"

# The easy excuse to touch the core: one volume mounted in the one-shot every
# install runs.
run_case "finops: init-volumes learns the add-on" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - checkpoints:/vol/checkpoints\n    restart: \"no\"", "      - checkpoints:/vol/checkpoints\n      - costcrewdata:/vol/costcrew\n    restart: \"no\"")')" \
	"names the add-on"

run_case "finops: a core service waits for the console" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - heraldyxstate:/var/lib/stack/heraldyx\n    depends_on:\n      init-volumes:\n        condition: service_completed_successfully\n", "      - heraldyxstate:/var/lib/stack/heraldyx\n    depends_on:\n      init-volumes:\n        condition: service_completed_successfully\n      costcrew:\n        condition: service_started\n")')" \
	"names the add-on"

# The half of the opt-in that lives in install.sh, and the case the task named:
# an install that passes the profile starts the console on every box.
run_case "finops: install.sh passes the profile" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'edit("install.sh", "say \"pulling published images\"", "say \"pulling images\" --profile finops")')" \
	"An optional add-on an install starts is not one"

run_case "finops: install.sh passes the profile (the add-on gate)" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("install.sh", "say \"pulling published images\"", "say \"pulling images\" --profile finops")')" \
	"an install must not know about it"

run_case "finops: install.sh switches the profile on by environment" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'edit("install.sh", "export DEBIAN_FRONTEND=noninteractive\n", "export DEBIAN_FRONTEND=noninteractive\nexport COMPOSE_PROFILES=finops\n")')" \
	"sets COMPOSE_PROFILES"

run_case "finops: install.sh names the console" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("install.sh", "say \"starting the stack\"", "say \"starting the stack and costcrew\"")')" \
	"names the add-on"

# It cannot spend as shipped. A gateway is the operator's decision.
run_case "finops: the console is given a gateway" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - -data\n      - /var/lib/costcrew\n", "      - -data\n      - /var/lib/costcrew\n      - -gateway\n      - http://tokenfuse-gateway:4100\n")')" \
	"the console would be able to spend"

run_case "finops: the console is given a gateway by environment" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    ports:\n      - \"127.0.0.1:8321:8321\"\n", "    environment:\n      COSTCREW_GATEWAY: http://tokenfuse-gateway:4100\n    ports:\n      - \"127.0.0.1:8321:8321\"\n")')" \
	"the console would be able to spend"

# The wiring that fails silently.
run_case "finops: its stream is named for something else" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - -stack-events\n      - /var/lib/stack/events/costcrew.ndjson\n", "      - -stack-events\n      - /var/lib/stack/events/finops.ndjson\n")')" \
	"must be named costcrew.ndjson"

run_case "finops: passports come without an owner" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - -stack-owner\n      - ${COSTCREW_OWNER:-${ALERT_TO:-}}\n", "")')" \
	"come as a pair"

run_case "finops: the host is not the record plane's trust domain" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - -stack-host\n      - ${RECORD_TRUST_DOMAIN:-set-me.invalid}\n", "      - -stack-host\n      - costcrew.local\n")')" \
	"not RECORD_TRUST_DOMAIN"

run_case "finops: its passports go outside its data volume" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - /var/lib/costcrew/passports\n", "      - /tmp/passports\n")')" \
	"outside its data volume"

# Its account is its containment.
run_case "finops: the console joins the bus group" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    user: \"10003:10003\"\n    # The image", "    user: \"10003:10001\"\n    # The image")')" \
	"is the bus group"

run_case "finops: the console takes a plane's uid" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    user: \"10003:10003\"\n    # The image", "    user: \"65532:10003\"\n    # The image")')" \
	"belongs to a plane that writes the bus"

run_case "finops: the console runs as root" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    user: \"10003:10003\"\n    # The image", "    user: \"0:0\"\n    # The image")')" \
	"root writes anything on the bus"

run_case "finops: the console gets a group_add" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    user: \"10003:10003\"\n    # The image", "    user: \"10003:10003\"\n    group_add:\n      - \"10001\"\n    # The image")')" \
	"has group_add"

run_case "finops: its root filesystem becomes writable" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    read_only: true\n    cap_drop:\n      - ALL\n    security_opt:\n      - no-new-privileges:true\n    depends_on:\n      costcrew-init:", "    cap_drop:\n      - ALL\n    security_opt:\n      - no-new-privileges:true\n    depends_on:\n      costcrew-init:")')" \
	"root filesystem is not read_only"

run_case "finops: its image is unpinned" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/costcrew:v0.15.0@sha256:97083ee11c8d095dcad14aaf23ec17d6011dd416a3bc718f8a760568ebb76f2e}", "ghcr.io/taipanbox/costcrew:latest}")')" \
	"is not the pinned"

run_case "finops: it is published on every address" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - \"127.0.0.1:8321:8321\"", "      - \"8321:8321\"")')" \
	"reached on loopback only"

run_case "finops: it is published on the gateway's bind variable" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - \"127.0.0.1:8321:8321\"", "      - \"${GATEWAY_BIND:-127.0.0.1}:8321:8321\"")')" \
	"reached on loopback only"

# The one-shot prepares exactly its stream and its volume.
run_case "finops: its stream is no longer created" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "        [ -e /vol/events/costcrew.ndjson ] || : > /vol/events/costcrew.ndjson\n", "")')" \
	"does not create costcrew.ndjson"

run_case "finops: its stream is given to another uid" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "chown 10003:10001 /vol/events/costcrew.ndjson", "chown 10001:10001 /vol/events/costcrew.ndjson")')" \
	"gives costcrew.ndjson to 10001:10001"

run_case "finops: its stream becomes group-writable" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "chmod 0640 /vol/events/costcrew.ndjson", "chmod 0664 /vol/events/costcrew.ndjson")')" \
	"writable by group or other"

run_case "finops: its stream cannot be read by the chain verifier" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "chmod 0640 /vol/events/costcrew.ndjson", "chmod 0600 /vol/events/costcrew.ndjson")')" \
	"not readable by other"

run_case "finops: its data volume has no owner" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "        own 10003:10003 /vol/costcrew; chmod 0750 /vol/costcrew\n", "")')" \
	"does not chown /vol/costcrew"

run_case "finops: the one-shot stops waiting for init-volumes" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    restart: \"no\"\n    depends_on:\n      init-volumes:\n        condition: service_completed_successfully\n\n  costcrew:", "    restart: \"no\"\n\n  costcrew:")')" \
	"does not wait for init-volumes"

run_case "finops: the console stops waiting for its one-shot" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    depends_on:\n      costcrew-init:\n        condition: service_completed_successfully\n", "")')" \
	"waits for no one-shot"

run_case "finops: no console left to judge" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "${COSTCREW_IMAGE:-ghcr.io/taipanbox/costcrew:v0.15.0@sha256:97083ee11c8d095dcad14aaf23ec17d6011dd416a3bc718f8a760568ebb76f2e}", "${COSTCREW_IMAGE:-registry.invalid/costcrew}")')" \
	"measured NOTHING about the FinOps console"

# The rendering half: text a parser accepts and compose does not.
run_case "finops: compose refuses what the text read as fine" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    ports:\n      - \"127.0.0.1:8321:8321\"\n", "    bogus_key: 1\n    ports:\n      - \"127.0.0.1:8321:8321\"\n")')" \
	"docker compose config failed"

# The inventory half, in the manifest.
run_case "manifest-is-true: an add-on service stops sitting behind a profile" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'edit("compose.yaml", "  costcrew-init:\n    profiles: [\"finops\"]\n", "  costcrew-init:\n")')" \
	"sits behind no profile"

run_case "manifest-is-true: an add-on service with no reason beside it" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'import json, collections
p = "components.json"
d = json.load(open(p), object_pairs_hook=collections.OrderedDict)
d["components"][0]["checked"]["optional_addons"]["costcrew"] = ""
json.dump(d, open(p, "w"), indent=2)')" \
	"gives no reason"

run_case "manifest-is-true: the add-on list is emptied" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'import json, collections
p = "components.json"
d = json.load(open(p), object_pairs_hook=collections.OrderedDict)
d["components"][0]["checked"]["optional_addons"] = {}
json.dump(d, open(p, "w"), indent=2)')" \
	"measured NOTHING about what no install may start"

# The bus gates see the add-on's preparer as a preparer, and still judge it.
run_case "bus-has-a-writer: the add-on's data volume is prepared by nobody" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "        own 10003:10003 /vol/costcrew; chmod 0750 /vol/costcrew\n", "")')" \
	"no chown line there names /vol/costcrew"

run_case "bus-has-a-writer: the add-on's stream is given to no one it runs as" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "chown 10003:10001 /vol/events/costcrew.ndjson", "chown 10001:10001 /vol/events/costcrew.ndjson")')" \
	"neither the uid nor the gid matches"

# The genaryx console's user is pinned (2026-11-12), so gate B judges its volumes: its state volume is
# re-owned by init-volumes, and the wg container's socket group is the console's gid.
run_case "bus-has-a-writer: the console's state volume is not re-owned" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "        own 10001:10001 /vol/consolestate\n", "")')" \
	"no chown line there names /vol/consolestate"

run_case "bus-has-a-writer: the wg socket's group is not the console's" fail \
	'./scripts/bus-has-a-writer.sh' \
	"$(py 'edit("compose.yaml", "      WG_SOCKET_GID: \"10001\"\n", "      WG_SOCKET_GID: \"20030\"\n")')" \
	"not 10001: it cannot reach the socket"

run_case "bus-names: the console writes a stream no reader knows" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "      - -stack-events\n      - /var/lib/stack/events/costcrew.ndjson\n", "      - -stack-events\n      - /var/lib/stack/events/finops.ndjson\n")')" \
	"is not a stream name heraldyx"

run_case "bus-names: the console is told to write another plane's file" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "      - -stack-events\n      - /var/lib/stack/events/costcrew.ndjson\n", "      - -stack-events\n      - /var/lib/stack/events/wardryx.ndjson\n")')" \
	"refuse every line of it"

# A read-only root needs a writable temp: without one SQLite cannot VACUUM
# (disk I/O error 6410), found by the v0.4.0 pin (#93).
run_case "finops: the console loses its writable temp" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    tmpfs:\n      - /tmp:size=128m\n", "")')" \
	"nothing writable is mounted at /tmp"

run_case "finops: its temp has no size limit" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - /tmp:size=128m\n", "      - /tmp\n")')" \
	"has no size= limit"

run_case "finops: TMPDIR points into the read-only root" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    tmpfs:\n      - /tmp:size=128m\n", "    environment:\n      TMPDIR: /var/tmp\n")')" \
	"nothing writable is mounted at /var/tmp (TMPDIR)"

# ...and what none of them may mind.
run_case "finops: the owner default changes" pass \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "${COSTCREW_OWNER:-${ALERT_TO:-}}", "${COSTCREW_OWNER:-${ALERT_TO:-nobody}}")')"

run_case "finops: the pinned tag moves" pass \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/costcrew:v0.15.0@sha256:97083ee11c8d095dcad14aaf23ec17d6011dd416a3bc718f8a760568ebb76f2e}", "ghcr.io/taipanbox/costcrew:v0.6.1}")')"

run_case "finops: the loopback port moves" pass \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - \"127.0.0.1:8321:8321\"", "      - \"127.0.0.1:18321:8321\"")')"

run_case "finops: a comment in the core mentions the console" pass \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "  # Kubernetes has `fsGroup` for exactly this", "  # costcrew is not here; Kubernetes has `fsGroup` for exactly this")')"

run_case "finops: TMPDIR inside its data volume instead of a tmpfs" pass \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "    tmpfs:\n      - /tmp:size=128m\n", ""); edit("compose.yaml", "      COSTCREW_FOCUS_DIR_BEDROCK: /var/lib/stack/focus/gateway-bedrock\n", "      COSTCREW_FOCUS_DIR_BEDROCK: /var/lib/stack/focus/gateway-bedrock\n      TMPDIR: /var/lib/costcrew\n")')"

run_case "finops: the temp size changes" pass \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("compose.yaml", "      - /tmp:size=128m\n", "      - /tmp:size=256m\n")')"

# invariant 25: a public repository carries no quote of the owner, no owner
# provenance marker and no attribution by name. Every planted string is built
# from pieces, so this file never trips the gate it tests.
run_case "no-owner-quotes: an owner provenance marker" fail \
	'./scripts/no-owner-quotes.sh' \
	"$(py 'open("README.md", "a").write("\n`@" + "yur" + "ii 2026-10-08`: keep it.\n")')" \
	"the owner's provenance marker"

run_case "no-owner-quotes: a quote in Ukrainian" fail \
	'./scripts/no-owner-quotes.sh' \
	"$(py 'open("CLAUDE.md", "a").write("\n\"\u0440\u043e\u0431\u0438 \u0432\u0441\u0435\"\n")')" \
	"Cyrillic text"

run_case "no-owner-quotes: a quote in guillemets" fail \
	'./scripts/no-owner-quotes.sh' \
	"$(py 'open("compose.yaml", "a").write("\n# \u00abdo it all\u00bb\n")')" \
	"a guillemet"

run_case "no-owner-quotes: an attribution by name" fail \
	'./scripts/no-owner-quotes.sh' \
	"$(py 'open("install.sh", "a").write("\n# " + "Yur" + "ii asked for this.\n")')" \
	"the owner's name outside a copyright or author line"

# A hook runs with GIT_DIR set to the repository being pushed, and neither
# `git -C` nor a change of directory clears it: `git init` would reinitialise
# that repository instead of "$d", and the gate's own `git ls-files` would list
# its files, so the case would pass and read TOOTHLESS. Both calls drop the
# three variables git exports into a hook (estate-gates C9).
run_case "no-owner-quotes: no tracked text file to judge" fail_env \
	'd="$(mktemp -d)" && env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE git -C "$d" init -q && mkdir "$d/scripts" && cp scripts/no-owner-quotes.sh "$d/scripts/" && env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE "$d/scripts/no-owner-quotes.sh"' \
	"$(py 'pass')" \
	"measured NOTHING"

run_case "no-owner-quotes: the owner as copyright holder" pass \
	'./scripts/no-owner-quotes.sh' \
	"$(py 'open("LICENSE", "a").write("\nCopyright 2026 " + "Yur" + "ii Kost" + "iuk\n")')"

run_case "no-owner-quotes: a decision recorded as @decided and a paraphrase" pass \
	'./scripts/no-owner-quotes.sh' \
	"$(py 'open("README.md", "a").write("\n`@decided 2026-10-08`: the console keeps a writable temp.\n")')"

# invariant 98: CLAUDE.md lists the invariants, docs/invariants/ holds their text.
# The planted citation is assembled, so this file never trips the gate it tests.
run_case "invariants-are-indexed: a text no line of CLAUDE.md names" fail \
	'./scripts/invariants-are-indexed.sh' \
	"$(py 'edit("CLAUDE.md", [l for l in open("CLAUDE.md") if l.startswith("- 2 ")][0], "")')" \
	"2.md is not listed"

run_case "invariants-are-indexed: a line with no text behind it" fail \
	'./scripts/invariants-are-indexed.sh' \
	"$(py 'l = [l for l in open("CLAUDE.md") if l.startswith("- 2 ")][0]
edit("CLAUDE.md", l, l + "- 999 A rule nobody wrote down.\n")')" \
	"999.md does not hold it"

run_case "invariants-are-indexed: one invariant listed twice" fail \
	'./scripts/invariants-are-indexed.sh' \
	"$(py 'l = [l for l in open("CLAUDE.md") if l.startswith("- 2 ")][0]
edit("CLAUDE.md", l, l + l)')" \
	"lists invariant 2 twice"

run_case "invariants-are-indexed: the title in the list is not the one in the file" fail \
	'./scripts/invariants-are-indexed.sh' \
	"$(py 'l = [l for l in open("CLAUDE.md") if l.startswith("- 2 ")][0]
edit("CLAUDE.md", l, l.replace("from empty", "starting empty"))')" \
	"the title of invariant 2 differs"

run_case "invariants-are-indexed: a text that opens with another number" fail \
	'./scripts/invariants-are-indexed.sh' \
	"$(py 'edit("docs/invariants/2.md", "2. **", "3. **")')" \
	"2.md does not open with"

run_case "invariants-are-indexed: a citation of an invariant nobody wrote" fail \
	'./scripts/invariants-are-indexed.sh' \
	"$(py 'open("README.md", "a").write("\nSee CLAUDE" + ".md invariant 999.\n")')" \
	"which does not exist"

run_case "invariants-are-indexed: CLAUDE.md over its ceiling" fail \
	'./scripts/invariants-are-indexed.sh' \
	"$(py 'open("CLAUDE.md", "a").write("\n" + "a long rule " * 3400 + "\n")')" \
	"over its ceiling"

run_case "invariants-are-indexed: the list is gone, so nothing is measured" fail \
	'./scripts/invariants-are-indexed.sh' \
	"$(py 'edit("CLAUDE.md", "\n## Invariants\n", "\n## Rules\n")')" \
	"measured nothing"

run_case "invariants-are-indexed: a title reworded in both places" pass \
	'./scripts/invariants-are-indexed.sh' \
	"$(py 'edit("CLAUDE.md", "from empty", "starting empty")
edit("docs/invariants/2.md", "from empty", "starting empty")')"

# Rewording a comment, or adding a statement after the call, changes nothing the
# gate is about.
run_case "bind-is-honoured: an empty bind in .env is no address" fail \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "  GATEWAY_BIND=\"${GATEWAY_BIND:-127.0.0.1}\"\n", "")')" \
	"for GATEWAY_BIND=,"

run_case "bind-is-honoured: the probe function's comment is reworded" pass \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "# A function, called again after every", "# It is a function, called again after every")')"

run_case "bind-is-honoured: another statement follows the probe call" pass \
	'./scripts/bind-is-honoured.sh' \
	"$(py 'edit("install.sh", "# gateway-probe: end\ngateway_probe_resolve\n", "# gateway-probe: end\ngateway_probe_resolve\n: the probe is set\n")')"

# A longer wait between a check_log's tries is a tuning, not a change of what it
# reports.
run_case "checks-survive-a-closed-pipe: the retry count changes" pass \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "local left=10", "local left=12")')"

# A check that reads no log and pipes nothing is outside this gate's subject.
run_case "checks-survive-a-closed-pipe: a check that reads no log is added" pass \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "check \"cloud answers inside\"", "check \"extra: nothing to read\" \"true\"\ncheck \"cloud answers inside\"")')"

# Matching without regard to case still finds the line and still misses its absence.
run_case "checks-survive-a-closed-pipe: a log check matches case-insensitively" pass \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "grep -q \x27NDJSON export enabled\x27", "grep -qi \x27NDJSON export enabled\x27")')"

run_case "checks-survive-a-closed-pipe: a comment is added inside the helpers" pass \
	'./scripts/checks-survive-a-closed-pipe.sh' \
	"$(py 'edit("install.sh", "# check-helpers: begin\n", "# check-helpers: begin\n# a comment that changes no behaviour\n")')"

# A message that names the file reads nothing.
run_case "gen-is-bounded: a message names /dev/urandom" pass \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("install.sh", "# gen: end\n", "# gen: end\nnote \"secrets are minted from /dev/urandom, 4096 bytes at a time\"\n")')"

run_case "gen-is-bounded: a comment names the unbounded idiom" pass \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("install.sh", "# gen: begin\n", "# gen: begin\n# never: tr -dc A-Za-z0-9 </dev/urandom | head -c N\n")')"

run_case "gen-is-bounded: the read gets larger" pass \
	'./scripts/gen-is-bounded.sh' \
	"$(py 'edit("install.sh", "v=\"$(head -c 4096 /dev/urandom |", "v=\"$(head -c 8192 /dev/urandom |")')"

run_case "felyx-through-the-gateway: the closing report's note is reworded" pass \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "calls this gateway too. GENARYX_COPILOT_FUSE_KEY is", "also calls this gateway. GENARYX_COPILOT_FUSE_KEY is")')"

# status: `./install.sh status` checks the installed stack and changes nothing
# (scripts/status-is-read-only.sh). Each fault is one way status could stop being a read.
run_case "status-is-read-only: status brings the stack up first" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "  status_facts\n  printf '"'"'status of the stack", "  status_facts\n  \"${COMPOSE[@]}\" up -d >/dev/null 2>&1 || true\n  printf '"'"'status of the stack")')" \
	"changed the stack"

run_case "status-is-read-only: status issues the first device" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "  status_facts\n  printf '"'"'status of the stack", "  status_facts\n  \"${COMPOSE[@]}\" exec -T console /usr/local/bin/genaryx-web issue-device >/dev/null 2>&1 || true\n  printf '"'"'status of the stack")')" \
	"changed the stack"

run_case "status-is-read-only: status runs the package step" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "  status_facts\n  printf '"'"'status of the stack", "  status_facts\n  apt-get install -y -qq jq >/dev/null 2>&1 || true\n  printf '"'"'status of the stack")')" \
	"changed the stack"

run_case "status-is-read-only: a write probe runs in status" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "install_only check \"chain verifier can write its own stream\"", "check \"chain verifier can write its own stream\"")')" \
	"changed the stack"

run_case "status-is-read-only: a refused metered call is sent by status" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "install_only check \"client keys: a call with no key is refused\"", "check \"client keys: a call with no key is refused\"")')" \
	"changed the stack"

run_case "status-is-read-only: status runs on a directory with no .env" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "  [ -f \"$STACK_DIR/.env\" ] || cannot_measure \"nothing is installed", "  true || cannot_measure \"nothing is installed")')" \
	"did not say that nothing is installed"

run_case "status-is-read-only: the status entry point is gone" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "if [ \"${1:-}\" = status ]; then status_main; fi", "# no status entry point")')" \
	"no status entry point"

run_case "status-is-read-only: the verdict line is reworded" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "printf '"'"'\\nevery check passed\\n'"'"'; exit 0", "printf '"'"'\\nall fine\\n'"'"'; exit 0")')" \
	"does not print the success verdict"

run_case "status-is-read-only: a comment in the status block is reworded" pass \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "# check. No package, image, container or file is touched;", "# check. Nothing on the box is touched;")')"

run_case "status-is-read-only: a comment in the shared check list is reworded" pass \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "# every check the verification runs, in the order it runs them.", "# every check the verification runs, in the order they run.")')"

run_case "status-is-read-only: status pulls an image" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "  status_facts\n  printf '"'"'status of the stack", "  status_facts\n  docker pull busybox:1.36 >/dev/null 2>&1 || true\n  printf '"'"'status of the stack")')" \
	"changed the stack"

run_case "status-is-read-only: status runs cosign" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "  status_facts\n  printf '"'"'status of the stack", "  status_facts\n  cosign verify busybox:1.36 >/dev/null 2>&1 || true\n  printf '"'"'status of the stack")')" \
	"changed the stack"

run_case "status-is-read-only: an empty directory ends 1" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "|| cannot_measure \"nothing is installed", "|| die \"nothing is installed")')" \
	"status on an empty directory exited 1, not 2"

run_case "status-is-read-only: a Docker that does not answer ends 1" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "|| cannot_measure \"Docker on this box did not answer", "|| die \"Docker on this box did not answer")')" \
	"status with a Docker that does not answer exited 1, not 2"

run_case "status-is-read-only: nobody asks whether Docker answers" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "  docker version --format '"'"'{{.Server.Version}}'"'"' >/dev/null 2>&1 \\\n", "  true \\\n")')" \
	"printed a check line about a box it could not read"

run_case "status-is-read-only: a missing network ends 1" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "  [ \"${STATUS:-0}\" != 1 ] || cannot_measure \"network $NET is missing", "  true || cannot_measure \"network $NET is missing")')" \
	"status with the stack's network gone exited 1, not 2"

run_case "status-is-read-only: the drift check's reads are not reached" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "when it looks.\nrunning_images\n", "when it looks.\n")')" \
	"so the drift check was not measured here"

# Every function status calls is defined before it runs (scripts/status-calls-only-what-is-defined.sh,
# CLAUDE.md invariant 96). The first two are the fault as it shipped; the third is the same fault where
# check() hides the message, the fourth where the stub box never goes.
run_case "status-calls-only-what-is-defined: identity_env_get is defined after status again" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'import re
s = open("install.sh").read()
m = re.search(r"^identity_env_get\(\) \{.*?^\}\n", s, re.M | re.S)
assert m, "no identity_env_get"
open("install.sh", "w").write(s.replace(m[0], "", 1) + m[0])')" \
	"found no such function or command: identity_env_get"

run_case "status-calls-only-what-is-defined: client_key_secret is defined after status again" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'import re
s = open("install.sh").read()
m = re.search(r"^client_key_secret\(\) \{.*?^\}\n", s, re.M | re.S)
assert m, "no client_key_secret"
open("install.sh", "w").write(s.replace(m[0], "", 1) + m[0])')" \
	"names client_key_secret"

run_case "status-calls-only-what-is-defined: a check calls a function nobody defined, its message thrown away" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "check \"cloud answers inside\"", "check \"extra\" \"no_such_helper\"\ncheck \"cloud answers inside\"")')" \
	"found no such function or command: no_such_helper"

run_case "status-calls-only-what-is-defined: a branch the stub box does not take calls a later function" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "  if [ \"$TYPED_PLANE\" = jev ]; then\n    # Not asked on purpose", "  if [ \"$TYPED_PLANE\" = jev ]; then\n    typed_resolve\n    # Not asked on purpose")')" \
	"names typed_resolve"

run_case "status-calls-only-what-is-defined: status no longer judges the broker's callers" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "\n  broker_callers_status\n", "\n")')" \
	"invariant 75 was not checked"

run_case "status-calls-only-what-is-defined: status prints the secret of a key it judged" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "missing=\"$missing $id\"; continue", "missing=\"$missing $id $bk\"; continue")')" \
	"status printed the secret"

run_case "status-calls-only-what-is-defined: an agent-* command calls a later function" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "\n  tool_hold_put \"$agent\" \"$tools\" \"$sources\" \"$why\"\n", "\n  typed_resolve\n  tool_hold_put \"$agent\" \"$tools\" \"$sources\" \"$why\"\n")')" \
	"names typed_resolve"

run_case "status-calls-only-what-is-defined: a later function is spelled another way" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "\ncheck \"cloud answers inside\"", "\n[ \"$TYPED_PLANE\" != jev ] || later_one\ncheck \"cloud answers inside\"")
open("install.sh", "a").write("function later_one\n{\n  :\n}\n")')" \
	"names later_one"

run_case "status-calls-only-what-is-defined: a broker key the gateway lacks is not counted as a failure" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "closed tool-call check\\n\x27 \"$missing\"; fail=$((fail+1)); }", "closed tool-call check\\n\x27 \"$missing\"; }")')" \
	"the verdict does not hear them"

run_case "status-calls-only-what-is-defined: the agent-* entry point is gone" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "\ncase \"${1:-}\" in agent-allow|agent-deny|agent-list) tool_hold_main", "\ncase \"${1:-}\" in agent-allow) tool_hold_main")')" \
	"measured NOTHING about them"

run_case "status-calls-only-what-is-defined: a keys command calls a later function" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'within("install.sh", "keys_pin", "  body=\"${body%x}\"\n", "  body=\"${body%x}\"\n  typed_forget_env NONE\n")')" \
	"names typed_forget_env"

run_case "status-calls-only-what-is-defined: the keys entry point is gone" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "\nif [ \"${1:-}\" = keys ]; then keys_main", "\nif [ \"${1:-}\" = keyz ]; then keys_main")')" \
	"measured NOTHING about it"

run_case "status-calls-only-what-is-defined: the status entry point is gone" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "if [ \"${1:-}\" = status ]; then status_main; fi", ":")')" \
	"measured NOTHING"

run_case "status-calls-only-what-is-defined: the list of checks has another name" fail \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit_all("install.sh", "stack_checks", "box_checks")')" \
	"measured NOTHING"

run_case "status-calls-only-what-is-defined: a comment in the check list names a later function" pass \
	'./scripts/status-calls-only-what-is-defined.sh' \
	"$(py 'edit("install.sh", "\nstack_checks() {\n", "\nstack_checks() {\n# typed_resolve is install only\n")')"

# The drift check in status (scripts/status-reads-what-runs.sh, CLAUDE.md invariant 67). Each fault
# is a way of reading green on a box that has moved, or of turning "could not read it" into a pass.
run_case "status-reads-what-runs: the line no longer names the pin" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "      detail=\"$(drift_short \"$drift_runs\")  pin $(drift_short \"$drift_digest\")  $drift_src\"\n      if", "      detail=\"$(drift_short \"$drift_runs\")  $drift_src\"\n      if")')" \
	"is not named with the digest it runs, the pin and where the pin came from"

run_case "status-reads-what-runs: the install does not run the drift check" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "when it looks.\nrunning_images\n", "when it looks.\n")')" \
	"stack_checks calls running_images 0 time(s)"

run_case "status-reads-what-runs: the name of the container is read instead of its image" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "|{{.Name}}|{{.Image}}|", "|{{.Name}}|{{.Config.Image}}|")
edit("install.sh", "  local pin=\"$1\" id=\"$2\" repo known r\n", "  local pin=\"$1\" id=\"$2\" repo known r\n  if [ \"$id\" = \"$pin\" ]; then drift_verdict=same; drift_digest=\"${pin##*@}\"; drift_runs=\"$drift_digest\"; return 0; fi\n")')" \
	"a container off its pin does not fail with both digests named"

run_case "status-reads-what-runs: a difference does not fail" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    differs)\n      label=FAIL\n", "    differs)\n      label=ok\n")')" \
	"a container off its pin does not fail with both digests named"

run_case "status-reads-what-runs: a digest in any repository is taken for the pin" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    [ \"$(drift_repo \"$r\")\" = \"$repo\" ] || continue\n", "")')" \
	"a digest known only under another repository reads as the pin"

run_case "status-reads-what-runs: an image whose record is gone reads as nothing wrong" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    gone)\n      label=FAIL\n", "    gone)\n      label=ok\n")')" \
	"a container whose image record is gone"

run_case "status-reads-what-runs: only .Image is compared" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  for r in $known; do\n    [ \"$(drift_repo \"$r\")\" = \"$repo\" ] || continue\n", "  for r in \"\"; do\n    continue\n")')" \
	"a box on its pins failed"

run_case "status-reads-what-runs: only RepoDigests is compared" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  if [ \"$id\" = \"$drift_digest\" ]; then\n", "  if false; then\n")')" \
	"a container whose .Image is the pin"

run_case "status-reads-what-runs: only the first RepoDigest is compared" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    [ \"$drift_runs\" != \"$id\" ] || drift_runs=\"${r##*@}\"\n  done\n", "    [ \"$drift_runs\" != \"$id\" ] || drift_runs=\"${r##*@}\"\n    break\n  done\n")')" \
	"only the first RepoDigest was compared"

run_case "status-reads-what-runs: an override reads as the pin" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  if [ \"$2\" = \"$drift_default\" ]; then\n    drift_src=compose\n", "  if true; then\n    drift_src=compose\n")')" \
	"an image set in .env is not shown as an override"

run_case "status-reads-what-runs: an override with no digest passes" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    nodigest)\n      label=FAIL\n", "    nodigest)\n      label=note\n")')" \
	"an override with no digest, pulled from a registry, is not refused"

run_case "status-reads-what-runs: an image built here fails" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    built)\n      label=note\n", "    built)\n      label=FAIL\n")')" \
	"an image built here is not named as built here"

run_case "status-reads-what-runs: a local image under a digest pin reads as built here" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "|| drift_verdict=unregistered\n", "|| drift_verdict=built\n")')" \
	"an image with no registry digest under a digest pin reads as built here and passes"

run_case "status-reads-what-runs: a one-shot's exit code is ignored" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  [ \"$6\" != exited ] || shown=\"exited $7\"\n", "  [ \"$6\" != exited ] || shown=\"exited 0\"\n")')" \
	"a one-shot that ended 1 does not fail"

run_case "status-reads-what-runs: a restarting container passes" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    running|exited\\ 0) ;;\n    *) label=FAIL ;;\n", "    running|restarting|exited\\ 0) ;;\n    *) label=FAIL ;;\n")')" \
	"a restarting container does not name its state and its digest"

run_case "status-reads-what-runs: a stopped core service passes" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "drift_tally FAIL \"$1\" \"$shown\" \"compose.yaml keeps this running", "drift_tally skip \"$1\" \"$shown\" \"compose.yaml keeps this running")')" \
	"a service compose keeps running reads as fine after it stopped"

run_case "status-reads-what-runs: a profile that is off is not said" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "\"not started, profile $2 is off\"", "\"not started\"")')" \
	"a service whose profile is off is not skipped and said so"

run_case "status-reads-what-runs: a skipped service counts as a match" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    skip) drift_skipped=$((drift_skipped + 1)) ;;\n", "    skip) drift_skipped=$((drift_skipped + 1)); drift_matched=$((drift_matched + 1)) ;;\n")')" \
	"a run that compared nothing reads as a pass"

run_case "status-reads-what-runs: an operator's stopped profile fails" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  elif drift_operator_only \"$3\"; then\n", "  elif false; then\n")')" \
	"a stopped service of an operator-started profile is not named as stopped"

run_case "status-reads-what-runs: every profile reads as the operator's" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    case \" $PROFILES_OPERATOR \" in *\" $p \"*) ;; *) return 1 ;; esac\n  done\n}\n# Sets drift_verdict", "    :\n  done\n}\n# Sets drift_verdict")')" \
	"a stopped service of an installer-managed profile reads like an operator"

run_case "status-reads-what-runs: the networks are not read" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    for member in ${out#*|}; do\n", "    for member in ; do\n")')" \
	"a container on the stack's network with no project label is not found"

run_case "status-reads-what-runs: a labelled container compose does not declare passes" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    elif ! grep -q -- \"^$svc|\" <<<\"$pins\"; then\n", "    elif false; then\n")')" \
	"a container of this project that compose.yaml does not declare is not found"

run_case "status-reads-what-runs: a throwaway is reported after it has left" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "      [ -n \"$state\" ] || continue\n      if ! grep -qxF -- \"$name\" <<<\"$guests\"; then\n", "      if ! grep -qxF -- \"$name\" <<<\"$guests\"; then\n")')" \
	"a container gone by the second read is reported"

run_case "status-reads-what-runs: a compose that will not render reads as nothing wrong" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    drift_cannot \"compose could not resolve compose.yaml, so there is no pin to compare with\"\n    return 0\n", "    return 0\n")')" \
	"a Docker that does not answer is not named"

run_case "status-reads-what-runs: zero containers reads as nothing wrong" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    drift_cannot \"Docker has no container of project $project\"\n    return 0\n", "    return 0\n")')" \
	"zero containers is not named as nothing measured"

run_case "status-reads-what-runs: could not measure ends 0" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "\"$unmeasured\"; exit 2; fi", "\"$unmeasured\"; exit 0; fi")')" \
	"nothing failed, one check could not measure, and status ended 0, not 2"

run_case "status-reads-what-runs: an install ignores could not measure" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  if [ \"${STATUS:-0}\" = 1 ]; then unmeasured=$((unmeasured + 1)); else fail=$((fail + 1)); fi\n", "  unmeasured=$((unmeasured + 1))\n")')" \
	"an install that could not measure counts it as a failed check"

run_case "status-reads-what-runs: the limit line is gone" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "and a person with root on this box can change either side.", "and they agree.")')" \
	"the run does not say in one line what this cannot tell"

run_case "status-reads-what-runs: a line claims more than a drift check says" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "drift check: %s on their pin, %s failed", "drift check: %s verified, %s failed")')" \
	"the output claims more than a drift check can say"

run_case "status-reads-what-runs: the README claims more than a drift check says" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("docs/status-command.md", "### The drift check\n", "### The drift check\n\nEvery image here is verified.\n")')" \
	"the README's status section claims more than a drift check can say"

run_case "status-reads-what-runs: the README does not name the drift check" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit_all("docs/status-command.md", "drift check", "image report")')" \
	"the README's status section does not name the drift check"

run_case "status-reads-what-runs: the drift check pulls an image" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  drift_want=\"\"\n  if ! cfg=", "  drift_want=\"\"\n  docker pull busybox:1.36 >/dev/null 2>&1 || true\n  if ! cfg=")')" \
	"made a call that is not one of its reads"

run_case "status-reads-what-runs: the drift check runs cosign" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  drift_want=\"\"\n  if ! cfg=", "  drift_want=\"\"\n  cosign verify busybox:1.36 >/dev/null 2>&1 || true\n  if ! cfg=")')" \
	"reached for the network"

run_case "status-reads-what-runs: a comment in the block is reworded" pass \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "# That is all it finds. Its word is", "# Nothing more. Its word is")')"

run_case "status-reads-what-runs: a column is widened" pass \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "%-25s %-12s %s", "%-27s %-14s %s")')"

run_case "status-reads-what-runs: the block is gone" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "# running-images: begin\n", "# running images\n")')" \
	"measured NOTHING"

run_case "status-reads-what-runs: the function is gone" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "running_images() {\n", "running_images_now() {\n")')" \
	"measured NOTHING"

run_case "status-reads-what-runs: the profile table is gone" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "# profile-table: begin\n", "# profile table\n")')" \
	"measured NOTHING"

run_case "status-reads-what-runs: compose.yaml has no services" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("compose.yaml", "\nservices:\n", "\nservicez:\n")')" \
	"measured NOTHING"

run_case "status-is-read-only: status prints no line from the journal" fail \
	'./scripts/status-is-read-only.sh' \
	"$(py 'edit("install.sh", "  browser_profile_status\n  journal_status\n", "  browser_profile_status\n")')" \
	"status printed no line from the install journal"

# The install journal and the rollback index (scripts/rollback-floor.sh, CLAUDE.md invariant 68).
# Each fault is a way of refusing what must pass, passing what must stop, or claiming more than it holds.
run_case "rollback-floor: a tree below the floor passes" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  elif [ -n \"$journal_floor\" ] && [ \"$STACK_ROLLBACK_INDEX\" -lt \"$journal_floor\" ]; then\n", "  elif false; then\n")')" \
	"a tree below the floor is not refused"

run_case "rollback-floor: the same index is refused" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "[ \"$STACK_ROLLBACK_INDEX\" -lt \"$journal_floor\" ]", "[ \"$STACK_ROLLBACK_INDEX\" -le \"$journal_floor\" ]")')" \
	"a tree of the same index is refused"

run_case "rollback-floor: the indices are compared as strings" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "[ \"$STACK_ROLLBACK_INDEX\" -lt \"$journal_floor\" ]", "[[ \"$STACK_ROLLBACK_INDEX\" < \"$journal_floor\" ]]")')" \
	"10 is above 9 and was refused"

run_case "rollback-floor: the floor is taken as a string" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "[ \"${BASH_REMATCH[3]}\" -gt \"$journal_floor\" ]", "[[ \"${BASH_REMATCH[3]}\" > \"$journal_floor\" ]]")')" \
	"the floor stayed 9 after a good run at 10"

run_case "rollback-floor: the floor moves from an attempt" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "      good)\n        journal_good=", "      good|attempt)\n        journal_good=")')" \
	"an attempt that never ended well moved the floor"

run_case "rollback-floor: a failed run writes a good line" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  if [ \"$fail\" -eq 0 ]; then\n    line=\"$(journal_entry good)\"", "  if true; then\n    line=\"$(journal_entry good)\"")')" \
	"a run with a failed check recorded a good end"

run_case "rollback-floor: a good run writes no good line" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "    line=\"$(journal_entry good)\"\n", "    line=\"$(journal_entry attempt)\"\n")')" \
	"a run with no failed check does not record a good end"

run_case "rollback-floor: the end of the run is written before the checks" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "EXPLAINED=1\njournal_end\n", "EXPLAINED=1\n")
edit("install.sh", "stack_checks                                 # the checks", "journal_end\nstack_checks                                 # the checks")')" \
	"the journal's last line is written before the checks ran"

run_case "rollback-floor: the override needs no reason" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  rollback_reason_ok \"${ROLLBACK_REASON:-}\" \\\n", "  true \\\n")')" \
	"a blank reason passed"

run_case "rollback-floor: the reason is not kept" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "\"$(journal_entry rollback) reason=\\\"$rollback_reason\\\"\"", "\"$(journal_entry rollback)\"")')" \
	"the reason is not in the journal"

run_case "rollback-floor: a flag other than 1 opens the way" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  if [ \"${ALLOW_ROLLBACK:-}\" != 1 ]; then\n    die \"$why", "  if [ -z \"${ALLOW_ROLLBACK:-}\" ]; then\n    die \"$why")')" \
	"ALLOW_ROLLBACK=yes turned the refusal off"

run_case "rollback-floor: a reason can forge a run" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "    *[[:cntrl:]]*|", "    ")')" \
	"a reason holding a new line that forges a run went into the journal"

run_case "rollback-floor: the refusal drops the way through" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "\n     ALLOW_ROLLBACK=1 ROLLBACK_REASON=", "\n     see the README, and ROLLBACK=")')" \
	"the refusal does not give the exact way through"

run_case "rollback-floor: the journal is written before the refusal" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  journal_read\n  if [ ! -e \"$JOURNAL\" ] && [ -f", "  journal_read\n  [ ! -e \"$JOURNAL\" ] || journal_append \"$(date -u +%Y-%m-%dT%H:%M:%SZ) attempt version=1 index=0 commit=x\"\n  if [ ! -e \"$JOURNAL\" ] && [ -f")')" \
	"the journal changed before the refusal"

run_case "rollback-floor: the check stands after the package step" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "\nrollback_floor_check\n\n# env-guard: begin\n", "\n\n# env-guard: begin\n")
edit("install.sh", "say \"installing docker and git\"\nexport DEBIAN_FRONTEND=noninteractive\n", "say \"installing docker and git\"\nexport DEBIAN_FRONTEND=noninteractive\napt-get update -qq\nrollback_floor_check\n")')" \
	"the floor check does not refuse early"

run_case "rollback-floor: the floor is not read again under the lock" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "keys_lock_install\nrollback_floor_check\nsecrets_install_guard\nkeys_unfinished\n", "keys_lock_install\nsecrets_install_guard\nkeys_unfinished\n")')" \
	"the run went on with the floor it read before the wait"

run_case "rollback-floor: a first install does not read the floor under the lock" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "keys_lock_install\nrollback_floor_check\nsecrets_install_guard\nif [", "keys_lock_install\nsecrets_install_guard\nif [")')" \
	"section 1 went on with the floor it read before the wait"

run_case "rollback-floor: the override is said at each reading" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'within("install.sh", "rollback_note", "return 0", "true")')" \
	"does not say once that it goes on under the override"

run_case "rollback-floor: a box with no journal is refused" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  [ -e \"$JOURNAL\" ] || return 0\n  if [ ! -f", "  [ -e \"$JOURNAL\" ] || { journal_bad=1; return 0; }\n  if [ ! -f")')" \
	"a box with no journal is refused"

run_case "rollback-floor: first seen is not written" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  if [ \"$journal_first_seen\" = 1 ]; then\n", "  if false; then\n")')" \
	"is not recorded as first seen"

run_case "rollback-floor: a line that cannot be read is skipped" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "      [ -n \"$journal_bad\" ] || journal_bad=\"$n\"\n      continue\n", "      continue\n")')" \
	"a line that cannot be read was skipped"

run_case "rollback-floor: the version of the compose file is not compared" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  if [ \"$v\" != \"$STACK_VERSION\" ]; then\n", "  if false; then\n")')" \
	"a tree whose compose file is another version: it was not refused"

run_case "rollback-floor: a tag set by hand is written as verified" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"${STACK_TREE_VERIFIED:-}\" ] && [ -n \"$1\" ] && [ -n \"$tt\" ] \\\n     && [[ \"$(cd \"$1\" && pwd -P)\" == \"$tt\"/* ]]; then", "  if [ -n \"${STACK_TREE_VERIFIED:-}\" ]; then")')" \
	"a tag set by hand was written to the journal as verified"

run_case "rollback-floor: the tree's journal replaces the box's" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'within("install.sh", "tree_copy", "  for f in $STACK_TREE_FILES; do\n", "  cp -a \"$1/.\" \"$2/\"; return\n  for f in $STACK_TREE_FILES; do\n")')" \
	"the tree's journal replaced the box's"

run_case "rollback-floor: status drops the index" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", ", commit ${BASH_REMATCH[4]}, index ${BASH_REMATCH[3]} (floor $journal_floor)\"", ", commit ${BASH_REMATCH[4]}\"")')" \
	"status does not name the index of the last good install"

run_case "rollback-floor: status drops the override" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "    override=\"${journal_override%% *}, index", "    override=\"none, index")')" \
	"status does not name the last override"

run_case "rollback-floor: status writes the journal" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  local good=\"none recorded\" override=\"none\" reason\n  journal_read\n", "  local good=\"none recorded\" override=\"none\" reason\n  journal_read\n  [ ! -e \"$JOURNAL\" ] || [ -n \"$journal_bad\" ] || journal_append \"$(date -u +%Y-%m-%dT%H:%M:%SZ) attempt version=1 index=0 commit=x\"\n")')" \
	"status wrote to the journal"

run_case "rollback-floor: the block compares versions" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  journal_first_seen=0\n", "  journal_first_seen=0\n  printf \"%s\\n\" 1.9.9 1.10.0 | sort -V >/dev/null\n")')" \
	"the block compares versions"

run_case "rollback-floor: the index comes from the environment" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'import re
s = open("install.sh").read()
n = re.subn(r"^STACK_ROLLBACK_INDEX=(\d+)$", lambda m: "STACK_ROLLBACK_INDEX=\"${STACK_ROLLBACK_INDEX:-" + m.group(1) + "}\"", s, flags=re.M)
assert n[1] == 1
open("install.sh", "w").write(n[0])')" \
	"measured NOTHING"

run_case "rollback-floor: the index is raised with no release note" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'import re
s = open("install.sh").read()
n = re.subn(r"^STACK_ROLLBACK_INDEX=(\d+)$", "STACK_ROLLBACK_INDEX=77", s, flags=re.M)
assert n[1] == 1
open("install.sh", "w").write(n[0])')" \
	"no release note has a"

run_case "rollback-floor: the index is raised with its release note" pass \
	'./scripts/rollback-floor.sh' \
	"$(py 'import re
s = open("install.sh").read()
n = re.subn(r"^STACK_ROLLBACK_INDEX=(\d+)$", "STACK_ROLLBACK_INDEX=77", s, flags=re.M)
assert n[1] == 1
open("install.sh", "w").write(n[0])
open("docs/releases/v99.0.0.md", "w").write("security: an older tree mishandles a key, rollback index 77\n")')"

run_case "rollback-floor: the README says the stack cannot be rolled back" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("docs/rollback.md", "## Going backwards by mistake: the install journal and the rollback index\n", "## Going backwards by mistake: the install journal and the rollback index\n\nThis stack cannot be rolled back.\n")')" \
	"the README claims the stack cannot be rolled back"

run_case "rollback-floor: the README stops saying it guards against mistakes" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("docs/rollback.md", "**This is a guard against mistakes, not protection against an attacker.**", "**This is not protection against an attacker.**")')" \
	"it does not say this is a guard against mistakes"

run_case "rollback-floor: the README stops naming the attacker" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("docs/rollback.md", "**This is a guard against mistakes, not protection against an attacker.**", "**This is a guard against mistakes.**")')" \
	"it does not say this is not protection against an attacker"

run_case "rollback-floor: the README stops saying the tree is not signed" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("docs/rollback.md", "and the tree is not signed: whoever", "and whoever")')" \
	"it does not say the tree is not signed"

run_case "rollback-floor: the README stops saying where the check lives" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("docs/rollback.md", "the\ncheck lives inside the tree it checks and", "the\ncheck is in the script and")')" \
	"it does not say the check lives inside the tree it checks"

run_case "rollback-floor: the README stops saying an older tree has no check" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("docs/rollback.md", "A tree older than this change has no check at all.", "An older tree behaves differently.")')" \
	"it does not say an older tree has no check at all"

run_case "rollback-floor: the README drops the image overrides" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("docs/rollback.md", "- A `*_IMAGE` line in `.env`. It moves", "- An image line. It moves")')" \
	"it does not name .env image overrides as outside this"

run_case "rollback-floor: the README drops a direct compose up" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("docs/rollback.md", "- `docker compose up` run by hand, with any compose file.", "- Compose run by hand, with any compose file.")')" \
	"it does not name a direct docker compose up as outside this"

run_case "rollback-floor: a comment in the block is reworded" pass \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "# The last thing a run does. Only a run", "# Last of all. Only a run")')"

run_case "rollback-floor: a sentence of the refusal is reworded" pass \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "Going below it can run images with known defects,", "Going below it can run images with defects,")')"

run_case "rollback-floor: the block is gone" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "# install-journal: begin\n", "# install journal\n")')" \
	"measured NOTHING"

run_case "rollback-floor: the function is gone" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "rollback_floor_check() {\n", "rollback_floor_read() {\n")')" \
	"measured NOTHING"

run_case "rollback-floor: section 1 calls nothing" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("install.sh", "  journal_begin \"$HERE\"\n", "")')" \
	"measured NOTHING"

run_case "rollback-floor: the README section is gone" fail \
	'./scripts/rollback-floor.sh' \
	"$(py 'edit("docs/rollback.md", "## Going backwards by mistake:", "## Rollback:")')" \
	"measured against NOTHING"

# scripts/version-is-one-number.sh. The numbers are read, not written here, so a release moves nothing below.
run_case "version-is-one-number: compose.yaml says another number" fail \
	'./scripts/version-is-one-number.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
n = re.subn(r"^x-stack-version: .*$", "x-stack-version: \"0.0.1\"", s, flags=re.M)
assert n[1] == 1
open("compose.yaml", "w").write(n[0])')" \
	"and compose.yaml says 0.0.1"

run_case "version-is-one-number: install.sh says another number" fail \
	'./scripts/version-is-one-number.sh' \
	"$(py 'import re
s = open("install.sh").read()
n = re.subn(r"^STACK_VERSION=.*$", "STACK_VERSION=\"0.0.1\"", s, flags=re.M)
assert n[1] == 1
open("install.sh", "w").write(n[0])')" \
	"install.sh says 0.0.1"

run_case "version-is-one-number: install.sh says it twice" fail \
	'./scripts/version-is-one-number.sh' \
	"$(py 'edit("install.sh", "\nSTACK_ROLLBACK_INDEX=", "\nSTACK_VERSION=\"0.0.1\"\nSTACK_ROLLBACK_INDEX=")')" \
	"install.sh sets STACK_VERSION 2 times"

run_case "version-is-one-number: release notes arrive with no bump" fail \
	'./scripts/version-is-one-number.sh' \
	"$(py 'open("docs/releases/v99.0.0.md", "w").write("# the next release\n")')" \
	"the newest notes are docs/releases/v99.0.0.md"

run_case "version-is-one-number: the newest notes are found as numbers" fail \
	'./scripts/version-is-one-number.sh' \
	"$(py 'open("docs/releases/v99.9.0.md", "w").write("# older\n")
open("docs/releases/v99.10.0.md", "w").write("# newer\n")')" \
	"the newest notes are docs/releases/v99.10.0.md"

run_case "version-is-one-number: a tag of another number" fail_env \
	'GITHUB_REF_TYPE=tag GITHUB_REF_NAME=v0.0.1 ./scripts/version-is-one-number.sh' \
	"$(py 'pass')" \
	"this is tag v0.0.1"

run_case "version-is-one-number: a comment beside the version is reworded" pass \
	'./scripts/version-is-one-number.sh' \
	"$(py 'edit("compose.yaml", "# The release this file belongs to,", "# The release of this file,")')"

run_case "version-is-one-number: install.sh has no version" fail \
	'./scripts/version-is-one-number.sh' \
	"$(py 'import re
s = open("install.sh").read()
n = re.subn(r"^STACK_VERSION=.*$", "", s, flags=re.M)
assert n[1] == 1
open("install.sh", "w").write(n[0])')" \
	"measured NOTHING"

run_case "version-is-one-number: compose.yaml has no version" fail \
	'./scripts/version-is-one-number.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
n = re.subn(r"^x-stack-version: .*$", "", s, flags=re.M)
assert n[1] == 1
open("compose.yaml", "w").write(n[0])')" \
	"measured NOTHING"

run_case "version-is-one-number: there are no release notes" fail \
	'./scripts/version-is-one-number.sh' \
	"$(py 'import shutil
shutil.rmtree("docs/releases")')" \
	"measured NOTHING"

run_case "status-reads-what-runs: a container that lost its baseline passes" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  [ \"$ro\" != true ] || [ \"$2\" = true ] || missing=\"$missing read_only\"\n", "")')" \
	"a running container that lost read_only passes"

run_case "status-reads-what-runs: a browser with its filter off passes" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    case \"$5\" in *'"'"'seccomp={'"'"'*) ;; *) missing=\"$missing seccomp-profile\" ;; esac\n", "    :\n")')" \
	"a running container whose filter was turned off passes"

run_case "status-reads-what-runs: the override is read as the file" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    if ! file_cfg=\"$(\"${COMPOSE[@]}\" -f compose.yaml --profile '"'"'*'"'"' config 2>/dev/null)\"; then\n", "    if false; then\n")')" \
	"an override that turns read_only off reads as what the file says"

# A guest of another project in status (CLAUDE.md invariant 77). Each fault lets a container that
# guests.txt does not hold to the guests network read as a guest, or turns an unread list into one.
run_case "status-reads-what-runs: a named guest on core reads as a guest" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "      elif [ \"$net\" = \"$guest_net\" ] || { [ \"$net\" = \"$callback_net\" ] && grep -qxF -- \"$name\" <<<\"$cb_guests\"; }; then\n", "      elif true; then\n")')" \
	"a named guest on core passes"

run_case "status-reads-what-runs: any container on the guests network reads as a guest" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "      if ! grep -qxF -- \"$name\" <<<\"$guests\"; then\n", "      if [ \"$net\" != \"$guest_net\" ] && ! grep -qxF -- \"$name\" <<<\"$guests\"; then\n")')" \
	"a container on the guests network that nobody named is not found"

run_case "status-reads-what-runs: a guests.txt line of two names is skipped" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "          drift_cannot \"guests.txt line $line_no is not one container name, so no container is taken for a guest\"\n          guests=\"\"\n          break\n", "          continue\n")')" \
	"a line of two names is read as a guest list"

run_case "status-reads-what-runs: a guests.txt that cannot be read is no file" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  if [ -e guests.txt ]; then\n", "  if [ -f guests.txt ]; then\n")')" \
	"a guests.txt that cannot be read is not named"

run_case "status-reads-what-runs: a name in guests.txt with no container is not shown" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "    grep -qxF -- \"$line\" <<<\"$seen_guests\" || drift_tally note", "    true || drift_tally note")')" \
	"a name in guests.txt with no container is not shown"

run_case "status-reads-what-runs: a guest that answers to a name of the stack's own passes" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "          if grep -qixF -- \"$alias\" <<<\"$stack_names\"; then clash=\"$alias\"; fi\n", "          :\n")')" \
	"a guest that answers to wardryx on the guests network passes"

run_case "status-reads-what-runs: a guest's names are compared with their case" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "          if grep -qixF -- \"$alias\" <<<\"$stack_names\"; then clash=\"$alias\"; fi\n", "          if grep -qxF -- \"$alias\" <<<\"$stack_names\"; then clash=\"$alias\"; fi\n")')" \
	"a guest that answers to WarDryx passes"

run_case "status-reads-what-runs: a guest's name with a final dot passes" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "          alias=\"${alias%.}\"\n", "")')" \
	"a guest that answers to wardryx. passes"

run_case "status-reads-what-runs: a guest's names on every network are held to the stack's" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "          [ \"$on\" = \"$net\" ] || continue\n", "")')" \
	"a name on another network is held against the guests network"

run_case "status-reads-what-runs: a guest's name with a space is read as words" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "          if [[ ! \"$alias\" =~ ^[A-Za-z0-9_.-]+$ ]]; then odd=\"$alias\"; continue; fi\n", "")')" \
	"a guest name with a space is read as words"

run_case "status-reads-what-runs: a guest's container name is not held to the stack's" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "        names=\"$names\"$", "        unused=\"$names\"$")')" \
	"a guest whose container name is a stack name passes"

# A guest this stack calls back (invariant 77): each fault lets a guest sit on the callbacks network
# without a line, take another guest's call-back name, or leaves guest-callback's configuration unread.
run_case "status-reads-what-runs: a guest on the callbacks network needs no line of guest-callbacks.txt" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "{ [ \"$net\" = \"$callback_net\" ] && grep -qxF -- \"$name\" <<<\"$cb_guests\"; }", "[ \"$net\" = \"$callback_net\" ]")')" \
	"a guest on the callbacks network with no line of guest-callbacks.txt passes"

run_case "status-reads-what-runs: another guest's call-back name is not held" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "            if [ -n \"$o\" ] && [ \"$o\" != \"$name\" ]; then stolen=", "            if false; then stolen=")')" \
	"a guest that takes another guest's call-back name passes"

run_case "status-reads-what-runs: call-back names are compared with their case" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "tolower($2) == tolower(n)", "$2 == n")')" \
	"a call-back name is compared with its case"

run_case "status-reads-what-runs: a guest called back may sit on core" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "      elif grep -qxF -- \"$name\" <<<\"$cb_guests\"; then\n", "      elif false; then\n")')" \
	"a guest called back passes on core"

run_case "status-reads-what-runs: guest-callback's configuration is not compared" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "      elif [ \"$cb_want\" != \"$cb_have\" ]; then\n", "      elif false; then\n")')" \
	"an edit of guest-callbacks.txt nobody installed passes"

run_case "status-reads-what-runs: guest-callback's configuration is read without core's subnets" fail \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "      cb_want=\"$(guest_callbacks_caddyfile \"$(guest_core_subnets \"${project}_core\")\")\"\n", "      cb_want=\"$(guest_callbacks_caddyfile 172.18.0.0/16)\"\n")')" \
	"a call back that answers an old subnet of core passes"

run_case "status-reads-what-runs: the comment above the guest list is reworded (must pass)" pass \
	'./scripts/status-reads-what-runs.sh' \
	"$(py 'edit("install.sh", "  # guests.txt beside compose.yaml, written by the operator and never by this installer. A name\n", "  # guests.txt beside compose.yaml, which the operator writes and this installer never does. A name\n")')"

# The container baseline (scripts/containers-carry-the-baseline.sh, CLAUDE.md invariant 69).
run_case "containers-carry-the-baseline: a new service has no baseline" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "\nservices:\n", "\nservices:\n  lab-new:\n    image: busybox:1.36\n")')" \
	"lab-new: no read_only"

run_case "containers-carry-the-baseline: wardryx turns read_only off" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "  wardryx:\n    <<: [*restart, *baseline]\n", "  wardryx:\n    <<: [*restart, *baseline]\n    read_only: false\n")')" \
	"wardryx: no read_only"

run_case "containers-carry-the-baseline: the anchor loses cap_drop" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "x-baseline: &baseline\n  read_only: true\n  cap_drop:\n    - ALL\n", "x-baseline: &baseline\n  read_only: true\n")')" \
	"cap_drop does not hold ALL"

run_case "containers-carry-the-baseline: no-new-privileges is written false" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "  security_opt:\n    - no-new-privileges:true\n  # On one line", "  security_opt:\n    - no-new-privileges:false\n  # On one line")')" \
	"no-new-privileges:false written out"

run_case "containers-carry-the-baseline: a service is privileged" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "  wardryx:\n    <<: [*restart, *baseline]\n", "  wardryx:\n    <<: [*restart, *baseline]\n    privileged: true\n")')" \
	"privileged: True is not allowed"

run_case "containers-carry-the-baseline: a service joins the host's namespace" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "  wardryx:\n    <<: [*restart, *baseline]\n", "  wardryx:\n    <<: [*restart, *baseline]\n    pid: host\n")')" \
	"pid: host is not allowed"

run_case "containers-carry-the-baseline: a service runs as root" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "    user: \"70:70\"\n", "    user: \"0:0\"\n")')" \
	"policy-db: runs as root"

run_case "containers-carry-the-baseline: a tmpfs has no size" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "      - /tmp:size=256m\n", "      - /tmp\n")')" \
	"has no size"

run_case "containers-carry-the-baseline: an exception has no reason" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
d = json.load(open("hardening-exceptions.json"))
del d["exceptions"][0]["why"]
json.dump(d, open("hardening-exceptions.json", "w"))')" \
	"has no why"

run_case "containers-carry-the-baseline: a reason says nothing" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
d = json.load(open("hardening-exceptions.json"))
d["exceptions"][0]["why"] = "because"
json.dump(d, open("hardening-exceptions.json", "w"))')" \
	"the reason says nothing"

run_case "containers-carry-the-baseline: an exception names a key outside the list" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
d = json.load(open("hardening-exceptions.json"))
d["exceptions"][0]["key"] = "everything"
json.dump(d, open("hardening-exceptions.json", "w"))')" \
	"everything is not one of"

run_case "containers-carry-the-baseline: an exception names no such service" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
d = json.load(open("hardening-exceptions.json"))
d["exceptions"].append({"service": "lab-gone", "key": "pids", "value": "none", "why": "a service that does not exist any more", "until": "permanent"})
json.dump(d, open("hardening-exceptions.json", "w"))')" \
	"lab-gone is not a service"

run_case "containers-carry-the-baseline: an exception excuses nothing" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
d = json.load(open("hardening-exceptions.json"))
d["exceptions"].append({"service": "wardryx", "key": "pids", "value": "none", "why": "left behind by whoever fixed this service", "until": "permanent"})
json.dump(d, open("hardening-exceptions.json", "w"))')" \
	"the exception for wardryx pids excuses nothing"

run_case "containers-carry-the-baseline: vouchryx carries the anchor and an old line stays behind" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
d = json.load(open("hardening-exceptions.json"))
d["exceptions"].append({"service": "vouchryx", "key": "pids", "value": "none", "why": "left behind from before the three took the baseline", "until": "permanent"})
json.dump(d, open("hardening-exceptions.json", "w"))')" \
	"the exception for vouchryx pids excuses nothing"

run_case "containers-carry-the-baseline: a capability has no exception" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "  wardryx:\n    <<: [*restart, *baseline]\n", "  wardryx:\n    <<: [*restart, *baseline]\n    cap_add:\n      - SYS_ADMIN\n")')" \
	"and no exception names it"

run_case "containers-carry-the-baseline: a capability is wider than its exception" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "      - NET_ADMIN\n      - CHOWN\n      - FSETID\n", "      - NET_ADMIN\n      - CHOWN\n      - FSETID\n      - SYS_ADMIN\n")')" \
	"which its exception does not name"

run_case "containers-carry-the-baseline: an exception is wider than its capability" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "      - NET_ADMIN\n      - CHOWN\n      - FSETID\n", "      - NET_ADMIN\n      - CHOWN\n")')" \
	"which cap_add does not hold"

run_case "containers-carry-the-baseline: the installer's override takes the baseline back" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("install.sh", "      echo \"  typryx:\"\n      echo \"    networks: [edge]\"\n", "      echo \"  typryx:\"\n      echo \"    networks: [edge]\"\n      read_only: false\n")')" \
	"the override install.sh writes sets read_only"

run_case "containers-carry-the-baseline: a service has no process limit" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "    pids_limit: 512\n", "")')" \
	"wardryx: no pids_limit"

run_case "containers-carry-the-baseline: a process limit is minus one" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "    pids_limit: 512\n", "    pids_limit: -1\n")')" \
	"pids_limit -1 is no limit"

run_case "containers-carry-the-baseline: a process limit is above the ceiling" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "    pids_limit: 512\n", "    pids_limit: 99999\n")')" \
	"is above the ceiling"

run_case "containers-carry-the-baseline: core dumps are on" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "  ulimits: { core: 0 }\n", "  ulimits: { core: 1000 }\n")')" \
	"ulimits core is 1000"

run_case "containers-carry-the-baseline: the browser loses init" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "    init: true\n    shm_size: 512m\n", "    shm_size: 512m\n")')" \
	"a pids_limit with no init: true"

run_case "containers-carry-the-baseline: a second service is seccomp:unconfined" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "  wardryx:\n    <<: [*restart, *baseline]\n", "  wardryx:\n    <<: [*restart, *baseline]\n    security_opt:\n      - seccomp:unconfined\n      - no-new-privileges:true\n")')" \
	"wardryx: seccomp:unconfined turns the filter off"

# The browser's own profile (CLAUDE.md invariant 71).
run_case "containers-carry-the-baseline: the browser goes back to seccomp:unconfined" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "      - seccomp:./seccomp/chromium-v1.json\n", "      - seccomp:unconfined\n")')" \
	"scopyx-browser: seccomp:unconfined turns the filter off"

run_case "containers-carry-the-baseline: the browser falls to Docker's default filter" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "      - seccomp:./seccomp/chromium-v1.json\n", "")')" \
	"scopyx-browser: no profile of its own"

run_case "containers-carry-the-baseline: a profile is edited under the same name" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("seccomp/chromium-v1.json", "the zygote starts in its own", "the zygote now starts in its own")')" \
	"changed and kept its name"

run_case "containers-carry-the-baseline: a profile allows a fourth call" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
p = json.load(open("seccomp/chromium-v1.json"))
p["syscalls"].append({"names": ["mount"], "action": "SCMP_ACT_ALLOW", "comment": "chromium-v1: more"})
json.dump(p, open("seccomp/chromium-v1.json", "w"))')" \
	"and what Chrome"

run_case "containers-carry-the-baseline: clone loses its mask" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
p = json.load(open("seccomp/chromium-v1.json"))
for r in p["syscalls"]:
    if str(r.get("comment", "")).startswith("chromium-v1:") and r["names"] == ["clone"]:
        del r["args"]
json.dump(p, open("seccomp/chromium-v1.json", "w"))')" \
	"clone is not held to the mask"

run_case "containers-carry-the-baseline: a default rule is widened in the profile" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
p = json.load(open("seccomp/chromium-v1.json"))
p["defaultAction"] = "SCMP_ACT_ALLOW"
json.dump(p, open("seccomp/chromium-v1.json", "w"))')" \
	"what is left is not Docker"

run_case "containers-carry-the-baseline: a new version has no digest" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import shutil
shutil.copy("seccomp/chromium-v1.json", "seccomp/chromium-v2.json")
edit("compose.yaml", "      - seccomp:./seccomp/chromium-v1.json\n", "      - seccomp:./seccomp/chromium-v2.json\n")
edit("hardening-exceptions.json", "./seccomp/chromium-v1.json", "./seccomp/chromium-v2.json")
edit("install.sh", "BROWSER_SECCOMP=seccomp/chromium-v1.json", "BROWSER_SECCOMP=seccomp/chromium-v2.json")')" \
	"no digest in this gate"

run_case "containers-carry-the-baseline: a profile has no exception" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
d = json.load(open("hardening-exceptions.json"))
d["exceptions"] = [e for e in d["exceptions"] if e["key"] != "seccomp"]
json.dump(d, open("hardening-exceptions.json", "w"))')" \
	"seccomp:./seccomp/chromium-v1.json, and no exception says why"

run_case "containers-carry-the-baseline: apparmor=unconfined is written out" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "      - apparmor=${SCOPYX_BROWSER_APPARMOR:-docker-default}\n", "      - apparmor=unconfined\n")')" \
	"apparmor=unconfined written out"

run_case "containers-carry-the-baseline: the browser has no apparmor line" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "      - apparmor=${SCOPYX_BROWSER_APPARMOR:-docker-default}\n", "")')" \
	"scopyx-browser: no apparmor line"

run_case "containers-carry-the-baseline: the installer's throwaway keeps its capabilities" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("install.sh", "docker run --rm --user 65532:65532 --cap-drop ALL --read-only", "docker run --rm --user 65532:65532 --read-only")')" \
	"has no --cap-drop ALL"

run_case "containers-carry-the-baseline: the installer's throwaway is another user" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("install.sh", "docker run --rm --user 65532:65532 --cap-drop ALL", "docker run --rm --user 0:0 --cap-drop ALL")')" \
	"has no --user 65532:65532"

run_case "containers-carry-the-baseline: the installer measures with another profile" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("install.sh", "BROWSER_SECCOMP=seccomp/chromium-v1.json", "BROWSER_SECCOMP=seccomp/default.json")')" \
	"measures with a profile compose.yaml does not name"

run_case "containers-carry-the-baseline: a comment says seccomp:unconfined" pass \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "  wardryx:\n    <<: [*restart, *baseline]\n", "  wardryx:\n    # never seccomp:unconfined\n    <<: [*restart, *baseline]\n")')"

# The installer's pick (scripts/browser-sandbox-is-measured.sh, CLAUDE.md invariant 71).
run_case "browser-sandbox-is-measured: the wider line is tried first" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "order=\"docker-default unconfined\"\n  # A throwaway", "order=\"unconfined docker-default\"\n  # A throwaway")')" \
	"wrote unconfined to .env where docker-default was right"

run_case "browser-sandbox-is-measured: docker-default is never left" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "order=\"docker-default unconfined\"\n  # A throwaway", "order=\"docker-default\"\n  # A throwaway")')" \
	"where unconfined was right"

run_case "browser-sandbox-is-measured: a throwaway that never started reads as a refusal" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  if ! browser_probe docker-default true; then\n", "  if false; then\n")')" \
	"a throwaway that does not start: did not say not measured"

run_case "browser-sandbox-is-measured: a host that refuses stops the install" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "    if browser_probe \"$one\" unshare -Ur chroot / /bin/true; then\n", "    if true && browser_probe \"$one\" unshare -Ur chroot / /bin/true || exit 1; then\n")')" \
	"the block exited non-zero"

run_case "browser-sandbox-is-measured: a comment in the block is reworded" pass \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "# (a new user namespace, a map, a chroot)", "# (a new user namespace, its map, a chroot)")')"

run_case "browser-sandbox-is-measured: nothing calls it" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "\nbrowser_apparmor_apply\n", "\n")')" \
	"never calls browser_apparmor_apply"

run_case "browser-sandbox-is-measured: the block is gone" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "# browser-apparmor: begin\n", "")')" \
	"measured NOTHING"

# The browser's profile of its own (CLAUDE.md invariant 73).
run_case "browser-sandbox-is-measured: the profile of our own is offered last" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "order=\"scopyx-browser $order\"", "order=\"$order scopyx-browser\"")')" \
	"where scopyx-browser was right"

run_case "browser-sandbox-is-measured: the profile is loaded again on every run" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  if cmp -s \"$src\" \"$dst\" && browser_aa_loaded; then return 0; fi\n", "")')" \
	"ran 2 time(s) over two runs, 1 was right"

run_case "browser-sandbox-is-measured: an edited profile is never loaded again" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  if cmp -s \"$src\" \"$dst\" && browser_aa_loaded; then return 0; fi\n", "  if [ -e \"$dst\" ] && browser_aa_loaded; then return 0; fi\n")')" \
	"the profile changed between two runs: apparmor_parser -r ran 1 time(s)"

run_case "browser-sandbox-is-measured: a loaded profile is kept nowhere for the next boot" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  if ! install -m 0644 \"$src\" \"$dst\" 2>/dev/null; then\n", "  if false; then\n")')" \
	"so a reboot loses it"

run_case "browser-sandbox-is-measured: a parser that refuses the file is read as a load" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  if ! apparmor_parser -r \"$src\" >/dev/null 2>&1; then\n", "  if ! { apparmor_parser -r \"$src\" >/dev/null 2>&1 || true; }; then\n")')" \
	"a parser that refuses the file: wrote scopyx-browser to .env where unconfined was right"

run_case "browser-sandbox-is-measured: a kernel with no AppArmor is asked to load it" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "/parameters/enabled\" 2>/dev/null || true)\" = Y ] \\\n", "/parameters/enabled\" 2>/dev/null || true)\" != zz ] \\\n")')" \
	"AppArmor is off in the kernel: apparmor_parser -r ran 1 time(s)"

run_case "browser-sandbox-is-measured: status passes an unconfined browser where ours could be loaded" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "      if [ -f \"$src\" ] && browser_aa_enabled; then\n", "      if false; then\n")')" \
	"unconfined where ours could be loaded: status said"

run_case "browser-sandbox-is-measured: status passes a host copy that is not the stack's" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "      if ! cmp -s \"$src\" \"$dst\"; then\n        why=", "      if false; then\n        why=")')" \
	"the host's copy differs: status said"

run_case "browser-sandbox-is-measured: status passes a browser that is not under what .env names" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  if [ -z \"$why\" ] && [ \"$got\" != \"$want\" ] && [ \"$got\" != none ]; then\n", "  if false; then\n")')" \
	"our profile, but not what .env names: status said"

run_case "browser-sandbox-is-measured: status never reads the browser's profile" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  stack_checks\n  browser_profile_status\n  journal_status\n", "  stack_checks\n  journal_status\n")')" \
	"never calls browser_profile_status"

run_case "browser-sandbox-is-measured: the profile is offered under a confined dockerd" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  if [ \"$label\" != unconfined ]; then\n", "  if false; then\n")')" \
	"dockerd runs under a profile of its own: wrote scopyx-browser to .env where docker-default was right"

run_case "browser-sandbox-is-measured: an unreadable dockerd label is read as unconfined" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  printf unreadable\n}", "  printf unconfined\n}")')" \
	"label cannot be read: wrote scopyx-browser to .env where docker-default was right"

run_case "browser-sandbox-is-measured: status is red for unconfined under a confined dockerd" fail \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "        if [ \"$dl\" = unconfined ]; then\n", "        if true; then\n")')" \
	"unconfined, and dockerd is confined: status said"

run_case "browser-sandbox-is-measured: a comment in the profile loader is reworded" pass \
	'./scripts/browser-sandbox-is-measured.sh' \
	"$(py 'edit("install.sh", "  # A second run changes nothing: the same file in place, and the kernel holding it.", "  # A second run loads nothing: the same file in place, and the kernel holding it.")')"

run_case "containers-carry-the-baseline: the installer stops offering the profile of our own" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("install.sh", "order=\"scopyx-browser $order\"", "order=\"$order\"")')" \
	"does not offer apparmor/scopyx-browser first"

run_case "browser-profile-is-docker-default-plus-userns: a rule is added after a denial" fail \
	'./scripts/browser-profile-is-docker-default-plus-userns.sh' \
	"$(py 'edit("apparmor/scopyx-browser", "  umount,\n", "  umount,\n  ptrace,\n")')" \
	"a rule docker-default does not have: ptrace,"

run_case "browser-profile-is-docker-default-plus-userns: deny mount is dropped" fail \
	'./scripts/browser-profile-is-docker-default-plus-userns.sh' \
	"$(py 'edit("apparmor/scopyx-browser", "  deny mount,\n", "")')" \
	"docker-default's rule is gone: deny mount,"

run_case "browser-profile-is-docker-default-plus-userns: a write under /proc/sys is allowed" fail \
	'./scripts/browser-profile-is-docker-default-plus-userns.sh' \
	"$(py 'edit("apparmor/scopyx-browser", "  deny @{PROC}/sys/[^k]** w,", "  @{PROC}/sys/[^k]** w,")')" \
	"docker-default's rule is gone: deny @{PROC}/sys/[^k]** w,"

run_case "browser-profile-is-docker-default-plus-userns: a denial loses a letter" fail \
	'./scripts/browser-profile-is-docker-default-plus-userns.sh' \
	"$(py 'edit("apparmor/scopyx-browser", "deny @{PROC}/sysrq-trigger rwklx,", "deny @{PROC}/sysrq-trigger rwkl,")')" \
	"docker-default's rule is gone: deny @{PROC}/sysrq-trigger rwklx,"

run_case "browser-profile-is-docker-default-plus-userns: the userns rule is dropped" fail \
	'./scripts/browser-profile-is-docker-default-plus-userns.sh' \
	"$(py 'edit("apparmor/scopyx-browser", "  userns,\n", "")')" \
	"the one rule this profile exists for is missing: userns,"

run_case "browser-profile-is-docker-default-plus-userns: the profile is renamed under its file" fail \
	'./scripts/browser-profile-is-docker-default-plus-userns.sh' \
	"$(py 'edit("apparmor/scopyx-browser", "profile scopyx-browser flags", "profile scopyx-browser-v2 flags")')" \
	"the profile is not named scopyx-browser"

run_case "browser-profile-is-docker-default-plus-userns: the installer stops offering it" fail \
	'./scripts/browser-profile-is-docker-default-plus-userns.sh' \
	"$(py 'edit("install.sh", "order=\"scopyx-browser $order\"", "order=\"$order\"")')" \
	"install.sh does not offer scopyx-browser first"

run_case "browser-profile-is-docker-default-plus-userns: there is no profile file" fail \
	'./scripts/browser-profile-is-docker-default-plus-userns.sh' \
	"$(py 'import os
os.remove("apparmor/scopyx-browser")')" \
	"measured NOTHING"

run_case "browser-profile-is-docker-default-plus-userns: a comment in the profile is reworded" pass \
	'./scripts/browser-profile-is-docker-default-plus-userns.sh' \
	"$(py 'edit("apparmor/scopyx-browser", "# The AppArmor profile of scopyx-browser:", "# The AppArmor profile of the browser, scopyx-browser:")')"

# The three a certified key hangs on (CLAUDE.md invariant 72).
run_case "containers-carry-the-baseline: keyryx loses its process limit and waits on G3.11 again" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
edit("compose.yaml", "  keyryx:\n    <<: [*restart, *baseline]\n    pids_limit: 128\n", "  keyryx:\n    <<: [*restart, *baseline]\n")
d = json.load(open("hardening-exceptions.json"))
d["exceptions"].append({"service": "keyryx", "key": "pids", "value": "none", "why": "recreating keyryx recreates vouchryx on a Compose below 2.35", "until": "G3.11"})
json.dump(d, open("hardening-exceptions.json", "w"))')" \
	"until says G3.11, and keyryx v0.1.4 closed it"

run_case "containers-carry-the-baseline: vouchryx leaves the anchor under a permanent line" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import json
edit("compose.yaml", "  vouchryx:\n    <<: [*restart, *baseline]\n    pids_limit: 256\n", "  vouchryx:\n    <<: *restart\n")
d = json.load(open("hardening-exceptions.json"))
d["exceptions"].append({"service": "vouchryx", "key": "baseline", "value": "all", "why": "kept as it was, whatever the custody does", "until": "permanent"})
json.dump(d, open("hardening-exceptions.json", "w"))')" \
	"vouchryx: excused from the baseline (baseline)"

run_case "containers-carry-the-baseline: keyryx is pinned back to v0.1.3" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "keyryx:v0.2.4@sha256:8137b5db69e2fe2a4c97c23c60518896a300c7d393d3790d03d7d6a914289f55", "keyryx:v0.1.3@sha256:26d5d49cd4a67eb463f35895de96e628e2304183775bf031170e190c579c0147")')" \
	"keyryx is pinned at v0.1.3, below v0.1.4"

run_case "containers-carry-the-baseline: keyryx is pinned by no digest (measured nothing)" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
s, n = re.subn(r"keyryx:v0\.2\.4@sha256:[0-9a-f]{64}", "keyryx:v0.2.4", s)
assert n == 2
open("compose.yaml", "w").write(s)')" \
	"the custody under the three was measured against NOTHING"

run_case "containers-carry-the-baseline: the comment above the keyryx pin is reworded (must pass)" pass \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "    # The image'"'"'s own 65532 is replaced: custody runs under its own uid, and\n", "    # The image'"'"'s own uid 65532 is replaced: custody runs under its own uid, and\n")')"

run_case "containers-carry-the-baseline: a comment says privileged" pass \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("compose.yaml", "  wardryx:\n    <<: [*restart, *baseline]\n", "  wardryx:\n    # never privileged: true, and never cap_add: ALL\n    <<: [*restart, *baseline]\n")')"

run_case "containers-carry-the-baseline: a reason is reworded" pass \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'edit("hardening-exceptions.json", "which only root can do", "and nobody but root can")')"

run_case "containers-carry-the-baseline: compose.yaml is empty" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'open("compose.yaml", "w").write("")')" \
	"measured NOTHING"

run_case "containers-carry-the-baseline: compose.yaml has no services" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'open("compose.yaml", "w").write("name: agent-stack\nservices: {}\n")')" \
	"measured NOTHING"

run_case "containers-carry-the-baseline: the exceptions file is gone" fail \
	'./scripts/containers-carry-the-baseline.sh' \
	"$(py 'import os
os.remove("hardening-exceptions.json")')" \
	"measured NOTHING"

# health-checks: Docker watches every service that exposes a health path, and no
# distroless one (scripts/health-checks-are-declared.sh).
run_case "health-checks-are-declared: the console has no healthcheck" fail \
	'./scripts/health-checks-are-declared.sh' \
	"$(py 'import sys
s = open("compose.yaml").read()
i = s.index("\n  console:\n")
j = s.index("    healthcheck:", i)
k = s.index("      start_period: 15s\n", j) + len("      start_period: 15s\n")
open("compose.yaml", "w").write(s[:j] + s[k:])')" \
	"console: no healthcheck"

run_case "health-checks-are-declared: the gateway probes the wrong port" fail \
	'./scripts/health-checks-are-declared.sh' \
	"$(py 'edit("compose.yaml", "exec 3<>/dev/tcp/127.0.0.1/4100 &&", "exec 3<>/dev/tcp/127.0.0.1/4101 &&")')" \
	"tokenfuse-gateway: healthcheck does not probe 127.0.0.1:4100"

run_case "health-checks-are-declared: the console asks for a path that is not /healthz" fail \
	'./scripts/health-checks-are-declared.sh' \
	"$(py 's = open("compose.yaml").read()
i = s.index("\n  console:\n")
j = s.index("GET /healthz", i)
open("compose.yaml", "w").write(s[:j] + "GET /status" + s[j + len("GET /healthz"):])')" \
	"console: healthcheck does not ask for /healthz"

run_case "health-checks-are-declared: a distroless service gets a healthcheck" fail \
	'./scripts/health-checks-are-declared.sh' \
	"$(py 'edit("compose.yaml", "  wardryx:\n    <<: [*restart, *baseline]\n", "  wardryx:\n    <<: [*restart, *baseline]\n    healthcheck:\n      test: [\"CMD\", \"/usr/local/bin/service\", \"version\"]\n      interval: 30s\n")')" \
	"wardryx is distroless"

run_case "health-checks-are-declared: the installer stops asking for the gateway's health path" fail \
	'./scripts/health-checks-are-declared.sh' \
	"$(py 'edit_all("install.sh", ":4100/healthz", ":4199/healthz")')" \
	"install.sh no longer asks for :4100/healthz"

run_case "health-checks-are-declared: compose.yaml has no services to read" fail \
	'./scripts/health-checks-are-declared.sh' \
	"$(py 'edit("compose.yaml", "\nservices:\n", "\nservicez:\n")')" \
	"measured NOTHING"

run_case "health-checks-are-declared: a comment in the healthcheck block is reworded" pass \
	'./scripts/health-checks-are-declared.sh' \
	"$(py 'edit("compose.yaml", "# bash, not curl: these images ship bash", "# bash, not curl: these images carry bash")')"

# ---- metered-doors-require-keys (invariant 35): the gateway every box runs requires
# client keys, every identity map is strict, and a box given no files gets keys the
# installer mints, each bound to its own ids. Cases that reach the minting run the
# lifted block in scratch directories; the last minting case runs the gateway image.
run_case "metered-doors-require-keys: the gateway's client keys get an empty default" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:?set by install.sh, which mints them when no keys file is given}", "TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:-}")')" \
	"not a required"

run_case "metered-doors-require-keys: TOKENFUSE_CLIENT_KEYS goes missing" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:?set by install.sh, which mints them when no keys file is given}\n", "")')" \
	"sets no TOKENFUSE_CLIENT_KEYS"

run_case "metered-doors-require-keys: a gateway's identity map is only warned about" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'g = open("compose.yaml").read(); i = g.index("  tokenfuse-gateway:\n"); a = "      TOKENFUSE_IDENTITY_STRICT: enforce\n"; assert a in g[i:], "pattern not found in the gateway"; open("compose.yaml", "w").write(g[:i] + g[i:].replace(a, "      TOKENFUSE_IDENTITY_STRICT: warn\n", 1))')" \
	"TOKENFUSE_IDENTITY_STRICT: warn, not enforce"

run_case "metered-doors-require-keys: the installer stops minting the agents' key" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "  mint_env_secret GATEWAY_AGENT_KEY\n", "")')" \
	"a box given no keys file and no map was refused"

run_case "metered-doors-require-keys: a re-run mints a new secret over the kept one" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "  [ -z \"$(identity_env_get \"$1\")\" ] || return 0\n", "")')" \
	"a re-run minted a new secret over the kept one"

run_case "metered-doors-require-keys: a box with the operator's own keys gets minted keys" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "  elif [ -n \"${CLIENT_KEYS_FILE:-}\" ] || [ -n \"$keys\" ]; then\n", "  elif [ -n \"${CLIENT_KEYS_FILE:-}\" ]; then\n")')" \
	"a box with the operator's own keys in .env decided to mint"

run_case "metered-doors-require-keys: the agents' key may speak as Felyx" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "mint_key_entry agents agents \"agent://$MINT_DOMAIN/agents/operator\"", "mint_key_entry agents agents \"agent://$MINT_DOMAIN/*\"")')" \
	"the agents' key may speak as Felyx"

run_case "metered-doors-require-keys: the agent key file is readable by others" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "  chmod 0600 \"$f\" || die", "  chmod 0644 \"$f\" || die")')" \
	"not 600"

run_case "metered-doors-require-keys: the closing report prints the agents' key" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "printf \x27  agent://%s/agents/operator  %s%s\\n\x27 \"$MINT_DOMAIN\" \"$STACK_DIR/agent-key\" \"$(mint_static_mark agents)\"", "printf \x27  agent://%s/agents/operator  %s %s\\n\x27 \"$MINT_DOMAIN\" \"$STACK_DIR/agent-key\" \"$(identity_env_get GATEWAY_AGENT_KEY)\"")')" \
	"a minted secret appears"

run_case "metered-doors-require-keys: the closing report stops naming the agents' key file" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "printf \x27  agent://%s/agents/operator  %s%s\\n\x27 \"$MINT_DOMAIN\" \"$STACK_DIR/agent-key\" \"$(mint_static_mark agents)\"", "printf \x27  agent://%s/agents/operator  %s\\n\x27 \"$MINT_DOMAIN\" \".env\"")')" \
	"does not name the agents' key file"

run_case "metered-doors-require-keys: a map without keys is accepted" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "    die \"IDENTITY_MAP_FILE needs CLIENT_KEYS_FILE:", "    : \"IDENTITY_MAP_FILE needs CLIENT_KEYS_FILE:")')" \
	"a map with no keys file on a box with no keys was accepted"

run_case "metered-doors-require-keys: the minted map binds a key id nobody minted" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "mint_key_entry agents agents \"agent://", "mint_key_entry agent agents \"agent://")')" \
	"the pinned gateway image refused the pair the installer minted"

run_case "metered-doors-require-keys: no gateway is left to judge" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit_all("compose.yaml", "    command: [\"/usr/local/bin/tokenfuse\"]\n", "    command: [\"/usr/local/bin/tokenfuse\", \"serve\"]\n")')" \
	"measured NOTHING"

run_case "metered-doors-require-keys: the installer's mint block is gone" fail \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("install.sh", "# identity-mint: begin\n", "# identity-mint: start\n")')" \
	"measured nothing about the keys"

run_case "metered-doors-require-keys: a comment beside the client keys is reworded" pass \
	'./scripts/metered-doors-require-keys.sh' \
	"$(py 'edit("compose.yaml", "      # 403 identity_mismatch. `metered-doors-require-keys.sh` and", "      # 403 identity_mismatch. `metered-doors-require-keys.sh` with")')"

# A box whose keys the installer minted: the closing note about Felyx says its key is
# minted and bound, and asks nothing of the operator.
run_case "felyx-through-the-gateway: the note asks a box with minted keys to bind Felyx by hand" fail \
	'./scripts/felyx-through-the-gateway.sh' \
	"$(py 'edit("install.sh", "  if [ \"${IDENTITY_MINTED:-0}\" = 1 ]; then\n    printf \x27\\n  Felyx, the console", "  if false; then\n    printf \x27\\n  Felyx, the console")')" \
	"asks the operator to do what the installer did"

# Without the typed risk signal the broker asks wardryx itself (invariant 36).
run_case "typed-risk-signal: the broker points at the proxy without the flag" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("compose.yaml", "${TYPED_RISK_WARDRYX_URL:-http://wardryx:8090}", "${TYPED_RISK_WARDRYX_URL:-http://typryx-wardryx-proxy:4330}")')" \
	"not wardryx directly"

# ---- broker-blocks-raw-secrets (invariant 36): the MCP broker blocks raw secrets and
# flagged tool listings and asks wardryx about every tool call, failing closed. The
# gate runs the broker image, so these take a few seconds each.
run_case "broker-blocks-raw-secrets: secrets in tool arguments go back to shadow" fail \
	'./scripts/broker-blocks-raw-secrets.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_DLP: block\n", "      TOKENFUSE_MCP_DLP: shadow\n")')" \
	"TOKENFUSE_MCP_DLP: shadow, not block"

run_case "broker-blocks-raw-secrets: TOKENFUSE_MCP_DLP goes missing" fail \
	'./scripts/broker-blocks-raw-secrets.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_DLP: block\n", "")')" \
	"sets no TOKENFUSE_MCP_DLP"

run_case "broker-blocks-raw-secrets: the tool scan only warns" fail \
	'./scripts/broker-blocks-raw-secrets.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_SCAN: block\n", "      TOKENFUSE_MCP_SCAN: warn\n")')" \
	"TOKENFUSE_MCP_SCAN: warn, not block"

run_case "broker-blocks-raw-secrets: the broker's policy hook is off by default" fail \
	'./scripts/broker-blocks-raw-secrets.sh' \
	"$(py 'edit("compose.yaml", "${TYPED_RISK_WARDRYX_MODE:-enforce}", "${TYPED_RISK_WARDRYX_MODE:-off}")')" \
	"not enforce with nothing set"

run_case "broker-blocks-raw-secrets: the broker's policy URL is empty by default" fail \
	'./scripts/broker-blocks-raw-secrets.sh' \
	"$(py 'edit("compose.yaml", "${TYPED_RISK_WARDRYX_URL:-http://wardryx:8090}", "${TYPED_RISK_WARDRYX_URL:-}")')" \
	"empty with nothing set"

run_case "broker-blocks-raw-secrets: the broker fails open" fail \
	'./scripts/broker-blocks-raw-secrets.sh' \
	"$(py 's = open("compose.yaml").read()
i = s.index("  tokenfuse-mcp-broker:\n")
a = "      TOKENFUSE_WARDRYX_FAILMODE: closed\n"
j = s.index(a, i)
assert j < s.index("  typryx-wardryx-proxy:\n"), "no fail mode in the broker block"
open("compose.yaml", "w").write(s[:j] + "      TOKENFUSE_WARDRYX_FAILMODE: open\n" + s[j + len(a):])')" \
	"TOKENFUSE_WARDRYX_FAILMODE: open, not closed"

# The image compose resolves for the broker is what C runs, so an image that cannot
# serve it at all is a red gate, not a pass on the static half alone.
run_case "broker-blocks-raw-secrets: the broker image is one that never answers" fail_env \
	'TOKENFUSE_IMAGE=busybox:1.36 ./scripts/broker-blocks-raw-secrets.sh' \
	"$(py 'pass')" \
	"never answered as the broker"

run_case "broker-blocks-raw-secrets: no broker is left to judge" fail \
	'./scripts/broker-blocks-raw-secrets.sh' \
	"$(py 'edit("compose.yaml", "    command: [\"mcp-broker\"]\n", "    command: [\"mcp-broker\", \"--stdio\"]\n")')" \
	"measured NOTHING"

run_case "broker-blocks-raw-secrets: a comment in the broker's block is reworded" pass \
	'./scripts/broker-blocks-raw-secrets.sh' \
	"$(py 'edit("compose.yaml", "(finding F-009 of the 2026-10-17 review, measured", "(finding F-009 of the 2026-10-17 review; measured")')"

run_case "wardryx-key-is-pep: a fresh .env mints the gateway's key as viewer again" fail \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "WARDRYX_GATEWAY_SECRET:default:pep", "WARDRYX_GATEWAY_SECRET:default:viewer")')" \
	"policy-plane key the role pep"

run_case "wardryx-key-is-pep: the re-run never calls the migration" fail \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "# wardryx-role: end\nwardryx_gateway_role\n", "# wardryx-role: end\n")')" \
	"never calls wardryx_gateway_role"

run_case "wardryx-key-is-pep: the migration is called after the stack comes up" fail \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "# wardryx-role: end\nwardryx_gateway_role\n", "# wardryx-role: end\n")
edit("install.sh", "up -d --remove-orphans\n", "up -d --remove-orphans\nwardryx_gateway_role\n")')" \
	"after the first 'up -d'"

run_case "wardryx-key-is-pep: the migration is switched off" fail \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "wardryx_gateway_role() {\n", "wardryx_gateway_role() {\n  return 0\n")')" \
	"did not change exactly the gateway's role"

run_case "wardryx-key-is-pep: the migration rewrites a key that is not the gateway's" fail \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "if (index(e, gw \":\") == 1) {", "if (1) {")')" \
	"did not keep the agent list"

run_case "wardryx-key-is-pep: the migration changes the gateway's secret" fail \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "e = gw \":\" org \":pep\" substr(tail, 7)", "e = gw \"x:\" org \":pep\" substr(tail, 7)")')" \
	"did not change exactly the gateway's role"

run_case "wardryx-key-is-pep: the migration drops an agent list the operator wrote" fail \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "\":pep\" substr(tail, 7)", "\":pep\"")')" \
	"did not keep the agent list"

run_case "wardryx-key-is-pep: the migration block is not there" fail \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "# wardryx-role: begin\n", "")')" \
	"re-run migration measured nothing"

run_case "wardryx-key-is-pep: a reworded note is not a fault" pass \
	'./scripts/wardryx-gateway-key-is-pep.sh' \
	"$(py 'edit("install.sh", "(its secret is unchanged)", "(its secret stays the same)")')"


# ---- network-membership.sh (CLAUDE.md invariant 38, wave 1 S2) -------------
# Each case plants one fault in the networks, the override, the probes or the
# install workflow, and the gate must go red with the wording it names.
run_case "network-membership: idryx joins the agents network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = re.search(r"\n  idryx:\n", s).end()
j = i + re.search(r"\n  [a-z]", s[i:]).start()
b = s[i:j]
assert "      - core\n" in b, "idryx has no core line"
open("compose.yaml", "w").write(s[:i] + b.replace("      - core\n", "      - core\n      - agents\n", 1) + s[j:])')" \
	"the agents network holds idryx"

run_case "network-membership: the console goes back to the agents network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "sign-in page (invariant 38).\n    networks:\n      - core\n", "sign-in page (invariant 38).\n    networks:\n      - core\n      - agents\n")')" \
	"the agents network holds console"

run_case "network-membership: costcrew goes back to the agents network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "    networks:\n      - core\n      - front\n    user: \"10003:10003\"\n", "    networks:\n      - agents\n      - core\n      - front\n    user: \"10003:10003\"\n")')" \
	"the agents network holds costcrew"

run_case "network-membership: install.yml stops asking for the console from an agent's network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit(".github/workflows/install.yml", "probe agent-stack_agents '"'"'wget -q -T5 -O /dev/null http://console:7420/healthz'"'"'", "false")')" \
	"does not probe the console, which an agent must not reach"

run_case "network-membership: the browser joins core" fail \
	'./scripts/network-membership.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = re.search(r"\n  scopyx-browser:\n", s).end()
j = i + re.search(r"\n  [a-z]", s[i:]).start()
b = s[i:j]
assert "      edge:\n" in b, "scopyx-browser has no edge line"
open("compose.yaml", "w").write(s[:i] + b.replace("      edge:\n", "      edge:\n      core:\n", 1) + s[j:])')" \
	"scopyx-browser is on core"

run_case "network-membership: the console joins edge" fail \
	'./scripts/network-membership.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = re.search(r"\n  console:\n", s).end()
j = i + re.search(r"\n  [a-z]", s[i:]).start()
b = s[i:j]
assert "      - front\n" in b, "console has no front line"
open("compose.yaml", "w").write(s[:i] + b.replace("      - front\n", "      - front\n      - edge\n", 1) + s[j:])')" \
	"console is on network edge"

run_case "network-membership: agents is not internal" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "  agents:\n    internal: true\n", "  agents:\n")')" \
	"network agents must be internal"

run_case "network-membership: risk-signal is not internal" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "  risk-signal:\n    internal: true\n", "  risk-signal:\n")')" \
	"network risk-signal must be internal"

run_case "network-membership: front masquerades" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "com.docker.network.bridge.enable_ip_masquerade: \"false\"", "com.docker.network.bridge.enable_ip_masquerade: \"true\"")')" \
	"network front must not masquerade"

run_case "network-membership: wg is on the default network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = re.search(r"\n  wg:\n", s).end()
j = i + re.search(r"\n  [a-z]", s[i:]).start()
b = s[i:j]
assert "      - edge\n" in b, "wg has no edge line"
s = s[:i] + b.replace("      - edge\n", "      - default\n", 1) + s[j:]
s = s.replace("\n  edge:\n", "\n  default:\n  edge:\n", 1)
open("compose.yaml", "w").write(s)')" \
	"wg is on the default network"

run_case "network-membership: a service the table does not name" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "\nvolumes:\n", "\n  probe:\n    image: busybox:1.36\n    networks:\n      - core\n\nvolumes:\n")')" \
	"probe is not in the table"

run_case "network-membership: typryx gets edge under the stub" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("install.sh", "  case \"${TYPED_MODE:-}\" in jev | own-model) typed=1 ;; esac", "  typed=1")')" \
	"typryx is on"

run_case "network-membership: scopyx-browser loses its agents alias" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "        aliases: [\"scopyx\"]\n", "        aliases: [\"browser\"]\n")')" \
	"lost the alias scopyx"

run_case "network-membership: wardryx joins the guests network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = re.search(r"\n  wardryx:\n", s).end()
j = i + re.search(r"\n  [a-z]", s[i:]).start()
b = s[i:j]
assert "      - core\n" in b, "wardryx has no core line"
open("compose.yaml", "w").write(s[:i] + b.replace("      - core\n", "      - core\n      - guests\n", 1) + s[j:])')" \
	"guests members are"

run_case "network-membership: vouchryx joins the guests network again" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "    # through guest-door, and never needs core for it (invariant 77).\n    networks:\n      - core\n", "    networks:\n      - core\n      - guests\n")')" \
	"guests members are"

run_case "network-membership: the broker joins the callbacks network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "      - browser-broker\n      - front\n", "      - browser-broker\n      - front\n      - callbacks\n")')" \
	"callbacks members are"

run_case "network-membership: callbacks is not internal" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "  callbacks:\n    internal: true\n", "  callbacks:\n")')" \
	"network callbacks must be internal"

run_case "network-membership: guest-door loses the broker's name" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "          - tokenfuse-gateway\n          - tokenfuse-mcp-broker\n", "          - tokenfuse-gateway\n")')" \
	"guest-door answers on the guests network to"

run_case "network-membership: guest-door is given an environment" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "    entrypoint: [\"caddy\", \"run\", \"--config\", \"/etc/guest-door/Caddyfile\", \"--adapter\", \"caddyfile\"]\n", "    entrypoint: [\"caddy\", \"run\", \"--config\", \"/etc/guest-door/Caddyfile\", \"--adapter\", \"caddyfile\"]\n    environment:\n      GATEWAY_ADMIN: x\n")')" \
	"guest-door is given an environment"

run_case "network-membership: guest-callback mounts the events volume" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "      - ./guest-door/callback:/etc/guest-callback:ro\n", "      - ./guest-door/callback:/etc/guest-callback:ro\n      - events:/var/lib/stack/events\n")')" \
	"guest-callback mounts"

run_case "network-membership: install.yml loses the callbacks probe" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit_all(".github/workflows/install.yml", "agent-stack_callbacks", "agent-stack_core")')" \
	"does not probe the callbacks network"

run_case "network-membership: guests is not internal" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "  guests:\n    internal: true\n", "  guests:\n")')" \
	"network guests must be internal"

run_case "network-membership: install.yml loses the guests probe" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit_all(".github/workflows/install.yml", "agent-stack_guests", "agent-stack_core")')" \
	"does not probe the guests network"

# The guests' two proxies (scripts/guest-door-routes.sh, CLAUDE.md invariant 77). Each fault gives a
# guest a route it is not given, sends a port to the wrong door, forwards a loop, gives the proxy a key,
# or lets a call back answer a guest or a line guests.txt does not hold.
run_case "guest-door-routes: the gateway's port gives a guest /v1/runs" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "@agent path /v1/messages /v1/chat/completions /healthz", "@agent path /v1/messages /v1/chat/completions /v1/runs /healthz")')" \
	":4100 gives a guest"

run_case "guest-door-routes: the broker's port matches by prefix" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "@agent path /mcp /healthz", "@agent path /mcp* /healthz")')" \
	":4200 gives a guest"

run_case "guest-door-routes: vouchryx's port gives a guest a route nobody named" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "@agent path /v1/token ", "@agent path /v1/token /v1/clients ")')" \
	":4310 gives a guest"

run_case "guest-door-routes: the gateway's port forwards to vouchryx" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "reverse_proxy @agent tokenfuse-gateway:4100 {", "reverse_proxy @agent vouchryx:4310 {")')" \
	":4100 forwards with"

run_case "guest-door-routes: the broker's port forwards every route" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "reverse_proxy @agent tokenfuse-mcp-broker:4200 {", "reverse_proxy tokenfuse-mcp-broker:4200 {")')" \
	":4200 forwards with"

run_case "guest-door-routes: an idle connection outlives the door it goes to" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "\t\treverse_proxy @agent tokenfuse-mcp-broker:4200 {\n\t\t\theader_up X-Guest-Door 1\n\t\t\tflush_interval -1\n\t\t\ttransport http {\n\t\t\t\tkeepalive 60s\n\t\t\t}\n", "\t\treverse_proxy @agent tokenfuse-mcp-broker:4200 {\n\t\t\theader_up X-Guest-Door 1\n\t\t\tflush_interval -1\n")')" \
	":4200 keeps an idle connection"

run_case "guest-door-routes: a loop is forwarded before it is answered" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "\t\trespond @loop \"guest-door: a request that came back to the door\" 508\n\t\treverse_proxy @agent vouchryx:4310 {\n\t\t\theader_up X-Guest-Door 1\n\t\t}\n", "\t\treverse_proxy @agent vouchryx:4310 {\n\t\t\theader_up X-Guest-Door 1\n\t\t}\n\t\trespond @loop \"guest-door: a request that came back to the door\" 508\n")')" \
	":4310 answers"

run_case "guest-door-routes: guest-door gets an admin endpoint" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "\tadmin off\n", "\tadmin localhost:2019\n")')" \
	"global options are"

run_case "guest-door-routes: guest-door sends a key from its environment" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "\t\t\theader_up X-Guest-Door 1\n\t\t\tflush_interval -1\n\t\t\ttransport http {\n\t\t\t\tkeepalive 60s\n\t\t\t}\n\t\t}\n\t\trespond \"guest-door: not a route a guest is given\" 404\n\t}\n}\n\n# The MCP", "\t\t\theader_up X-Guest-Door 1\n\t\t\theader_up X-Fuse-Key {env.GATEWAY_KEY}\n\t\t\tflush_interval -1\n\t\t}\n\t\trespond \"guest-door: not a route a guest is given\" 404\n\t}\n}\n\n# The MCP")')" \
	"uses '{env.'"

run_case "guest-door-routes: a call back answers every caller" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("install.sh", "\"\t\treverse_proxy @core $name:$port {\"", "\"\t\treverse_proxy $name:$port {\"")')" \
	"a forward answers every caller"

run_case "guest-door-routes: a call back may take port 1023" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("install.sh", " || [ \"$port\" -lt 1024 ]", "")')" \
	"port 1023: the output does not hold"

run_case "guest-door-routes: a call back may name a container guests.txt does not" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("install.sh", "    if ! grep -qxF -- \"$c\" <<<\"$1\"; then\n", "    if false; then\n")')" \
	"a container guests.txt does not name"

run_case "guest-door-routes: two lines may share a port" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("install.sh", " || grep -qxF -- \"$port\" <<<\"$(cut -f3 <<<\"$GCB\")\"", "")')" \
	"a port twice"

run_case "guest-door-routes: guest-door runs as root" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("compose.yaml", "    image: ${CADDY_IMAGE:-ghcr.io/taipanbox/stack-caddy:v1.8.1@sha256:d9376051cc5ac9bb83de557bf3e7e861e26f6f6ae4556cd6ed5a32d1ce352c0a}\n    user: \"65534:65534\"\n", "    image: ${CADDY_IMAGE:-ghcr.io/taipanbox/stack-caddy:v1.8.1@sha256:d9376051cc5ac9bb83de557bf3e7e861e26f6f6ae4556cd6ed5a32d1ce352c0a}\n")')" \
	"guest-door does not run as nobody"

run_case "guest-door-routes: a comment of guest-door/Caddyfile is reworded (must pass)" pass \
	'./scripts/guest-door-routes.sh' \
	"$(py 'edit("guest-door/Caddyfile", "# The gateway: an agent'"'"'s model calls, in either provider'"'"'s shape.\n", "# The gateway: model calls of an agent, in the shape of either provider.\n")')"

run_case "guest-door-routes: guest-door/Caddyfile is gone" fail \
	'./scripts/guest-door-routes.sh' \
	"$(py 'import os; os.remove("guest-door/Caddyfile")')" \
	"measured NOTHING"

run_case "network-membership: install.yml loses the agents probe" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit_all(".github/workflows/install.yml", "agent-stack_agents", "agent-stack_core")')" \
	"does not probe the agents network"

run_case "network-membership: install.sh probes the default network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("install.sh", "NET=\"agent-stack_core\"", "NET=\"agent-stack_default\"")')" \
	"install.sh names the agent-stack_default network"

run_case "network-membership: the egress block is not there" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("install.sh", "# egress-override: begin\n", "")')" \
	"measured nothing"

run_case "network-membership: a reworded comment is not a fault" pass \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "    # Since G2.1 it is NOT agent-facing: the MCP broker reaches it under the name", "    # Since G2.1 it is not agent-facing: the MCP broker reaches it under the name")')"

run_case "network-membership: no services resolve, so nothing was measured" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "\nservices:\n", "\nservices: {}\nx-unused:\n")')" \
	"measured nothing"


run_case "network-membership: a third member joins the browser's network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = re.search(r"\n  idryx:\n", s).end()
j = i + re.search(r"\n  [a-z]", s[i:]).start()
b = s[i:j]
assert "      - core\n" in b, "idryx has no core line"
open("compose.yaml", "w").write(s[:i] + b.replace("      - core\n", "      - core\n      - browser-policy\n", 1) + s[j:])')" \
	"browser-policy members are"

run_case "network-membership: the browser's network loses wardryx" fail \
	'./scripts/network-membership.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = re.search(r"\n  wardryx:\n", s).end()
j = i + re.search(r"\n  [a-z]", s[i:]).start()
b = s[i:j]
assert "      - browser-policy\n" in b, "wardryx has no browser-policy line"
open("compose.yaml", "w").write(s[:i] + b.replace("      - browser-policy\n", "", 1) + s[j:])')" \
	"browser-policy members are"

run_case "network-membership: browser-policy is not internal" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "  browser-policy:\n    internal: true\n", "  browser-policy:\n")')" \
	"network browser-policy must be internal"

# ---- no-provider-key-outside-the-gateway (CLAUDE.md invariant 39, wave 1 S1) ----
# The provider key is held by the gateway: read from a file mounted read only into the
# door that uses it, never a value in another service's environment, and written by the
# installer 0400 and owned by the gateway's uid.
run_case "no-provider-key-outside-the-gateway: the console gets the provider key back" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}\n", "      GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}\n      ANTHROPIC_API_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}\n")')" \
	"carries ANTHROPIC_API_KEY as an environment value"

run_case "no-provider-key-outside-the-gateway: Felyx reads the provider key by reference" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_COPILOT_API_KEY_REF: env:GENARYX_COPILOT_FUSE_KEY\n", "      GENARYX_COPILOT_API_KEY_REF: env:GENARYX_COPILOT_KEY\n")')" \
	"takes its key from env:GENARYX_COPILOT_KEY"

run_case "no-provider-key-outside-the-gateway: the gateway loses its key file" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_UPSTREAM_KEY_FILE: ${GATEWAY_UPSTREAM_KEY_FILE:-}\n", "")')" \
	"sets no TOKENFUSE_UPSTREAM_KEY_FILE"

run_case "no-provider-key-outside-the-gateway: the OpenAI door reads the Anthropic key file" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'door("TOKENFUSE_UPSTREAM_KEY_FILE: ${OPENAI_DOOR_UPSTREAM_KEY_FILE:-}", "TOKENFUSE_UPSTREAM_KEY_FILE: ${GATEWAY_UPSTREAM_KEY_FILE:-}")')" \
	"reads TOKENFUSE_UPSTREAM_KEY_FILE"

run_case "no-provider-key-outside-the-gateway: the gateway mounts its key directory read-write" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      - ./upstream/anthropic:/run/upstream:ro\n", "      - ./upstream/anthropic:/run/upstream:rw\n")')" \
	"does not mount ./upstream/anthropic at /run/upstream read only"

run_case "no-provider-key-outside-the-gateway: the console mounts the Anthropic key directory" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      - ./closure:/run/closure:ro\n", "      - ./closure:/run/closure:ro\n      - ./upstream/anthropic:/run/upstream:ro\n")')" \
	"mounts /run/upstream, the provider key's directory"

run_case "no-provider-key-outside-the-gateway: the installer stops writing the key file" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("install.sh", "# upstream-key: begin\n", "# upstream-key: gone\n")')" \
	"has no '# upstream-key: begin'"

run_case "no-provider-key-outside-the-gateway: the key file is readable by everyone" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'within("install.sh", "upstream_put", "chmod 0400 \"$tmp\"", "chmod 0444 \"$tmp\"")')" \
	"does not set mode 0400 on the key file"

run_case "no-provider-key-outside-the-gateway: the gateway's key file goes back to uid 10001" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("install.sh", "UP_UID_ANTHROPIC=20010   # tokenfuse-gateway", "UP_UID_ANTHROPIC=10001   # tokenfuse-gateway")')" \
	"runs as uid 20010 in compose.yaml"

run_case "no-provider-key-outside-the-gateway: the gateway runs as a uid the key file is not given to" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "    user: \"20010:10001\"", "    user: \"20099:10001\"")')" \
	"runs as uid 20099 in compose.yaml"

run_case "no-provider-key-outside-the-gateway: Felyx's key is moved without the operator's word" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("install.sh", "elif [ \"$UP_ADOPT_COPILOT\" = 1 ] && [ ! -f", "elif [ ! -f")')" \
	"without the operator's GATEWAY_HOLDS_COPILOT_KEY=1"

run_case "no-provider-key-outside-the-gateway: a box with only Felyx's key is no longer stopped" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("install.sh", "the provider key Felyx used before 1.2.0", "an older key")')" \
	"does not stop a box whose only provider key is GENARYX_COPILOT_KEY"

run_case "no-provider-key-outside-the-gateway: a re-owned key file is left readable by everyone" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("install.sh", "chmod 0400 \"$1\"", "chmod 0444 \"$1\"")')" \
	"does not set mode 0400 on an existing key file it re-owns"

run_case "no-provider-key-outside-the-gateway: a harmless variable is not a fault" pass \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}\n", "      GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}\n      GATE_HARMLESS_NOTE: \"one\"\n")')"

run_case "no-provider-key-outside-the-gateway: no gateway left to judge" fail \
	'./scripts/no-provider-key-outside-the-gateway.sh' \
	"$(py 'edit_all("compose.yaml", "command: [\"/usr/local/bin/tokenfuse\"]", "command: [\"/usr/local/bin/tokenfuse-moved\"]")')" \
	"measured NOTHING"



# ---- agent-tokens-are-wired: vouchryx signs with keyryx (CLAUDE.md invariant 58) ----
run_case "agent-tokens-are-wired: vouchryx's default signer is the file key again" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "VOUCHRYX_SIGNER: ${VOUCHRYX_SIGNER:-keyryx}", "VOUCHRYX_SIGNER: ${VOUCHRYX_SIGNER:-file}")')" \
	"the default must be keyryx"

run_case "agent-tokens-are-wired: vouchryx does not wait for keyryx" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "      keyryx:\n        condition: service_started\n", "")')" \
	"does not wait for keyryx"

run_case "agent-tokens-are-wired: the file signer keeps a keyryx variable" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "VOUCHRYX_KEYRYX_URL: ${VOUCHRYX_KEYRYX_URL:-}", "VOUCHRYX_KEYRYX_URL: http://keyryx:4340")')" \
	"the file signer resolves VOUCHRYX_KEYRYX_URL"

run_case "agent-tokens-are-wired: under keyryx the doors read the key set once" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "      typed_set_env TOKENFUSE_DELEGATION_JWKS_URL http://vouchryx:4310/.well-known/jwks.json\n", "")')" \
	"do not poll vouchryx"

run_case "agent-tokens-are-wired: the file line stays beside the URL" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "      typed_forget_env TOKENFUSE_DELEGATION_JWKS\n", "")')" \
	"the file line stays beside the URL"

run_case "agent-tokens-are-wired: the installer writes the file line under keyryx" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  [ \"$(typed_env_get VOUCHRYX_SIGNER)\" = keyryx ] || add_env_default TOKENFUSE_DELEGATION_JWKS ", "  add_env_default TOKENFUSE_DELEGATION_JWKS ")')" \
	"writes the file line under keyryx"

run_case "agent-tokens-are-wired: the file signer keeps polling" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", " VOUCHRYX_KEYRYX_ROOT_PIN TOKENFUSE_DELEGATION_JWKS_URL\n", " VOUCHRYX_KEYRYX_ROOT_PIN\n")')" \
	"the file signer keeps the URL line"

run_case "agent-tokens-are-wired: a token can arrive before its key" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "      KEYRYX_PUBLISH_AHEAD: 2m\n", "      KEYRYX_PUBLISH_AHEAD: 1m\n")')" \
	"KEYRYX_PUBLISH_AHEAD is"

run_case "agent-tokens-are-wired: the install never asks whether vouchryx can sign" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  check \"vouchryx holds a certified key, so it can issue a token\" \"vouchryx_can_sign\"\n", "")')" \
	"never asks whether vouchryx can sign"

run_case "agent-tokens-are-wired: the readiness check asks the wrong question" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "    probe http://vouchryx:4310/healthz && return 0\n", "    probe http://vouchryx:4310/.well-known/jwks.json && return 0\n")')" \
	"does not read /healthz"

run_case "agent-tokens-are-wired: vouchryx is started before its root pin is taken" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  vouchryx_signer_apply\n  \"${COMPOSE[@]}\" --profile delegation up -d vouchryx\n", "  \"${COMPOSE[@]}\" --profile delegation up -d vouchryx\n  vouchryx_signer_apply\n")')" \
	"does not call vouchryx_signer_apply before"

run_case "agent-tokens-are-wired: the file signer leaves its keyryx lines in .env" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "typed_forget_env VOUCHRYX_KEYRYX_URL VOUCHRYX_KEYRYX_CONSUMER VOUCHRYX_KEYRYX_SOCKET VOUCHRYX_KEYRYX_CREDENTIAL_FILE VOUCHRYX_KEYRYX_ROOT_PIN", ":")')" \
	"left keyryx lines in .env"

run_case "agent-tokens-are-wired: a re-run replaces the root pin" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "      if [ -z \"$(typed_env_get VOUCHRYX_KEYRYX_ROOT_PIN)\" ]; then", "      if true; then")')" \
	"replaced the root pin already in .env"

run_case "agent-tokens-are-wired: the root pin accepts an ES384 kid of the wrong length" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "[[ \"$k\" =~ $re_es ]] || return 1", "[[ -n \"$k\" ]] || return 1")')" \
	"was accepted"

run_case "agent-tokens-are-wired: the root pin accepts an ML-DSA-65 kid without its prefix" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "[[ \"$k\" =~ $re_ml ]] || return 1", "[[ -n \"$k\" ]] || return 1")')" \
	"was accepted"

# ---- agent-tokens-are-wired (CLAUDE.md invariant 40, wave 1 S4) ----------------
# The agent's own token is accepted only where it is verified: required by default (CLAUDE.md
# invariant 47), and the two doors check it against vouchryx for their own audience, against a revocation list
# that fails closed, and vouchryx publishes nothing and keeps the enrolment secret out of .env.
run_case "agent-tokens-are-wired: the switch is off by default" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit_all("compose.yaml", "TOKENFUSE_AGENT_TOKENS: ${TOKENFUSE_AGENT_TOKENS:-require}", "TOKENFUSE_AGENT_TOKENS: ${TOKENFUSE_AGENT_TOKENS:-off}")')" \
	"the default must be require"

run_case "agent-tokens-are-wired: the gateway names no static-key list" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_AGENT_TOKENS_STATIC_KEYS: ${TOKENFUSE_AGENT_TOKENS_STATIC_KEYS:-}\n", "")')" \
	"has no TOKENFUSE_AGENT_TOKENS_STATIC_KEYS"

run_case "agent-tokens-are-wired: the broker names no static-key list" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS: ${TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS:-}\n", "")')" \
	"has no TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS"

run_case "agent-tokens-are-wired: the installer writes accept again" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  identity_env_set TOKENFUSE_AGENT_TOKENS require\n", "  identity_env_set TOKENFUSE_AGENT_TOKENS accept\n")')" \
	"still writes accept"

run_case "agent-tokens-are-wired: wardryx names another audience" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  identity_env_set WARDRYX_AGENT_TOKEN_AUDIENCES \"$AGENT_AUDIENCE\"\n", "  identity_env_set WARDRYX_AGENT_TOKEN_AUDIENCES \"https://other.example\"\n")')" \
	"does not write 'identity_env_set WARDRYX_AGENT_TOKEN_AUDIENCES"

run_case "agent-tokens-are-wired: wardryx polls no revocation list" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  identity_env_set WARDRYX_AGENT_TOKEN_REVOCATION_URL http://vouchryx:4310/v1/revocations\n", "")')" \
	"WARDRYX_AGENT_TOKEN_REVOCATION_URL http://vouchryx:4310/v1/revocations"

run_case "agent-tokens-are-wired: wardryx does not name the broker's door" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", ",http://tokenfuse-mcp-broker:4200,http://$GATEWAY_PROBE:4100", ",http://$GATEWAY_PROBE:4100")')" \
	"door origins do not name the gateway and the broker"

run_case "agent-tokens-are-wired: the off path keeps its static-key list" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "TOKENFUSE_AGENT_TOKENS_STATIC_KEYS TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS; do", "TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS; do")')" \
	"does not clear the static-key lists"

run_case "agent-tokens-are-wired: the allow-list drops felyx" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "named=\"felyx broker costcrew\"", "named=\"broker costcrew\"")')" \
	"H. a fresh box names felyx"

run_case "agent-tokens-are-wired: the allow-list lists a key the box does not hold" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "    case \"$have\" in *\" $id \"*) ;; *) continue ;; esac\n", "")')" \
	"a key the box does not hold is never named"

run_case "agent-tokens-are-wired: a re-run drops an existing key id" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "for id in $named $EXISTING_GATEWAY_IDS $STATIC_KEY_IDS_LIST; do", "for id in $named $STATIC_KEY_IDS_LIST; do")')" \
	"H. a box from before the list keeps its own keys"

run_case "agent-tokens-are-wired: the gateway's audience is empty" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DELEGATION_AUDIENCE: ${TOKENFUSE_DELEGATION_AUDIENCE:-}\n", "      TOKENFUSE_DELEGATION_AUDIENCE: \"\"\n")')" \
	"is empty"

run_case "agent-tokens-are-wired: the revocation list fails open" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit_all("compose.yaml", "TOKENFUSE_DELEGATION_REVOCATIONS_FAILMODE: closed", "TOKENFUSE_DELEGATION_REVOCATIONS_FAILMODE: open")')" \
	"does not fail closed"

run_case "agent-tokens-are-wired: the gateway polls no revocation list" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit_all("compose.yaml", "      TOKENFUSE_DELEGATION_REVOCATIONS: ${TOKENFUSE_DELEGATION_REVOCATIONS:-}\n", "      TOKENFUSE_DELEGATION_REVOCATIONS: \"\"\n")')" \
	"polls no revocation list"

run_case "agent-tokens-are-wired: the broker's taint-gateway key file is gone" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_TAINT_GATEWAY_KEY_FILE: ${BROKER_GATEWAY_KEY_FILE:-}\n", "      TOKENFUSE_MCP_TAINT_GATEWAY_KEY_FILE: \"\"\n")')" \
	"reads its taint-gateway key from"

run_case "agent-tokens-are-wired: the broker does not mount its key directory" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "      - ./broker:/run/broker:ro\n", "")')" \
	"does not mount ./broker at /run/broker read only"

run_case "agent-tokens-are-wired: vouchryx publishes a port" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "    environment:\n      # keyryx unless .env says file", "    ports:\n      - \"127.0.0.1:4310:4310\"\n    environment:\n      # keyryx unless .env says file")')" \
	"publishes ports"

run_case "agent-tokens-are-wired: the installer writes the enrolment secret to .env" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  identity_env_set VOUCHRYX_AGENTS \"$AGENT_TOKEN_AGENT|agents|local|sha256:$digest\"\n", "  identity_env_set VOUCHRYX_AGENTS \"$AGENT_TOKEN_AGENT|agents|local|sha256:$digest\"\n  identity_env_set ENROL_SECRET \"$secret\"\n")')" \
	"writes an enrolment secret into .env"

run_case "agent-tokens-are-wired: the broker names a different audience from the gateway" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DELEGATION_AUDIENCE: ${MCP_BROKER_DELEGATION_AUDIENCE:-}\n", "      TOKENFUSE_DELEGATION_AUDIENCE: ${MCP_BROKER_DELEGATION_AUDIENCE:-}/other\n")')" \
	"must verify at both doors"

run_case "agent-tokens-are-wired: the installer names an audience that is not https" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "AGENT_AUDIENCE=\"https://stack-single.$td\"", "AGENT_AUDIENCE=\"http://stack-single.$td\"")')" \
	"names no https audience"

run_case "agent-tokens-are-wired: the installer writes the audience as a plain origin again" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  identity_env_set VOUCHRYX_ALLOWED_AUDIENCES \"$AGENT_AUDIENCE${VX_PEER_AUDIENCE:+,$VX_PEER_AUDIENCE}\"\n", "  identity_env_set VOUCHRYX_ALLOWED_AUDIENCES \"http://$GATEWAY_PROBE:4100\"\n")')" \
	"does not write the allowed audience from AGENT_AUDIENCE"

run_case "agent-tokens-are-wired: a reworded comment is not a fault" pass \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "# What this does NOT do, named here", "# What this does not do, named here")')"

run_case "agent-tokens-are-wired: no vouchryx service left to judge" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("compose.yaml", "  vouchryx:\n    <<: [*restart, *baseline]\n", "  vouchryx-moved:\n    <<: [*restart, *baseline]\n")')" \
	"measured NOTHING"

# invariant 41: no plane writes another plane's stream. Each case plants one
# fault in the compose file or the installer, and the gate must go red on it.
run_case "no-plane-writes: two producers run as one uid" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "    user: \"20010:10001\"\n", "    user: \"20013:10001\"\n")')" \
	"tokenfuse-cloud"

run_case "no-plane-writes: a stream is world-readable (0644)" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "chown 20001:10001 /vol/events/wardryx.ndjson; chmod 0640 /vol/events/wardryx.ndjson", "chown 20001:10001 /vol/events/wardryx.ndjson; chmod 0644 /vol/events/wardryx.ndjson")')" \
	"want 0640"

run_case "no-plane-writes: the bus directory is group-writable" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "chown 0:10001 /vol/events; chmod 0751 /vol/events", "chown 0:10001 /vol/events; chmod 2775 /vol/events")')" \
	"bus directory"

run_case "no-plane-writes: a reworded comment in init-volumes is not a fault" pass \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "# Invariant 41. The bus directory is", "# Invariant 41: the bus directory is")')"

# The console journals every privileged command, a person's grant among them, and refuses one it cannot
# journal; until 2026-11-12 no stream was made for it and this gate said OK.
run_case "no-plane-writes: idryx serve and the sweep run as one uid" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "    user: \"20004:10001\"\n", "    user: \"65532:10001\"\n")')" \
	"idryx.ndjson is owned by 20004:10001 but its writer idryx-detect runs as 65532"

run_case "no-plane-writes: the risk journal is given to another uid" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "chown 65532:10001 /vol/events/idryx-risk.ndjson", "chown 20004:10001 /vol/events/idryx-risk.ndjson")')" \
	"idryx-risk.ndjson is owned by 20004:10001 but its writer idryx runs as 65532"

run_case "no-plane-writes: the sweep writes the risk journal too" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "      IDRYX_EVENTS: /var/lib/stack/events/idryx.ndjson\n", "      IDRYX_EVENTS: /var/lib/stack/events/idryx.ndjson\n      IDRYX_RISK_EVENTS: /var/lib/stack/events/idryx-risk.ndjson\n")')" \
	"idryx-risk.ndjson has 2 writers"

run_case "no-plane-writes: the console's stream is not created" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "        [ -e /vol/events/console.ndjson ] || : > /vol/events/console.ndjson\n        chown 10001:10001 /vol/events/console.ndjson; chmod 0640 /vol/events/console.ndjson\n", "")')" \
	"console mounts the bus read-write and writes no stream"

run_case "no-plane-writes: the console's stream is given to another uid" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "chown 10001:10001 /vol/events/console.ndjson;", "chown 20001:10001 /vol/events/console.ndjson;")')" \
	"console.ndjson is owned by 20001:10001"

run_case "no-plane-writes: a reader at the console's uid is given the bus read-write" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("compose.yaml", "the mount says so rather than the code being trusted to.\n      - events:/var/lib/stack/events:ro\n", "the mount says so rather than the code being trusted to.\n      - events:/var/lib/stack/events\n")')" \
	"record-seal mounts the bus read-write and writes no stream"

run_case "no-plane-writes: the console looks for its file outside the bus" fail \
	'./scripts/no-plane-writes-another-planes-stream.sh' \
	"$(py 'edit("install.sh", "    \"dir\": \"/var/lib/stack/events\",\n", "    \"dir\": \"/var/lib/stack/console-events\",\n")')" \
	"which is not the bus it mounts"

# invariant 43: the root keys are files, never environment values or .env lines.
run_case "keyryx-root: a root key is written into .env" fail \
	'./scripts/keyryx-root-is-not-in-env.sh' \
	"$(py 'edit("install.sh", "keyryx_root_key() { # FILE UID: create FILE with 32 random bytes when absent\n", "keyryx_root_key() { # FILE UID: create FILE with 32 random bytes when absent\n  add_env_default KEYRYX_ROOT_KEY \"x\"\n")')" \
	"KEYRYX_ROOT_KEY"

run_case "keyryx-root: custody interpolates its root key from .env" fail \
	'./scripts/keyryx-root-is-not-in-env.sh' \
	"$(py 'edit("compose.yaml", "      KEYRYX_DATA: /var/lib/keyryx\n", "      KEYRYX_DATA: /var/lib/keyryx\n      KEYRYX_ROOT_KEY: ${KEYRYX_ROOT_KEY:?set by install.sh}\n")')" \
	"KEYRYX_ROOT_KEY"

run_case "keyryx-root: a reworded comment in install.sh is not a fault" pass \
	'./scripts/keyryx-root-is-not-in-env.sh' \
	"$(py 'edit("install.sh", "# Two root keys, one per role, each 32 random bytes (64 hex characters), written ONCE", "# Two root keys, one for each role, each 32 random bytes (64 hex characters), written ONCE")')"

# invariant 43: the witness is a process apart from custody.
run_case "witness-is-separate: the witness runs under custody's uid" fail \
	'./scripts/witness-is-separate.sh' \
	"$(py 'edit("compose.yaml", "    user: \"20100:10001\"\n", "    user: \"20101:10001\"\n")')" \
	"same uid"

run_case "witness-is-separate: the witness mounts custody's state" fail \
	'./scripts/witness-is-separate.sh' \
	"$(py 'edit("compose.yaml", "      - keyryxwitness:/var/lib/keyryx-witness\n", "      - keyryxwitness:/var/lib/keyryx-witness\n      - keyryxstate:/var/lib/keyryx-custody-peek\n")')" \
	"share state"

run_case "witness-is-separate: the witness has a network" fail \
	'./scripts/witness-is-separate.sh' \
	"$(py 'edit("compose.yaml", "    network_mode: none\n", "    networks:\n      - core\n")')" \
	"has a network"

run_case "witness-is-separate: a reworded comment in the witness block is not a fault" pass \
	'./scripts/witness-is-separate.sh' \
	"$(py 'edit("compose.yaml", "# No network at all: the witness has nothing", "# No network at all, the witness has nothing")')"

run_case "witness-is-separate: no keyryx service left to judge" fail \
	'./scripts/witness-is-separate.sh' \
	"$(py 'edit("compose.yaml", "  keyryx-witness:\n", "  keyryx-witness-moved:\n")')" \
	"measured nothing"

# invariant 54: the witness's findings reach heraldyx and the console, read only,
# and the witness never writes the bus it witnesses.
run_case "keyryx-alerts: the witness writes its findings onto the bus" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "      KEYRYX_WITNESS_ALERTS: /var/lib/keyryx-alerts/keyryx.ndjson\n", "      KEYRYX_WITNESS_ALERTS: /var/lib/stack/events/keyryx.ndjson\n")')" \
	"on the bus it witnesses"

run_case "keyryx-alerts: the witness mounts the bus read-write" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "      # (invariant 54). Its findings go to keyryxalerts above.\n      - events:/var/lib/stack/events:ro\n", "      # (invariant 54). Its findings go to keyryxalerts above.\n      - events:/var/lib/stack/events\n")')" \
	"mounts the events volume read-write"

run_case "keyryx-alerts: the findings go back to the witness's state volume" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "      KEYRYX_WITNESS_ALERTS: /var/lib/keyryx-alerts/keyryx.ndjson\n", "      KEYRYX_WITNESS_ALERTS: /var/lib/keyryx-witness/keyryx.ndjson\n")')" \
	"its state volume"

run_case "keyryx-alerts: heraldyx mounts the findings read-write" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "      - keyryxalerts:/var/lib/keyryx-alerts:ro\n      - heraldyxstate:", "      - keyryxalerts:/var/lib/keyryx-alerts\n      - heraldyxstate:")')" \
	"heraldyx mounts the witness's findings volume keyryxalerts read-write"

run_case "keyryx-alerts: heraldyx is not told to read the findings" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "      HERALDYX_EVENTS: /var/lib/stack/events,/var/lib/keyryx-alerts/keyryx.ndjson\n", "      HERALDYX_EVENTS: /var/lib/stack/events\n")')" \
	"heraldyx does not read the witness's findings"

run_case "keyryx-alerts: the console is not told to read the findings" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_EVENTS_EXTRA: /var/lib/keyryx-alerts/keyryx.ndjson\n", "")')" \
	"console does not read the witness's findings"

run_case "keyryx-alerts: the findings file is writable by the readers' group" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "chmod 0640 /vol/keyryxalerts/keyryx.ndjson", "chmod 0660 /vol/keyryxalerts/keyryx.ndjson")')" \
	"want 0640"

run_case "keyryx-alerts: the witness owns its findings directory" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "chown 0:10001 /vol/keyryxalerts; chmod 0750", "chown 20100:10001 /vol/keyryxalerts; chmod 0750")')" \
	"want root (0)"

run_case "keyryx-alerts: a link planted at the findings file is not removed" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "then rm -rf /vol/keyryxalerts/keyryx.ndjson; fi", "then :; fi")')" \
	"leaves a symlink"

run_case "keyryx-alerts: the findings file is given away with a chown that follows links" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "chown -h 20100:10001 /vol/keyryxalerts/keyryx.ndjson", "chown 20100:10001 /vol/keyryxalerts/keyryx.ndjson")')" \
	"without chown -h"

run_case "keyryx-alerts: heraldyx is handed the findings directory, not the file" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "      HERALDYX_EVENTS: /var/lib/stack/events,/var/lib/keyryx-alerts/keyryx.ndjson\n", "      HERALDYX_EVENTS: /var/lib/stack/events,/var/lib/keyryx-alerts\n")')" \
	"heraldyx does not read the witness's findings"

run_case "keyryx-alerts: the console is handed the findings directory, not the file" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "      GENARYX_EVENTS_EXTRA: /var/lib/keyryx-alerts/keyryx.ndjson\n", "      GENARYX_EVENTS_EXTRA: /var/lib/keyryx-alerts\n")')" \
	"console does not read the witness's findings"

run_case "keyryx-alerts: a reworded comment beside the findings volume is not a fault" pass \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "# The one volume besides its state that the witness writes: its findings.", "# The one volume besides its state the witness writes, its findings.")')"

run_case "keyryx-alerts: no witness service left to judge" fail \
	'./scripts/keyryx-alerts-reach-readers.sh' \
	"$(py 'edit("compose.yaml", "  keyryx-witness:\n", "  keyryx-witness-moved:\n")')" \
	"measured nothing"

run_case "bus-names: the witness's findings file loses its keyryx stem" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "      KEYRYX_WITNESS_ALERTS: /var/lib/keyryx-alerts/keyryx.ndjson\n", "      KEYRYX_WITNESS_ALERTS: /var/lib/keyryx-alerts/alerts.ndjson\n")')" \
	"\`alerts\` is not a stream name"

run_case "bus-names: the heraldyx pin goes back before the keyryx source" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/heraldyx:v0.11.0@", "ghcr.io/taipanbox/heraldyx:v0.7.0@")')" \
	"keyryx.ndjson is on this bus and compose.yaml pins heraldyx v0.7.0"


# ---- images-are-digest-pinned and images-are-verified (CLAUDE.md invariant 44) --
run_case "images-are-digest-pinned: a published image loses its digest" fail \
	'./scripts/images-are-digest-pinned.sh' \
	"$(py 'edit("compose.yaml", "trailryx-node:v1.10.0@sha256:4b5d32af628518a719ff7ab605b8b5111c9b71dd62423d3d5abae47e2cf56140}", "trailryx-node:v1.10.0}")')" \
	"trailryx-node:v1.10.0 is not pinned"

run_case "images-are-digest-pinned: a digest is cut short" fail \
	'./scripts/images-are-digest-pinned.sh' \
	"$(py 'edit("compose.yaml", "trailryx-node:v1.10.0@sha256:4b5d32af628518a719ff7ab605b8b5111c9b71dd62423d3d5abae47e2cf56140}", "trailryx-node:v1.10.0@sha256:ab305ac6a65444e08090b56d6f666498b56d560f7351c96a8a84137ece9e6d3}")')" \
	"is not pinned by a full sha256 digest"

run_case "images-are-digest-pinned: the third-party postgres loses its digest" fail \
	'./scripts/images-are-digest-pinned.sh' \
	"$(py 'edit("compose.yaml", "postgres:16-alpine@sha256:a0aa83bb6b608d6d3471e79745b6be0fd25f09d1ae6a2ad87bb4b0074816ffbf", "postgres:16-alpine")')" \
	"postgres:16-alpine is not pinned"

run_case "images-are-digest-pinned: the installer names a digest compose does not run" fail \
	'./scripts/images-are-digest-pinned.sh' \
	"$(py 'edit_all("install.sh", "0aaf17ff07b47313fad59057432778bf36420e1fed8f6cf7c451be66cf9b55cd", "1111111111111111111111111111111111111111111111111111111111111111")')" \
	"pinned to a digest compose.yaml does not run"

run_case "images-are-digest-pinned: the installer runs its helper by tag" fail \
	'./scripts/images-are-digest-pinned.sh' \
	"$(py 'edit("install.sh", "probe() { docker run --rm --network \"$NET\" \"$BUSYBOX_IMAGE\"", "probe() { docker run --rm --network \"$NET\" alpine:3")')" \
	"docker run names its image as alpine:3"

run_case "images-are-digest-pinned: the helper image is not the one compose runs" fail \
	'./scripts/images-are-digest-pinned.sh' \
	"$(py 'edit("install.sh", "BUSYBOX_IMAGE=busybox:1.36@sha256:7", "BUSYBOX_IMAGE=busybox:1.36@sha256:8")')" \
	"which compose.yaml does not run"

run_case "images-are-digest-pinned: CI runs the helper by tag" fail \
	'./scripts/images-are-digest-pinned.sh' \
	"$(py 'edit(".github/workflows/install.yml", "--network agent-stack_callbacks \"$BUSYBOX\"", "--network agent-stack_callbacks busybox:1.36")')" \
	"busybox is named by tag only"

run_case "images-are-digest-pinned: no image line left to judge" fail \
	'./scripts/images-are-digest-pinned.sh' \
	"$(py 'edit_all("compose.yaml", "    image: ", "    imagex: ")')" \
	"measured NOTHING"

run_case "images-are-digest-pinned: a reworded comment is not a fault" pass \
	'./scripts/images-are-digest-pinned.sh' \
	"$(py 'edit("install.sh", "# ---- 3c. the images, pulled ", "# ---- 3c. the images, pulled and checked ")')"

run_case "images-are-verified: the pull comes before the check" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "        image_verify \"$img\"\n        note \"pulling $img\"\n        docker pull -q \"$img\" >/dev/null || die \"could not pull $img\"\n", "        note \"pulling $img\"\n        docker pull -q \"$img\" >/dev/null || die \"could not pull $img\"\n        image_verify \"$img\"\n")')" \
	"pulls before it verifies"

run_case "images-are-verified: a refused signature does not stop the install" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "die \x22could not check the signature of $name", "note \x22could not check the signature of $name")')" \
	"did not stop the install"

run_case "images-are-verified: the signer accepts any identity" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "TAIPANBOX/%s/", "[^@]*%.0s/")')" \
	"accepts a sibling repository"

run_case "images-are-verified: one signer for the whole account again" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "--certificate-identity-regexp \"$signer\"", "--certificate-identity-regexp \x27^https://github\\.com/TAIPANBOX/[A-Za-z0-9._-]+/\\.github/workflows/(release|tunnel-images)\\.yml@refs/tags/v[0-9][A-Za-z0-9._+-]*$\x27")')" \
	"a gateway image signed by wardryx's release workflow was pulled"

run_case "images-are-verified: a row names another image's repository" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "tokenfuse tokenfuse release.yml", "tokenfuse wardryx release.yml")')" \
	"the signer of tokenfuse accepts a sibling repository"

run_case "images-are-verified: an image with no row is waved through" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "    *) die \"no signer is known for $name,", "    *) return 0; die \"no signer is known for $name,")')" \
	"an image with no signer here, was pulled"

run_case "images-are-verified: compose runs an image with no row" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/heraldyx:v", "ghcr.io/taipanbox/heraldyx-next:v")')" \
	"heraldyx-next:v0.11.0 has no signer"

run_case "images-are-verified: a name is matched by its beginning" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "[ \"$name\" = \"${BASH_REMATCH[1]}\" ] || continue", "[[ \"${BASH_REMATCH[1]}\" == \"$name\"* ]] || continue")')" \
	"answers for a name that only starts like a row"

run_case "images-are-verified: a name is matched by a row it begins" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "[ \"$name\" = \"${BASH_REMATCH[1]}\" ] || continue", "[[ \"$name\" == \"${BASH_REMATCH[1]}\"* ]] || continue")')" \
	"answers for a name a row only starts with"

run_case "images-are-verified: the name is read from the tag" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "[ \"$name\" = \"${BASH_REMATCH[1]}\" ] || continue", "[ \"$name\" = \"${BASH_REMATCH[1]}\" ] || [ \":$name\" = \"${BASH_REMATCH[2]}\" ] || continue")')" \
	"answers for a tag that is another image's name"

run_case "images-are-verified: a row's name is taken as a pattern" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "([a-z0-9._-]+)(:", "([^:@]+)(:"); edit("install.sh", "taipanbox/[a-z0-9._-]+([:@]", "taipanbox/[^:@]+([:@]"); edit("install.sh", "[ \"$name\" = \"${BASH_REMATCH[1]}\" ] || continue", "[[ \"$name\" == ${BASH_REMATCH[1]} ]] || continue")')" \
	"answers for a glob"

run_case "images-are-verified: the environment replaces the table" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "done <<<\"$IMAGE_SIGNERS\"\n", "done <<<\"${SIGNERS:-$IMAGE_SIGNERS}\"\n"); edit("scripts/images-are-verified.sh", "nosuchimage wardryx release.yml\")", "nosuchimage wardryx release.yml\", SIGNERS=\"nosuchimage wardryx release.yml\")")')" \
	"answers for a name with no row"

run_case "images-are-verified: a reference with no digest is accepted" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "@sha256:[0-9a-f]{64}$ ]] || return 2", "(@sha256:[0-9a-f]{64})?$ ]] || return 2")')" \
	"an image of ours named by tag alone was pulled"

run_case "images-are-verified: a second table is written further down" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "  profiles=()\n", "  profiles=()\n  IMAGE_SIGNERS=\"$IMAGE_SIGNERS\"\n")')" \
	"set in more than one place"

run_case "images-are-verified: cosign is run outside the one mapping" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "  profiles=()\n", "  profiles=()\n  \"$STACK_DIR/bin/cosign\" verify --certificate-identity-regexp . x\n")')" \
	"in a place other than image_verify"

run_case "images-are-verified: the optional profiles are not checked" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "  done <<<\"$optional\"\n", "  done <<<\"\"\n")')" \
	"did not check costcrew exactly once"

run_case "images-are-verified: the operator's profiles are left out of the optional check" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "for p in $PROFILES_INSTALLED $PROFILES_OPERATOR; do every", "for p in $PROFILES_INSTALLED; do every")')" \
	"did not check costcrew exactly once"

run_case "images-are-verified: the key generator runs an unchecked image" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "      vx_keygen_image_check \"$VX_KEYGEN_IMAGE\"\n", "")')" \
	"runs vouchryx's key generator from an image whose signature was not checked first"

run_case "images-are-verified: another registry's image is waved through" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "  docker image inspect \"$1\" >/dev/null 2>&1 \\\n    || die \"$1 is not one of ours", "  true \\\n    || die \"$1 is not one of ours")')" \
	"which is not ours and not on the box, did not stop the install"

run_case "images-are-verified: a local build keeps its Docker Hub name in .env" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "    want=\"stack.invalid/$name:dev\"", "    want=\"stack/$name:dev\"")')" \
	"still names an image docker would pull from Docker Hub"

run_case "images-are-verified: a missing local build keeps its line in .env" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "      typed_forget_env \"$var\"\n      note", "      note")')" \
	"was not put back to the published pin"

run_case "images-are-verified: the local names are never settled" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "\nlocal_images_settle\n", "\n")')" \
	"does not settle the local names"

run_case "images-are-verified: a line the installer never wrote is rewritten" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "      \"stack/$name:dev\"|\"$want\") ;;", "      stack/*:dev|\"$want\") ;;")')" \
	"a line the installer never writes was changed"

run_case "images-are-verified: an image name goes into .env beside the settling" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "\nlocal_images_settle\n", "\nlocal_images_settle\nadd_env_default MOCKRYX_IMAGE stack/mockryx:dev\n")')" \
	"beside the one place that settles them"

run_case "images-are-verified: a built image has no row in the table of local names" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "SCOPYX_BROWSER_IMAGE scopyx-browser\n", "")')" \
	"builds scopyx-browser and the table of local names has no row for it"

run_case "images-are-verified: a build from source takes any image name" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "      ?*) image_outside \"$img\" ;;\n    esac\n  done < <(printf", "      ?*) ;;\n    esac\n  done < <(printf")')" \
	"on a build from source, did not stop the install"

run_case "images-are-verified: a made-up local name passes for a build" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "    [ \"$1\" = \"stack.invalid/$name:dev\" ] || continue\n", "    [[ \"$1\" == stack.invalid/*:dev ]] || continue\n    [ -n \"${BUILD_FROM_SOURCE:-}\" ] && return 0\n")')" \
	"stack.invalid/x:dev, on a build from source, did not stop the install"

run_case "images-are-verified: an image with no record is renamed as built here" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "    esac\n    if local_image_is_ours \"$name\"; then", "    esac\n    if docker image inspect \"stack/$name:dev\" >/dev/null 2>&1; then docker tag \"stack/$name:dev\" \"$want\"; typed_set_env \"$var\" \"$want\"\n    elif local_image_is_ours \"$name\"; then")')" \
	"an image was given another name"

run_case "images-are-verified: a tag is taken as evidence of a build" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "  grep -qxF -- \"$1 $id\" \"$STACK_DIR/.local-images\" 2>/dev/null\n", "  true\n")')" \
	"HERALDYX_IMAGE names an image this box has no record of building"

run_case "images-are-verified: the recorded id is not compared" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "grep -qxF -- \"$1 $id\" \"$STACK_DIR/.local-images\"", "grep -q -- \"^$1 \" \"$STACK_DIR/.local-images\"")')" \
	"an image whose id is not the recorded one runs as built here"

run_case "images-are-verified: a build leaves no record" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "    local_image_built scopyx-browser\n", "")')" \
	"builds scopyx-browser and records no image id for it"

run_case "images-are-verified: an image is built under a Docker Hub name again" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "-t stack.invalid/caddy:dev", "-t stack/caddy:dev")')" \
	"builds an image under a name docker would pull from Docker Hub"

run_case "images-are-verified: the record is readable by everyone" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "  if ! ( umask 077\n    { grep -v \"^$1 \"", "  if ! ( umask 022\n    { grep -v \"^$1 \"")')" \
	"is not root's alone"

run_case "images-are-verified: the installer's own profiles are left out of the optional check" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "for p in $PROFILES_INSTALLED $PROFILES_OPERATOR; do every", "for p in $PROFILES_OPERATOR; do every")')" \
	"did not check typryx exactly once"

run_case "images-are-verified: a profile only the override file has is not seen" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "local p every=(--profile \x27*\x27)", "local p every=()")')" \
	"did not check agent-conform exactly once"

run_case "images-are-verified: an older local name compose resolved is waved through" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "    if [ \"$old\" = \"$name\" ] || [ \"$old\" = genaryx-console ]; then", "    if false; then")')" \
	"is not refused as a Docker Hub name"

run_case "images-are-verified: Docker Hub's host before an older local name hides it" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "      \"\"|docker.io|*.docker.io|docker.io:*|*.docker.io:*) old", "      \"\") old")')" \
	"is not refused as a Docker Hub name"

run_case "images-are-verified: a local name is accepted without its record" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "    if docker image inspect \"$1\" >/dev/null 2>&1; then\n      die \"$1 is on this box, and", "    if false; then\n      die \"$1 is on this box, and")')" \
	"a build from source: an image under a local name that is not the recorded one did not stop the install"

run_case "images-are-verified: a build from source checks no published image" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "      ghcr.io/*) image_verify \"$img\" ;;\n      ?*) image_outside \"$img\" ;;\n    esac\n  done < <(printf", "      ghcr.io/*) ;;\n      ?*) image_outside \"$img\" ;;\n    esac\n  done < <(printf")')" \
	"a build from source did not check the published wardryx exactly once"

run_case "images-are-verified: a build starts from an image nobody checked" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "    build_bases_verify genaryx-a360/Dockerfile\n", "")')" \
	"builds genaryx-a360/Dockerfile without checking"

run_case "images-are-verified: the bases of a build are read and not checked" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "  while read -r img; do image_verify \"$img\"; done <<<\"$bases\"", "  :")')" \
	"a base of a build signed by a sibling did not stop the install"

run_case "images-are-verified: an odd name is refused for a missing digest" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "  [[ \"$1\" =~ ^ghcr\\.io/taipanbox/[a-z0-9._-]+([:@].*)?$ ]] || return 1", "  [[ \"$1\" == ghcr.io/taipanbox/* ]] || return 1")')" \
	"is refused for another reason than its name"

run_case "delegation-key-reused-on-rerun: an image from another registry mints a key" fail \
	'./scripts/delegation-key-reused-on-rerun.sh' \
	"$(py 'edit("install.sh", "      *) image_outside \"$1\" ;;\n    esac\n  }", "      *) ;;\n    esac\n  }")')" \
	"a key was minted after an image from another registry"

run_case "delegation-key-reused-on-rerun: a build from source mints with an unchecked image" fail \
	'./scripts/delegation-key-reused-on-rerun.sh' \
	"$(py 'edit("install.sh", "ghcr.io/*) cosign_install; image_verify \"$1\" ;;", "ghcr.io/*) [ -n \"${BUILD_FROM_SOURCE:-}\" ] || { cosign_install; image_verify \"$1\"; } ;;")')" \
	"a key was minted after that signature was refused on a build from source"

run_case "images-are-verified: any busybox passes as the pinned one" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "=~ ^(busybox|postgres):", "=~ (busybox|postgres):")')" \
	"evil/busybox"

run_case "images-are-verified: the issuer is another one" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "TAIPANBOX_ISSUER=\x27https://token.actions.githubusercontent.com\x27", "TAIPANBOX_ISSUER=\x27https://accounts.example.com\x27")')" \
	"not the pinned value"

run_case "images-are-verified: the signer accepts a signer from another workflow file" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "/workflows/%s@refs", "/workflows/[^@]+%.0s@refs")')" \
	"accepts another workflow file"

run_case "images-are-verified: the signer refuses the release workflow" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "mockryx mockryx release.yml", "mockryx mockryx release-x.yml")')" \
	"refuses the release identity"

run_case "images-are-verified: a refused fetch of cosign names no host" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "\x22$dest.download\x22 \x22$url\x22 -L 2>&1)\x22", "\x22$dest.download\x22 \x22$url\x22 -L 2>/dev/null)\x22")')" \
	"does not name the host that failed"

run_case "images-are-verified: an unreachable Sigstore trust root is not named" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "die \x22could not reach the Sigstore trust root at tuf-repo-cdn.sigstore.dev, so", "die \x22could not check, so")')" \
	"is not named as one, with its host"

run_case "images-are-verified: a missing signature is reported as having some" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "die \x22$name has no signature from the release workflow", "die \x22$name has no signed release from the release workflow")')" \
	"is not reported as having none"

run_case "images-are-verified: the signer accepts a branch ref" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "%s@refs/tags/v[0-9][A-Za-z0-9._+-]*$", "%s@refs/[^@]*$")')" \
	"accepts a branch ref"

run_case "images-are-verified: the verify call skips the transparency log" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "--certificate-oidc-issuer \"$TAIPANBOX_ISSUER\" \"$ref\"", "--certificate-oidc-issuer \"$TAIPANBOX_ISSUER\" --insecure-ignore-tlog \"$ref\"")')" \
	"weakens the check"

run_case "images-are-verified: a cosign binary with the wrong bytes is installed" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "\"$dest.download\" | sha256sum -c --status", "\"$dest.download\" | cat >/dev/null")')" \
	"was installed at bin/cosign"

run_case "images-are-verified: a third-party image goes to cosign" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "      ghcr.io/*)\n        # Every", "      *)\n        # Every")')" \
	"for the check to sit in"

run_case "images-are-verified: no image-verify block left to judge" fail \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "# image-verify: begin", "# image-verify: begun")')" \
	"measured NOTHING"

run_case "images-are-verified: a reworded comment in the block is not a fault" pass \
	'./scripts/images-are-verified.sh' \
	"$(py 'edit("install.sh", "# A signature is accepted only from", "# A signature is accepted solely from")')"


run_case "demo-issuer-and-smtp-tls: the migration rewrites any line naming the demo host" fail \
	'./scripts/demo-issuer-and-smtp-tls.sh' \
	"$(py 'edit("install.sh", "\x27$0 == old { print new; next } { print }\x27", "\x27$0 ~ /idp[.]stack-single[.]local/ { print new; next } { print }\x27")')" \
	"names the demo host, next to the demo line, was rewritten"

run_case "demo-issuer-and-smtp-tls: the new demo line drops |unbound" fail \
	'./scripts/demo-issuer-and-smtp-tls.sh' \
	"$(py 'edit("install.sh", "DEMO_ISSUER_NEW=\"$DEMO_ISSUER_OLD|unbound\"", "DEMO_ISSUER_NEW=\"$DEMO_ISSUER_OLD\"")')" \
	"DEMO_ISSUER_NEW is not the demo line with |unbound"

run_case "demo-issuer-and-smtp-tls: the delegation block stops migrating .env" fail \
	'./scripts/demo-issuer-and-smtp-tls.sh' \
	"$(py 'edit("install.sh", "  demo_issuer_migrate .env\n", "")')" \
	"does not call demo_issuer_migrate .env"

run_case "demo-issuer-and-smtp-tls: the mail TLS check accepts any value" fail \
	'./scripts/demo-issuer-and-smtp-tls.sh' \
	"$(py 'edit("install.sh", "case \"$1\" in \"\"|starttls|implicit|plain) return 0 ;; *) return 1 ;; esac", "case \"$1\" in *) return 0 ;; esac")')" \
	"was accepted"

run_case "demo-issuer-and-smtp-tls: plain is accepted for a host that is not loopback" fail \
	'./scripts/demo-issuer-and-smtp-tls.sh' \
	"$(py 'edit("install.sh", "if [ \"${SMTP_TLS:-}\" = plain ] && [ -n \"${SMTP_HOST:-}\" ] && ! smtp_tls_loopback \"$SMTP_HOST\"; then", "if false; then")')" \
	"was accepted for a host"

run_case "demo-issuer-and-smtp-tls: the refusal echoes the value it was given" fail \
	'./scripts/demo-issuer-and-smtp-tls.sh' \
	"$(py 'edit("install.sh", "SMTP_TLS must be starttls", "SMTP_TLS=$SMTP_TLS must be starttls")')" \
	"echoed the value"

run_case "demo-issuer-and-smtp-tls: SMTP_TLS is no longer written into .env" fail \
	'./scripts/demo-issuer-and-smtp-tls.sh' \
	"$(py 'edit("install.sh", "add_env_default SMTP_TLS   \"$(sq_ \"$SMTP_TLS\")\"\n", "")')" \
	"does not write SMTP_TLS into .env"

run_case "demo-issuer-and-smtp-tls: the demo block is gone" fail \
	'./scripts/demo-issuer-and-smtp-tls.sh' \
	"$(py 'edit("install.sh", "# demo-issuer: begin", "# demo-issuer: begun")')" \
	"measured NOTHING"

run_case "demo-issuer-and-smtp-tls: a reworded comment is not a fault" pass \
	'./scripts/demo-issuer-and-smtp-tls.sh' \
	"$(py 'edit("install.sh", "# The demo IdP\x27s line in .env.", "# The demo IdP\x27s line in the env file.")')" \
	""


run_case "no-secret-on-argv: the request helper passes the key as an argument" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "\"${hostport##*:}\"", "\"${hostport##*:}\" \"$hdrs\"")')" \
	"puts a key on the docker argument list"

run_case "no-secret-on-argv: a header goes back on a command line" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "NET=\"agent-stack_core\"\n", "NET=\"agent-stack_core\"\nlegacy_probe() { docker run --rm --network \"$NET\" busybox:1.36 wget -q -O /dev/null --header=\"Authorization: Bearer $CONSOLE_TOKEN\" \"$1\"; }\n")')" \
	"a --header or -H flag on a command line"

run_case "no-secret-on-argv: a secret expanded into a docker command is refused" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "NET=\"agent-stack_core\"\n", "NET=\"agent-stack_core\"\ndocker run --rm -e \"CHECK_SECRET=$CONSOLE_TOKEN\" busybox:1.36 true >/dev/null 2>&1 || true\n")')" \
	"a secret is expanded on a line that runs an argument-carrying program"

run_case "no-secret-on-argv: the console clone puts the token back in its URL" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "      clone --depth 1 -q \"https://github.com/TAIPANBOX/genaryx.git\"", "      clone --depth 1 -q \"https://x-access-token:${CONSOLE_TOKEN}@github.com/TAIPANBOX/genaryx.git\"")')" \
	"carries a credential in its URL"

run_case "no-secret-on-argv: the credential helper stops handing git the token" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "printf \"password=%s\\n\" \"$CONSOLE_TOKEN\"", "printf \"password=%s\\n\" \"not-the-token\"")')" \
	"does not hand git the token"

run_case "no-secret-on-argv: the console clone no longer uses a credential helper" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "git -c credential.helper=", "git -c core.abbrev=")')" \
	"clone line, so the console's token was not measured"

run_case "no-secret-on-argv: a compose command carries a secret" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("compose.yaml", "command: [\"/usr/local/bin/tokenfuse-cloud\"]", "command: [\"/usr/local/bin/tokenfuse-cloud\", \"--token=${TOKENFUSE_CLOUD_KEYS}\"]")')" \
	"a secret is expanded into a compose command"

run_case "no-secret-on-argv: the request helper is gone" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "# argv-free-http: begin", "# argv-free-http: begun")')" \
	"no argument-free request was measured"

run_case "no-secret-on-argv: a comment naming a header flag is not a fault" pass \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "# argv-free-http: begin\n", "# argv-free-http: begin\n# A --header flag named in a comment is not a command line.\n")')" \
	""


run_case "no-secret-on-argv: the clone does not reset the credential helper list" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "git -c credential.helper= -c credential.helper=\x27!f()", "git -c credential.helper=\x27!f()")')" \
	"does not reset the credential helper list"

run_case "no-secret-on-argv: a non-ASCII body is measured in characters" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "  local LC_ALL=C\n", "")')" \
	"a Content-Length in characters, not bytes"


run_case "shell-lint: a function named code is refused" fail \
	'./scripts/shell-lint.sh' \
	"$(py 'edit("install.sh", "NET=\"agent-stack_core\"\n", "NET=\"agent-stack_core\"\ncode() { :; }\n")')" \
	"named after a developer command"

run_case "shell-lint: a function named open, with the keyword, is refused" fail \
	'./scripts/shell-lint.sh' \
	"$(py 'edit("install.sh", "NET=\"agent-stack_core\"\n", "NET=\"agent-stack_core\"\nfunction open { :; }\n")')" \
	"named after a developer command"

run_case "shell-lint: a comment naming code() is not a fault" pass \
	'./scripts/shell-lint.sh' \
	"$(py 'edit("install.sh", "NET=\"agent-stack_core\"\n", "NET=\"agent-stack_core\"\n# code() is not defined here: the name belongs to a developer command.\n")')" \
	""

run_case "no-secret-on-argv: the request helper pipes into nc and loses the answer" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("install.sh", "sh -c \x27f=/tmp/nc-in; mkfifo \"$f\" || exit 1; nc -w \"$3\" \"$1\" \"$2\" < \"$f\" & pid=$!; exec 3>\"$f\"; cat >&3; wait \"$pid\"\x27", "sh -c \x27cat | nc -w 5 \"$1\" \"$2\"\x27")')" \
	"end of input before the server answers"


run_case "no-secret-on-argv: an evidence script passes its enrolment secret on argv" fail \
	'./scripts/no-secret-on-argv.sh' \
	"$(py 'edit("docs/evidence/agent-token-audience/measure.sh", "\"$agent\" \"$htu_token\" \"$AUDIENCE\"", "\"$agent\" \"$ENROL_SECRET\" \"$htu_token\" \"$AUDIENCE\"")')" \
	"a secret is expanded on a line that runs an argument-carrying program"

# The two readers of a broker answer: a broker that could not reach its tool server says so over HTTP 200, and
# the evidence run read that as success for as long as it named no upstream.
run_case "agent-token evidence: an empty list passes for a list of tools" fail \
	'./docs/evidence/agent-token-audience/measure.sh --readers' \
	"$(py 'edit("docs/evidence/agent-token-audience/measure.sh", "any(t[\"name\"]==\"ask\" for t in tools)", "True")')" \
	"listed: an empty list: got yes, want no"

run_case "agent-token evidence: an upstream error passes for an answered call" fail \
	'./docs/evidence/agent-token-audience/measure.sh --readers' \
	"$(py 'edit("docs/evidence/agent-token-audience/measure.sh", ",\"upstream error\")", ")")')" \
	"answered: an upstream nobody reached: got yes, want no"

# ---- 1.4.0: the broker line (invariant 48), the re-run allow-list (53), every profile (50), re-owned volumes (49),
# the record plane on by default (51), and the costcrew stream's directory (52). Each fault is planted and the
# named gate must go red; each pass case is a comment, which must leave the gate green.

run_case "broker-key: the README asks for broker:<secret> again" fail \
	'./scripts/broker-key-is-the-keys-file-line.sh' \
	"$(py 'edit("docs/what-comes-up.md", "`<secret>:broker` line (the secret", "`broker:<secret>` line (the secret")')" \
	"still says broker:<secret>"

run_case "broker-key: the installer refuses a keys file that holds its broker line" fail \
	'./scripts/broker-key-is-the-keys-file-line.sh' \
	"$(py 'edit("install.sh", "    if [ \"$nbl\" = 1 ]; then\n      BROKER_SOURCE=\"file\"", "    if [ \"$nbl\" = 9 ]; then\n      BROKER_SOURCE=\"file\"")')" \
	"a keys file with a '<secret>:broker' line was refused"

run_case "broker-key: ADD_BROKER_KEY=1 appends without checking the identity map" fail \
	'./scripts/broker-key-is-the-keys-file-line.sh' \
	"$(py 'edit("install.sh", "    if [ -n \"${IDENTITY_MAP_FILE:-}\" ] && ! identity_map_binds_broker", "    if false && ! identity_map_binds_broker")')" \
	"was accepted with an identity map that does not bind broker"

run_case "broker-key: a re-run whose keys are kept in .env reads an unset CLIENT_KEYS_FILE" fail \
	'./scripts/broker-key-is-the-keys-file-line.sh' \
	"$(py 'edit("install.sh", "    [ -n \"${CLIENT_KEYS_FILE:-}\" ] \\\n      || die \"agent tokens are on (the default), and this box", "    true \\\n      || die \"agent tokens are on (the default), and this box")')" \
	"the installer read an unset CLIENT_KEYS_FILE"

run_case "broker-key: ADD_BROKER_KEY=1 appends the line but the keys checked against the map lack it" fail \
	'./scripts/broker-key-is-the-keys-file-line.sh' \
	"$(py 'edit("install.sh", "        IDENTITY_KEYS_NEW=\"${IDENTITY_KEYS_NEW:+$IDENTITY_KEYS_NEW,}$broker:broker\"\n", "")')" \
	"lack the appended broker line"

run_case "broker-key: a map with no binding in unit agents is accepted" fail \
	'./scripts/broker-key-is-the-keys-file-line.sh' \
	"$(py 'edit("install.sh", "  grep -q -E \x27\"unit\"[[:space:]]*:[[:space:]]*\"agents\"\x27 \"$1\"", "  true")')" \
	"a map with no binding in unit agents was accepted"

run_case "agent-tokens-are-wired: the door origins keep the bind this run started with, not the box's" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"$bind_kept\" ]; then\n    GATEWAY_BIND=\"$bind_kept\"", "  if false; then\n    GATEWAY_BIND=\"$bind_kept\"")')" \
	"the block took the bind this run started with"

run_case "broker-key: a comment beside the broker refusal is not a fault" pass \
	'./scripts/broker-key-is-the-keys-file-line.sh' \
	"$(py 'edit("install.sh", "  BROKER_SOURCE=\"mint\"\n", "  # a comment that names the broker line is not a fault\n  BROKER_SOURCE=\"mint\"\n")')" \
	""

run_case "agent-tokens-are-wired: a re-run widens the static list again (the minted agents and drills join it)" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  if identity_env_has TOKENFUSE_AGENT_TOKENS_STATIC_KEYS; then\n", "  if false; then\n")
edit("install.sh", "grep -v -x -E '\''felyx|broker|agents|drills'\'' | tr", "tr")')" \
	"the second run widened the allow-list"

run_case "agent-tokens-are-wired: the agents key joins the list on the first run" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "named=\"felyx broker costcrew\"", "named=\"felyx broker costcrew\"\n  STATIC_KEY_IDS_LIST=\"$STATIC_KEY_IDS_LIST agents\"")')" \
	"a fresh box names felyx and broker"

run_case "agent-tokens-are-wired: a re-run keeps the agents key the upgrade dropped" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "    agents|drills|agent-*) case \" $STATIC_KEY_IDS_LIST \" in *\" $1 \"*) return 0 ;; *) return 1 ;; esac ;;", "    agents|drills|agent-*) return 0 ;;")')" \
	"loses agents and drills, on both doors"

run_case "agent-tokens-are-wired: the closing report stops saying which keys the run removed" fail \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "Removed from the static allow-lists on this run:", "Changed on this run:")')" \
	"the closing report does not say which keys this run removed"

run_case "agent-tokens-are-wired: a comment about the own agents key is not a fault" pass \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "static_keep_ok() {\n", "static_keep_ok() {\n  # a comment about the own agents key is not a fault\n")')" \
	""

run_case "agent-tokens-are-wired: a comment in the allow-list block is not a fault" pass \
	'./scripts/agent-tokens-are-wired.sh' \
	"$(py 'edit("install.sh", "  named=\"felyx broker costcrew\"\n", "  # a comment in the allow-list block is not a fault\n  named=\"felyx broker costcrew\"\n")')" \
	""

run_case "profiles-off-are-removed: the cleanup names the off profiles by hand and misses finops" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "  for p in $(\"${COMPOSE[@]}\" config --profiles 2>/dev/null || true); do\n    profile_is_named \"$p\" && continue\n    case \"$(profile_kind \"$p\")\" in", "  for p in typed-risk-signal openai-door; do\n    profile_is_named \"$p\" && continue\n    case \"$(profile_kind \"$p\")\" in")')" \
	"the stale typryx of profile typed is not removed"

run_case "profiles-off-are-removed: the cleanup removes the containers of a profile this run names, with no shared-service guard" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "    profile_is_named \"$p\" && continue\n    case \"$(profile_kind \"$p\")\" in", "    case \"$(profile_kind \"$p\")\" in")
edit("install.sh", "      case \" $named_svcs $live_svcs \" in *\" $s \"*) ;; *) off_list=\"$off_list $s\" ;; esac", "      off_list=\"$off_list $s\"")')" \
	"C. record-seal belongs to a profile this run names"

run_case "profiles-off-are-removed: a comment in the profile cleanup is not a fault" pass \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "profiles_off_remove() {\n", "profiles_off_remove() {\n  # a comment in the cleanup is not a fault\n")')" \
	""

run_case "profiles-off-are-removed: a running operator-started container is removed, not kept" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "up -d \"$svc\" >/dev/null 2>&1", "rm -sf \"$svc\" >/dev/null 2>&1")')" \
	"belongs to an operator-started profile, and the installer removed it"

run_case "profiles-off-are-removed: a running operator-started container is not re-upped at this run's pins" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "\"${COMPOSE[@]}\" --profile \"$p\" up -d \"$svc\"", "true")')" \
	"is not re-upped at this run"

run_case "profiles-off-are-removed: a profile the two lists leave out is refused" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "PROFILES_OPERATOR=\"egress egress-browser finops manual crew\"", "PROFILES_OPERATOR=\"egress egress-browser finops crew\"")')" \
	"compose.yaml's profile manual is in neither"

run_case "profiles-off-are-removed: the record plane left out of the installer list keeps record-seal under WITH_RECORD=0" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "PROFILES_INSTALLED=\"record typed typed-risk-signal", "PROFILES_INSTALLED=\"typed typed-risk-signal")')" \
	"D. with WITH_RECORD=0 the running record-seal is not removed"

run_case "finops-is-opt-in: the installer-managed list names the add-on, so the installer could start it" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("install.sh", "PROFILES_INSTALLED=\"record typed", "PROFILES_INSTALLED=\"finops record typed")')" \
	"names the add-on"

run_case "finops-is-opt-in: a line starts the add-on outside the table" fail \
	'./scripts/finops-is-opt-in.sh' \
	"$(py 'edit("install.sh", "profiles_off_remove\n", "profiles_off_remove\n\"${COMPOSE[@]}\" --profile finops up -d costcrew\n")')" \
	"names the add-on"

run_case "profiles-off-are-removed: the operator branch re-ups the core services that ps lists" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "          case \"$own_svcs\" in *\" $svc \"*) ;; *) continue ;; esac", "          :")')" \
	"is re-upped under an operator-started profile"

run_case "profiles-off-are-removed: a comment beside the profile table is not a fault" pass \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "PROFILES_OPERATOR=\"egress", "# a comment beside the table is not a fault\nPROFILES_OPERATOR=\"egress")')" \
	""

run_case "volumes-are-reowned: the gateway's traces are re-owned without -R, so its old journal stays uid 10001" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "own 20010:10001 /vol/traces gateway-openai gateway-bedrock;", "chown -h 20010:10001 /vol/traces;")')" \
	"tokenfuse-gateway (uid 20010) writes traces"

run_case "volumes-are-reowned: typryx's ledger volume is never re-owned" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        own 20005:10001 /vol/typryx; chmod 0775 /vol/typryx\n", "        chmod 0775 /vol/typryx\n")')" \
	"typryx (uid 20005) writes typryxdata"

run_case "volumes-are-reowned: a comment in init-volumes is not a fault" pass \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        own 20013:10001 /vol/cloud; chmod 0775 /vol/cloud\n", "        # a comment about the cloud volume is not a fault\n        own 20013:10001 /vol/cloud; chmod 0775 /vol/cloud\n")')" \
	""

run_case "volumes-are-reowned: a recursive chown may follow a link" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "own 20013:10001 /vol/cloud", "chown -R 20013:10001 /vol/cloud")')" \
	"has no -h"

run_case "volumes-are-reowned: a volume is walked by path again" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "own 20013:10001 /vol/cloud", "chown -R -h 20013:10001 /vol/cloud")')" \
	"goes by path"

run_case "volumes-are-reowned: an ordinary re-install walks every volume" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "|| [ -n \"$$other\" ]; do", "|| [ -n \"$$other\" ] || [ \"$$walks\" = 0 ]; do")')" \
	"an ordinary re-install walks a volume"

run_case "volumes-are-reowned: only the top of a volume decides whether it is walked" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "find \"$$d\" \"$$@\"", "find \"$$d\" -prune \"$$@\"")')" \
	"one old file deep inside"

run_case "volumes-are-reowned: a folder is entered and nobody asks where it is" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "[ \"$$PWD\" = \"$$here\" ] || own_lost \"$$here\"\n          own_names", ":\n          own_names")')" \
	"a folder of another volume was given away"

run_case "volumes-are-reowned: a name in the walk is given away through a link" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit_all("compose.yaml", "chown -h \"$$o\" \"$$@\"", "chown \"$$o\" \"$$@\"")')" \
	"a changed uid with a link in the tree"

run_case "volumes-are-reowned: the top of a volume is given away before what is in it, and it alone is looked at" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "          own_names\n", "          chown -h \"$$o\" .\n          own_names\n") or edit("compose.yaml", "find \"$$d\" \"$$@\"", "find \"$$d\" -prune \"$$@\"")')" \
	"after a run cut at chown"

run_case "volumes-are-reowned: a folder that went away stops the one-shot" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "              else again=3; fi", "              else exit 1; fi")')" \
	"a folder that went away during the walk"

run_case "volumes-are-reowned: hidden names are left to the old owner" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit_all("compose.yaml", "for e in * .[!.]* ..?*; do", "for e in *; do")')" \
	"after a first start"

run_case "volumes-are-reowned: the gateway is given the other doors' folders" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "/vol/traces gateway-openai gateway-bedrock;", "/vol/traces;")')" \
	"an ordinary re-install walks a volume"

run_case "volumes-are-reowned: the archive's modes are set in a folder wardryx can write" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        chown 0:10001 /vol/events/wardryx-policy-archive\n", "")')" \
	"chmod follows a link"

run_case "volumes-are-reowned: the archive's folder is taken and its group can still write it" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        chmod 0750 /vol/events/wardryx-policy-archive\n        find", "        find")')" \
	"while its group can write the folder"

run_case "volumes-are-reowned: the add-on's one-shot has another own" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "            [ \"$$rc\" = 0 ] || [ \"$$rc\" = 3 ] || exit \"$$rc\"\n          done\n        }\n        mkdir -p /vol/costcrew\n", "          done\n        }\n        mkdir -p /vol/costcrew\n")')" \
	"carries another own"

run_case "volumes-are-reowned: a planted folder link is left for the chown" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        if [ -L /vol/traces/gateway-openai ]; then rm -f /vol/traces/gateway-openai; fi\n", "")')" \
	"does not finish with a link planted at /vol/traces/gateway-openai"

run_case "volumes-are-reowned: a door's folder is opened by its path again" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "( cd /vol/focus/gateway-bedrock && pwd -P | grep -x \x27.*/focus/gateway-bedrock\x27 >/dev/null && chmod 0755 . )", "chmod 0755 /vol/focus/gateway-bedrock")')" \
	"follows a link planted at /vol/focus/gateway-bedrock"

run_case "volumes-are-reowned: the folder entered is not compared with its name" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "cd /vol/focus/gateway && pwd -P | grep -x \x27.*/focus/gateway\x27 >/dev/null &&", "cd /vol/focus/gateway &&")')" \
	"follows a link planted at /vol/focus/gateway"

run_case "volumes-are-reowned: a link on the bus is not removed" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        find /vol/events -maxdepth 1 -type l -print -exec rm -f {} +\n", "")')" \
	"follows a link planted at /vol/events/"

run_case "volumes-are-reowned: a link among the checkpoints is not removed" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        find /vol/checkpoints -maxdepth 1 -type l -print -exec rm -f {} +\n", "")')" \
	"follows a link planted at /vol/checkpoints/"

run_case "volumes-are-reowned: the walk gives up a volume without saying so when a chown is refused" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "if [ \"$$rc\" != 0 ] || [ -z \"$$other\" ]; then echo", "if false; then echo")')" \
	"init-volumes goes on past a failed chown (call"

run_case "volumes-are-reowned: the way back up is not asked where it leads" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "cd -P .. && [ \"$$PWD\" = \"$$here\" ] || own_lost \"$$here\"", "cd -P ..")')" \
	"a folder carried away during the walk"

run_case "volumes-are-reowned: a file made behind the walk keeps its old owner" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "if [ \"$$walks\" = 3 ]; then", "if [ \"$$walks\" = 1 ]; then")')" \
	"after two files made behind the walk"

run_case "volumes-are-reowned: a name made of two of the names left alone is left alone too" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "for n in $$names; do [ \"$$n\" != \"$$e\" ] || continue 2; done", "case \" $$names \" in *\" $$e \"*) continue ;; esac")')" \
	"gateway-openai gateway-bedrock does not belong to"

run_case "volumes-are-reowned: a second name in the archive gives a stream away" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        find /vol/events/wardryx-policy-archive -maxdepth 1 ! -type d -links +1 -exec rm -f {} \";\"\n", "")')" \
	"a stream linked into the archive"

run_case "volumes-are-reowned: a second name in the traces volume gives the gateway's journal away" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "&& [ -z \"$$twice\" ]; then", "&& twice=\"\"; then")')" \
	"a second name made behind the look"

run_case "volumes-are-reowned: the names in a folder are judged while others can write it" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "if chown -h 0 . && chmod go-w .; then", "if chown -h 0 .; then")')" \
	"are judged while somebody else can write it"

run_case "volumes-are-reowned: a folder loses its mode in the walk" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "*) chmod go+w . ;; esac", "*) : ;; esac")')" \
	"does not have its mode after the walk"

run_case "volumes-are-reowned: the archive is closed only when a look found something" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        chown 0:10001 /vol/events/wardryx-policy-archive\n        chmod 0750 /vol/events/wardryx-policy-archive\n", "        if [ -n \"$$(find /vol/events/wardryx-policy-archive -maxdepth 1 -type f ! -perm 0640 -print -quit)\" ]; then\n        chown 0:10001 /vol/events/wardryx-policy-archive\n        chmod 0750 /vol/events/wardryx-policy-archive\n        fi\n")')" \
	"is looked at before root has taken and closed it"

run_case "volumes-are-reowned: what was given away is never written out on the way" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit_all("compose.yaml", "given=0; sync -f . 2>/dev/null || sync; fi; }", "given=0; fi; }")')" \
	"nothing was written out on the way"

# This one needs the pinned busybox under the one-shot's own limits: a book of owners has no limit on processes.
run_case "volumes-are-reowned: a deep tree runs the one-shot out of processes" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit_all("compose.yaml", "                own_walk \"$$here/$$e\"\n                cd -P .. && [ \"$$PWD\" = \"$$here\" ] || own_lost \"$$here\"\n", "                ( own_walk \"$$here/$$e\" ) || exit 1\n                cd -P ..\n")')" \
	"a tree 60 folders deep"

# A failed chown stops the one-shot (check F of volumes-are-reowned.sh, CLAUDE.md invariant 72).
run_case "volumes-are-reowned: init-volumes goes on past a failed chown" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        chown 0:10001 /vol/checkpoints; chmod 0750 /vol/checkpoints\n", "        chown 0:10001 /vol/checkpoints && chmod 0750 /vol/checkpoints\n")')" \
	"init-volumes goes on past a failed chown (call"

run_case "volumes-are-reowned: costcrew-init goes on past a failed chown" fail \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "chown 10003:10001 /vol/events/costcrew.ndjson; chmod 0640 /vol/events/costcrew.ndjson", "chown 10003:10001 /vol/events/costcrew.ndjson && chmod 0640 /vol/events/costcrew.ndjson")')" \
	"costcrew-init goes on past a failed chown (call"

run_case "volumes-are-reowned: a chown and its chmod on two lines still stop the body (must pass)" pass \
	'./scripts/volumes-are-reowned.sh' \
	"$(py 'edit("compose.yaml", "        own 20101 /vol/keyryx; chmod 0700 /vol/keyryx\n", "        own 20101 /vol/keyryx\n        chmod 0700 /vol/keyryx\n")')" \
	""

run_case "record-plane-is-on-by-default: an unset WITH_RECORD turns the record plane off again" fail \
	'./scripts/record-plane-is-on-by-default.sh' \
	"$(py 'edit("install.sh", "    \"\"|1) RECORD_ON=1 ;;", "    \"\"|1) RECORD_ON=0 ;;")')" \
	"WITH_RECORD='' does not turn the record plane on"

run_case "record-plane-is-on-by-default: the up list never names the record profile" fail \
	'./scripts/record-plane-is-on-by-default.sh' \
	"$(py 'edit("install.sh", "if [ \"$RECORD_ON\" = 1 ]; then UP_PROFILES+=(--profile record); fi", ":")')" \
	"the up profile list never names the record profile"

run_case "record-plane-is-on-by-default: WITH_RECORD builds trailryx from source again" fail \
	'./scripts/record-plane-is-on-by-default.sh' \
	"$(py 'edit("install.sh", "  if [ -n \"$BUILD_FROM_SOURCE\" ]; then\n    [ -f \"$SRC_DIR/stack-k8s/images/trailryx.Dockerfile\" ]", "  if [ -n \"${WITH_RECORD:-}\" ]; then\n    [ -f \"$SRC_DIR/stack-k8s/images/trailryx.Dockerfile\" ]")')" \
	"install.sh still builds trailryx when WITH_RECORD is set"

run_case "record-plane-is-on-by-default: a comment in the record block is not a fault" pass \
	'./scripts/record-plane-is-on-by-default.sh' \
	"$(py 'edit("install.sh", "RECORD_ON=1\nrecord_resolve() {", "RECORD_ON=1\n# a comment in the record block is not a fault\nrecord_resolve() {")')" \
	""

run_case "costcrew-can-reach-its-stream: the bus directory goes back to 0750, so costcrew cannot enter it" fail \
	'./scripts/costcrew-can-reach-its-stream.sh' \
	"$(py 'edit("compose.yaml", "chown 0:10001 /vol/events; chmod 0751 /vol/events", "chown 0:10001 /vol/events; chmod 0750 /vol/events")')" \
	"others have no execute bit"

run_case "costcrew-can-reach-its-stream: costcrew joins the bus group" fail \
	'./scripts/costcrew-can-reach-its-stream.sh' \
	"$(py 'edit("compose.yaml", "    user: \"10003:10003\"", "    user: \"10003:10003\"\n    group_add: [\"10001\"]")')" \
	"has a group_add"

run_case "costcrew-can-reach-its-stream: a comment beside the bus directory is not a fault" pass \
	'./scripts/costcrew-can-reach-its-stream.sh' \
	"$(py 'edit("compose.yaml", "        chown 0:10001 /vol/events; chmod 0751 /vol/events\n", "        # a comment about the bus directory is not a fault\n        chown 0:10001 /vol/events; chmod 0751 /vol/events\n")')" \
	""

# ---- scopyx-reads-go-through-the-broker (CLAUDE.md invariant 55, G2.1) ----
# A read of the web by an agent passes the MCP broker, which labels the run from the act, and no
# agent holds the key that opens scopyx. The wiring in compose.yaml, the labels and the egress
# refusal in install.sh, and the key of each agent, run for real on scratch .env files.
G21='./scripts/scopyx-reads-go-through-the-broker.sh'

run_case "scopyx-broker: the broker leaves the egress profile" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "    profiles: [\"typed\", \"egress\", \"egress-browser\"]\n", "    profiles: [\"typed\", \"egress-browser\"]\n")')" \
	"is not in the egress profile"

run_case "scopyx-broker: the broker's upstream list loses scopyx" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "typryx=http://typryx:4320/mcp,scopyx=http://scopyx:4300\n", "typryx=http://typryx:4320/mcp\n")')" \
	"does not name scopyx at http://scopyx:4300"

run_case "scopyx-broker: the label is a literal, with or without a taint gateway" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_UPSTREAM_LABELS: ${BROKER_UPSTREAM_LABELS:-}", "TOKENFUSE_MCP_UPSTREAM_LABELS: scopyx=web")')" \
	"exits 2"

run_case "scopyx-broker: the secret scopes are a literal again" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "${TOKENFUSE_MCP_SECRET_SCOPES:-typryx_key=tools:ask|ask_freeform|list_questions}", "typryx_key=tools:ask|ask_freeform|list_questions")')" \
	"secret scopes are not read from .env"

run_case "scopyx-broker: typryx becomes a hard dependency of the broker" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "        condition: service_started\n        required: false\n", "        condition: service_started\n")')" \
	"without 'required: false'"

run_case "scopyx-broker: scopyx stops taking the key in the call" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "      SCOPYX_ACCEPT_KEY_IN_META: \"1\"\n    volumes:\n      - scopyxevents:/var/lib/scopyx\n    depends_on:\n      init-volumes:\n        condition: service_completed_successfully\n\n  # ---- egress, with a browser", "    volumes:\n      - scopyxevents:/var/lib/scopyx\n    depends_on:\n      init-volumes:\n        condition: service_completed_successfully\n\n  # ---- egress, with a browser")')" \
	"scopyx does not take the key in params._meta"

run_case "scopyx-broker: the browser stops taking the key in the call" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "      SCOPYX_BACKEND: chromium\n      SCOPYX_MAX_FETCHES_PER_HOUR: ${SCOPYX_MAX_FETCHES_PER_HOUR:-200}\n      # A longer page is cut here and marked as cut; the broker takes answers of 2 MiB (CLAUDE.md invariant 106).\n      SCOPYX_MAX_BYTES: \"1048576\"\n      # As on scopyx above: the broker hands the key over in params._meta.\n      SCOPYX_ACCEPT_KEY_IN_META: \"1\"\n", "      SCOPYX_BACKEND: chromium\n      SCOPYX_MAX_FETCHES_PER_HOUR: ${SCOPYX_MAX_FETCHES_PER_HOUR:-200}\n")')" \
	"scopyx-browser does not take the key in params._meta"

run_case "scopyx-broker: scopyx joins the agents network" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "    networks:\n      - core\n      - edge\n    user: \"65532:65532\"\n", "    networks:\n      - agents\n      - core\n      - edge\n    user: \"65532:65532\"\n")')" \
	"scopyx is on the agents network"

run_case "scopyx-broker: the browser answers to another name" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "        aliases: [\"scopyx\"]\n", "        aliases: [\"browser\"]\n")')" \
	"does not answer to the name scopyx"

run_case "scopyx-broker: the labels are not forgotten with the taint gateway" fail \
	"$G21" \
	"$(py 'edit("install.sh", "BROKER_GATEWAY_KEY_FILE BROKER_UPSTREAM_LABELS \\\n", "BROKER_GATEWAY_KEY_FILE \\\n")')" \
	"does not forget BROKER_UPSTREAM_LABELS"

run_case "scopyx-broker: the installer labels scopyx as something else" fail \
	"$G21" \
	"$(py 'edit("install.sh", "identity_env_set BROKER_UPSTREAM_LABELS scopyx=web", "identity_env_set BROKER_UPSTREAM_LABELS scopyx=search")')" \
	"does not write BROKER_UPSTREAM_LABELS as scopyx=web"

run_case "scopyx-broker: egress with agent tokens off is allowed" fail \
	"$G21" \
	"$(py 'edit("install.sh", "if [ -n \"${WITH_EGRESS:-}\" ] || [ -n \"${WITH_BROWSER:-}\" ]; then", "if false; then")')" \
	"with agent tokens off is not refused"

run_case "scopyx-broker: the key is written to scopyx and never to the vault" fail \
	"$G21" \
	"$(py 'edit("install.sh", "  env_set_if_changed TOKENFUSE_MCP_SECRETS \"$vault\"\n", "")')" \
	"the vault holds no scopyx_key_operator"

run_case "scopyx-broker: the scope of the key loses the agent" fail \
	"$G21" \
	"$(py 'edit("install.sh", "$name=agents:$agent;tools:browse|fetch_url", "$name=tools:browse|fetch_url")')" \
	"the scope of the scopyx key"

run_case "scopyx-broker: the scope of the key loses the tools" fail \
	"$G21" \
	"$(py 'edit("install.sh", "$name=agents:$agent;tools:browse|fetch_url", "$name=agents:$agent")')" \
	"the scope of the scopyx key"

run_case "scopyx-broker: scopyx's list does not name the agent of the key" fail \
	"$G21" \
	"$(py 'edit("install.sh", "keys=\"${keys:+$keys,}$secret=$agent\"", "keys=\"${keys:+$keys,}$secret=agent://local.invalid/default-agent\"")')" \
	"does not pair the vault's key with the agent"

run_case "scopyx-broker: a second run mints a new key" fail \
	"$G21" \
	"$(py 'edit("install.sh", "  [ -n \"$secret\" ] || secret=\"$(gen 40)\"\n", "  secret=\"$(gen 40)\"\n")')" \
	"a second run changed .env"

run_case "scopyx-broker: a second run writes the vault entry again" fail \
	"$G21" \
	"$(py 'edit("install.sh", "  vault=\"$(csv_without \"$vault\" \"$name=\")\"\n", "")')" \
	"a second run changed .env"

run_case "scopyx-broker: a changed trust domain leaves the old scope entry" fail \
	"$G21" \
	"$(py 'edit("install.sh", "  scopes=\"$(csv_without \"$(identity_env_get TOKENFUSE_MCP_SECRET_SCOPES)\" \"$name=\")\"\n", "  scopes=\"$(csv_without \"$(identity_env_get TOKENFUSE_MCP_SECRET_SCOPES)\" \"$name=agents:$agent;\")\"\n")')" \
	"a changed trust domain left two scope entries"

run_case "scopyx-broker: a key already in the vault is replaced" fail \
	"$G21" \
	"$(py 'edit("install.sh", "  [ -n \"$secret\" ] || secret=\"$(gen 40)\"\n  [[ ", "  [ \"${#secret}\" = 40 ] || secret=\"$(gen 40)\"\n  [[ ")')" \
	"replaced a key the box already had"

run_case "scopyx-broker: a short vault key is accepted" fail \
	"$G21" \
	"$(py 'edit("install.sh", "[[ \"$secret\" =~ ^[A-Za-z0-9]{24,128}$ ]] \\\n", "true \\\n")')" \
	"was accepted"

run_case "scopyx-broker: the block prints the key" fail \
	"$G21" \
	"$(py 'edit("install.sh", "note \"scopyx: the key of $agent is in the broker", "note \"scopyx: the key $secret of $agent is in the broker")')" \
	"printed the scopyx key"

run_case "scopyx-broker: agent tokens off, and the block still writes keys" fail \
	"$G21" \
	"$(py 'edit("install.sh", "  [ \"${AGENT_TOKENS_ON:-0}\" = 1 ] || return 0\n  agent=\"$AGENT_TOKEN_AGENT\"\n", "  agent=\"${AGENT_TOKEN_AGENT:-agent://local/agents/operator}\"\n")')" \
	"agent tokens off, and the block still wrote"

run_case "scopyx-broker: the key block is gone, so nothing was measured" fail \
	"$G21" \
	"$(py 'edit("install.sh", "# scopyx-broker-keys: begin\n", "")')" \
	"measured nothing"

run_case "scopyx-broker: the broker is gone, so nothing was measured" fail \
	"$G21" \
	"$(py 'edit("compose.yaml", "\n  tokenfuse-mcp-broker:\n", "\n  tokenfuse-mcp-gone:\n")')" \
	"measured nothing"

run_case "scopyx-broker: a reworded comment is not a fault" pass \
	"$G21" \
	"$(py 'edit("compose.yaml", "    # NOT on `agents` since G2.1: an agent reaches this service only through the\n", "    # Off `agents` since G2.1: an agent reaches this service only through the\n")')" \
	""

run_case "network-membership: scopyx joins the agents network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "    networks:\n      - core\n      - edge\n    user: \"65532:65532\"\n", "    networks:\n      - agents\n      - core\n      - edge\n    user: \"65532:65532\"\n")')" \
	"scopyx is on the agents network"

run_case "network-membership: scopyx-browser goes back to the agents network" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "      browser-broker:\n        aliases: [\"scopyx\"]\n      edge:\n", "      browser-broker:\n        aliases: [\"scopyx\"]\n      agents:\n      edge:\n")')" \
	"scopyx-browser is on the agents network"

run_case "network-membership: a third member joins the broker's network to the browser" fail \
	'./scripts/network-membership.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = re.search(r"\n  idryx:\n", s).end()
j = i + re.search(r"\n  [a-z]", s[i:]).start()
b = s[i:j]
assert "      - core\n" in b, "idryx has no core line"
open("compose.yaml", "w").write(s[:i] + b.replace("      - core\n", "      - core\n      - browser-broker\n", 1) + s[j:])')" \
	"browser-broker members are"

run_case "network-membership: browser-broker is not internal" fail \
	'./scripts/network-membership.sh' \
	"$(py 'edit("compose.yaml", "  browser-broker:\n    internal: true\n", "  browser-broker:\n")')" \
	"network browser-broker must be internal"

run_case "profiles-off-are-removed: typed off removes the broker a running scopyx needs" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "case \" $named_svcs $live_svcs \" in *\" $s \"*) ;; *) off_list=", "case \" $named_svcs \" in *\" $s \"*) ;; *) off_list=")')" \
	"H. the broker is shared with the running egress profile"

run_case "profiles-off-are-removed: a running scopyx does not bring the broker up" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "        if [ -n \"$live_here\" ]; then\n", "        if false; then\n")')" \
	"H. scopyx runs under egress and the broker"

run_case "profiles-off-are-removed: the typed plane's broker makes egress live" fail \
	'./scripts/profiles-off-are-removed.sh' \
	"$(py 'edit("install.sh", "      case \" $installer_svcs \" in *\" $svc \"*) continue ;; esac\n      [ \"$state\" = running ] || continue\n      live_svcs=", "      [ \"$state\" = running ] || continue\n      live_svcs=")')" \
	"H. with typed off and no egress service running"

# ---- console-proofs-have-their-inputs (CLAUDE.md invariant 56): the console reaches what its
# policy and budget proofs run on, and can only read it.
CP='./scripts/console-proofs-have-their-inputs.sh'

run_case "console-proofs: the console is not told where the archive is" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "      WARDRYX_POLICY_ARCHIVE: /var/lib/stack/events/wardryx-policy-archive\n      TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway\n      GENARYX_WG_IFACE:", "      TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway\n      GENARYX_WG_IFACE:")')" \
	"the console names no WARDRYX_POLICY_ARCHIVE"

run_case "console-proofs: the console reads another directory than the archive wardryx writes" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "      WARDRYX_POLICY_ARCHIVE: /var/lib/stack/events/wardryx-policy-archive\n      TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway\n      GENARYX_WG_IFACE:", "      WARDRYX_POLICY_ARCHIVE: /var/lib/stack/events/wardryx-policy-archive-copy\n      TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway\n      GENARYX_WG_IFACE:")')" \
	"not the archive wardryx writes"

run_case "console-proofs: the console is not told where the traces are" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway\n      GENARYX_WG_IFACE:", "      GENARYX_WG_IFACE:")')" \
	"the console names no TOKENFUSE_DATA_DIR"

run_case "console-proofs: the console reads the OpenAI door's traces, not the gateway's" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway\n      GENARYX_WG_IFACE:", "      TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway-openai\n      GENARYX_WG_IFACE:")')" \
	"not the gateway's"

run_case "console-proofs: the console mounts the traces read-write" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "      - traces:/var/lib/stack/traces:ro\n      - keyryxalerts:/var/lib/keyryx-alerts:ro\n", "      - traces:/var/lib/stack/traces\n      - keyryxalerts:/var/lib/keyryx-alerts:ro\n")')" \
	"mounts the trace volume traces read-write"

run_case "console-proofs: the console mounts a different volume where the traces are" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "      - traces:/var/lib/stack/traces:ro\n      - keyryxalerts:/var/lib/keyryx-alerts:ro\n", "      - focus:/var/lib/stack/traces:ro\n      - keyryxalerts:/var/lib/keyryx-alerts:ro\n")')" \
	"does not mount the gateway's volume traces"

run_case "console-proofs: wardryx runs in a group the console is not in" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "    user: \"20001:10001\"\n", "    user: \"20001:20001\"\n")')" \
	"not wardryx's group"

run_case "console-proofs: the archive directory is group-writable" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "; chmod 0750 /vol/events/wardryx-policy-archive\n", "; chmod 0770 /vol/events/wardryx-policy-archive\n")')" \
	"a group write bit"

run_case "console-proofs: the archive directory is open to other" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "; chmod 0750 /vol/events/wardryx-policy-archive\n", "; chmod 0755 /vol/events/wardryx-policy-archive\n")')" \
	"anything for other"

run_case "console-proofs: the archive directory is owned by another plane" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "own 20001:10001 /vol/events/wardryx-policy-archive;", "own 10002:10001 /vol/events/wardryx-policy-archive;")')" \
	"want wardryx's uid"

run_case "console-proofs: the archive directory is in a group the console is not in" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "own 20001:10001 /vol/events/wardryx-policy-archive;", "own 20001:20001 /vol/events/wardryx-policy-archive;")')" \
	"not a group the console runs in"

run_case "console-proofs: the archive is given away without a recursive chown" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "own 20001:10001 /vol/events/wardryx-policy-archive;", "chown 20001:10001 /vol/events/wardryx-policy-archive;")')" \
	"a version in the archive is owned by"

run_case "console-proofs: versions an earlier wardryx wrote stay 0600" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "        find /vol/events/wardryx-policy-archive -maxdepth 1 -type f ! -perm 0640 -exec chmod 0640 {} + || true\n", "")')" \
	"does not make a version an earlier wardryx wrote readable"

run_case "console-proofs: versions are made readable by everyone" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "-type f ! -perm 0640 -exec chmod 0640 {} +", "-type f ! -perm 0640 -exec chmod 0644 {} +")')" \
	"want 0640"

run_case "console-proofs: versions are made writable by the group" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "-type f ! -perm 0640 -exec chmod 0640 {} +", "-type f ! -perm 0640 -exec chmod 0660 {} +")')" \
	"want 0640"

run_case "console-proofs: wardryx names no archive, so there is nothing to read" fail \
	"$CP" \
	"$(py 'edit("compose.yaml", "      WARDRYX_POLICY_ARCHIVE: /var/lib/stack/events/wardryx-policy-archive\n      # An agent whose error budget", "      # An agent whose error budget")')" \
	"measured nothing"

run_case "console-proofs: a reworded comment above the repair is not a fault" pass \
	"$CP" \
	"$(py 'edit("compose.yaml", "# The console\x27s proofs replay decisions against this archive", "# The console\x27s proofs replay recorded decisions against this archive")')"

# compose.yaml names the console's own account from 2026-11-12 (invariants 41 and 61); leaving it to the
# image, which runs the same 10001:10001, must not change what the proofs can read.
run_case "console-proofs: leaving the console's account to its image is not a fault" pass \
	"$CP" \
	"$(py 'edit("compose.yaml", "  console:\n    <<: [*restart, *baseline]\n    # Pinned, not left to the image: init-volumes gives this uid its stream on the bus, and install.sh\n    # gives it the approver key and the approver directory\x27s group (invariants 41 and 61).\n    user: \"10001:10001\"\n", "  console:\n    <<: [*restart, *baseline]\n")')"

# CLAUDE.md invariant 65. Under pipefail a pipe into grep -q fails when the writer is still writing, so a
# healthy tree went red at random on a loaded machine. The first cases plant the construct where it
# lived; the middle ones are what must not be flagged; the last ones break the gate itself, because a
# reader that has stopped matching reports what a clean tree reports.

run_case "no-reader-leaves-a-pipe-early: a gate pipes its text into grep -q again" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("scripts/console-password-is-not-printed.sh", "if ! grep -qx \x27rc=0\x27 <<<\"$out\"; then", "if ! printf \x27%s\\n\x27 \"$out\" | grep -qx \x27rc=0\x27; then")')" \
	'scripts/console-password-is-not-printed.sh:'

run_case "no-reader-leaves-a-pipe-early: the pipe is carried over a line" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("install.sh", "grep -q \x27^Status: active\x27 <<<\"$(ufw status 2>/dev/null)\"; then", "ufw status 2>/dev/null \\\n  | grep -q \x27^Status: active\x27; then")')" \
	'install.sh:'

run_case "no-reader-leaves-a-pipe-early: a workflow step reads through the pipe" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit(".github/workflows/install.yml", "grep -qx agent-conform <<<\"$(sudo docker compose ps --status running --services)\"", "sudo docker compose ps --status running --services | grep -qx agent-conform")')" \
	'.github/workflows/install.yml:'

run_case "no-reader-leaves-a-pipe-early: the words are only in a comment" pass \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("install.sh", "#!/usr/bin/env bash\n", "#!/usr/bin/env bash\n# printf x | grep -q x\n")')"

run_case "no-reader-leaves-a-pipe-early: the words are a command handed to another shell" pass \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("install.sh", "#!/usr/bin/env bash\n", "#!/usr/bin/env bash\nsh -c \"printf x | grep -q x\"\n")')"

run_case "no-reader-leaves-a-pipe-early: the words are in a here-document" pass \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("install.sh", "#!/usr/bin/env bash\n", "#!/usr/bin/env bash\ncat <<\x27EOF\x27\nprintf x | grep -q x\nEOF\n")')"

run_case "no-reader-leaves-a-pipe-early: grep -c reads to the end of a pipe" pass \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("install.sh", "#!/usr/bin/env bash\n", "#!/usr/bin/env bash\nprintf x | grep -c x >/dev/null\n")')"

run_case "no-reader-leaves-a-pipe-early: a here-string has no pipe to leave" pass \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("install.sh", "#!/usr/bin/env bash\n", "#!/usr/bin/env bash\ngrep -q x <<<x\n")')"

run_case "no-reader-leaves-a-pipe-early: a substitution in quotes reads through the pipe" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("install.sh", "#!/usr/bin/env bash\n", "#!/usr/bin/env bash\nx=\"$(printf y | grep -m1 y)\"\n")')" \
	'install.sh:2 pipes into `grep -m1`'

run_case "no-reader-leaves-a-pipe-early: a long option leaves as early as a short one" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("install.sh", "#!/usr/bin/env bash\n", "#!/usr/bin/env bash\nprintf y | grep --quiet y\n")')" \
	'install.sh:2 pipes into `grep --quiet`'

run_case "no-reader-leaves-a-pipe-early: a quote left open loses the reader its place" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 's = open("install.sh").read()
open("install.sh", "w").write(s + "echo \"open\n")')" \
	'lost its place'

run_case "no-reader-leaves-a-pipe-early: the reader stops knowing -q" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("scripts/no-reader-leaves-a-pipe-early.sh", "if ch in \"qmlL\":", "if ch in \"mlL\":")')" \
	'the reader missed'

run_case "no-reader-leaves-a-pipe-early: the reader stops reporting what it finds" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("scripts/no-reader-leaves-a-pipe-early.sh", "found.append((m.start(), flag))", "pass")')" \
	'the reader missed'

run_case "no-reader-leaves-a-pipe-early: the reader starts reading quoted text" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("scripts/no-reader-leaves-a-pipe-early.sh", "blank(i, end + 1)", "pass")')" \
	'the reader flagged'

run_case "no-reader-leaves-a-pipe-early: the control writes less than a pipe holds" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("scripts/no-reader-leaves-a-pipe-early.sh", "WRITER = \"seq 1 400000\"", "WRITER = \"seq 1 3\"")')" \
	'it must fail every time'

run_case "no-reader-leaves-a-pipe-early: no pipe is read" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("scripts/no-reader-leaves-a-pipe-early.sh", "pipes += len(PIPE.findall(masked))", "pipes += 0")')" \
	'measured NOTHING'

run_case "no-reader-leaves-a-pipe-early: no shell file is read" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("scripts/no-reader-leaves-a-pipe-early.sh", "if path.endswith(\".sh\") or path.startswith(\".githooks/\") or (first.startswith(\"#!\") and \"bash\" in first):", "if False:")')" \
	'measured NOTHING'

run_case "no-reader-leaves-a-pipe-early: no workflow step is read" fail \
	'./scripts/no-reader-leaves-a-pipe-early.sh' \
	"$(py 'edit("scripts/no-reader-leaves-a-pipe-early.sh", "elif path.startswith(\".github/workflows/\") and", "elif path.startswith(\".github/flows/\") and")')" \
	'measured NOTHING'

# ---- broker-callers-are-gateway-keys (CLAUDE.md invariant 75) ------------------
BCK='./scripts/broker-callers-are-gateway-keys.sh'
run_case "broker-callers: the closed word is taken out" fail \
	"$BCK" \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_TAINT_FAILMODE: closed\n", "")')" \
	"not exactly once"

run_case "broker-callers: the failmode reads open" fail \
	"$BCK" \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_TAINT_FAILMODE: closed\n", "      TOKENFUSE_MCP_TAINT_FAILMODE: open\n")')" \
	"not the literal closed"

run_case "broker-callers: the failmode becomes an operator switch" fail \
	"$BCK" \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_TAINT_FAILMODE: closed\n", "      TOKENFUSE_MCP_TAINT_FAILMODE: ${BROKER_TAINT_FAILMODE:-closed}\n")')" \
	"not the literal closed"

run_case "broker-callers: the broker admits a key only it holds" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "${broker:+,$broker:broker}$bc_spec$named_spec\"", "${broker:+,$broker:broker}$named_spec\"")')" \
	"gateway holds no key of that id"

run_case "broker-callers: the map binds none of the broker's callers" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "printf \x27%s\x27 \"$bc_keys\"", "printf \x27%s\x27 \"\"")')" \
	"does not bind"

run_case "broker-callers: the gateway's static list leaves them out" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "  for id in $mcp; do\n", "  for id in; do\n")')" \
	"does not name it"

run_case "broker-callers: the installer's check key may speak as the operator's agents" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "stack-single) printf \x27install-check|agent://local.invalid/install-check\x27 ;;", "stack-single) printf \x27install-check|agent://local.invalid/agents/*\x27 ;;")')" \
	"not exactly"

run_case "broker-callers: the gateway's key has another secret than the broker's" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "bc_spec=\"$bc_spec,$bsecret:$bid\"", "bc_spec=\"$bc_spec,${bsecret}x:$bid\"")')" \
	"another secret"

run_case "broker-callers: a broker key nobody minted is listed with no gateway key" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "[ -n \"$bbind\" ] || die \"the MCP", "[ -n \"$bbind\" ] || continue; : \"the MCP")')" \
	"static key (ops)"

run_case "broker-callers: the mint block is gone (measured nothing)" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "# identity-mint: begin", "# identity-mint: start")')" \
	"measured NOTHING"

run_case "broker-callers: no service runs the broker command (measured nothing)" fail \
	"$BCK" \
	"$(py 'edit("compose.yaml", "command: [\"mcp-broker\"]", "command: [\"mcp-brokerx\"]")')" \
	"measured NOTHING"

run_case "broker-callers: a box's own keys file is never checked" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "\nbroker_callers_apply\nmint_prepare\n", "\nmint_prepare\n")')" \
	"the order"

run_case "broker-callers: status stops reading the callers" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "  broker_callers_status\nfi\n", "fi\n")')" \
	"never calls broker_callers_status"

BKL='./scripts/broker-key-is-the-keys-file-line.sh'
run_case "broker-key-line: the callers lines are appended but never reach the checks" fail \
	"$BKL" \
	"$(py 'edit("install.sh", "    IDENTITY_KEYS_NEW=\"${IDENTITY_KEYS_NEW:+$IDENTITY_KEYS_NEW,}$s:$id\"\n  done\n  note \"ADD_BROKER_KEY=1: appended the gateway keys", "  done\n  note \"ADD_BROKER_KEY=1: appended the gateway keys")')" \
	"lack the appended"

run_case "broker-key-line: a map that binds none of the callers is not noticed" fail \
	"$BKL" \
	"$(py 'edit("install.sh", "if [ -n \"${IDENTITY_MAP_FILE:-}\" ] && ! identity_map_binds_id \"$IDENTITY_MAP_FILE\" \"$bid\"; then", "if false; then")')" \
	"H4"

run_case "broker-key-line: a callers line with another secret is accepted" fail \
	"$BKL" \
	"$(py 'edit("install.sh", "      [ \"$(keys_file_id_secrets \"$CLIENT_KEYS_FILE\" \"$id\")\" = \"$s\" ] \\\n", "      true \\\n")')" \
	"H3"

run_case "broker-callers: a comment is reworded (must pass)" pass \
	"$BCK" \
	"$(py 'edit("install.sh", "# SPEC ID: the secret of the entry for key id ID in a secret:key_id,... list, nothing when there is none.", "# SPEC ID: the secret of the entry for the key id ID in a secret:key_id list, or nothing.")')"

# ---- no-unverified-download-outside-build (CLAUDE.md invariant 76) -------------
NUD='./scripts/no-unverified-download-outside-build.sh'
BRANCH_OPEN='if [ -n \"$BUILD_FROM_SOURCE\" ]; then\n  say \"fetching the image definitions\"'
run_case "no-download-outside-build: the stack-k8s tarball is fetched on every run again" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "'"$BRANCH_OPEN"'", "curl -fsSL \"$REPO_TARBALL\" | tar -xz -C \"$STACK_DIR/x\" --strip-components=1\n'"$BRANCH_OPEN"'")')" \
	"piped into an archiver"

run_case "no-download-outside-build: a script is piped into bash" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "'"$BRANCH_OPEN"'", "curl -fsSL https://example.invalid/x.sh | bash\n'"$BRANCH_OPEN"'")')" \
	"piped into an archiver"

run_case "no-download-outside-build: a file is downloaded and kept with no check" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "'"$BRANCH_OPEN"'", "curl -fsSL https://example.invalid/x -o \"$STACK_DIR/x\"\n'"$BRANCH_OPEN"'")')" \
	"not one of the named exceptions"

run_case "no-download-outside-build: a repository is cloned outside the build" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "'"$BRANCH_OPEN"'", "git clone --depth 1 -q https://github.com/TAIPANBOX/tokenfuse.git \"$STACK_DIR/x\"\n'"$BRANCH_OPEN"'")')" \
	"git clone"

run_case "no-download-outside-build: cosign is installed without its SHA-256 check" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "sha256sum -c --status; then\n    rm -f \"$dest.download\"\n    die \"the cosign binary from", "true; then\n    rm -f \"$dest.download\"\n    die \"the cosign binary from")')" \
	"cosign download is not checked"

run_case "no-download-outside-build: the installer reads the stack-k8s tree outside the build" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "'"$BRANCH_OPEN"'", "[ -f \"$SRC_DIR/stack-k8s/images/wg.Dockerfile\" ] || true\n'"$BRANCH_OPEN"'")')" \
	"reads the stack-k8s tree"

run_case "no-download-outside-build: REPO_RAW comes back" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "REPO_TARBALL=\"${REPO_TARBALL:-", "REPO_RAW=\"${REPO_RAW:-https://raw.githubusercontent.com/TAIPANBOX/stack-k8s/main}\"\nREPO_TARBALL=\"${REPO_TARBALL:-")')" \
	"REPO_RAW"

run_case "no-download-outside-build: a file of main is fetched outside the bootstrap again" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "'"$BRANCH_OPEN"'", "curl -fsSL \"https://raw.githubusercontent.com/TAIPANBOX/stack-single/main/compose.yaml\" -o \"$STACK_DIR/compose.yaml\" || die \"could not fetch compose.yaml\"\n'"$BRANCH_OPEN"'")')" \
	"not one of the named exceptions"

run_case "no-download-outside-build: the release tree is unpacked before its signature" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "  tree_cosign_install \"$d\"", "  tree_unpack \"$d/$STACK_TREE_ASSET\" \"$d/early\"\n  ( STACK_DIR=\"$d\"; cosign_install )")')" \
	"unpacked before cosign verify-blob"

run_case "no-download-outside-build: main is fetched outside its flag" fail \
	"$NUD" \
	"$(py 'edit("install.sh", "  base=\"${base%/}\"\n", "  base=\"${base%/}\"\n  curl -fsSL -o \"$d/main.tar.gz\" \"$base/main.tar.gz\" || tree_die \"x\"\n")')" \
	"outside the INSTALL_FROM_MAIN=1 branch"

run_case "no-download-outside-build: the build block is gone (measured nothing)" fail \
	"$NUD" \
	"$(py 'edit_all("install.sh", "if [ -n \"$BUILD_FROM_SOURCE\" ]; then", "if [ -n \"$BUILD_FROM_SOURCES\" ]; then")')" \
	"measured NOTHING"

run_case "no-download-outside-build: the cosign exception matches nothing (measured nothing)" fail \
	"$NUD" \
	"$(py 'edit_all("install.sh", "\"$dest.download\"", "\"$dest.fetched\"")')" \
	"measured NOTHING"

run_case "no-download-outside-build: the release tree fetches one more of its assets (must pass)" pass \
	"$NUD" \
	"$(py 'edit("install.sh", "  tree_cosign_install \"$d\"", "  curl -fsSL -o \"$d/$STACK_TREE_ASSET.sha256\" \"$base/download/$tag/$STACK_TREE_ASSET.sha256\" || tree_die \"x\"\n  ( STACK_DIR=\"$d\"; cosign_install )")')"

run_case "no-download-outside-build: the build block fetches as before (must pass)" pass \
	"$NUD" \
	"$(py 'edit("install.sh", "say \"fetching the image definitions\"\n  mkdir -p", "say \"fetching the image definitions now\"\n  mkdir -p")')"


# ---- broker-ask-retries-a-held-call (CLAUDE.md invariant 79) ---------------
BAR='./scripts/broker-ask-retries-a-held-call.sh'
run_case "broker-ask-retries: a held ask is not asked again" fail \
	"$BAR" \
	"$(py 'edit("install.sh", "tries=$((tries + 1))\n      [ \"$tries\" -lt 4 ] || return 1", "return 1")')" \
	"a held call is not asked again"

run_case "broker-ask-retries: the retry is unbounded" fail \
	"$BAR" \
	"$(py 'edit("install.sh", "[ \"$tries\" -lt 4 ] || return 1", "[ \"$tries\" -lt 40 ] || return 1")')" \
	"the retry must be bounded"

run_case "broker-ask-retries: an error that is not a hold is asked again" fail \
	"$BAR" \
	"$(py 'edit("install.sh", "<<<\"$out\" || return 1\n      tries=", "<<<\"$out\" || true\n      tries=")')" \
	"a real fault must not be retried"

run_case "broker-ask-retries: the block is gone (measured nothing)" fail \
	"$BAR" \
	"$(py 'edit("install.sh", "# mcp-ask: start", "# mcp-ask begins")')" \
	"measured nothing"

run_case "broker-ask-retries: a longer pause between tries (must pass)" pass \
	"$BAR" \
	"$(py 'edit("install.sh", "      sleep 5\n    done", "      sleep 6\n    done")')"

# invariant 80: the gateway's spend reaches the FinOps console. focus-export runs on every box over
# both doors, one file per door written whole, and the console reads both folders, read only.
CRS='./scripts/costcrew-reads-the-gateway-spend.sh'

run_case "costcrew-reads-spend: focus-export goes back behind the routines profile" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "    # ON BY DEFAULT, AND OVER BOTH DOORS", "    profiles: [\"routines\"]\n    # ON BY DEFAULT, AND OVER BOTH DOORS")')" \
	"sits behind the profile"

run_case "costcrew-reads-spend: focus-export reads one door" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "for door in gateway gateway-openai gateway-bedrock; do", "for door in gateway gateway-bedrock; do")')" \
	"does not name the gateway-openai door"

run_case "costcrew-reads-spend: the console loses -focus-dir" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "      - -focus-dir\n      - /var/lib/stack/focus/gateway\n", "")')" \
	"has no -focus-dir,"

run_case "costcrew-reads-spend: the console loses the OpenAI door's folder" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "      - -focus-dir-openai\n      - /var/lib/stack/focus/gateway-openai\n", "")')" \
	"has no -focus-dir-openai"

run_case "costcrew-reads-spend: one folder named as both doors" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "      - -focus-dir-openai\n      - /var/lib/stack/focus/gateway-openai\n", "      - -focus-dir-openai\n      - /var/lib/stack/focus/gateway\n")')" \
	"one folder as both doors"

run_case "costcrew-reads-spend: the generated estate is never replaced" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "      - -focus-replace-generated\n", "")')" \
	"has no -focus-replace-generated"

run_case "costcrew-reads-spend: the console mounts the export read-write" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "      - focus:/var/lib/stack/focus:ro\n", "      - focus:/var/lib/stack/focus\n")')" \
	"mounts the focus volume read-write"

run_case "costcrew-reads-spend: the console does not mount the export" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "      - focus:/var/lib/stack/focus:ro\n", "")')" \
	"does not mount the focus volume"

run_case "costcrew-reads-spend: init-volumes stops making a door's folder" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "mkdir -p /vol/focus/gateway /vol/focus/gateway-openai", "mkdir -p /vol/focus/gateway")')" \
	"does not create /vol/focus/gateway-openai"

run_case "costcrew-reads-spend: a door's folder is closed to other users" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "/focus/gateway-openai\x27 >/dev/null && chmod 0755 .", "/focus/gateway-openai\x27 >/dev/null && chmod 0750 .")')" \
	"which costcrew (outside the bus group) cannot read"

run_case "costcrew-reads-spend: a new file every window" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "csv=\"$$out/focus-$$door.csv\"", "csv=\"$$out/focus-$$door-$$$$.csv\"")')" \
	"one file per door is what bounds the folder"

run_case "costcrew-reads-spend: the export is written straight into the name the console reads" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "part=\"$$out/.focus-$$door.partial\"", "part=\"$$out/focus-$$door.csv\"")')" \
	"a name the console reads"

run_case "costcrew-reads-spend: an empty window deletes the last export" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "              rm -f \"$$part\"\n", "              rm -f \"$$part\" \"$$csv\"\n")')" \
	"did not keep its last good file"

run_case "costcrew-reads-spend: an idle door gets a file written for it" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "          sleep \"$$interval\"\n", "          for door in gateway gateway-openai; do : >>\"/var/lib/stack/focus/$$door/focus-$$door.csv\"; done\n          sleep \"$$interval\"\n")')" \
	"an idle door's folder stays empty"

run_case "costcrew-reads-spend: the console is pinned below the empty-folder fix" fail \
	"$CRS" \
	"$(py 'edit_all("compose.yaml", "ghcr.io/taipanbox/costcrew:v0.15.0@", "ghcr.io/taipanbox/costcrew:v0.10.2@")')" \
	"older than v0.11.0"

run_case "costcrew-reads-spend: install.sh stops checking the export" fail \
	"$CRS" \
	"$(py 'edit("install.sh", "check \"focus-export is running, with a folder per door\"", "check \"focus-export is running\"")')" \
	"does not check that focus-export"

run_case "costcrew-reads-spend: focus-export is gone (measured nothing)" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "  focus-export:\n    <<: [*restart, *baseline]\n", "  focus-exporter:\n    <<: [*restart, *baseline]\n")')" \
	"measured nothing"

run_case "costcrew-reads-spend: a longer export interval (must pass)" pass \
	"$CRS" \
	"$(py 'edit("compose.yaml", "FOCUS_EXPORT_INTERVAL: ${FOCUS_EXPORT_INTERVAL:-900}", "FOCUS_EXPORT_INTERVAL: ${FOCUS_EXPORT_INTERVAL:-1800}")')"

run_case "manifest-is-true: a scheduled routine sits behind an operator profile" fail \
	'./scripts/manifest-is-true.sh' \
	"$(py 'edit("install.sh", " peer-sync routines\"", " peer-sync\"")')" \
	"A routine no install starts is not scheduled"

# invariants 103 and 104: the identity sweep runs by itself, and the drift check where a baseline is named.
RBD='./scripts/routines-run-by-default.sh'

run_case "routines-run-by-default: the sweep goes back behind a profile" fail \
	"$RBD" \
	"$(py 'edit("compose.yaml", "    user: \"20004:10001\"\n", "    user: \"20004:10001\"\n    profiles: [\"manual\"]\n")')" \
	"so an install does not start the sweep"

run_case "routines-run-by-default: the sweep runs once and stops" fail \
	"$RBD" \
	"$(py 'edit("compose.yaml", "      - --every\n      - 24h\n", "")')" \
	"runs with --every None"

run_case "routines-run-by-default: the sweep is not started again after a reboot" fail \
	"$RBD" \
	"$(py 'edit("compose.yaml", "  idryx-detect:\n    <<: [*restart, *baseline]\n", "  idryx-detect:\n    <<: *baseline\n")')" \
	"a reboot or a crash ends the sweep for good"

run_case "routines-run-by-default: the idryx pin goes back before --every" fail \
	"$RBD" \
	"$(py 'edit_all("compose.yaml", "ghcr.io/taipanbox/idryx:v1.6.1", "ghcr.io/taipanbox/idryx:v1.4.3")')" \
	"idryx 1.5.0 is the first that takes --every"

run_case "routines-run-by-default: the sweep does not read the OpenAI door" fail \
	"$RBD" \
	"$(py 'edit("compose.yaml", "      - --load\n      - tokenfuse:/var/lib/stack/events/tokenfuse-openai.ndjson\n      - --format\n", "      - --format\n")')" \
	"an agent of that door is never judged"

run_case "routines-run-by-default: the findings stay in the log" fail \
	"$RBD" \
	"$(py 'edit("compose.yaml", "      IDRYX_EVENTS: /var/lib/stack/events/idryx.ndjson\n", "")')" \
	"its findings never reach heraldyx"

run_case "routines-run-by-default: the findings carry a fixed trust domain" fail \
	"$RBD" \
	"$(py 'edit("compose.yaml", "${IDRYX_TRUST_DOMAIN:-${RECORD_TRUST_DOMAIN:-local}}\n    # The entrypoint", "${IDRYX_TRUST_DOMAIN:-local}\n    # The entrypoint")')" \
	"trust domain is 'local', want 'acme.example'"

run_case "routines-run-by-default: a capital letter in the trust domain reaches idryx" fail \
	"$RBD" \
	"$(py 'edit("install.sh", "low=\"$(printf '"'%s'"' \"$td\" | LC_ALL=C tr '"'[:upper:]' '[:lower:]'"')\"", "low=\"$td\"")')" \
	"a domain with a capital letter: got"

run_case "routines-run-by-default: the drift check starts with no baseline" fail \
	"$RBD" \
	"$(py 'edit("install.sh", "  VERDRYX_DRIFT_ON=0\n  [ -z \"$base\" ] || VERDRYX_DRIFT_ON=1\n", "  VERDRYX_DRIFT_ON=1\n")')" \
	"no baseline anywhere: got"

run_case "routines-run-by-default: a saved baseline is forgotten on a plain re-run" fail \
	"$RBD" \
	"$(py 'edit("install.sh", "    base=\"$(slo_env_get ROUTINE_VERDRYX_BASELINE)\"\n", "    base=\"\"\n")')" \
	"a plain re-run with a saved baseline: got"

run_case "routines-run-by-default: an empty baseline does not take the saved one away" fail \
	"$RBD" \
	"$(py 'edit("install.sh", "slo_env_drop ROUTINE_VERDRYX_BASELINE; fi", ":; fi")')" \
	"the saved baseline after an empty one: got"

run_case "routines-run-by-default: the drift profile is never started" fail \
	"$RBD" \
	"$(py 'edit("install.sh", "if [ \"$VERDRYX_DRIFT_ON\" = 1 ]; then UP_PROFILES+=(--profile routines); fi\n", "")')" \
	"does not start the routines profile"

run_case "routines-run-by-default: the block is gone (measured nothing)" fail \
	"$RBD" \
	"$(py 'edit("install.sh", "# routines: begin\n", "# routines block\n")')" \
	"the installer was NOT measured"

run_case "routines-run-by-default: a comment is reworded (must pass)" pass \
	"$RBD" \
	"$(py 'edit("install.sh", "# Two routines of the box that need", "# Two of the routines here that need")')"

run_case "drills-broker: a call that names no server has nowhere to go" fail \
	'./scripts/drills-reach-the-broker.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_UPSTREAM: http://typryx:4320/mcp\n", "")')" \
	"the broker has no default server"

run_case "drills-broker: the default server is the web" fail \
	'./scripts/drills-reach-the-broker.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_UPSTREAM: http://typryx:4320/mcp\n", "      TOKENFUSE_MCP_UPSTREAM: http://scopyx:4300/\n")')" \
	"not the typed plane"

# invariant 106: the broker fits its memory. Each fault takes the sum over the limit, leaves a number to the image, or
# lets a tool server take or send what the broker refuses.
run_case "broker-memory: twice the calls in the same memory" fail \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_MAX_CONCURRENT_CALLS: \"8\"", "TOKENFUSE_MCP_MAX_CONCURRENT_CALLS: \"16\"")')" \
	"over the broker's limit"

run_case "broker-memory: the memory limit goes back to 512m" fail \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 'edit("compose.yaml", "(CLAUDE.md invariant 106).\n    mem_limit: 1g\n", "(CLAUDE.md invariant 106).\n    mem_limit: 512m\n")')" \
	"over the broker's limit of 512 MiB"

# With requests this small a call holds the most while its answer is scanned: 13 of them are 1002 MiB as parsed JSON.
run_case "broker-memory: the scanners are outside the sum" fail \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_MAX_CONCURRENT_CALLS: \"8\"", "TOKENFUSE_MCP_MAX_CONCURRENT_CALLS: \"13\"")
edit("compose.yaml", "TOKENFUSE_MAX_BODY_BYTES: \"1048576\"", "TOKENFUSE_MAX_BODY_BYTES: \"65536\"")')" \
	"can take 1156 MiB, most of it while a scanner reads, over the broker's limit"

run_case "broker-memory: the largest answer is left to the image" fail \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MCP_UPSTREAM_MAX_BODY_BYTES: \"2097152\"\n", "")')" \
	"does not set TOKENFUSE_MCP_UPSTREAM_MAX_BODY_BYTES"

run_case "broker-memory: the largest request is left to the image" fail \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_MAX_BODY_BYTES: \"1048576\"\n", "")')" \
	"does not set TOKENFUSE_MAX_BODY_BYTES"

run_case "broker-memory: a request typryx takes is refused by the broker" fail \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MAX_BODY_BYTES: \"1048576\"", "TOKENFUSE_MAX_BODY_BYTES: \"65536\"")')" \
	"which typryx and scopyx take"

run_case "broker-memory: a browser page is longer than an answer" fail \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 's = open("compose.yaml").read(); i = s.index("\n  scopyx-browser:\n"); j = s.index("SCOPYX_MAX_BYTES: \"1048576\"", i); open("compose.yaml", "w").write(s[:j] + "SCOPYX_MAX_BYTES: \"33554432\"" + s[j + 27:])')" \
	"scopyx-browser: a page of 32 MiB"

run_case "broker-memory: the broker is gone (measured nothing)" fail \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 'edit("compose.yaml", "\n  tokenfuse-mcp-broker:\n", "\n  tokenfuse-mcp-door:\n")')" \
	"measured NOTHING"

run_case "broker-memory: the broker reads a request before its caller is known" fail \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
i = s.index("\n  tokenfuse-mcp-broker:\n")
s2, n = re.subn(r"tokenfuse:v[0-9]+\.[0-9]+\.[0-9]+@", "tokenfuse:v1.40.0@", s[i:], count=1)
assert n == 1
open("compose.yaml", "w").write(s[:i] + s2)')" \
	"is tokenfuse v1.40.0"

run_case "broker-memory: fewer calls (must pass)" pass \
	'./scripts/broker-fits-its-memory.sh' \
	"$(py 'edit("compose.yaml", "TOKENFUSE_MCP_MAX_CONCURRENT_CALLS: \"8\"", "TOKENFUSE_MCP_MAX_CONCURRENT_CALLS: \"6\"")')"

# invariant 105: a held call, approved by a person who saw it, passes once.
HCO='./scripts/a-held-call-passes-once.sh'

run_case "a-held-call-passes-once: the walk stops looking at the second repeat" fail \
	"$HCO" \
	"$(py 'edit(".github/held-call.py", "if held(\"2+2\", \"one approval opened the call twice\") == first:", "if False:")')" \
	"B. opens-twice: the walk ends OK"

run_case "a-held-call-passes-once: the walk never repeats the approved call" fail \
	"$HCO" \
	"$(py 'edit(".github/held-call.py", "if call(\"2+2\")[0] != \"passed\":", "if False:")')" \
	"B. repeat-held: the walk"

run_case "a-held-call-passes-once: the walk does not try other arguments" fail \
	"$HCO" \
	"$(py 'edit(".github/held-call.py", "if held(\"3+1\", \"the grant opened a call with other arguments\") == first:", "if False:")')" \
	"B. opens-others: the walk"

run_case "a-held-call-passes-once: the walk does not try a bare key" fail \
	"$HCO" \
	"$(py 'edit(".github/held-call.py", "refused(decide(first), \"approver_statement_required\", \"an admin key alone decided a held call\")", "pass")')" \
	"B. key-approves: the walk ends OK"

run_case "a-held-call-passes-once: the walk does not try an unread call" fail \
	"$HCO" \
	"$(py 'edit(".github/held-call.py", "refused(decide(first, statement(first, seen[\"tool_call_digest\"], \"none\")), \"approver_statement_mismatch\",\n        \"a person who was not shown the arguments approved the call\")", "pass")')" \
	"B. unread-approved: the walk ends OK"

run_case "a-held-call-passes-once: the walk does not try a call too long to show" fail \
	"$HCO" \
	"$(py 'edit(".github/held-call.py", "refused(decide(long_call, statement(long_call, unseen[\"tool_call_digest\"], \"none\")), \"preview_required\",\n        \"a call whose arguments are too long to be shown was approved\")", "pass")')" \
	"B. long-approved: the walk ends OK"

run_case "a-held-call-passes-once: the walk signs a statement wardryx would refuse" fail \
	"$HCO" \
	"$(py 'edit(".github/held-call.py", "\"typ\": \"approver-statement+jwt\"", "\"typ\": \"JWT\"")')" \
	"A. the walk does not end OK"

run_case "a-held-call-passes-once: the walk prints the statement" fail \
	"$HCO" \
	"$(py 'edit(".github/held-call.py", "status, answer = decide(first, statement(first, seen[\"tool_call_digest\"], seen[\"pvd\"]))\n", "status, answer = decide(first, statement(first, seen[\"tool_call_digest\"], seen[\"pvd\"]))\nprint(answer)\n")')" \
	"prints a key, a token or a statement"

run_case "a-held-call-passes-once: the workflow stops walking the path" fail \
	"$HCO" \
	"$(py 'edit(".github/workflows/install.yml", "          sudo python3 \"$GITHUB_WORKSPACE/.github/held-call.py\" /opt/agent-stack\n", "          true\n")')" \
	"does not walk the path"

run_case "a-held-call-passes-once: the document forgets that the pass is one" fail \
	"$HCO" \
	"$(py 'edit("docs/holds-and-record.md", "passes once", "passes")')" \
	"does not say: passes once"

run_case "a-held-call-passes-once: the walk is gone (measured nothing)" fail \
	"$HCO" \
	"$(py 'import os
os.remove(".github/held-call.py")')" \
	"measured NOTHING"

run_case "a-held-call-passes-once: a comment in the walk is reworded (must pass)" pass \
	"$HCO" \
	"$(py 'edit(".github/held-call.py", "# DER: SEQUENCE { INTEGER r, INTEGER s }, both short for P-256;", "# DER: SEQUENCE { INTEGER r, INTEGER s }, each short for P-256;")')"

# invariant 81 (stack-single#62): no fresh .env over a stack whose volumes are already on the box.
EGV='./scripts/env-is-not-regenerated-over-a-stack.sh'

run_case "env-guard: volumes on the box do not stop a fresh .env" fail \
	"$EGV" \
	"$(py 'edit("install.sh", "  [ -n \"$vols\" ] || return 0\n", "  return 0\n")')" \
	"refuse-labelled: the run went on"

run_case "env-guard: a Docker that does not answer is read as an empty box" fail \
	"$EGV" \
	"$(py 'edit("install.sh", "  if ! docker info >/dev/null 2>&1; then\n", "  if false; then\n")')" \
	"refuse-down: the refusal does not name FRESH_ENV=1"

run_case "env-guard: only labelled volumes are looked for" fail \
	"$EGV" \
	"$(py 'edit("install.sh", " docker volume ls -q --filter name=agent-stack_ | { grep '"'"'^agent-stack_'"'"' || true; };", "")')" \
	"refuse-unlabelled: the run went on"

run_case "env-guard: another project's volume stops a fresh box" fail \
	"$EGV" \
	"$(py 'edit("install.sh", " | { grep '"'"'^agent-stack_'"'"' || true; }", "")')" \
	"go-foreign: the run stopped"

run_case "env-guard: a fresh box with no volumes stops the run" fail \
	"$EGV" \
	"$(py 'edit("install.sh", " | { grep '"'"'^agent-stack_'"'"' || true; }", " | grep '"'"'^agent-stack_'"'"'")')" \
	"go-none: the run stopped"

run_case "env-guard: an empty .env counts as one" fail \
	"$EGV" \
	"$(py 'edit("install.sh", "  [ -s \"$envf\" ] && return 0\n", "  [ -e \"$envf\" ] && return 0\n")')" \
	"refuse-empty: the run went on"

run_case "env-guard: the refusal stops naming the way through" fail \
	"$EGV" \
	"$(py 'edit("install.sh", " If you mean a new .env over these volumes, set FRESH_ENV=1.", "")')" \
	"does not name FRESH_ENV=1"

run_case "env-guard: the check moves after the first package install" fail \
	"$EGV" \
	"$(py 'edit("install.sh", "env_guard_check\n# env-guard: end\n", "# env-guard: end\n")
edit("install.sh", "say \"credentials\"\n", "say \"credentials\"\nenv_guard_check\n")')" \
	"runs after the first apt-get"

run_case "env-guard: the README loses the backup section" fail \
	"$EGV" \
	"$(py 'edit("README.md", "## Back up .env\n", "## Keeping .env\n")')" \
	"has no '## Back up .env' section"

run_case "env-guard: the block is gone (measured nothing)" fail \
	"$EGV" \
	"$(py 'edit("install.sh", "# env-guard: begin\n", "# env-guard begins\n")')" \
	"measured nothing"

run_case "env-guard: a comment in the block is reworded (must pass)" pass \
	"$EGV" \
	"$(py 'edit("install.sh", "# run). So a run that finds no .env asks Docker", "# run). So a run finding no .env asks Docker")')"
# invariant 82: the console's revoke button, with a key of its own only the console holds, as a file.
CRV='./scripts/console-revoke-is-wired.sh'

run_case "console-revoke: the console loses vouchryx's address" fail \
	"$CRV" \
	"$(py 'edit("compose.yaml", "      GENARYX_VOUCHRYX_URL: http://vouchryx:4310\n", "")')" \
	"GENARYX_VOUCHRYX_URL"

run_case "console-revoke: the console loses its key file" fail \
	"$CRV" \
	"$(py 'edit("compose.yaml", "      GENARYX_VOUCHRYX_REVOKE_KEY_FILE: /run/console-revoke/revoke.key\n", "")')" \
	"has no GENARYX_VOUCHRYX_REVOKE_KEY_FILE"

run_case "console-revoke: the key is mounted read-write" fail \
	"$CRV" \
	"$(py 'edit("compose.yaml", "      - ./console-revoke:/run/console-revoke:ro\n", "      - ./console-revoke:/run/console-revoke\n")')" \
	"mounts ./console-revoke read-write"

run_case "console-revoke: vouchryx does not take the console's key" fail \
	"$CRV" \
	"$(py 'edit("compose.yaml", "${VOUCHRYX_REVOKE_KEYS:-}${CONSOLE_REVOKE_KEY:+,${CONSOLE_REVOKE_KEY}}", "${VOUCHRYX_REVOKE_KEYS:-}")')" \
	"not the operator's key and the console's"

run_case "console-revoke: another service mounts the console's key" fail \
	"$CRV" \
	"$(py 'edit("compose.yaml", "      - costcrewdata:/var/lib/costcrew\n    read_only: true\n", "      - costcrewdata:/var/lib/costcrew\n      - ./console-revoke:/run/x:ro\n    read_only: true\n")')" \
	"is the console's alone"

run_case "console-revoke: the key file is readable by its group" fail \
	"$CRV" \
	"$(py 'edit("install.sh", "chmod 0400 \"$key\"; } || die \"could not give the console'"'"'s revoke key", "chmod 0440 \"$key\"; } || die \"could not give the console'"'"'s revoke key")')" \
	"not 0400"

run_case "console-revoke: the key file gets a newline" fail \
	"$CRV" \
	"$(py 'edit("install.sh", "( umask 077; printf '"'"'%s'"'"' \"$want\" >\"$tmp\" )", "( umask 077; printf '"'"'%s\\n'"'"' \"$want\" >\"$tmp\" )")')" \
	"exactly"

run_case "console-revoke: a link at the key's name is followed" fail \
	"$CRV" \
	"$(py 'edit("install.sh", "    mv -f \"$tmp\" \"$key\" || die \"could not put the console'"'"'s revoke key in place at $key\"", "    cat \"$tmp\" >\"$key\" || die \"could not put the console'"'"'s revoke key in place at $key\"")')" \
	"was followed"

run_case "console-revoke: install.sh stops asking vouchryx about the key" fail \
	"$CRV" \
	"$(py 'edit("install.sh", "vouchryx accepts the console'"'"'s revoke key (nothing revoked)", "vouchryx answers")')" \
	"does not check that vouchryx accepts"

run_case "console-revoke: the block is gone (measured nothing)" fail \
	"$CRV" \
	"$(py 'edit("install.sh", "# console-revoke-key: begin\n", "# console-revoke-key begins\n")')" \
	"measured nothing"

run_case "console-revoke: a note is reworded (must pass)" pass \
	"$CRV" \
	"$(py 'edit("install.sh", "note \"console revoke key written to $key (never printed)\"", "note \"console revoke key put at $key (never printed)\"")')"
# invariant 83: every install asks the box, producer by producer, who can write what on the bus.
BWP='./scripts/bus-writers-are-probed.sh'

run_case "bus-writers: a stream drops out of the table" fail \
	"$BWP" \
	"$(py 'edit("install.sh", " 20020:10001:-:verdryx.ndjson", "")')" \
	"does not ask about it"

run_case "bus-writers: the table names the wrong uid" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "20005:10001:-:typryx.ndjson", "20006:10001:-:typryx.ndjson")')" \
	"BUS_WRITERS asks about typryx.ndjson as uid 20006"

run_case "bus-writers: the risk journal drops out of the table" fail \
	'./scripts/bus-writers-are-probed.sh' \
	"$(py 'edit("install.sh", " 65532:10001:-:idryx-risk.ndjson", "")')" \
	"idryx-risk.ndjson is created on the bus for uid 65532 and BUS_WRITERS does not ask about it"

run_case "bus-writers: the probe drops a writer's extra group" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "    [ \"$extra\" = - ] || groups=(--group-add \"$extra\")\n", "")')" \
	"without the group"

run_case "bus-writers: the probe stops trying another stream" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "        if ( : >>\"$f\" ) 2>/dev/null; then echo \"appended to $n\"; bad=1; fi\n", "")')" \
	"a bus with other-writable passed"

run_case "bus-writers: a rename that went through is not put back" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "then mv \"$f.probe\" \"$f\"; echo \"renamed $n\"", "then echo \"renamed $n\"")')" \
	"not every stream back under its own name"

run_case "bus-writers: the probe lists the directory instead of naming the streams" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "      for n in \"$@\"; do\n        [ \"$n\" = \"$own\" ] && continue\n        f=\"/e/$n\"\n", "      for f in /e/*.ndjson; do\n        n=\"${f##*/}\"\n        [ \"$n\" = \"$own\" ] && continue\n")')" \
	"a bus with other-writable passed"

run_case "bus-writers: a producer's missing stream passes" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "        echo \"its own $own is not on the bus\"; bad=1\n", "        echo \"note: no $own\"\n")')" \
	"every producer's stream must be there"

run_case "bus-writers: an attempt runs outside a subshell" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "        if ( : >>\"$f\" ) 2>/dev/null; then", "        if : >>\"$f\" 2>/dev/null; then")')" \
	"not in a subshell"

run_case "bus-writers: the probe gets a network" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "docker run --rm --network none --user \"$uid:$gid\"", "docker run --rm --user \"$uid:$gid\"")')" \
	"is on a network"

run_case "bus-writers: install.sh stops running the probe" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "      \"bus_writers_probe\"\n", "      \"true\"\n")')" \
	"does not run bus_writers_probe"

run_case "bus-writers: the README says the bus is open again" fail \
	"$BWP" \
	"$(py 'edit("README.md", "Who can write what on the bus.", "What is still open: any writer in the bus group can append to any other plane'"'"'s file. Who can write what on the bus.")')" \
	"the README still says"

run_case "bus-writers: the block is gone (measured nothing)" fail \
	"$BWP" \
	"$(py 'edit("install.sh", "# bus-writers: begin\n", "# bus-writers begins\n")')" \
	"measured nothing"

run_case "bus-writers: a comment is reworded (must pass)" pass \
	"$BWP" \
	"$(py 'edit("install.sh", "# its own stream and must NOT be able to append to", "# its own stream, and must NOT be able to append to")')"
# invariant 85: every service carries a memory limit of its own.
EML='./scripts/every-service-has-a-memory-limit.sh'

run_case "mem-limit: a service loses its limit" fail \
	"$EML" \
	"$(py 'edit("compose.yaml", "    pids_limit: 512\n    mem_limit: 512m\n", "    pids_limit: 512\n")')" \
	"wardryx has no mem_limit"

run_case "mem-limit: the anchor carries one limit for all" fail \
	"$EML" \
	"$(py 'edit("compose.yaml", "  ulimits: { core: 0 }\n", "  ulimits: { core: 0 }\n  mem_limit: 512m\n")')" \
	"an anchor above the services carries mem_limit"

run_case "mem-limit: the console is squeezed below its work" fail \
	"$EML" \
	"$(py 's = open("compose.yaml").read()
i = s.index("  console:\n")
j = s.index("    mem_limit: 2g\n", i)
open("compose.yaml", "w").write(s[:j] + "    mem_limit: 512m\n" + s[j + len("    mem_limit: 2g\n"):])')" \
	"console has 512 MiB, below 1 GiB"

run_case "mem-limit: the witness goes back to the limit forge killed it at" fail \
	"$EML" \
	"$(py 's = open("compose.yaml").read()
i = s.index("  keyryx-witness:\n")
j = s.index("    mem_limit: 1g\n", i)
open("compose.yaml", "w").write(s[:j] + "    mem_limit: 256m\n" + s[j + len("    mem_limit: 1g\n"):])')" \
	"keyryx-witness has 256 MiB, below 1 GiB"

run_case "mem-limit: a typo leaves a limit in kilobytes" fail \
	"$EML" \
	"$(py 'edit("compose.yaml", "    pids_limit: 512\n    mem_limit: 512m\n", "    pids_limit: 512\n    mem_limit: 512k\n")')" \
	"below 64 MiB"

run_case "mem-limit: a limit that limits nothing" fail \
	"$EML" \
	"$(py 'edit("compose.yaml", "    pids_limit: 512\n    mem_limit: 512m\n", "    pids_limit: 512\n    mem_limit: 64g\n")')" \
	"above 4 GiB"

run_case "mem-limit: the services are gone (measured nothing)" fail \
	"$EML" \
	"$(py 'edit("compose.yaml", "\nservices:\n", "\nservicez:\n")')" \
	"FAIL mem-limit"

run_case "mem-limit: one plane is given more room (must pass)" pass \
	"$EML" \
	"$(py 'edit("compose.yaml", "    pids_limit: 512\n    mem_limit: 512m\n", "    pids_limit: 512\n    mem_limit: 768m\n")')"
# invariant 84: a piped install runs the latest release's tree, only behind its signature.
PTV='./scripts/piped-tree-is-verified.sh'

# A cut download and an unfinished signature check are tried again, within limits (CLAUDE.md invariants 44, 84).
DAR=./scripts/downloads-are-retried.sh
run_case "downloads-are-retried: a connection cut in a body is not tried again" fail \
	"$DAR" \
	"$(py 'edit("install.sh", "6|7|16|18|28|", "6|7|16|28|")')" \
	"cut-tree: it did not pass"
run_case "downloads-are-retried: a 404 is tried again" fail \
	"$DAR" \
	"$(py 'edit("install.sh", "6|7|16|18|28|", "6|7|16|18|22|28|")')" \
	"gone-bundle: bundle was asked"
run_case "downloads-are-retried: another identity is tried again" fail \
	"$DAR" \
	"$(py 'edit("install.sh", "<<<\"$COSIGN_OUT\"; then return \"$rc\"; fi", "<<<\"$COSIGN_OUT\"; then :; fi")')" \
	"image-wrong-identity: verify was asked"
run_case "downloads-are-retried: a registry with no bundle for a moment ends the install" fail \
	"$DAR" \
	"$(py 'edit("install.sh", "COSIGN_TRANSIENT=\x27no valid bundles exist in registry|", "COSIGN_TRANSIENT=\x27")')" \
	"image-empty-then-good: it did not pass"
run_case "downloads-are-retried: a download goes round the helper" fail \
	"$DAR" \
	"$(py 'edit("install.sh", "# image-verify: end\n", "curl -fsSL -o /tmp/x https://example.invalid/x\n# image-verify: end\n")')" \
	"a download does not go through fetch"
run_case "no-download-outside-build: a fetch to a file with no check" fail \
	./scripts/no-unverified-download-outside-build.sh \
	"$(py 'edit("install.sh", "# image-verify: end\n", "fetch \"$STACK_DIR/x\" https://example.invalid/x -L\n# image-verify: end\n")')" \
	"not one of the named exceptions"

run_case "piped-tree: the signature is checked after the tree is unpacked" fail \
	"$PTV" \
	"$(py 'edit("install.sh", "  if ! cosign_retry \"$d/bin/cosign\" verify-blob", "  tree_unpack \"$d/$STACK_TREE_ASSET\" \"$d/tree\"\n  exec env STACK_TREE_VERIFIED=\"$tag\" STACK_TREE_TMP=\"$d\" bash \"$TREE_ROOT/install.sh\" </dev/null\n  if ! cosign_retry \"$d/bin/cosign\" verify-blob")')" \
	"bad-signature: it was not refused"

run_case "piped-tree: the identity is widened to any repository" fail \
	"$PTV" \
	"$(py 'edit("install.sh", "STACK_TREE_SIGNER_PREFIX='"'"'https://github.com/TAIPANBOX/stack-single/.github/workflows/release.yml@refs/tags/'"'"'", "STACK_TREE_SIGNER_PREFIX='"'"'https://github.com/TAIPANBOX/'"'"'")')" \
	"not exactly this repository"

run_case "piped-tree: a failed check falls back to main" fail \
	"$PTV" \
	"$(py 'edit("install.sh", "    tree_die \"the tree of release $tag does not carry a signature", "    curl -fsSL -o \"$d/main.tar.gz\" \"${STACK_MAIN_TARBALL:-x}\" || true\n    tree_die \"the tree of release $tag does not carry a signature")')" \
	"fell back to fetching main"

run_case "piped-tree: a tree of another version is accepted" fail \
	"$PTV" \
	"$(py 'edit("install.sh", "  [ \"$got\" = \"$want\" ] || tree_die", "  true || tree_die")')" \
	"other-version: it was not refused"

run_case "piped-tree: a member that climbs out of the tarball is unpacked" fail \
	"$PTV" \
	"$(py 'edit("install.sh", "  if grep -qE '"'"'(^/|(^|/)\\.\\.(/|$))'"'"' <<<\"$names\"; then", "  if false; then")')" \
	"climbs out was not refused by the block itself"

run_case "piped-tree: a server can name an older release as the latest" fail \
	"$PTV" \
	"$(py 'edit("install.sh", "    tree_die \"$base/latest names $tag, older than this script", "    true || tree_die \"$base/latest names $tag, older than this script")')" \
	"older-latest: it was not refused"

run_case "piped-tree: the README points back at main" fail \
	"$PTV" \
	"$(py 'edit("README.md", "curl -fsSL https://github.com/TAIPANBOX/stack-single/releases/latest/download/install.sh | bash", "curl -fsSL https://raw.githubusercontent.com/TAIPANBOX/stack-single/main/install.sh | bash")')" \
	"README's install line"

run_case "piped-tree: the release workflow stops signing" fail \
	"$PTV" \
	"$(py 'edit(".github/workflows/release.yml", "sign-blob --yes --bundle stack-single.tar.gz.sigstore.json stack-single.tar.gz", "true")')" \
	"does not sign"

run_case "piped-tree: the block is gone (measured nothing)" fail \
	"$PTV" \
	"$(py 'edit("install.sh", "# tree-bootstrap: begin\n", "# tree-bootstrap begins\n")')" \
	"measured nothing"

run_case "piped-tree: a refusal is reworded (must pass)" pass \
	"$PTV" \
	"$(py 'edit("install.sh", "so its tree was not used. Nothing was changed.\"\n  tree_cosign_install", "so its tree was not used at all. Nothing was changed.\"\n  tree_cosign_install")')"


# ---- keyryx-custody-announces-on-the-bus (CLAUDE.md invariant 86) --------------------
KCA='./scripts/keyryx-custody-announces-on-the-bus.sh'

run_case "keyryx-custody: custody loses its stream" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "      KEYRYX_EVENTS: /var/lib/stack/events/keyryx-custody.ndjson\n", "")')" \
	"sets no KEYRYX_EVENTS"

run_case "keyryx-custody: the stream moves inside KEYRYX_DATA" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "      KEYRYX_EVENTS: /var/lib/stack/events/keyryx-custody.ndjson\n", "      KEYRYX_EVENTS: /var/lib/keyryx/keyryx-custody.ndjson\n")')" \
	"is inside KEYRYX_DATA"

run_case "keyryx-custody: custody writes the witness's file" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "      KEYRYX_EVENTS: /var/lib/stack/events/keyryx-custody.ndjson\n", "      KEYRYX_EVENTS: /var/lib/stack/events/keyryx.ndjson\n")')" \
	"not keyryx-custody.ndjson"

run_case "keyryx-custody: custody mounts the bus read only" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "nothing it does not own (invariant 41).\n      - events:/var/lib/stack/events\n", "nothing it does not own (invariant 41).\n      - events:/var/lib/stack/events:ro\n")')" \
	"mounts the bus read only"

run_case "keyryx-custody: init-volumes gives the stream to the witness's uid" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "chown 20101:10001 /vol/events/keyryx-custody.ndjson", "chown 20100:10001 /vol/events/keyryx-custody.ndjson")')" \
	"custody writes only a file it owns"

run_case "keyryx-custody: init-volumes stops making the stream" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "[ -e /vol/events/keyryx-custody.ndjson ] || : > /vol/events/keyryx-custody.ndjson\n", "")')" \
	"does not pre-create /vol/events/keyryx-custody.ndjson"

run_case "keyryx-custody: custody is handed a network admin key" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "      KEYRYX_EVENTS: /var/lib/stack/events/keyryx-custody.ndjson\n", "      KEYRYX_EVENTS: /var/lib/stack/events/keyryx-custody.ndjson\n      KEYRYX_ADMIN_KEYS: ${KEYRYX_ADMIN_KEYS:-}\n")')" \
	"sets KEYRYX_ADMIN_KEYS"

run_case "keyryx-custody: install.sh writes an admin key" fail \
	"$KCA" \
	"$(py 'edit("install.sh", "#!/usr/bin/env bash\n", "#!/usr/bin/env bash\nKEYRYX_ADMIN_KEYS=x\n")')" \
	"install.sh:2 assigns KEYRYX_ADMIN_KEYS"

run_case "keyryx-custody: keyryx is pinned back to v0.1.5" fail \
	"$KCA" \
	"$(py 'edit_all("compose.yaml", "keyryx:v0.2.4@sha256:8137b5db69e2fe2a4c97c23c60518896a300c7d393d3790d03d7d6a914289f55", "keyryx:v0.1.5@sha256:967dd49907d48edea9cb0af926ec9beae39de31909ced8149eff1546200d99e7")')" \
	"keyryx 0.2.0 is the first"

run_case "keyryx-custody: heraldyx is pinned below 0.10.0" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "heraldyx:v0.11.0@sha256:00f98ed70d570069c06fa388b29ee14c2bfe91cd83bbce69545df78689b0cf00", "heraldyx:v0.9.1@sha256:ad1b03a2007a2163cc55378899c9640becf2e4f4d70cef83c6840528bbe7bc6e")')" \
	"0.10.0 is the first that renders keyryx-custody.ndjson"

run_case "keyryx-custody: the README loses the admin commands" fail \
	"$KCA" \
	"$(py 'edit_all("docs/keyryx.md", "keyryx admin revoke", "keyryx revoke")')" \
	"does not name \`keyryx admin revoke\`"

run_case "keyryx-custody: custody joins the bus group" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "    user: \"20101:20101\"\n", "    user: \"20101:20101\"\n    group_add: [\"10001\"]\n")')" \
	"custody needs no group"

run_case "keyryx-custody: no custody service (measured nothing)" fail \
	"$KCA" \
	"$(py 'edit("compose.yaml", "    command:\n      - custody\n", "    command:\n      - custodian\n")')" \
	"measured nothing"

run_case "keyryx-custody: the comment on custody's stream is reworded (must pass)" pass \
	"$KCA" \
	"$(py 'edit("compose.yaml", "      # KEYRYX_ADMIN_KEYS is set nowhere: keyryx 0.2.0 refuses", "      # KEYRYX_ADMIN_KEYS is never set: keyryx 0.2.0 refuses")')"

run_case "bus-names: the heraldyx pin goes back before custody's stream" fail \
	'./scripts/bus-names-match-their-source.sh' \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/heraldyx:v0.11.0@", "ghcr.io/taipanbox/heraldyx:v0.9.1@")')" \
	"keyryx-custody.ndjson is on this bus and compose.yaml pins heraldyx v0.9.1"

# ---- console-reads-the-assure-tabs (CLAUDE.md invariant 87) ---------------------------
CAT='./scripts/console-reads-the-assure-tabs.sh'

run_case "console-assure: the console goes back to genaryx-console" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "    image: ${CONSOLE_IMAGE:-ghcr.io/taipanbox/genaryx:v0.4.0@sha256:6643881a7304dcb1b8085a8e88698c6ebde17c7e2d459fa828444686b9c7ce23}\n    # Not on `agents`", "    image: ${CONSOLE_IMAGE:-ghcr.io/taipanbox/genaryx-console:v1.14.0@sha256:583fcbe19330c461c6de7784f383620feaabf3f7474f977917570b6dfd3641ca}\n    # Not on `agents`")')" \
	"not genaryx's own release image"

run_case "console-assure: a routine runs another console image" fail \
	"$CAT" \
	"$(py 's = open("compose.yaml").read()
a = "ghcr.io/taipanbox/genaryx:v0.4.0@sha256:6643881a7304dcb1b8085a8e88698c6ebde17c7e2d459fa828444686b9c7ce23"
i = s.rindex(a)
open("compose.yaml", "w").write(s[:i] + "ghcr.io/taipanbox/genaryx:v0.1.1@sha256:" + "1" * 64 + s[i + len(a):])')" \
	"the console's image is one pin"

run_case "console-assure: the journal path drifts from heraldyx's" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "      GENARYX_HERALDYX_SENT: /var/lib/stack/heraldyx/sent.ndjson\n", "      GENARYX_HERALDYX_SENT: /var/lib/stack/heraldyx/journal.ndjson\n")')" \
	"not /var/lib/stack/heraldyx/sent.ndjson"

run_case "console-assure: heraldyx's volume is not mounted" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "      - heraldyxstate:/var/lib/stack/heraldyx:ro\n      - records:", "      - records:")')" \
	"does not mount heraldyx's volume heraldyxstate"

run_case "console-assure: heraldyx's journal is mounted writable" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "      - heraldyxstate:/var/lib/stack/heraldyx:ro\n", "      - heraldyxstate:/var/lib/stack/heraldyx\n")')" \
	"mounts heraldyxstate at /var/lib/stack/heraldyx writable"

run_case "console-assure: the Keys tab names the wrong port" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "      GENARYX_KEYRYX_URL: http://keyryx:4340\n", "      GENARYX_KEYRYX_URL: http://keyryx:4341\n")')" \
	"not http://keyryx:4340"

run_case "console-assure: the console names a witness that has no network" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "      GENARYX_KEYRYX_URL: http://keyryx:4340\n", "      GENARYX_KEYRYX_URL: http://keyryx:4340\n      GENARYX_KEYRYX_WITNESS_URL: http://keyryx-witness:4341\n")')" \
	"has no network to answer on"

run_case "console-assure: the record is read from the wrong directory" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "      GENARYX_TRAILRYX_DATA_DIR: /var/lib/stack/records\n", "      GENARYX_TRAILRYX_DATA_DIR: /var/lib/stack/records/acme\n")')" \
	"the directory the seal passes as --data"

run_case "console-assure: the record is mounted writable" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "      - records:/var/lib/stack/records:ro\n      - keyryxattest:/run/keyryx/attestations:ro\n", "      - records:/var/lib/stack/records\n      - keyryxattest:/run/keyryx/attestations:ro\n")')" \
	"mounts records at /var/lib/stack/records writable"

run_case "console-assure: the attestations are not mounted" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "      - records:/var/lib/stack/records:ro\n      - keyryxattest:/run/keyryx/attestations:ro\n", "      - records:/var/lib/stack/records:ro\n")')" \
	"does not mount the attestations volume"

run_case "console-assure: no record seal to compare with (measured nothing)" fail \
	"$CAT" \
	"$(py 'edit("compose.yaml", "        data=/var/lib/stack/records\n", "        datadir=/var/lib/stack/records\n")')" \
	"measured nothing"

run_case "console-image: the approver key set is asked of the first image compose lists" fail \
	'./scripts/approver-key-is-wired.sh' \
	"$(py 'edit("install.sh", "  img=\"$(console_image)\" || img=\"\"\n", "  img=\"$(\"${COMPOSE[@]}\" config --images console 2>/dev/null | head -1)\" || img=\"\"\n")')" \
	"the variable naming the key set is not written when the console can print it"

run_case "console-image: the preview key is asked of the first image compose lists" fail \
	'./scripts/preview-key-is-wired.sh' \
	"$(py 'edit("install.sh", "\n    img=\"$(console_image)\" || img=\"\"\n", "\n    img=\"$(\"${COMPOSE[@]}\" config --images console 2>/dev/null | head -1)\" || img=\"\"\n")')" \
	"did not set WARDRYX_PREVIEW_RECIPIENT"

run_case "console-assure: a box built from source keeps the old console tag" fail \
	"$CAT" \
	"$(py 'edit("install.sh", "      stack/genaryx-console:dev) [ \"$var\" = CONSOLE_IMAGE ] || continue ;; # the console\x27s tag before 1.15.0\n", "")')" \
	"keeps its old console"

run_case "console-assure: the Keys comment is reworded (must pass)" pass \
	"$CAT" \
	"$(py 'edit("compose.yaml", "      # Keys: custody", "      # The Keys tab: custody")')"

# ---- CLAUDE.md invariant 88: this site's vouchryx issuer is its own and the doors' -----------
VXG='./scripts/vouchryx-issuer-is-the-doors.sh'

run_case "vouchryx-issuer: the gateway's issuer is written as a literal again" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "identity_env_set TOKENFUSE_DELEGATION_ISSUER \"$VX_ISSUER\"\n", "identity_env_set TOKENFUSE_DELEGATION_ISSUER http://vouchryx:4310\n")')" \
	"TOKENFUSE_DELEGATION_ISSUER from something other than"

run_case "vouchryx-issuer: wardryx's issuer is written as a literal again" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "identity_env_set WARDRYX_AGENT_TOKEN_ISSUER \"$VX_ISSUER\"\n", "identity_env_set WARDRYX_AGENT_TOKEN_ISSUER http://vouchryx:4310\n")')" \
	"WARDRYX_AGENT_TOKEN_ISSUER from something other than"

run_case "vouchryx-issuer: compose bakes the issuer in again" fail \
	"$VXG" \
	"$(py 'edit("compose.yaml", "VOUCHRYX_ISSUER: ${VOUCHRYX_ISSUER:-http://vouchryx:4310}", "VOUCHRYX_ISSUER: http://vouchryx:4310")')" \
	"is not this site's .env line"

run_case "vouchryx-issuer: the startup check no longer compares a door" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    [ \"$door\" = \"$own\" ] \\\n      || die", "    true \\\n      || die")')" \
	"chkgw: a gateway that still trusts the default issuer was not refused"

run_case "vouchryx-issuer: the startup check is never called" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "\nvx_doors_issuer_check\n", "\n")')" \
	"never calls vx_doors_issuer_check"

run_case "vouchryx-issuer: a peer beside the default issuer is accepted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  if vx_same \"$VX_ISSUER\" \"$VX_ISSUER_DEFAULT\"; then\n", "  if false; then\n")')" \
	"peerdefault: a peer beside the default issuer was not refused"

run_case "vouchryx-issuer: a peer that is this site's own issuer is accepted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  if vx_same \"$VX_PEER_AUDIENCE\" \"$VX_ISSUER\"; then\n", "  if false; then\n")')" \
	"peerself: a peer that is this site's own issuer was not refused"

run_case "vouchryx-issuer: the allowed audiences lose the peer" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "\"$AGENT_AUDIENCE${VX_PEER_AUDIENCE:+,$VX_PEER_AUDIENCE}\"", "\"$AGENT_AUDIENCE\"")')" \
	"does not carry VOUCHRYX_PEER_AUDIENCE"

run_case "vouchryx-issuer: a refused issuer is echoed back" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "at most 255 characters: vouchryx puts it", "at most 255 characters ($VX_ISSUER): vouchryx puts it")')" \
	"was echoed back"

run_case "vouchryx-issuer: door lines an earlier run wrote stay on the old issuer" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    [ -z \"$(vx_env_get \"$v\")\" ] || [ \"$(vx_env_get \"$v\")\" = \"$VX_ISSUER\" ] || vx_env_set \"$v\" \"$VX_ISSUER\"\n", "    true\n")')" \
	"stuck: a new issuer over doors an earlier run wrote"

run_case "vouchryx-issuer: two lines of one name pass the check" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  [ \"$(env_line count \"$1\")\" -gt 1 ]\n", "  false\n")')" \
	"chkdupown: two VOUCHRYX_ISSUER lines"

run_case "vouchryx-issuer: an issuer in capitals passes as another site's" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "label=\x27[a-z0-9]([a-z0-9-]*[a-z0-9])?\x27", "label=\x27[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?\x27")')" \
	"the malformed issuer 'http://VOUCHRYX:4310' was not refused"

run_case "vouchryx-issuer: the door check forgives a trailing slash" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    [ \"$door\" = \"$own\" ] \\\n", "    vx_same \"$door\" \"$own\" \\\n")')" \
	"chkslash: a door that names the issuer with a trailing slash was not refused"

run_case "vouchryx-issuer: a peer that is the shared default issuer is accepted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  if vx_same \"$VX_PEER_AUDIENCE\" \"$VX_ISSUER_DEFAULT\"; then\n", "  if false; then\n")')" \
	"peershared: a peer that is the issuer every site starts with was not refused"

run_case "bedrock-door: a Bedrock host in capitals passes as an OpenAI upstream" fail \
	'./scripts/bedrock-door.sh' \
	"$(py 'edit("install.sh", "  u=\"$(printf \x27%s\x27 \"$1\" | tr \x27[:upper:]\x27 \x27[:lower:]\x27)\"\n", "  u=\"$1\"\n")')" \
	"in capitals named as an OpenAI upstream was accepted"

run_case "vouchryx-issuer: the startup check's comment is reworded (must pass)" pass \
	"$VXG" \
	"$(py 'edit("install.sh", "# The startup check (CLAUDE.md invariant 88)", "# The check at start (CLAUDE.md invariant 88)")')"

# ---- CLAUDE.md invariant 91: a peer site's agents come in bound to it, through a file ----------
run_case "vouchryx-peer: the workload line loses its |peer marker" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "vx_env_set VOUCHRYX_WORKLOAD_ISSUERS \"$VX_PEER|$VX_ISSUER|$VX_PEER_JWKS_PATH|peer\"", "vx_env_set VOUCHRYX_WORKLOAD_ISSUERS \"$VX_PEER|$VX_ISSUER|$VX_PEER_JWKS_PATH\"")')" \
	"VOUCHRYX_WORKLOAD_ISSUERS is not exactly"

run_case "vouchryx-peer: the workload line names the peer as its own audience" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "vx_env_set VOUCHRYX_WORKLOAD_ISSUERS \"$VX_PEER|$VX_ISSUER|", "vx_env_set VOUCHRYX_WORKLOAD_ISSUERS \"$VX_PEER|$VX_PEER|")')" \
	"VOUCHRYX_WORKLOAD_ISSUERS is not exactly"

run_case "vouchryx-peer: a peer's agent is enrolled in this site's own unit" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    printf \x27%s|peer|local|workload:%s#%s\\n\x27", "    printf \x27%s|agents|local|workload:%s#%s\\n\x27")')" \
	"the agents file is not this site's agent and the peer's"

run_case "vouchryx-peer: a local id outside the peer namespace is enrolled" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "      \"agent://peer.$td/\"*) [[", "      *) [[")')" \
	"pa3: refused, but not for the reason"

run_case "vouchryx-peer: one peer subject is bound twice" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    case \"$subs\" in *\" $sub \"*) echo", "    case \"$subs\" in *\" never \"*) echo")')" \
	"pa11:"

run_case "vouchryx-peer: a key set with a private member is copied in" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  if [[ \"$flat\" =~ \\\"(d|p|q|dp|dq|qi|k|oth)\\\": ]]; then\n", "  if false; then\n")')" \
	"pjprivate:"

run_case "vouchryx-peer: an empty key set is trusted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  if [[ \"$flat\" =~ \\\"keys\\\":\\[\\] ]] || ! [[ \"$flat\" =~ \\\"kty\\\": ]]; then\n", "  if false; then\n")')" \
	"pjempty: a peer key set that is empty was not refused"

run_case "vouchryx-peer: the agents file is left writable by others" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "      && chmod 0444 \"$tmp\" && chown 0:0 \"$tmp\" && mv -f \"$tmp\" \"$d/agents.next\"", "      && chmod 0666 \"$tmp\" && chown 0:0 \"$tmp\" && mv -f \"$tmp\" \"$d/agents.next\"")')" \
	"the agents file is not 0444"

run_case "vouchryx-peer: VOUCHRYX_AGENTS stays beside the agents file" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  vx_env_forget VOUCHRYX_AGENTS\n  { mv -f", "  { mv -f")')" \
	"VOUCHRYX_AGENTS is still in .env beside"

run_case "vouchryx-peer: the check no longer reads the peer's lines in the agents file" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "^\\|agents\\|local\\|sha256:[0-9a-f]{64}$ ]] && [ \"$rest\" = \"$want\" ]; } \\\n", "^\\|agents\\|local\\|sha256:[0-9a-f]{64}$ ]]; } \\\n")')" \
	"chkextra: an agents file with a line binding another issuer was not refused"

run_case "vouchryx-peer: the check at start is never asked about the peer" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "vx_peer_commit\nvx_peer_check\n", "vx_peer_commit\n")')" \
	"vx_peer_parse_check, vx_peer_commit and vx_peer_check"

run_case "vouchryx-peer: status says nothing of the peer" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  vx_check \"vouchryx\x27s peer settings are the ones this installer writes\" vx_peer_check\n", "")')" \
	"stack_checks has no vx_check that runs vx_peer_check"

run_case "vouchryx-peer: compose loses the agents file" fail \
	"$VXG" \
	"$(py 'edit("compose.yaml", "      VOUCHRYX_AGENTS_FILE: ${VOUCHRYX_AGENTS_FILE:-}\n", "")')" \
	"VOUCHRYX_AGENTS_FILE is not the .env line"

run_case "vouchryx-peer: compose bakes a workload issuer in" fail \
	"$VXG" \
	"$(py 'edit("compose.yaml", "VOUCHRYX_WORKLOAD_ISSUERS: ${VOUCHRYX_WORKLOAD_ISSUERS:-}", "VOUCHRYX_WORKLOAD_ISSUERS: ${VOUCHRYX_WORKLOAD_ISSUERS:-https://x.example|https://y.example|/etc/vouchryx/peer.jwks.json|peer}")')" \
	"with no peer in .env"

run_case "vouchryx-peer: compose mounts ./delegation writable" fail \
	"$VXG" \
	"$(py 'edit("compose.yaml", "      - ./delegation:/etc/vouchryx:ro\n", "      - ./delegation:/etc/vouchryx\n")')" \
	"does not mount ./delegation read only"

run_case "vouchryx-peer: a peer that is also a trusted issuer is accepted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  ! vx_in_trusted \"$VX_PEER\" \"${VOUCHRYX_TRUSTED_ISSUERS:-$(vx_env_get VOUCHRYX_TRUSTED_ISSUERS)}\" \\\n", "  true \\\n")')" \
	"ptrusted: a peer that is also a trusted issuer was not refused"

run_case "vouchryx-peer: a peer with agent tokens off is accepted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  [ \"${AGENT_TOKENS_ON:-0}\" = 1 ] \\\n    || die \"VOUCHRYX_PEER_ISSUER enrols", "  true \\\n    || die \"VOUCHRYX_PEER_ISSUER enrols")')" \
	"poff: refused, but not for the reason"

run_case "vouchryx-peer: an audience naming another site than the peer is accepted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    [ -z \"$VX_PEER_AUDIENCE\" ] || vx_same \"$VX_PEER_AUDIENCE\" \"$VX_PEER\" \\\n", "    true \\\n")')" \
	"paudother: a peer audience naming another site than the peer was not refused"

run_case "vouchryx-peer: a refused agents list is printed back" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "die \"VOUCHRYX_PEER_AGENTS (given now or kept in .env) $why.", "die \"VOUCHRYX_PEER_AGENTS ($VX_PEER_SPEC) $why.")')" \
	"the refused value was printed back"

run_case "vouchryx-peer: a re-run drops the kept agents" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "      VX_PEER_SPEC=\"$kspec\"\n      VX_PEER_JWKS_SRC=", "      VX_PEER_SPEC=\"\"\n      VX_PEER_JWKS_SRC=")')" \
	"prerun: a re-run that names nothing changed"

run_case "vouchryx-peer: none leaves the agents file behind" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    rm -f \"$d/agents\" \"$d/peer.jwks.json\" \"$d/agents.next\"", "    rm -f \"$d/peer.jwks.json\" \"$d/agents.next\"")')" \
	"pnone: VOUCHRYX_PEER_ISSUER=none left the agents file"

run_case "vouchryx-peer: the peer is written before this site's agent is enrolled" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "vx_issuer_apply\nagent_tokens_apply\nvx_peer_apply\n", "vx_issuer_apply\nvx_peer_apply\nagent_tokens_apply\n")')" \
	"vx_peer_apply runs before agent_tokens_apply"

run_case "vouchryx-peer: an upper-case local id is enrolled" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  local namere=\u0027^[a-z0-9._-]+$\u0027", "  local namere=\u0027^[A-Za-z0-9._-]+$\u0027")')" \
	"pa16:"

run_case "vouchryx-peer: peer agents are enrolled under an upper-case trust domain" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  [[ \"$td\" =~ ^[a-z0-9.-]+$ ]] \\\n    || { echo \"cannot be enrolled", "  true \\\n    || { echo \"cannot be enrolled")')" \
	"ptdupper:"

run_case "vouchryx-peer: an upper-case peer subject is bound" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  local idre=\u0027^agent://[a-z0-9]([a-z0-9.-]*[a-z0-9])?/[a-z0-9._-]+(/[a-z0-9._-]+)*$\u0027", "  local idre=\u0027^agent://[a-z0-9]([a-z0-9.-]*[a-z0-9])?/[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$\u0027")')" \
	"pa17:"

run_case "vouchryx-peer: a key with no kid is copied in" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  if [ \"$nset\" -ne \"$nkty\" ] || [ \"$nkid\" -lt \"$nkty\" ]; then", "  if false; then")')" \
	"pjnokid:"

run_case "vouchryx-peer: a key set with an escaped member is copied in" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    *\u0027\\u\u0027*) echo \"carries a", "    *\u0027\\u-never\u0027*) echo \"carries a")')" \
	"pjesc:"

run_case "vouchryx-peer: a peer issuer with a percent or a trailing slash is taken" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "(:[1-9][0-9]\u007b0,4\u007d)?(/[A-Za-z0-9._~-]+)*\\$\"", "(:[1-9][0-9]\u007b0,4\u007d)?(/[A-Za-z0-9._~%+-]+)*/?\\$\"")')" \
	"pbad12:"

run_case "vouchryx-peer: a key set rotated with no agents named drops the kept agents" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "            VX_PEER_SPEC=\"$kspec\"\n          fi ;;", "            VX_PEER_SPEC=\"\"\n          fi ;;")')" \
	"prot:"

run_case "vouchryx-peer: another peer over a kept list keeps the old peer's subjects" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "            if [ -z \"$kept\" ] || ! vx_same \"$set\" \"$kept\"; then\n", "            if false; then\n")')" \
	"pmove:"

run_case "vouchryx-peer: VOUCHRYX_PEER_AUDIENCE=none beside a peer is ignored" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    [ \"$VX_PEER_AUDIENCE_SET\" != none ] \\\n", "    true \\\n")')" \
	"paudnone:"

run_case "vouchryx-peer: peer agents with no unit budget are accepted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  [ -n \"$b\" ] \\\n    || die \"VOUCHRYX_PEER_AGENTS enrols", "  true \\\n    || die \"VOUCHRYX_PEER_AGENTS enrols")')" \
	"pnobudget:"

run_case "vouchryx-peer: a peer budget that is no positive figure is accepted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  \u007b [[ \"$b\" =~ ^[0-9]\u007b1,9\u007d(\\.[0-9]\u007b1,2\u007d)?$ ]] && [[ \"$b\" =~ [1-9] ]]; \u007d \\\n", "  true \\\n")')" \
	"pbudget1:"

run_case "vouchryx-peer: an operator map with no unit peer budget is accepted" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    vx_map_peer_budget_ok \"$map\" \\\n", "    true \\\n")')" \
	"pmapnopeer:"

run_case "vouchryx-peer: a budget of another unit counts as the peer's" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  [[ \"$obj\" =~ \\\"budget_usd_month\\\"", "  [[ \"$flat\" =~ \\\"budget_usd_month\\\"")')" \
	"pmapother:"

run_case "vouchryx-peer: the minted map gives unit peer no budget" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    [ -z \"${VX_PEER_BUDGET:-}\" ] || printf \u0027,\\n    {\"id\": \"peer\"", "    [ -z \"${VX_PEER_BUDGET:-}\" ] || printf \u0027,\\n    {\"id\": \"peers\"")')" \
	"unit peer no budget_usd_month"

run_case "vouchryx-peer: none prints a kept peer line nobody checked" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "      if vx_peer_issuer_ok \"$had\"; then", "      if true; then")')" \
	"pnoneodd:"

run_case "vouchryx-peer: vouchryx's own image never reads the staged files" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "vx_peer_parse_check \"$VX_PARSE_IMAGE\"\n", "")')" \
	"vx_peer_parse_check, vx_peer_commit and vx_peer_check"

run_case "vouchryx-peer: the staged files are put in place before vouchryx reads them" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "vx_peer_parse_check \"$VX_PARSE_IMAGE\"\nvx_peer_commit\n", "vx_peer_commit\nvx_peer_parse_check \"$VX_PARSE_IMAGE\"\n")')" \
	"before vouchryx's own parser read them"

run_case "vouchryx-peer: vouchryx's refusal of a staged file is read as a pass" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  vx_registry_says \"$want\" \"$out\" && return 0\n", "  return 0\n")')" \
	"ppupper:"

run_case "vouchryx-peer: vouchryx's refusal is printed with the digest in it" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  why=\"$(sed -E \u0027s/sha256:[0-9a-f]{64}/sha256:<digest>/g\u0027 <<<\"$out\" \\\n", "  why=\"$(cat <<<\"$out\" \\\n")')" \
	"ppdigest:"

run_case "vouchryx-peer: status prints no reason under the peer FAIL" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    [ -z \"$why\" ] || printf \u0027          %s\\n\u0027 \"$why\"\n", "")')" \
	"status printed no reason"

run_case "vouchryx-peer: the install never makes vouchryx read its files again" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  install_only check \"vouchryx reads its files again now\" \"vx_hup\"\n", "")')" \
	"read its files again before the registry check"

run_case "vouchryx-peer: status never asks whether vouchryx took its files" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  check \"vouchryx takes the agents file and the peer\u0027s key set it runs with\" \"vx_registry_ok\"\n", "")')" \
	"no check that vouchryx takes the agents file"

run_case "vouchryx-peer: a kept key set copy that is not the recorded one is taken" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "    || die \"a peer is kept in .env (VOUCHRYX_PEER_ISSUER) and the copy of a key set", "    || true \"a peer is kept in .env (VOUCHRYX_PEER_ISSUER) and the copy of a key set")')" \
	"pkeptswap:"

run_case "vouchryx-peer: the check takes a key set copy that is not the recorded one" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  { [ -n \"$dig\" ] && [ \"$(vx_sha256 \"$jf\")\" = \"$dig\" ]; } \\\n", "  true \\\n")')" \
	"chkjswap:"

run_case "vouchryx-peer: .env takes the peer before vouchryx read its files" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "vx_peer_apply() \u007b\n  local d=\"$STACK_DIR/delegation\" enrolled tmp\n  [ -n \"$VX_PEER\" ] || return 0\n", "vx_peer_apply() \u007b\n  local d=\"$STACK_DIR/delegation\" enrolled tmp\n  [ -n \"$VX_PEER\" ] || return 0\n  vx_env_set VOUCHRYX_PEER_ISSUER \"$VX_PEER\"\n")')" \
	"ppupper: .env took the peer"

run_case "vouchryx-peer: a peer with no vouchryx image skips vouchryx's own read" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  [ -n \"$img\" ] || die \"no vouchryx image", "  [ -n \"$img\" ] || return 0; die \"no vouchryx image")')" \
	"ppnoimg:"

run_case "vouchryx-peer: the peer check's comment is reworded (must pass)" pass \
	"$VXG" \
	"$(py 'edit("install.sh", "# The peer check (CLAUDE.md invariant 91), at start", "# The check of a peer (CLAUDE.md invariant 91), at start")')"

# ---- CLAUDE.md invariant 89: Jev's typed answers come with the hold --------------------------
run_case "typed-risk-signal: jev no longer turns the hold on" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "  if [ \"$want\" = jev ] && [ -z \"$TYPED_RISK\" ]; then\n", "  if false; then\n")')" \
	"TYPED_MODE=jev did not turn the risk signal on"

run_case "typed-risk-signal: jev overrides the operator's off" fail \
	'./scripts/typed-risk-signal.sh' \
	"$(py 'edit("install.sh", "  if [ \"$want\" = jev ] && [ -z \"$TYPED_RISK\" ]; then\n", "  if [ \"$want\" = jev ]; then\n")')" \
	"the operator's explicit off was overridden"

# ---- CLAUDE.md invariant 90: the OpenAI door toward Amazon Bedrock ---------------------------
BDG='./scripts/bedrock-door.sh'

run_case "bedrock-door: the door's trace stays in the OpenAI directory" fail \
	"$BDG" \
	"$(py 'door("TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway-${OPENAI_DOOR_PROVIDER:-openai}", "TOKENFUSE_DATA_DIR: /var/lib/stack/traces/gateway-openai")')" \
	"not traces/gateway-bedrock"

run_case "bedrock-door: the door mounts the OpenAI key whatever it forwards to" fail \
	"$BDG" \
	"$(py 'door("      - ./upstream/${OPENAI_DOOR_PROVIDER:-openai}:/run/upstream:ro", "      - ./upstream/openai:/run/upstream:ro")')" \
	"not ./upstream/bedrock read only"

run_case "bedrock-door: init-volumes makes no Bedrock trace directory" fail \
	"$BDG" \
	"$(py 'edit("compose.yaml", "        mkdir -p /vol/traces/gateway-bedrock\n", "")')" \
	"does not make /vol/traces/gateway-bedrock"

run_case "bedrock-door: verdryx-slo does not read the Bedrock trace" fail \
	"$BDG" \
	"$(py 'edit("compose.yaml", "for door in gateway gateway-openai gateway-bedrock; do\n            if [ -d", "for door in gateway gateway-openai; do\n            if [ -d")')" \
	"verdryx-slo does not read traces/gateway-bedrock"

run_case "bedrock-door: any region is taken" fail \
	"$BDG" \
	"$(py 'edit("install.sh", "re='"'"'^[a-z]{2}(-[a-z]+)+-[0-9]{1,2}$'"'"'", "re=."); edit("install.sh", "[ \"${#1}\" -le 32 ] && [[ \"$1\" =~ $re ]]", "[[ \"$1\" =~ $re ]]")')" \
	"was accepted"

run_case "bedrock-door: a refused region is printed" fail \
	"$BDG" \
	"$(py 'edit("install.sh", "\"BEDROCK_REGION must be an AWS region name", "\"BEDROCK_REGION ($BEDROCK_REGION_NOW) must be an AWS region name")')" \
	"printed what it was given"

run_case "bedrock-door: the Bedrock key goes to the OpenAI directory" fail \
	"$BDG" \
	"$(py 'edit("install.sh", "upstream_put \"$k\" \"$STACK_DIR/upstream/bedrock\" \"$UP_UID_OPENAI\"", "upstream_put \"$k\" \"$STACK_DIR/upstream/openai\" \"$UP_UID_OPENAI\"")')" \
	"the Bedrock key is not in upstream/bedrock/key"

run_case "bedrock-door: off keeps Bedrock's route as the door's upstream" fail \
	"$BDG" \
	"$(py 'edit("install.sh", "  if bedrock_host \"$(door_env_get OPENAI_DOOR_UPSTREAM)\"; then\n    door_env_forget OPENAI_DOOR_UPSTREAM\n  fi\n", "")')" \
	"kept Bedrock's route"

run_case "bedrock-door: an OpenAI upstream beside BEDROCK_DOOR=1 is taken" fail \
	"$BDG" \
	"$(py 'edit("install.sh", "  [ -z \"${OPENAI_DOOR_UPSTREAM:-}\" ] \\\n    || die \"BEDROCK_DOOR=1 names", "  true \\\n    || die \"BEDROCK_DOOR=1 names")')" \
	"BEDROCK_DOOR=1 with OPENAI_DOOR_UPSTREAM was accepted"

run_case "bedrock-door: a saved provider is not checked" fail \
	"$BDG" \
	"$(py 'edit("install.sh", "    \"\"|openai|bedrock) ;;\n", "    *) ;;\n")')" \
	"was accepted, and compose would mount"

run_case "bedrock-door: an OpenAI door reads the Bedrock key" fail \
	"$BDG" \
	"$(py 'edit("install.sh", "  if [ -f \"$STACK_DIR/upstream/${DOOR_PROVIDER:-openai}/key\" ]; then\n", "  if [ -f \"$STACK_DIR/upstream/${DOOR_PROVIDER:-openai}/key\" ] || [ -f \"$STACK_DIR/upstream/bedrock/key\" ]; then\n")')" \
	"is told to read a key file"

run_case "bedrock-door: the Bedrock mode is resolved after the door" fail \
	"$BDG" \
	"$(py 'edit("install.sh", "bedrock_resolve\ndoor_resolve\n", "door_resolve\nbedrock_resolve\n")')" \
	"runs after door_resolve"

run_case "bedrock-door: the block's comment is reworded (must pass)" pass \
	"$BDG" \
	"$(py 'edit("install.sh", "# Once .env exists, after door_apply and before upstream_apply.", "# When .env exists: after door_apply, before upstream_apply.")')"

run_case "costcrew-reads-spend: focus-export does not read the Bedrock door" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "for door in gateway gateway-openai gateway-bedrock; do", "for door in gateway gateway-openai; do")')" \
	"does not name the gateway-bedrock door"

run_case "costcrew-reads-spend: the console reads the OpenAI folder as Bedrock's" fail \
	"$CRS" \
	"$(py 'edit("compose.yaml", "      COSTCREW_FOCUS_DIR_BEDROCK: /var/lib/stack/focus/gateway-bedrock\n", "      COSTCREW_FOCUS_DIR_BEDROCK: /var/lib/stack/focus/gateway-openai\n")')" \
	"COSTCREW_FOCUS_DIR_BEDROCK is"

run_case "broker-callers: with agent tokens off the broker's keys are left out of the map" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "  for bid in $(broker_static_ids); do\n    bbind=\"$(broker_caller_binding \"$bid\")\"\n    if [ -z \"$bbind\" ] && broker_caller_covered", "  for bid in $([ \"${AGENT_TOKENS_ON:-0}\" = 1 ] && broker_static_ids); do\n    bbind=\"$(broker_caller_binding \"$bid\")\"\n    if [ -z \"$bbind\" ] && broker_caller_covered")')" \
	"B2 (agent tokens off)"

run_case "broker-callers: mcp_status names no agent" fail \
	"$BCK" \
	"$(py 'edit("install.sh", "\"x-fuse-agent-id: agent://local.invalid/install-check\"$", "\"x-fuse-trace: none\"$")')" \
	"tools/list names no agent (x-fuse-agent-id)"

# ---- invariant 107: the risk level of an agent ----
RL='./scripts/risk-levels-are-written.sh'
run_case "risk-levels: the levels stay in idryx" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "      IDRYX_RISK_EVENTS: /var/lib/stack/events/idryx-risk.ndjson\n", "")')" \
	"no level leaves idryx"

run_case "risk-levels: idryx serve and the sweep name agents under two domains" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "      IDRYX_TRUST_DOMAIN: ${IDRYX_TRUST_DOMAIN:-${RECORD_TRUST_DOMAIN:-local}}\n      # The planes", "      IDRYX_TRUST_DOMAIN: local\n      # The planes")')" \
	"one agent would have two names on the bus"

run_case "risk-levels: a plane nobody feeds is counted" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "      IDRYX_RISK_PLANES: spend_firewall\n", "      IDRYX_RISK_PLANES: spend_firewall,skills\n")')" \
	"a plane nobody feeds makes every agent unknown"

run_case "risk-levels: the planes are left to idryx" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "      IDRYX_RISK_PLANES: spend_firewall\n", "")')" \
	"IDRYX_RISK_PLANES counts all six"

run_case "risk-levels: the gateway's own journal is declared quiet" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "      IDRYX_RISK_QUIET: tokenfuse-openai.ndjson\n", "      IDRYX_RISK_QUIET: tokenfuse-openai.ndjson,tokenfuse.ndjson\n")')" \
	"not the OpenAI door's journal alone"

run_case "risk-levels: idryx serve stops re-reading" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "      - serve\n      - --addr\n      - 0.0.0.0:8081\n", "      - serve\n      - --refresh\n      - \"0\"\n      - --addr\n      - 0.0.0.0:8081\n")')" \
	"idryx refuses to start with it"

run_case "risk-levels: idryx serve is given the sweep's journal" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "      IDRYX_RISK_PLANES: spend_firewall\n", "      IDRYX_RISK_PLANES: spend_firewall\n      IDRYX_EVENTS: /var/lib/stack/events/idryx.ndjson\n")')" \
	"the findings are idryx-detect's to write"

run_case "risk-levels: the heraldyx pin goes back before the words for a level" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "ghcr.io/taipanbox/heraldyx:v0.11.0@", "ghcr.io/taipanbox/heraldyx:v0.10.1@")')" \
	"heraldyx 0.11.0 is the first"

run_case "risk-levels: an approval's address has a path" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_APPROVAL_URL_BASE: https://${CONSOLE_DOMAIN:?set by install.sh}\n", "      TOKENFUSE_APPROVAL_URL_BASE: https://${CONSOLE_DOMAIN:?set by install.sh}/approvals\n")')" \
	"not an https origin with no path"

run_case "risk-levels: an approval's address is the alerts' link" fail \
	"$RL" \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_APPROVAL_URL_BASE: https://${CONSOLE_DOMAIN:?set by install.sh}\n", "      TOKENFUSE_APPROVAL_URL_BASE: ${ALERT_CONSOLE_URL:-}\n")')" \
	"and the console signs approvals at"

run_case "risk-levels: the walk does not compare the bus with idryx" fail \
	"$RL" \
	"$(py 'edit(".github/risk-levels.py", "        if said[agent] != level:\n", "        if False:\n")')" \
	"D. other-level: the walk ends OK"

run_case "risk-levels: the walk does not see a repeated level" fail \
	"$RL" \
	"$(py 'edit(".github/risk-levels.py", "        if last.get(e[\"agent_id\"]) == now and", "        if False and")')" \
	"D. repeats: the walk ends OK"

run_case "risk-levels: the install workflow stops looking" fail \
	"$RL" \
	"$(py 'edit(".github/workflows/install.yml", "          sudo python3 \"$GITHUB_WORKSPACE/.github/risk-levels.py\" /opt/agent-stack --restart\n", "          true\n")')" \
	"the install workflow does not look at the levels"

run_case "risk-levels: the operator is not told about skills" fail \
	"$RL" \
	"$(py 'edit_all("docs/what-does-not-run.md", "`skills`", "skills")')" \
	"does not tell the operator about \`skills\`"

run_case "risk-levels: the record plane goes back before the type" fail \
	"$RL" \
	"$(py 'import re
s = open("compose.yaml").read()
n = re.sub(r"trailryx-node:v[0-9.]+@", "trailryx-node:v1.9.0@", s)
assert n != s or "trailryx-node:v1.9.0@" in s
open("compose.yaml", "w").write(n)')" \
	"trailryx-node 1.10.0 is the first"

run_case "risk-levels: the record seal names its files one by one" fail \
	"$RL" \
	"$(py 'edit_all("compose.yaml", "for f in \"$$events\"/*.ndjson; do", "for f in \"$$events\"/tokenfuse.ndjson; do")')" \
	"the record seal does not take every journal on the bus"

run_case "risk-levels: a reworded comment beside the planes (must pass)" pass \
	"$RL" \
	"$(py 'edit("compose.yaml", "# The planes of evidence this box feeds, which is", "# The planes of evidence that this box feeds, which is")')"

# ---- CLAUDE.md invariant 93: a rate on every key, a budget on every unit ----------------------------
KUB='./scripts/keys-and-units-are-bounded.sh'

run_case "keys-and-units: the gateway loses its per-key rate" fail \
	"$KUB" \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_KEY_RPS: ${KEY_RPS:-2}\n", "")')" \
	"sets no TOKENFUSE_KEY_RPS"

run_case "keys-and-units: the OpenAI door's calls in flight are unbounded" fail \
	"$KUB" \
	"$(py 'door("      TOKENFUSE_KEY_CONCURRENCY: ${KEY_CONCURRENCY:-8}\n", "")')" \
	"sets no TOKENFUSE_KEY_CONCURRENCY"

run_case "keys-and-units: the default rate becomes 200 a second" fail \
	"$KUB" \
	"$(py 'edit_all("compose.yaml", "${KEY_RPS:-2}", "${KEY_RPS:-200}")')" \
	"not \${KEY_RPS:-2}"

run_case "keys-and-units: a rate of 0 is taken" fail \
	"$KUB" \
	"$(py 'edit("install.sh", " && [[ \"$2\" =~ [1-9] ]] && awk -v v=\"$2\" \u0027BEGIN", " && awk -v v=\"$2\" \u0027BEGIN"); edit("install.sh", "exit !(v > 0 && v <= 1000000)", "exit !(v >= 0 && v <= 1000000)")')" \
	"KEY_RPS=0 was taken"

run_case "keys-and-units: a refused rate is printed" fail \
	"$KUB" \
	"$(py 'edit("install.sh", "Its value is not printed. Nothing was installed.\"\n      KEY_LIMITS_SET=", "It was: $v. Nothing was installed.\"\n      KEY_LIMITS_SET=")')" \
	"printed the value it was given"

run_case "keys-and-units: UNIT_BUDGETS may name unit peer" fail \
	"$KUB" \
	"$(py 'edit("install.sh", "    [ \"$u\" != peer ] ||", "    true ||")')" \
	"without pointing at VOUCHRYX_PEER_BUDGET_USD"

run_case "keys-and-units: a unit budget of 0 is taken" fail \
	"$KUB" \
	"$(py 'edit("install.sh", " && [[ \"$v\" =~ [1-9] ]]; }", "; }")')" \
	"UNIT_BUDGETS=agents=0 was taken"

run_case "keys-and-units: mint_resolve does not check UNIT_BUDGETS" fail \
	"$KUB" \
	"$(py 'edit("install.sh", "  mint_budgets_resolve\n", "")')" \
	"never calls mint_budgets_resolve"

run_case "keys-and-units: the .env copy is made outside a private directory" fail \
	"$KUB" \
	"$(py 'edit("install.sh", "  tmp=\"$(mktemp \"$env.keys.XXXXXX\")\" ||", "  tmp=\"$env.new\" ||")')" \
	"by itself, or env_keep makes its copy without mktemp"

run_case "keys-and-units: a limit given is not kept for the next run" fail \
	"$KUB" \
	"$(py 'edit("install.sh", "  [ -n \"$KEY_LIMITS_SET\" ] || return 0\n", "  return 0\n")')" \
	"did not keep"

run_case "keys-and-units: the agents' unit is minted with no budget" fail \
	"$KUB" \
	"$(py 'edit("install.sh", "\"$(unit_budget_of console)\" \"$(unit_budget_of agents)\"", "\"$(unit_budget_of console)\" \"0\"")')" \
	"unit agents carries no monthly budget above 0"

run_case "keys-and-units: UNIT_BUDGETS is ignored by the mint" fail \
	"$KUB" \
	"$(py 'edit("install.sh", "  list=\"${UNIT_BUDGETS:-}\"\n", "  list=\"\"\n")')" \
	"carries 100, not 7.25"

run_case "keys-and-units: the README forgets who chooses the run id" fail \
	"$KUB" \
	"$(py 'edit("docs/what-comes-up.md", "The run id stays the caller", "The run id is the caller")')" \
	"run id stays the caller"

# ---- CLAUDE.md invariant 92: a key speaks for one agent ------------------------------------------
AKG='./scripts/a-key-speaks-for-one-agent.sh'

run_case "a-key-speaks: the agents' key speaks for every agent under agents/ again" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "mint_key_entry agents agents \"agent://$MINT_DOMAIN/agents/operator\"", "mint_key_entry agents agents \"agent://$MINT_DOMAIN/agents/*\"")')" \
	"keys[] agents names"

run_case "a-key-speaks: an entry for many agents loses shared" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "  if [ \"$#\" -gt 1 ]; then\n    shared=\u0027, \"shared\": true\u0027\n", "  if false; then\n    shared=\u0027, \"shared\": true\u0027\n")')" \
	"does not say \"shared\": true"

run_case "a-key-speaks: every entry says shared, the one-agent keys too" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "  if [ \"$#\" -gt 1 ]; then\n    shared=\u0027, \"shared\": true\u0027\n", "  if true; then\n    shared=\u0027, \"shared\": true\u0027\n")')" \
	"says shared for one agent"

run_case "a-key-speaks: the broker's key names a peer site's agent" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "mint_key_entry broker broker \"agent://$MINT_DOMAIN/agents/operator\")", "mint_key_entry broker broker \"agent://$MINT_DOMAIN/agents/operator\" \"agent://peer.$MINT_DOMAIN/forge-bot\")")')" \
	"unit_contradicts_map"

run_case "a-key-speaks: the drills' key speaks for any agent under mockryx.local" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "MINT_DRILL_AGENTS=\"agent://mockryx.local/allow-list-rehearsal ", "MINT_DRILL_AGENTS=\"agent://mockryx.local/* agent://mockryx.local/allow-list-rehearsal ")')" \
	"is a pattern"

run_case "a-key-speaks: the drills' key may speak as an agent of this box" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "MINT_DRILL_AGENTS=\"agent://mockryx.local/allow-list-rehearsal ", "MINT_DRILL_AGENTS=\"agent://local/agents/operator agent://mockryx.local/allow-list-rehearsal ")')" \
	"outside the drills' own domains"

run_case "a-key-speaks: an upgrade keeps the agents' key every agent held" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "    identity_env_set GATEWAY_AGENT_KEY \"\"\n    MINT_REMINT=1\n", "    MINT_REMINT=1\n")')" \
	"kept the agents' key"

run_case "a-key-speaks: the box is never marked as minted per agent" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "  [ \"$(identity_env_get GATEWAY_KEYS_PER_AGENT)\" = 1 ] || identity_env_set GATEWAY_KEYS_PER_AGENT 1\n", "")')" \
	"did not write GATEWAY_KEYS_PER_AGENT=1"

run_case "a-key-speaks: a named agent's key file is readable by others" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "    chmod 0600 \"$dir/$n\" || die", "    chmod 0644 \"$dir/$n\" || die")')" \
	"not 600"

run_case "a-key-speaks: a dropped agent's key file stays" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "    rm -f -- \"$e\" || die", "    true || die")')" \
	"stayed after AGENT_NAMES dropped it"

run_case "a-key-speaks: a refused AGENT_NAMES is printed" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "a-z, 0-9 and -, starting with a letter or a digit, at most 63 characters, comma separated). Its value is not printed.", "a-z, 0-9 and -, starting with a letter or a digit, at most 63 characters, comma separated): $raw.")')" \
	"was echoed"

run_case "a-key-speaks: a named agent's key joins the static list unasked" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "    agents|drills|agent-*) case", "    agents|drills) case")')" \
	"static_keep_ok"

run_case "a-key-speaks: the refusal of a key for many agents loses its hint" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "        *\"(invariant 159)\"*) why159=", "        *\"(invariant 159 is not this)\"*) why159=")')" \
	"give each agent its own key"

run_case "a-key-speaks: the MCP broker is not handed the gateway's map" fail \
	"$AKG" \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_IDENTITY_MAP: ${GATEWAY_IDENTITY_MAP:-}\n", "")')" \
	"not handed the gateway's identity map"

run_case "a-key-speaks: the MCP broker does not mount the map" fail \
	"$AKG" \
	"$(py 'edit("compose.yaml", "      - ./identity:/etc/tokenfuse/identity:ro\n", "")')" \
	"does not mount ./identity read only"

run_case "a-key-speaks: a new map leaves the MCP broker on the old one" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "    docker restart \"$BROKER_CID\" >/dev/null || die", "    true \"$BROKER_CID\" >/dev/null || die")')" \
	"does not restart the MCP broker"

run_case "a-key-speaks: the forward check names a shared key too" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "    if not one and k.get(\"shared\") is not True:", "    if not one:")')" \
	"not exactly the key ops"

run_case "a-key-speaks: an operator's map the next gateway refuses goes unmentioned" fail \
	"$AKG" \
	"$(py 'edit_all("install.sh", "\nidentity_many_warn \"$MAP_CHECK_IMAGE\"", "\n: identity_many_warn \"$MAP_CHECK_IMAGE\"")')" \
	"never calls identity_many_warn"

run_case "a-key-speaks: the installer tells an operator to bind a key to every agent" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "bound in your identity map to agent://$td/agents/operator, the agent whose", "bound in your identity map to agent://$td/agents/*, the agents whose")')" \
	"tells an operator to bind"

run_case "a-key-speaks: none is taken inside a list of names" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "      [ \"$n\" != none ] \\\n        || die", "      true \\\n        || die")')" \
	"none-in-list"

run_case "a-key-speaks: a line break in AGENT_NAMES is taken" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "    *$\u0027\\n\u0027*|*$\u0027\\r\u0027*) die \"$from holds a line break", "    NONE_NEVER) die \"$from holds a line break")')" \
	"newline"

run_case "a-key-speaks: more than 64 agents are taken" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "[ \"$count\" -le 64 ] || die \"$from names", "[ \"$count\" -le 64000 ] || die \"$from names")')" \
	"sixty-five"

run_case "a-key-speaks: two named agents may hold one secret" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "      *\" $s \"*) die \"two of the client keys in .env", "      *\" $s zz \"*) die \"two of the client keys in .env")')" \
	"one secret held by two named agents"

run_case "a-key-speaks: agent-keys as a link is followed" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "  [ ! -L \"$dir\" ] || die", "  true || die")')" \
	"agent-keys as a link was followed"

run_case "a-key-speaks: a directory where a key file goes is taken" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "    [ ! -d \"$dir/$n\" ] || die", "    true || die")')" \
	"as a directory was taken"

run_case "a-key-speaks: the trust domain may be ungranted.invalid" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "[ \"$td\" != ungranted.invalid ] \\\n    || die", "true \\\n    || die"); edit("install.sh", "[ \"$td\" != mockryx.local ] && [ \"$td\" != ungranted.invalid ]", "[ \"$td\" != mockryx.local ]")')" \
	"ungranted.invalid was taken"

run_case "a-key-speaks: the closing report does not say a key is not admitted" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "[ \"${AGENT_TOKENS_ON:-0}\" = 1 ] || return 0\n  if static_keep_ok", "return 0\n  if static_keep_ok")')" \
	"not admitted"

run_case "a-key-speaks: status checks no named agent key file" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "readable by its owner alone\" \"agent_named_keys_ok\"", "readable by its owner alone\" \"true\"")')" \
	"agent_named_keys_ok"

run_case "a-key-speaks: agent_named_keys_ok passes any file" fail \
	"$AKG" \
	"$(py 'edit("install.sh", "    [ -n \"$s\" ] && [ -f \"$f\" ] && [ ! -L \"$f\" ] && [ \"$(stat -c %a \"$f\")\" = 600 ] && [ \"$(cat \"$f\")\" = \"$s\" ] || return 1", "    true")')" \
	"agent_named_keys_ok on"

run_case "a-key-speaks: the README's drills-broker entry is a pattern again" fail \
	"$AKG" \
	"$(py 'edit("docs/what-comes-up.md", "\"agent://ungranted.invalid/rehearsal/no-grant\"]}", "\"agent://mockryx.local/*\"]}")')" \
	"does not name agent://ungranted.invalid"

run_case "a-key-speaks: the comment above the drills' ids is reworded (must pass)" pass \
	"$AKG" \
	"$(py 'edit("install.sh", "#   agents  the operator\u0027s own agent, bound to exactly", "#   agents  the operator\u0027s own agent, bound only to")')"

# ---- CLAUDE.md invariant 91, amended: status asks vouchryx, not its log --------------------------

run_case "vouchryx-peer: the registry check reads vouchryx's log again" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  cid=\"$($DC ps -q vouchryx 2>/dev/null)\"\n", "  $DC logs vouchryx >/dev/null 2>&1\n  cid=\"$($DC ps -q vouchryx 2>/dev/null)\"\n")')" \
	"reads a log"

run_case "vouchryx-peer: the registry check counts no agents" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  vx_registry_says \"$want\" \"$out\"\n}", "  grep -qF \"client_credentials grant is open: \" <<<\"$out\"\n}")')" \
	"rrcount"

run_case "vouchryx-peer: the registry check believes any agents file the container runs with" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  grep -qxF \"VOUCHRYX_AGENTS_FILE=$af\" <<<\"$env\" || return 1\n", "")')" \
	"rrenvaf"

run_case "vouchryx-peer: the registry check reads the files with another image" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  out=\"$(vx_registry_read \"$img\" ", "  out=\"$(vx_registry_read \"ghcr.io/taipanbox/vouchryx:latest\" ")')" \
	"image other than the one"

run_case "vouchryx-peer: vouchryx's own read is given a network" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  out=\"$($to docker run --rm --network none --read-only", "  out=\"$($to docker run --rm --read-only")')" \
	"without '--network none'"

run_case "vouchryx-peer: vouchryx's own read listens where it could stay up" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "      -e VOUCHRYX_ADDR=127.0.0.1:65536 \\\n", "      -e VOUCHRYX_ADDR=127.0.0.1:0 \\\n")')" \
	"VOUCHRYX_ADDR=127.0.0.1:65536"

run_case "vouchryx-peer: an agents file of no agents reads as a failed reload" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  if [ \"$1\" = 0 ]; then\n    grep -qF", "  if false; then\n    grep -qF")')" \
	"rrzero"

run_case "vouchryx-peer: the registry read has no time bound" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  out=\"$($to docker run --rm --network none --read-only", "  out=\"$(docker run --rm --network none --read-only")')" \
	"no time bound"

run_case "vouchryx-peer: the parse check counts agents itself again" fail \
	"$VXG" \
	"$(py 'edit("install.sh", "  vx_registry_says \"$want\" \"$out\" && return 0", "  grep -qF \"client_credentials grant is open: $want agent(s) enrolled, 1 workload issuer(s)\" <<<\"$out\" && return 0")')" \
	"vx_peer_parse_check does not read"

# invariant 94: a peer's signed revocation list reaches vouchryx through a keyless carrier.
PRC='./scripts/peer-revocations-are-carried.sh'

run_case "peer-revocations: the subcommand block is gone (measured nothing)" fail \
	"$PRC" \
	"$(py 'edit("install.sh", "vx_peer_sync_resolve() {", "vx_peer_sync_resolver() {")')" \
	"no vx_peer_sync_resolve"

run_case "peer-revocations: the carrier joins the core network" fail \
	"$PRC" \
	"$(py 'edit("compose.yaml", "    networks:\n      - edge\n    command:\n      - peer-sync\n", "    networks:\n      - edge\n      - core\n    command:\n      - peer-sync\n")')" \
	"not edge alone"

run_case "peer-revocations: vouchryx joins edge" fail \
	"$PRC" \
	"$(py 'edit("compose.yaml", "    # Not on guests: a declared container of another project gets its tokens\n    # through guest-door, and never needs core for it (invariant 77).\n    networks:\n      - core\n", "    networks:\n      - core\n      - edge\n")')" \
	"keep no route out"

run_case "peer-revocations: the carrier is given an environment" fail \
	"$PRC" \
	"$(py 'edit("compose.yaml", "    user: \"20003:10001\"\n", "    user: \"20003:10001\"\n    environment:\n      SOME_KEY: x\n")')" \
	"holds no key"

run_case "peer-revocations: vouchryx mounts the list read-write" fail \
	"$PRC" \
	"$(py 'edit("compose.yaml", "      - peerrev:/var/lib/vouchryx-peer:ro\n", "      - peerrev:/var/lib/vouchryx-peer\n")')" \
	"read only"

run_case "peer-revocations: vouchryx loses its audit journal" fail \
	"$PRC" \
	"$(py 'edit("compose.yaml", "      VOUCHRYX_AUDIT_PATH: /var/lib/vouchryx/audit.ndjson\n", "")')" \
	"no VOUCHRYX_AUDIT_PATH"

run_case "peer-revocations: the audit journal moves onto the bus" fail \
	"$PRC" \
	"$(py 'edit("compose.yaml", "VOUCHRYX_AUDIT_PATH: /var/lib/vouchryx/audit.ndjson", "VOUCHRYX_AUDIT_PATH: /var/lib/stack/events/audit.ndjson")')" \
	"not on vouchryx's private volume"

run_case "peer-revocations: the carrier writes a file vouchryx does not read" fail \
	"$PRC" \
	"$(py 'edit("compose.yaml", "      - --to=/var/lib/vouchryx-peer/revocations.jws\n", "      - --to=/var/lib/vouchryx-peer/other.jws\n")')" \
	"not the file the carrier writes"

run_case "peer-revocations: the address rule takes a query string" fail \
	"$PRC" \
	"$(py 'edit_all("install.sh", "/v1/revocations\\.jws$ ]]", "/v1/revocations\\.jws ]]")')" \
	"was accepted"

run_case "peer-revocations: a peer with no address is written with no line" fail \
	"$PRC" \
	"$(py 'edit("install.sh", "vx_env_set VOUCHRYX_PEER_REVOCATIONS \"$VX_PEER|unread\"", "vx_env_forget VOUCHRYX_PEER_REVOCATIONS")')" \
	"'<peer>|unread'"

run_case "peer-revocations: the carrier leaves the installer-managed profiles" fail \
	"$PRC" \
	"$(py 'edit("install.sh", " slo-signal peer-sync routines\"", " slo-signal routines\"")')" \
	"not in PROFILES_INSTALLED"

run_case "peer-revocations: a comment above the address rule is reworded (must pass)" pass \
	"$PRC" \
	"$(py 'edit("install.sh", "# The address of the peer'"'"'s signed revocation list (CLAUDE.md invariant 94), given now", "# The peer'"'"'s signed revocation list address (CLAUDE.md invariant 94), given now")')"

# ---- the teeth run is split into CI shards (CLAUDE.md invariant 97) ----
TSC=./scripts/teeth-shards-cover-every-case.sh
run_case "teeth-shards-cover-every-case: the shard filter uses one shard too many" fail \
	"$TSC" \
	"$(py 'edit("scripts/gates-have-teeth.sh", "% shard_n )) -ne", "% (shard_n + 1) )) -ne")')" \
	"do not cover the whole list"

# invariant 99: a key custody holds is changed with one command that also moves this box's pins, asks every
# verifier and ends under the witness's signed head, and a run that stops anywhere is finished by `keys resume`.
run_case "keys-verb: there is no keys command" fail \
	'KEYS_ONLY="static" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "# keys: begin\n", "# keyz: begin\n")')" \
	"there is no \`keys\` command"

run_case "keys-verb: the pin is the first key of the set, which is a retired one" fail \
	'KEYS_ONLY="rotate trailryx-root" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_pins_of", "printf \x27TRAILRYX_KEYRYX_KID=%s\\n\x27 \"$KEYS_NOW\"", "printf \x27TRAILRYX_KEYRYX_KID=%s\\n\x27 \"$(sed -n \x27s/^trailryx-root|\\([^|]*\\)|.*/\\1/p\x27 <<<\"$KEYS_TABLE\" | sed -n 1p)\"")')" \
	"the record seal's roots were not signed"

run_case "keys-verb: the pin moves before the new key signs" fail \
	'KEYS_ONLY="never signs" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_finish", "keys_wait_active \"$id\"", "keys_table; KEYS_NOW=\"$(keys_in trailryx-root next 2)\"")')" \
	"the pin moved to a key that does not sign"

run_case "keys-verb: a change ends without the witness" fail \
	'KEYS_ONLY="witness is down" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_covered", "[ \"$KEYS_EVENT\" = covered ]", "[ \"$KEYS_EVENT\" != unannounced ]")')" \
	"the witness is down: ended 0"

run_case "keys-verb: a revocation ends without the witness" fail \
	'KEYS_ONLY="witness is down" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_verify", "keys_witnessed \"$id\" key_revoked", "true \"$id\" key_revoked")')" \
	"the witness is down in a revocation: ended 0"

run_case "keys-verb: a set that still holds the revoked key counts as clean" fail \
	'KEYS_ONLY="revoke a key of vouchryx" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_gone", "local set cid\n", "local set cid\n  return 0\n")')" \
	"vouchryx still serves the revoked key: ended 0"

run_case "keys-verb: what wardryx read is not looked at" fail \
	'KEYS_ONLY="what a plane says" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_wardryx_reads", "local left again=1 log\n", "return 0\n")')" \
	"wardryx does not read its keys, rotate: ended 0"

run_case "keys-verb: a set without the key that signs counts as published" fail \
	'KEYS_ONLY="what a plane says" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_sets", "local set kid\n", "return 0\n")')" \
	"custody does not publish the key that signs: ended 0"

run_case "keys-verb: a seal that signs nothing counts as signed" fail \
	'KEYS_ONLY="what a plane says" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_seal_pass", "if grep -q \x27keyryx did not sign\x27 <<<\"$log\"; then", "if false; then")')" \
	"the seal does not sign: ended 0"

run_case "keys-verb: a read that failed is taken for a read" fail \
	'KEYS_ONLY="policy.yaml is broken" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_wardryx_rereads", "! grep -q \"$(keys_wardryx_stale \"$1\")\" <<<\"$log\"", "true")')" \
	"broken policy and no read, revoke wardryx-approval: ended 0"

run_case "keys-verb: the witness is pinned to the pair that signs" fail \
	'KEYS_ONLY="rotate keyryx.delegation-root" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_pins_of", "\"$(keys_served \"$1\")\"", "\"$KEYS_NOW\"")')" \
	"rotate keyryx.delegation-root: KEYRYX_WITNESS_DELEGATION_ROOT_PIN in .env is"

run_case "keys-verb: an ML-DSA half is refused again" fail \
	'KEYS_ONLY="ML-DSA half" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "  case \"$name\" in keyryx.delegation-root.*) name=", "  case \"$kid\" in mldsa65:*) die \"not taken. Nothing was changed.\" ;; esac\n  case \"$name\" in keyryx.delegation-root.*) name=")')" \
	"revoke the ML-DSA half: ended"

run_case "keys-verb: keyryx is pinned back to v0.2.3" fail \
	'KEYS_ONLY="static" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'import re
s = open("compose.yaml").read()
s, n = re.subn(r"keyryx:v[0-9]+\.[0-9]+\.[0-9]+@", "keyryx:v0.2.3@", s)
assert n == 2
open("compose.yaml", "w").write(s)')" \
	"below v0.2.4"

run_case "keys-verb: an older custody's refusal names no way out" fail \
	'KEYS_ONLY="older custody" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "        [[ \"$kid\" != mldsa65:* ]] || die ", "        true || die ")')" \
	"the refusal does not say"

run_case "keys-verb: one 409 over a half that has not moved ends it" fail \
	'KEYS_ONLY="one half moved" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_ask_rotate", "twice=0 left=5", "twice=1 left=5"); within("install.sh", "keys_ask_rotate", "    twice=0\n", "")')" \
	"an announcement and then a half: one half still signs with its old key"

run_case "keys-verb: a key that signs is asked for again" fail \
	'KEYS_ONLY="never announces" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_ask_rotate", "[ \"$KEYS_WAIT\" = 0 ]", "false")')" \
	"a day later: custody made 2 new keys"

run_case "keys-verb: an announcement that never comes blocks the next rotation" fail \
	'KEYS_ONLY="never announces" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_witnessed", "[ \"${KEYS_I_ASKED[id]}\" = 0 ]", "false")')" \
	"never announced: the next rotation ended 1"

run_case "keys-verb: a revocation custody has begun is not asked for again" fail \
	'KEYS_ONLY="announce at first" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_ask_revoke", "  while ! keys_admin", "  if [ \"$(keys_of \"$kid\" 3)\" = revoked ]; then return 0; fi\n  while ! keys_admin"); within("install.sh", "keys_ask_revoke", "    left=$((left - 1))", "    return 0")')" \
	"revoked and announced late (trailryx-root): ended 1"

run_case "keys-verb: a piped install locks out its own child" fail \
	'KEYS_ONLY="piped install" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "\ntree_bootstrap \"$@\"\n", "\nkeys_lock_install\ntree_bootstrap \"$@\"\n")')" \
	"its child waits for a lock its parent holds"

run_case "keys-verb: the lock goes through a link" fail \
	'KEYS_ONLY="a second run" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_lock", "if [ -L \"$file\" ] || [ ! -f", "if [ ! -f")')" \
	"a link in the lock"

run_case "keys-verb: a copied tree brings the files of another box" fail \
	'KEYS_ONLY="copies its tree" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "tree_copy", "  for f in $STACK_TREE_FILES; do\n", "  cp -a \"$1/.\" \"$2/\"; return\n  for f in $STACK_TREE_FILES; do\n")')" \
	"an install put the tree's .keys-history.kept on the box"

run_case "keys-verb: a file an operator left in the checkout is dropped in silence" fail \
	'KEYS_ONLY="leaves behind" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "tree_left_behind", "    note \"$f in", "    true \"$f in")')" \
	"left behind, only in the tree: .env is named 0 time(s), want 1"

run_case "keys-verb: a file of the tree is not copied" fail \
	'KEYS_ONLY="copies its tree" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "install.sh scripts seccomp\"", "install.sh scripts\"")')" \
	"an install does not copy"

run_case "keys-verb: a planted key is there before the change" fail \
	'KEYS_ONLY="nobody here made" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_approve", "keys_unexplained \"$pin\" ${changes", "true \"$pin\" ${changes")')" \
	"a planted key (retired): it was taken over, or not named"

run_case "keys-verb: a planted key comes during the change" fail \
	'KEYS_ONLY="planted during" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_finish", "keys_set_holds \"$id\"", "true")')" \
	"planted during a rotate (first pin True): it was taken over"

run_case "keys-verb: resume approves what custody serves by then" fail \
	'KEYS_ONLY="planted during" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_set_holds", "\"${KEYS_I_SET[$1]}\"", "\"$(keys_served keyryx.delegation-root)\"")')" \
	"planted while the change was open: resume took it over"

run_case "keys-verb: a second change makes a first pin beside an open one" fail \
	'KEYS_ONLY="planted during" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_approve", "    pin=\"${KEYS_I_SET[open]}\"\n", "")')" \
	"a revocation of another key took it over"

run_case "keys-verb: an open revocation explains a key that is still served" fail \
	'KEYS_ONLY="the first never reached" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_set_holds", "  keys_leaving\n", "  keys_leaving; return 0\n"); within("install.sh", "keys_approve", "  keys_leaving\n", "  KEYS_LEAVING=\"\"\n"); within("install.sh", "keys_approve", "then keys_leaving \"$3\"; fi", "then KEYS_LEAVING=\"\"; fi"); within("install.sh", "keys_unexplained", "case \" $KEYS_LEAVING \" in", "for id in \"$@\"; do if keys_revokes \"$id\" \"$kid\"; then continue 2; fi; done; case \" $KEYS_LEAVING \" in")')" \
	"two revocations (pinned True, planted True): the pin moved while a key waits to be taken away"

run_case "keys-verb: a key that waits to go is approved with the rest" fail \
	'KEYS_ONLY="the first never reached" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_approve", "case \" $KEYS_LEAVING \" in *\" $kid \"*) continue ;; esac", "true")')" \
	"is in the approved set of the next change"

run_case "keys-verb: resume finishes one revocation before it asks for the other" fail \
	'KEYS_ONLY="the second never reached" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_resume", "    keys_ask_revoke \"$id\"\n", "")')" \
	"resume of the first waits for the second for ever"

run_case "keys-verb: the first pin is not called one" fail \
	'KEYS_ONLY="nobody here made" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_approve", "for the first time, on trust", "now")')" \
	"the set is not shown, or not called the first"

run_case "keys-verb: a Docker that does not answer means it does not run" fail \
	'KEYS_ONLY="Docker does not say" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_container", "2>/dev/null)\" || return 1", "2>/dev/null)\" || true")')" \
	"Docker does not say whether wardryx runs, revoke of wardryx-approval"

run_case "keys-verb: a check of policy.yaml that did not run is a pass" fail \
	'KEYS_ONLY="Docker does not say" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_wardryx", "0) break ;;", "0|2) break ;;")')" \
	"Docker does not check policy.yaml: ended"

run_case "keys-verb: an empty answer holds no revoked key" fail \
	'KEYS_ONLY="Docker does not say" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_gone", "    grep -qF \x27\"keys\"\x27 <<<\"$set\" || return 1\n", "")')" \
	"vouchryx answers with nothing: ended 0"

run_case "keys-verb: status does not name an open change" fail \
	'KEYS_ONLY="an open change" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "status_main", "  keys_unfinished\n", "")')" \
	"do not each say it"

run_case "keys-verb: a witness entry nobody signed yet counts" fail \
	'KEYS_ONLY="witness is down" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_covered", "head -n \"${size:-0}\" /w/log.ndjson", "cat /w/log.ndjson")')" \
	"the witness signs no head: ended 0"

run_case "keys-verb: a revocation leaves the verifier running" fail \
	'KEYS_ONLY="revoke a retired" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_restart", "docker restart \"$cid\"", "true \"$cid\"")')" \
	"still runs with a set that holds the revoked key"

run_case "keys-verb: a revocation forgets the doors" fail \
	'KEYS_ONLY="revoke a key of vouchryx" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "KEYS_DOORS=\"tokenfuse-gateway tokenfuse-gateway-openai tokenfuse-mcp-broker\"", "KEYS_DOORS=\"\"")')" \
	"tokenfuse-gateway still runs with the set from before the revocation"

run_case "keys-verb: custody is asked before the journal knows" fail \
	'KEYS_ONLY="crash: revoke" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_begin", "keys_journal_add \"intent", "true \"intent")')" \
	"the journal does not know"

run_case "keys-verb: half a root is taken for the whole" fail \
	'KEYS_ONLY="one half moved" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_ask_rotate", "[ \"${KEYS_I_ASKED[id]}\" = 1 ] &&", "true &&")')" \
	"one half still signs with its old key"

run_case "keys-verb: the old pin stays beside the new one" fail \
	'KEYS_ONLY="a pin set twice" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_pin", "(export[[:space:]]+)?($pat)=", "($pat)=")')" \
	"a pin set twice: "

run_case "keys-verb: a plane that keeps restarting counts as running" fail \
	'KEYS_ONLY="does not come back" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_up", "[ \"$now\" != \"$last\" ] || return 0", "return 0")')" \
	"record-seal does not come back: ended 0"

run_case "keys-verb: a pin an override replaces counts as in place" fail \
	'KEYS_ONLY="does not come back" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_recreate", "|| keys_stop \"$svc runs, and not", "|| true \"$svc runs, and not")')" \
	"an override sets the pin"

run_case "keys-verb: wardryx is restarted on a policy.yaml it refuses" fail \
	'KEYS_ONLY="policy.yaml is broken" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_wardryx", "1) keys_wardryx_rereads \"$1\" \"$3\"; return 0 ;;", "1) break ;;")')" \
	"wardryx was restarted on a policy.yaml it refuses"

run_case "keys-verb: a journal line that cannot be read is skipped" fail \
	'KEYS_ONLY="an open change" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_journal_scan", "      return 1\n    fi\n  done", "    fi\n  done")')" \
	"an unreadable journal line"

run_case "keys-verb: two key changes run at once" fail \
	'KEYS_ONLY="a second run" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_lock", "flock -w 20 8 || return 1", "true")')" \
	"a second run: ['keys', 'rotate'"

run_case "keys-verb: an install runs beside a key change" fail \
	'KEYS_ONLY="static" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_lock_install", "  keys_lock || die", "  true || die")')" \
	"an install does not take the lock"

run_case "keys-verb: a full disk at the last line is not noticed" fail \
	'KEYS_ONLY="a full disk" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_finish", "now=$KEYS_NOW\" || keys_stop", "now=$KEYS_NOW\" || true")')" \
	"full disk (4): ended 0"

run_case "keys-verb: a name nobody has is asked about" fail \
	'KEYS_ONLY="refused before" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_rotate", "[[ \"$key\" =~ ^($KEYS_NAMES)$ ]] || die", "true || die")')" \
	"repeats what was typed"

run_case "keys-verb: a change needs no reason" fail \
	'KEYS_ONLY="refused before" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_main", "rollback_reason_ok \"$why\" || die", "true || die")')" \
	"refused: keys ['rotate', 'trailryx-root', '--why', '']"

run_case "keys-verb: a container's whole environment leaves docker" fail \
	'KEYS_ONLY="static" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'within("install.sh", "keys_recreate", "{{range .Config.Env}}{{if eq . \\\"$line\\\"}}yes{{end}}{{end}}", "{{json .Config.Env}}")')" \
	"a container's whole environment"

run_case "keys-verb: the witness is never handed its pin" fail \
	'KEYS_ONLY="static" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'edit("compose.yaml", "      KEYRYX_WITNESS_DELEGATION_ROOT_PIN: ${KEYRYX_WITNESS_DELEGATION_ROOT_PIN:-}\n", "")')" \
	"does not hand the witness its pin"

run_case "keys-verb: there is no compose.yaml (measured nothing)" fail \
	'KEYS_ONLY="static" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'import os; os.remove("compose.yaml")')" \
	"nothing was measured"

run_case "keys-verb: a reworded comment is not a fault" pass \
	'KEYS_ONLY="static|rotate trailryx-root$" ./scripts/keys-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "# ---- one at a time ----", "# ---- one change at a time ----")')"

# invariant 100: every secret the installer makes has a rotation class, a rotation changes both ends at once and ends
# when each plane refuses the old value, and custody can start again from new roots with the old ones moved aside.

run_case "minted-secret: the installer makes a secret nobody gave a class" fail \
	./scripts/every-minted-secret-has-a-rotation-class.sh \
	"$(py 'edit("install.sh", "  add_env_default CLOSURE_SECRET \"$(gen 48)\"", "  add_env_default NEW_PLANE_KEY \"$(gen 40)\"\n  add_env_default CLOSURE_SECRET \"$(gen 48)\"")')" \
	"makes a secret that no row of SECRETS_TABLE is for"

run_case "minted-secret: a row is taken out of the table" fail \
	./scripts/every-minted-secret-has-a-rotation-class.sh \
	"$(py 'edit("install.sh", "CLOSURE_SECRET|internal|CLOSURE_SECRET|closure/secret\n", "")')" \
	"makes CLOSURE_SECRET, which has no rotation class"

run_case "minted-secret: an outside secret has no word on what to do" fail \
	./scripts/every-minted-secret-has-a-rotation-class.sh \
	"$(py 'edit("install.sh", "    SMTP_PASS) echo ", "    SMTP_PASX) echo ")')" \
	"secrets_advice does not say what to do about it"

run_case "minted-secret: the retired keys can be committed" fail \
	./scripts/every-minted-secret-has-a-rotation-class.sh \
	"$(py 'edit(".gitignore", "keyryx.retired-*/\n", "")')" \
	".gitignore does not name keyryx.retired-*/"

run_case "minted-secret: compose hands a credential nobody gave a class" fail \
	./scripts/every-minted-secret-has-a-rotation-class.sh \
	"$(py 'edit("install.sh", "OPENAI_DOOR_CLIENT_KEYS|external|OPENAI_DOOR_CLIENT_KEYS|\n", "")')" \
	"hands OPENAI_DOOR_CLIENT_KEYS to a service, and no row of SECRETS_TABLE is for it"

run_case "minted-secret: a service mounts keys nobody gave a class" fail \
	./scripts/every-minted-secret-has-a-rotation-class.sh \
	"$(py 'edit("install.sh", "TYPRYX_OPENAI_KEY_FILE|typed\n", "TYPRYX_OPENAI_KEY_FILE|\n")')" \
	"mounts ./typed into a service"

run_case "secrets-verb: rekey passes over the ML-DSA halves" fail \
	'SECRETS_ONLY="^rekey$" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "      if keys_admin revoke \"$kid\"; then said=", "      case \"$kid\" in mldsa65:*) continue ;; esac\n      if keys_admin revoke \"$kid\"; then said=")')" \
	"was not revoked in the stream the witness watches"

run_case "secrets-verb: an older custody's ML-DSA refusals are not named" fail \
	'SECRETS_ONLY="older custody" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "case \"$kid:$KEYS_SAID\" in mldsa65:*", "case \"$kid:$KEYS_SAID\" in nothing:*")')" \
	"it does not say which keys custody would not revoke"

run_case "secrets-verb: a first install takes its modes from the caller's shell" fail \
	'SECRETS_ONLY="modes are not" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "\numask 022\n", "\n:\n")')" \
	"does not set \`umask 022\`"

run_case "secrets-verb: a re-key under umask 077 closes custody's socket directories" fail \
	'SECRETS_ONLY="modes are not" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "\numask 022\n", "\n:\n"); edit("install.sh", "chmod 0755 \"$kdir/sock\" || die", "true || die")')" \
	"leaves keyryx/sock 0700"

run_case "secrets-verb: an entry the operator added is not named" fail \
	'SECRETS_ONLY="^list" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_added", "if [ -n \"$key\" ] && secrets_holds \"$known\" \"$key\"; then continue; fi", "continue")')" \
	"an entry the operator added, or the second door's keys, is not named"

run_case "secrets-verb: a stopped plane keeps the old value" fail \
	'SECRETS_ONLY="a stopped plane" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_running", "docker ps -a --filter", "docker ps --filter")')" \
	"is stopped with another value than .env"

run_case "secrets-verb: a stopped plane that cannot be made again is passed over" fail \
	'SECRETS_ONLY="a stopped plane" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_asleep", "|| secrets_stop \"$svc is stopped and holds", "|| true \"$svc is stopped and holds"); within("install.sh", "secrets_carry", "[ -z \"$SECRETS_ASLEEP\" ] || secrets_stop", "true || secrets_stop")')" \
	"a stopped plane that cannot be made again: ended 0"

run_case "secrets-verb: a stopped plane is started" fail \
	'SECRETS_ONLY="a stopped plane" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_asleep", "up --no-start --no-deps \"$svc\"", "up -d --no-deps \"$svc\"")')" \
	"was stopped, and was started"

run_case "secrets-verb: there is no secrets command" fail \
	'SECRETS_ONLY="static" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "# secrets: begin\n", "# secretz: begin\n")')" \
	"there is no \`secrets\` command"

run_case "secrets-verb: an install goes on over an open rotation" fail \
	'SECRETS_ONLY="static" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'edit("install.sh", "\nrollback_floor_check\nsecrets_install_guard\nkeys_unfinished", "\nrollback_floor_check\nkeys_unfinished")')" \
	"an install does not stop at a rotation that is open"

run_case "secrets-verb: one end is changed and the other is not" fail \
	'SECRETS_ONLY="rotate the class" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_swapped", "*) out=\"$out$before${SECRETS_NEW[i]}\" ;;", "*) out=\"$out$before${SECRETS_NEW[i]}\"; break ;;")')" \
	"still holds the old CLOUDS in"

run_case "secrets-verb: a value is changed inside a longer word" fail \
	'SECRETS_ONLY="rotate the class" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_swapped", "*[A-Za-z0-9_-]*) out=", "no-such-pair) out=")')" \
	"a line of .env that holds no rotated secret was changed"

run_case "secrets-verb: the old value is not shown to its plane" fail \
	'SECRETS_ONLY="still taken" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_judge", "[ \"$new_said\" = taken ] && [ \"$old_said\" = refused ]", "[ \"$new_said\" = taken ]")')" \
	"wardryx keeps the old value: ended 0"

run_case "secrets-verb: no answer counts as a refusal" fail \
	'SECRETS_ONLY="still taken" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_door", "401|403) echo refused ;; *) echo unknown", "401|403) echo refused ;; *) echo refused")')" \
	"a plane that says nothing: ended 1"

run_case "secrets-verb: the database keeps its old password" fail \
	'SECRETS_ONLY="rotate the class" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_carry", "|| secrets_db_alter \"${SECRETS_NEW[i]}\"", "|| true")')" \
	"the database keeps another password than .env"

run_case "secrets-verb: a plane that runs with an old value is not looked for" fail \
	'SECRETS_ONLY="rotate the class" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_holders", "if secrets_holds \"$env\" \"$old\"; then", "if false; then")')" \
	"tokenfuse-cloud runs with another value than .env"

run_case "secrets-verb: a plane Docker does not show is a clean one" fail \
	'SECRETS_ONLY="Docker does not say" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_holders", "[ \"$left\" -gt 0 ] || secrets_stop \"Docker did not show", "[ \"$left\" -gt 0 ] || break || secrets_stop \"Docker did not show")')" \
	"Docker does not say for a minute: ended"

run_case "secrets-verb: a plane that reads a key file is not started again" fail \
	'SECRETS_ONLY="rotate the class" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_restart", "  secrets_runs \"$2\" || return 0\n", "  return 0\n")')" \
	"record-seal started before a file it reads was changed"

run_case "secrets-verb: the operator's own keys are changed on the box alone" fail \
	'SECRETS_ONLY="rotate one name" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_class", "[ \"$(tool_hold_env_get GATEWAY_IDENTITY_MINTED)\" != 1 ] || class=internal", "class=internal")')" \
	"a key of the operator's own file was changed on the box alone"

run_case "secrets-verb: resume makes a third value" fail \
	'SECRETS_ONLY="a plane that does not come back" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_finish", "if ! secrets_marked ready \"$id\"; then", "if true; then")')" \
	"resume ended with a value the first run did not make"

run_case "secrets-verb: what was typed is repeated" fail \
	'SECRETS_ONLY="refused" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_main", "die \"there is no secret of that name;", "die \"there is no secret of that name, $name;")')" \
	"what was typed is repeated"

run_case "secrets-verb: a rekey goes on without the word" fail \
	'SECRETS_ONLY="refused" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_begin", "[ \"$word\" = rekey ] || die", "[ -n \"$word\" ] || die")')" \
	"refused, rekey, another word: ended 0"

run_case "secrets-verb: the held calls are not named" fail \
	'SECRETS_ONLY="^rekey$" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_begin", "if secrets_pending; then secrets_pending_said; else", "if secrets_pending; then :; else")')" \
	"are not counted and named"

run_case "secrets-verb: held calls wardryx did not list are none" fail \
	'SECRETS_ONLY="custody dead" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_pending", "[ \"$TOOL_HOLD_STATUS\" = 200 ] || return 1", "[ \"$TOOL_HOLD_STATUS\" = 200 ] || return 0")')" \
	"held calls wardryx did not list are not said to be unknown"

run_case "secrets-verb: a rekey deletes the old keys" fail \
	'SECRETS_ONLY="^rekey$" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_move", "mv \"$STACK_DIR/keyryx\" \"$dir/keyryx\"", "rm -rf \"$STACK_DIR/keyryx\"")')" \
	"the old keyryx/root.key is not in"

run_case "secrets-verb: a rekey leaves the old pins" fail \
	'SECRETS_ONLY="^rekey$" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_pin", "    keys_pins_apply \"$key\"\n", "    :\n")')" \
	"TRAILRYX_KEYRYX_KID is not the new custody"

run_case "secrets-verb: the old public keys are not kept" fail \
	'SECRETS_ONLY="^rekey$" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_save", "for name in wardryx-approval trailryx-root keyryx.delegation-root; do", "for name in wardryx-approval; do")')" \
	"the public half of the old record key is not kept"

run_case "secrets-verb: a way back is offered after the volumes are emptied" fail \
	'SECRETS_ONLY="back by hand" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_stop", "&& ! secrets_marked emptied \"$SECRETS_REKEY\"; then", "; then")')" \
	"a way back is offered after a volume was emptied"

run_case "secrets-verb: a rekey does not wait for the witness" fail \
	'SECRETS_ONLY="^rekey$" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_revoke", "if keys_until \"\" keys_covered key_revoked \"$last\"; then", "if false; then")')" \
	"the witness was not waited for"
run_case "minted-secret: a volume nobody said holds no key" fail \
	'./scripts/every-minted-secret-has-a-rotation-class.sh' \
	"$(py 'edit("compose.yaml", "\nvolumes:\n", "\nvolumes:\n  newstate:\n")')" \
	"the volume newstate is in no row"

run_case "minted-secret: a webhook is handed to a service" fail \
	'./scripts/every-minted-secret-has-a-rotation-class.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_CLOUD_HOST: 0.0.0.0\n", "      TOKENFUSE_CLOUD_HOST: 0.0.0.0\n      HERALDYX_WEBHOOK: ${HERALDYX_WEBHOOK:-}\n")')" \
	"hands HERALDYX_WEBHOOK to a service"

run_case "minted-secret: a key is made with wg genkey" fail \
	'./scripts/every-minted-secret-has-a-rotation-class.sh' \
	"$(py 'edit("install.sh", "# secrets: begin\n", "# secrets: begin\nnew_tunnel_key() { wg genkey; }\n")')" \
	"makes a secret that no row of SECRETS_TABLE is for: new_tunnel_key"

run_case "secrets-verb: an install goes on over an open rekey" fail \
	'SECRETS_ONLY="an install and" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_install_guard", "&& [ \"${SECRETS_I_OP[id]}\" = rotate ] && secrets_marked swapped \"$id\"; then", "; then")')" \
	"an install went on over an open rekey"

run_case "secrets-verb: a rekey says that nothing was changed" fail \
	'SECRETS_ONLY="disk inside" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_no_start", "if [ -n \"${SECRETS_REKEY:-}\" ]; then", "if false; then")')" \
	"and says that nothing was changed"

run_case "secrets-verb: a one-off with an old value is passed over" fail \
	'SECRETS_ONLY="a one-off" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_carry", "\n  secrets_oneoffs", "\n  :")')" \
	"a one-off with an old value is not named"

run_case "secrets-verb: a peer is not told" fail \
	'SECRETS_ONLY="^rekey$" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_finish", "still takes the old root", "is fine")')" \
	"a peer is not told"

run_case "secrets-verb: two names hold one value" fail \
	'SECRETS_ONLY="one value" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_twins", "= \"$v\" ]", "= \"$v.\" ]")')" \
	"one value under two names, rotate: ended 1"

run_case "secrets-verb: a killed rekey does not say how to go back" fail \
	'SECRETS_ONLY="back by hand" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_unfinished", "then rekey_undo_words \"$id\"; echo; fi", "then :; fi")')" \
	"does not say how to undo it"

run_case "secrets-verb: the model does not know who holds a value" fail \
	'SECRETS_ONLY="^static" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'edit("compose.yaml", "      TOKENFUSE_CLOUD_HOST: 0.0.0.0\n", "      TOKENFUSE_CLOUD_HOST: 0.0.0.0\n      SPARE: ${GATEWAY_ADMIN}\n")')" \
	"compose hands GATEWAY_ADMIN to tokenfuse-cloud and the model does not know"

run_case "secrets-verb: what stops is not said at the terminal" fail \
	'SECRETS_ONLY="rotate the class" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "secrets_rotate", "note \"agent calls are refused", "true \"agent calls are refused")')" \
	"what stops is not said before it starts: agent calls"

run_case "secrets-verb: a plane Docker still lists for a moment ends the rekey" fail \
	'SECRETS_ONLY="slow to stop" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_quiet", "left=15\n", "left=1\n")')" \
	"a plane Docker lists 1 time(s) after its stop: rekey ended"

run_case "secrets-verb: a plane that never stops is passed over" fail \
	'SECRETS_ONLY="slow to stop" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_quiet", "|| secrets_stop \"$svc $why\"", "|| break")')" \
	"a plane that never stops: ended 0"

run_case "secrets-verb: a plane that is up again is not looked for" fail \
	'SECRETS_ONLY="slow to stop" ./scripts/secrets-verb-is-safe.sh' \
	"$(py 'within("install.sh", "rekey_quiet", "        again=1\n", "")')" \
	"a plane that is up again: the volumes were moved under"
# end of invariant 100


run_case "teeth-shards-cover-every-case: the shard filter is gone, so every shard runs everything" fail \
	"$TSC" \
	"$(py 'edit("scripts/gates-have-teeth.sh", "if [ -n \"$shard_i\" ] && [ $(( (cases", "if false && [ $(( (cases")')" \
	"runs in more than one shard"

run_case "teeth-shards-cover-every-case: the listing prints nothing" fail \
	"$TSC" \
	"$(py 'edit("scripts/gates-have-teeth.sh", "\"$name\" >&3", "\"$name\"")')" \
	"measured nothing"

run_case "teeth-shards-cover-every-case: the CI matrix leaves the last shard out" fail \
	"$TSC" \
	"$(py 'edit(".github/workflows/gates.yml", "shard: [1, 2, 3, 4, 5, 6]", "shard: [1, 2, 3, 4, 5]")')" \
	"does not run every shard"

run_case "teeth-shards-cover-every-case: the required check stops waiting for the shards" fail \
	"$TSC" \
	"$(py 'edit(".github/workflows/gates.yml", "needs: [fast-gates, teeth]", "needs: [fast-gates]")')" \
	"does not wait for the teeth shards"

run_case "teeth-shards-cover-every-case: a red shard leaves the required check green" fail \
	"$TSC" \
	"$(py 'edit(".github/workflows/gates.yml", "test \"$FAST\" = success && test \"$TEETH\" = success", "test \"$FAST\" = success")')" \
	"does not require the teeth shards to succeed"

run_case "teeth-shards-cover-every-case: a reworded comment is not a fault" pass \
	"$TSC" \
	"$(py 'edit("scripts/gates-have-teeth.sh", "# Position k of this case decides its shard (see the head). A case outside", "# Position k of this case decides its shard (see the head, reworded). A case outside")')"

# The listing is done: what follows reports a run.
if [ "${TEETH_LIST:-}" = 1 ]; then
	exit 0
fi

# A run that owned no case has measured nothing, and must not read as green.
if [ "$ran" -eq 0 ]; then
	printf 'no case ran, so this measured NOTHING\n'
	failures=$((failures + 1))
fi
scope=""
if [ -n "$shard_i" ]; then
	scope=" (shard $shard_i/$shard_n of $cases)"
fi

echo
if [ -n "$(git status --porcelain)" ]; then
	printf 'FAIL: this script left the tree dirty, so it cannot be trusted about anything above\n'
	git status --porcelain | head -5
	exit 1
fi

if [ "$failures" -gt 0 ]; then
	printf '%d of %d cases failed%s.\n' "$failures" "$ran" "$scope"
	printf 'A gate that has quietly stopped catching anything looks exactly like a gate\n'
	printf 'with nothing to catch, and stays that way until the fault it guards ships.\n'
	exit 1
fi

printf 'OK: %d cases%s. Every gate fails on its own fault, passes on a non-fault,\n' "$ran" "$scope"
printf '    and refuses to report success when it measured nothing.\n'
