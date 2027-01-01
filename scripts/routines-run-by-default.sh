#!/usr/bin/env bash
# CLAUDE.md invariants 103 and 104: the identity sweep runs once a day on every box and writes its findings to a
# stream of its own, and the quality drift check runs on a box that names a baseline and on no other.
#
# WHY
#
# Until 1.25.0 both were services an install never started. The sweep was a template a person ran by hand, so on
# most boxes nobody was ever told that an agent reaches an admin or runs unattested; and its findings went to a
# terminal, not to the bus, so heraldyx could not send them. The drift loop sat behind a profile nobody passed.
#
# WHAT IT HOLDS
#
#   A. compose.yaml, resolved by Docker Compose with every profile on: idryx-detect sits behind no profile, comes
#      back after a restart, is pinned at idryx 1.5.0 or later (the first with `--every`), passes `--every` once a day
#      and at most a week apart, reads every gateway stream `idryx serve` reads, and has a journal on the bus and a
#      trust domain, without which idryx refuses to start. The domain is the box's own (RECORD_TRUST_DOMAIN), and
#      IDRYX_TRUST_DOMAIN goes before it;
#   B. install.sh's `# routines:` block, lifted and run in a scratch directory. The drift routine is on when a
#      baseline is named, in the environment or in .env, and off when none is; an empty value takes the saved one
#      away; a value .env cannot hold is refused before anything is written; every other line of .env stays. A
#      trust domain with a capital letter, or one no agent id can carry, is given to idryx in a form it takes;
#   C. install.sh calls the block and passes the `routines` profile where the images are pulled and where the stack
#      is started, by the same flag.
#
# It refuses to report OK when it measured nothing: no compose render, no service, no block.
#
# Scenarios: features/the-routines-run-by-default.feature.
# Teeth: scripts/gates-have-teeth.sh, cases named "routines-run-by-default".
set -euo pipefail
cd "$(dirname "$0")/.."

command -v docker >/dev/null 2>&1 || { echo "FAIL: docker is needed to resolve compose.yaml, so this measured NOTHING"; exit 1; }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/routines.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT

python3 - "$scratch" <<'PY'
import json, os, re, subprocess, sys

scratch, root, bad = sys.argv[1], os.getcwd(), []
text = open("compose.yaml").read()
names = sorted(set(re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*):\?", text)))


def render(**extra):
    envfile = os.path.join(scratch, ".env")
    with open(envfile, "w") as f:
        for n in names:
            f.write("%s=placeholder\n" % n)
        for k, v in extra.items():
            f.write("%s=%s\n" % (k, v))
    clean = {k: v for k, v in os.environ.items()
             if not k.startswith("COMPOSE_") and k not in ("RECORD_TRUST_DOMAIN", "IDRYX_TRUST_DOMAIN", "IDRYX_IMAGE")}
    r = subprocess.run(["docker", "compose", "--project-directory", root, "--env-file", envfile, "-f",
                        os.path.join(root, "compose.yaml"), "--profile", "*", "config", "--format", "json"],
                       capture_output=True, text=True, env=clean)
    if r.returncode != 0:
        print("FAIL: docker compose config failed, so this measured NOTHING: " + (r.stderr.strip().splitlines() or ["?"])[-1])
        sys.exit(1)
    return json.loads(r.stdout)["services"]


svc = render()
d, serve = svc.get("idryx-detect"), svc.get("idryx")
if not d or not serve:
    print("FAIL: compose.yaml has no idryx-detect or no idryx, so this measured NOTHING")
    sys.exit(1)
cmd = [str(c) for c in d.get("command") or []]
env = d.get("environment") or {}
if d.get("profiles"):
    bad.append("idryx-detect sits behind the profile %s, so an install does not start the sweep" % ", ".join(d["profiles"]))
if d.get("restart") != "unless-stopped":
    bad.append("idryx-detect has restart %r, so a reboot or a crash ends the sweep for good" % d.get("restart"))
m = re.search(r"/idryx:v(\d+)\.(\d+)\.(\d+)@sha256:", d.get("image", ""))
if not m or tuple(map(int, m.groups())) < (1, 5, 0):
    bad.append("idryx-detect runs %s; idryx 1.5.0 is the first that takes --every, and an older one stops at start" % d.get("image"))
every = cmd[cmd.index("--every") + 1] if "--every" in cmd[:-1] else None
if cmd[:1] != ["detect"]:
    bad.append("idryx-detect does not run detect")
if every != "24h":
    bad.append("idryx-detect runs with --every %s, not once a day (24h)" % every)


def loads(c):
    c = [str(x) for x in c or []]
    return {c[i + 1] for i, x in enumerate(c[:-1]) if x == "--load"}


missing = loads(serve.get("command")) - loads(cmd)
if not loads(serve.get("command")):
    bad.append("idryx serve loads no stream, so nothing says what the sweep has to read")
if missing:
    bad.append("idryx-detect does not read %s, which idryx serve reads: an agent of that door is never judged" % ", ".join(sorted(missing)))
if env.get("IDRYX_EVENTS") != "/var/lib/stack/events/idryx.ndjson":
    bad.append("idryx-detect's IDRYX_EVENTS is %r, so its findings never reach heraldyx" % env.get("IDRYX_EVENTS"))
if not any(v.get("source") == "events" and v.get("target") == "/var/lib/stack/events" and not v.get("read_only")
           for v in d.get("volumes") or []):
    bad.append("idryx-detect does not mount the bus read-write, so it cannot open its journal and stops at start")
for want, given in (("local", {}), ("acme.example", {"RECORD_TRUST_DOMAIN": "acme.example"}),
                    ("acme.example", {"RECORD_TRUST_DOMAIN": "Acme.Example", "IDRYX_TRUST_DOMAIN": "acme.example"})):
    got = (render(**given)["idryx-detect"].get("environment") or {}).get("IDRYX_TRUST_DOMAIN")
    if got != want:
        bad.append("with %s in .env idryx-detect's trust domain is %r, want %r" % (given or "no domain", got, want))
if (svc.get("verdryx-drift") or {}).get("profiles") != ["routines"]:
    bad.append("verdryx-drift is not behind the routines profile alone, so a box with no baseline would start it")
for b in bad:
    print("FAIL: " + b)
sys.exit(1 if bad else 0)
PY

failures=0
fail() { printf 'FAIL: %s\n' "$*"; failures=$((failures + 1)); }
SLO="$(sed -n '/^# slo-signal: begin$/,/^# slo-signal: end$/p' install.sh)"
[ -z "$SLO" ] || SLO="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$SLO"
BLOCK="$(sed -n '/^# routines: begin$/,/^# routines: end$/p' install.sh)"
[ -z "$BLOCK" ] || BLOCK="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$BLOCK"
SETTER="$(sed -n '/^typed_set_env() {/p' install.sh)"
if [ -z "$SLO" ] || [ -z "$SETTER" ] || ! grep -q '^routines_apply()' <<<"$BLOCK"; then
	echo "FAIL: install.sh has no '# routines:' block with routines_apply, so the installer was NOT measured"
	exit 1
fi
for call in routines_resolve routines_apply; do
	grep -q "^$call\$" install.sh || fail "install.sh never calls $call"
done
grep -q '^if \[ "\$VERDRYX_DRIFT_ON" = 1 \]; then UP_PROFILES+=(--profile routines); fi$' install.sh \
	|| fail "install.sh does not start the routines profile by VERDRYX_DRIFT_ON"
grep -q '^  if \[ "\$VERDRYX_DRIFT_ON" = 1 \]; then profiles+=(--profile routines); fi$' install.sh \
	|| fail "install.sh does not name the routines profile where it pulls the images"

run() { # DIR ENV...: resolve and apply in DIR
	local d="$1"
	shift
	env -i PATH="$PATH" STACK_DIR="$d" CODE="$SLO
$SETTER
$BLOCK" "$@" bash -c '
		set -euo pipefail
		note() { printf "note: %s\n" "$*"; }
		die() { printf "die: %s\n" "$*"; exit 1; }
		eval "$CODE"
		routines_resolve
		printf "resolved\n"
		routines_apply
		printf "on=%s\n" "$VERDRYX_DRIFT_ON"' 2>&1 || true
}
box() { # LINES: a scratch stack directory whose .env holds them beside one line that must stay
	local d
	d="$(mktemp -d "$scratch/box.XXXXXX")"
	printf 'SENTINEL=1\n%s' "$1" >"$d/.env"
	printf '%s' "$d"
}
val() { sed -n "s/^$2=//p" "$1/.env" | tr -d "'"; }
expect() { # CASE GOT WANT
	[ "$2" = "$3" ] || fail "$1: got '$2', want '$3'"
}
on() { sed -n 's/^on=//p' <<<"$1"; }

d="$(box '')"; o="$(run "$d")"
expect "no baseline anywhere" "$(on "$o")" 0
o="$(run "$d" ROUTINE_VERDRYX_BASELINE=release-7)"
expect "a baseline named for this run" "$(on "$o")" 1
expect "the baseline named for this run is kept" "$(val "$d" ROUTINE_VERDRYX_BASELINE)" release-7
o="$(run "$d")"
expect "a plain re-run with a saved baseline" "$(on "$o")" 1
expect "the saved baseline after a plain re-run" "$(val "$d" ROUTINE_VERDRYX_BASELINE)" release-7
o="$(run "$d" ROUTINE_VERDRYX_BASELINE=)"
expect "an empty baseline takes the saved one away" "$(on "$o")" 0
expect "the saved baseline after an empty one" "$(val "$d" ROUTINE_VERDRYX_BASELINE)" ""
expect "the other lines of .env" "$(val "$d" SENTINEL)" 1
d="$(box $'ROUTINE_VERDRYX_BASELINE=""\n')"
expect "a baseline line that is an empty pair of quotes" "$(on "$(run "$d")")" 0
d="$(box '')"; o="$(run "$d" ROUTINE_VERDRYX_BASELINE="it's")"
grep -q '^die: ROUTINE_VERDRYX_BASELINE' <<<"$o" || fail "a baseline with a quote is not refused by name: $o"
grep -q '^resolved' <<<"$o" && fail "a baseline with a quote is refused only after the run began to write"

d="$(box '')"; run "$d" >/dev/null
expect "no trust domain named" "$(val "$d" IDRYX_TRUST_DOMAIN)" ""
d="$(box $'RECORD_TRUST_DOMAIN=Acme.Example\n')"; run "$d" >/dev/null
expect "a domain with a capital letter" "$(val "$d" IDRYX_TRUST_DOMAIN)" acme.example
printf 'SENTINEL=1\nRECORD_TRUST_DOMAIN=acme.example\nIDRYX_TRUST_DOMAIN=old.example\n' >"$d/.env"; run "$d" >/dev/null
expect "a domain idryx takes as it is" "$(val "$d" IDRYX_TRUST_DOMAIN)" ""
d="$(box $'RECORD_TRUST_DOMAIN=my_box\n')"; o="$(run "$d")"
expect "a domain no agent id can carry" "$(val "$d" IDRYX_TRUST_DOMAIN)" local
grep -q '^note: .*agent://local' <<<"$o" || fail "nothing says that the findings are named under agent://local"

if [ "$failures" -gt 0 ]; then
	echo "$failures problem(s). See CLAUDE.md invariants 103 and 104."
	exit 1
fi
echo "OK: routines-run-by-default (invariants 103, 104): the identity sweep runs once a day on every box and writes its own"
echo "    stream, and the quality drift check runs only where a baseline is named."
