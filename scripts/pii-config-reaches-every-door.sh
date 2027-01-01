#!/usr/bin/env bash
# CLAUDE.md invariant 28: the countries whose personal numbers are looked for are one file, off until an operator gives
# it, and every gateway and the MCP broker read the same one.
#
# WHAT IT HOLDS
#
#   A. compose.yaml as Docker Compose resolves it with every profile on. The subjects are found by image and command, so a
#      new door is judged. With no setting each door's variable is empty, which tokenfuse reads as unset. With the
#      setting each names the one path, in a read-only mount of ./pii, and a TOKENFUSE_PII_CONFIG in the operator's shell,
#      which is a path of the host, does not reach a door. Each door runs in group 10001, which may read the file. Each door is tokenfuse v1.42.0 or later: an older one passes
#      over the file without a word.
#   B. the `# pii-config:` block of install.sh, run in a scratch STACK_DIR: nothing given writes nothing; a file is read
#      once, and that copy is judged and installed, root's with group 10001 and 0440, under a name made of its sha256. So .env, and with it each
#      door's environment, changes with what the file holds, and compose makes the doors anew by itself, also when the run
#      before was cut short. Kept on a re-run; `off` ends it, and nothing else in pii/ is removed; .env never names a
#      file that is not there yet; a file that is missing, too large or no JSON object is
#      refused with nothing written and none of it printed.
#   C. identity_check of install.sh, with a stand-in for docker: the gateway image is given the file, and what it refuses,
#      or an image that does not know the setting, stops the run.
#   D. the order: refused before the first package, put in place after the image has read it, old files removed once the doors are up.
#
# It refuses to report OK when it measured nothing: no door, no block, no Docker.
#
# Scenarios: features/an-operator-turns-countries-on.feature. Teeth: scripts/gates-have-teeth.sh, "pii-config: ...".
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
problems=0
fail() { printf 'FAIL: %s\n' "$*"; problems=$((problems + 1)); }
scratch="$(mktemp -d "${TMPDIR:-/tmp}/pii-config.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT

# ---- A. compose ---------------------------------------------------------------
if ! docker compose version >/dev/null 2>&1; then
  fail "no docker compose here, so compose.yaml measured NOTHING"
else
  python3 - "$scratch" <<'PY' || problems=$((problems + 1))
import json, os, re, subprocess, sys

scratch, root, bad = sys.argv[1], os.getcwd(), []
PATH = "/etc/tokenfuse/pii/pii-%s.json" % ("0" * 64)
VAR = {"gateway": "TOKENFUSE_PII_CONFIG", "broker": "TOKENFUSE_MCP_PII_CONFIG"}
needed = sorted(set(re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*):\?", open("compose.yaml").read())))


def resolved(setting):
    envfile = os.path.join(scratch, ".env")
    with open(envfile, "w") as f:
        f.writelines("%s=placeholder\n" % n for n in needed)
        if setting:
            f.write("GATEWAY_PII_CONFIG='%s'\n" % setting)
    env = {k: v for k, v in os.environ.items() if not k.startswith(("COMPOSE_", "TOKENFUSE_", "GATEWAY_"))}
    env["TOKENFUSE_PII_CONFIG"] = "/home/op/pii.json"
    r = subprocess.run(["docker", "compose", "--project-directory", root, "--env-file", envfile, "-f",
                        os.path.join(root, "compose.yaml"), "--profile", "*", "config", "--format", "json"],
                       capture_output=True, text=True, env=env)
    if r.returncode != 0:
        print("FAIL: docker compose config failed, so this measured NOTHING: " + (r.stderr.strip().splitlines() or ["?"])[-1])
        sys.exit(1)
    return json.loads(r.stdout)["services"]


def role(s):
    if not str(s.get("image", "")).startswith("ghcr.io/taipanbox/tokenfuse:"):
        return None
    return {"/usr/local/bin/tokenfuse": "gateway", "mcp-broker": "broker"}.get(" ".join(s.get("command") or []))


for setting in ("", PATH):
    services = resolved(setting)
    doors = {n: role(s) for n, s in sorted(services.items()) if role(s)}
    if set(doors.values()) != {"gateway", "broker"}:
        print("FAIL: compose.yaml has no gateway or no MCP broker, so this measured NOTHING")
        sys.exit(1)
    for name, kind in doors.items():
        s = services[name]
        got = (s.get("environment") or {}).get(VAR[kind])
        if got is None:
            bad.append("%s sets no %s, so the file never reaches it" % (name, VAR[kind]))
        elif got != setting:
            bad.append("%s reads %s=%r where .env says %r" % (name, VAR[kind], got, setting))
        mounts = [v for v in s.get("volumes") or [] if v.get("target") == os.path.dirname(PATH)]
        if [(v.get("source"), v.get("read_only")) for v in mounts] != [(os.path.join(root, "pii"), True)]:
            bad.append("%s does not mount ./pii read only at %s" % (name, os.path.dirname(PATH)))
        if not str(s.get("user", "")).endswith(":10001"):
            bad.append("%s runs as %r and not in group 10001, so it cannot read the file" % (name, s.get("user")))
        v = re.search(r":v(\d+)\.(\d+)\.(\d+)@", s["image"])
        if not v or tuple(map(int, v.groups())) < (1, 42, 0):
            bad.append("%s is %s: tokenfuse before v1.42.0 passes over the file without a word" % (name, s["image"].split("@")[0]))
for b in sorted(set(bad)):
    print("FAIL: " + b)
if bad:
    sys.exit(1)
print("compose: %s read one file, and no file unless .env names it" % ", ".join(doors))
PY
fi

# ---- B and C. install.sh --------------------------------------------------------
BLOCK="$(sed -n '/^# pii-config: begin$/,/^# pii-config: end$/p' install.sh)"
[ -z "$BLOCK" ] || BLOCK="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$BLOCK"
IDB="$(sed -n '/^# identity-files: begin$/,/^# identity-files: end$/p' install.sh)"
[ -z "$IDB" ] || IDB="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$IDB"
GET="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"
# The PII mode is read by its own block, the way compose reads it (scripts/pii-is-shadow.sh).
PIIB="$(sed -n '/^# pii-mode: begin$/,/^# pii-mode: end$/p' install.sh)"
[ -z "$PIIB" ] || PIIB="$(sed -n '/^# env-read: begin$/,/^# env-read: end$/p' install.sh)"$'\n'"$PIIB"
if [ -z "$BLOCK" ] || [ -z "$IDB" ] || [ -z "$GET" ] || [ -z "$PIIB" ]; then
  fail "install.sh has no pii-config block, no identity-files block, no pii-mode block or no identity_env_get, so the installer measured NOTHING"
else
  printf '%s\n%s\n%s\n%s\n' "$GET" "$PIIB" "$IDB" "$BLOCK" >"$scratch/lib.sh"
  # What docker says is in $DOCKER_LOGS, and what it was asked goes to $box/docker.log.
  cat >"$scratch/stub.sh" <<'STUB'
note() { printf 'note: %s\n' "$*"; }
die() { printf 'die: %s\n' "$*"; exit 1; }
sleep() { :; }
STUB
  mkdir "$scratch/bin"
  cat >"$scratch/bin/docker" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$STACK_DIR/docker.log"
case "$1" in
  run) for a in "$@"; do case "$a" in *:/etc/tokenfuse/identity:ro) cp -p "${a%%:*}/pii.json" "$STACK_DIR/staged.json" 2>/dev/null || true ;; esac; done ;;
  logs) printf '%s\n' "$DOCKER_LOGS" ;;
esac
STUB
  # Only root may give a file away, so what chown was asked is written down.
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"$STACK_DIR/chown.log"\n' >"$scratch/bin/chown"
  chmod +x "$scratch/bin/docker" "$scratch/bin/chown"
  box() { local d; d="$(mktemp -d "$scratch/box.XXXXXX")"; printf 'SENTINEL=1\n' >"$d/.env"; printf '%s' "$d"; }
  run() { # BOX COMMANDS [NAME=VALUE...]
    local d="$1" what="$2" said rc; shift 2
    # A bash that crashed (139; one of the Mac's does, at random) has given no verdict: it is asked again.
    for _ in 1 2 3 4 5; do
      said="$(env -i PATH="$scratch/bin:$PATH" HOME="$d" TMPDIR="$scratch" STACK_DIR="$d" NET=agent-stack_core "$@" bash -c '
        set -euo pipefail
        . "$1"; . "$2"; eval "$3"; echo rc=0' _ "$scratch/stub.sh" "$scratch/lib.sh" "$what" 2>&1)" && rc=0 || rc=$?
      [ "$rc" = 139 ] || break
      rm -rf "$scratch"/tmp.*
    done
    printf '%s\n' "$said"
    return "$rc"
  }
  both='pii_config_resolve; pii_config_apply; pii_config_prune'
  secret=allowed-value-of-somebody
  good="$scratch/good.json"; printf '{"version":1,"packs":{"de":"mask"},"allow":[{"kind":"pii_email","values":["%s"]}]}\n' "$secret" >"$good"
  printf '["later"]' >"$scratch/list-later.json"
  next="$scratch/next.json"; printf '{"version":1,"packs":{"de":"block"}}\n' >"$next"
  sum() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
  named() { printf "GATEWAY_PII_CONFIG='/etc/tokenfuse/pii/pii-%s.json'" "$(sum "$1")"; }   # FILE: the line of .env that names it
  kept() { printf '%s/pii/pii-%s.json' "$1" "$(sum "$2")"; }                              # BOX FILE: where it is kept
  line="$(named "$good")"
  mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

  d="$(box)"; out="$(run "$d" "$both")"
  case "$out" in *rc=0*) ;; *) fail "nothing given: $out" ;; esac
  [ "$(cat "$d/.env")" = SENTINEL=1 ] && [ -z "$(ls -A "$d/pii")" ] || fail "nothing given, and a default box was changed"

  out="$(run "$d" "$both" TOKENFUSE_PII_CONFIG="$good")"
  case "$out" in *rc=0*) ;; *) fail "a usable file was not taken: $out" ;; esac
  grep -qxF -- "$line" "$d/.env" && grep -qx SENTINEL=1 "$d/.env" || fail "a file was given and .env does not name it by what it holds"
  cmp -s "$good" "$(kept "$d" "$good")" || fail "the file kept is not the file given"
  { [ "$(mode "$(kept "$d" "$good")") $(mode "$d/pii")" = "440 755" ] && grep -qxF -- "0:10001 $d/pii/new" "$d/chown.log"; } \
    || fail "the kept file is not root's with the doors' group, 0440: a door cannot read it, or every account of the host can"
  case "$out" in *TOKENFUSE_DLP_PII*) fail "the run says that the PII mode is off, and it is not" ;; esac
  d2="$(box)"; echo TOKENFUSE_DLP_PII=off >>"$d2/.env"; out="$(run "$d2" "$both" TOKENFUSE_PII_CONFIG="$good")"
  case "$out" in *"TOKENFUSE_DLP_PII is off"*) ;; *) fail "the run says that countries are looked for where the PII mode is off: $out" ;; esac
  d3="$(box)"; printf '%s\n' TOKENFUSE_DLP_PII=mask 'export TOKENFUSE_DLP_PII=off' >>"$d3/.env"; out="$(run "$d3" "$both" TOKENFUSE_PII_CONFIG="$good")"
  case "$out" in *"TOKENFUSE_DLP_PII is off"*) ;; *) fail "the run reads another PII line than compose does: $out" ;; esac
  ! grep -qF "$secret" <<<"$out" || fail "the installer printed what the file holds"

  before="$(cat "$d/.env")"
  out="$(run "$d" "$both")"
  { [ "$(cat "$d/.env")" = "$before" ] && cmp -s "$good" "$(kept "$d" "$good")"; } || fail "a re-run that names no file lost it: $out"
  out="$(run "$d" "$both" TOKENFUSE_PII_CONFIG="$good")"
  [ "$(cat "$d/.env")" = "$before" ] || fail "the same file again changes .env, so compose makes the doors anew for nothing: $out"

  # A door is made anew when a value of its environment changes, and .env holds that value until it is. So a run that
  # stops right after the file is in place leaves the next run, whatever it is given, all it needs.
  out="$(run "$d" 'pii_config_resolve; pii_config_apply; exit 7' TOKENFUSE_PII_CONFIG="$next")"
  [ -s "$(kept "$d" "$good")" ] || fail "the file a door still runs on was removed before the doors were made anew"
  for again in "" "$next"; do
    out="$(run "$d" "$both" ${again:+TOKENFUSE_PII_CONFIG="$again"})"
    { grep -qxF -- "$(named "$next")" "$d/.env" && [ "$(grep -c '^GATEWAY_PII_CONFIG=' "$d/.env")" = 1 ] && cmp -s "$next" "$(kept "$d" "$next")"; } \
      || fail "a run was cut short after a new file was in place, and the next one leaves the doors on the old rules: $out"
  done
  [ "$(ls "$d/pii")" = "pii-$(sum "$next").json" ] || fail "a file no door reads any more is left behind"
  # And one that stops between the file and .env leaves the doors on the file they have.
  out="$(run "$d" 'identity_env_set() { exit 7; }; pii_config_resolve; pii_config_apply' TOKENFUSE_PII_CONFIG="$good" TMPDIR="$d")"
  { grep -qxF -- "$(named "$next")" "$d/.env" && [ -s "$(kept "$d" "$next")" ]; } || fail "a run cut short before .env was written took the file the doors run on"
  # And one that stops before the file is in place has not named it: a door made from that .env would not start.
  out="$(run "$d" 'mv() { case "$*" in *"/pii/new "*) exit 7 ;; esac; command mv "$@"; }; pii_config_resolve; pii_config_apply' TOKENFUSE_PII_CONFIG="$good" TMPDIR="$d")"
  [ -s "$d/pii/$(sed -n "s#^GATEWAY_PII_CONFIG='/etc/tokenfuse/pii/\(.*\)'\$#\1#p" "$d/.env")" ] || fail ".env names a file that is not in place yet"

  # An operator may keep the source beside the copy.
  d="$(box)"; mkdir -p "$d/pii/mine"; cp "$good" "$d/pii/pii.json"; cp "$good" "$d/pii/pii-mine.json"
  out="$(run "$d" "$both" TOKENFUSE_PII_CONFIG="$d/pii/pii.json")"; cp "$next" "$d/pii/pii.json"; : >"$d/pii/new"
  out="$out $(run "$d" "$both" TOKENFUSE_PII_CONFIG="$d/pii/pii.json")"
  [ "$(cd "$d/pii" && printf '%s\n' * | LC_ALL=C sort)" = "$(printf '%s\n' mine pii-mine.json "pii-$(sum "$next").json" pii.json | LC_ALL=C sort)" ] \
    || fail "a file of the operator's own in pii/ was removed, or a copy no door reads stayed: $out"

  # What is judged is what is installed: the source changes under the run, right after each look at it.
  d="$(box)"; cp "$good" "$scratch/moving.json"
  out="$(run "$d" 'pii_config_resolve; cp "$NEXT" "$TOKENFUSE_PII_CONFIG"; pii_config_apply' TOKENFUSE_PII_CONFIG="$scratch/moving.json" NEXT="$scratch/list-later.json")"
  cmp -s "$good" "$(kept "$d" "$good")" && [ "$(ls "$d/pii" | wc -l | tr -d ' ')" = 1 ] || fail "the file installed is not the bytes that were judged: $out"
  [ -z "$(ls -d "$scratch"/tmp.* 2>/dev/null)" ] || fail "the private copy of the file is left behind"

  d="$(box)"; run "$d" "$both" TOKENFUSE_PII_CONFIG="$good" >/dev/null
  out="$(run "$d" "$both" TOKENFUSE_PII_CONFIG=off)"
  [ "$(cat "$d/.env")" = SENTINEL=1 ] && [ -z "$(ls -A "$d/pii")" ] || fail "off did not take the file away: $out"

  refuses() { # LABEL FILE [COMMANDS FIRST]
    local d out; d="$(box)"
    out="$(run "$d" "${3:-}$both" TOKENFUSE_PII_CONFIG="$2")"
    case "$out" in
      *rc=0*) fail "$1 was taken" ;;
      *"die: TOKENFUSE_PII_CONFIG "*"Nothing was installed."*) ;;
      *) fail "$1 was refused in other words: $out" ;;
    esac
    [ "$(cat "$d/.env")" = SENTINEL=1 ] && [ ! -e "$d/pii" ] || fail "$1 was refused after something was written"
    ! grep -qF "$secret" <<<"$out" || fail "$1 was refused by a line that prints what the file holds"
  }
  : >"$scratch/empty.json"
  printf '{"version":1,"allow":"%s"' "$secret" >"$scratch/cut.json"
  printf '["%s"]' "$secret" >"$scratch/list.json"
  { printf '{"version":1}'; head -c 262144 /dev/zero | tr '\0' ' '; } >"$scratch/long.json"
  refuses "a file that is not there" "$scratch/nowhere.json"
  refuses "a directory" "$scratch"
  refuses "an empty file" "$scratch/empty.json"
  refuses "a file that is no JSON" "$scratch/cut.json"
  refuses "a JSON list" "$scratch/list.json"
  refuses "a file over tokenfuse's 256 KiB" "$scratch/long.json"
  refuses "a JSON list on a box with no python3" "$scratch/list.json" 'command() { [ "$2" != python3 ] && builtin command "$@"; }; '

  d="$(box)"; printf '%s\n' "$line" >>"$d/.env"; out="$(run "$d" "$both")"
  case "$out" in *rc=0*) fail ".env names a file that is gone, and the run went on: no gateway would start" ;; esac

  d="$(box)"; run "$d" "$both" TOKENFUSE_PII_CONFIG="$good" >/dev/null; chmod u+w "$(kept "$d" "$good")"; echo '{"version":1}' >"$(kept "$d" "$good")"
  out="$(run "$d" "$both")"
  case "$out" in *rc=0*) fail "the kept file was changed by hand and no door would read the change, and the run went on" ;; esac

  # C. the gateway image reads it, also on a box that has no client key and no identity map.
  out="$(run "$(box)" 'pii_config_resolve; identity_door main; identity_check img' TOKENFUSE_PII_CONFIG="$good" DOCKER_LOGS='tokenfuse: refusing to start: TOKENFUSE_PII_CONFIG /x: y')"
  case "$out" in *rc=0*) fail "with no client key and no identity map the gateway image is not asked about the file" ;; esac
  check='pii_config_resolve; identity_door main; identity_check img; '
  up='tokenfuse gateway listening serving one door /v1/messages client auth: ON (1 key(s))'
  d="$(box)"; printf "GATEWAY_CLIENT_KEYS='aaaaaaaaaaaaaaaaaaaaaaaa:k'\n" >>"$d/.env"
  out="$(run "$d" "$check$both" TOKENFUSE_PII_CONFIG="$good" DOCKER_LOGS="$up packs of personal data file=true")"
  case "$out" in *rc=0*) ;; *) fail "a file the gateway image takes was refused: $out" ;; esac
  grep -q '^run .* -e TOKENFUSE_PII_CONFIG=/etc/tokenfuse/identity/pii.json ' "$d/docker.log" && grep -q '^run .* --user 10001:10001 ' "$d/docker.log" && grep -q '^0:10001 .*/pii.json$' "$d/chown.log" && cmp -s "$good" "$d/staged.json" \
    && [ "$(mode "$d/staged.json")" = 440 ] || fail "the gateway image was not given the file before it was put in place"
  d="$(box)"; printf "GATEWAY_CLIENT_KEYS='aaaaaaaaaaaaaaaaaaaaaaaa:k'\n" >>"$d/.env"; before="$(cat "$d/.env")"
  out="$(run "$d" "$check$both" TOKENFUSE_PII_CONFIG="$good" DOCKER_LOGS='tokenfuse: refusing to start: TOKENFUSE_PII_CONFIG /x: packs: there is no pack `xx`')"
  case "$out" in *rc=0*) fail "a file the gateway image refuses was put in place" ;; *"the file of countries"*) ;; *) fail "the image refused the file, and the installer does not say which file: $out" ;; esac
  [ "$(cat "$d/.env")" = "$before" ] && [ ! -e "$d/pii" ] || fail "the image refused the file after it was put in place"
  out="$(run "$d" "$check$both" TOKENFUSE_PII_CONFIG="$good" DOCKER_LOGS="$up")"
  case "$out" in *"does not read TOKENFUSE_PII_CONFIG"*) ;; *) fail "an image that does not know the setting was taken: $out" ;; esac
fi

# ---- D. order -------------------------------------------------------------------
at() { grep -nE "$1" install.sh | head -n 1 | cut -d: -f1; }
resolve="$(at '^pii_config_resolve$')" apt="$(at '^[[:space:]]*apt-get ')" image="$(at '^door_identity_check ')"
apply="$(at '^pii_config_apply$')" removed="$(at '^profiles_off_remove$')" prune="$(at '^pii_config_prune$')"
grep -qF '${PII_CONFIG_TMP:+"$PII_CONFIG_TMP"}; {' install.sh || fail "a run that ends early leaves the private copy of the file behind"
if [ -z "$resolve" ] || [ -z "$apt" ] || [ -z "$image" ] || [ -z "$apply" ] || [ -z "$removed" ] || [ -z "$prune" ]; then
  fail "install.sh never calls pii_config_resolve, pii_config_apply or pii_config_prune, or this gate no longer finds what they stand beside"
elif [ "$resolve" -gt "$apt" ]; then fail "the file is refused after the first package install"
elif [ "$apply" -lt "$image" ]; then fail "the file is put in place before the gateway image has read it"
elif [ "$prune" -lt "$removed" ]; then fail "a file is removed before the doors that read it are made anew"
fi

if [ "$problems" -gt 0 ]; then
  printf '\n%d problem(s). See CLAUDE.md invariant 28.\n' "$problems"
  exit 1
fi
echo "OK: one file of countries for every gateway and the MCP broker, off until an operator gives it; kept, replaced and"
echo "    ended by TOKENFUSE_PII_CONFIG, refused before a package is installed, and read by the gateway image first"
