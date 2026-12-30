#!/usr/bin/env bash
#
# Enforces the second half of CLAUDE.md invariant 101: root writes no file at a name another user of this
# machine could have made first.
#
# WHY. /tmp is every user's. A name made of a word and a process id can be made in advance, as a file or as a
# link, and what root then writes there (the first device's QR code holds its private key) lands in someone
# else's file, or on a file root did not mean. A kernel that protects sticky directories refuses the write
# instead, and the step fails. mktemp makes the name and the file in one act, and a directory from
# `mktemp -d` is one only its owner can enter.
#
# WHAT THIS CHECKS
#   A. install.sh, outside comments and outside a container's own shell, names nothing under /tmp or
#      $TMPDIR but as a template handed to mktemp.
#   B. install.sh puts no suffix on a name mktemp made for a FILE: "$tmp.n" beside it is a second name, that
#      anyone who lists the directory can make first. Inside a `mktemp -d` directory a suffix is private.
#   C. The first-device step, lifted by its `# first-device:` lines and run with a stub compose: the config is
#      saved 0600, what the console said is shown, a failure shows why, a link planted at the name an earlier
#      release used is not written through, and nothing of the step is left in the temporary directory, also
#      when the run is cut short. A device whose endpoint is loopback is not issued.
#   D. What the console said holds the device's private key, as a QR. It is shown on a terminal, or with
#      SHOW_QR=1. Where stderr is no terminal (a journal, a CI log, SSM) neither it nor the key is printed, only
#      the file and how to show it.
#
# AND IT REFUSES TO REPORT OK ON NOTHING: no mktemp in install.sh, or no first-device block, fails.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
problems=0
fail() { printf 'FAIL: %s\n' "$*"; problems=$((problems + 1)); }

python3 - <<'PY' || problems=$((problems + 1))
import re, sys
lines = open("install.sh").read().split("\n")
bad = made = 0
files = {}  # variable -> its line, for `x="$(mktemp)"` in the function being read
for n, l in enumerate(lines, 1):
    if re.match(r"^\}", l) or re.match(r"^[a-z_0-9]+\(\) \{", l):
        files = {}
    if l.lstrip().startswith("#"):
        continue
    made += "mktemp" in l
    m = re.search(r'\b([A-Za-z_]+)="\$\(mktemp\)"', l)
    if m:
        files[m.group(1)] = n
    m = re.search(r'\b([A-Za-z_]+)="\$\(mktemp -d', l)
    if m:
        files.pop(m.group(1), None)
    outside = re.sub(r"sh -c '.*", "", l)  # what follows runs in a container, in its own /tmp
    if re.search(r"(?<![\w}])/tmp/|\$\{?TMPDIR", outside) and "mktemp" not in l and not re.search(r"\blocal base=|== ", l):
        print(f"FAIL: install.sh:{n} names a file under the shared temporary directory that mktemp did not make: {l.strip()[:90]}")
        bad = 1
    for v in files:
        if re.search(r"\$(?:%s|\{%s\})\.[A-Za-z]" % (v, v), l):
            print(f"FAIL: install.sh:{n} writes beside the file mktemp made at line {files[v]}, under a name anyone can make first")
            bad = 1
if made < 10:
    print(f"FAIL: only {made} mktemp line(s) were read in install.sh, so its temporary names were not measured")
    bad = 1
sys.exit(bad)
PY

block="$(sed -n '/^# first-device: begin$/,/^# first-device: end$/p' install.sh)"
if ! grep -q 'issue-device' <<<"$block"; then
  fail "install.sh has no first-device step between its '# first-device:' lines, so the step was not run"
else
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  mkdir -p "$work/stack" "$work/tmp"
  cat >"$work/compose" <<'STUB'
#!/usr/bin/env bash
# issue-device: the config on stdout, the QR on stderr.
echo 'qr of sekret' >&2
echo '████ QRBLOCK' >&2
echo 'PrivateKey = SEKRETKEY' >&2
[ -z "${ISSUE_FAILS:-}" ] || exit 1
if [ -n "${CUT_SHORT:-}" ]; then kill -TERM "$RUN_PID"; exit 1; fi
echo '[Interface]'
STUB
  cat >"$work/on-terminal.py" <<'PY'
import os, pty, subprocess, sys
m, s = pty.openpty()
p = subprocess.Popen(sys.argv[1:], stderr=s, stdout=s)
os.close(s)
out = b""
while True:
    try:
        d = os.read(m, 4096)
    except OSError:
        break
    if not d:
        break
    out += d
sys.stdout.write(out.decode("utf-8", "replace"))
sys.exit(p.wait())
PY
  chmod +x "$work/compose"
  {
    # shellcheck disable=SC2016
    printf '%s\n' 'set -euo pipefail' 'say() { :; }' 'note() { printf "note: %s\n" "$*"; }' 'die() { printf "die: %s\n" "$*"; exit 1; }' \
      'compose_has() { [ "$1" = console ]; }' 'COMPOSE=("$WORK/compose")' 'CONSOLE_DOMAIN=console.test' 'STACK_DIR="$WORK/stack"' \
      'mktemp() { if [ "$*" = -d ]; then command mktemp -d "$WORK/tmp/XXXXXX"; else command mktemp "$@"; fi; }' 'export TMPDIR="$WORK/tmp"' \
      'if [ -n "${PLANT:-}" ]; then ln -s "$WORK/victim" "/tmp/issue-device.$$"; trap '\''rm -f "/tmp/issue-device.$$"'\'' EXIT; fi'
    # shellcheck disable=SC2016
    printf '%s\n' 'export RUN_PID=$$' 'WG_ENDPOINT_HOST="${ENDPOINT-vpn.example.com}"'
    sed -n '/^loopback_host() {/,/^}/p' install.sh
    printf '%s\n' "$block"
  } >"$work/run.sh"
  # The installer's own EXIT trap, for the run that is cut short.
  { grep -E '^ENV_TMP=.* device_tmp=|^EXPLAINED=0' install.sh; sed -n "/^trap 'rc=/,/ EXIT\$/p" install.sh; cat "$work/run.sh"; } >"$work/cut.sh"
  mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
  echo untouched >"$work/victim"
  out="$(cd "$work" && WORK="$work" PLANT=1 bash "$work/run.sh" 2>&1)" || fail "the first-device step does not finish: $out"
  [ "$(cat "$work/victim")" = untouched ] || fail "the first-device step wrote through a link planted at the name it was going to use"
  [ "$(cat "$work/stack/console.test.conf" 2>/dev/null)" = '[Interface]' ] || fail "the first device's config is not saved: $out"
  [ "$(mode_of "$work/stack/console.test.conf")" = 600 ] || fail "the first device's config is not 0600"
  kept() { ! grep -qE 'qr of sekret|QRBLOCK|SEKRETKEY' <<<"$1"; }
  kept "$out" || fail "stderr is no terminal and the first device's private key is printed: $out"
  if ! grep -q "$work/stack/console.test.conf" <<<"$out" || ! grep -q 'qrencode' <<<"$out"; then fail "with no terminal, the file and how to show it are not named: $out"; fi
  rm -f "$work/stack/console.test.conf"
  out="$(cd "$work" && WORK="$work" python3 "$work/on-terminal.py" bash "$work/run.sh")" || fail "the first-device step does not finish on a terminal: $out"
  grep -q 'qr of sekret' <<<"$out" || fail "what the console printed beside the config is not shown on a terminal: $out"
  rm -f "$work/stack/console.test.conf"
  out="$(cd "$work" && WORK="$work" SHOW_QR=1 bash "$work/run.sh" 2>&1)" || fail "the first-device step does not finish with SHOW_QR=1: $out"
  grep -q 'qr of sekret' <<<"$out" || fail "SHOW_QR=1 does not show what the console printed: $out"
  left() { [ -z "$(find "$work/tmp" -mindepth 1)" ] || fail "the first-device step leaves a file behind $1: $(find "$work/tmp" -mindepth 1)"; }
  left "when it succeeds"
  rm -f "$work/stack/console.test.conf"
  out="$(cd "$work" && WORK="$work" ISSUE_FAILS=1 bash "$work/run.sh" 2>&1)" || fail "a console that cannot issue a device stops the install: $out"
  kept_key() { ! grep -qE 'QRBLOCK|SEKRETKEY' <<<"$1"; }
  kept_key "$out" || fail "a failed first device prints a key where stderr is no terminal: $out"
  if ! grep -q 'qr of sekret' <<<"$out" || ! grep -q 'could not issue' <<<"$out"; then fail "a failed first device does not show what the console said: $out"; fi
  [ ! -e "$work/stack/console.test.conf" ] || fail "a failed first device leaves a config"
  [ ! -e "$work/stack/console.test.conf.tmp" ] || fail "a failed first device leaves half a config"
  left "when it fails"
  if ! grep -q "^trap 'rc=" "$work/cut.sh"; then fail "install.sh has no EXIT trap to lift, so a run cut short was not measured"; fi
  out="$(exec 2>&1; cd "$work" && WORK="$work" CUT_SHORT=1 bash "$work/cut.sh"; echo "ended $?")"
  grep -q '^ended 143$' <<<"$out" || fail "the run that was to be cut short was not: $out"
  left "when the run is cut short"
  rm -f "$work/stack/console.test.conf.tmp"
  for host in 127.0.0.1 '' localhost ::1; do
    out="$(cd "$work" && WORK="$work" ENDPOINT="$host" bash "$work/run.sh" 2>&1)" || fail "a box with no address stops at the first device: $out"
    [ ! -e "$work/stack/console.test.conf" ] || fail "a device whose endpoint is '$host' is issued, and it could reach nothing but itself"
    grep -q 'WG_ENDPOINT_HOST' <<<"$out" || fail "a device that is not issued is not explained: $out"
    rm -f "$work/stack/console.test.conf"
  done
fi

if [ "$problems" -ne 0 ]; then
  printf '\n%d problem(s). See CLAUDE.md invariant 101.\n' "$problems"
  exit 1
fi
echo "OK: every temporary name root uses is mktemp's own, and the first device's key passes through none that was there before."
