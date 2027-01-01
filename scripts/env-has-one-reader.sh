#!/usr/bin/env bash
#
# One reader and one writer of .env by a setting's name (CLAUDE.md invariant 109).
#
# compose takes the LAST line of a name, passes over `export` and blanks in front, and takes quotes and a
# comment off the value. Until 1.29.1 most of install.sh read the FIRST line that began with the bare name.
# With two lines for a ceiling or a firewall mode it judged one and the containers ran on the other, and a
# default was added under an `export NAME=` line of the operator's, where it won.
#
# WHAT THIS CHECKS
#   1. Every function of install.sh that reads a name from .env gives the value compose gives, over a table of
#      files. Where `docker compose config` answers (it needs no daemon), compose is asked about each file too.
#   2. Each setting that is judged before an install (RUN_BUDGET_CEILING_USD, the key limits, UNIT_BUDGETS,
#      COSTCREW_CEILING, TOKENFUSE_FIREWALL, TOKENFUSE_DLP_PII, TOKENFUSE_DLP_UNREAD) is judged on that line.
#   3. Every function that writes or drops a name leaves one line of it, or none, whatever form the old lines
#      had, and every other line as it was. A .env that cannot be read is not written over.
#   4. A default is not added beside a line the operator wrote with `export`.
#   5. Nothing else in install.sh looks a name up in .env, so the next setting cannot bring the first line back.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0
no() { echo "FAIL: $*"; fail=1; }
d="$(mktemp -d)"
trap 'rm -rf "$d"' EXIT
mkdir "$d/box"

READ="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"
[ -n "$READ" ] || { echo "FAIL: install.sh has no '# env-read:' block, so nothing was measured"; exit 1; }
whole() { sed -n "/^$1() {.*}\$/p; /^$1() {[^}]*\$/,/^}/p" install.sh; }
block() { sed -n "/^# $1: begin\$/,/^# $1: end\$/p" install.sh; }

# run CODE: in a shell of its own, over the .env of $d/box.
run() {
  env -i PATH="$PATH" HOME="$d" STACK_DIR="$d/box" READ="$READ" CODE="$1" bash -c '
    set -euo pipefail
    die() { printf "DIED: %s\n" "$*"; exit 7; }
    note() { :; }
    eval "$READ"
    cd "$STACK_DIR"
    eval "$CODE"' 2>&1
}

# ---- 1. the value compose reads -----------------------------------------------------------------------
readers="$(grep -oE '^([a-z_]+_)?env_get\(\)' install.sh | tr -d '()' | sort -u)"
[ "$(grep -c . <<<"$readers")" -ge 6 ] || no "fewer than six functions that read a name from .env were found, so they were not measured"
asked=0 cases=0 files=() wants=()
value() { # WHAT FILE WANT
  local f got
  cases=$((cases + 1)); files+=("$2"); wants+=("$3")
  printf '%s' "$2" >"$d/box/.env"
  if docker compose version >/dev/null 2>&1; then
    mkdir -p "$d/c"; cp "$d/box/.env" "$d/c/.env"
    # shellcheck disable=SC2016
    printf '%s\n' 'services: {x: {image: x, environment: {V: "${SETTING-}"}}}' >"$d/c/compose.yaml"
    if got="$(cd "$d/c" && env -i PATH="$PATH" HOME="$HOME" docker compose config --format json 2>/dev/null \
      | python3 -c 'import json,sys; sys.stdout.write(json.load(sys.stdin)["services"]["x"]["environment"]["V"])')"; then
      asked=$((asked + 1))
      [ "$got" = "$3" ] || no "$1: compose reads '$got' and this table says '$3'"
    else
      no "$1: compose does not read this file, so it is no case"
    fi
  fi
  for f in $readers; do
    got="$(run "$(whole "$f")"$'\n'"$f SETTING")"
    [ "$got" = "$3" ] || no "$1: $f reads '$got', and compose reads '$3'"
  done
}
value "one plain line"                     $'A=1\nSETTING=x\nB=2\n' x
value "no line"                            $'A=1\n' ''
value "two lines"                          $'SETTING=first\nA=1\nSETTING=last\n' last
value "two lines, the last one empty"      $'SETTING=first\nSETTING=\n' ''
value "export in front"                    $'export SETTING=x\n' x
value "a plain line, then one with export" $'SETTING=first\nexport SETTING=last\n' last
value "blanks in front"                    $'  SETTING=x\n' x
value "a tab in front of export"           $'\texport  SETTING=x\n' x
value "single quotes"                      $'SETTING=\'a b\'\n' 'a b'
value "double quotes"                      $'SETTING="a b"\n' 'a b'
value "double quotes around a quote"       $'SETTING="a \\"b\\" \'c\'"\n' "a \"b\" 'c'"
value "a # inside quotes"                  $'SETTING=\'a #b\'\n' 'a #b'
value "a comment after quotes"             $'SETTING=\'a\' # why\n' a
value "a comment after a plain value"      $'SETTING=5 # why\n' 5
value "a # with no blank before it"        $'SETTING=a#b\n' 'a#b'
value "blanks after the value"             $'SETTING=x  \n' x
value "an empty value"                     $'SETTING=\n' ''
value "an empty quoted value"              $'SETTING=\'\'\n' ''
value "lines that end in CR LF"            $'SETTING=first\r\nSETTING=\'last\'\r\n' last
value "a plain value in a file with CR LF" $'SETTING=first\r\nSETTING=last\r\n' last
value "no line break at the end"           $'A=1\nSETTING=x' x
value "a name that ends the same way"      $'MY_SETTING=no\nSETTING=x\nSETTING_B=no\n' x
value "a comment that names it"            $'SETTING=x\n# SETTING=no\n' x
value "the name inside another value"      $'SETTING=x\nA=\'one\nSETTING=no\nend\'\n' x
value "a value with = in it"               $'SETTING=k=v,w=z\n' 'k=v,w=z'
value "what compose makes of a backslash" $'SETTING="a\\tb\\\\d\\`e\\xf"\n' $'a\tb\\d\\`e\\xf'
value "a variable set above"               $'ROOT=/srv\nSETTING="${ROOT}/a"\n' /srv/a

# The same table under every awk of this machine: the box may have any of them as its awk.
awks=0
for a in mawk gawk busybox; do
  command -v "$a" >/dev/null 2>&1 || continue
  awks=$((awks + 1)); mkdir -p "$d/awk-$a"
  if [ "$a" = busybox ]; then printf '#!/bin/sh\nexec busybox awk "$@"\n' >"$d/awk-$a/awk"; chmod +x "$d/awk-$a/awk"; else ln -s "$(command -v "$a")" "$d/awk-$a/awk"; fi
  i=0
  while [ "$i" -lt "${#files[@]}" ]; do
    printf '%s' "${files[i]}" >"$d/box/.env"
    got="$(PATH="$d/awk-$a:$PATH" run 'env_get SETTING')"
    [ "$got" = "${wants[i]}" ] || no "under $a, case $((i + 1)): env_get reads '$got', and compose reads '${wants[i]}'"
    i=$((i + 1))
  done
done
[ -z "${CI:-}" ] || [ "$asked" -gt 0 ] || no "compose was not asked about the table, and CI has it"
[ -z "${CI:-}" ] || [ "$awks" -gt 0 ] || no "no awk but the one on PATH was asked, and CI has mawk"

# ---- 2. each setting is judged on the line compose reads -----------------------------------------------
judged() { # NAME BLOCK CODE GOOD BAD
  local lead out b
  b="$(block "$2")"
  [ -n "$b" ] || { no "install.sh has no '# $2:' block, so $1 was not judged"; return; }
  for lead in '' 'export ' '  '; do
    printf '%s=%s\n%s%s=%s\n' "$1" "$4" "$lead" "$1" "$5" >"$d/box/.env"
    out="$(run "$b"$'\n'"$3")" && no "$1: a good line, then '$lead$1=' with a value its service refuses, is let through"
    grep -q '^DIED: ' <<<"$out" || no "$1: the bad last line ('$lead') is not refused in words: $out"
    printf '%s=%s\n%s%s="%s"\n' "$1" "$5" "$lead" "$1" "$4" >"$d/box/.env"
    out="$(run "$b"$'\n'"$3")" || no "$1: a last line its service takes ('$lead', double quotes) is refused for the one above it: $out"
  done
}
judged RUN_BUDGET_CEILING_USD run-budget-ceiling ceiling_resolve 5 zero
judged KEY_RPS key-limits key_limits_resolve 2 -1
judged KEY_BURST key-limits key_limits_resolve 10 0
judged KEY_CONCURRENCY key-limits key_limits_resolve 8 0
judged COSTCREW_CEILING costcrew-runner costcrew_ceiling_resolve 25 -1
judged TOKENFUSE_FIREWALL firewall-mode firewall_resolve shadow shadwo
judged TOKENFUSE_DLP_PII pii-mode pii_resolve mask maks
judged TOKENFUSE_DLP_UNREAD dlp-unread dlp_unread_resolve note noet
judged UNIT_BUDGETS identity-mint 'unit_budgets_why() { [ "$1" = agents=1 ] || echo bad; }; mint_budgets_resolve' agents=1 agents
# The runner's ceiling of a box that says nothing this time is the one it has.
printf 'COSTCREW_CEILING=5\nexport COSTCREW_CEILING="25"\n' >"$d/box/.env"
# shellcheck disable=SC2016
got="$(run "$(block costcrew-runner)"$'\n''costcrew_ceiling_resolve; costcrew_ceiling_apply; printf %s "$COSTCREW_CEILING_SET"')"
[ "$got" = 25 ] || no "COSTCREW_CEILING: a run that says nothing keeps '$got', and the box ran on 25"

# The broker's secret for the typed plane is the part of TYPRYX_KEYS before its =. A value without one is no key.
lift="$(sed -n '/^if \[ -z "${TYPRYX_KEY_BARE:-}" \]; then$/,/^\[ -n "$TYPRYX_KEY_BARE" \]/p' install.sh)"
[ -n "$lift" ] || no "install.sh does not read TYPRYX_KEYS where this gate looks, so it was not measured"
printf 'TYPRYX_KEYS=old=a\nexport TYPRYX_KEYS="key=b"\n' >"$d/box/.env"
# shellcheck disable=SC2016
got="$(run "$lift"$'\n''printf %s "$TYPRYX_KEY_BARE"')"
[ "$got" = key ] || no "TYPRYX_KEYS: the broker is given '$got', and typryx checks 'key'"
printf 'TYPRYX_KEYS=nokey\n' >"$d/box/.env"
run "$lift" >/dev/null && no "TYPRYX_KEYS: a value with no = in it is given to the broker as a key"

# ---- 3. one line after a write, none after a drop ------------------------------------------------------
# The old lines in every form, and neighbours that must stay, one of them a value over three lines.
forms=$'MY_SETTING=1\nSETTING=a\n# SETTING=c\nexport SETTING="b"\n  SETTING=\'two\nlines\'\nKEEP=\'x\nSETTING=inside\ny\'\nSETTING_B=2'
rest=$'MY_SETTING=1\n# SETTING=c\nKEEP=\'x\nSETTING=inside\ny\'\nSETTING_B=2\n'
writers="$(grep -oE '^(env_set|[a-z_]+_env_set|typed_set_env)\(\)' install.sh | tr -d '()' | sort -u)"
droppers="$(grep -oE '^(env_drop|[a-z_]+_env_(forget|drop)|typed_forget_env)\(\)' install.sh | tr -d '()' | sort -u)"
[ "$(grep -c . <<<"$writers")" -ge 4 ] && [ "$(grep -c . <<<"$droppers")" -ge 5 ] \
  || no "fewer functions that write or drop a name were found than install.sh had in 1.29.0, so they were not measured"
after() { # WHAT WANT: the file, exactly
  printf '%s' "$2" >"$d/want"
  cmp -s "$d/box/.env" "$d/want" || { no "$1 leaves another file than it should:"; diff "$d/want" "$d/box/.env" | sed 's/^/      /'; }
}
for f in $writers; do
  printf '%s' "$forms" >"$d/box/.env"
  out="$(run "$(whole "$f")"$'\n'"$f SETTING new")" || no "$f stopped: $out"
  after "$f" "${rest}SETTING='new'"$'\n'
  printf 'SETTING=old\n' >"$d/box/.env"
  if out="$(run "$(whole "$f")"$'\n'"$f SETTING \"it's\"")"; then no "$f writes a value that closes its own quote"; fi
  if out="$(run "$(whole "$f")"$'\n'"$f SETTING 'ends in \\'")"; then no "$f writes a value whose last backslash takes its quote from compose"; fi
  after "$f, refusing a value," $'SETTING=old\n'
done
for f in $droppers; do
  printf '%s' "$forms" >"$d/box/.env"
  out="$(run "$(whole "$f")"$'\n'"$f SETTING")" || no "$f stopped: $out"
  after "$f" "$rest"
done
applied() { # NAME BLOCK CODE VALUE: what a run was given takes the place of every line of the name
  printf 'A=1\n%s=x\nexport %s="y"\nB=2\n' "$1" "$1" >"$d/box/.env"
  out="$(run "$(block "$2")"$'\n'"$3")" || no "$1: the value of this run was not written: $out"
  grep -vxE "$1='?$4'?" "$d/box/.env" >"$d/others"
  [ "$(cat "$d/others")" = $'A=1\nB=2' ] && [ "$(grep -c "$1=" "$d/box/.env")" = 1 ] \
    || no "$1: after a run that sets it, .env holds: $(tr '\n' ';' <"$d/box/.env")"
}
applied RUN_BUDGET_CEILING_USD run-budget-ceiling 'CEILING_SET=5; ceiling_apply' 5
applied KEY_RPS key-limits 'KEY_LIMITS_SET=KEY_RPS=3$'"'\\n'"'; key_limits_apply' 3
applied COSTCREW_CEILING costcrew-runner 'COSTCREW_CEILING_SET=25; costcrew_ceiling_apply' 25
applied TOKENFUSE_FIREWALL firewall-mode 'FIREWALL_SET=shadow; firewall_apply' shadow
applied TOKENFUSE_DLP_PII pii-mode 'PII_SET=mask; pii_apply' mask
# A .env that cannot be read stays as it is.
printf 'SECRET=1\n' >"$d/box/.env"
for f in $writers $droppers; do
  out="$(run "$(whole "$f")"$'\n''awk() { return 2; }; grep() { return 2; }; '"$f SETTING new")" && no "$f goes on when .env could not be read"
  after "$f, with a .env it could not read," $'SECRET=1\n'
done

# A write that stops half way, as on a full disk, leaves the file and no copy of it.
for f in $writers $droppers; do
  for broken in 'env_line() { [ "$1" = drop ] || return 2; printf half; return 1; }' 'mv() { return 1; }'; do
    out="$(run "$(whole "$f")"$'\n'"$broken; $f SETTING new")" && no "$f goes on when .env could not be written"
    after "$f, cut short," $'SECRET=1\n'
    [ "$(ls -A "$d/box")" = .env ] || no "$f leaves a copy of .env behind: $(ls -A "$d/box" | tr '\n' ' ')"
  done
done
chmod 640 "$d/box/.env"; run 'env_set SETTING new' >/dev/null
[ -n "$(find "$d/box/.env" -perm 640)" ] || no "a write changes the mode of .env"
chmod 600 "$d/box/.env"

# ---- 4. a default, beside what the operator wrote -------------------------------------------------------
default="$(whole add_env_default)"
[ -n "$default" ] || no "install.sh has no add_env_default, so no default was measured"
for line in 'SETTING=mine' 'export SETTING=mine' '  SETTING=mine' 'SETTING=' 'export SETTING='; do
  printf '%s\n' "$line" >"$d/box/.env"
  out="$(run "$default"$'\n''add_env_default SETTING ours')" || no "add_env_default stopped: $out"
  after "a default beside '$line'" "$line"$'\n'
done
printf 'export SETTING=mine\n' >"$d/box/.env"
out="$(run "$default"$'\n''awk() { return 2; }; add_env_default SETTING ours')" && no "add_env_default goes on when .env could not be read"
after "a default, with a .env it could not read," $'export SETTING=mine\n'
printf 'A=1' >"$d/box/.env"
out="$(run "$default"$'\n''add_env_default SETTING ours')" || no "add_env_default stopped: $out"
after "a default after a last line with no line break" $'A=1\nSETTING=ours\n'
printf '# SETTING=mine\n' >"$d/box/.env"
out="$(run "$default"$'\n''add_env_default SETTING ours')" || no "add_env_default stopped: $out"
after "a default where there is no line" $'# SETTING=mine\nSETTING=ours\n'

# ---- 5. nothing else looks a name up in .env -----------------------------------------------------------
python3 - <<'PY' || fail=1
import re, sys
text = open("install.sh").read().split("\n")
# A function that looks at .env for another reason than the value of one name, and how many of its lines do.
ALLOWED = {
    "env_keep": (2, "the one writer"), "add_env_default": (2, "adds a line where env_has found none"),
    "wg_endpoint_settle": (6, "its own marker line"), "keys_pin": (1, "several lines in one step, every form of them"),
    "keys_pins_apply": (1, "counts the lines of a pin, every form of them"), "keys_begin": (1, "the whole file"),
    "secrets_begin": (1, "the whole file"), "secrets_env_private": (1, "lists the names"),
    "secrets_swap": (1, "the whole file"), "secrets_check": (2, "the whole file"), "env_guard_check": (1, "the whole file"),
}
TOP = ("{ ( umask 077; : >>.env )", "cat > .env <<EOF", "sed -i 's/^GATEWAY_BIND")   # the first .env, and a line of advice
ENV = r'(?:\$\{?STACK_DIR\}?/|\./)?\.env\b(?![.\w/])'
TOOL = re.compile(r'(?:^|[|;&({`\s])(?:sed|grep|e?grep|awk|cut|head|tail|cat|perl|python3?|tr|sort|read|mapfile)\s.*' + ENV)
REDIRECT = re.compile(r'[<>]\s*"?' + ENV)
PATH = re.compile(r'(?:^|\s)\w+=(?:"' + ENV + r'"|' + ENV + r'(?=\s|;|$))')
SAID = re.compile(r'(?:note|die|echo|printf|say) "(?:[^"\\$]|\\.|\$(?!\())*"|printf \'[^\']*\'|\s#\s.*$')   # text for a person, with no command in it
seen, bad, fn, n = {}, 0, None, 0
while n < len(text):
    at, l = n + 1, text[n]
    while l.endswith("\\") and n + 1 < len(text):
        n += 1; l = l[:-1] + " " + text[n].strip()
    n += 1
    m = re.match(r"([a-z_0-9]+)\(\) *\{", l)
    if m: fn = m[1]
    code = l.strip()
    bare = SAID.sub(" ", code)
    hit = REDIRECT.search(bare) or PATH.search(bare) or TOOL.search(bare)
    if hit and not code.startswith("#") and not code.startswith(TOP):
        seen.setdefault(fn, []).append((at, code))
    if l == "}" or (m and l.rstrip().endswith("}")): fn = None
for f, lines in seen.items():
    if len(lines) > ALLOWED.get(f, (0,))[0]:
        for at, code in lines:
            print(f"FAIL: install.sh:{at} looks .env up by itself ({code[:90]}): env_get, env_has, env_set and env_drop do that as compose does"); bad = 1
if sum(map(len, seen.values())) < 10:
    print("FAIL: too few lines of install.sh that touch .env were found, so nothing was measured"); bad = 1
sys.exit(bad)
PY

if [ "$asked" = 0 ]; then echo "note: docker compose is not on this machine, so the table was not put to it here"; fi
[ "$fail" = 0 ] || exit 1
echo "OK: $(grep -c . <<<"$readers") reader(s) of .env give what compose gives over $cases file(s) ($asked of them asked of compose), and nothing else in install.sh looks a name up there"
