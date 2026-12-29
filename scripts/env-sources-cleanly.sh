#!/usr/bin/env bash
#
# install.sh writes .env and then sources it (`. ./.env`), so every value in it
# is shell. From v1.1.9 to v1.1.12 one default carried an unquoted `|`, the
# shell ran the words after it as commands, and every install stopped there
# (measured 2026-09-27 on Debian 13; nothing had run install.sh on a real box
# since the line went in).
#
# WHAT THIS CHECKS
#   1. Every `add_env_default NAME VALUE` in install.sh whose VALUE is a
#      literal (not "$(sq_ ...)" and not "$(gen ...)...") holds no character
#      the shell would act on.
#   2. install.sh calls `repair_env_quoting .env` before its `. ./.env`.
#   3. repair_env_quoting, lifted out of install.sh and run on a .env shaped
#      like one those releases wrote, leaves a file `set -e` can source, with
#      the value intact.
#
#   4. Every place that sources .env judges it first (env_judge, `status`
#      included), and env_judge, lifted and run on a table of files, refuses each
#      one that would run something, naming the line and never the value, and
#      takes each one that only sets values. Every refused file is also sourced
#      raw in a scratch directory, to show that it does run something.
#   5. The address an outside service or this host reports is taken only when it
#      is exactly one IPv4 or IPv6 address, and an address or a name in .env that
#      goes into a device's config holds only the characters of one.
#   6. The helpers that write `NAME='value'` with no escaping refuse a value that
#      would close the quote.
#   7. No check's command string carries a value of .env: a check is eval'd, so
#      it names the variable and the shell expands it once.
#
# AND IT REFUSES TO REPORT OK ON NOTHING: no add_env_default line, no
# repair_env_quoting function, no env-judge block, no `. ./.env`, or no check
# line, is reported and fails.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0
lines=$(grep -nE '^[[:space:]]*add_env_default [A-Z_]+ ' install.sh || true)
[ -n "$lines" ] || { echo "FAIL: install.sh has no add_env_default line, so this measured nothing"; exit 1; }
while IFS= read -r l; do
  val=$(printf '%s' "$l" | sed -E 's/^[0-9]+:[[:space:]]*add_env_default [A-Z_]+[[:space:]]+//')
  case "$val" in
    '"$(sq_ '*|'"$(gen '*) continue ;;
  esac
  lit=$(printf '%s' "$val" | sed -E 's/^"(.*)"$/\1/')
  if grep -qE '[|&;<>()`[:space:]]' <<<"$lit"; then
    echo "FAIL: install.sh:${l%%:*} writes an unquoted value the shell would act on when .env is sourced: $val"
    fail=1
  fi
done <<<"$lines"
call=$(grep -n '^repair_env_quoting \.env' install.sh | head -1 | cut -d: -f1)
src=$(grep -n '^\. \./\.env' install.sh | head -1 | cut -d: -f1)
if [ -z "$call" ] || [ -z "$src" ] || [ "$call" -gt "$src" ]; then
  echo "FAIL: install.sh does not call repair_env_quoting .env before its first '. ./.env'"
  fail=1
fi
fn=$(sed -n '/^# env-judge: begin/,/^# env-judge: end/p' install.sh)
[ -n "$fn" ] || fn=$(sed -n '/^repair_env_quoting() {/,/^}/p' install.sh)
if ! grep -q '^repair_env_quoting() {' <<<"$fn"; then
  echo "FAIL: install.sh has no repair_env_quoting function, so this measured nothing about repair"
  exit 1
fi
d=$(mktemp -d)
printf "A=plain\nTOKENFUSE_MCP_SECRET_SCOPES=typryx_key=tools:ask|ask_freeform|list_questions\nB='already|quoted'\n" >"$d/.env"
( cd "$d" && note() { :; } && eval "$fn" && repair_env_quoting .env ) || { echo "FAIL: repair_env_quoting failed on a v1.1.9-shaped .env"; fail=1; }
got=$(cd "$d" && bash -c 'set -e; . ./.env; printf "%s|%s" "$TOKENFUSE_MCP_SECRET_SCOPES" "$B"' 2>&1)
if [ "$got" != "typryx_key=tools:ask|ask_freeform|list_questions|already|quoted" ]; then
  echo "FAIL: after repair_env_quoting a v1.1.9-shaped .env does not source cleanly: $got"
  fail=1
fi

no() { echo "FAIL: $*"; fail=1; }

# ---- 4. every read of .env as shell is judged first -----------------------------
python3 - <<'PY' || fail=1
import re, sys
lines = open("install.sh").read().split("\n")
code = [(i, l.strip()) for i, l in enumerate(lines) if l.strip() and not l.lstrip().startswith("#")]
reads = [k for k, (_, l) in enumerate(code) if re.match(r"^(?:\.|source)\s+\S*\.env\S*$", l)]
bad = 0
if not reads:
    print("FAIL: install.sh never sources .env, so whether it is judged first was measured against nothing")
    bad = 1
for k in reads:
    # the statement just before it, continuation lines included
    j = k - 1
    while j > 0 and (code[j - 1][1].endswith("\\") or re.match(r"^(\|\||&&)", code[j][1])):
        j -= 1
    stmt = " ".join(l for _, l in code[j:k])
    if not re.match(r"^env_judged? \.env\b", stmt) or "||" not in stmt:
        print(f"FAIL: install.sh:{code[k][0] + 1} sources .env and the statement before it does not judge the file and stop on a refusal")
        bad = 1
sys.exit(bad)
PY

# The block, run on its own: FUNCTION ARG..., with note and die as the installer has them.
{
  # shellcheck disable=SC2016
  printf '%s\n' 'set -euo pipefail' 'note() { printf "note: %s\n" "$*"; }' 'die() { printf "die: %s\n" "$*"; exit 1; }'
  printf '%s\n' "$fn"
  # shellcheck disable=SC2016
  printf '%s\n' '"$@"'
} >"$d/block.sh"
block() { ( cd "$d" && bash ./block.sh "$@" ) 2>&1; }

grep -q '^env_judge() {' <<<"$fn" || no "install.sh has no env_judge(), so nothing reads .env before root runs it as shell"
judged=0
# Each of these runs something when it is sourced: `touch ran` is what the payload does. One fault to a file: with
# two, the check behind either one could go and the other would still refuse it. So the command after a `;`, `|` or
# `&` is written {touch,ran}, with no space, and an expression runs its command through a variable of the line above.
hostile() { # NAME CONTENT
  local out rc
  rm -f "$d/ran"
  printf '%s' "$2" >"$d/.env"
  ( cd "$d" && bash -c '. ./.env' ) >/dev/null 2>&1
  [ -e "$d/ran" ] || sleep 1  # a process substitution runs beside the shell that names it
  [ -e "$d/ran" ] || no "the case '$1' runs nothing when it is sourced, so refusing it would show nothing"
  rm -f "$d/ran"
  out="$(block env_judge .env)"; rc=$?
  judged=$((judged + 1))
  [ "$rc" != 0 ] || no "env_judge takes a .env that runs a command when it is sourced: $1"
  [ "$rc" = 0 ] || grep -q 'line [0-9]' <<<"$out" || no "env_judge refuses '$1' without naming a line: $out"
  if grep -q 'touch\|sekret' <<<"$out"; then no "env_judge prints the value it refuses: $1"; fi
  [ ! -e "$d/ran" ] || no "judging '$1' ran it"
}
hostile "a second line that is a command" $'A=1\nWG_ENDPOINT_HOST=203.0.113.7\ntouch ran\n'
hostile "a command after a value" $'A=sekret touch ran\n'
hostile "a pipe" $'A=x|{touch,ran}\n'
hostile "a semicolon" $'A=1;{touch,ran}\n'
hostile "an ampersand" $'A=1&{touch,ran}\n'
hostile "a substitution in no quotes" $'A=$(touch ran)\n'
hostile "a substitution in double quotes" $'A="$(touch ran)"\n'
hostile "backticks in no quotes" $'A=`touch ran`\n'
hostile "backticks in double quotes" $'A="`touch ran`"\n'
hostile "a default that is a substitution" $'A="${NOPE:-$(touch ran)}"\n'
hostile "an array index that is a substitution" $'A="${A[$(touch ran)]}"\n'
hostile "old arithmetic" $'X=\'a[$(touch ran)]\'\nA="$[X]"\n'
hostile "a substring from an expression" $'X=\'a[$(touch ran)]\'\nA="${HOME:X}"\n'
hostile "a process substitution" $'A=<(touch ran)\n'
hostile "an array" $'A=($(touch ran))\n'
hostile "a command after a closed quote" $'A=\'x\'; touch ran\n'
hostile "a quote closed by the value itself" $'A=\'it\'s; touch ran; B=\'x\'\n'
hostile "a command after a multi-line value" $'A=\'one\ntwo\'\ntouch ran\n'
hostile "a continued line" $'A=1 \\\ntouch ran\n'
hostile "export of a substitution" $'export A=$(touch ran)\n'
hostile "a here-string redirect" $'A=1 >ran\n'
hostile "an index in the name" $'A[$(touch ran)]=1\n'
hostile "a name whose value the shell evaluates" $'RANDOM=\'a[$(touch ran)]\'\n'
hostile "a backslash that ends the quote" $'A="x\\\\"; touch ran; B=""\n'
# A NUL ends a line for some readers and is dropped by bash.
rm -f "$d/ran"
printf 'A=1 #\000\n\000touch ran\n' >"$d/.env"
judged=$((judged + 1))
if block env_judge .env >/dev/null; then no "env_judge takes a .env that holds a NUL byte"; fi

fine() { # NAME CONTENT EXPRESSION WANT
  local out got
  printf '%s' "$2" >"$d/.env"
  out="$(block env_judge .env)" || no "env_judge refuses a .env that only sets values: $1: $out"
  got="$(cd "$d" && bash -c "set -eu; . ./.env; printf '%s' \"$3\"" 2>&1)"
  [ "$got" = "$4" ] || no "the case '$1' does not read back: $got"
}
fine "plain values, comments and blank lines" $'# a comment; touch ran\n\nA=1\nB=postgres://u:p@h:5432/d?sslmode=disable\nC=\n' '$A$B$C' '1postgres://u:p@h:5432/d?sslmode=disable'
fine "an IPv6 address" $'WG_ENDPOINT_HOST=2001:db8::7\n' '$WG_ENDPOINT_HOST' '2001:db8::7'
fine "single quotes round everything the shell acts on" $'A=\'a|b;$(touch ran)`x`\'\n' '$A' 'a|b;$(touch ran)`x`'
fine "an escaped quote, as sq_ writes it" $'A=\'it\'\\\'\'s\'\n' '$A' "it's"
fine "a value over two lines" $'A=\'one\ntwo=$(x)\'\nB=3\n' '$B' '3'
fine "double quotes with a variable" $'A=1\nB="x $A ${A} \\$(no) \\`no\\`"\n' '$B' 'x 1 1 $(no) `no`'
fine "a comment after a value" $'A=1 # home; touch ran\nB=\'x\'   # y\n' '$A$B' '1x'
fine "export, spaces at the end and no last newline" $'export A=1  \n  B=2' '$A$B' '12'

# The repair names what it quotes, and leaves a file the shell reads as values alone, byte for byte.
printf 'A=1 # home\nB=2  \nC="x"\n' >"$d/.env"
cp "$d/.env" "$d/before"
out="$(block repair_env_quoting .env)"
cmp -s "$d/.env" "$d/before" || no "the repair rewrites a file that already sources as values, so a comment became part of the operator's value: $(cat "$d/.env")"
printf 'A=1 # home\nSCOPES=x|sekret\n' >"$d/.env"
out="$(block repair_env_quoting .env)"
[ "$(cat "$d/.env")" = $'A=1 # home\nSCOPES=\'x|sekret\'' ] || no "the repair does not quote the one value that needs it and leave the rest: $(cat "$d/.env")"
grep -q 'SCOPES' <<<"$out" || no "the repair does not name the value it quoted: $out"
if grep -q sekret <<<"$out"; then no "the repair prints a value"; fi

# ---- 5. an address is an address ---------------------------------------------------
if grep -q '^public_address() {' <<<"$fn"; then
  for a in 203.0.113.7 0.0.0.0 255.255.255.255 2001:db8::7 ::1 2001:db8:0:0:0:0:0:7 fe80::1 2001:DB8::; do
    block public_address "$a" >/dev/null || no "public_address refuses $a, which is an address"
  done
  for a in '' 256.1.1.1 1.2.3 1.2.3.4.5 01.2.3.4 1.2.3.4x ' 1.2.3.4' $'1.2.3.4\ntouch ran' $'1.2.3.4\n' '$(touch ran)' '"$(touch ran)"' '<html>' \
    ::: 1::2::3 1:2:3:4:5:6:7 1:2:3:4:5:6:7:8:9 12345::1 g::1 :1:2:3:4:5:6:7 1:2:3:4:5:6:7: 1:2:3:4:5:6:7::8 '[::1]' ':'; do
    if block public_address "$a" >/dev/null; then no "public_address takes '$a', which is not one address"; fi
  done
  # Where the address comes from: curl's answer, then this host's own list, then loopback and a word about it.
  find_ip() { # CURL_BODY CURL_RC HOSTNAME_BODY HOSTNAME_RC
    mkdir -p "$d/bin"
    printf '#!/bin/sh\nprintf "%%s" "$CURL_BODY"\nexit %s\n' "$2" >"$d/bin/curl"
    printf '#!/bin/sh\nprintf "%%s\\n" "$HOST_BODY"\nexit %s\n' "$4" >"$d/bin/hostname"
    chmod +x "$d/bin/curl" "$d/bin/hostname"
    # shellcheck disable=SC2016
    { sed '$d' "$d/block.sh"; printf '%s\n' 'public_ip_find; printf "ip=%s\n" "$PUBLIC_IP"'; } >"$d/find.sh"
    ( cd "$d" && CURL_BODY="$1" HOST_BODY="$3" PATH="$d/bin:$PATH" bash ./find.sh ) 2>&1
  }
  is_ip() { # NAME WANT OUT
    [ "$(sed -n 's/^ip=//p' <<<"$3")" = "$2" ] || no "$1: the address is not $2: $3"
    [ "$(grep -c '' <<<"$(sed -n '/^ip=/,$p' <<<"$3")")" = 1 ] || no "$1: the address carries more than one line: $3"
  }
  is_ip "the service answers an address" 203.0.113.7 "$(find_ip 203.0.113.7 0 '192.168.1.2 ' 0)"
  is_ip "the service answers IPv6" 2001:db8::7 "$(find_ip 2001:db8::7 0 '192.168.1.2 ' 0)"
  out="$(find_ip $'203.0.113.7\ntouch ran' 0 '192.168.1.2 2001:db8::2' 0)"
  is_ip "the service answers an address and a command" 192.168.1.2 "$out"
  grep -q '^note: ' <<<"$out" || no "an answer that is not an address is dropped without a word"
  is_ip "the service answers a substitution" 192.168.1.2 "$(find_ip '"$(touch ran)"' 0 '192.168.1.2' 0)"
  is_ip "offline" 192.168.1.2 "$(find_ip '' 6 '192.168.1.2 10.0.0.1' 0)"
  is_ip "offline, the host's list starts with something else" 10.0.0.1 "$(find_ip '' 6 '$(touch ran) 10.0.0.1' 0)"
  out="$(find_ip '' 6 '' 1)"
  is_ip "offline with no hostname -I" 127.0.0.1 "$out"
  grep -q 'WG_ENDPOINT_HOST' <<<"$out" || no "with no address found nothing tells the operator to set WG_ENDPOINT_HOST: $out"
  [ ! -e "$d/ran" ] || no "finding the address ran what the service answered"
  grep -q '^public_ip_find$' install.sh || no "install.sh does not call public_ip_find"
else
  no "install.sh has no public_address(), so an outside service's answer goes into .env as it came"
fi
if grep -Eq '^PUBLIC_IP="?\$\(' install.sh; then no "install.sh takes PUBLIC_IP straight from a command's output"; fi

# A name or an address the operator gave keeps working, and nothing else passes.
if grep -q '^host_or_address() {' <<<"$fn"; then
  for a in vpn.example.com box_1 203.0.113.7 2001:db8::7 '[2001:db8::7]' fe80::1%eth0 localhost; do
    block host_or_address "$a" >/dev/null || no "host_or_address refuses $a"
  done
  for a in '' 'a b' $'a\nPostUp = x' 'a;b' "a'b" '$(x)' 'a/b' 'a"b'; do
    if block host_or_address "$a" >/dev/null; then no "host_or_address takes '$a'"; fi
  done
  python3 - <<'PY' || fail=1
import re, sys
lines = [l for l in open("install.sh").read().split("\n") if not l.lstrip().startswith("#")]
def first(rx): return next((i for i, l in enumerate(lines) if re.search(rx, l)), None)
bind, heredoc = first(r'^host_or_address "\$GATEWAY_BIND"'), first(r"^\s*cat > \.env <<EOF")
bad = 0
if heredoc is None:
    print("FAIL: install.sh writes .env in no heredoc, so what goes into it was not measured"); bad = 1
elif bind is None or bind > heredoc:
    print("FAIL: install.sh writes GATEWAY_BIND into .env as this run was given it, and nothing judged it first"); bad = 1
src = first(r"^\. \./\.env")
after = [i for i, l in enumerate(lines) if re.search(r'host_or_address "\$(\{)?(GATEWAY_BIND|WG_ENDPOINT_HOST)', l) and src is not None and i > src]
if len(after) < 2:
    print("FAIL: after .env is read, GATEWAY_BIND and WG_ENDPOINT_HOST are not both judged as an address or a name"); bad = 1
sys.exit(bad)
PY
else
  no "install.sh has no host_or_address(), so a name in .env goes into a device's config whatever it holds"
fi

# ---- 6. a value that would close the quote is refused by its writer --------------------
writers=0
for f in $(python3 - <<'PY'
import re
s = open("install.sh").read()
for m in re.finditer(r"^([a-z_]+)\(\) \{[^\n]*\n(.*?)^\}", s, re.M | re.S):
    if re.search(r"""printf "%s='%s'\\n" """, m.group(2)):
        print(m.group(1))
PY
); do
  writers=$((writers + 1))
  # shellcheck disable=SC2016
  { printf '%s\n' 'set -euo pipefail' 'note() { :; }' 'die() { printf "die: %s\n" "$*"; exit 9; }' "STACK_DIR='$d/set'"
    sed -n "/^$f() {/,/^}/p" install.sh
    printf '%s\n' 'KEY_LIMITS_SET="$1=$2"' "$f \"\$@\""; } >"$d/set.sh"
  mkdir -p "$d/set"
  for v in "x'; touch ran; '" $'x\ntouch ran'; do
    # key_limits_apply takes its lines from one variable, so a value there cannot hold a newline.
    case "$f$v" in key_limits_apply*$'\n'*) continue ;; esac
    printf 'KEEP=1\n' >"$d/set/.env"
    rm -f "$d/ran"
    bash "$d/set.sh" NAME "$v" >/dev/null 2>&1 || true
    ( cd "$d" && bash -c '. set/.env' ) >/dev/null 2>&1 || true
    [ ! -e "$d/ran" ] || no "$f writes a value that closes its own quote, and sourcing .env runs the rest"
    grep -qx 'KEEP=1' "$d/set/.env" || no "$f lost another line of .env while refusing a value"
  done
  printf 'KEEP=1\n' >"$d/set/.env"
  bash "$d/set.sh" NAME 'a b|c' >/dev/null 2>&1 || no "$f refuses an ordinary value"
  [ "$(cd "$d" && bash -c '. set/.env; printf %s "$NAME"')" = 'a b|c' ] || no "$f does not write an ordinary value back"
done
[ "$writers" -ge 4 ] || no "only $writers function(s) that write a quoted value into .env were found, so the writers were not measured"

# ---- 7. a check names a variable, it does not carry its value --------------------------
python3 - <<'PY' || fail=1
import re, sys
s = open("install.sh").read()
# What a check may expand while its string is built: the compose command and what this run counted or chose itself.
OWN = {"DC", "STACK_DIR", "NET", "BUSYBOX_IMAGE", "IDENTITY_KEYS_COUNT", "IDENTITY_openai_KEYS_COUNT"}
def words(i):
    """The shell words of the command at i, each as (quote, text), up to its end."""
    out, n = [], len(s)
    while i < n:
        c = s[i]
        if c in " \t": i += 1; continue
        if s.startswith("\\\n", i): i += 2; continue
        if c in "\n;)|&": return out
        text, dq = "", False
        while i < n and (dq or s[i] not in " \t\n;)|&"):
            c = s[i]
            if c == "'" and not dq:
                j = s.index("'", i + 1); text += "\0" * (j - i - 1); i = j + 1
            elif c == '"': dq = not dq; i += 1
            elif c == "\\": text += "\0\0"; i += 2
            else: text += c; i += 1
        out.append(text)
    return out
checks = bad = 0
for m in re.finditer(r"(?m)^[^#\n]*?\b(check|check_log) (?=[\"'])", s):
    w = words(m.end())
    if len(w) < 2: continue
    checks += 1
    line = s.count("\n", 0, m.start()) + 1
    for v in re.findall(r"\$\{?([A-Za-z_][A-Za-z0-9_]*)", w[1]):
        if v not in OWN:
            print(f"FAIL: install.sh:{line} builds a check's command with the value of ${v} in it, and the command is eval'd: name the variable there"); bad = 1
if checks < 40:
    print(f"FAIL: only {checks} check(s) were read, so what they carry was not measured"); bad = 1
sys.exit(bad)
PY
[ "$judged" -ge 20 ] || no "only $judged hostile files were judged"
rm -rf "$d"
[ "$fail" = 0 ] || exit 1
echo "OK: every literal .env default is shell-safe, a .env from v1.1.9 to v1.1.12 is repaired, and every .env is judged before it is sourced ($judged hostile files refused)."
