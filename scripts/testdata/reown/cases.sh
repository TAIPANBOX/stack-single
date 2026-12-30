#!/bin/sh
# The re-own of init-volumes, run as a box runs it (CLAUDE.md invariant 49, check H of
# scripts/volumes-are-reowned.sh). Two runs of the same cases: in the pinned busybox, as root with the one-shot's own
# capabilities, where chown is real; and on any machine over owners.py, a book of who owns what, where it is not.
#   R      what stands before /vol ("" in the container)
#   BODY   init-volumes' command, its /vol already behind R
#   MODEL  owners.py, or empty for the real thing
#   T      a scratch directory of this run
set -u
V="$R/vol"
bad=0
no() { echo "FAIL $*"; bad=1; }
cat >"$T/lib" <<'LIB'
who() { if [ -n "$MODEL" ]; then python3 "$MODEL" who "$1"; else stat -c %u:%g "$1"; fi; }
give() { if [ -n "$MODEL" ]; then python3 "$MODEL" chown "$@"; else command chown "$@"; fi; }
look() {
  if [ -n "$MODEL" ]; then case " $* " in *" -user "*) python3 "$MODEL" find "$@"; return ;; esac; fi
  command find "$@"
}
LIB
. "$T/lib"
# What the body runs under: every chown is written down, and the run can be cut at one, or a folder swapped or
# removed between the look at it and the step into it.
cat >"$T/pre" <<'PRE'
. "$T/lib"
chown() {
  printf '%s\n' "$*" >>"$T/log"
  if [ -n "${CUT:-}" ] && [ "$(wc -l <"$T/log")" -ge "$CUT" ]; then exit 9; fi
  give "$@"
}
find() {
  case "$*" in *"-exec chmod"*)
    who "$V/events/wardryx-policy-archive" >>"$T/hands"
    command find "$V/events/wardryx-policy-archive" -maxdepth 0 "(" -perm -0020 -o -perm -0002 ")" -print >>"$T/open" ;;
  esac
  look "$@"
}
cd() {
  for last; do :; done
  if [ "$last" = "./${SWAP:-none}" ] && [ -d "$last" ] && [ ! -L "$last" ]; then mv "$last" ./moved; ln -s "$V/keyryx/victim" "$last"; fi
  if [ "$last" = "./${GONE:-none}" ]; then rm -rf "$last"; fi
  command cd "$@"
}
PRE
body() { # FILE [VAR=VALUE...]: one run of it, as compose runs it
  f="$1"; shift
  : >"$T/log"; : >"$T/hands"; : >"$T/open"
  { cat "$T/pre"; cat "$f"; } >"$T/run"
  env V="$V" T="$T" MODEL="$MODEL" "$@" sh -eu "$T/run" >"$T/out" 2>&1
}
fresh() { # a box before its first start, with what the image or an earlier release left in two volumes
  rm -rf "$V"; [ -z "$MODEL" ] || rm -f "$OWNERS"
  for v in $(grep -o '/vol/[A-Za-z0-9_-]*' "$BODY" | sort -u); do mkdir -p "$V/${v#/vol/}"; done
  mkdir -p "$V/traces/day 1/deep" "$V/traces/.old" "$V/traces/gateway-openai" "$V/keyryx/victim"
  for f in journal "day 1/deep/x" .old/y ..z gateway-openai/t; do echo x >"$V/traces/$f"; done
  echo key >"$V/keyryx/victim/key"
}
own_lines() { sed -n 's#^ *\(mkdir -p [^;]*; \)\{0,1\}own \([0-9][^;]*\).*#\2#p' "$BODY"; }
right() { # WHEN: every file of every volume belongs to whom its line says
  lines=0
  own_lines >"$T/lines"
  while read -r o d names; do
    lines=$((lines + 1))
    set --
    for n in $names; do set -- "$@" -path "$d/$n" -prune -o; done
    case "$o" in *:*) g="${o#*:}" ;; *) g="" ;; esac
    if [ -n "$g" ]; then set -- "$@" "(" ! -user "${o%%:*}" -o ! -group "$g" ")" -print; else set -- "$@" ! -user "$o" -print; fi
    left="$(look "$d" "$@")" || no "${WHEN}: who owns what in $d could not be read"
    [ -z "$left" ] || no "${WHEN}: $(echo "$left" | sed -n 1p | sed "s#^$R##") does not belong to $o"
  done <"$T/lines"
  [ "$lines" -ge 15 ] || no "only $lines own line(s) were read, so who owns what was not measured"
}
right_after() { WHEN="$1"; right; }

fresh
body "$BODY" || no "first start: the one-shot ends non-zero: $(tail -1 "$T/out")"
right_after "after a first start"

body "$BODY" || no "re-install: the one-shot ends non-zero: $(tail -1 "$T/out")"
right_after "after a re-install"
walked="$(grep -cE '(^| )-[a-zA-Z]*R| \./| \.$' "$T/log" || true)"
[ "$walked" = 0 ] || no "an ordinary re-install walks a volume and gives $walked name(s) away again: $(grep -E '(^| )-[a-zA-Z]*R| \./| \.$' "$T/log" | sed -n 1p | sed "s#$R/vol#/vol#")"

# One file inside with the owner of an earlier release, the top right: 1.1.35 to 1.3.1 on forge (invariant 49).
give -h 10001:10001 "$V/traces/day 1/deep/x"
body "$BODY" || no "an old file: the one-shot ends non-zero: $(tail -1 "$T/out")"
right_after "with one old file deep inside and the top right"

# A changed uid: everything has the old one, a link to another volume lies in the tree.
old() { for p in . journal "day 1" "day 1/deep" "day 1/deep/x" .old .old/y ..z; do give -h 10001:10001 "$V/traces/$p"; done; }
vic="$(who "$V/keyryx/victim")"; key="$(who "$V/keyryx/victim/key")"
unmoved() { if [ "$(who "$V/keyryx/victim")" != "$vic" ] || [ "$(who "$V/keyryx/victim/key")" != "$key" ]; then no "$1: a folder of another volume was given away"; fi; }
old
ln -s "$V/keyryx/victim" "$V/traces/link"; give -h 10001:10001 "$V/traces/link"
body "$BODY" || no "a changed uid: the one-shot ends non-zero: $(tail -1 "$T/out")"
right_after "after a changed uid"
unmoved "a changed uid with a link in the tree"

# Cut at every chown of the walk, and run again.
{ sed '/^ *mkdir -p/,$d' "$BODY"; grep '^ *own [0-9:]* [^ ]*/vol/traces' "$BODY"; } >"$T/short"
old; give -h 10001:10001 "$V/traces/gateway-openai/t"
body "$T/short" || no "the short body ends non-zero: $(tail -1 "$T/out")"
calls="$(wc -l <"$T/log" | tr -d ' ')"
[ "$calls" -ge 9 ] || no "the walk made $calls chown(s), so a cut one was not measured"
k=1
while [ "$k" -le "$calls" ]; do
  old; give -h 10001:10001 "$V/traces/gateway-openai/t"
  if body "$T/short" CUT="$k"; then no "a run cut at chown $k ends 0"; fi
  body "$T/short" || no "the run after one cut at chown $k ends non-zero: $(tail -1 "$T/out")"
  right_after "after a run cut at chown $k and one more"
  k=$((k + 1))
done

# The owner of the tree swaps a folder for a link to another volume between the look at it and the step into it.
old
if body "$BODY" SWAP="day 1"; then no "a folder swapped for a link during the walk: the one-shot ends 0"; fi
unmoved "a folder swapped for a link during the walk"
grep -q 'is not the folder that was there' "$T/out" || no "a swapped folder is not explained: $(tail -1 "$T/out")"
body "$BODY" || no "the run after a swap ends non-zero: $(tail -1 "$T/out")"
right_after "after a swapped folder and one more run"
unmoved "the run after a swap"

# A folder the running service removes during the walk is nobody's fault.
old
body "$BODY" GONE=".old" || no "a folder that went away during the walk stops the one-shot: $(tail -1 "$T/out")"
right_after "after a folder went away during the walk"

# An old version in the policy archive: readable to the group, and nobody but root can swap a name while it is made so.
a="$V/events/wardryx-policy-archive"
echo v >"$a/0123.json"; chmod 0600 "$a/0123.json"; give 20001:10001 "$a/0123.json"
chmod 0770 "$a" # wardryx owned the folder, so its mode was wardryx's to set, and it runs in the folder's group
body "$BODY" || no "an old archive version: the one-shot ends non-zero: $(tail -1 "$T/out")"
[ -n "$(command find "$a/0123.json" -perm 0640)" ] || no "a version an earlier wardryx wrote stays unreadable to the console"
[ -s "$T/hands" ] || no "no mode was set in the archive, so whose folder it was then was not measured"
if grep -v '^0:' "$T/hands" >/dev/null; then no "the archive's modes are set while its folder is wardryx's, and chmod follows a link put in a file's place"; fi
[ ! -s "$T/open" ] || no "the archive's modes are set while its group can write the folder, and wardryx is in that group"
[ "$(who "$a")" = 20001:10001 ] || no "the archive's folder is left with $(who "$a"), so wardryx cannot write a version"
body "$BODY" && [ ! -s "$T/hands" ] || no "a re-install sets the modes of an archive that has them"

[ "$bad" = 0 ] && echo "cases ok"
exit "$bad"
