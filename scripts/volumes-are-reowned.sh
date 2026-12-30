#!/usr/bin/env bash
#
# Enforces invariant 49 of CLAUDE.md (1.4.0, D7 and D8): every volume a service mounts read-write
# belongs to that service's uid, every file in it, after a root one-shot on every `up`. The uid is read
# from compose.yaml's own `user:` line for the service, never written into this script.
#
# WHY. A named volume keeps the owner of the files an earlier release wrote, and the one-shots
# used to give a volume to its uid only at the top directory. Measured on forge 2026-10-19
# upgrading 1.1.35 to 1.3.1: the gateway's retained-reservation journal in `traces` was still uid
# 10001 (the gateway runs 20010), so the gateway stopped; typryx's ledger in `typryxdata` was still
# uid 65532 (typryx runs 20005). A top-level chown does not reach a file inside.
#
# WHAT THIS CHECKS.
#   A. THE WRITERS. From compose.yaml: each service with a `user:` line that is not root, and each
#      of its read-write named-volume mounts (a `:ro` mount is not written and is not checked).
#   B. THE ONE-SHOTS. Every root service (`user: "0:0"`) whose command is a shell body: init-volumes
#      and any add-on one-shot such as costcrew-init. Each body is lifted out of compose.yaml and run
#      in a scratch root with chown and chmod RECORDED, not run for real.
#   C. THE RE-OWN. A file two folders inside a writer's volume must be given to its uid at the one-shot path that
#      mounts that volume, or below it. The top alone is not a re-own: it leaves the files an earlier uid wrote
#      where they were. A volume whose top is root's holds one named file for its writer, and that file is asked.
#   D. SHARED VOLUMES. `events` and `checkpoints` are shared bus volumes with one owner per file
#      (CLAUDE.md invariants 10 and 41, gated by bus-has-a-writer.sh and
#      no-plane-writes-another-planes-stream.sh). They are excluded here, and the exclusion is printed.
#      `wgapi` is excluded the same way: the wg container prepares it at every start (group
#      WG_SOCKET_GID, mode 2770), and bus-has-a-writer.sh requires that group to be the gid of every
#      non-root service that writes it (the console, whose user is pinned from 2026-11-12).
#   E. MEASURED SOMETHING. The gate refuses to report OK when it found no writer, or no one-shot body.
#   H. THE CASES, RUN (scripts/testdata/reown/): what the walk does and when it does not walk, in the pinned busybox.
#   G. A PLANTED LINK IS NOT FOLLOWED. The one-shots run as root in trees another uid writes: the
#      gateway owns `traces`, focus-export owns `focus`, and before 1.4.0 a plane could write the bus
#      directory. Each folder and file a body gives away by name below such a mount is replaced by a
#      link to a directory of another volume, the body runs with real modes, and that directory's mode
#      must not move. It is run again with the link put back after the body removed it, and must then
#      stop. A recursive chown carries -h, so it never follows one either.
#   F. A FAILED CHOWN STOPS IT. Each chown of each one-shot, made to fail in turn, must stop the body
#      with a non-zero status, since a one-shot that holds only some capabilities can be refused one.

set -euo pipefail
cd "$(dirname "$0")/.."

problems=0
fail() { printf 'FAIL: %s\n' "$*"; problems=$((problems + 1)); }

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

if [ ! -f compose.yaml ]; then
  fail "compose.yaml is not there, so the volume owners were not measured"
  exit 1
fi

# Read compose.yaml with no YAML library: the file's layout is fixed (services at two spaces, keys
# at four, list items at six). Writes mounts.json and one body file per root one-shot.
python3 - "$scratch" <<'PY'
import json, os, re, sys
out = sys.argv[1]
lines = open("compose.yaml").read().split("\n")
services = {}
section, cur, state = None, None, None
for L in lines:
    if re.match(r"^\S", L) and not L.startswith("#"):
        section, cur, state = L.split(":")[0], None, None
        continue
    if section != "services":
        continue
    m = re.match(r"^  ([A-Za-z0-9_-]+):\s*$", L)
    if m:
        cur, state = m.group(1), None
        services[cur] = {"user": None, "rw": [], "vol": {}, "body": []}
        body_on = False
        continue
    if cur is None:
        continue
    s = services[cur]
    m = re.match(r'^    user:\s*"?([0-9]+)', L)
    if m:
        s["user"] = int(m.group(1))
        continue
    if re.match(r"^    volumes:\s*$", L):
        state = "vol"
        continue
    if state == "vol":
        m = re.match(r"^      - ([A-Za-z0-9_-]+):(/\S+?)(:ro)?\s*$", L)
        if m:
            s["vol"][m.group(1)] = m.group(2)
            if not m.group(3):
                s["rw"].append({"volume": m.group(1), "path": m.group(2)})
            continue
        if re.match(r"^    \S", L):
            state = None
    if re.match(r"^      - \|\s*$", L):
        body_on = True
        continue
    if body_on:
        if re.match(r"^    \S", L):
            body_on = False
        else:
            s["body"].append(L[8:] if L.startswith("        ") else L.lstrip())
bodies = {}
for name, s in services.items():
    if s["user"] == 0 and any("chown" in b for b in s["body"]):
        bodies[name] = {"vol": s["vol"], "body": s["body"]}
os.makedirs(out + "/bodies", exist_ok=True)
for name, b in bodies.items():
    open(f"{out}/bodies/{name}.sh", "w").write("\n".join(b["body"]).replace("$$", "$") + "\n")  # compose hands the shell one $ for two
json.dump({"services": services, "bodies": {n: b["vol"] for n, b in bodies.items()}},
          open(out + "/mounts.json", "w"))
PY

if [ ! -d "$scratch/bodies" ] || [ -z "$(ls -A "$scratch/bodies" 2>/dev/null)" ]; then
  fail "no root one-shot with a shell body that chowns was found in compose.yaml, so the re-own was not measured"
  exit 1
fi
if ! grep -q 'mkdir -p /vol/' "$scratch/bodies/init-volumes.sh" 2>/dev/null; then
  fail "init-volumes' command body was not found in compose.yaml, so the re-own was not measured"
  exit 1
fi

# Run each body in its own scratch root, with chown and chmod recorded and nothing owned for real.
# Nothing is owned for real in A, F and G, so the look at owners is answered here: each folder has something to give once,
# and again after a refusal. One walk of each volume, as on a box, and not three.
# shellcheck disable=SC2016
LOOK='find() { case "$*" in *" -user "*) k="$SEEN/$(printf %s "$1" | tr / _)"; if [ ! -e "$k" ] || [ -s "$NO" ]; then : >"$k"; echo "$1"; fi ;; *) command find "$@" ;; esac; }'
seen() { rm -rf "$scratch/seen"; mkdir "$scratch/seen"; printf 'SEEN="%s"\nNO="%s"\n%s\n' "$scratch/seen" "$1" "$LOOK"; }
LOG="$scratch/chown.log"
: >"$LOG"
for f in "$scratch"/bodies/*.sh; do
  root="$scratch/root-$(basename "$f" .sh)"
  mkdir -p "$root"
  # Every volume the body names is mounted in the scratch root, as compose mounts it, before the body runs.
  for v in $(grep -o '/vol/[A-Za-z0-9_-]*' "$f" | sort -u); do mkdir -p "$root$v"; done
  # A file an earlier uid wrote, two folders down, in every place the body gives an owner to.
  for v in $(sed -nE 's#^ *([^#]*; )?own [0-9:]+ (/vol/[^ ;]*).*#\2#p' "$f"); do mkdir -p "$root$v/probe/in"; : >"$root$v/probe/in/f"; done
  sed "s#/vol/#$root/vol/#g; s#/vol\([ \"]\)#$root/vol\1#g" "$f" >"$root.body"
  seen /dev/null >"$root.run"
  cat >>"$root.run" <<PRELUDE
chown() { # a name given from inside its folder is recorded with the folder in front
  l="\$(basename "$f" .sh) chown"
  for a; do case "\$a" in .) a="\$(pwd -P)" ;; ./*) a="\$(pwd -P)/\${a#./}" ;; esac; l="\$l \$a"; done
  echo "\$l" >>"$LOG"
}
chmod() { echo "\$(basename "$f" .sh) chmod \$*" >>"$LOG"; }
PRELUDE
  cat "$root.body" >>"$root.run"
  if ! sh -eu "$root.run" >"$root.out" 2>&1; then
    fail "the $(basename "$f" .sh) body failed in a scratch root: $(tail -2 "$root.out")"
  fi
done

# F. A FAILED CHOWN STOPS THE ONE-SHOT. compose runs each body under `sh -e`, and `sh -e` does not stop on
#    a command before `&&`: with `chown A && chmod B`, a refused chown skips the chmod, the body goes on,
#    prints "volumes ready" and ends 0, and the volume stays with the wrong uid. The one-shots hold only
#    the capabilities their exceptions give back (CLAUDE.md invariants 69 and 72), so a refused chown is a
#    real outcome: measured on forge 2026-11-07, init-volumes without CHOWN ended 0. So each chown the
#    recorded run made is made to fail in turn, and the body must stop with a non-zero status every time.
fails_tried=0
for f in "$scratch"/bodies/*.sh; do
  b="$(basename "$f" .sh)"
  root="$scratch/root-$b"
  calls="$(grep -c "^$b chown " "$LOG" || true)"
  i=1
  # The walk is one function, so its calls are refused in the first volume it walks; every other chown is a line of
  # its own and is refused one by one.
  walked="$(sed -nE 's#^ *([^\#]*; )?own [0-9:]+ (/vol/[^/ ;]*).*#\2/#p' "$f" | sort -u)"; first="${walked%%$'\n'*}"
  while [ "$i" -le "$calls" ]; do
    call="$(grep "^$b chown " "$LOG" | sed -n "${i}p")/"; at="/vol/${call##*/vol/}"; at="/vol/$(cut -d/ -f3 <<<"$at")/"
    case "$call" in *" -h "*) if [ "$at" != "$first" ] && grep -qxF "$at" <<<"$walked"; then i=$((i + 1)); continue; fi ;; esac
    # Counted in a file: a chown inside the walk runs in a subshell, and a variable set there is lost.
    # Once refused, the same call is refused again: own looks at what is left and walks once more.
    : >"$root.count"; : >"$root.no"
    { seen "$root.no"; printf 'COUNT="%s"; NTH=%s\n' "$root.count" "$i"
      cat <<'PRELUDE'
chown() { echo . >>"$COUNT"; if [ "$(grep -c . "$COUNT")" = "$NTH" ]; then echo "$PWD $*" >"$NO"; fi; [ "$PWD $*" != "$(cat "$NO")" ]; }
chmod() { :; }
PRELUDE
      cat "$root.body"; } >"$root.fail"
    fails_tried=$((fails_tried + 1))
    if sh -eu "$root.fail" >/dev/null 2>&1; then
      fail "$b goes on past a failed chown (call $i: chown $(grep "^$b chown " "$LOG" | sed -n "${i}p" | cut -d' ' -f3- | sed "s#$root##g")) and ends 0: under sh -e a command before && does not stop the body"
    fi
    i=$((i + 1))
  done
done
if [ "$fails_tried" -eq 0 ]; then
  fail "no chown was recorded in any one-shot, so whether a failed one stops it was measured against nothing"
fi

# G. A PLANTED LINK IS NOT FOLLOWED.
while read -r b _ words; do
  case " $words " in
    *" -R "*) case " $words " in *" -h "*) ;; *) fail "$b gives a tree away with a recursive chown that has no -h: chown ${words//$scratch\/root-$b/}" ;; esac
      fail "$b walks a tree with chown -R, which goes by path: a folder swapped for a link on the way gives away another volume. Use own: chown ${words//$scratch\/root-$b/}" ;;
  esac
done < <(grep ' chown ' "$LOG" || true)
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
links_tried=0
plant() { # NAME PATH PRELUDE STOPS: run init-volumes with PATH a link to a directory of another volume
  local root="$scratch/link-root" rc=0
  chmod -R u+rwx "$root" 2>/dev/null || true
  rm -rf "$root"
  mkdir -p "$root"
  for v in $(grep -o '/vol/[A-Za-z0-9_-]*' "$scratch/bodies/init-volumes.sh" | sort -u); do mkdir -p "$root$v"; done
  mkdir -p "$root/vol/keyryx/victim" "$(dirname "$root$2")"
  chmod 0700 "$root/vol/keyryx/victim"
  ln -s "$root/vol/keyryx/victim" "$root$2"
  { seen /dev/null; printf 'ROOT="%s"\nLINK="%s"\nchown() { :; }\n%s\n' "$root" "$root$2" "$3"
    sed "s#/vol/#$root/vol/#g; s#/vol\([ \"]\)#$root/vol\1#g" "$scratch/bodies/init-volumes.sh"; } >"$scratch/link.run"
  sh -eu "$scratch/link.run" >"$scratch/link.out" 2>&1 || rc=$?
  links_tried=$((links_tried + 1))
  [ "$(mode_of "$root/vol/keyryx/victim")" = 700 ] || fail "init-volumes follows a link planted at $2 and opens the directory it points to ($1)"
  if [ "$4" = 1 ]; then
    [ "$rc" -ne 0 ] || fail "init-volumes ends 0 with a link still at $2 ($1)"
  else
    [ "$rc" -eq 0 ] || fail "init-volumes does not finish with a link planted at $2, so the owner of that tree can stop every upgrade: $(tail -1 "$scratch/link.out")"
    [ ! -L "$root$2" ] || fail "init-volumes leaves the link planted at $2 where it is"
  fi
}
for d in /vol/traces/gateway-openai /vol/traces/gateway-bedrock /vol/focus/gateway /vol/focus/gateway-openai /vol/focus/gateway-bedrock; do
  plant "before the run" "$d" ':' 0
  # The link comes back between the removal and the chmod: what mkdir makes at that path is the link again.
  # shellcheck disable=SC2016
  plant "put back while it runs" "$d" 'mkdir() { command mkdir "$@"; if [ ! -L "$LINK" ]; then rmdir "$LINK" 2>/dev/null || true; ln -s "$ROOT/vol/keyryx/victim" "$LINK" 2>/dev/null || true; fi; }' 1
done
# A plain file in a folder's place is somebody's data: the one-shot stops, says which file and in which volume, and
# leaves it alone.
for d in /vol/traces/gateway-openai /vol/traces/gateway-bedrock /vol/focus/gateway /vol/focus/gateway-openai /vol/focus/gateway-bedrock; do
  root="$scratch/file-root"
  rm -rf "$root"
  for v in $(grep -o '/vol/[A-Za-z0-9_-]*' "$scratch/bodies/init-volumes.sh" | sort -u); do mkdir -p "$root$v"; done
  echo kept >"$root$d"
  { seen /dev/null; printf 'chown() { :; }\n'; sed "s#/vol/#$root/vol/#g; s#/vol\([ \"]\)#$root/vol\1#g" "$scratch/bodies/init-volumes.sh"; } >"$scratch/file.run"
  if sh -eu "$scratch/file.run" >"$scratch/file.out" 2>&1; then fail "init-volumes ends 0 with a plain file at $d"; fi
  v="${d#/vol/}"
  if ! grep -q "$d is a file" "$scratch/file.out" || ! grep -q "agent-stack_${v%%/*}" "$scratch/file.out"; then
    fail "init-volumes stops on a plain file at $d and does not say what to do about it: $(tail -1 "$scratch/file.out")"
  fi
  [ "$(cat "$root$d")" = kept ] || fail "init-volumes changes the plain file at $d"
done
for f in $(grep -o '\[ -e /vol/\(events\|checkpoints\)/[a-z.-]* \]' "$scratch/bodies/init-volumes.sh" | cut -d' ' -f3) /vol/events/wardryx-policy-archive; do
  plant "before the run" "$f" ':' 0
done
[ "$links_tried" -ge 20 ] || fail "only $links_tried planted link(s) were tried, so what the one-shot follows was not measured"

rc=0
python3 - "$scratch" "$LOG" <<'PY' || rc=$?
import json, re, sys
out, log = sys.argv[1], sys.argv[2]
m = json.load(open(out + "/mounts.json"))
services, bodies = m["services"], m["bodies"]
chowns = []
for line in open(log).read().splitlines():
    parts = line.split()
    if len(parts) >= 3 and parts[1] == "chown":
        chowns.append((parts[0], parts[2:]))

SHARED = {"events", "checkpoints"}
# A named volume takes the owner of the image's directory on its first use, and postgres's data
# directory is uid 70 in the image; a volume from before invariant 69 was chowned to 70 by the image's
# entrypoint. So nothing has to give pgdata an owner, and init-volumes is not asked to: it stayed
# untouched until G3.11 closed, and a volume that already opens as 70:70 needs no line of its own.
# Measured on Compose 2.26.1, 2026-11-07: both volumes opened as 70:70.
IMAGE_OWNED = {"pgdata"}
# Prepared by the service that serves it, at every start: the wg container gives /var/run/wireguard
# and its relay socket to group WG_SOCKET_GID, and bus-has-a-writer.sh judges that group.
SERVICE_PREPARED = {"wgapi"}
checked, problems, excluded = 0, [], set()
for name, s in sorted(services.items()):
    if s["user"] is None or s["user"] == 0:
        continue
    uid = s["user"]
    for rw in s["rw"]:
        vol = rw["volume"]
        if vol in SHARED or vol in IMAGE_OWNED or vol in SERVICE_PREPARED:
            excluded.add(vol)
            continue
        # The one-shot that mounts this volume, and the path it mounts it at there.
        owner = [(b, bv[vol]) for b, bv in bodies.items() if vol in bv]
        if not owner:
            problems.append(f"{name} (uid {uid}) writes {vol}, which no root one-shot mounts, so nothing gives it an owner")
            continue
        checked += 1
        ok = False
        for b, target in owner:
            roots = any(o == b and "0" == w[-2].split(":")[0] and w[-1].endswith(target) for o, w in chowns)
            for oneshot, words in chowns:
                if oneshot != b or "-h" not in words:
                    continue
                owners = [w for w in words if re.match(r"^\d+(:\d+)?$", w)]
                paths = [w for w in words if w.startswith("/")]
                if not owners or owners[0].split(":")[0] != str(uid):
                    continue
                # The sandbox root is in front of the path; the volume's own path is what follows /vol/.
                norm = [p[p.find("/vol/"):] if "/vol/" in p else p for p in paths]
                if any(p.startswith(target + "/") and (roots or p.endswith("/probe/in/f")) for p in norm):
                    ok = True
        if not ok:
            target = owner[0][1]
            problems.append(f"{name} (uid {uid}) writes {vol} read-write at {rw['path']}, and no one-shot gives a file inside {target} to {uid}, so a file an earlier uid wrote stays unwritable")

if checked == 0:
    print("FAIL: no read-write volume of a non-root service was found, so this gate measured nothing")
    sys.exit(2)
for p in problems:
    print("FAIL: " + p)
print(f"checked {checked} read-write volume mount(s); excluded as shared bus volumes: {', '.join(sorted(excluded)) or 'none'}")
sys.exit(1 if problems else 0)
PY
if [ "$rc" -eq 2 ]; then
  fail "the gate measured nothing"
elif [ "$rc" -ne 0 ]; then
  problems=$((problems + 1))
fi

# H. THE CASES, RUN. First start, re-install, one old file, a changed uid, a run cut at every chown, a folder swapped
#    for a link between the look and the step, one that goes or is carried away, a file made behind the walk, a deep
#    tree, a folder of 200000 files, a second name for a file, the policy archive. In the pinned busybox, as root with
#    the capabilities, the pids_limit and the mem_limit the one-shot has; with no Docker, on the same cases over a book
#    of owners, and said so.
#    The add-on's one-shot carries the same two functions, so they are compared and run once.
fns() { sed -n '/^own_walk() {/,/^mkdir /p' "$scratch/bodies/$1.sh" | grep -v '^mkdir '; }
if [ -z "$(fns init-volumes)" ]; then
  fail "init-volumes has no own_walk and own, so nothing re-owns a volume by folder and the cases were not run"
else
  for f in "$scratch"/bodies/*.sh; do
    b="$(basename "$f" .sh)"
    [ "$(fns "$b")" = "$(fns init-volumes)" ] || fail "$b carries another own than init-volumes, so what is measured on one is not true of the other"
  done
  mkdir -p "$scratch/cases"
  cp scripts/testdata/reown/cases.sh "$scratch/bodies/init-volumes.sh" "$scratch/cases/"
  chmod -R a+rX "$scratch/cases"; chmod a+x "$scratch"
  setting() { sed -n "/^  init-volumes:/,/^    command:/s/^    $1: //p" compose.yaml; }
  IMG="$(setting image)" PIDS="$(setting pids_limit)" MEM="$(setting mem_limit)"
  if [ -z "$PIDS" ] || [ -z "$MEM" ]; then fail "init-volumes has no pids_limit or no mem_limit in compose.yaml, so the cases do not run under what the one-shot has"; fi
  rc=0
  if docker version --format '{{.Server.Version}}' >/dev/null 2>&1; then
    where="the pinned busybox"
    # /vol is a volume, as on a box: the container's own layer is another file system and costs other memory.
    docker run --rm --network none --user 0:0 --cap-drop ALL --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER \
      --pids-limit "${PIDS:-32}" --memory "${MEM:-64m}" --memory-swap "${MEM:-64m}" \
      --security-opt no-new-privileges -v /vol -v "$scratch/cases:/cases:ro" -e R= -e MODEL= -e T=/t -e MANY="${REOWN_MANY:-200000}" -e BODY=/cases/init-volumes.sh \
      "$IMG" sh -c 'mkdir /t && exec sh /cases/cases.sh' >"$scratch/cases.out" 2>&1 || rc=$?
  else
    where="a book of owners (no Docker here; CI runs the pinned busybox)"
    mkdir -p "$scratch/model/t"
    sed "s#/vol/#$scratch/model/vol/#g" "$scratch/bodies/init-volumes.sh" >"$scratch/model/body"
    R="$scratch/model" MODEL="$PWD/scripts/testdata/reown/owners.py" OWNERS="$scratch/model/book" T="$scratch/model/t" BODY="$scratch/model/body" \
      sh scripts/testdata/reown/cases.sh >"$scratch/cases.out" 2>&1 || rc=$?
  fi
  grep '^FAIL ' "$scratch/cases.out" | sed "s#$scratch/model##g" || true
  if [ "$rc" -ne 0 ] || ! grep -qx 'cases ok' "$scratch/cases.out"; then fail "the re-own is wrong in $where (exit $rc): $(tail -4 "$scratch/cases.out")"; fi
  grep '^[0-9]* files of an old user' "$scratch/cases.out" || true
  echo "the cases ran in $where"
fi

if [ "$problems" -ne 0 ]; then
  printf 'volumes-are-reowned: %d problem(s)\n' "$problems"
  exit 1
fi
echo "OK: volumes-are-reowned (invariant 49): every read-write volume of a non-root service belongs to its uid, every file in it, after every up, and an ordinary re-install walks nothing"
