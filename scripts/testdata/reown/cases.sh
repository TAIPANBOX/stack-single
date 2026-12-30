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
# removed between the look at it and the step into it, or carried away while root is in it. BEHIND is a file the
# service with the old user makes behind the walk, as often as the number in $T/behind says.
cat >"$T/pre" <<'PRE'
. "$T/lib"
chown() {
  printf '%s\n' "$*" >>"$T/log"
  if [ -n "${CUT:-}" ] && [ "$(wc -l <"$T/log")" -ge "$CUT" ]; then exit 9; fi
  give "$@" || return
  case "$*" in "-h 0 .") ;; *" .") if [ -n "${BEHIND:-}" ] && [ "$PWD" = "$(command cd "$V/traces" && pwd -P)" ]; then
    n="$(cat "$T/behind")"
    if [ "$n" -gt 0 ]; then echo $((n - 1)) >"$T/behind"; echo x >"$BEHIND.$n"; give -h 10001:10001 "$BEHIND.$n"; fi
  fi ;; esac
}
find() {
  # Whose the folder is, and who else can write it, whenever the names in it are judged.
  at=""
  case "$*" in *"-exec chmod"*) at="$V/events/wardryx-policy-archive"; echo set >>"$T/modes" ;; *"-links +1"*) at="$1" ;; esac
  if [ -n "$at" ]; then
    echo "$(who "$at") $at $PWD" >>"$T/hands"
    command find "$at" -maxdepth 0 "(" -perm -0020 -o -perm -0002 ")" -print >>"$T/open"
  fi
  look "$@"
}
cd() {
  for last; do :; done
  if [ "$last" = "./${SWAP:-none}" ] && [ -d "$last" ] && [ ! -L "$last" ]; then mv "$last" ./moved; ln -s "$V/keyryx/victim" "$last"; fi
  if [ "$last" = "./${GONE:-none}" ]; then rm -rf "$last"; fi
  if [ -n "${LINK:-}" ] && [ "$last" = "$V/traces/gateway-openai" ] && [ ! -e "$last/$LINK" ]; then ln "$V/traces/journal" "$last/$LINK"; fi
  if [ "$last" = .. ] && [ -n "${AWAY:-}" ] && [ "${PWD##*/}" = "$AWAY" ]; then mv "$PWD" "$V/traces/.old/away"; fi
  command cd "$@"
}
# What was given away is written out in parts: how many names had been given at each write.
sync() { wc -l <"$T/log" >>"$T/synced"; }
PRE
body() { # FILE [VAR=VALUE...]: one run of it, as compose runs it
  f="$1"; shift
  : >"$T/log"; : >"$T/hands"; : >"$T/open"; : >"$T/modes"; : >"$T/synced"
  if [ "${REAL:-}" = 1 ]; then cat "$f"; else cat "$T/pre" "$f"; fi >"$T/run" # REAL: nothing between the body and its tools
  env V="$V" T="$T" MODEL="$MODEL" "$@" sh -eu "$T/run" >"$T/out" 2>&1
}
fresh() { # a box before its first start, with what the image or an earlier release left in two volumes
  rm -rf "$V" 2>/dev/null; [ -z "$MODEL" ] || rm -f "$OWNERS"
  for v in $(grep -o '/vol/[A-Za-z0-9_-]*' "$BODY" | sort -u); do mkdir -p "$V/${v#/vol/}"; done
  mkdir -p "$V/traces/day 1/deep" "$V/traces/.old" "$V/traces/gateway-openai" "$V/keyryx/victim"
  for f in journal "day 1/deep/x" .old/y ..z gateway-openai/t; do echo x >"$V/traces/$f"; done
  # Names a shell can trip over: one that reads as an option, one with a line end in it, and one made of the names
  # the gateway's line leaves alone, which is not one of them.
  for f in -n "$ODD"; do echo x >"$V/traces/$f"; done
  mkdir "$V/traces/gateway-openai gateway-bedrock"
  echo key >"$V/keyryx/victim/key"
}
ODD="$(printf 'a\nb')"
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
[ ! -s "$T/out" ] || [ "$(cat "$T/out")" = "volumes ready" ] || no "an ordinary re-install has something to say: $(sed -n 1p "$T/out")"
# The archive is the one folder root takes on every up, so it alone is given back: its folder, twice, and its names.
walked="$(grep -cE '(^| )-[a-zA-Z]*R| \./| \.$' "$T/log" || true)"
[ "$walked" -le 2 ] && [ "$(grep -cE '^-h (0|20001:10001) \.$' "$T/log")" = "$walked" ] && walked=0
[ "$walked" = 0 ] || no "an ordinary re-install walks a volume and gives $walked name(s) away again: $(grep -E '(^| )-[a-zA-Z]*R| \./| \.$' "$T/log" | sed -n 1p | sed "s#$R/vol#/vol#")"

# One file inside with the owner of an earlier release, the top right: 1.1.35 to 1.3.1 on forge (invariant 49).
give -h 10001:10001 "$V/traces/day 1/deep/x"
body "$BODY" || no "an old file: the one-shot ends non-zero: $(tail -1 "$T/out")"
right_after "with one old file deep inside and the top right"

# A changed uid: everything has the old one, a link to another volume lies in the tree.
old() { for p in . journal "day 1" "day 1/deep" "day 1/deep/x" .old .old/y ..z -n "$ODD" "gateway-openai gateway-bedrock"; do give -h 10001:10001 "$V/traces/$p"; done; }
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
[ "$calls" -ge 8 ] || no "the walk made $calls chown(s), so a cut one was not measured"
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
rm -f "$V/traces/day 1"; mv "$V/traces/moved" "$V/traces/day 1"

# It carries a folder away while root is in it: the way back up leads somewhere else, and nothing there is given away.
old
if body "$BODY" AWAY="deep"; then no "a folder carried away during the walk: the one-shot ends 0"; fi
grep -q 'is not the folder that was there' "$T/out" || no "a folder carried away is not explained: $(tail -1 "$T/out")"
mv "$V/traces/.old/away" "$V/traces/day 1/deep"
body "$BODY" || no "the run after a folder was carried away ends non-zero: $(tail -1 "$T/out")"
right_after "after a folder was carried away and one more run"

# The service with the old user makes a file behind the walk: it is found and walked again, up to three times, and
# one that never stops is named and stops nothing.
old; echo 2 >"$T/behind"
body "$BODY" BEHIND="$V/traces/late" || no "a file made behind the walk stops the one-shot: $(tail -1 "$T/out")"
[ "$(cat "$T/behind")" = 0 ] || no "no file was made behind the walk, so a second look was not measured"
right_after "after two files made behind the walk"
old; echo 9 >"$T/behind"
body "$BODY" BEHIND="$V/traces/late" || no "a service that goes on writing stops the one-shot: $(tail -1 "$T/out")"
[ "$(cat "$T/behind")" = 6 ] || no "the volume of a service that goes on writing is walked $((9 - $(cat "$T/behind"))) time(s), not three"
grep -q 'was made by another user behind each of three walks' "$T/out" || no "a file left behind three walks is not named: $(tail -1 "$T/out")"
body "$BODY" || no "the run after a service went on writing ends non-zero: $(tail -1 "$T/out")"
right_after "after the writer was replaced"

# A tree 60 folders deep with an old file at the bottom, under the one-shot's own limits: depth costs no process.
deep="$V/traces/deep"; i=0
while [ "$i" -lt 60 ]; do deep="$deep/d"; i=$((i + 1)); done
mkdir -p "$deep"; echo x >"$deep/f"
REAL="${MODEL:+0}"; REAL="${REAL:-1}"
body "$BODY" || no "a tree 60 folders deep: the first start ends non-zero: $(tail -1 "$T/out")"
right_after "in a tree 60 folders deep after a first start"
give -h 10001:10001 "$deep/f"
body "$BODY" || no "a tree 60 folders deep: the one-shot ends non-zero: $(tail -1 "$T/out")"
right_after "in a tree 60 folders deep with an old file at the bottom"

# A folder with 200000 files (MANY: fewer, for the teeth, which look at other things) after a changed uid, under the one-shot's own memory. The real thing alone: a book of
# owners has no memory of a shell to run out of.
if [ -z "$MODEL" ]; then
  mkdir "$V/typryx/many"
  # In parts, each written out: what is made here is counted against the same memory limit.
  many="${MANY:-200000}"; i=0
  while [ "$i" -lt "$many" ]; do
    ( command cd "$V/typryx/many" && seq $((i + 1)) $((i + many / 10)) | sed 's/^/ledger-entry-/' | xargs touch )
    i=$((i + many / 10)); sync
  done
  command chown -R 65532:65532 "$V/typryx"; sync
  start="$(date +%s)"
  body "$BODY" || no "$many files of an old user: the one-shot ends non-zero: $(tail -1 "$T/out")"
  echo "$many files of an old user in one folder were given away in $(($(date +%s) - start)) s, $(($(cat /sys/fs/cgroup/memory.peak 2>/dev/null || echo 0) / 1048576)) MiB at the peak"
  right_after "with $many files of an old user"
  rm -rf "$V/typryx/many"
fi
REAL=0

# A folder of 5100 files: what was given away is written out on the way. The kernel cannot let go of a changed file
# record before that, and without it the memory of the one-shot grows with the volume.
mkdir "$V/typryx/part"
( command cd "$V/typryx/part" && seq 5100 | sed 's/^/ledger-entry-/' | xargs touch )
give -h 65532:65532 "$V/typryx/part/ledger-entry-1"
body "$BODY" || no "5100 files: the one-shot ends non-zero: $(tail -1 "$T/out")"
[ -s "$T/synced" ] || no "5100 files were given away and nothing was written out on the way, so memory grows with the volume"
right_after "with 5100 files, written out in parts"
rm -rf "$V/typryx/part"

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
[ -s "$T/modes" ] || no "no mode was set in the archive, so whose folder it was then was not measured"
if grep "wardryx-policy-archive" "$T/hands" | grep -v '^0:' >/dev/null; then no "the archive's modes are set while its folder is wardryx's, and chmod follows a link put in a file's place"; fi
[ ! -s "$T/open" ] || no "the archive's modes are set while its group can write the folder, and wardryx is in that group"
[ "$(who "$a")" = 20001:10001 ] || no "the archive's folder is left with $(who "$a"), so wardryx cannot write a version"
chmod 0770 "$a"
body "$BODY" || no "a re-install with a full archive ends non-zero: $(tail -1 "$T/out")"
if ! grep -q "wardryx-policy-archive" "$T/hands" || grep "wardryx-policy-archive" "$T/hands" | grep -v '^0:' >/dev/null || [ -s "$T/open" ]; then no "the archive is looked at before root has taken and closed it, so a name can be added behind the look"; fi

# A second name for a file gives nothing away. In the archive, which is in the bus, it goes and the stream stays its
# producer's; anywhere else it stops the one-shot, with its name.
s="$V/events/tokenfuse.ndjson"; echo line >"$s"
ln "$s" "$a/0456.json"
[ "$(command find "$a" -links +1 ! -type d)" = "$a/0456.json" ] || no "no second name was made in the archive, so it was not measured"
body "$BODY" || no "a stream linked into the archive: the one-shot ends non-zero: $(tail -1 "$T/out")"
[ "$(who "$s")" = 20010:10001 ] && [ "$(cat "$s")" = line ] || no "a stream linked into the archive is given to $(who "$s"), or lost"
[ ! -e "$a/0456.json" ] || no "a stream keeps its second name in the archive"
[ -s "$a/0123.json" ] || no "a version was taken out of the archive with the second name"
ln "$V/traces/journal" "$V/traces/gateway-openai/mine"
if body "$BODY"; then no "a second name for the gateway's journal in another door's folder: the one-shot ends 0"; fi
[ "$(who "$V/traces/journal")" = 20010:10001 ] || no "the gateway's journal is given to $(who "$V/traces/journal") through a second name"
grep -q 'gateway-openai/mine is a second name for a file' "$T/out" || no "a second name in the traces volume is not explained: $(tail -1 "$T/out")"
rm -f "$V/traces/gateway-openai/mine"
body "$BODY" || no "the run after a second name was removed ends non-zero: $(tail -1 "$T/out")"
right_after "after a second name was removed"
# The same name made after the look at owners and before the first chown.
give -h 10001:10001 "$V/traces/gateway-openai/t"
if body "$BODY" LINK=late; then no "a second name made behind the look: the one-shot ends 0"; fi
[ -e "$V/traces/gateway-openai/late" ] || no "no second name was made behind the look, so it was not measured"
[ "$(who "$V/traces/journal")" = 20010:10001 ] || no "a second name made behind the look gives the gateway's journal to $(who "$V/traces/journal")"
[ "$(who "$V/traces/gateway-openai")" = 20011:10001 ] || no "a folder with a second name in it is left with $(who "$V/traces/gateway-openai")"
rm -f "$V/traces/gateway-openai/late"
body "$BODY" || no "the run after that name was removed ends non-zero: $(tail -1 "$T/out")"
right_after "after a second name made behind the look was removed"
# A folder is root's and closed while its names are judged, and has its mode again after it.
mkdir -p "$V/traces/.old"; echo x >"$V/traces/.old/y"
old; chmod 0777 "$V/traces/.old"; chmod 0775 "$V/traces/day 1"
body "$BODY" || no "folders others can write: the one-shot ends non-zero: $(tail -1 "$T/out")"
[ "$(grep -c '^0:' "$T/hands")" -ge 5 ] || no "too few folders were taken by root, so whose they were was not measured"
if grep -v '^0:' "$T/hands" >/dev/null || [ -s "$T/open" ]; then no "the names in a folder are judged while somebody else can write it"; fi
[ -n "$(command find "$V/traces/.old" -maxdepth 0 -perm 0777)" ] && [ -n "$(command find "$V/traces/day 1" -maxdepth 0 -perm 0775)" ] || no "a folder does not have its mode after the walk"

[ "$bad" = 0 ] && echo "cases ok"
exit "$bad"
