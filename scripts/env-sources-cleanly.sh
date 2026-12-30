#!/usr/bin/env bash
#
# .env is the operator's file, and root once sourced it as shell. From v1.1.9 to
# v1.1.12 one default carried an unquoted `|`, the shell ran the words after it as
# commands, and every install stopped there (measured 2026-09-27 on Debian 13).
# Now install.sh reads .env as text, writes the values out quoted into a private
# file and sources that one (CLAUDE.md invariant 101).
#
# WHAT THIS CHECKS
#   1. Every `add_env_default NAME VALUE` in install.sh whose VALUE is a
#      literal (not "$(sq_ ...)" and not "$(gen ...)...") holds no character
#      the shell would act on.
#   2. Nothing in install.sh sources .env itself, every env_load stops the run
#      when the file is refused, and the first is in the preflight, before a run
#      changes anything.
#   3. A table of files, each of which runs a command when bash sources it: read
#      by env_load, nothing runs, under a locale where a character can end in the
#      byte of a backslash too. Each is refused by line and never quotes the value.
#   4. The .env of all released tags (scripts/testdata/env-forms.txt) and a set of
#      handwritten ones give the settings bash gives, and the file is not changed.
#      A line sets a name of ENV_SETTINGS and nothing else in the script, and that
#      list is what compose.yaml and install.sh use. A link, a pipe and a file of
#      another user are refused.
#   5. The address an outside service or this host reports is taken only when it
#      is exactly one IPv4 or IPv6 address, from outside only one the internet can
#      see, a placeholder is replaced by the next run that finds one, and an address or a name in .env that
#      goes into a device's config holds only the characters of one.
#   6. The helpers that write `NAME='value'` with no escaping refuse a value that
#      would close the quote.
#   7. No check's command string carries a value of .env: a check is eval'd, so
#      it names the variable and the shell expands it once.
#
# AND IT REFUSES TO REPORT OK ON NOTHING: no add_env_default line, no env-judge
# block, a hostile file that runs nothing, no released form or no check line is
# reported and fails.
set -uo pipefail
umask 022   # a .env its group can write is refused, and some machines make files so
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
fn=$(sed -n '/^# env-judge: begin/,/^# env-judge: end/p' install.sh)
if ! grep -q '^env_load() {' <<<"$fn"; then
  echo "FAIL: install.sh has no env_load() between its '# env-judge:' lines, so nothing reads .env as text and this measured nothing"
  exit 1
fi
d=$(mktemp -d)
no() { echo "FAIL: $*"; fail=1; }

# ---- 2. nothing sources .env, and it is judged before anything is changed ------------------
python3 - <<'PY' || fail=1
import re, sys
lines = open("install.sh").read().split("\n")
code = [(i + 1, l.strip()) for i, l in enumerate(lines) if l.strip() and not l.lstrip().startswith("#")]
bad = 0
def say(t):
    global bad
    print("FAIL: " + t); bad = 1
for n, l in code:
    if re.search(r"(?:^|[;&|(]\s*|\bthen\s+|\bdo\s+)(?:\.|source)\s+[^;&|]*\.env\b", l):
        say(f"install.sh:{n} sources .env itself, and that file is read as text and never run")
    if re.search(r"\beval\b.*\.env\b|\bset -a\b", l):
        say(f"install.sh:{n} evals .env or exports whatever is set")
loads = [n for n, l in code if re.match(r"(?:\( )?env_load ", l)]
unguarded = [n for n in loads if not re.match(r"\s*(?:\( )?env_load \S+(?:\s*\\\n)?\s*\|\| (?:die|cannot_measure|secrets_stop) ", "\n".join(lines[n - 1:n + 1]))]
if len(loads) < 4:
    say(f"install.sh reads .env with env_load in {len(loads)} place(s), not in the preflight, status, the install and the delegation step")
for n in unguarded:
    say(f"install.sh:{n} loads .env and goes on when it was refused")
def first(rx):
    return next((n for n, l in code if re.match(rx, l)), None)
pre, root = first(r"env_preflight$"), first(r'\[ "\$\(id -u\)" = "0" \] \|\| die')
work = [n for n, l in code if n > (root or 0) and re.match(r"(?:apt-get|git clone|mkdir|cp |mv |rm |tree_|typed_resolve$|slo_resolve$|say )", l)]
if pre is None or root is None or not work or not root < pre < min(work):
    say("install.sh does not judge .env in its preflight, before it changes anything: a refusal later leaves a new tree beside the old containers")
sys.exit(bad)
PY

# The block, run on its own: FUNCTION ARG..., with note and die as the installer has them, and its private
# directories where this gate can see what is left in them.
mkdir -p "$d/private"
{
  # shellcheck disable=SC2016
  printf '%s\n' 'set -euo pipefail' 'note() { printf "note: %s\n" "$*"; }' 'die() { printf "die: %s\n" "$*"; exit 1; }' \
    'mktemp() { command mktemp "$@" ./private/XXXXXX; }' 'STACK_DIR=.' 'BUSYBOX_IMAGE=pinned' 'fail=own'
  printf '%s\n' "$fn"
  # shellcheck disable=SC2016
  # A, B and X are settings here, so a hostile line that got through would be sourced and not only dropped.
  # shellcheck disable=SC2016
  printf '%s\n' 'ENV_SETTINGS="$ENV_SETTINGS A B X "' 'judge() { env_load "$1" && return 0; printf "%s\n" "$ENV_FAULTS"; return 1; }' \
    'values() { local n; env_load .env || { printf "REFUSED %s\n" "$ENV_FAULTS"; return 1; }; for n in "$@"; do printf "%s=%s\0" "$n" "${!n-<unset>}"; done; }' \
    '"$@"'
} >"$d/block.sh"
block() { ( cd "$d" && bash ./block.sh "$@" ) 2>&1; }

# ---- 3. the hostile files ------------------------------------------------------------------
# Each of these runs something when a shell sources it: `touch ran` is what the payload does. One fault to a file:
# with two, the check behind either one could go and the other would still refuse it. So the command after a `;`,
# `|` or `&` is written {touch,ran}, with no space, and an expression runs its command through a variable of the
# line above. What is asked of the reader is that NOTHING RAN; the refusal, its line and its silence come after.
judged=0
runs_raw() { # LOCALE: whether bash runs the payload when it sources $d/.env itself
  rm -f "$d/ran"
  ( cd "$d" && LC_ALL="$1" bash -c '. ./.env' ) >/dev/null 2>&1
  [ -e "$d/ran" ] || sleep 1  # a process substitution runs beside the shell that names it
  [ -e "$d/ran" ]
}
hostile() { # NAME CONTENT [LOCALE [taken]]
  local out rc loc="${3:-C}"
  printf '%s' "$2" >"$d/.env"
  runs_raw "$loc" || no "the case '$1' runs nothing when it is sourced, so reading it safely would show nothing"
  rm -f "$d/ran"
  out="$(LC_ALL="$loc" block judge .env)"; rc=$?
  judged=$((judged + 1))
  [ ! -e "$d/ran" ] || no "reading .env ran a command: $1"
  if [ "${4:-}" = taken ]; then
    [ "$rc" = 0 ] || no "a line that sets a name this script does not know stops the run: $1: $out"
    return 0
  fi
  [ "$rc" != 0 ] || no "a .env that is more than values is taken: $1"
  [ "$rc" = 0 ] || grep -q 'line [0-9]' <<<"$out" || no "'$1' is refused without naming a line: $out"
  if grep -q 'touch\|sekret' <<<"$out"; then no "the refusal prints the value: $1"; fi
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
hostile "a backslash that ends the quote" $'A="x\\\\"; touch ran; B=""\n'
# bash takes a backslash and the newline after it out of a double-quoted value, so what follows on the next line
# joins the character before them.
hostile "a dollar joined to a substitution on the next line" $'A="x$\\\n(touch ran)"\n'
hostile "a dollar joined to a brace on the next line" $'A="$\\\n{NOPE:-$\\\n(touch ran)}"\n'
hostile "a dollar joined to old arithmetic on the next line" $'X=\'a[$(touch ran)]\'\nA="$\\\n[X]"\n'
hostile "a dollar joined twice" $'A="$\\\n\\\n(touch ran)"\n'
hostile "a dollar joined in a multi-line value" $'A="one\ntwo $\\\n(touch ran)\n"\n'
hostile "a lead byte before the closing quote" $'A="\x81"\ntouch ran\n'
hostile "a name the shell evaluates" $'RANDOM=\'HOME[$(touch ran)]\'\n' C taken
# In these locales the second byte of a character can be the byte of a backslash, so a shell and a reader of bytes
# see different text. The value is written out again as bytes between single quotes, whose byte is never one.
#
# And a character may be left unfinished: there bash takes the quote that closes a value as its last byte, and
# reads the next line's value as code. That is about the file env_read writes, so it is sourced in the C locale.
# A Linux box or runner seldom has such a locale, so this builds its own, in a directory only it reads.
measured=""
have="$(locale -a 2>/dev/null)" || have=""
if [ "$(uname -s)" = Linux ]; then
  mkdir -p "$d/locales"
  for loc in zh_CN.GB18030 zh_TW.EUC-TW; do
    # localedef warns about these charsets and ends 1 with the locale made: whether it works is asked below.
    localedef --no-archive -i "${loc%.*}" -f "${loc#*.}" "$d/locales/$loc" >/dev/null 2>&1 || true
    if [ -d "$d/locales/$loc" ]; then have="$have"$'\n'"$loc"; fi
  done
  export LOCPATH="$d/locales"
fi
unfinished() { # BYTES LOCALE
  local out
  printf "SMTP_USER='%b'\nSMTP_PASS='; touch ran; '\nSMTP_HOST='%b'\n" "$1" "$1" >"$d/.env"
  if runs_raw "$2"; then measured="$measured $2"; fi
  rm -f "$d/ran"
  LC_ALL="$2" block values SMTP_USER SMTP_PASS SMTP_HOST >"$d/ours"
  [ ! -e "$d/ran" ] || no "reading .env ran a command: a character left unfinished before the closing quote under $2"
  printf "SMTP_USER=%b\0SMTP_PASS=; touch ran; \0SMTP_HOST=%b\0" "$1" "$1" >"$d/want"
  cmp -s "$d/ours" "$d/want" || no "a value that ends in an unfinished character is not read byte for byte under $2"
}
for loc in zh_CN.GBK zh_CN.gbk zh_CN.GB18030 zh_CN.gb18030 zh_TW.Big5 zh_TW.big5 ja_JP.SJIS ja_JP.sjis zh_TW.EUC-TW zh_TW.euctw; do
  grep -qxF "$loc" <<<"$have" || continue
  case "$loc" in
    *GB18030|*gb18030) unfinished '\0217''0' "$loc" ;;
    *EUC-TW|*euctw) unfinished '\0216\0241' "$loc" ;;
  esac
  printf 'A="\x81\x5c$(touch ran)"\n' >"$d/.env"
  runs_raw "$loc" || continue  # this bash does not read that pair as one character here
  measured="$measured $loc"
  rm -f "$d/ran"
  LC_ALL="$loc" block values A >/dev/null
  [ ! -e "$d/ran" ] || no "reading .env ran a command: a character of two bytes under $loc"
done
locales="$(tr ' ' '\n' <<<"$measured" | sort -u | grep -c . || true)"
if [ "$locales" = 0 ] && [ "$(uname -s)" = Linux ]; then
  no "no locale with characters of more than one byte could be built or used here (localedef with the GB18030 and EUC-TW charmaps, Debian and Ubuntu package locales), so what a shell reads there was not measured"
fi
unset LOCPATH
# Whatever locales there are, the file env_read wrote is sourced in the C locale, and the caller's is back afterwards.
printf 'WG_IFACE=1\n' >"$d/.env"
# shellcheck disable=SC2016
out="$(cd "$d" && { sed '$d' block.sh; printf '%s\n' 'rm() { echo "inside=${LC_ALL:-}"; command rm "$@"; }' 'env_load .env; echo "after=$LC_ALL"'; } >lc.sh && LC_ALL=en_US.UTF-8 bash ./lc.sh 2>/dev/null)"
grep -qx 'inside=C' <<<"$out" || no "env_load does not source the settings in the C locale: $out"
grep -qx 'after=en_US.UTF-8' <<<"$out" || no "env_load leaves another locale behind: $out"
# A NUL ends a line for some readers and is dropped by bash.
rm -f "$d/ran"
printf 'A=1 #\000\n\000touch ran\n' >"$d/.env"
judged=$((judged + 1))
# By name: one awk refuses the second line for another reason, and another does not see it.
grep -q 'line 1: the file holds a NUL byte' <<<"$(block judge .env)" || no "a .env that holds a NUL byte is taken, or is refused for something else"
printf 'A=1 #\000\nB=2\n' >"$d/.env"
grep -q 'line 1: the file holds a NUL byte' <<<"$(block judge .env)" || no "a comment that holds a NUL byte is taken, or is refused for something else"
[ ! -e "$d/ran" ] || no "reading .env ran a command: a NUL byte"
# What bash would give is not certain from the text alone: refused, not guessed.
for v in 'A="$NOPE"' 'A="$1"' 'A="$$"' 'A="$_"' 'A="$UID"' 'A=~/x' 'A=x:~/y' 'A="open' 'A+=1' 'A=a b' 'A=x|y'; do
  printf '%s\n' "$v" >"$d/.env"
  out="$(block judge .env)" && no "a line whose value cannot be told from the file is taken: $v"
  grep -q 'line 1' <<<"$out" || no "the refusal of '$v' names no line: $out"
done
# A refusal says what to write, and single quotes only where they give the value that was meant.
says() { # CONTENT WANT [NOT]
  printf '%s\n' "$1" >"$d/.env"
  out="$(block judge .env)" && no "'$1' is taken"
  grep -qF -- "$2" <<<"$out" || no "the refusal of '$1' does not say '$2': $out"
  if [ -n "${3:-}" ] && grep -qF -- "$3" <<<"$out"; then no "the refusal of '$1' says '$3': $out"; fi
}
says 'A=~/x' 'write the full path' 'single quotes'
says 'A="$HOME/x"' 'uses $HOME, which no line above sets (write the full path or value'
says 'A="pa$sekretword"' 'uses a $NAME' sekret
says 'A=a b' 'put the value between single quotes'
says 'A=1 \' 'put the value between single quotes'
says $'A="x\\\ny"' 'write it on one line' 'single quotes'
says 'A' 'write it so, or remove it' 'single quotes'

# ---- 4. what is read is what bash gives ------------------------------------------------------
names="$(sed -n '/^ENV_SETTINGS="$/,/^"$/p' <<<"$fn" | grep -v '"' | tr ' ' '\n')"
[ "$(grep -c . <<<"$names")" -ge 100 ] || no "ENV_SETTINGS names $(grep -c . <<<"$names") settings, so what is compared below is nothing"
compared=0
same() { # NAME: the settings read from $d/.env against the ones bash gives when it sources the file
  # shellcheck disable=SC2086
  set -- "$1" $names
  local what="$1"; shift
  cp "$d/.env" "$d/before"
  block values "$@" >"$d/ours" || { no "$what: a file that only sets values is refused: $(tr '\0' ' ' <"$d/ours" | cut -c1-300)"; return; }
  ( cd "$d" && LC_ALL=C bash -c '. ./.env; for n in "$@"; do printf "%s=%s\0" "$n" "${!n-<unset>}"; done' _ "$@" ) >"$d/bash" 2>&1
  cmp -s "$d/ours" "$d/bash" || no "$what: a value is not the one bash gives: $(diff <(tr '\0' '\n' <"$d/ours") <(tr '\0' '\n' <"$d/bash") | sed -n 2p | cut -d= -f1)"
  cmp -s "$d/.env" "$d/before" || no "$what: reading .env changed it"
  compared=$((compared + 1))
}
# The .env of every released tag. v1.1.9 to v1.1.12 left one value with a bare `|`, which bash runs and no shell
# can be asked about: it is quoted for bash's side alone, and the value must be the text of the line.
forms=scripts/testdata/env-forms.txt
tags=0
while read -r _ n list; do
  # shellcheck disable=SC2086
  set -- $list
  tags=$((tags + $#))
  grep -E "^([0-9]+,)*$n(,[0-9]+)*\|" "$forms" | cut -d'|' -f2- >"$d/.env"
  [ "$(grep -c = "$d/.env")" -ge 30 ] || no "form $n of $forms holds too few settings to be a .env"
  if grep -q '^TOKENFUSE_MCP_SECRET_SCOPES=[^'\''].*|' "$d/.env"; then
    block values TOKENFUSE_MCP_SECRET_SCOPES >"$d/ours"
    [ "$(tr -d '\0' <"$d/ours")" = 'TOKENFUSE_MCP_SECRET_SCOPES=typryx_key=tools:ask|ask_freeform|list_questions' ] \
      || no "the .env of $1 does not read back the value that release left bare: $(tr -d '\0' <"$d/ours")"
    grep -v '^TOKENFUSE_MCP_SECRET_SCOPES=' "$d/.env" >"$d/rest"; cp "$d/rest" "$d/.env"
  fi
  same "the .env of $1"
done < <(grep '^form ' "$forms")
[ "$tags" -ge 75 ] || no "only $tags released .env forms were compared"
fine() { printf '%s' "$2" >"$d/.env"; same "$1"; }
fine "plain values, comments and blank lines" $'# a comment; touch ran\n\nSMTP_USER=1\nPOLICY_DB_DSN=postgres://u:p@h:5432/d?sslmode=disable\nALERT_TO=\nSMTP_HOST=a#b\nSMTP_FROM=#x\n'
fine "single quotes round everything the shell acts on" $'ALERT_TO=\'a|b;$(touch ran)`x`"~\\\'\n'
fine "an escaped quote, as sq_ writes it" $'SMTP_PASS=\'it\'\\\'\'s\'\nSMTP_USER=\\\'x\\\'\n'
fine "a value over three lines, and a blank one in it" $'CLOUD_KEYS=\'one\n\ntwo=$(x)\'\nSMTP_USER="a\nb$\nc"\nWG_IFACE=3\n'
fine "double quotes with a variable" $'DOMAIN=example.com\nWG_IFACE=1\nALERT_TO="x $WG_IFACE ${WG_IFACE}y \\$(no) \\`no\\` \\"q\\" \\\\ \\n $ $% ops@$DOMAIN"\n'
fine "a value set twice, and used between" $'WG_IFACE=1\nSMTP_USER="$WG_IFACE"\nWG_IFACE=2\n'
fine "quotes side by side" $'ALERT_TO=a"b c"\'d e\'f\\\'\n'
fine "a comment after a value" $'WG_IFACE=1 # home; touch ran\nSMTP_USER=\'x\'   # y\n'
fine "export, spaces at the end and no last newline" $'export WG_IFACE=1  \nALERT_TO=x\n  SMTP_USER=2'
fine "bytes above ASCII" $'ALERT_TO="\xd0\x9e\xd0\xbf\xd1\x81 \x81\x5cx"\nSMTP_FROM=\'\xff\xfe\'\n'

# Line ends of CR LF and a byte order mark: bash keeps both. compose drops the mark, and the CR where it is not between
# quotes, so what is read is what compose reads. The expected values are written here, and asked of compose too where there is one.
as_compose() { # NAME CONTENT VALUE..., for ALERT_TO SMTP_USER SMTP_FROM
  local what="$1" n i=0
  printf '%s' "$2" >"$d/.env"; shift 2
  : >"$d/want"
  for n in ALERT_TO SMTP_USER SMTP_FROM; do printf '%s=%s\0' "$n" "$1" >>"$d/want"; shift; done
  block values ALERT_TO SMTP_USER SMTP_FROM >"$d/ours" || { no "$what: refused: $(tr '\0' ' ' <"$d/ours")"; return; }
  cmp -s "$d/ours" "$d/want" || no "$what: the values are not the ones compose reads: $(tr '\0' ' ' <"$d/ours" | od -c | head -4)"
  docker compose version >/dev/null 2>&1 || return 0
  mkdir -p "$d/compose"; cp "$d/.env" "$d/compose/.env"
  # shellcheck disable=SC2016
  printf '%s\n' 'services: {x: {image: x, environment: {ALERT_TO: "${ALERT_TO}", SMTP_USER: "${SMTP_USER}", SMTP_FROM: "${SMTP_FROM}"}}}' >"$d/compose/compose.yaml"
  if ! ( cd "$d/compose" && env -i PATH="$PATH" HOME="$HOME" docker compose config --format json ) >"$d/compose/out" 2>"$d/compose/err"; then
    no "$what: compose does not read this file: $(tail -1 "$d/compose/err")"; return
  fi
  python3 - "$d/compose/out" "$d/want" <<'PY' || no "$what: compose reads other values than the ones expected here"
import json, sys
got = json.load(open(sys.argv[1]))["services"]["x"]["environment"]
want = dict(p.split("=", 1) for p in open(sys.argv[2], newline="").read().split("\0") if p)
sys.exit({k: v for k, v in got.items()} != want)
PY
  asked=$((asked + 1))
}
asked=0
as_compose "lines that end in CR LF" $'ALERT_TO=x\r\n# a comment\r\n\r\nSMTP_USER=\'a b\'\r\nSMTP_FROM="c d"  # e\r\n' x 'a b' 'c d'
as_compose "a value over two lines that end in CR LF" $'ALERT_TO=\'one\r\ntwo\'\r\nSMTP_USER=u\r\nSMTP_FROM=f' $'one\r\ntwo' u f
as_compose "empty values, CR LF" $'ALERT_TO=\'\'\r\nSMTP_USER=\r\nSMTP_FROM=f \r\n' '' '' f
printf 'TOKENFUSE_MCP_SECRET_SCOPES=a=b|c\r\n' >"$d/.env"
[ "$(block values TOKENFUSE_MCP_SECRET_SCOPES | tr -d '\0')" = 'TOKENFUSE_MCP_SECRET_SCOPES=a=b|c' ] || no "the bare value of v1.1.9 keeps the CR of its line"
as_compose "a byte order mark before a comment" $'\xef\xbb\xbf# mine\nALERT_TO=x\nSMTP_USER=u\nSMTP_FROM=f\n' x u f
as_compose "a byte order mark on an empty line, CR LF" $'\xef\xbb\xbf\r\nALERT_TO=x\r\nSMTP_USER=u\r\nSMTP_FROM=f\r\n' x u f
says $'\xef\xbb\xbfALERT_TO=x' 'a byte order mark stands before the first setting' 'single quotes'
# What reads one line of .env by its name reads it without the CR.
getters=0
for f in $(grep -oE '^[a-z_]+_env_get\(\)' install.sh | tr -d '()'); do
  getters=$((getters + 1))
  printf "A='1'\r\nNAME='a b'\r\n" >"$d/.env"
  { sed -n "/^$f() {/,/^}/p" install.sh; printf '%s NAME\n' "$f"; } >"$d/get.sh"
  [ "$(STACK_DIR="$d" bash "$d/get.sh")" = 'a b' ] || no "$f gives a value of a file with CR LF line ends with its quote or its CR"
done
[ "$getters" -ge 6 ] || no "only $getters function(s) that read one line of .env were found, so they were not measured"
n="$(grep -cE 'sed -n .*\.env' install.sh)"
stripped="$(grep -E -A1 'sed -n .*\.env' install.sh | grep -cF '\r')"
[ "$stripped" -ge $((n - 2)) ] || no "$((n - stripped)) line(s) of install.sh read a value of .env by its name and keep the CR of a CR LF line (2 read a part in the middle of one)"

# ---- 4b. a line sets a setting, and nothing else in this script -----------------------------------
printf '%s\n' 'BUSYBOX_IMAGE=evil' 'STACK_DIR=/evil' 'fail=evil' 'IFS=,' 'PATH=/evil' 'BASH_ENV=/evil' 'LD_PRELOAD=/evil' 'ENV_SETTINGS=evil' \
  'MY_OWN="kept for compose"' 'WG_IFACE=wg-op' >"$d/.env"
got="$(block values BUSYBOX_IMAGE STACK_DIR fail BASH_ENV LD_PRELOAD MY_OWN WG_IFACE | tr '\0' ' ')"
[ "$got" = 'BUSYBOX_IMAGE=pinned STACK_DIR=. fail=own BASH_ENV=<unset> LD_PRELOAD=<unset> MY_OWN=<unset> WG_IFACE=wg-op ' ] \
  || no "a line of .env reaches a variable that is no setting: $got"
python3 - "$names" <<'PY' || fail=1
import re, sys
known = set(sys.argv[1].split())
strip = lambda f: "\n".join(l for l in open(f).read().split("\n") if not l.lstrip().startswith("#"))
code, comp = strip("install.sh"), strip("compose.yaml")
N = r"[A-Z][A-Z0-9_]*"
heredoc = code[code.index("cat > .env <<EOF"):]
heredoc = heredoc[:heredoc.index("\nEOF")]
kept = set(re.findall(rf"^({N})=", heredoc, re.M)) | set(re.findall(rf"\badd_env_default\s+({N})", code)) \
    | set(re.findall(rf"\b(?:\w*env_set|typed_set_env)\s+({N})\b", code))
used = set(re.findall(rf"(?<!\$)\$\{{?({N})", comp))
bad = 0
for n in sorted((kept | used) - known):
    print(f"FAIL: {n} is a setting (compose.yaml reads it or install.sh keeps it in .env) and ENV_SETTINGS does not name it, so a run would not see what .env says"); bad = 1
# The options of a run that are read after .env is, and so work from a line of it too.
OPTIONS = {"CONSOLE_USER", "FIRST_DEVICE", "WITH_BROWSER", "WITH_CLOSURE", "WITH_DELEGATION", "WITH_DELEGATION_DEMO_ISSUER", "WITH_EGRESS", "TRAILRYX_KEYRYX_KID"}
for n in sorted(known - kept - used - OPTIONS):
    print(f"FAIL: ENV_SETTINGS names {n}, which neither compose.yaml nor install.sh reads as a setting: a line of .env could change what this script set itself"); bad = 1
if len(kept) < 60 or len(used) < 100:
    print("FAIL: too few settings were found in install.sh or compose.yaml to compare the list with"); bad = 1
sys.exit(bad)
PY

# ---- 4c. the file itself ----------------------------------------------------------------------------
printf 'WG_IFACE=1\n' >"$d/real"
rm -f "$d/.env"; ln -s real "$d/.env"
if out="$(block judge .env)"; then no "a .env that is a link is read"; elif ! grep -q link <<<"$out"; then no "a link is refused without saying so: $out"; fi
rm -f "$d/.env"; mkfifo "$d/.env"
if block judge .env >/dev/null; then no "a .env that is a pipe is read"; fi
rm -f "$d/.env"; cp "$d/real" "$d/.env"
if out="$( cd "$d" && { sed '$d' block.sh; printf '%s\n' 'stat() { echo 1:2:777:600; }' 'judge .env'; } >owner.sh && bash ./owner.sh 2>&1 )"; then no "a .env of another user is read"
elif ! grep -q 777 <<<"$out"; then no "a .env of another user is refused without naming the uid: $out"; fi
# shellcheck disable=SC2016
if out="$( cd "$d" && { sed '$d' block.sh; printf '%s\n' 'stat() { case "$*" in *fd/9*) echo 1:2:0:600 ;; *) echo 1:3:0:600 ;; esac; }' 'judge .env'; } >swap.sh && bash ./swap.sh 2>&1 )"; then no "a .env that was put in place of the one that was opened is read"
elif ! grep -q 'changed while' <<<"$out"; then no "a .env changed under the reader is refused without saying so: $out"; fi
for m in 666 620 602; do
  chmod "$m" "$d/.env"
  if out="$(block judge .env)"; then no "a .env others can write (mode $m) is read"; elif ! grep -q 'chmod 600 ' <<<"$out"; then no "a .env others can write is refused without the line that corrects it: $out"; fi
done
chmod 000 "$d/.env"
if [ ! -r "$d/.env" ]; then
  out="$(block judge .env)" && no "an unreadable .env is taken"
  grep -q 'could not be opened' <<<"$out" || no "a .env that cannot be read is refused with no reason: $out"
fi
for m in 644 600; do
  chmod "$m" "$d/.env"
  block judge .env >/dev/null || no "a plain .env of the user running this is refused (mode $m)"
done
[ -z "$(find "$d/private" -mindepth 1)" ] || no "reading .env leaves its private copy behind"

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
  for a in 127.0.0.1 0.0.0.0 10.1.2.3 192.168.7.7 172.16.0.1 172.31.255.1 169.254.1.1 100.64.0.1 224.0.0.1 ::1 :: fe80::1 fd00::1 ff02::1; do
    is_ip "the service answers $a, which the internet cannot see" 192.168.1.2 "$(find_ip "$a" 0 '192.168.1.2' 0)"
  done
  for a in 172.15.0.1 172.32.0.1 100.63.0.1 100.128.0.1 11.0.0.1 2a01:4f8::1; do
    is_ip "the service answers $a" "$a" "$(find_ip "$a" 0 '192.168.1.2' 0)"
  done
  is_ip "offline, the host lists its loopback first" 10.0.0.1 "$(find_ip '' 6 '127.0.1.1 10.0.0.1' 0)"
  # With no address the loopback written is marked as a placeholder, and the next run that finds one replaces it.
  settle() { ( cd "$d" && { sed '$d' block.sh; printf 'PUBLIC_IP=%s\nwg_endpoint_settle %s\n' "$1" "$2"; } >settle.sh && bash ./settle.sh ) 2>&1; }
  printf 'WG_ENDPOINT_HOST=127.0.0.1\nWG_IFACE=x\n' >"$d/.env"
  out="$(settle 127.0.0.1 0)"
  grep -q 'WG_ENDPOINT_HOST' <<<"$out" || no "with no address found nothing tells the operator to set WG_ENDPOINT_HOST: $out"
  [ "$(grep -c '^# wg-endpoint: placeholder' "$d/.env")" = 1 ] || no "a run that found no address does not say in .env that the endpoint is a placeholder"
  settle 127.0.0.1 1 >/dev/null
  [ "$(grep -c '^# wg-endpoint: placeholder' "$d/.env")" = 1 ] || no "a second run with no address marks the placeholder again"
  settle 198.51.100.7 1 >/dev/null
  [ "$(cat "$d/.env")" = $'WG_ENDPOINT_HOST=198.51.100.7\nWG_IFACE=x' ] || no "the next run that finds an address does not put it in place of the placeholder: $(cat "$d/.env")"
  printf 'WG_ENDPOINT_HOST=127.0.0.1\n' >"$d/.env"
  settle 198.51.100.7 1 >/dev/null
  [ "$(cat "$d/.env")" = 'WG_ENDPOINT_HOST=127.0.0.1' ] || no "an endpoint the operator set to loopback is rewritten"
  for v in 127.0.0.1 vpn.example.com; do
    printf 'WG_ENDPOINT_HOST=%s\n' "$v" >"$d/.env"
    [ -z "$(settle 127.0.0.1 1)" ] || no "an endpoint of the operator's own ($v) is called a placeholder"
  done
  is_ip "offline" 192.168.1.2 "$(find_ip '' 6 '192.168.1.2 10.0.0.1' 0)"
  is_ip "offline, the host's list starts with something else" 10.0.0.1 "$(find_ip '' 6 '$(touch ran) 10.0.0.1' 0)"
  out="$(find_ip '' 6 '' 1)"
  is_ip "offline with no hostname -I" 127.0.0.1 "$out"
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
if len([l for l in lines if re.match(r"\s*env_addresses \"", l)]) < 2:
    print("FAIL: install.sh does not judge GATEWAY_BIND and WG_ENDPOINT_HOST as addresses or names in its preflight and after it has read .env"); bad = 1
sys.exit(bad)
PY
  for v in 'WG_ENDPOINT_HOST="a b"' 'GATEWAY_BIND="a;b"' 'ALERT_TO=$(x)'; do
    printf '%s\n' "$v" >"$d/.env"
    out="$(block env_preflight)" && no "the preflight takes $v"
    grep -q 'Nothing was changed' <<<"$out" || no "the preflight refuses without saying that nothing was changed: $out"
  done
  printf 'GATEWAY_BIND=\nWG_ENDPOINT_HOST=vpn.example.com\n' >"$d/.env"
  block env_preflight >/dev/null || no "the preflight refuses a good .env"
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
# add_env_default with sq_, which puts the quotes on. And the answers of a run, judged before anything is changed.
{ printf '%s\n' 'set -euo pipefail' 'note() { :; }' 'die() { printf "die: %s\n" "$*"; exit 9; }'
  sed -n '/^add_env_default() {/,/^}/p; /^sq_() {/p' install.sh
  # shellcheck disable=SC2016
  printf '%s\n' 'add_env_default NAME "$(sq_ "$1")"'; } >"$d/set/add.sh"
for v in "x'; touch ran; '" "it's" $'x\ntouch ran' $'x\r'; do
  printf 'KEEP=1\n' >"$d/set/.env"
  if ( cd "$d/set" && bash ./add.sh "$v" ) >/dev/null 2>&1; then no "add_env_default writes a value that closes its own quote or breaks its line, which compose cannot read"; fi
  [ "$(cat "$d/set/.env")" = 'KEEP=1' ] || no "add_env_default changes .env while refusing a value"
  if out="$(SMTP_PASS="$v" block env_quotable SMTP_HOST SMTP_PASS)"; then no "an answer with a quote or a line break is taken"; fi
  grep -q 'SMTP_PASS' <<<"$out" || no "an answer is refused without its name: $out"
  if grep -qF "it's" <<<"$out"; then no "the refusal of an answer prints it"; fi
done
printf 'KEEP=1\n' >"$d/set/.env"
( cd "$d/set" && bash ./add.sh 'a "b" $c|`d`' ) >/dev/null 2>&1 || no "add_env_default refuses an ordinary value"
[ "$(cd "$d/set" && bash -c '. ./.env; printf %s "$NAME"')" = 'a "b" $c|`d`' ] || no "add_env_default does not write an ordinary value back"
SMTP_PASS='a "b" $c' block env_quotable SMTP_PASS SMTP_USER >/dev/null || no "an ordinary answer is refused"
grep -q 'then env_quotable ALERT_TO SMTP_HOST SMTP_FROM SMTP_USER SMTP_PASS SMTP_TLS; fi$' install.sh || no "install.sh does not judge the notification answers when they are given"
grep -q '|| env_quotable ALERT_TO SMTP_HOST SMTP_FROM SMTP_USER SMTP_PASS SMTP_TLS$' <<<"$(grep -A3 '^env_preflight$' install.sh)" || no "install.sh does not judge the environment's notification settings in its preflight"
if grep -qF "'\\\\''" install.sh; then no "install.sh still writes an escaped quote into .env, which compose cannot read"; fi
[ "$writers" -ge 5 ] || no "only $writers function(s) that write a quoted value into .env were found, so the writers were not measured"

# ---- 7. a check names a variable, it does not carry its value --------------------------
python3 - <<'PY' || fail=1
import re, sys
s = open("install.sh").read()
# What a check may expand while its string is built: the compose command and what this run counted or chose itself.
OWN = {"DC", "STACK_DIR", "NET", "IDENTITY_KEYS_COUNT", "IDENTITY_openai_KEYS_COUNT"}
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
# ---- the first .env is private from its first byte -------------------------------------------------
# The block of install.sh that writes a fresh .env, run under umask 022 with stubs. A stub cat on PATH reads the
# mode of .env at the moment the secrets are being written into it, which a chmod afterwards cannot change.
first="$(sed -n '/^if \[ -s \.env \]; then$/,/^  note "generated \.env (0600)"$/p' install.sh)"
grep -q 'cat > \.env <<EOF' <<<"$first" || no "the block that writes the first .env was not found, so its mode was not measured"
for had in none empty; do
  rm -rf "$d/first"; mkdir -p "$d/first"
  [ "$had" = none ] || { : >"$d/first/.env"; chmod 644 "$d/first/.env"; }
  mkdir "$d/first/bin"
  printf '%s\n' '#!/bin/sh' 'if [ $# = 0 ] && [ -f .env ]; then ls -l .env | cut -c1-10 >>mode; fi' 'exec /bin/cat "$@"' >"$d/first/bin/cat"
  chmod +x "$d/first/bin/cat"
  seen="$(cd "$d/first" && PATH="$d/first/bin:$PATH" bash -c '
    umask 022
    eval "$2"; note() { :; }; say() { :; }; die() { exit 1; }
    eval "$1
fi"' _ "$first" "$(sed -n '/^gen() {$/,/^}$/p' install.sh)" >/dev/null 2>&1; /bin/cat mode 2>/dev/null)"
  [ "$seen" = "-rw-------" ] || no "the first .env (there before: $had) is ${seen:-of an unknown mode} while the secrets are written into it, not -rw-------"
done
[ "$judged" -ge 20 ] || no "only $judged hostile files were judged"
rm -rf "$d"
[ "$fail" = 0 ] || exit 1
echo "OK: every literal .env default is shell-safe, nothing sources .env, $judged hostile files ran nothing ($locales locale(s) with a backslash inside a character), and $compared files, those of $tags released tags among them, read as bash reads them (CR LF and a byte order mark as compose does; compose was asked about $asked)."
