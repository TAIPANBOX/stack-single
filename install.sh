#!/usr/bin/env bash
# The agent stack on one machine, ready for agents that live somewhere else.
#
#   curl -fsSL https://github.com/TAIPANBOX/stack-single/releases/latest/download/install.sh | bash
#
# (the latest release, unpacked only behind its cosign signature; see the tree-bootstrap block and the
# README, "What a piped install runs"; INSTALL_FROM_MAIN=1 for the main branch, unsigned)
#
# or, from a clone:
#
#   ./install.sh
#
# Once it is installed, `./install.sh status` runs the same checks again against the
# running stack, compares what Docker runs with the pins in compose.yaml (a drift check)
# and changes nothing. See the README, "Checking an installed box again".
#
# What this is NOT: `stack-up`, which is the local sandbox. That one needs
# Rust, Go and Node on your machine to build from source and stops when you
# press Ctrl-C. This one is for a box you will point real agents at: the
# toolchains live inside the images, the services come back after a reboot,
# and the console has a sign-in that exists.
#
# What this box does NOT run, so you can compare before installing rather
# than after: of stack-up's governance routines it runs the FinOps export
# (focus-export, both gateway doors, invariant 80), the error budget
# (verdryx-slo, invariant 66), the identity-anomaly sweep (idryx-detect, once a
# day, invariant 103), the chain verifier and the record seal; the quality-drift
# check starts once you name a baseline (invariant 104), the crypto-inventory
# trend runs on no schedule here, and the fire drill is a template a person runs.
# See the README's "What this box does not run" section for the rest of the
# comparison, including the memory plane.
#
# The gateway is published to the host's loopback only, until you say
# otherwise. Publishing an enforcement plane to the internet is a decision, not
# a default, so it is one word you type rather than one you inherit:
#
#   GATEWAY_BIND=0.0.0.0 ./install.sh     # first run: agents elsewhere can call it
#
# A browser for the egress plane is the other opt-in, and it is opt-in for a
# size rather than for a risk: about 1 GB against 15 MB. Without it the fetcher
# runs no JavaScript, which is right for most boxes and wrong for agents that
# read pages assembled in the browser.
#
#   WITH_BROWSER=1 ./install.sh           # also builds stack.invalid/scopyx-browser:dev
#   WITH_RECORD=0 ./install.sh            # turns the record plane off (on by default, from the pinned image)
#   WITH_TYPED=1 ./install.sh             # pulls AND starts the typed plane (stub backend)
#   TYPED_MODE=jev TYPED_JEV_KEY_FILE=/path/to/key ./install.sh
#   TYPED_MODE=own-model TYPED_MODEL_URL=http://host.docker.internal:11434/v1 \
#     TYPED_MODEL_NAME=qwen2.5:7b ./install.sh
#   TYPED_TRAINING=1 (with any typed mode above) also switches on typryx's local
#     training log, in a volume on this box; off unless you ask, 0 turns it off
#   WITH_DELEGATION=1 ./install.sh        # pulls AND starts vouchryx
#   WITH_CLOSURE=1 ./install.sh           # one secret the gateway and the console
#     share, so a person can close a retained reservation with evidence; off
#     unless asked. See section 3d and the README.
#   TYPED_RISK_SIGNAL=1 (with any typed answers above, never with them off) also
#     starts typryx's wardryx-proxy and points ONLY the MCP broker's policy
#     client at it, so a tool call carries typryx's risk class to wardryx; it
#     is off unless you ask, 0 turns it off. See section 0b and the README.
#   SLO_SIGNAL=0 ./install.sh             # on unless you say so: an agent whose error
#     budget is spent has its calls put to a person. SLO_HOLD_TARGET=agent://acme.example/*
#     (or a comma-separated list of globs, one rule each) narrows the rule, =none measures
#     and records without holding. See the README.
#   ROUTINE_VERDRYX_BASELINE=release-7 ./install.sh   # check quality drift against
#     this verdryx baseline every hour; kept in .env, and an empty value ends it
#   TOOL_HOLD=0 ./install.sh              # on unless you say so: an agent's tool call that
#     nothing grants waits for a person, and model calls pass. ./install.sh agent-allow
#     <agent> <tool[,tool]|all> --why 'text' grants it. See the README.
#   RUN_BUDGET_CEILING_USD=2.50 ./install.sh   # the most a caller can make one
#     run's budget (tokenfuse 1.5.0), 5.00 unless you say otherwise
#   TOKENFUSE_FIREWALL=shadow ./install.sh     # the agent firewall: enforce (the
#     default), shadow or off; see section 0d and the README
#   TOKENFUSE_PII_CONFIG=/path/pii.json ./install.sh   # the countries whose personal
#     numbers every gateway and the MCP broker look for; kept on a re-run, `off` ends it.
#     How far they go is TOKENFUSE_DLP_PII. See docs/what-comes-up.md
#   TOKENFUSE_DLP_UNREAD=note ./install.sh   # let files no scanner reads (PDFs, archives,
#     office documents, sound, film) go on; the default, pictures, refuses them and lets
#     pictures go on, refuse stops pictures too; kept on a re-run
#   CLIENT_KEYS_FILE=/path/keys.txt IDENTITY_MAP_FILE=/path/identity.json ./install.sh
#     # who may call the gateway (secret:key_id lines) and which agent ids and
#     # unit each key speaks for; kept on a re-run, checked by the gateway image
#     # itself before anything restarts. Given neither, the installer mints a key
#     # for the console's copilot, one for the operator's agent (written to
#     # $STACK_DIR/agent-key) and one per agent AGENT_NAMES=a,b names (written to
#     # $STACK_DIR/agent-keys/<name>), each bound to exactly its own agent id: the
#     # gateway never answers a caller without a key. See section 0f.
#   OPENAI_DOOR=1 OPENAI_DOOR_UPSTREAM=https://api.openai.com/v1/chat/completions \
#     OPENAI_DOOR_CLIENT_KEYS_FILE=/path/keys.txt OPENAI_DOOR_IDENTITY_MAP_FILE=/path/map.json ./install.sh
#     # a second gateway on port 4110 for agents that speak the OpenAI wire, with
#     # keys and a map of its own; off unless asked, 0 turns it off. See section 0g.
#
# The typed-answer plane (typryx) answers a typed question from one of the
# templates baked into its image, with a probability for every option. The
# operator chooses where the answers come from, TYPED_MODE, and what leaves
# the box depends on it (section 0b below, and README, "Typed answers: choose
# where your data goes"):
#
#   TYPED_MODE=jev        the named fields of each question go to TypeSafe's
#                         hosted API; needs TYPED_JEV_KEY_FILE, a PATH to a
#                         file holding the key (metered, and never the default)
#   TYPED_MODE=own-model  a model server you run (Ollama, vLLM); needs
#                         TYPED_MODEL_URL (ending in /v1) and TYPED_MODEL_NAME,
#                         optionally TYPED_MODEL_KEY_FILE; nothing leaves your
#                         own hardware
#   TYPED_MODE=off        typryx is not installed (the default)
#
# WITH_TYPED=1 with no TYPED_MODE is unchanged: typryx on its free, deterministic
# stub backend, which makes no outbound call, recorded as TYPED_MODE=stub. With a
# terminal and nothing set,
# the installer asks. Without one, the choice is the environment's alone.
#
# WITH_TYPED=1 also brings up tokenfuse's MCP broker in front of it
# (tokenfuse-mcp-broker, same pinned image as the gateway, unchanged code,
# fronting typryx by configuration alone), bound to ${GATEWAY_BIND:-127.0.0.1}
# like the gateway itself: closed by default, one word to widen. This is the
# one profile this launcher starts on its own rather than leaving for a
# second manual `docker compose --profile typed up -d` (the way `record` and
# `egress` still do), so install.sh's own end-of-run checks can verify it.
#
# The delegation plane (vouchryx) lets the gateway verify a PROVED delegation
# chain instead of trusting a claimed one. It is off by default and needs the
# operator to name the trusted upstream issuer(s) that mint the subject and
# actor tokens it exchanges: VOUCHRYX_TRUSTED_ISSUERS, one `iss|aud|jwks-path`
# per line, the jwks-path readable inside ./delegation. With neither that nor
# WITH_DELEGATION_DEMO_ISSUER=1 (a clearly-labelled, self-signed issuer for
# trying this out, never a production posture), WITH_DELEGATION=1 refuses
# before anything starts, naming what is missing. Like WITH_TYPED, this
# brings vouchryx up on its own rather than leaving it for a second manual
# command, because the gateway needs its JWKS on disk before it can start.
#
# Re-running never changes an existing box: the value lives in .env from the
# first run, and .env is left alone.
#
# Each run writes a line to $STACK_DIR/.install-history. A tree whose rollback index is
# below what the box has run is refused before anything changes, with the way through:
#
#   ALLOW_ROLLBACK=1 ROLLBACK_REASON='why' ./install.sh
#
# That is a guard against mistakes, not against an attacker. See the README, "Going
# backwards by mistake".
#
# Requires: a Debian or Ubuntu host, root, and outbound internet. Everything
# else it installs. Every image is PULLED from ghcr.io and nothing is compiled.
# `BUILD_FROM_SOURCE=1`
# restores the old behaviour, and that path is the one that costs roughly 3GB
# of disk and a long wait, most of it Rust.
set -euo pipefail

# What this run makes is read by containers that run as other users, so their modes never come from the caller's
# shell: under `umask 077` a re-key left custody's socket directories closed and every call was refused. A secret
# is written under its own `umask 077` and given its mode where it is made.
umask 022

# The image definitions come from stack-k8s as a whole, because some of them
# need files beside the Dockerfile (see the fetch below). Only BUILD_FROM_SOURCE
# reads them: every image the stack runs is pulled, pinned by digest and
# verified (CLAUDE.md invariant 44).
REPO_TARBALL="${REPO_TARBALL:-https://api.github.com/repos/TAIPANBOX/stack-k8s/tarball/main}"
STACK_DIR="${STACK_DIR:-/opt/agent-stack}"
SRC_DIR="${SRC_DIR:-$STACK_DIR/src}"
# The file this script was read from, taken here at the top level: inside a function bash 5.2 reports
# BASH_SOURCE[0] as `main` when the script came on stdin, and a file of that name in the current directory
# would then pass for a tree (invariant 84). Empty for a piped script.
SELF="${BASH_SOURCE[0]:-}"
CONSOLE_TOKEN="${CONSOLE_TOKEN:-}"   # optional: only for a private fork of the console
CONSOLE_USER="${CONSOLE_USER:-ops}"
# The host interface Docker publishes the gateway on. Loopback by default: a
# box that just ran an install script should not acquire an internet-facing
# enforcement plane because nobody typed anything. Set 0.0.0.0 (or a specific
# address) to let agents on other machines reach it. This is NOT the address
# the gateway process listens on inside its container: that one is 0.0.0.0 in
# compose.yaml and has to be, because loopback inside a container is
# unreachable even from the container beside it.
GATEWAY_BIND="${GATEWAY_BIND:-127.0.0.1}"
# The one helper image the installer, `status` and their checks run themselves: some of those calls mount a volume
# of this box, and some are handed a credential on stdin, so it is named by its bytes and not by a tag. It is the
# busybox compose.yaml runs, so a box that has the stack has it too, offline included. CLAUDE.md invariant 44, gate
# scripts/images-are-digest-pinned.sh.
BUSYBOX_IMAGE=busybox:1.36@sha256:73aaf090f3d85aa34ee199857f03fa3a95c8ede2ffd4cc2cdb5b94e566b11662
readonly BUSYBOX_IMAGE
# Where the gateway is actually reached from outside its own container: the
# bind with 0.0.0.0 mapped to loopback (every address includes it) and an
# IPv6 literal bracketed, as a URL needs. Both section 8's own health check and
# the delegation plane's TOKENFUSE_DELEGATION_URL (the origin a hand-off proof's
# DPoP `htu` is checked against) need the identical answer; two copies of this
# case statement disagreeing would be the same trap CLAUDE.md's WARDRYX_DB story
# already names, one variable over.
#
# A function, called again after every read of .env, and not a value computed
# once here. The bind this run was given is only the bind the box HAS on a first
# install: on a re-run `.env` is read over it (the README's way to change the
# bind on an installed box is to edit GATEWAY_BIND there), and a probe worked
# out before that read the environment's default, loopback, and FAILed `gateway
# answers on 127.0.0.1:4100` on a healthy box whose gateway is published on one
# other address (measured 2026-10-13, Debian 13: FAIL with nothing in the
# environment, ok with GATEWAY_BIND exported, `curl http://192.168.1.10:4100/healthz`
# 200 throughout). The same stale value would have minted
# TOKENFUSE_DELEGATION_URL from the wrong address. CLAUDE.md invariant 11, gate
# scripts/bind-is-honoured.sh.
# gateway-probe: begin
gateway_probe_resolve() {
  # Set to nothing in .env it is loopback, which is how compose.yaml publishes it.
  GATEWAY_BIND="${GATEWAY_BIND:-127.0.0.1}"
  case "$GATEWAY_BIND" in
    0.0.0.0) GATEWAY_PROBE=127.0.0.1 ;;
    *:*)     GATEWAY_PROBE="[$GATEWAY_BIND]" ;;
    *)       GATEWAY_PROBE="$GATEWAY_BIND" ;;
  esac
}
# gateway-probe: end
gateway_probe_resolve

say()  { printf '\n\033[1m>> %s\033[0m\n' "$*"; }
note() { printf '   %s\n' "$*"; }
die()  { EXPLAINED=1; printf '\n\033[1;31m!! %s\033[0m\n' "$*" >&2; exit 1; }
ENV_TMP="" device_tmp="" PII_CONFIG_TMP=""   # private directories, removed by the trap below when a run is cut short
EXPLAINED=0   # set by die(), so a diagnosed failure is not narrated twice

# Nothing here is allowed to fail silently. Under `set -e` an unhandled
# failure ends the script wherever it happens, and a script that ends
# mid-sentence is the worst thing to hand someone who is installing an
# enforcement plane: it looks like it finished. This says which line died and
# with what, every time, including the signals that `set -e` turns into
# invisible exits (141 is SIGPIPE, and it is a real hazard in a pipeline that
# ends in `head`).
# rc is assigned in this same trap string, which shellcheck does not look inside.
# shellcheck disable=SC2154
trap 'rc=$?; rm -rf ${ENV_TMP:+"$ENV_TMP"} ${device_tmp:+"$device_tmp"} ${PII_CONFIG_TMP:+"$PII_CONFIG_TMP"}; { [ $rc -eq 0 ] || [ "${EXPLAINED:-0}" = 1 ]; } && exit $rc
      printf "\n\033[1;31m!! install.sh stopped at line %s (exit %s)\033[0m\n" "$LINENO" "$rc" >&2
      [ $rc -eq 141 ] && printf "   exit 141 is SIGPIPE: a pipeline ended early. This is a bug in the installer, please report it.\n" >&2
      printf "   Nothing is half-configured that a re-run will not redo: this script is safe to run again.\n" >&2
      exit $rc' EXIT

# env-judge: begin
# .env is the operator's file, and nothing here runs it. It holds what an operator typed, what an outside service
# answered on the first install, and what every earlier release wrote. It is read once, as text, into a private
# copy; each value a shell would give without running anything is written out again as NAME='value', every quote
# escaped, and THAT file is what the installer, `status` and the agent-* commands source. The operator's file is
# never sourced and never changed by the reading. CLAUDE.md invariant 101, gate scripts/env-sources-cleanly.sh.
#
# The names a line of .env may set in this shell: what compose.yaml interpolates, what this script keeps there, and
# the few run options read after .env is. Any other name is compose's to read, straight from the file, and never
# reaches a variable of this script, PATH, IFS or BASH_ENV. The gate compares the list with both files.
ENV_SETTINGS="
ACME_EMAIL AGENT_CONFORM_IMAGE ALERT_CONSOLE_URL ALERT_MIN_SEVERITY ALERT_TO APPROVAL_SECRET BEDROCK_REGION
BROKER_GATEWAY_KEY_FILE BROKER_TAINT_GATEWAY BROKER_UPSTREAM_LABELS CADDY_IMAGE CLOSURE_SECRET
CLOSURE_SECRET_FILE CLOUDFLARE_API_TOKEN CLOUD_ADMIN CLOUD_KEYS CONSOLE_DOMAIN CONSOLE_IMAGE CONSOLE_REVOKE_KEY
CONSOLE_USER COSTCREW_CEILING COSTCREW_IMAGE COSTCREW_OWNER FIRST_DEVICE FOCUS_EXPORT_INTERVAL GATEWAY_ADMIN
GATEWAY_AGENT_KEY GATEWAY_AGENT_KEYS GATEWAY_AGENT_NAMES GATEWAY_BIND GATEWAY_CLIENT_KEYS GATEWAY_COSTCREW_KEY
GATEWAY_DECLASSIFY_KEY GATEWAY_IDENTITY_MAP GATEWAY_IDENTITY_MINTED GATEWAY_KEYS_PER_AGENT GATEWAY_PII_CONFIG
GATEWAY_UPSTREAM_KEY_FILE GENARYX_COPILOT_FUSE_KEY GENARYX_COPILOT_MODEL HERALDYX_IMAGE HERALDYX_PULSE_HOURS
HERALDYX_QUIET HERALDYX_TZ IDRYX_IMAGE IDRYX_TRUST_DOMAIN KEYRYX_IMAGE KEYRYX_WITNESS_DELEGATION_ROOT_PIN KEY_BURST KEY_CONCURRENCY KEY_RPS
MCP_BROKER_DELEGATION_AUDIENCE MCP_BROKER_DELEGATION_ORIGINS MCP_BROKER_DELEGATION_URL MOCKRYX_IMAGE OPENAI_DOOR
OPENAI_DOOR_CLIENT_KEYS OPENAI_DOOR_IDENTITY_MAP OPENAI_DOOR_PROVIDER OPENAI_DOOR_UPSTREAM
OPENAI_DOOR_UPSTREAM_KEY_FILE POLICY_DB_DSN POLICY_DB_PASSWORD RECORD_SEAL_INTERVAL RECORD_TRUST_DOMAIN
ROUTINE_INTERVAL ROUTINE_SLO_INTERVAL ROUTINE_SLO_WINDOW ROUTINE_VERDRYX_BASELINE RUN_BUDGET_CEILING_USD
SCOPYX_BACKEND SCOPYX_BROWSER_APPARMOR SCOPYX_BROWSER_IMAGE SCOPYX_EXTERNAL_ENDPOINT SCOPYX_EXTERNAL_KEY
SCOPYX_IMAGE SCOPYX_KEYS SCOPYX_MAX_FETCHES_PER_HOUR SCOPYX_WARDRYX_KEY SLO_HOLD_TARGET SLO_SIGNAL SMTP_FROM
SMTP_HOST SMTP_PASS SMTP_TLS SMTP_USER TOKENFUSE_AGENT_TOKENS TOKENFUSE_AGENT_TOKENS_STATIC_KEYS
TOKENFUSE_CLOUD_IMAGE TOKENFUSE_DELEGATION_AUDIENCE TOKENFUSE_DELEGATION_ISSUER TOKENFUSE_DELEGATION_JWKS
TOKENFUSE_DELEGATION_JWKS_URL TOKENFUSE_DELEGATION_ORIGINS TOKENFUSE_DELEGATION_REVOCATIONS
TOKENFUSE_DELEGATION_REVOCATIONS_INTERVAL_MS TOKENFUSE_DELEGATION_URL TOKENFUSE_DLP_PII TOKENFUSE_DLP_UNREAD TOKENFUSE_FIREWALL
TOKENFUSE_IMAGE TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS TOKENFUSE_MCP_KEYS TOKENFUSE_MCP_SECRETS
TOKENFUSE_MCP_SECRET_SCOPES TOOL_HOLD TOOL_HOLD_PREVIEW TRAILRYX_IMAGE TRAILRYX_KEYRYX_KID TYPED_MODE TYPED_RISK_ASK_TIMEOUT_MS
TYPED_RISK_SIGNAL TYPED_RISK_WARDRYX_MODE TYPED_RISK_WARDRYX_URL TYPRYX_BACKEND TYPRYX_IMAGE TYPRYX_JEV_KEY_FILE
TYPRYX_KEYS TYPRYX_OPENAI_KEY_FILE TYPRYX_OPENAI_MAX_COMPLETION_TOKENS TYPRYX_OPENAI_MODEL
TYPRYX_OPENAI_REASONING_EFFORT TYPRYX_OPENAI_TOP_LOGPROBS TYPRYX_OPENAI_URL TYPRYX_TIMEOUT_MS
TYPRYX_TRAINING_DIR VOUCHRYX_AGENTS VOUCHRYX_AGENTS_FILE VOUCHRYX_ALLOWED_AUDIENCES VOUCHRYX_IMAGE
VOUCHRYX_ISSUER VOUCHRYX_KEYRYX_CONSUMER VOUCHRYX_KEYRYX_CREDENTIAL_FILE VOUCHRYX_KEYRYX_ROOT_PIN
VOUCHRYX_KEYRYX_SOCKET VOUCHRYX_KEYRYX_URL VOUCHRYX_PEER_AGENTS VOUCHRYX_PEER_AUDIENCE VOUCHRYX_PEER_BUDGET_USD
VOUCHRYX_PEER_ISSUER VOUCHRYX_PEER_JWKS_SHA256 VOUCHRYX_PEER_REVOCATIONS VOUCHRYX_PEER_REVOCATIONS_URL
VOUCHRYX_REVOKE_KEYS VOUCHRYX_SIGNER VOUCHRYX_TRUSTED_ISSUERS VOUCHRYX_WORKLOAD_ISSUERS WARDRYX_ADMIN
WARDRYX_AGENT_TOKEN_AUDIENCES WARDRYX_AGENT_TOKEN_DOOR_ORIGINS WARDRYX_AGENT_TOKEN_ISSUER
WARDRYX_AGENT_TOKEN_JWKS_URL WARDRYX_AGENT_TOKEN_REVOCATION_URL WARDRYX_APPROVAL_V2_UNTIL WARDRYX_APPROVER_JWKS
WARDRYX_GATEWAY WARDRYX_IMAGE WARDRYX_KEYS WARDRYX_PREVIEW_RECIPIENT WARDRYX_SIGNAL_EVENTS
WARDRYX_SIGNAL_EVENTS_MAX_AGE WG_BIND WG_ENDPOINT_HOST WG_IFACE WG_IMAGE WG_LISTEN_PORT WITH_BROWSER
WITH_CLOSURE WITH_DELEGATION WITH_DELEGATION_DEMO_ISSUER WITH_EGRESS
"
# What v1.1.9 to v1.1.12 wrote with no quotes round a `|`: the one bare value a release left, read as its text.
ENV_BARE=" TOKENFUSE_MCP_SECRET_SCOPES "
ENV_FAULTS=""
ENV_TMP=""
# env_copy FILE COPY: FILE's bytes, read once. It must be a regular file and no link, and belong to root (or to the
# user running this) with nobody else allowed to write to it, and what is copied is the file that was looked at: the name is compared with the open file.
# Nothing here writes FILE: the only thing written is the copy.
# shellcheck disable=SC2094
env_copy() { # FILE COPY
  local open named owner mode
  if [ -L "$1" ]; then echo "it is a link, and what a link names can be changed under it: put the file itself there"; return 1; fi
  if [ ! -f "$1" ]; then echo "it is not a regular file"; return 1; fi
  {
    # GNU stat, then BSD's: device, inode, owner and mode of the open file, and of the name without following it.
    open="$(stat -L -c %d:%i:%u:%a /dev/fd/9 2>/dev/null || stat -f %d:%i:%u:%Lp <&9)" || { echo "its owner could not be read"; return 1; }
    named="$(stat -c %d:%i:%u:%a -- "$1" 2>/dev/null || stat -f %d:%i:%u:%Lp "$1")" || named=""
    if [ "$open" != "$named" ]; then echo "it changed while it was being read"; return 1; fi
    mode="${open##*:}"; owner="${open%:*}"; owner="${owner##*:}"
    if [ "$owner" != 0 ] && [ "$owner" != "$EUID" ]; then echo "it belongs to uid $owner, not to root: read it, then run chown root:root $STACK_DIR/.env"; return 1; fi
    if [ $((8#$mode & 8#022)) -ne 0 ]; then echo "its group or every user of this machine can write to it (mode $mode): read it, then run chmod 600 $STACK_DIR/.env"; return 1; fi
    cat <&9 >"$2" || { echo "it could not be read"; return 1; }
  } 9<"$1" || return 1
}
# env_read COPY OUT: writes OUT, or prints one line for each place where the value a shell would give is not certain
# or would run something, and is false. It names the line and the variable, never the value. Read: a plain value, one
# between single quotes (over several lines too), one between double quotes with $NAME or ${NAME} of a variable set
# above it, a comment, a blank line, `export`, a line that ends in CR LF. Each refusal says what to write. Refused: the rest, a line joined to the next by a backslash included.
env_read() { # COPY OUT
  local faults
  # tr writes to cmp and to nothing else: both only read the copy.
  # shellcheck disable=SC2094
  if ! LC_ALL=C tr -d '\000' <"$1" | cmp -s - "$1"; then echo "line 1: the file holds a NUL byte"; return 1; fi
  : >"$2" || { echo "line 1: no private file could be written"; return 1; }
  faults="$(LC_ALL=C awk -v out="$2" -v known="${ENV_SETTINGS//$'\n'/ }" -v bare="$ENV_BARE" '
    function fault(why, fix) { printf "line %d%s: %s (%s)\n", NR, (name == "" ? "" : " (" name ")"), why, (fix == "" ? "put the value between single quotes" : fix); bad = 1; any = 1 }
    # Which variable, when that is a name of this machine or a setting; another may be a piece of a password.
    function which_var(v) { return ((v in ENVIRON) || (v in vals) || index(known, " " v " ")) ? "$" v : "a $NAME" }
    function shell_owned(v) { return v ~ /^(_|RANDOM|SRANDOM|SECONDS|EPOCHSECONDS|EPOCHREALTIME|LINENO|OPTIND|OPTARG|HISTCMD|UID|EUID|PPID|GROUPS|DIRSTACK|FUNCNAME|PIPESTATUS|SHELLOPTS|BASH.*|COMP_.*)$/ }
    function value_of(v) {
      if (shell_owned(v)) { fault("uses " (v ~ /^(RANDOM|SECONDS|UID|EUID|PPID|LINENO)$/ ? "$" v : "a $NAME") ", which the shell sets itself", "write the value itself, or single quotes if a $ is meant"); return "" }
      if (!(v in vals)) { fault("uses " which_var(v) ", which no line above sets", "write the full path or value, or single quotes if a $ is meant"); return "" }
      return vals[v]
    }
    function keep(v,   out_v, k) {
      vals[name] = v
      if (index(known, " " name " ")) {
        # No gsub and no split: awks differ on a backslash in the one and on a line break in the other.
        out_v = ""
        while ((k = index(v, "\047")) > 0) { out_v = out_v substr(v, 1, k - 1) "\047\\\047\047"; v = substr(v, k + 1) }
        lines[++kept] = pre name "=\047" out_v v "\047"
      }
    }
    # As compose reads the file: CR LF ends a line (between quotes the CR is part of the value), and a byte order mark may open the file. The checks that
    # look a setting up by its name read lines, so a mark right before a setting is refused, not read past.
    NR == 1 && substr($0, 1, 3) == "\357\273\277" {
      $0 = substr($0, 4)
      if ($0 !~ /^[ \t]*(#.*)?\r?$/) { fault("a byte order mark stands before the first setting", "put an empty line above it, or save the file as UTF-8 with no mark"); next }
    }
    { rest = $0; bad = 0 }
    q == "" {
      name = ""; val = ""; pre = ""
      if (rest ~ /^[ \t]*(#.*)?\r?$/) next
      sub(/^[ \t]+/, "", rest)
      if (sub(/^export[ \t]+/, "", rest)) pre = "export "
      if (rest !~ /^[A-Za-z_][A-Za-z0-9_]*=/) { fault("it is not NAME=value", "write it so, or remove it"); next }
      name = substr(rest, 1, index(rest, "=") - 1)
      rest = substr(rest, length(name) + 2)
      first = substr(rest, 1, 1)
      if (index(bare, " " name " ")) sub(/\r$/, "", rest)
      if (index(bare, " " name " ") && first != "\047" && first != "\"" && rest ~ /[|]/ && rest !~ /[&;<>()`$ \t\\\047"]/) { keep(rest); next }
    }
    {
      n = length(rest)
      for (i = 1; i <= n; i++) {
        c = substr(rest, i, 1); two = substr(rest, i + 1, 1)
        if (q == "s") { if (c == "\047") q = ""; else val = val c; continue }
        if (q == "d") {
          if (c == "\"") q = ""
          else if (c == "\\") {
            if (two == "") { fault("a line joined to the next one by a backslash", "write it on one line"); break }
            if (index("$`\"\\", two)) { val = val two; i++ } else val = val c
          }
          else if (c == "`") { fault("a command between backticks"); break }
          else if (c == "$") {
            if (two == "(" || two == "[") { fault("a command or an expression inside double quotes"); break }
            if (two == "{") {
              if (!match(substr(rest, i), /^[$][{][A-Za-z_][A-Za-z0-9_]*[}]/)) { fault("more than a plain ${NAME} inside double quotes"); break }
              len = RLENGTH; val = val value_of(substr(rest, i + 2, len - 3)); i += len - 1
            }
            else if (match(substr(rest, i + 1), /^[A-Za-z_][A-Za-z0-9_]*/)) { len = RLENGTH; val = val value_of(substr(rest, i + 1, len)); i += len }
            else if (two ~ /^[0-9@*#?$!-]$/) { fault("a parameter of the shell inside double quotes"); break }
            else val = val c
            if (bad) break
          }
          else val = val c
          continue
        }
        if (c == "\r" && i == n) break
        if (c == "\047") q = "s"
        else if (c == "\"") q = "d"
        else if (c == " " || c == "\t") {
          if (substr(rest, i) !~ /^[ \t]+(#.*)?\r?$/) fault("more than one word, outside quotes")
          break
        }
        else if (c == "\\" && two == "\047") { val = val two; i++ }
        else if (index("|&;<>()`$\\", c)) { fault("a character the shell acts on, outside quotes"); break }
        else if (c == "~" && (i == 1 || substr(rest, i - 1, 1) == ":")) { fault("a ~ the shell would turn into a directory, outside quotes", "write the full path"); break }
        else val = val c
      }
      # A faulty line is judged once, and the next is read as a line of its own.
      if (bad) { q = ""; open = 0; next }
      if (q != "") { if (!open) open = NR; val = val "\n"; next }
      open = 0
      keep(val)
    }
    END {
      if (q != "") { printf "line %d (%s): a quote that is never closed (close it)\n", open, name; any = 1 }
      if (!any) for (i = 1; i <= kept; i++) print lines[i] >out
    }
  ' "$1")" || { echo "line 1: the file could not be read"; return 1; }
  [ -n "$faults" ] || return 0
  printf '%s\n' "$faults"
  return 1
}
# env_load FILE: sets this shell's settings from FILE, or is false with the reason in ENV_FAULTS on one line and
# nothing set. What it sources is the file env_read wrote, in a directory only this user can enter.
env_load() { # FILE
  # The settings are sourced in the C locale. In a locale of more than one byte to a character, bash can take the
  # quote that closes a value as the end of a character the value left unfinished, and read on past it.
  local rc=0 LC_ALL=C
  ENV_TMP="$(mktemp -d)" || { ENV_FAULTS="no temporary directory could be made"; return 1; }
  ENV_FAULTS="$(env_copy "$1" "$ENV_TMP/copy" && env_read "$ENV_TMP/copy" "$ENV_TMP/settings")" || rc=1
  if [ "$rc" = 0 ]; then
    # shellcheck disable=SC1091  # written by env_read just above
    . "$ENV_TMP/settings"
  fi
  [ "$rc" = 0 ] || [ -n "$ENV_FAULTS" ] || ENV_FAULTS="it could not be opened or read by this user"
  rm -rf "$ENV_TMP"
  ENV_TMP=""
  ENV_FAULTS="${ENV_FAULTS//$'\n'/; }"
  return "$rc"
}
# env_preflight: the same reading and the same judgement of the two addresses, in a shell of its own, before a run
# changes anything. A refusal later would leave a new tree beside the containers of the old one.
env_preflight() {
  [ -e "$STACK_DIR/.env" ] || [ -L "$STACK_DIR/.env" ] || return 0
  ( trap 'rm -rf ${ENV_TMP:+"$ENV_TMP"}' EXIT
    env_load "$STACK_DIR/.env" \
      || die "$STACK_DIR/.env was not read: $ENV_FAULTS. Correct it there and run this again. Nothing was changed."
    env_addresses "Nothing was changed." ) || { EXPLAINED=1; exit 1; }
}
env_addresses() { # WHAT WAS CHANGED
  [ -z "${GATEWAY_BIND:-}" ] || host_or_address "$GATEWAY_BIND" \
    || die "GATEWAY_BIND in $STACK_DIR/.env is not an address. Correct it there and run this again. $1"
  [ -z "${WG_ENDPOINT_HOST:-}" ] || host_or_address "$WG_ENDPOINT_HOST" \
    || die "WG_ENDPOINT_HOST in $STACK_DIR/.env is neither an address nor a host name, and it goes into the config of every device this box issues. Correct it there and run this again. $1"
}
# env_quotable NAME...: a value this run was given goes into .env between single quotes, so it holds none, and no
# line break. compose reads no escaped quote there.
env_quotable() {
  local n
  for n in "$@"; do
    case "${!n:-}" in
      *\'*|*$'\n'*|*$'\r'*) die "$n holds a single quote or a line break, which cannot be written to .env for both of its readers. Leave $n empty here and write that line into $STACK_DIR/.env yourself afterwards, between double quotes. Nothing was written to .env." ;;
    esac
  done
}
public_address() { # VALUE: whether it is exactly one IPv4 or IPv6 address, and nothing else
  local o='(0|[1-9][0123456789]?|1[0123456789][0123456789]|2[01234][0123456789]|25[012345])' h='[0123456789abcdefABCDEF]{1,4}' v="$1" left right n
  local -a groups
  if [[ "$v" =~ ^$o\.$o\.$o\.$o$ ]]; then return 0; fi
  case "$v" in
    *:::*|*::*::*) return 1 ;;
    *::*)
      left="${v%%::*}" right="${v#*::}"
      [[ "$left" =~ ^($h(:$h)*)?$ ]] && [[ "$right" =~ ^($h(:$h)*)?$ ]] || return 1
      IFS=: read -r -a groups <<<"$left:$right"
      n=0
      for left in "${groups[@]}"; do [ -z "$left" ] || n=$((n + 1)); done
      [ "$n" -le 7 ] ;;
    *) [[ "$v" =~ ^$h(:$h){7}$ ]] ;;
  esac
}
# What a person may name an address by: a host name, an IPv4 address, or an IPv6 one, bracketed or with its zone.
# It goes into a published port, into a device's config and into a URL, so it holds the characters of one only.
host_or_address() { # VALUE
  [[ "$1" =~ ^[][A-Za-z0-9._:%-]+$ ]]
}
# Whether an address can be one the internet sees: not this host's own loopback or "any", not private, shared,
# link-local or multicast. An answer of that kind from an outside service is a wrong answer.
outside_address() { # ADDRESS, one public_address takes
  case "$1" in
    0.*|10.*|127.*|169.254.*|192.168.*|22[4-9].*|23[0-9].*|24[0-9].*|25[0-5].*) return 1 ;;
    172.1[6-9].*|172.2[0-9].*|172.3[01].*) return 1 ;;
    100.6[4-9].*|100.[7-9][0-9].*|100.1[01][0-9].*|100.12[0-7].*) return 1 ;;
    *.*) return 0 ;;
    [23]???:*) return 0 ;;   # 2000::/3, the global unicast range
    *) return 1 ;;
  esac
}
# Sets PUBLIC_IP: the address an outside service sees this box at, when its answer is one address the internet can
# see; else the first address this host lists; else loopback. The answer crosses the internet
# and ends in .env.
public_ip_find() {
  local seen one
  PUBLIC_IP=""
  seen="$(curl -fsS -m5 https://api.ipify.org 2>/dev/null)" || seen=""
  if public_address "$seen" && outside_address "$seen"; then PUBLIC_IP="$seen"; return 0; fi
  [ -z "$seen" ] || note "the service asked for this box's public address did not answer with a public address, so its answer was dropped"
  seen="$(hostname -I 2>/dev/null)" || seen=""
  while IFS= read -r one; do
    if loopback_host "$one"; then continue; fi
    if public_address "$one"; then PUBLIC_IP="$one"; return 0; fi
  done <<<"$(tr -s ' \t' '\n' <<<"$seen")"
  PUBLIC_IP=127.0.0.1   # wg_endpoint_settle says so where .env then holds no endpoint of the operator's
}
# Whether an endpoint names the machine that reads it, which no other device can dial.
loopback_host() { # HOST
  case "$1" in ''|127.*|0.0.0.0|::|::1|'[::]'|'[::1]'|localhost|localhost.) return 0 ;; esac
  return 1
}
# A run that found no address leaves a line of its own beside the loopback it wrote. The next run that finds one
# puts it there, and only there: a WG_ENDPOINT_HOST with no such line is the operator's, whatever it says.
WG_PLACEHOLDER='# wg-endpoint: placeholder. No address of this box was found; the next run that finds one writes it.'
wg_endpoint_settle() { # HAD: 1 when .env held WG_ENDPOINT_HOST before this run
  local tmp
  if loopback_host "$PUBLIC_IP"; then
    [ "$1" = 1 ] || printf '%s\n' "$WG_PLACEHOLDER" >>.env
    grep -qxF -- "$WG_PLACEHOLDER" .env || return 0
    note "no address of this box was found, so WG_ENDPOINT_HOST is a placeholder and no device is issued: run this again"
    note "  when the box has an address, or set WG_ENDPOINT_HOST in .env to the address or name a phone dials"
    return 0
  fi
  grep -qxF -- "$WG_PLACEHOLDER" .env || return 0
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  awk -v mark="$WG_PLACEHOLDER" -v ip="$PUBLIC_IP" '
    $0 == mark { next }
    $0 == "WG_ENDPOINT_HOST=127.0.0.1" { print "WG_ENDPOINT_HOST=" ip; next }
    { print }' .env >"$tmp" || { rm -f "$tmp"; die "could not read .env to set WG_ENDPOINT_HOST"; }
  cmp -s <(grep -vxF -- "$WG_PLACEHOLDER" .env) "$tmp" \
    || note "this box has an address now: $PUBLIC_IP takes the place of the WG_ENDPOINT_HOST placeholder in .env"
  cat "$tmp" >.env || die "could not update .env"
  rm -f "$tmp"
}
# env-judge: end

# Whether the compose project has a service called NAME, for the `if` that
# decides whether a group of checks or a step applies at all. The list is read to
# its end before anything looks at it, and not piped into `grep -q`: grep exits at
# its first match, compose is still writing the rest of the list, hits the closed
# pipe and exits non-zero, and under `set -o pipefail` that fails the pipeline
# although the name was there (check() in section 8 has the measured case, for a
# log). Here a false answer is quieter than a red check: the console's checks, or
# the broker's, are skipped, and the run still ends "every check passed".
# (gate: scripts/checks-survive-a-closed-pipe.sh lifts this and runs it.)
# compose-has: begin
compose_has() { # NAME
  local out
  out="$("${COMPOSE[@]}" ps --services 2>/dev/null)" || return 1
  grep -qx -- "$1" <<<"$out"
}
# compose-has: end

# A check's command string is evaluated with pipefail OFF, in a subshell, and that
# is deliberate. Several checks read a container's log through a pipe,
# `$DC logs svc 2>&1 | grep -q PATTERN`, and `grep -q` exits at its first match.
# `docker compose logs` is still writing, hits the closed pipe and exits 255, and
# under the `set -o pipefail` this script runs with, that failed the pipeline
# although the line WAS in the log. Measured 2026-10-13 on Debian 13 (Docker
# 26.1.5, Compose 2.26.1): `set -o pipefail; docker compose logs tokenfuse-gateway
# 2>&1 | grep -qF 'client auth: ON (3 key(s))'`, five times, returned 0 255 255 0
# 255; the same without -q, where grep reads everything, 0 five times. It made two
# installs report `FAIL client keys: the gateway holds 3` and `FAIL identity map:
# the gateway reads it` on a healthy box, and it is a race a CI runner happens to
# win. The other direction is worse: a check written the negative way,
# `! $DC logs svc 2>&1 | grep -qE BAD`, read ok while the bad line WAS in the log,
# because the 255 failed the pipeline and `!` turned that into a pass.
#
# So the verdict of a check is its reader's, the last command's, which is what a
# pipeline's status is without pipefail: grep found the line, or it did not. A
# producer that could not run at all leaves the reader nothing to find, so a
# positive check still FAILs, and the one negative check that would read ok on an
# unreadable log (identity map: every key is bound) is paired, on the same log,
# with a positive one that does not. Fixed here once rather than at each pipeline,
# so a check added next month cannot bring the race back.
# (gate: scripts/checks-survive-a-closed-pipe.sh lifts both helpers and runs this
# file's own log checks against a stub docker that exits 255 when its reader goes.)
# check-helpers: begin
check() { # name, command
  [ "$#" -eq 2 ] || die "internal: check() got $# arguments, expected 2 (\$1='${1:-}')"
  if ( set +o pipefail; eval "$2" ) >/dev/null 2>&1; then printf '   ok    %s\n' "$1"; else printf '   FAIL  %s\n' "$1"; fail=$((fail+1)); fi
}
# The same, for a check that reads a container's LOG: retried for up to ten
# seconds. A log line is written once, some milliseconds after the process
# starts, and `docker compose logs` read moments after `up` has once come
# back without a line that was there a minute later: 2026-09-14, an arm64
# box, `gateway exports agent events` FAIL on run 1 with the line stamped
# nine seconds before the check, ok on run 2 with the same container and no
# restart. A one-shot read of a log is a race with the log driver; a check
# that stays red for ten seconds is a real absence.
check_log() { # name, command
  [ "$#" -eq 2 ] || die "internal: check_log() got $# arguments, expected 2 (\$1='${1:-}')"
  local left=10
  while [ "$left" -gt 0 ]; do
    if ( set +o pipefail; eval "$2" ) >/dev/null 2>&1; then printf '   ok    %s\n' "$1"; return 0; fi
    sleep 1; left=$((left - 1))
  done
  printf '   FAIL  %s\n' "$1"; fail=$((fail+1))
}
# check-helpers: end

# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
probe() { docker run --rm --network "$NET" "$BUSYBOX_IMAGE" wget -q -T5 -O /dev/null "$1"; }
# /healthz is 503 while vouchryx holds no certified key, which is a box that issues no token at all. A vouchryx
# this run recreated waits out keyryx's publish-ahead first (compose.yaml, KEYRYX_PUBLISH_AHEAD), so this waits too.
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
vouchryx_can_sign() {
  local left=30
  while [ "$left" -gt 0 ]; do
    probe http://vouchryx:4310/healthz && return 0
    sleep 5; left=$((left - 1))
  done
  return 1
}
# argv-free-http: begin
# A request that carries a credential goes to a throwaway busybox's STDIN and is sent
# with nc. It is never a --header on a command line: docker run, the container's own
# command line and ps would each show the key for as long as the request lasts, and
# a container's command line stays in docker inspect (the 2026-10-17 review's F-015).
# The headers are CRLF-terminated lines in one string, and the body follows a blank
# line. Prints the whole response. (gate: scripts/no-secret-on-argv.sh lifts this block.)
# shellcheck disable=SC2329,SC2317  # invoked indirectly, from http_status() and the checks that call it
http_request() { # method, url, headers (CRLF-terminated, may hold a key), body
  # Content-Length counts BYTES. Under a UTF-8 locale ${#body} counts characters, which
  # is shorter than the bytes sent for any non-ASCII body, so the server would stop reading early.
  local LC_ALL=C
  local method="$1" url="$2" hdrs="$3" body="$4" rest hostport path
  rest="${url#*://}"
  hostport="${rest%%/*}"
  path="/"
  [ "$rest" = "$hostport" ] || path="/${rest#*/}"
  {
    printf '%s %s HTTP/1.1\r\nHost: %s\r\nConnection: close\r\n' "$method" "$path" "$hostport"
    printf '%s' "$hdrs"
    [ -z "$body" ] || printf 'Content-Length: %s\r\n' "${#body}"
    printf '\r\n%s' "$body"
  # nc must not see end-of-input on its stdin before the server has answered: busybox nc
  # closes the connection the moment stdin ends, and the real servers (Go net/http) then
  # cancel the request, so they answer nothing (measured 2026-10-19 against tokenfuse
  # v1.18.0: nc returned 0 and no bytes for healthz and for every key check; wget got 200).
  # So nc reads a FIFO, the request is written into it, and the FIFO stays open until nc
  # exits. No secret is on any argv. With its stdin open this nc does not leave when the server
  # closes: it waits out -w twice, so a request lasts 2 x HTTP_WAIT whatever the server does
  # (measured 2026-11-07, Docker 26.1.5: 20 s at -w 10, and no -w never ended). A caller
  # that talks to a plane answering at once, and runs by hand, names a shorter one.
  } | docker run -i --rm --network "$NET" "$BUSYBOX_IMAGE" \
        sh -c 'f=/tmp/nc-in; mkfifo "$f" || exit 1; nc -w "$3" "$1" "$2" < "$f" & pid=$!; exec 3>"$f"; cat >&3; wait "$pid"' \
        sh "${hostport%%:*}" "${hostport##*:}" "${HTTP_WAIT:-10}"
}
# The status code on a response's first line, 0 when nothing answered.
# shellcheck disable=SC2329,SC2317  # invoked indirectly, from http_status() and the checks that call it
status_of() {
  local line code_
  line="${1%%$'\n'*}"
  read -r _ code_ _ <<<"${line%$'\r'}" || true
  printf '%s' "${code_:-0}"
}
# Prints the HTTP status only, so a check can assert 401 and 403 as PASSES. The
# Authorization header is sent even when the key is empty, as it always was.
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
http_status() { status_of "$(http_request GET "$1" "Authorization: Bearer $2"$'\r\n' "")"; }
# argv-free-http: end
# The status vouchryx gives POST /v1/revoke with an empty body and the given bearer key: 400 when the key is
# one it holds (the body names nobody, so nothing is revoked), 401 when it is not (invariant 82).
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
console_revoke_status() { status_of "$(http_request POST http://vouchryx:4310/v1/revoke "Authorization: Bearer $1"$'\r\n'"Content-Type: application/json"$'\r\n' '{}')"; }

# bus-writers: begin
# CLAUDE.md invariant 83. Every producer on the bus runs under its own uid and writes one stream, and the bus
# directory is root's (invariant 41). That is read from compose.yaml by a gate; this asks the running box. For each
# producer, a throwaway busybox runs as that producer's uid, gid and extra groups (BUS_WRITERS, the same table
# compose.yaml gives the services) against the live events volume, with no network, and must be able to append to
# its own stream and must NOT be able to append to, rename or link another producer's stream, or create a file in
# the bus directory. Appending is `: >>`, which writes no byte; a rename that went through is put back at once. The
# optional add-on's stream is not in the table: the installer does not know the add-on (invariant 24). Every
# attempt runs in a subshell: in busybox sh a failed redirection on `:`, a special builtin, ends the whole shell
# (found on a live box, 2026-11-23, where the first refused append stopped every probe).
BUS_WRITERS="20010:10001:-:tokenfuse.ndjson 20011:10001:-:tokenfuse-openai.ndjson 20012:10001:-:tokenfuse-mcp.ndjson
20013:10001:-:tokenfuse-cloud.ndjson 20001:10001:20001:wardryx.ndjson 20005:10001:-:typryx.ndjson
20002:10001:20002:vouchryx.ndjson 20020:10001:-:verdryx.ndjson 10001:10001:-:console.ndjson
10002:10002:10001:agent-conform.ndjson 20101:20101:-:keyryx-custody.ndjson
20004:10001:-:idryx.ndjson 65532:10001:-:idryx-risk.ndjson"
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
bus_writers_probe() {
  local row uid gid extra stream groups fail=0 out names=()
  # Every stream by name, from the table, never a glob: a uid outside the bus group can enter the 0751
  # directory but not list it, so a glob there would match nothing and prove nothing.
  for row in $BUS_WRITERS; do names+=("${row##*:}"); done
  for row in $BUS_WRITERS; do
    IFS=: read -r uid gid extra stream <<<"$row"
    groups=()
    [ "$extra" = - ] || groups=(--group-add "$extra")
    out="$(docker run --rm --network none --user "$uid:$gid" "${groups[@]}" -v "${NET%_core}_events:/e" "$BUSYBOX_IMAGE" sh -c '
      own="$1"; shift; bad=0
      if [ -e "/e/$own" ]; then
        ( : >>"/e/$own" ) 2>/dev/null || { echo "cannot append to its own $own"; bad=1; }
      else
        echo "its own $own is not on the bus"; bad=1
      fi
      for n in "$@"; do
        [ "$n" = "$own" ] && continue
        f="/e/$n"
        [ -e "$f" ] || continue
        if ( : >>"$f" ) 2>/dev/null; then echo "appended to $n"; bad=1; fi
        # A rename that went through means the directory is open: put it back and stop asking at once, so
        # nothing else is moved on a bus that is already broken.
        if mv "$f" "$f.probe" 2>/dev/null; then mv "$f.probe" "$f"; echo "renamed $n"; exit 1; fi
        if ln "$f" "/e/.probe-link" 2>/dev/null; then rm -f "/e/.probe-link"; echo "linked $n"; bad=1; fi
      done
      if ( : >"/e/.probe-new" ) 2>/dev/null; then rm -f "/e/.probe-new"; echo "created a file on the bus"; bad=1; fi
      exit "$bad"' sh "$stream" "${names[@]}" 2>&1)" || { fail=1; printf '      uid %s (%s): %s\n' "$uid" "$stream" "$(tr '\n' ';' <<<"$out")" >&2; }
  done
  return "$fail"
}
# bus-writers: end
# Same as http_status(), minus the header entirely: an empty bearer token is still a
# credential, and the point of this one is that none was presented at all.
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
codenokey() { docker run --rm --network "$NET" "$BUSYBOX_IMAGE" \
           wget -S -q -T5 -O /dev/null "$1" 2>&1 \
         | awk '/^  HTTP\//{c=$2} END{print c+0}'; }

# install_only check|check_log NAME COMMAND: a check that writes to the stack, or sends it a
# request the stack records. The install runs it; `status` says it skipped it and runs nothing.
install_only() {
  if [ "${STATUS:-0}" = 1 ]; then printf '   skip  %s  (install only: it writes to the stack)\n' "$2"; return 0; fi
  "$@"
}

# env-read: begin
# What the check of the broker's callers (broker_callers_status, CLAUDE.md invariant 75) reads .env with.
# Defined here, before stack_checks, because `status` runs before the rest of this file is read (invariant
# 96); the identity, mint and agent-tokens blocks below call the same two, and the gates lift this block
# with theirs. Writes nothing.
identity_env_get() { # NAME: what .env holds for NAME, single quotes removed
  local v
  [ -f "$STACK_DIR/.env" ] || return 0
  v="$(sed -n "/^$1=/{s///p;q;}" "$STACK_DIR/.env")"
  v="${v%$'\r'}"   # a file with CR LF line ends
  v="${v#\'}"
  v="${v%\'}"
  printf '%s' "$v"
}

# SPEC ID: the secret of the entry for key id ID in a secret:key_id,... list, nothing when there is none.
client_key_secret() {
  local IFS=',' e
  for e in $1; do
    if [ "${e##*:}" = "$2" ]; then printf '%s' "${e%:*}"; return 0; fi
  done
  return 0
}
# env-read: end

# vouchryx-read: begin
# The read-only half of this site's vouchryx settings (CLAUDE.md invariants 88 and 91): the helpers
# that read .env and judge an issuer, and the check of a peer site's settings. Defined here, before
# stack_checks, because `status` runs before the rest of this file is read and asks the same check.
# Writes nothing. The `# vouchryx-issuer:` block below resolves and writes; the gates lift both.
VX_ISSUER_DEFAULT='http://vouchryx:4310'

vx_env_get() { # NAME: what .env holds for NAME, single quotes removed
  local v
  [ -f "$STACK_DIR/.env" ] || return 0
  v="$(sed -n "/^$1=/{s///p;q;}" "$STACK_DIR/.env")"
  v="${v%$'\r'}"   # a file with CR LF line ends
  v="${v#\'}"
  v="${v%\'}"
  printf '%s' "$v"
}

# URL: what vouchryx's own validIssuerURL accepts, narrowed to plain text for the
# shell that sources .env: http or https, a host (a name or a bracketed IPv6
# literal), an optional port, an optional path of URL-safe characters, and no
# userinfo, query, fragment, space, quote or dollar. At most 255 characters. One
# spelling per site: a lower-case host of whole labels with no trailing dot, and a
# port with no leading zero, so two spellings of one address cannot pass as two
# sites' issuers (http://VOUCHRYX:4310 is http://vouchryx:4310 to every resolver).
vx_issuer_ok() {
  local LC_ALL=C label='[a-z0-9]([a-z0-9-]*[a-z0-9])?'
  local re="^https?://(${label}(\\.${label})*|\\[[0-9a-f:.]+\\])(:[1-9][0-9]{0,4})?(/[A-Za-z0-9._~%+-]+)*/?\$"
  [ "${#1}" -le 255 ] && [[ "$1" =~ $re ]]
}

# NAME: true when .env holds more than one line for NAME. compose and the shell that
# sources .env take the last; vx_env_get reads the first, so two would let a check pass
# on a line nothing uses.
vx_env_twice() {
  [ -f "$STACK_DIR/.env" ] || return 1
  [ "$(grep -c "^$1=" "$STACK_DIR/.env")" -gt 1 ]
}

# URL: a peer site's issuer, narrower than this site's own and the rule the cluster launcher applies
# to the same setting: a host of lower-case labels (no bracketed address), a port with no leading
# zero, a path of letters, digits, '.', '_', '~' and '-', and no trailing slash, '%' or '+'. vouchryx
# url.Parses the issuer of every workload binding in the agents file, and one it cannot parse refuses
# the whole registry, so a '%' that is no escape would take every agent with it.
vx_peer_issuer_ok() {
  local LC_ALL=C label='[a-z0-9]([a-z0-9-]*[a-z0-9])?'
  local re="^https?://${label}(\\.${label})*(:[1-9][0-9]{0,4})?(/[A-Za-z0-9._~-]+)*\$"
  [ "${#1}" -le 255 ] && [[ "$1" =~ $re ]]
}

# Two issuers are the same site when they differ only by a trailing slash:
# vouchryx trims it before it builds an htu (api.expectedHTU).
vx_same() { [ "${1%/}" = "${2%/}" ]; }

# Where vouchryx reads a peer site's public key set and its agent registry (CLAUDE.md invariant 91):
# files in ./delegation, which compose.yaml mounts read only at /etc/vouchryx, into vouchryx alone.
VX_PEER_JWKS_PATH='/etc/vouchryx/peer.jwks.json'
VX_AGENTS_PATH='/etc/vouchryx/agents'
# The signed list the keyless carrier writes (CLAUDE.md invariant 94): compose.yaml mounts the `peerrev` volume
# read only at this directory in vouchryx.
VX_PEER_REV_PATH='/var/lib/vouchryx-peer/revocations.jws'

# FILE: its SHA-256, hex. The peer's key set copy is recorded by it in .env (VOUCHRYX_PEER_JWKS_SHA256),
# so a copy that is not the one written with VOUCHRYX_PEER_ISSUER is never taken as that peer's keys.
vx_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -c1-64; else shasum -a 256 "$1" | cut -c1-64; fi
}

# The trust domain this site's agent ids are in: .env, else this run's environment, else local.
vx_td() {
  local td
  td="$(vx_env_get RECORD_TRUST_DOMAIN)"
  [ -n "$td" ] || td="${RECORD_TRUST_DOMAIN:-local}"
  printf '%s' "$td"
}

# FILE: why FILE is not a public key set a peer can be trusted by, printed; nothing when it is.
# The rules stack-k8s applies to the same file (its lib/vouchryx-federation.sh): a JSON object with a
# "keys" list holding at least one key, and no private or symmetric member. Never prints the file.
vx_jwks_file_why() {
  local f="$1" flat
  if [ ! -f "$f" ] || [ ! -r "$f" ]; then echo "is not a readable regular file"; return 0; fi
  [ "$(wc -c <"$f")" -le 65536 ] || { echo "is over 64 KiB, which no key set is"; return 0; }
  [ "$(LC_ALL=C tr -d '[:print:][:space:]' <"$f" | wc -c)" -eq 0 ] || { echo "holds bytes that are not text"; return 0; }
  flat="$(LC_ALL=C tr -d ' \t\r\n' <"$f")"
  case "$flat" in "{"*"}") ;; *) echo "is not one JSON object"; return 0 ;; esac
  [[ "$flat" =~ \"keys\":\[ ]] || { echo 'is not a JSON key set (no "keys" list)'; return 0; }
  if [[ "$flat" =~ \"keys\":\[\] ]] || ! [[ "$flat" =~ \"kty\": ]]; then
    echo "holds no key: a peer with an empty key set is trusted for nothing and fails every token"; return 0
  fi
  if [[ "$flat" =~ \"(d|p|q|dp|dq|qi|k|oth)\": ]]; then
    echo "carries a private or symmetric key member (d, p, q, dp, dq, qi, k or oth): a peer's key set is public, and its private key never leaves the peer"
    return 0
  fi
  case "$flat" in
    *'\u'*) echo "carries a \\u escape, which could spell a private key member these rules would not see; give the key set as vouchryx or the peer's launcher writes it"; return 0 ;;
  esac
  # vouchryx refuses a key with no type or no kid, and with it the whole set (its parseKeySet).
  local nkty nset nkid
  nkty="$(grep -o '"kty":' <<<"$flat" | wc -l)"
  nset="$(grep -o '"kty":"[^"]' <<<"$flat" | wc -l)"
  nkid="$(grep -o '"kid":"[^"]' <<<"$flat" | wc -l)"
  if [ "$nset" -ne "$nkty" ] || [ "$nkid" -lt "$nkty" ]; then
    echo "has a key with no kty or no kid: vouchryx matches a token to a key by kid, and refuses the whole set over one key without either"
  fi
  return 0
}

# SPEC: the peer agents, one `<local id> <peer subject>` line per comma-separated pair, trimmed.
vx_peer_pairs() {
  local e loc sub
  local -a es
  IFS=, read -r -a es <<<"$1"
  for e in "${es[@]}"; do
    loc="${e%%=*}"
    sub="${e#*=}"
    loc="${loc#"${loc%%[! ]*}"}"; loc="${loc%"${loc##*[! ]}"}"
    sub="${sub#"${sub%%[! ]*}"}"; sub="${sub%"${sub##*[! ]}"}"
    [ -n "$loc$sub" ] || continue
    printf '%s %s\n' "$loc" "$sub"
  done
}

# SPEC TD: why SPEC is not a list of peer agents this site can enrol, printed; nothing when it is.
# Each pair is `agent://peer.<TD>/<name>=<the peer token's sub>`: the local id in a namespace of its
# own, apart from this site's agents and their unit, and the subject an agent id (vouchryx finds a
# peer's agent by ForWorkload(peer issuer, sub)). Each side once. A refusal names the entry by its
# place, never its text.
vx_peer_agents_why() {
  local spec="$1" td="$2" e loc sub n=0 locs=" " subs=" " LC_ALL=C
  local idre='^agent://[a-z0-9]([a-z0-9.-]*[a-z0-9])?/[a-z0-9._-]+(/[a-z0-9._-]+)*$'
  local namere='^[a-z0-9._-]+$'
  local -a es
  [ "${#spec}" -le 16384 ] || { echo "is over 16 KiB"; return 0; }
  # vouchryx enrols no agent id with an upper-case letter (its agents.go, agentEntry), and refuses the
  # whole registry over one such line, so the local ids' trust domain must be lower case too.
  [[ "$td" =~ ^[a-z0-9.-]+$ ]] \
    || { echo "cannot be enrolled under this site's trust domain (RECORD_TRUST_DOMAIN): it is not lower case, and vouchryx enrols no agent id with an upper-case letter"; return 0; }
  [[ "$spec" =~ ^[A-Za-z0-9._:/=,\ -]*$ ]] \
    || { echo "carries a character no agent id holds (only letters, digits, '.', '_', '-', ':', '/', '=', ',' and spaces)"; return 0; }
  IFS=, read -r -a es <<<"$spec"
  for e in "${es[@]}"; do
    [ -n "${e// /}" ] || continue
    n=$((n + 1))
    case "$e" in
      *=*=*) echo "entry $n is not one '<local id>=<peer subject>' pair"; return 0 ;;
      *=*) ;;
      *) echo "entry $n is not a '<local id>=<peer subject>' pair"; return 0 ;;
    esac
    loc="${e%%=*}"; sub="${e#*=}"
    loc="${loc#"${loc%%[! ]*}"}"; loc="${loc%"${loc##*[! ]}"}"
    sub="${sub#"${sub%%[! ]*}"}"; sub="${sub%"${sub##*[! ]}"}"
    case "$loc" in
      "agent://peer.$td/"*) [[ "${loc#"agent://peer.$td/"}" =~ $namere ]] \
        || { echo "entry $n: the local id is not agent://peer.$td/<name>, a name of lower-case letters, digits, '.', '_' and '-' (vouchryx enrols no agent id with an upper-case letter)"; return 0; } ;;
      *) echo "entry $n: the local id is not in this site's peer namespace, agent://peer.$td/<name>, apart from its own agents"; return 0 ;;
    esac
    [[ "$sub" =~ $idre ]] || { echo "entry $n: the peer subject is not an agent id, agent://<peer trust domain>/<path> in lower case, the sub of the peer's token"; return 0; }
    case "$locs" in *" $loc "*) echo "entry $n names a local id an earlier entry names"; return 0 ;; esac
    case "$subs" in *" $sub "*) echo "entry $n binds a peer subject an earlier entry binds"; return 0 ;; esac
    locs="$locs$loc "; subs="$subs$sub "
  done
  [ "$n" -gt 0 ] || echo "names no pair"
  return 0
}

# PEER SPEC: the registry lines of the peer's agents, one per pair: unit `peer`, this site's org
# (`local`, the org its own agent is enrolled in), bound to the peer's issuer and the agent's sub.
vx_peer_lines() {
  local loc sub
  while IFS=' ' read -r loc sub; do
    [ -n "$loc" ] || continue
    printf '%s|peer|local|workload:%s#%s\n' "$loc" "$1" "$sub"
  done <<<"$(vx_peer_pairs "$2")"
}

# ISSUER LIST: true when ISSUER is the iss of an entry of LIST (VOUCHRYX_TRUSTED_ISSUERS: entries
# `iss|aud|jwks-path[|unbound]`, one per line).
vx_in_trusted() {
  local e
  while IFS= read -r e; do
    [ -n "$e" ] || continue
    ! vx_same "${e%%|*}" "$1" || return 0
  done <<<"$2"
  return 1
}

# The peer check (CLAUDE.md invariant 91), at start (once the files are in place) and in `status`: what
# .env and ./delegation hold for a peer is what vouchryx takes and what this installer writes, or
# the run stops before anything starts. Reads only; prints no value it judges.
vx_peer_check() {
  local v own peer spec wl af dig f jf why enrolled want rest rurl
  for v in VOUCHRYX_PEER_ISSUER VOUCHRYX_PEER_AGENTS VOUCHRYX_PEER_JWKS_SHA256 VOUCHRYX_WORKLOAD_ISSUERS VOUCHRYX_AGENTS_FILE VOUCHRYX_AGENTS VOUCHRYX_TRUSTED_ISSUERS VOUCHRYX_PEER_REVOCATIONS VOUCHRYX_PEER_REVOCATIONS_URL; do
    ! vx_env_twice "$v" \
      || die "$STACK_DIR/.env holds $v more than once. compose and the shell take the last line, and this check would read the first. Keep one line. Nothing was started."
  done
  own="$(vx_env_get VOUCHRYX_ISSUER)"
  [ -n "$own" ] || own="$VX_ISSUER_DEFAULT"
  peer="$(vx_env_get VOUCHRYX_PEER_ISSUER)"
  spec="$(vx_env_get VOUCHRYX_PEER_AGENTS)"
  wl="$(vx_env_get VOUCHRYX_WORKLOAD_ISSUERS)"
  af="$(vx_env_get VOUCHRYX_AGENTS_FILE)"
  dig="$(vx_env_get VOUCHRYX_PEER_JWKS_SHA256)"
  f="$STACK_DIR/delegation/agents"
  jf="$STACK_DIR/delegation/peer.jwks.json"
  if [ -z "$peer" ]; then
    [ -z "$spec$wl$af$dig$(vx_env_get VOUCHRYX_PEER_REVOCATIONS)$(vx_env_get VOUCHRYX_PEER_REVOCATIONS_URL)" ] \
      || die "$STACK_DIR/.env holds peer agents, a workload issuer, an agents file or a key set digest and no VOUCHRYX_PEER_ISSUER: vouchryx would trust or enrol by settings no run of this installer wrote. Run the installer again, or VOUCHRYX_PEER_ISSUER=none. Nothing was started."
    return 0
  fi
  vx_peer_issuer_ok "$peer" \
    || die "VOUCHRYX_PEER_ISSUER in $STACK_DIR/.env is not a peer issuer this installer writes: http or https, a lower-case host, a plain path and no trailing slash, '%', '+', userinfo, query or fragment. Nothing was started."
  ! vx_same "$own" "$VX_ISSUER_DEFAULT" \
    || die "$STACK_DIR/.env names a peer site (VOUCHRYX_PEER_ISSUER) and this site's VOUCHRYX_ISSUER is still $VX_ISSUER_DEFAULT, which every site of this estate starts with. Give this site an issuer of its own. Nothing was started."
  { ! vx_same "$peer" "$VX_ISSUER_DEFAULT" && ! vx_same "$peer" "$own"; } \
    || die "VOUCHRYX_PEER_ISSUER in $STACK_DIR/.env is this site's own issuer or the default every site starts with, and vouchryx refuses a peer line naming its own issuer. Nothing was started."
  ! vx_in_trusted "$peer" "$(vx_env_get VOUCHRYX_TRUSTED_ISSUERS)" \
    || die "VOUCHRYX_TRUSTED_ISSUERS in $STACK_DIR/.env trusts the peer site too, and vouchryx refuses to start with a peer that is also a trusted issuer: there its agent token would be an exchange's actor token, asked none of the peer rules. Nothing was started."
  [ "$wl" = "$peer|$own|$VX_PEER_JWKS_PATH|peer" ] \
    || die "VOUCHRYX_WORKLOAD_ISSUERS in $STACK_DIR/.env is not exactly the peer's line, '<VOUCHRYX_PEER_ISSUER>|<VOUCHRYX_ISSUER>|$VX_PEER_JWKS_PATH|peer'. Run the installer again and it writes it. Nothing was started."
  rurl="$(vx_env_get VOUCHRYX_PEER_REVOCATIONS_URL)"
  if [ -n "$rurl" ]; then
    [[ "$rurl" =~ ^https?://[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{1,5})?(/[A-Za-z0-9._~-]+)*/v1/revocations\.jws$ ]] \
      || die "VOUCHRYX_PEER_REVOCATIONS_URL in $STACK_DIR/.env is not the address of a peer's signed list this installer writes (https://<host>/v1/revocations.jws). Nothing was started."
    want="$peer|$VX_PEER_REV_PATH"
  else
    want="$peer|unread"
  fi
  [ "$(vx_env_get VOUCHRYX_PEER_REVOCATIONS)" = "$want" ] \
    || die "VOUCHRYX_PEER_REVOCATIONS in $STACK_DIR/.env is not exactly the peer's line, '<VOUCHRYX_PEER_ISSUER>|$VX_PEER_REV_PATH' (or '|unread' with no VOUCHRYX_PEER_REVOCATIONS_URL), and vouchryx 1.0 refuses a peer with no line or another. Run the installer again and it writes it. Nothing was started."
  [ "$af" = "$VX_AGENTS_PATH" ] \
    || die "VOUCHRYX_AGENTS_FILE in $STACK_DIR/.env is not $VX_AGENTS_PATH, the agents file this installer writes for a site with a peer. Run the installer again. Nothing was started."
  [ -z "$(vx_env_get VOUCHRYX_AGENTS)" ] \
    || die "$STACK_DIR/.env holds both VOUCHRYX_AGENTS and VOUCHRYX_AGENTS_FILE, and vouchryx refuses to start with both. Run the installer again and it moves this site's agent into the file. Nothing was started."
  { [ -f "$jf" ] && [ ! -L "$jf" ]; } \
    || die "the peer's key set copy, $jf, is gone or is not a plain file. Name VOUCHRYX_PEER_ISSUER and VOUCHRYX_PEER_JWKS_FILE again. Nothing was started."
  why="$(vx_jwks_file_why "$jf")"
  [ -z "$why" ] || die "the peer's key set copy, $jf, $why. Nothing was started."
  { [ -n "$dig" ] && [ "$(vx_sha256 "$jf")" = "$dig" ]; } \
    || die "the peer's key set copy, $jf, is not the one recorded for VOUCHRYX_PEER_ISSUER (VOUCHRYX_PEER_JWKS_SHA256 in $STACK_DIR/.env), so it may be another site's keys. Name VOUCHRYX_PEER_ISSUER and VOUCHRYX_PEER_JWKS_FILE again. Nothing was started."
  { [ -f "$f" ] && [ ! -L "$f" ]; } \
    || die "the agents file, $f, is gone or is not a plain file. Run the installer again. Nothing was started."
  [ -z "$(find "$f" -prune \( -perm -020 -o -perm -002 \) -print)" ] \
    || die "the agents file, $f, is writable by its group or by others, and whoever can write it enrols an agent (vouchryx refuses it too). Nothing was started."
  if [ -n "$spec" ]; then
    why="$(vx_peer_agents_why "$spec" "$(vx_td)")"
    [ -z "$why" ] || die "VOUCHRYX_PEER_AGENTS in $STACK_DIR/.env $why. Nothing was started."
  fi
  enrolled="$(head -n 1 "$f")"
  rest="$(tail -n +2 "$f")"
  want=""
  [ -z "$spec" ] || want="$(vx_peer_lines "$peer" "$spec")"
  { [[ "${enrolled#"agent://$(vx_td)/agents/operator"}" =~ ^\|agents\|local\|sha256:[0-9a-f]{64}$ ]] && [ "$rest" = "$want" ]; } \
    || die "the agents file, $f, is not this site's own agent and the peer's agents of VOUCHRYX_PEER_AGENTS, each bound workload:<VOUCHRYX_PEER_ISSUER>#<sub> in unit peer, and nothing else. Run the installer again and it writes it. Nothing was started."
}

# NAME FUNCTION: a check, as check() prints it, with the function's own reason under a FAIL: its first
# line, colours and control bytes taken out. For a check whose function says why in words of its own
# and never prints a value it judged (vx_peer_check names the rule and the file).
vx_check() {
  local why
  if why="$( ( set +o pipefail; "$2" ) 2>&1 )"; then
    printf '   ok    %s\n' "$1"
  else
    printf '   FAIL  %s\n' "$1"
    why="$(sed -E $'s/\x1b\\[[0-9;]*m//g; s/^(!! |DIE: )//' <<<"$why" | awk 'NF && !d { print; d = 1 }' | LC_ALL=C tr -cd '[:print:]' | cut -c1-300)"
    [ -z "$why" ] || printf '          %s\n' "$why"
    fail=$((${fail:-0} + 1))
  fi
}

# What vouchryx itself makes of an agents file and a workload issuer line: its own image, IMG, started
# once over DIR mounted read only at /etc/vouchryx (where compose mounts ./delegation), with the issuer,
# agents file and workload issuers given, a throwaway signing key and no network. It is told to listen
# on a port that does not exist (65536), so it reads its files, says what it enrolled, fails to listen
# and exits 1, whatever the host's sysctls; --rm removes it. Prints vouchryx's own words. vouchryx serves no route that names its
# registry, so this is how the installer and `status` ask it, without reading any log a running
# vouchryx wrote (a rotated or emptied log says nothing, and must not read as a fault or as health).
vx_registry_read() { # IMG DIR ISSUER AGENTS_FILE WORKLOAD_ISSUERS
  local img="$1" dir="$2" iss="$3" af="$4" wi="$5" tmp out rc=0
  tmp="$(mktemp -d)" || return 1
  if ! { chmod 0755 "$tmp" && openssl ecparam -name prime256v1 -genkey -noout -out "$tmp/key.pem" 2>/dev/null && chmod 0644 "$tmp/key.pem"; }; then
    rm -rf "$tmp"
    return 1
  fi
  # Bounded: vouchryx cannot listen on the port it is given, but a future one that could would keep this run (and
  # `status`) waiting for ever. A box without timeout(1) runs it unbounded.
  local to=""
  ! command -v timeout >/dev/null 2>&1 || to="timeout 60"
  out="$($to docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges --user 20002:10001 \
      -v "$dir:/etc/vouchryx:ro" -v "$tmp:/run/vxparse:ro" \
      -e VOUCHRYX_ADDR=127.0.0.1:65536 \
      -e VOUCHRYX_ISSUER="$iss" -e VOUCHRYX_SIGNER=file -e VOUCHRYX_SIGNING_KEY=/run/vxparse/key.pem \
      -e VOUCHRYX_AGENTS_FILE="$af" -e VOUCHRYX_WORKLOAD_ISSUERS="$wi" \
      -e VOUCHRYX_PEER_REVOCATIONS="${wi:+${wi%%|*}|unread}" \
      -e VOUCHRYX_JWKS_RELOAD_SECONDS=0 "$img" 2>&1)" || rc=$?
  rm -rf "$tmp"
  printf '%s\n' "$out"
  # vouchryx exits 1 once it cannot listen and 2 when it refuses its configuration; 125 and above is
  # docker not running it at all, which says nothing about the files.
  [ "$rc" -le 2 ]
}

# Install only, before vx_registry_ok: the running vouchryx reads its files again now, not at its next
# tick. Only once it answers HTTP: vouchryx sets its hang-up handler before it listens, and a hang-up
# that arrives before the handler ends the process. Any status will do (/healthz is 503 while it holds no
# certified key). A box with no agents file has nothing of the peer's to read again.
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
vx_hup() {
  local left=15 HTTP_WAIT=2
  [ -n "$(vx_env_get VOUCHRYX_AGENTS_FILE)" ] || return 0
  until [ "$(status_of "$(http_request GET http://vouchryx:4310/healthz "" "")")" != 0 ]; do
    left=$((left - 1))
    [ "$left" -gt 0 ] || return 1
    sleep 1
  done
  $DC kill -s HUP vouchryx >/dev/null
}

# Whether vouchryx's own words OUT say it enrolled WANT agents and the workload issuer. A file of no agents is a valid
# fail-closed state (vouchryx v0.11.0, its invariant 35): it starts, says the grant refuses every agent, and prints no
# `grant is open` line, so WANT 0 reads that sentence and not the count (CLAUDE.md invariant 91).
vx_registry_says() { # WANT OUT
  if [ "$1" = 0 ]; then
    grep -qF 'enrols no agent, so the client_credentials grant refuses every agent' <<<"$2"
  else
    grep -qF "client_credentials grant is open: $1 agent(s) enrolled, 1 workload issuer(s)" <<<"$2"
  fi
}

# The running vouchryx takes the agents file and the peer's key set (CLAUDE.md invariant 91), asked of
# vouchryx itself rather than read from its log. Given a file it refuses, vouchryx keeps the registry it
# holds, so a box whose new file it refused looks healthy while the old agents stay enrolled. So: the
# container runs with exactly the agents file and workload issuer line .env names, and vouchryx's own
# image, the one that container runs, started over the live files, enrols exactly the agents file's
# lines and one workload issuer. A file vouchryx takes there it takes in the running process, at the
# hang-up or its next tick, because the image and the files are the same. A box with no peer passes.
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
vx_registry_ok() {
  local wi af cid img env iss want out
  wi="$(vx_env_get VOUCHRYX_WORKLOAD_ISSUERS)"
  [ -n "$wi" ] || return 0
  af="$(vx_env_get VOUCHRYX_AGENTS_FILE)"
  [ -n "$af" ] || return 1
  cid="$($DC ps -q vouchryx 2>/dev/null)"
  [ -n "$cid" ] || return 1
  img="$(docker inspect -f '{{.Image}}' "$cid" 2>/dev/null)" || return 1
  [ -n "$img" ] || return 1
  env="$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$cid" 2>/dev/null)" || return 1
  grep -qxF "VOUCHRYX_AGENTS_FILE=$af" <<<"$env" || return 1
  grep -qxF "VOUCHRYX_WORKLOAD_ISSUERS=$wi" <<<"$env" || return 1
  iss="$(sed -n 's/^VOUCHRYX_ISSUER=//p' <<<"$env" | tail -n 1)"
  [ -n "$iss" ] || return 1
  want="$(grep -c . "$STACK_DIR/delegation/agents" 2>/dev/null || true)"
  [ -f "$STACK_DIR/delegation/agents" ] || return 1
  out="$(vx_registry_read "$img" "$STACK_DIR/delegation" "$iss" "$af" "$wi")" || return 1
  vx_registry_says "$want" "$out"
}

# vouchryx-read: end

# every check the verification runs, in the order it runs them. section 8 calls it
# after the install; `status` calls it against a stack that is already up. The list is
# written once, here, and both callers run this function (see status_main below).
stack_checks() {
# One word, not an array. `"${COMPOSE[@]}"` inside a larger quoted string does
# not stay one argument: it word-splits, check() silently receives three
# arguments instead of two, `$2` becomes the fragment `"docker`, and every
# container-side check reports FAIL on a perfectly healthy stack. `[*]` joins
# the elements into the single string eval actually needs. The argument-count
# assertion above is there so this can never be silent again.
DC="${COMPOSE[*]}"

# Not `docker compose exec ... curl`: none of these images HAS curl, and two of
# them have no shell either, because they are distroless on purpose. A check
# that needs a tool the image deliberately omits fails on a perfectly healthy
# stack and is indistinguishable from a real failure. So the probe is a
# throwaway busybox attached to the same network, which is what a neighbouring
# container sees and therefore what the check should be asking about. The
# planes and both gateways are on `core` (or reach it), and the agents' network,
# the browser's and the proxy's are not: so this is the planes' own view.
NET="agent-stack_core"
if ! docker network inspect "$NET" >/dev/null 2>&1; then
  [ "${STATUS:-0}" != 1 ] || cannot_measure "network $NET is missing, so there is no stack here to read. Nothing was changed."
  die "network $NET is missing: the stack did not start."
fi
# Where the gateway is probed: the address the operator chose, not loopback.
# With GATEWAY_BIND set to ONE address (a tailnet address is the shape an
# appliance wants: reachable from the customer's clouds over a private mesh,
# not from the LAN) Docker publishes on that address only, so loopback
# refuses, and this line read FAIL twice on a healthy box while the same probe
# against that address answered 200 and "published on $GATEWAY_BIND only"
# below passed (#54, measured 2026-09-17). GATEWAY_PROBE itself comes from
# gateway_probe_resolve at the top of this file, called again after each read of
# .env, so on a re-run it follows the bind the box has, not the run's default.
check "gateway answers on $GATEWAY_PROBE:4100" "curl -fsS -m5 -o /dev/null \"http://\$GATEWAY_PROBE:4100/healthz\""
# The bus half of the stack. tokenfuse logs this line once at start when
# TOKENFUSE_EVENTS_PATH is set and the file could be opened; without it the
# exporter is off and idryx loads an empty log forever. Read from the
# gateway's own log rather than the file: a fresh box has served no traffic,
# so the file is legitimately empty and its size proves nothing yet.
check_log "gateway exports agent events" "$DC logs tokenfuse-gateway 2>&1 | grep -q 'NDJSON export enabled'"
# The run-budget ceiling (section 0c) is read from the gateway's own start-up
# line, not from the variable: tokenfuse 1.5.0 logs it once when the clamp is
# armed, so a gateway older than 1.5.0, or one that read no ceiling, has no such
# line and this goes red. Reading compose's environment instead would call a
# box green whose gateway ignored the setting.
check_log "gateway clamps a run budget to a ceiling" \
      "$DC logs tokenfuse-gateway 2>&1 | grep -q 'run budget ceiling: a caller-declared or default budget is clamped to it'"
check "cloud answers inside"         "probe http://tokenfuse-cloud:8080/healthz"
check "wardryx answers inside"       "probe http://wardryx:8090/healthz"
check "idryx answers inside"         "probe http://idryx:8081/healthz"
check "policy store is up"           "$DC exec -T policy-db pg_isready -U wardryx -d wardryx"
# Not the same question as the line above. pg_isready asks the database;
# /readyz asks wardryx whether IT can reach the store with the DSN and the
# network it was given (wardryx 1.0.3, #63), answering 503 when it cannot,
# while /healthz stays 200 and a policy write fails. A wrong WARDRYX_DB, or a
# store the plane cannot resolve, passes both checks above and fails here.
check "policy plane reaches its store" "probe http://wardryx:8090/readyz"

# The three below are about the KEYS, and they exist because a plane with a
# malformed key spec starts cleanly, authenticates nobody, and answers 401 to
# its own console. Reachability alone would have called that deployment green.
check "policy plane accepts its admin key"   "[ \"\$(http_status http://wardryx:8090/v1/policies \"\$WARDRYX_ADMIN\")\" = 200 ]"
check "policy plane rejects an unknown key"  "[ \"\$(http_status http://wardryx:8090/v1/policies nonsense-not-a-key)\" = 401 ]"
check "gateway's key cannot write policy"    "[ \"\$(http_status http://wardryx:8090/v1/policies \"\$WARDRYX_GATEWAY\")\" = 403 ]"

# The gateway's own admin key, the same shape of check for the same reason:
# this one MUST fail to pass, exactly like the "not reachable from the host"
# checks below. A gateway that answers /v1/runs to nobody in particular has
# reopened the routes TOKENFUSE_ALLOW_OPEN_OBS used to hold open on purpose.
check "gateway refuses /v1/runs without the admin key" \
      "c=\$(codenokey http://tokenfuse-gateway:4100/v1/runs); case \"\$c\" in 401|403) true ;; *) false ;; esac"
check "gateway serves /v1/runs with the admin key" \
      "[ \"\$(http_status http://tokenfuse-gateway:4100/v1/runs \"\$GATEWAY_ADMIN\")\" = 200 ]"

# Client keys and the identity map (sections 0f and 3e), only on a box that has
# them. Read from the running gateway, not from .env: its own start-up lines, and
# two calls it must refuse 401. A gateway that did NOT hold the keys refuses the
# same call before anything reaches a provider, so a 401 here can only be the
# gateway asking for a key, never a provider's: measured 2026-10-13 on a gateway
# with the keys taken out, 400 identity_required (no agent id while the policy
# plane enforces), and 402 with an agent id, because each call also declares a
# budget of one micro-dollar. busybox wget prints no header after an error
# status, so the status is all there is to read. No call
# here names an agent: a mismatch would be a high-severity event on the bus, and
# an installer must not page its operator on every run (CI's identity leg sends
# that one, see .github/workflows/install.yml).
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
fuse_refusal() { # client key or "" for none, then main (default) or openai: prints the status of a metered call
  local hdrs url body
  url=http://tokenfuse-gateway:4100/v1/messages
  local body='{"model":"claude-haiku-4-5","max_tokens":1,"messages":[{"role":"user","content":"install check"}]}'
  if [ "${2:-main}" = openai ]; then
    # The OpenAI door's own route and body shape: the other route answers 400 on
    # this door before any key is asked for.
    url=http://tokenfuse-gateway-openai:4100/v1/chat/completions
    body='{"model":"gpt-4o-mini","max_tokens":1,"messages":[{"role":"user","content":"install check"}]}'
  fi
  hdrs="Content-Type: application/json"$'\r\n'"x-fuse-run-id: install-check"$'\r\n'"x-fuse-budget-usd: 0.000001"$'\r\n'
  [ -z "$1" ] || hdrs+="x-fuse-key: $1"$'\r\n'
  status_of "$(http_request POST "$url" "$hdrs" "$body")"
}
if [ "$IDENTITY_KEYS_COUNT" -gt 0 ]; then
  check_log "client keys: the gateway holds $IDENTITY_KEYS_COUNT" \
        "$DC logs tokenfuse-gateway 2>&1 | grep -qF 'client auth: ON ($IDENTITY_KEYS_COUNT key(s))'"
  install_only check "client keys: a call with no key is refused" \
        "[ \"\$(fuse_refusal '')\" = 401 ]"
  install_only check "client keys: a call with an unknown key is refused" \
        "[ \"\$(fuse_refusal install-check-not-a-client-key)\" = 401 ]"
fi
if [ "$IDENTITY_MAP_ON" = 1 ]; then
  check_log "identity map: the gateway reads it" \
        "$DC logs tokenfuse-gateway 2>&1 | grep -qF 'identity map: ON ('"
  check "identity map: every key is bound and every binding has a key" \
        "! $DC logs tokenfuse-gateway 2>&1 | grep -qE 'has no keys\\[\\] binding|has no matching TOKENFUSE_CLIENT_KEYS entry'"
fi
# The keys this installer minted (section 0f, CLAUDE.md invariant 35), only on a box
# that runs them. The agents' key is in its file, which only its owner can read, and
# is the one .env holds; Felyx holds its own key, and the id the console names it
# with is the one the minted map binds that key to (a RECORD_TRUST_DOMAIN changed
# by hand after the install turns this red until the installer runs again).
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
agent_key_file_ok() {
  local f="$STACK_DIR/agent-key"
  [ -n "${GATEWAY_AGENT_KEY:-}" ] && [ -f "$f" ] && [ "$(stat -c %a "$f")" = 600 ] && [ "$(cat "$f")" = "$GATEWAY_AGENT_KEY" ]
}
# The named agents' key files (AGENT_NAMES, invariant 92): each in agent-keys/, readable by its owner alone, holding the
# secret .env keeps for agent-<name>. Self-contained: status runs it before the rest of this file is read.
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
agent_named_keys_ok() {
  local n e s f
  for n in ${GATEWAY_AGENT_NAMES//,/ }; do
    f="$STACK_DIR/agent-keys/$n"
    s=""
    # shellcheck disable=SC2153  # GATEWAY_AGENT_KEYS is a line of .env, sourced before status runs; GATEWAY_AGENT_KEY is another one
    for e in ${GATEWAY_AGENT_KEYS//,/ }; do
      if [ "${e##*:}" = "agent-$n" ]; then s="${e%:*}"; fi
    done
    [ -n "$s" ] && [ -f "$f" ] && [ ! -L "$f" ] && [ "$(stat -c %a "$f")" = 600 ] && [ "$(cat "$f")" = "$s" ] || return 1
  done
}
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
felyx_key_bound() {
  local id
  [ -n "$("${COMPOSE[@]}" exec -T console printenv GENARYX_COPILOT_FUSE_KEY 2>/dev/null)" ] || return 1
  id="$("${COMPOSE[@]}" exec -T console printenv GENARYX_COPILOT_AGENT_ID 2>/dev/null)" || return 1
  [ -n "$id" ] && grep -qF "{\"key_id\": \"felyx\", \"unit\": \"console\", \"agents\": [\"$id\"]}" "$STACK_DIR/identity/identity.json"
}
if [ "${IDENTITY_MINTED:-0}" = 1 ]; then
  check "client keys: the agents' key is in $STACK_DIR/agent-key, readable by its owner alone" "agent_key_file_ok"
  if [ -n "${GATEWAY_AGENT_NAMES:-}" ]; then
    check "client keys: each named agent's key is in $STACK_DIR/agent-keys, readable by its owner alone" "agent_named_keys_ok"
  fi
  if compose_has console; then
    check "client keys: Felyx holds its own key, bound to the id the console names it with" "felyx_key_bound"
  fi
fi

# The OpenAI door (OPENAI_DOOR=1, section 0g), on every box that asked for it and
# never skipped there: a door that did not come up must turn these red. The same
# questions the gateway is asked: it answers on the operator's bind and nowhere
# wider, serves the OpenAI wire, exports to its own file, clamps a run budget, holds
# its own keys and map, and refuses a call with no key or an unknown one before
# anything reaches the upstream (the call's budget is one micro-dollar, and no agent
# is named, for the reason the gateway's checks above give).
if [ "$DOOR_ON" = 1 ]; then
  check "openai door answers on $GATEWAY_PROBE:4110" "curl -fsS -m5 -o /dev/null \"http://\$GATEWAY_PROBE:4110/healthz\""
  case "$GATEWAY_BIND" in
    127.0.0.1|localhost|::1|0.0.0.0) ;;
    *) check "openai door is NOT on loopback" "! curl -fsS -m3 -o /dev/null http://127.0.0.1:4110/healthz" ;;
  esac
  check "openai door published on $GATEWAY_BIND only" \
        "$DC port tokenfuse-gateway-openai 4100 | grep -q \"^\${GATEWAY_BIND}:\""
  check_log "openai door serves the OpenAI wire" \
        "$DC logs tokenfuse-gateway-openai 2>&1 | grep -q 'serving one door.*/v1/chat/completions'"
  check_log "openai door exports agent events" \
        "$DC logs tokenfuse-gateway-openai 2>&1 | grep -q 'NDJSON export enabled'"
  check_log "openai door clamps a run budget to a ceiling" \
        "$DC logs tokenfuse-gateway-openai 2>&1 | grep -q 'run budget ceiling: a caller-declared or default budget is clamped to it'"
  check_log "openai door: client keys: the door holds ${IDENTITY_openai_KEYS_COUNT:-0}" \
        "$DC logs tokenfuse-gateway-openai 2>&1 | grep -qF 'client auth: ON (${IDENTITY_openai_KEYS_COUNT:-0} key(s))'"
  check_log "openai door: identity map: the door reads it" \
        "$DC logs tokenfuse-gateway-openai 2>&1 | grep -qF 'identity map: ON ('"
  check "openai door: every key is bound and every binding has a key" \
        "! $DC logs tokenfuse-gateway-openai 2>&1 | grep -qE 'has no keys\\[\\] binding|has no matching TOKENFUSE_CLIENT_KEYS entry'"
  install_only check "openai door: a call with no key is refused" \
        "[ \"\$(fuse_refusal '' openai)\" = 401 ]"
  install_only check "openai door: a call with an unknown key is refused" \
        "[ \"\$(fuse_refusal install-check-not-a-client-key openai)\" = 401 ]"
fi

check "cloud is NOT on the host"     "! curl -fsS -m3 -o /dev/null http://127.0.0.1:8080/healthz"
check "wardryx is NOT on the host"   "! curl -fsS -m3 -o /dev/null http://127.0.0.1:8090/healthz"
# The companion of the first check, for a bind that is one address rather
# than every address: loopback must then REFUSE, the way the cloud and wardryx
# must refuse above, and this one has to fail to pass for the same reason. A
# gateway that answers on an address the operator did not name is published
# wider than they decided, and the check below reads Docker's rule for the
# named address without asking whether another one answers as well.
case "$GATEWAY_BIND" in
  127.0.0.1|localhost|::1|0.0.0.0) ;;
  *) check "gateway is NOT on loopback" "! curl -fsS -m3 -o /dev/null http://127.0.0.1:4100/healthz" ;;
esac
# Whether a mapping EXISTS at all, read from the container Docker is actually
# running, apart from whether it is on the right address (the next check).
# On 2026-09-17, after a reboot had failed the gateway's first bind, `up -d`
# printed `Started` for a container with no port mapping: healthz unreachable
# and `docker port` empty until `up -d --force-recreate tokenfuse-gateway`
# (#56). `Started` is compose's word for the container; this is Docker's
# word for the port.
check "gateway has a port mapping" \
      "docker port \"\$($DC ps -q tokenfuse-gateway)\" 4100/tcp | grep -q ."
# Not the variable, the rule Docker actually wrote. A default that says
# loopback while the published port says otherwise is worse than no default at
# all, because the banner then tells you the box is closed while it is open.
check "gateway published on $GATEWAY_BIND only" \
      "$DC port tokenfuse-gateway 4100 | grep -q \"^\${GATEWAY_BIND}:\""

# The chain verifier (agent-conform watch-dir). Two questions, because "running"
# is not "verifying". It has to be up and its first pass must have printed a line
# for a stream (PASS, or NOTE for an empty one: a fresh box has served no traffic
# and only empty streams): a verifier that exited 2 on a bus it could not read
# is restarting and prints errors instead. And its account must be able to write
# its own stream and nothing else on the bus, which is the only thing that
# contains it (compose cannot mount one file of a volume): both are asked of a
# throwaway busybox run as the verifier's own uid against the live volume, the
# second one a check that must fail to pass.
check_log "chain verifier is running and has read the bus" \
      "$DC ps --status running --services | grep -qx agent-conform && $DC logs agent-conform 2>&1 | grep -qE '(PASS|NOTE) [a-z-]+\\.ndjson'"
install_only check "chain verifier can write its own stream" \
      "docker run --rm --user 10002:10002 --group-add 10001 -v agent-stack_events:/e \"\$BUSYBOX_IMAGE\" sh -c ': >> /e/agent-conform.ndjson'"
install_only check "chain verifier cannot write another plane's stream" \
      "! docker run --rm --user 10002:10002 --group-add 10001 -v agent-stack_events:/e \"\$BUSYBOX_IMAGE\" sh -c ': >> /e/wardryx.ndjson'"
install_only check "chain verifier cannot create a file on the bus" \
      "! docker run --rm --user 10002:10002 --group-add 10001 -v agent-stack_events:/e \"\$BUSYBOX_IMAGE\" sh -c ': > /e/not-its-own.ndjson'"
# Every producer, the same three questions and the rename and the link, asked of the running box (invariant 83).
install_only check "no producer can write, rename or link another plane's stream, or create a file on the bus" \
      "bus_writers_probe"

# The FOCUS export, which the FinOps console reads as the gateway's spend (CLAUDE.md
# invariant 80). On every box, over both doors: it must be running, and each door's
# folder must be there, because the console refuses to start on a folder that is not.
check "focus-export is running, with a folder per door" \
      "$DC exec -T focus-export sh -c 'test -d /var/lib/stack/focus/gateway && test -d /var/lib/stack/focus/gateway-openai && test -d /var/lib/stack/focus/gateway-bedrock'"

# The operator's tunnel. Checked from the CONSOLE's side rather than the wg
# container's: what matters is not that a socket exists somewhere, it is that
# the unprivileged console can actually manage peers through it. A tunnel that
# is up while the console cannot reach its socket is the exact failure this
# split was built to avoid, and it looks perfectly healthy from outside.
check "wireguard interface is up" \
      "$DC exec -T wg wg show \"\${WG_IFACE:-wg-op}\" public-key"
# Only when a console is actually installed. The stack runs perfectly well
# without one (the planes enforce with or without a UI), and an unconditional
# check here would fail on a deployment that is entirely correct.
#
# The RELAY, not the daemon's own socket: wireguard-go requires its socket to
# stay 0700 and stops answering if that changes, so the console is given a
# group-readable forwarder instead. Checked from the console's side, because a
# tunnel that is up while the console cannot reach it looks healthy from
# everywhere else.
if compose_has console; then
  check "console can manage peers over UAPI" \
        "$DC exec -T console test -r /var/run/wireguard/console.sock"
  check "console can read its own revoke key" \
        "$DC exec -T console test -r /run/console-revoke/revoke.key"
fi

# `--protocol udp <port>`, not `<port>/udp`: compose parses the argument as a
# bare integer and fails with "strconv.ParseUint: invalid syntax" on the form
# `docker port` accepts, so the check reported a healthy tunnel as broken.
# TLS, checked from inside the tunnel's own network rather than the host: this
# is deliberately not reachable from anywhere else, so a check that could see
# it from the host would mean the boundary had failed.
# A TCP check, not an HTTPS one. The certificate is issued for the console's
# domain, so a request that arrives with any other server name is refused by
# design - which means a naive `wget https://caddy/...` fails on a perfectly
# healthy deployment and would teach the reader to ignore a red line.
check "console TLS is listening" "$DC exec -T wg nc -z caddy 443"
check "console TLS names ${CONSOLE_DOMAIN:-the configured domain}" \
      "$DC exec -T caddy sh -c 'grep -q \"^\$1\" /etc/caddy/Caddyfile' sh \"\$CONSOLE_DOMAIN\""
check "tunnel accepts on ${WG_LISTEN_PORT:-51820}/udp" \
      "$DC port --protocol udp wg \"\${WG_LISTEN_PORT:-51820}\" | grep -q \":\${WG_LISTEN_PORT:-51820}\$\""
if compose_has console; then
  check "console answers on loopback" "curl -fsS -m5 -o /dev/null http://127.0.0.1:7420/healthz"
  # Reachability is not usefulness. The console comes up perfectly whether or
  # not it can resolve the planes behind it, and the difference is only visible
  # as an Overview that says "No environment found" after you sign in - which
  # is exactly the moment it is most expensive to discover.
  check "console resolves the money plane" \
        "$DC exec -T console printenv TOKENFUSE_CLOUD_ADMIN_KEY"
  check "console resolves the policy plane" \
        "$DC exec -T console printenv WARDRYX_ADMIN_KEY"
  # Resolving the planes is still not the bus. The console keeps its history
  # in a store it has to CREATE at startup; with TAIPAN_HOME pointed at a
  # root-owned config directory it could not, logged one line and served on
  # with an empty Bus Explorer, on every install from 2026-08-31 to
  # 2026-09-14, and the two checks above were green throughout (genaryx#71,
  # #49). The console's own startup line is the only place this shows.
  check_log "console's bus is live" \
        "$DC logs console 2>&1 | grep -q 'bus LIVE' && ! $DC logs console 2>&1 | grep -q 'bus startup failed'"
  # The password section 7 printed has to work. The console reads whether it
  # has an operator once, at startup (stack-k8s GOTCHAS 50), and section 7 sets
  # one on a console that is already running, so a fresh box answered
  # `"configured":false` here and refused every sign-in with 503 while the
  # password was still on the screen. Retried like a log check: the console
  # was restarted moments ago.
  check_log "console knows its operator" \
        "curl -fsS -m5 http://127.0.0.1:7420/api/auth/session | grep -q '\"configured\":true'"
fi

# The typed plane's own door, only when WITH_TYPED actually brought it up
# (section 5): a check that asked a service nothing started would prove
# nothing, the same reasoning every other opt-in check here follows. The broker
# alone does not say so: it also runs for the egress profiles (G2.1), and on a box
# that reads the web with no typed plane an ask has no typryx to reach.
if compose_has tokenfuse-mcp-broker && compose_has typryx; then
  # Not `docker compose exec ... curl`: the same reason as the money and
  # policy planes above, this image has neither curl nor a shell. The MCP
  # wire is JSON-RPC over HTTP, so this is one wget POST with the right
  # headers, from the same throwaway busybox that probes everything else
  # here.
  # shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
  mcp_status() { # url, key (may be empty), method
    local url="$1" key="${2:-}" method="$3" hdrs body
    hdrs="Content-Type: application/json"$'\r\n'"X-Fuse-Mcp-Upstream: typryx"$'\r\n'
    # From tokenfuse v1.30.0 the broker holds a static key to the agent its map entry names and refuses a call that
    # names none (agent_id_missing), tools/list included: the installer's key speaks for its own check id.
    [ -z "$key" ] || hdrs+="x-fuse-key: $key"$'\r\n'"x-fuse-agent-id: agent://local.invalid/install-check"$'\r\n'
    body="{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"$method\"}"
    status_of "$(http_request POST "$url" "$hdrs" "$body")"
  }
  # shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
  mcp_refused_without_key() { # url: a tools/call with no credential is refused; with tokens on, by name
    local out status
    out="$(http_request POST "$1" "Content-Type: application/json"$'\r\n'"X-Fuse-Mcp-Upstream: typryx"$'\r\n' \
          '{"jsonrpc":"2.0","id":1,"method":"tools/call"}')"
    status="$(status_of "$out")"
    case "$status" in 401|403) ;; *) return 1 ;; esac
    # Under require a call with no credential at all is refused 401 before the agent door is
    # asked (the broker's "unauthorized" body); a static key the list does not name gets
    # agent_token_required. Either is the refusal this check exists for; 403 is not, there.
    if [ "$(identity_env_get TOKENFUSE_AGENT_TOKENS)" = require ]; then
      [ "$status" = 401 ] && grep -q -E 'agent_token_required|unauthorized' <<<"$out"
    fi
  }
  # Read by the checks below, inside a string they eval, where shellcheck does not look.
  # shellcheck disable=SC2034
  MCP_BROKER_KEY="$(sed -n "s/^TOKENFUSE_MCP_KEYS='\{0,1\}\([^:']*\):.*/\1/p" .env 2>/dev/null | head -1)"
  # Named "reaches typryx", not "answers": the MCP wire reports an upstream
  # refusal as a JSON-RPC error object over HTTP 200, so this proves only that
  # the broker is up, authenticated the caller and forwarded to typryx.
  check "typed plane: broker reaches typryx for tools/list" \
        "[ \"\$(mcp_status http://tokenfuse-mcp-broker:4200/mcp \"\$MCP_BROKER_KEY\" tools/list)\" = 200 ]"
  # The answer itself, read from the body: an `ask` whose typryx credential
  # travels only as the handle {{secret:typryx_key}}, resolved from the
  # broker's vault, must come back as a result with "isError":false. This is
  # the whole path (broker door, vault, _meta credential, typryx's own door,
  # a template, the stub backend), and it needs typryx v0.2.0 or later:
  # _meta credential reading is typryx#6, not in v0.1.0.
  # mcp-ask: start
  # shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
  mcp_ask_answered() { # url, key
    local hdrs out tries=0
    hdrs="Content-Type: application/json"$'\r\n'"X-Fuse-Mcp-Upstream: typryx"$'\r\n'"x-fuse-key: $2"$'\r\n'
    # The broker is a policy enforcement point on every box (invariant 36): it
    # asks wardryx about each tools/call and refuses one it cannot attribute, so
    # the check names an agent. The tool hold's seed grants this id `ask` and nothing else, under
    # the broker's static key, which is how this check comes.
    hdrs+="x-fuse-agent-id: agent://local.invalid/install-check"$'\r\n'
    # And the run it belongs to: the broker's tool-call check fails closed (invariant 75), so a tools/call that
    # names no run is refused ("the taint gate needs x-fuse-run-id"). A run of this check's own, never the
    # gateway checks' install-check, whose owner would be another key.
    hdrs+="x-fuse-run-id: install-check-broker"$'\r\n'
    # A call held for a person is asked again, at most four times in all, five seconds apart (invariant 79).
    # With the typed risk signal on, the broker asks the proxy for a risk class on every tool call and the seeded
    # rule (invariant 57) holds one that arrives with none, so a proxy whose hosted model missed its deadline on
    # the first call after a quiet night held this ask, and a healthy box printed FAIL (forge, 2026-11-15). The
    # same call in the same run is the same pending hold, so it goes through once the signal answers. Any other
    # answer, a refusal or an error from typryx among them, is read on the first try.
    while :; do
      out="$(http_request POST "$1" "$hdrs" \
        '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ask","arguments":{"template":"eval.outcome_met","state":{"task":"2+2","final_answer":"4"}},"_meta":{"typryx/key":"{{secret:typryx_key}}"}}}')"
      grep -q '"isError":false' <<<"$out" && return 0
      grep -q 'requires approval' <<<"$out" || return 1
      tries=$((tries + 1))
      [ "$tries" -lt 4 ] || return 1
      sleep 5
    done
  }
  # mcp-ask: end
  if [ "$TYPED_PLANE" = jev ]; then
    # Not asked on purpose: this ask would go to TypeSafe's API, on every run
    # of this installer, spending on the operator's account and sending them a
    # question they did not write. typryx refuses to start on a missing or
    # empty key file (exit 2), so "typryx is running" below is what a wrong
    # key PATH looks like; a wrong key VALUE shows on the first real ask.
    [ "${STATUS:-0}" = 1 ] || note "jev: the ask check is skipped, it would send a question to TypeSafe and spend on every run"
  else
    install_only check "typed plane: an ask through the broker is answered" \
          "mcp_ask_answered http://tokenfuse-mcp-broker:4200/mcp \"\$MCP_BROKER_KEY\""
  fi
  if [ "$TYPED_PLANE" = jev ] || [ "$TYPED_PLANE" = own-model ]; then
    check_log "typed plane: typryx is running on its $TYPED_PLANE backend" \
          "$DC ps --status running --services | grep -qx typryx"
  fi
  # The typed risk signal (TYPED_RISK_SIGNAL=1), only when its proxy actually
  # came up. Three things are asked, none of which the broker's own checks
  # above can see. The proxy answers on the network it is meant to be on
  # (through it, wardryx's /healthz: a 200 here is the proxy AND its upstream).
  # It does NOT answer from the planes' network (core) and is not on the host:
  # both must fail to pass, because the proxy runs without a credential and who
  # can reach it is its only protection. And only the broker's policy client was
  # pointed at it: the LLM gateway keeps asking wardryx directly.
  if compose_has typryx-wardryx-proxy; then
    # shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
    risk_probe() { docker run --rm --network agent-stack_risk-signal "$BUSYBOX_IMAGE" wget -q -T5 -O /dev/null "$1"; }
    check "typed risk signal: the proxy answers on its own network" \
          "risk_probe http://typryx-wardryx-proxy:4330/healthz"
    check "typed risk signal: the proxy exports its counters" \
          "risk_probe http://typryx-wardryx-proxy:4331/metrics"
    check "typed risk signal: the proxy's counters are NOT reachable from the planes' network" \
          "! probe http://typryx-wardryx-proxy:4331/metrics"
    check "typed risk signal: the proxy is NOT reachable from the planes' network" \
          "! probe http://typryx-wardryx-proxy:4330/healthz"
    check "typed risk signal: the proxy is NOT on the host" \
          "! curl -fsS -m3 -o /dev/null http://127.0.0.1:4330/healthz"
    check "typed risk signal: only the broker's policy client points at the proxy" \
          "[ \"\$($DC exec -T tokenfuse-mcp-broker printenv TOKENFUSE_WARDRYX_URL)\" = http://typryx-wardryx-proxy:4330 ] && [ \"\$($DC exec -T tokenfuse-gateway printenv TOKENFUSE_WARDRYX_URL)\" = http://wardryx:8090 ]"
    if [ "$TYPED_PLANE" = stub ]; then
      # The whole path, read off the bus: the ask check above made the broker
      # call wardryx through the proxy, and a decision wardryx recorded carries
      # the signal typryx added. Only on the stub, whose answer is immediate:
      # a real backend can miss the proxy's deadline, and a missing signal is
      # then correct, so the same read would fail a healthy box.
      install_only check_log "typed risk signal: a tool call's decision carries typryx's signal" \
            "docker run --rm -v agent-stack_events:/e:ro \"\$BUSYBOX_IMAGE\" grep -q action.risk_class /e/wardryx.ndjson"
    else
      [ "${STATUS:-0}" = 1 ] || note "$TYPED_PLANE: whether a signal arrives is not checked, it depends on the backend answering inside the proxy's deadline"
    fi
  fi
  # Must fail to pass, like the admin-key checks above: a call this broker
  # would forward with nobody's key on it is the same open door those checks
  # exist to catch on a different plane.
  # Refused with no credential at all. With agent tokens on (the default) the broker names the refusal
  # agent_token_required; with them off it is a plain 401 or 403.
  install_only check "typed plane: a tools/call with no broker key is refused" \
        "mcp_refused_without_key http://tokenfuse-mcp-broker:4200/mcp"
fi

# The broker's tool-call check fails closed, and every static key it admits is a gateway key too (CLAUDE.md
# invariant 75). The first is read off the running broker, not off the file; the second is read from the lines
# this box carries, and a key the broker admits that the gateway does not hold with the same secret and name
# on its static list is a FAIL that names the id, never a secret: a call from that caller is refused by the
# closed check, with "the taint gate answered 401".
# shellcheck disable=SC2329,SC2317  # invoked from stack_checks below
broker_callers_status() {
  local id bl gk gl bk missing="" unlisted="" other=""
  [ "$(identity_env_get TOKENFUSE_AGENT_TOKENS)" = require ] || return 0
  bl="$(identity_env_get TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS)"
  gk="$(identity_env_get GATEWAY_CLIENT_KEYS)"
  gl=",$(identity_env_get TOKENFUSE_AGENT_TOKENS_STATIC_KEYS),"
  bk="$(identity_env_get TOKENFUSE_MCP_KEYS)"
  for id in ${bl//,/ }; do
    if [ -z "$(client_key_secret "$gk" "$id")" ]; then missing="$missing $id"; continue; fi
    [ "$(client_key_secret "$gk" "$id")" = "$(client_key_secret "$bk" "$id")" ] || other="$other $id"
    case "$gl" in *",$id,"*) ;; *) unlisted="$unlisted $id" ;; esac
  done
  if [ -z "$missing$other$unlisted" ]; then
    printf '   ok    MCP broker: every static key it admits (%s) is a gateway key of the same id and secret, on the gateway'"'"'s static list\n' "${bl:-none}"
    return 0
  fi
  [ -z "$missing" ] || { printf '   FAIL  MCP broker: admits the static key(s)%s that the gateway does not hold, so every call from them is refused by the closed tool-call check\n' "$missing"; fail=$((fail+1)); }
  [ -z "$other" ] || { printf '   FAIL  MCP broker: the gateway holds the key(s)%s with another secret than the broker does, so the check is refused 401\n' "$other"; fail=$((fail+1)); }
  [ -z "$unlisted" ] || { printf '   FAIL  MCP broker: the gateway holds the key(s)%s but its static list does not name them, so under require it refuses them\n' "$unlisted"; fail=$((fail+1)); }
  return 0
}
if compose_has tokenfuse-mcp-broker; then
  check "MCP broker: the tool-call check fails closed (TOKENFUSE_MCP_TAINT_FAILMODE=closed)" \
        "[ \"\$($DC exec -T tokenfuse-mcp-broker printenv TOKENFUSE_MCP_TAINT_FAILMODE)\" = closed ]"
  broker_callers_status
fi

# The delegation plane's own checks, only when WITH_DELEGATION actually
# brought vouchryx up: the same reasoning as the typed plane above, a check
# that asked a service nothing started would prove nothing.
if compose_has vouchryx; then
  # Must fail to pass, exactly like "cloud is NOT on the host" above: vouchryx
  # is a real running service, deliberately never published (compose.yaml's
  # own comment on it says so), and a reachable JWKS endpoint on the host
  # would be the same open door those checks exist to catch on the money and
  # policy planes.
  check "vouchryx is NOT on the host" \
        "! curl -fsS -m3 -o /dev/null http://127.0.0.1:4310/.well-known/jwks.json"
  check "vouchryx answers inside" "probe http://vouchryx:4310/.well-known/jwks.json"
  check "vouchryx holds a certified key, so it can issue a token" "vouchryx_can_sign"
  # A peer site's settings in .env and ./delegation are the ones this installer writes, and the running
  # vouchryx took them: the last word its log says about each file is not a refusal (CLAUDE.md invariant 91).
  vx_check "vouchryx's peer settings are the ones this installer writes" vx_peer_check
  install_only check "vouchryx reads its files again now" "vx_hup"
  check "vouchryx takes the agents file and the peer's key set it runs with" "vx_registry_ok"
  # Reachability is not the same as the gateway actually trusting it: this
  # reads the environment variable this run wrote, the same shape "console
  # resolves the money plane" checks a wired value rather than a live call.
  check "gateway resolves the delegation door" \
        "$DC exec -T tokenfuse-gateway printenv TOKENFUSE_DELEGATION_ISSUER"
  # The console's revoke button (invariant 82): vouchryx takes the console's own key. An empty body
  # sent with it is refused 400 for naming nobody, after the key was accepted, so nothing is revoked;
  # with a key vouchryx does not hold the same call is 401, which must fail to pass. Install only: a POST is
  # not something status sends (vouchryx logs each refusal, on its own log, not on the bus).
  if compose_has console; then
    install_only check "vouchryx accepts the console's revoke key (nothing revoked)" \
          "[ \"\$(console_revoke_status \"\$(cat '$STACK_DIR/console-revoke/revoke.key')\")\" = 400 ]"
    install_only check "vouchryx refuses a revoke key it does not hold" \
          "[ \"\$(console_revoke_status not-a-revoke-key-0000000000000000000000)\" = 401 ]"
  fi
fi

# Invariant 77: what a guest sees. No door is on the guests network (a door there could be handed, by a
# guest that took a name, a call meant for a plane); guest-door is, forwards an agent's route, and
# answers a route a guest is not given itself, 404, where the gateway would have said 401 or 403. A probe on
# the guests network sees what a guest sees, and the gateway's healthz through guest-door is the
# positive control for the refusal beside it.
GUESTS_NET="${NET%_core}_guests"
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
guests_no_door() {
  local s id nets_
  for s in vouchryx tokenfuse-gateway tokenfuse-mcp-broker; do
    # Read whole, never through an early-exit reader: compose exits non-zero on a closed pipe.
    id="$($DC ps -q "$s" 2>/dev/null || true)"
    id="${id%%$'\n'*}"
    [ -n "$id" ] || continue
    nets_="$(docker inspect --format '{{range $n, $_ := .NetworkSettings.Networks}}{{$n}} {{end}}' "$id" 2>/dev/null || true)"
    grep -qw -- "$GUESTS_NET" <<<"$nets_" && return 1
  done
  return 0
}
# shellcheck disable=SC2329,SC2317  # invoked indirectly: passed as a string to `check`
guests_code() { docker run --rm --network "$GUESTS_NET" "$BUSYBOX_IMAGE" \
           wget -S -q -T5 -O /dev/null "$1" 2>&1 \
         | awk '/^  HTTP\//{c=$2} END{print c+0}'; }
check "guests: no door is on $GUESTS_NET" "guests_no_door"
check "guests: guest-door forwards a guest's call to the gateway" "[ \"\$(guests_code http://tokenfuse-gateway:4100/healthz)\" = 200 ]"
check "guests: guest-door answers a route a guest is not given itself" "[ \"\$(guests_code http://tokenfuse-gateway:4100/v1/runs)\" = 404 ]"

# Read off wardryx's own start line, not off the file: wardryx says the floors it loaded at each
# start, so a box whose file says on and whose running wardryx says otherwise fails here.
if [ -f "$STACK_DIR/policy.yaml" ] && grep -q '^# tool-hold: begin' "$STACK_DIR/policy.yaml"; then
  check "policy plane: wardryx loaded the tool hold" "[ \"\$(tool_hold_loaded)\" = on ]"
fi

# Last, so no probe of the checks above is still on a network when it looks.
running_images
}

# profile-table: begin
# The compose profiles of this file, in the two kinds the installer treats differently (CLAUDE.md invariant 50).
# PROFILES_INSTALLED: this installer starts these from its own flags. A run that turns one off stops and removes
# its containers by name. PROFILES_OPERATOR: an operator starts these with `docker compose --profile P up -d`.
# This installer never removes them; a RUNNING one is re-upped at this run's pinned image, so an upgrade leaves
# no stale image behind (forge's costcrew stayed on v0.6.0 after 1.1.35 to 1.3.1). One place: a profile of
# compose.yaml that is in neither list, or in both, is refused by scripts/profiles-off-are-removed.sh. It sits
# above the status entry point because the drift check, which status runs, reads it too.
PROFILES_INSTALLED="record typed typed-risk-signal delegation openai-door slo-signal peer-sync routines"
PROFILES_OPERATOR="egress egress-browser finops manual crew"
# profile-table: end

# running-images: begin
# The drift check. For every container of this project it compares what Docker runs with
# the pin compose.yaml names for that service, one line each. It finds drift: a container
# left on an old image, an override nobody remembers, a stranger on the stack's networks
# (a guest named in guests.txt is a note on the guests network and a stranger anywhere else).
# That is all it finds. Its word is Docker's on this box and its pins are a file on this
# box, so a person with root can change either side, and every run says so (CLAUDE.md
# invariant 67).
#
# What it reads, and why that:
#   .Image       what the container was created from. On the classic image store this is
#                the config digest, which never equals a pin; on the containerd store it
#                is the target digest, which does. So both are compared.
#   RepoDigests  the manifest digests the image is known by, every one of them, in the
#                pin's own repository.
#   Never .Config.Image: that is the name the container was created with, the text compose
#   wrote down, and it matches whatever the bytes are.
#
# A container on the right image can still have lost what the file gives it, so what runs is
# held to the container baseline too (invariant 69): read_only, cap_drop, no-new-privileges and
# pids_limit, as compose.yaml says them and NOT as compose.override.yaml does, because an
# override that turns one off would otherwise agree with itself.
#
# Only reads, and only of this box: docker ps, inspect, image inspect, network ls, network
# inspect, and `compose config`, a second time without the override when there is one. No registry and no cosign: status promises to read
# and nothing else, and a signature needs the network. The pins are read once, for every
# profile, and not through compose_image: that function is defined below the line where
# status ends, costs one compose run per service, and swallows a failed read, which here
# has to be a "could not measure".
cannot_measure() { # WHY: status stops here. 2, not die's 1: nothing failed, nothing was read.
  EXPLAINED=1
  printf '\n\033[1;31m!! could not measure: %s\033[0m\n' "$1" >&2
  exit 2
}
drift_tally() { # LABEL NAME STATE DETAIL: one line, and the counters that go with it
  printf '   %-5s %-25s %-12s %s\n' "$1" "$2" "$3" "$4"
  case "$1" in
    ok) ;;
    FAIL) drift_differ=$((drift_differ + 1)); fail=$((fail + 1)) ;;
    skip) drift_skipped=$((drift_skipped + 1)) ;;
    note) drift_noted=$((drift_noted + 1)) ;;
  esac
}
drift_cannot() { # WHY: status ends 2 for it; an install has no third verdict, so there it is a failed check
  printf '   %-5s %s\n' 'n/a' "drift check could not measure: $1"
  if [ "${STATUS:-0}" = 1 ]; then unmeasured=$((unmeasured + 1)); else fail=$((fail + 1)); fi
}
drift_short() { # DIGEST: enough of it to read and to tell apart; every comparison uses all of it
  local d="${1#sha256:}"
  printf 'sha256:%s' "${d:0:12}"
}
drift_repo() { # IMAGE: its repository, with no tag and no digest
  local r="${1%%@*}"
  case "${r##*/}" in *:*) r="${r%:*}" ;; esac
  r="${r#docker.io/}"
  printf '%s' "${r#library/}"
}
drift_operator_only() { # PROFILES: whether every profile named is one an operator starts by hand
  local p
  [ -n "$1" ] || return 1
  for p in $1; do
    case " $PROFILES_OPERATOR " in *" $p "*) ;; *) return 1 ;; esac
  done
}
# Sets drift_verdict, drift_runs (the digest to show as what runs) and drift_digest (the pin's).
drift_compare() { # PIN IMAGE_ID
  local pin="$1" id="$2" repo known r
  drift_digest=""
  drift_runs="$id"
  case "$pin" in *@*) drift_digest="${pin##*@}" ;; esac
  repo="$(drift_repo "$pin")"
  if ! known="$(docker image inspect --format '{{range .RepoDigests}}{{.}} {{end}}' "$id" 2>&1)"; then
    case "$known" in
      *"No such image"*) drift_verdict=gone ;;
      *) drift_verdict=unread ;;
    esac
    return 0
  fi
  if [ -z "$drift_digest" ]; then
    # No digest to hold it to. An image nobody pulled was built here; one with a registry
    # digest came from a registry, by a name that can move.
    drift_verdict=built
    [ -z "${known// /}" ] || drift_verdict=nodigest
    return 0
  fi
  if [ "$id" = "$drift_digest" ]; then
    drift_verdict=same
    drift_runs="$id"
    return 0
  fi
  drift_verdict=differs
  [ -n "${known// /}" ] || drift_verdict=unregistered
  for r in $known; do
    [ "$(drift_repo "$r")" = "$repo" ] || continue
    if [ "${r##*@}" = "$drift_digest" ]; then
      drift_verdict=same
      drift_runs="$drift_digest"
      return 0
    fi
    [ "$drift_runs" != "$id" ] || drift_runs="${r##*@}"
  done
}
# Sets drift_src and drift_default. The default is read from compose.yaml as written, so a
# `*_IMAGE` in .env is shown as what it is: a value that has left the pins, and that the
# resolved configuration would otherwise call the pin. images-are-digest-pinned.sh reads
# these same defaults, and never what .env says.
drift_source() { # SERVICE PIN
  local row var
  row="$(grep -- "^$1|" <<<"$drift_raw" || true)"
  IFS='|' read -r _ var drift_default <<<"$row"
  if [ "$2" = "$drift_default" ]; then
    drift_src=compose
  elif [ -n "$var" ] && grep -q -- "^$var=" .env 2>/dev/null; then
    drift_src='.env override'
  elif [ -f compose.override.yaml ]; then
    drift_src=compose.override.yaml
  else
    drift_src='environment override'
  fi
}
drift_judge() { # SERVICE PIN IMAGE_ID STATE RESTARTS
  local svc="$1" pin="$2" id="$3" state="$4" restarts="$5" label detail
  drift_compare "$pin" "$id"
  drift_source "$svc" "$pin"
  case "$drift_verdict" in
    same)
      label=ok
      drift_matched=$((drift_matched + 1))
      detail="$(drift_short "$drift_runs")  pin $(drift_short "$drift_digest")  $drift_src"
      if [ "$drift_src" != compose ]; then
        label=note
        detail="$detail, compose.yaml pins $(drift_short "${drift_default##*@}")"
      fi
      ;;
    differs)
      label=FAIL
      detail="$(drift_short "$drift_runs")  pin $(drift_short "$drift_digest")  $drift_src  (not the image the pin names)"
      ;;
    unregistered)
      label=FAIL
      detail="$(drift_short "$id")  pin $(drift_short "$drift_digest")  $drift_src  (no registry digest: built or loaded here, not the pin)"
      ;;
    built)
      label=note
      detail="$pin  built on this box, nothing to compare  $drift_src"
      ;;
    nodigest)
      label=FAIL
      detail="$pin  no digest pinned  $drift_src"
      ;;
    gone)
      label=FAIL
      detail="$(drift_short "$id")  image record gone  pin $(drift_short "$drift_digest")"
      ;;
    *)
      drift_cannot "Docker would not say what image $svc runs"
      return 0
      ;;
  esac
  [ "$restarts" = 0 ] || detail="$detail  ($restarts restart(s))"
  # The right image in a container that does not stay up is still a service that is down.
  case "$state" in
    running|exited\ 0) ;;
    *) label=FAIL ;;
  esac
  drift_tally "$label" "$svc" "$state" "$detail"
}
# One FAIL line, and only for what the file gives this service and the container does not have.
drift_baseline() { # SERVICE READONLY PIDS CAPDROP SECOPT, as Docker reports them
  local row ro pids cap nnp sc missing=""
  row="$(grep -- "^$1|" <<<"$drift_want" || true)"
  IFS='|' read -r _ ro pids cap nnp sc <<<"$row"
  [ "$ro" != true ] || [ "$2" = true ] || missing="$missing read_only"
  [ -z "$pids" ] || [ "$3" = "$pids" ] || missing="$missing pids_limit"
  if [ "$cap" = ALL ]; then
    case "$4" in *ALL*) ;; *) missing="$missing cap_drop" ;; esac
  fi
  if [ "$nnp" = true ]; then
    case "$5" in *no-new-privileges:true*) ;; *) missing="$missing no-new-privileges" ;; esac
  fi
  # Compose hands the daemon a profile file's whole text as seccomp={...}.
  if [ "$sc" = file ]; then
    case "$5" in *'seccomp={'*) ;; *) missing="$missing seccomp-profile" ;; esac
  fi
  [ -z "$missing" ] || drift_tally FAIL "$1" running "compose.yaml gives it${missing}, and the container does not have it"
}
drift_absent() { # SERVICE PROFILES RESTART: compose declares it and Docker has no container for it
  case "$2" in
    "")
      if [ "$3" = no ]; then
        drift_tally skip "$1" 'no container' "a one-shot with its record pruned, nothing runs"
      else
        drift_tally FAIL "$1" 'no container' "compose.yaml declares it and Docker has no container for it"
      fi
      ;;
    *" "*) drift_tally skip "$1" '' "not started, profiles $2 are off" ;;
    *) drift_tally skip "$1" '' "not started, profile $2 is off" ;;
  esac
}
drift_stopped() { # SERVICE PIN PROFILES RESTART IMAGE_ID STATE CODE RESTARTS: no container of it runs
  local shown="$6"
  [ "$6" != exited ] || shown="exited $7"
  if [ "$4" = no ]; then
    if [ "$shown" = 'exited 0' ]; then
      drift_judge "$1" "$2" "$5" 'exited 0' "$8"
    else
      drift_tally FAIL "$1" "$shown" "a one-shot, and it did not end 0"
    fi
  elif drift_operator_only "$3"; then
    drift_tally skip "$1" "$shown" "stopped, in an operator-started profile ($3)"
  else
    drift_tally FAIL "$1" "$shown" "compose.yaml keeps this running, and it is not"
  fi
}
# guest-callbacks: begin
# The guests this stack calls back (CLAUDE.md invariant 77): guest-callbacks.txt beside compose.yaml,
# written by the operator and never by this installer, one `<container> <name>:<port>` a line.
# guest-callback listens on <port> on core and forwards to <name>:<port> on the callbacks network, for
# a caller on core only. guest_callbacks_read GUESTS reads the file into GCB, one
# "container<TAB>name<TAB>port" a line, given the names guests.txt holds, one a line. A line that is
# not one call back, a container guests.txt does not name, a name or a port an earlier line has, or a
# file that cannot be read empties GCB, says which in GCB_WHY and returns 1. No file is no call back.
guest_callbacks_read() {
  local raw line n=0 c target rest name port
  GCB=""
  GCB_WHY=""
  [ -e guest-callbacks.txt ] || return 0
  if ! raw="$(cat guest-callbacks.txt 2>/dev/null)"; then
    GCB_WHY="guest-callbacks.txt is on this box and could not be read"
    return 1
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line="${line%%#*}"
    c="" target="" rest=""
    read -r c target rest <<<"$line" || true
    [ -n "$c" ] || continue
    name="${target%:*}"
    port="${target##*:}"
    # A name is one lower-case DNS label: no dot, so no provider's host and no network-qualified name.
    if [ -n "$rest" ] || [ "$name" = "$target" ] \
      || [[ ! "$c" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] \
      || [[ ! "$name" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] \
      || [[ ! "$port" =~ ^[1-9][0-9]{3,4}$ ]] || [ "$port" -lt 1024 ] || [ "$port" -gt 65535 ]; then
      GCB=""
      GCB_WHY="guest-callbacks.txt line $n is not one '<container> <name>:<port>' with a port from 1024 to 65535"
      return 1
    fi
    if ! grep -qxF -- "$c" <<<"$1"; then
      GCB=""
      GCB_WHY="guest-callbacks.txt line $n names $c, and guests.txt does not"
      return 1
    fi
    if grep -qxF -- "$name" <<<"$(cut -f2 <<<"$GCB")" || grep -qxF -- "$port" <<<"$(cut -f3 <<<"$GCB")"; then
      GCB=""
      GCB_WHY="guest-callbacks.txt line $n repeats the name or the port of an earlier line"
      return 1
    fi
    GCB="$GCB$c"$'\t'"$name"$'\t'"$port"$'\n'
  done <<<"$raw"
}
# The configuration guest-callback runs, from GCB and core's subnets (one a line, $1). Each call
# back answers a caller on core and refuses every other, so a guest on the callbacks network cannot
# reach another guest through it in the stack's name. With no call back it answers 404 on one port.
guest_callbacks_caddyfile() {
  local c name port subnets
  subnets="$(grep . <<<"$1" | tr '\n' ' ')"
  subnets="${subnets% }"
  printf '%s\n' "# Written by install.sh from guest-callbacks.txt and core's subnets (CLAUDE.md invariant 77)." \
    "# Edit guest-callbacks.txt and run ./install.sh; status compares this file with what it would write." \
    "{" "	admin off" "	auto_https off" "	persist_config off" "}"
  if [ -z "$GCB" ]; then
    printf '%s\n' ":8080 {" "	respond \"guest-callback: guest-callbacks.txt declares no call back\" 404" "}"
    return 0
  fi
  while IFS=$'\t' read -r c name port; do
    [ -n "$c" ] || continue
    printf '%s\n' "# $c" ":$port {" "	@core remote_ip $subnets" "	route {" \
      "		reverse_proxy @core $name:$port {" "			flush_interval -1" "		}" \
      "		respond \"guest-callback: only a service on core may call a guest back\" 403" "	}" "}"
  done <<<"$GCB"
}
# Core's subnets, one a line; empty when Docker does not say.
guest_core_subnets() { # NETWORK
  docker network inspect --format '{{range .IPAM.Config}}{{.Subnet}}{{"\n"}}{{end}}' "$1" 2>/dev/null | grep . || true
}
# guest-callbacks: end
drift_measure() {
  local cfg file_cfg pins project ids rows mine nets net out member strangers="" live
  local guest_net guests guests_raw seen_guests line line_no rest stack_names names clash odd on alias
  local callback_net cb_guests seen_cb stolen owner o cb_want cb_have
  local svc pin profiles restart id oneoff name image state code restarts ro limit capdrop secopt
  drift_raw=""
  drift_want=""
  if ! cfg="$("${COMPOSE[@]}" --profile '*' config 2>/dev/null)"; then
    drift_cannot "compose could not resolve compose.yaml, so there is no pin to compare with"
    return 0
  fi
  pins="$(awk '
    function emit() { if (svc != "") print svc "|" img "|" prof "|" rst; svc = ""; img = ""; prof = ""; rst = "" }
    /^services:/ { on = 1; next }
    /^[^ ]/ { if (on) emit(); on = 0 }
    !on { next }
    /^  [^ ]/ { emit(); svc = $1; sub(/:$/, "", svc); inprof = 0; next }
    /^    profiles:/ { inprof = 1; next }
    /^      - / { if (inprof) prof = prof (prof == "" ? "" : " ") $2; next }
    /^    [^ ]/ { inprof = 0 }
    /^    image: / { if (img == "") img = $2 }
    /^    restart: / { rst = $2; gsub(/["\047]/, "", rst) }
    END { emit() }' <<<"$cfg")"
  project="$(awk '/^name: / { print $2 }' <<<"$cfg")"
  if [ -z "$pins" ] || [ -z "$project" ]; then
    drift_cannot "compose gave no services or no project name, so there is no pin to compare with"
    return 0
  fi
  file_cfg="$cfg"
  if [ -f compose.override.yaml ]; then
    drift_tally note compose.override.yaml '' "on this box, and what it sets counts as the pin here"
    if ! file_cfg="$("${COMPOSE[@]}" -f compose.yaml --profile '*' config 2>/dev/null)"; then
      drift_cannot "compose could not resolve compose.yaml without its override"
      return 0
    fi
  fi
  # What the file gives each service: "service|read_only|pids_limit|ALL|true|file".
  drift_want="$(awk '
    function emit() { if (svc != "") print svc "|" ro "|" pids "|" cap "|" nnp "|" sc; svc = ""; ro = ""; pids = ""; cap = ""; nnp = ""; sc = "" }
    /^services:/ { on = 1; next }
    /^[^ ]/ { if (on) emit(); on = 0 }
    !on { next }
    /^  [^ ]/ { emit(); svc = $1; sub(/:$/, "", svc); list = ""; next }
    /^    [^ ]/ { list = "" }
    /^    read_only: / { ro = $2 }
    /^    pids_limit: / { pids = $2 }
    /^    cap_drop:/ { list = "cap" }
    /^    security_opt:/ { list = "sec" }
    /^      - ALL$/ { if (list == "cap") cap = "ALL" }
    /^      - no-new-privileges:true$/ { if (list == "sec") nnp = "true" }
    /^      - seccomp:/ { if (list == "sec") sc = "file" }
    END { emit() }' <<<"$file_cfg")"
  # The file as written: "service|variable|default". A literal image has no variable.
  drift_raw="$(awk '
    /^services:/ { on = 1; next }
    /^[^ #]/ { on = 0 }
    on && /^  [a-z0-9-]+:[ ]*$/ { svc = $1; sub(/:$/, "", svc) }
    on && /^    image: / {
      v = $2; var = ""
      if (match(v, /^[$][{][A-Za-z0-9_]+:-/)) {
        var = substr(v, 3, RLENGTH - 4)
        v = substr(v, RLENGTH + 1)
        sub(/[}]$/, "", v)
      }
      print svc "|" var "|" v
    }' compose.yaml 2>/dev/null || true)"
  if ! ids="$(docker ps -a -q --no-trunc --filter "label=com.docker.compose.project=$project" 2>/dev/null)"; then
    drift_cannot "Docker did not answer, so nothing here says what runs"
    return 0
  fi
  if [ -z "$ids" ]; then
    drift_cannot "Docker has no container of project $project"
    return 0
  fi
  # shellcheck disable=SC2086  # one id per line, hex, and each has to be its own argument
  if ! rows="$(docker inspect --format '{{.Id}}|{{index .Config.Labels "com.docker.compose.service"}}|{{index .Config.Labels "com.docker.compose.oneoff"}}|{{.Name}}|{{.Image}}|{{.State.Status}}|{{.State.ExitCode}}|{{.RestartCount}}|{{.HostConfig.ReadonlyRootfs}}|{{.HostConfig.PidsLimit}}|{{.HostConfig.CapDrop}}|{{.HostConfig.SecurityOpt}}' $ids 2>/dev/null)"; then
    drift_cannot "Docker would not describe the containers of project $project"
    return 0
  fi
  while IFS='|' read -r svc pin profiles restart; do
    if [ -z "$pin" ]; then
      drift_cannot "compose names no image for $svc"
      continue
    fi
    mine="$(awk -F'|' -v s="$svc" '$2 == s && $3 != "True"' <<<"$rows")"
    if [ -z "$mine" ]; then
      drift_absent "$svc" "$profiles" "$restart"
      continue
    fi
    # An interrupted recreate can leave a stopped copy beside the one that runs. The one that
    # runs is what the service is judged by, and the copy is named so nobody mistakes it.
    live=""
    while IFS='|' read -r _ _ _ _ _ state _ _ _ _ _ _; do
      case "$state" in running|restarting|paused) live=1 ;; esac
    done <<<"$mine"
    while IFS='|' read -r _ _ _ name image state code restarts ro limit capdrop secopt; do
      case "$state" in
        running|restarting|paused)
          drift_judge "$svc" "$pin" "$image" "$state" "$restarts"
          drift_baseline "$svc" "$ro" "$limit" "$capdrop" "$secopt"
          ;;
        *)
          if [ -n "$live" ]; then
            [ "$state" != exited ] || state="exited $code"
            drift_tally note "$svc" "$state" "$(drift_short "$image")  a stopped copy beside the one that runs: ${name#/}"
          else
            drift_stopped "$svc" "$pin" "$profiles" "$restart" "$image" "$state" "$code" "$restarts"
          fi
          ;;
      esac
    done <<<"$mine"
  done <<<"$pins"
  # This project's containers compose.yaml does not declare, and the runs a person started by hand.
  while IFS='|' read -r _ svc oneoff name _ state _ _ _ _ _ _; do
    if [ "$oneoff" = True ]; then
      drift_tally note "$svc" "$state" "a one-off run, not compared: ${name#/}"
    elif ! grep -q -- "^$svc|" <<<"$pins"; then
      if [ "$state" = running ]; then
        drift_tally FAIL "${name#/}" "$state" "unknown container: of this project, and compose.yaml has no service $svc"
      else
        drift_tally note "${name#/}" "$state" "of this project, and compose.yaml has no service $svc"
      fi
    fi
  done <<<"$rows"
  # A container with no project label is on no list above: only the networks show it.
  if ! nets="$(docker network ls -q --filter "label=com.docker.compose.project=$project" 2>/dev/null)"; then
    drift_cannot "Docker would not list the networks of project $project"
    return 0
  fi
  if [ -z "$nets" ]; then
    drift_cannot "Docker has no network of project $project"
    return 0
  fi
  for net in $nets; do
    if ! out="$(docker network inspect --format '{{.Name}}|{{range $id, $c := .Containers}}{{$id}}={{$c.Name}} {{end}}' "$net" 2>/dev/null)"; then
      drift_cannot "Docker would not describe network $net"
      continue
    fi
    for member in ${out#*|}; do
      grep -qxF -- "${member%%=*}" <<<"$ids" && continue
      strangers="$strangers${member%%=*}|${member#*=}|${out%%|*}
"
    done
  done
  # The containers of other projects this box lets in (invariant 77): one name per line in
  # guests.txt beside compose.yaml, written by the operator and never by this installer. A name
  # there lets that container onto the guests network and nowhere else: the rule is here, not in
  # the file, so no line can let a guest onto core. A file that is there and cannot be read, or a
  # line that is no container name, lets nobody in and says so.
  guest_net="${project}_guests"
  # Every name a service of this stack is reached by: the services, the aliases the file gives,
  # the names of the project's containers, and every dotted host a URL in the resolved file calls
  # (a provider's API: Docker answers a name it knows before it asks outside). A single-label host
  # in a URL is left out on purpose: a guest is called back by a name of its own (guest-callbacks.txt).
  # Only a person with Docker on this box can give a container an alias, so this catches a guest's
  # compose file that took a stack name by mistake.
  stack_names="$(cut -d'|' -f1 <<<"$pins")
$(awk '/^        aliases:/ { a = 1; next } a && /^          - / { print $2; next } { a = 0 }' <<<"$cfg")
$(awk -F'|' '{ sub(/^\//, "", $4); print $4 }' <<<"$rows")
$(grep -oE '[a-z][a-z0-9+.-]*://[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+' <<<"$cfg" | sed 's#^.*://##' | sort -u || true)"
  guests=""
  if [ -e guests.txt ]; then
    if ! guests_raw="$(cat guests.txt 2>/dev/null)"; then
      drift_cannot "guests.txt is on this box and could not be read, so no container is taken for a guest"
    else
      line_no=0
      while IFS= read -r line || [ -n "$line" ]; do
        line_no=$((line_no + 1))
        line="${line%%#*}"
        read -r line rest <<<"$line" || true
        [ -n "$line" ] || continue
        if [ -n "$rest" ] || [[ ! "$line" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]]; then
          drift_cannot "guests.txt line $line_no is not one container name, so no container is taken for a guest"
          guests=""
          break
        fi
        guests="$guests$line
"
      done <<<"$guests_raw"
    fi
  fi
  # The guests this stack calls back, and the configuration guest-callback runs against the one
  # guest-callbacks.txt and core's subnets make: an edit nobody installed, or a core recreated with
  # another subnet, leaves a call back answering the wrong guest or the wrong callers.
  callback_net="${project}_callbacks"
  cb_guests=""
  if ! guest_callbacks_read "$guests"; then
    drift_cannot "$GCB_WHY, so no container is taken for a guest called back"
  else
    cb_guests="$(cut -f1 <<<"$GCB")"
    if grep -q '^guest-callback|' <<<"$pins"; then
      cb_want="$(guest_callbacks_caddyfile "$(guest_core_subnets "${project}_core")")"
      if ! cb_have="$(cat guest-door/callback/Caddyfile 2>/dev/null)"; then
        drift_tally FAIL guest-callback '' "guest-door/callback/Caddyfile is missing: run ./install.sh"
      elif [ "$cb_want" != "$cb_have" ]; then
        drift_tally FAIL guest-callback '' "runs a configuration guest-callbacks.txt and core's subnets no longer make: run ./install.sh"
      fi
    fi
  fi
  # Read twice, not filtered: a probe of a second status run or a person's debug shell look the
  # same, and only the debug shell is still there a moment later. A filter on --rm or on the
  # probes' image would hide exactly that shell.
  seen_guests=""
  seen_cb=""
  if [ -n "$strangers" ]; then
    sleep 2
    while IFS='|' read -r id name net; do
      [ -n "$id" ] || continue
      state="$(docker inspect --format '{{.State.Status}}' "$id" 2>/dev/null || true)"
      [ -n "$state" ] || continue
      if ! grep -qxF -- "$name" <<<"$guests"; then
        drift_tally FAIL "$name" "$state" "unknown container on $net"
      elif [ "$net" = "$guest_net" ] || { [ "$net" = "$callback_net" ] && grep -qxF -- "$name" <<<"$cb_guests"; }; then
        if [ "$net" = "$guest_net" ]; then
          seen_guests="$seen_guests$name
"
        else
          seen_cb="$seen_cb$name
"
        fi
        # guest-door and guest-callback sit on core and on a guests' network, and reach the doors
        # and the guests by name. A guest that answers there to a name of the stack's could be handed
        # a call meant for a door, and one that answers on callbacks to another guest's call-back
        # name, a call back meant for that guest; so a guest's every name there is held to both.
        # One name a line, "network<TAB>name", read by read and never split by the shell.
        if ! names="$(docker inspect --format $'{{range $n, $e := .NetworkSettings.Networks}}{{range $e.Aliases}}{{$n}}\t{{.}}\n{{end}}{{range $e.DNSNames}}{{$n}}\t{{.}}\n{{end}}{{end}}' "$id" 2>/dev/null)"; then
          drift_cannot "Docker would not say what names $name answers to on $net"
          continue
        fi
        # Its container name answers on every network it is on, whatever DNSNames lists.
        names="$names"$'\n'"$net"$'\t'"$name"
        # DNS takes no notice of case or of a final dot, so neither does this. A name that is no
        # DNS name (a space, a comma) is a FAIL of its own: nothing here guesses how it resolves.
        clash=""
        odd=""
        stolen=""
        owner=""
        while IFS=$'\t' read -r on alias; do
          [ "$on" = "$net" ] || continue
          alias="${alias%.}"
          [ -n "$alias" ] || continue
          if [[ ! "$alias" =~ ^[A-Za-z0-9_.-]+$ ]]; then odd="$alias"; continue; fi
          if grep -qixF -- "$alias" <<<"$stack_names"; then clash="$alias"; fi
          if [ "$net" = "$callback_net" ]; then
            o="$(awk -F'\t' -v n="$alias" 'tolower($2) == tolower(n) { print $1 }' <<<"$GCB")"
            if [ -n "$o" ] && [ "$o" != "$name" ]; then stolen="$alias"; owner="$o"; fi
          fi
        done <<<"$names"
        if [ -n "$clash" ]; then
          drift_tally FAIL "$name" "$state" "a guest on $net that answers to $clash, a name of this stack's own"
        elif [ -n "$odd" ]; then
          drift_tally FAIL "$name" "$state" "a guest on $net that answers to a name that is no DNS name: $odd"
        elif [ -n "$stolen" ]; then
          drift_tally FAIL "$name" "$state" "a guest on $net that answers to $stolen, the call-back name guest-callbacks.txt gives $owner"
        elif [ "$net" = "$guest_net" ]; then
          drift_tally note "$name" "$state" "a guest on $net, named in guests.txt"
        else
          drift_tally note "$name" "$state" "a guest on $net, called back as named in guest-callbacks.txt"
        fi
      elif grep -qxF -- "$name" <<<"$cb_guests"; then
        drift_tally FAIL "$name" "$state" "unknown container on $net: guests.txt lets it onto $guest_net, guest-callbacks.txt onto $callback_net, and nowhere else"
      else
        drift_tally FAIL "$name" "$state" "unknown container on $net: guests.txt lets it onto $guest_net and nowhere else"
      fi
    done <<<"$strangers"
  fi
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    grep -qxF -- "$line" <<<"$seen_guests" || drift_tally note "$line" '' "named in guests.txt, and not on $guest_net"
  done <<<"$guests"
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    grep -qxF -- "$line" <<<"$seen_cb" || drift_tally note "$line" '' "named in guest-callbacks.txt, and not on $callback_net"
  done <<<"$cb_guests"
  if [ "$drift_matched" -eq 0 ] && [ "$drift_differ" -eq 0 ]; then
    drift_cannot "no container could be held to a pin"
  fi
}
running_images() {
  drift_matched=0
  drift_differ=0
  drift_skipped=0
  drift_noted=0
  printf '\n   drift check: what runs, as the Docker on this box reports it, against the pins in %s/compose.yaml\n' "$PWD"
  drift_measure
  printf '   drift check: %s on their pin, %s failed, %s skipped, %s noted\n' "$drift_matched" "$drift_differ" "$drift_skipped" "$drift_noted"
  printf '   this is a drift check: it compares what Docker on this box says with what compose.yaml on this box says, and a person with root on this box can change either side.\n'
}
# running-images: end

# ---- the browser's sandbox, as this host answers for it (CLAUDE.md invariants 71 and 73) -----
# browser-apparmor: begin
# Chrome's sandbox needs a user namespace it can map itself into and chroot inside, and AppArmor
# answers differently per host. On Debian 13 docker-default has no userns rule, so the kernel
# refuses userns_create. On Ubuntu 24.04 kernel.apparmor_restrict_unprivileged_userns is 1, so an
# unconfined process gets the namespace and loses its capabilities in it, and docker-default is
# what keeps them. So compose.yaml cannot name one value, and a person should not have to.
#
# The profile of our own, apparmor/scopyx-browser, is docker-default plus `userns,`, and it is the
# first thing asked: where AppArmor is on and apparmor_parser is there, it is put in
# /etc/apparmor.d (the host loads it again at boot, before Docker restarts the container) and
# loaded with apparmor_parser -r. Nothing else changes on a host with no AppArmor, an old parser
# that cannot read the rule, or a failed load: the throwaway then asks docker-default, then
# unconfined, as before.
#
# This asks the host. A throwaway under the browser's own flags takes the same steps Chrome takes
# (a new user namespace, a map, a chroot) under the narrowest profile first. busybox, because the
# browser's image is a gigabyte that most boxes never pull, and the answer is the host's.
# Measured to agree with Chrome itself on both hosts: docs/evidence/browser-sandbox/.
BROWSER_AA_FILE=apparmor/scopyx-browser
browser_probe() { # APPARMOR COMMAND...
  local aa="$1"
  shift
  docker run --rm --user 65532:65532 --cap-drop ALL --read-only --network none \
    --security-opt no-new-privileges:true --security-opt "seccomp=$STACK_DIR/$BROWSER_SECCOMP" \
    --security-opt "apparmor=$aa" "$BUSYBOX_IMAGE" "$@" >/dev/null 2>&1
}
browser_aa_enabled() { # AppArmor is on in this kernel, and there is a parser to load with
  [ "$(cat "${BROWSER_AA_SYS:-/sys}/module/apparmor/parameters/enabled" 2>/dev/null || true)" = Y ] \
    && command -v apparmor_parser >/dev/null 2>&1
}
browser_aa_dockerd_label() { # dockerd's AppArmor profile as the kernel names it, or "unreadable"
  # apparmor/scopyx-browser lets signals in from unconfined, runc and crun, as docker-default does when
  # dockerd is unconfined. A dockerd under a profile of its own (snap's) signals from that profile, so
  # `docker stop` would not reach a browser under ours.
  local pid f label proc="${BROWSER_AA_PROC:-/proc}"
  pid="$(pgrep -xo dockerd 2>/dev/null || true)"
  if [ -n "$pid" ]; then
    for f in "$proc/$pid/attr/apparmor/current" "$proc/$pid/attr/current"; do
      if [ -r "$f" ] && label="$(head -n1 "$f" 2>/dev/null)" && [ -n "$label" ]; then
        printf '%s' "${label% (*)}"
        return 0
      fi
    done
  fi
  printf unreadable
}
browser_aa_loaded() { # the kernel holds the profile, read from where the kernel lists them
  grep -q '^scopyx-browser (enforce)$' "${BROWSER_AA_SYS:-/sys}/kernel/security/apparmor/profiles" 2>/dev/null
}
browser_aa_load() { # 0 when the profile is loaded and kept for the next boot; 1 and the host as it was when not
  local src="$STACK_DIR/$BROWSER_AA_FILE" dst="${BROWSER_AA_DIR:-/etc/apparmor.d}/scopyx-browser" label
  [ -f "$src" ] || return 1
  browser_aa_enabled || return 1
  label="$(browser_aa_dockerd_label)"
  if [ "$label" != unconfined ]; then
    note "browser sandbox: dockerd runs under AppArmor profile $label, and signals from it are not allowed by apparmor/scopyx-browser, so it is not offered"
    return 1
  fi
  # A second run changes nothing: the same file in place, and the kernel holding it.
  if cmp -s "$src" "$dst" && browser_aa_loaded; then return 0; fi
  if ! apparmor_parser -r "$src" >/dev/null 2>&1; then
    note "browser sandbox: this host's apparmor_parser would not load apparmor/scopyx-browser (an older parser does not know the userns rule, and a run that is not root cannot load anything), so it is not offered"
    return 1
  fi
  if ! install -m 0644 "$src" "$dst" 2>/dev/null; then
    note "browser sandbox: apparmor/scopyx-browser loaded but could not be kept in ${dst%/*}, so it would be gone at the next boot and it is not offered"
    return 1
  fi
  note "browser sandbox: loaded AppArmor profile scopyx-browser from apparmor/scopyx-browser, kept as $dst"
}
browser_apparmor_apply() { # writes SCOPYX_BROWSER_APPARMOR to .env, on every run: a host can change
  local one pick="" order="docker-default unconfined"
  # A throwaway that cannot start at all says nothing about the sandbox, so that is asked first.
  if ! browser_probe docker-default true; then
    note "browser sandbox: not measured, a throwaway would not start here, so SCOPYX_BROWSER_APPARMOR stays as it was"
    return 0
  fi
  if browser_aa_load; then order="scopyx-browser $order"; fi
  for one in $order; do
    if browser_probe "$one" unshare -Ur chroot / /bin/true; then
      pick="$one"
      break
    fi
  done
  if [ -z "$pick" ]; then
    note "browser sandbox: this host gives it no user namespace under any AppArmor line, so scopyx-browser answers browse with the error and fetches nothing. The README, \"About the sandbox\", has the ways out"
    return 0
  fi
  env_set_if_changed SCOPYX_BROWSER_APPARMOR "$pick"
  note "browser sandbox: apparmor=$pick is the narrowest line Chrome's sandbox starts under on this host (measured, saved in .env)"
}
# browser-apparmor: end

# browser-profile: begin
# What the running browser is confined by, one line in `status`, read from Docker and held to what
# .env names and to what the host loads (CLAUDE.md invariant 73). A browser under unconfined on a
# host that could give it apparmor/scopyx-browser is a FAIL: it is the state 1.7.1 left Debian 13 in.
browser_profile_status() {
  local id got want src dst why="" dl why_not=""
  id="$(docker ps -q --filter "label=com.docker.compose.project=${NET%_core}" \
    --filter "label=com.docker.compose.service=scopyx-browser" 2>/dev/null | head -n1 || true)"
  if [ -z "$id" ]; then
    printf '   skip  %s  (no scopyx-browser runs here)\n' "browser AppArmor profile"
    return 0
  fi
  got="$(docker inspect --format '{{.AppArmorProfile}}' "$id" 2>/dev/null || true)"
  want="${SCOPYX_BROWSER_APPARMOR:-docker-default}"
  src="$STACK_DIR/$BROWSER_AA_FILE"
  dst="${BROWSER_AA_DIR:-/etc/apparmor.d}/scopyx-browser"
  if [ -z "$got" ] && [ "$(cat "${BROWSER_AA_SYS:-/sys}/module/apparmor/parameters/enabled" 2>/dev/null || true)" != Y ]; then
    printf '   ok    %s: none, this host has no AppArmor\n' "browser AppArmor profile"
    return 0
  fi
  [ -n "$got" ] || got="none"
  case "$got" in
    unconfined|none)
      if [ -f "$src" ] && browser_aa_enabled; then
        dl="$(browser_aa_dockerd_label)"
        if [ "$dl" = unconfined ]; then
          why="the browser runs under $got, and this host could confine it by scopyx-browser: run ./install.sh, then recreate the browser"
        else
          why_not=" (not scopyx-browser: dockerd runs under AppArmor profile $dl)"
        fi
      fi
      ;;
    scopyx-browser)
      if ! cmp -s "$src" "$dst"; then
        why="the host's $dst is not the stack's $BROWSER_AA_FILE"
      elif ! browser_aa_loaded; then
        why="the kernel does not list scopyx-browser as loaded"
      fi
      ;;
  esac
  if [ -z "$why" ] && [ "$got" != "$want" ] && [ "$got" != none ]; then
    why=".env names $want and the browser runs under $got: recreate it"
  fi
  if [ -n "$why" ]; then
    printf '   FAIL  %s: %s. %s\n' "browser AppArmor profile" "$got" "$why"
    fail=$((fail+1))
  else
    printf '   ok    %s: %s%s\n' "browser AppArmor profile" "$got" "$why_not"
  fi
}
# browser-profile: end

# install-journal: begin
# The install journal and the rollback index (CLAUDE.md invariant 68). A guard against
# running the wrong tree by mistake: a stale clone, the wrong tag, an old path in a script.
# It is not protection against an attacker. This check lives inside the tree it checks and
# the tree is not signed, so an older tree simply does not have it, and root on the box can
# edit the journal.
#
# The decision reads a plain integer and never a version. A version says when a tree was
# cut; the index says an older tree has become unsafe. So most releases share an index, the
# rollback trees kept on a box still pass, and no dotted number is ever compared in bash.
#
# STACK_VERSION is what the journal records: the newest docs/releases/vX.Y.Z.md, the same
# number as x-stack-version in compose.yaml (scripts/version-is-one-number.sh).
STACK_VERSION="1.29.0"
# Raised only when an older tree has become unsafe to run on a box that ran this one, and
# only with a line in that release's notes that starts `security:` or `irreversible:` and
# names `rollback index N` (scripts/rollback-floor.sh).
STACK_ROLLBACK_INDEX=1
# One line per event, root's, 0640, only ever appended to. The floor of a box is the highest
# index of a `good` line: a run that ended with every check passed. An `attempt` with no
# result after it is a run that stopped on the way.
JOURNAL="$STACK_DIR/.install-history"
JOURNAL_LINE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z (first-seen|attempt|good|failed|rollback) version=([^ ]+) index=(0|[1-9][0-9]{0,8}) commit=([^ ]+)( .*)?$'
# A line that cannot be read is named and never skipped: a skipped line can be the one that
# held the floor. Sets journal_bad to its number, or to 0 when the path is not a readable file.
journal_read() {
  local n=0 line
  journal_floor=""
  journal_floor_version=""
  journal_good=""
  journal_override=""
  journal_bad=""
  [ -e "$JOURNAL" ] || return 0
  if [ ! -f "$JOURNAL" ] || [ ! -r "$JOURNAL" ]; then
    journal_bad=0
    return 0
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    if ! [[ "$line" =~ $JOURNAL_LINE ]]; then
      [ -n "$journal_bad" ] || journal_bad="$n"
      continue
    fi
    case "${BASH_REMATCH[1]}" in
      good)
        journal_good="$line"
        if [ -z "$journal_floor" ] || [ "${BASH_REMATCH[3]}" -gt "$journal_floor" ]; then
          journal_floor="${BASH_REMATCH[3]}"
          journal_floor_version="${BASH_REMATCH[2]}"
        fi
        ;;
      rollback) journal_override="$line" ;;
    esac
  done <"$JOURNAL"
}
# One line of a file the floor is read from: any alphabet, and nothing that could end the
# line or the quotes around it, because a reason with a new line in it is a forged run.
rollback_reason_ok() { # REASON
  [ "${#1}" -le 300 ] || return 1
  [ -n "${1//[[:space:]]/}" ] || return 1
  case "$1" in
    *[[:cntrl:]]*|*\"*|*\\*) return 1 ;;
  esac
}
# In the preflight, before a package, a file or a container changes, and again each time the lock is taken: the
# wait for it can be the time another install raises the floor in, and the last answer counts. Reads and refuses; the
# first line of this run is written by journal_begin, after every refusal.
rollback_said=""
rollback_note() { # the check runs again under the lock, and what it says is said once
  case "$rollback_said" in *"[$1]"*) return 0 ;; esac
  rollback_said="${rollback_said}[$1]"
  note "$1"
}
rollback_floor_check() {
  local why
  rollback_reason=""
  journal_first_seen=0
  journal_read
  if [ ! -e "$JOURNAL" ] && [ -f "$STACK_DIR/.env" ]; then journal_first_seen=1; fi
  if [ -n "$journal_bad" ]; then
    why="$JOURNAL cannot be read (line $journal_bad), so the floor of this box is not known.
   Correct or remove that line by hand. To go on before that:"
  elif [ -n "$journal_floor" ] && [ "$STACK_ROLLBACK_INDEX" -lt "$journal_floor" ]; then
    why="this tree is stack $STACK_VERSION (rollback index $STACK_ROLLBACK_INDEX). This box has run index $journal_floor since $journal_floor_version.
   Going below it can run images with known defects, or data a newer release changed.
   If you mean it:"
  else
    [ "${ALLOW_ROLLBACK:-}" != 1 ] || rollback_note "ALLOW_ROLLBACK=1 is set and this run does not need it, so nothing is recorded as an override"
    return 0
  fi
  if [ "${ALLOW_ROLLBACK:-}" != 1 ]; then
    die "$why
     ALLOW_ROLLBACK=1 ROLLBACK_REASON='why' ./install.sh
   In a piped install the two go before bash, not before curl.
   Nothing was changed."
  fi
  rollback_reason_ok "${ROLLBACK_REASON:-}" \
    || die "ALLOW_ROLLBACK=1 needs ROLLBACK_REASON: a written reason, one line of at most 300 characters with no quote or backslash, which goes in the journal. Nothing was changed."
  rollback_reason="$ROLLBACK_REASON"
  rollback_note "going on under ALLOW_ROLLBACK=1; the reason goes in $JOURNAL, and the floor of this box does not move"
}
# Two requests fetch a piped install, so the compose file may be another commit's.
stack_version_check() { # FILE: the compose file this run is about to use
  local v
  v="$(awk -F'"' '/^x-stack-version:/ { print $2 }' "$1" 2>/dev/null || true)"
  if [ "$v" != "$STACK_VERSION" ]; then
    rm -f "$STACK_DIR/compose.yaml.fetched"
    die "this install.sh is stack $STACK_VERSION and its compose file says ${v:-no version at all}: the two are not one tree. Run it again, or from a clone of one tag. Nothing in $STACK_DIR was changed."
  fi
}
journal_append() { # LINE
  ( umask 027; printf '%s\n' "$1" >>"$JOURNAL" ) || return 1
  chmod 0640 "$JOURNAL"
}
journal_entry() { # EVENT: when, what, and which tree
  printf '%s %s version=%s index=%s commit=%s' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$STACK_VERSION" "$STACK_ROLLBACK_INDEX" "$journal_tree"
}
# The first lines of a run, after every refusal and before the box's files change.
journal_begin() { # TREE: its directory, empty for a piped install, which has no commit to name
  local cv dv
  journal_tree=piped
  local tt=""
  if tree_tmp_valid "${STACK_TREE_TMP:-}"; then tt="$(cd "$STACK_TREE_TMP" && pwd -P)" || tt=""; fi
  if [ -n "${STACK_TREE_VERIFIED:-}" ] && [ -n "$1" ] && [ -n "$tt" ] \
     && [[ "$(cd "$1" && pwd -P)" == "$tt"/* ]]; then
    # The tag tree_bootstrap checked (invariant 84), or main-unsigned: the tree has no .git to describe. Only
    # for a tree inside the bootstrap's own temporary directory, so a variable set by hand names nothing.
    journal_tree="$STACK_TREE_VERIFIED"
    case "$journal_tree" in ""|*[!A-Za-z0-9._+-]*) journal_tree=unknown ;; esac
  elif [ -n "$1" ]; then
    journal_tree="$(git -c safe.directory="$1" -C "$1" describe --tags --always 2>/dev/null || true)"
    case "$journal_tree" in ""|*[!A-Za-z0-9._+-]*) journal_tree=unknown ;; esac
  fi
  dv="$(docker version --format '{{.Server.Version}}' 2>/dev/null || true)"
  cv="$("${COMPOSE[@]}" version --short 2>/dev/null || true)"
  case "$dv" in ""|*[!A-Za-z0-9._+~-]*) dv=unknown ;; esac
  case "$cv" in ""|*[!A-Za-z0-9._+~-]*) cv=unknown ;; esac
  if [ "$journal_first_seen" = 1 ]; then
    journal_append "$(journal_entry first-seen)" || die "could not write $JOURNAL"
  fi
  if [ -n "$rollback_reason" ]; then
    journal_append "$(journal_entry rollback) reason=\"$rollback_reason\"" || die "could not write $JOURNAL"
  fi
  journal_append "$(journal_entry attempt) compose=$cv docker=$dv${secrets_over:+ over_unfinished=\"$secrets_over\"}" || die "could not write $JOURNAL"
}
# The last thing a run does. Only a run with no failed check moves the floor.
journal_end() {
  local line
  if [ "$fail" -eq 0 ]; then
    line="$(journal_entry good)"
  else
    line="$(journal_entry failed) fail=$fail"
  fi
  journal_append "$line" || note "could not write $JOURNAL: this run is not recorded, and the floor of this box did not move"
}
# What status says about it: one line, and it only reads.
journal_status() {
  local good="none recorded" override="none" reason
  journal_read
  if [ ! -e "$JOURNAL" ]; then
    printf '   install journal: no journal on this box, so it has no floor; a run of a tree that keeps one starts it\n'
    return 0
  fi
  if [ -n "$journal_bad" ]; then
    printf '   install journal: %s cannot be read (line %s), so the floor of this box is not known\n' "$JOURNAL" "$journal_bad"
    return 0
  fi
  if [ -n "$journal_good" ] && [[ "$journal_good" =~ $JOURNAL_LINE ]]; then
    good="${journal_good%% *}, version ${BASH_REMATCH[2]}, commit ${BASH_REMATCH[4]}, index ${BASH_REMATCH[3]} (floor $journal_floor)"
  fi
  if [ -n "$journal_override" ] && [[ "$journal_override" =~ $JOURNAL_LINE ]]; then
    reason="${journal_override#*reason=\"}"
    override="${journal_override%% *}, index ${BASH_REMATCH[3]}: ${reason%\"}"
  fi
  printf '   install journal: last good install %s; last override %s\n' "$good" "$override"
}
# install-journal: end

# tool-hold: begin
# A tool call of an agent nothing grants is held for a person, on a box where nobody chose
# anything (CLAUDE.md invariant 70). Model calls pass, and only a grant lifts the hold: a
# restriction on the agent never does. That is wardryx 2.6.0's `when_no_grant: hold`, on one
# rule with target "*", so an agent id with no agent:// scheme cannot walk past it.
#
# The rule and the grants this stack needs for its own checks are one block in policy.yaml,
# between two marker lines this block alone writes, so TOOL_HOLD=0 takes out everything a
# wardryx older than 2.6.0 would refuse at load. Every line outside the markers is the
# operator's, byte for byte. wardryx reads policy.yaml at start, so a run that changes it
# restarts wardryx after `up` (section 5). A grant written with `./install.sh agent-allow`
# goes through PUT /v1/policies instead: in force with no restart, and on the record.
#
# A box with a history is asked first. Before anything on it changes, wardryx's own replay
# puts the box's recorded decisions to the policy this run would write. If an agent outside
# the seeds would be held, the run stops with the list and changes nothing, so nothing that
# worked yesterday stops without a word. Nothing is written before that question: no line in
# the journal, so a stopped run cannot move the floor (invariant 68), and the image it pulled
# to ask goes again. A new box has no history, and a box that carries the block was asked.
#
# TOOL_HOLD=1 in the environment is the operator's decision to turn it on over that list. It
# is read from the environment and never from .env, like ALLOW_ROLLBACK: a line left in a
# file must not answer for a person.
TOOL_HOLD_WARDRYX_IMAGE="ghcr.io/taipanbox/wardryx:v2.11.0@sha256:5d15ceb8013e400eaffd20178295d70747fac4d6cee19c0af0dc63cafc9a79c5"
TOOL_HOLD_ON=1
TOOL_HOLD_SAID=""
NET="${NET:-agent-stack_core}"
TOOL_HOLD_POLICY_CHANGED=0
TOOL_HOLD_PREVIEW_READ=""
TOOL_HOLD_PREVIEW_DROPPED=0
tool_hold_env_get() { # NAME: what .env holds for NAME, single quotes removed
  local v
  [ -f "$STACK_DIR/.env" ] || return 0
  v="$(sed -n "/^$1=/{s///p;q;}" "$STACK_DIR/.env")"
  v="${v%$'\r'}"   # a file with CR LF line ends
  v="${v#\'}"
  v="${v%\'}"
  printf '%s' "$v"
}
tool_hold_resolve() { # reads TOOL_HOLD, then .env; sets TOOL_HOLD_ON and TOOL_HOLD_SAID
  local on="${TOOL_HOLD:-}"
  TOOL_HOLD_SAID="$on"
  [ -n "$on" ] || on="$(tool_hold_env_get TOOL_HOLD)"
  case "${on:-1}" in
    1) TOOL_HOLD_ON=1 ;;
    0) TOOL_HOLD_ON=0 ;;
    *) die "TOOL_HOLD must be 1 (on) or 0 (off). Nothing was installed." ;;
  esac
}
tool_hold_apply() { # keeps the choice in .env, so a re-run with nothing said changes nothing
  typed_set_env TOOL_HOLD "$TOOL_HOLD_ON"
}
tool_hold_domain() { # the trust domain, as the identity block reads it
  local td
  td="$(tool_hold_env_get RECORD_TRUST_DOMAIN)"
  [ -n "$td" ] || td="${RECORD_TRUST_DOMAIN:-local}"
  printf '%s' "$td"
}
# Whether this box reads the web through the broker. WITH_EGRESS only pulls the image and an
# operator starts the profile by hand, so three things say yes: this run names it, a scopyx of
# this project runs, or the block already carries the grant. Never with agent tokens off: the
# broker's route to scopyx needs them (invariant 55).
tool_hold_web_wanted() {
  local running
  if [ "${WITH_AGENT_TOKENS:-}" = 0 ] || [ "$(tool_hold_env_get TOKENFUSE_AGENT_TOKENS)" = off ]; then return 1; fi
  if [ -n "${WITH_EGRESS:-}${WITH_BROWSER:-}" ]; then return 0; fi
  if [ -f "$STACK_DIR/policy.yaml" ] && grep -q '^- name: grant-operator-web$' "$STACK_DIR/policy.yaml"; then return 0; fi
  running="$(docker ps --filter "label=com.docker.compose.project=${NET%_core}" --format '{{.Label "com.docker.compose.service"}}' 2>/dev/null || true)"
  grep -qxE 'scopyx|scopyx-browser' <<<"$running"
}
# How a grant may be reached. The broker says client-key for a static key, so leaving that out
# is what keeps a static key from borrowing a granted name. `none` stays in because scopyx asks
# wardryx about the same agent's fetch and sends no source at all, so a grant that took it out
# would deny the read the grant is for. A box that names `agents` among its static keys has
# said this agent comes with one, and is taken at its word.
tool_hold_sources() { # [static]: the identity sources of a grant, comma and space
  local keys
  keys=",$(tool_hold_env_get TOKENFUSE_AGENT_TOKENS_STATIC_KEYS),$(tool_hold_env_get TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS),"
  case "${1:-}$keys" in
    static*|*,agents,*) printf 'agent-token, client-key, none' ;;
    *) printf 'agent-token, none' ;;
  esac
}
# Whether the floor asks for the preview (CLAUDE.md invariant 102): a held call is then granted only by a
# person who opened its arguments, or when it has none. A block already in the file answers for itself, so a
# run neither adds the line to it nor takes it out. With no block the answer is .env's: TOOL_HOLD_PREVIEW=1 is
# written when this box's policy.yaml is first made, so a first run cut short still ends with the line. Never
# with previews off: nobody could open one, and no held call could be granted.
# A person may write that line in any form YAML has, and a run writes the block anew, so a form this does not
# know must not read as "not asked": the demand would be gone without a word. So only the forms yaml.v3 takes for
# false say no. Anything else that names the key, in any rule of the block, asks, and so does a block with an
# escape or a merge in it, which can hide the key. The same reader as in stack-k8s's lib/tool-hold.sh.
tool_hold_preview_said() { # stdin: a block. Each require_preview in it: yes, no, or "unclear" and its line
  awk '{ gsub(/\r/, "") }
    /^[ \t]*#/ { next }
    /\\/ || /<</ || /#.*require_preview/ { print "unclear " $0; next }
    { n = split($0, part, /require_preview/)
      for (i = 2; i <= n; i++) {
        v = part[i]; sub(/[ \t]#.*$/, "", v)
        sub(/^["\047]?[ \t]*:[ \t]+/, "", v); sub(/[ \t]*([,}].*)?$/, "", v)
        if (v ~ /^(true|True|TRUE|y|Y|yes|Yes|YES|on|On|ON)$/) print "yes"
        else if (v ~ /^(false|False|FALSE|n|N|no|No|NO|off|Off|OFF)$/) print "no"
        else print "unclear " $0
      } }'
}
tool_hold_floor_reads() { # what the block in policy.yaml says of it, a line for each time it says it
  local block
  block="$(sed -n '/^# tool-hold: begin/,/^# tool-hold: end/p' "$STACK_DIR/policy.yaml")" || return 1
  tool_hold_preview_said <<<"$block"
}
tool_hold_floor_asks() { # a file that cannot be read asks too
  local said
  said="$(tool_hold_floor_reads)" || return 0
  grep -q '^[yu]' <<<"$said"
}
tool_hold_previews_on() { [ -n "$(tool_hold_env_get WARDRYX_PREVIEW_RECIPIENT)" ]; }
tool_hold_strands() { # with previews off, the block this run keeps leaves held calls that nobody can grant
  [ "$TOOL_HOLD_ON" = 1 ] && grep -q '^# tool-hold: begin' "$STACK_DIR/policy.yaml" 2>/dev/null && tool_hold_floor_asks
}
tool_hold_preview_wanted() {
  if grep -q '^# tool-hold: begin' "$STACK_DIR/policy.yaml" 2>/dev/null; then tool_hold_floor_asks; return; fi
  [ "$(tool_hold_env_get TOOL_HOLD_PREVIEW)" = 1 ] && tool_hold_previews_on
}
tool_hold_preview_new() { # policy.yaml is about to be made for the first time
  if tool_hold_previews_on; then typed_set_env TOOL_HOLD_PREVIEW 1; fi
}
tool_hold_preview_keep() { # .env follows the block, so the hold turned off and on again asks for what it asked for
  local was
  was="$(tool_hold_env_get TOOL_HOLD_PREVIEW)"
  TOOL_HOLD_PREVIEW_DROPPED=0
  grep -q '^# tool-hold: begin' "$STACK_DIR/policy.yaml" 2>/dev/null || return 0
  TOOL_HOLD_PREVIEW_READ="$(tool_hold_floor_reads)" || TOOL_HOLD_PREVIEW_READ="unclear (policy.yaml could not be read)"
  if grep -q '^[yu]' <<<"$TOOL_HOLD_PREVIEW_READ"; then typed_set_env TOOL_HOLD_PREVIEW 1
  elif [ -n "$was" ] || grep -q '^no' <<<"$TOOL_HOLD_PREVIEW_READ"; then
    # 0 is an answer: a person who wrote false, or took the line out, is not asked on every run.
    [ "$was" != 1 ] || TOOL_HOLD_PREVIEW_DROPPED=1
    typed_set_env TOOL_HOLD_PREVIEW 0
  fi
}
tool_hold_preview_say() { # one line, when the floor and this box's previews do not go together
  local kept="" unclear before="tool hold: "
  [ "$TOOL_HOLD_ON" = 1 ] || return 0
  [ "$TOOL_HOLD_POLICY_CHANGED" != 0 ] || kept="The file is yours and was not changed: "
  unclear="$(sed -n 's/^unclear //p' <<<"$TOOL_HOLD_PREVIEW_READ")"
  [ -z "$unclear" ] || note "tool hold: what the block said of the argument preview is not plainly true or false, so it is taken as asked for and written as '  require_preview: true'. It said: ${unclear//$'\n'/ | }"
  if tool_hold_floor_asks; then
    tool_hold_previews_on || note "tool hold: policy.yaml asks for the argument preview and previews are off here, so no held call with arguments can be granted. ${kept}to go on without it, take out '  require_preview: true' under '- name: tool-hold', then docker compose restart wardryx."
  elif tool_hold_previews_on; then
    [ "$TOOL_HOLD_PREVIEW_DROPPED" = 0 ] || before="tool hold: the block asked for the argument preview before and no longer does. Now "
    [ "$TOOL_HOLD_PREVIEW_DROPPED" = 1 ] || [ -z "$(tool_hold_env_get TOOL_HOLD_PREVIEW)" ] || return 0
    note "${before}a held call can be granted without its arguments opened. ${kept}to require it, add '  require_preview: true' after '  target: \"*\"' under '- name: tool-hold' in $STACK_DIR/policy.yaml, then docker compose restart wardryx."
  else
    note "tool hold: argument previews are off here, so the floor does not ask for one (require_preview is left out)."
  fi
}
# grant-install-check is reached with the broker's own static key, so it names client-key: a
# grant that asked for an agent token here would deny the installer's own check. grant-drills is
# every tool, and the drills come with a static key through either door, so it names client-key too:
# a drill's name with no identity behind it, or in an agent's token, is denied.
tool_hold_block() {
  printf '%s\n' \
    '# tool-hold: begin (managed by install.sh; TOOL_HOLD, invariant 70)' \
    '- name: tool-hold' \
    '  target: "*"'
  if tool_hold_preview_wanted; then printf '%s\n' '  require_preview: true'; fi
  printf '%s\n' \
    '  when_no_grant: hold' \
    '- name: grant-drills' \
    '  target: agent://mockryx.local/*' \
    '  grant_tool: ["*"]' \
    '  require_identity_source: [client-key]' \
    '- name: grant-install-check' \
    '  target: agent://local.invalid/install-check' \
    '  grant_tool: [ask]' \
    '  require_identity_source: [client-key]' \
    '  deny_if_chain_unproven: true'
  if tool_hold_web_wanted; then
    printf '%s\n' \
      '- name: grant-operator-web' \
      "  target: agent://$(tool_hold_domain)/agents/operator" \
      '  grant_tool: [fetch_url, browse]' \
      "  require_identity_source: [$(tool_hold_sources)]" \
      '  deny_if_chain_unproven: true'
  fi
  printf '%s\n' '# tool-hold: end'
}
tool_hold_markers_ok() { # FILE: a begin with no end would take the operator's lines with it
  [ "$(grep -c '^# tool-hold: begin' "$1")" = "$(grep -c '^# tool-hold: end' "$1")" ]
}
tool_hold_render() { # SOURCE DEST ON: SOURCE with the block taken out, and put back when ON is 1
  local block
  awk '/^# tool-hold: begin/ { skip = 1; next } /^# tool-hold: end/ { skip = 0; next } !skip' "$1" >"$2" || return 1
  [ "$3" = 1 ] || return 0
  if [ -s "$2" ] && [ "$(tail -c 1 "$2" | od -An -c | tr -d ' ')" != '\n' ]; then printf '\n' >>"$2"; fi
  # Whole or not at all: half a block can load, and be a floor that holds nothing.
  block="$(tool_hold_block)" || return 1
  case "$block" in '# tool-hold: begin'*$'\n''# tool-hold: end') ;; *) return 1 ;; esac
  printf '%s\n' "$block" >>"$2"
}
# Whether the wardryx this run starts loads FILE: 0 it does, 1 it refuses, 2 docker could not ask it
# (125 and up are docker's own exits, not wardryx's). POLICY_WHY is what was said, all of it: a YAML
# fault names its line on the second one.
policy_ask() { # FILE
  local image
  image="$(compose_image wardryx)"
  policy_ask_image "$1" "${image:-$TOOL_HOLD_WARDRYX_IMAGE}"
}
policy_ask_image() { # FILE IMAGE
  local image="$2" rc=0
  POLICY_WHY="$(docker run --rm --network none --user 20001:10001 --group-add 20001 -v "$1:/etc/wardryx/policy.yaml:ro" "$image" check /etc /etc/wardryx/policy.yaml 2>&1 >/dev/null)" || rc=$?
  [ "$rc" != 0 ] || return 0
  [ "$rc" -lt 125 ] || return 2
  return 1
}
# CLAUDE.md invariant 95. policy.yaml is the operator's, wardryx reads it once, at start, and the doors
# fail closed without wardryx: a line it refuses, found after the swap, is every agent call refused. So the
# file is read by the image this run starts while the old container still answers. On a refusal the file goes
# back to what it was before this run's blocks: a block left changed would read as nothing to do on the next
# run, and wardryx would not be restarted for it.
policy_file_keep() { POLICY_BEFORE="$(cat "$STACK_DIR/policy.yaml" && printf x)" || die "could not read policy.yaml"; }
policy_file_restore() { # by its bytes, trailing newlines too; an unchanged file is not written
  local file="$STACK_DIR/policy.yaml"
  if [ -z "${POLICY_BEFORE:-}" ] || [ "$(cat "$file" && printf x)" = "$POLICY_BEFORE" ]; then return 0; fi
  printf '%s' "${POLICY_BEFORE%x}" >"$file" || die "could not put policy.yaml back as it was before this run"
}
policy_file_refused() {
  local file="$STACK_DIR/policy.yaml" why rc=0
  why="${POLICY_WHY//\/etc\/wardryx\/policy.yaml/"$file"}"
  printf '\n   The wardryx image of this run does not load %s. It said:\n\n' "$file"
  printf '     %s\n' "${why//$'\n'/$'\n     '}"
  policy_file_restore
  policy_ask "$file" || rc=$?
  printf '\n   No container was replaced, and policy.yaml is as it was before this run. Do not start the stack by hand\n'
  printf '   (docker compose up) until a run has gone through: compose.yaml may already name the new images.\n'
  if [ "$rc" = 0 ]; then
    die "policy.yaml loads without the blocks this run writes into it, and not with them: this wardryx image is too old for one of them. Remove WARDRYX_IMAGE from .env if it names an older image, or turn that block's feature off."
  fi
  printf '   Line numbers count the blocks the installer keeps in the file. Correct the file and run again; then\n'
  printf '   docker compose restart wardryx, which is what makes it read a line of your own.\n'
  die "wardryx refuses policy.yaml, and without wardryx every agent call is refused, so the run stops here."
}
policy_file_check() {
  local rc=0
  policy_ask "$STACK_DIR/policy.yaml" || rc=$?
  case "$rc" in
    0) note "policy.yaml: the wardryx image of this run loads it" ;;
    1) policy_file_refused ;;
    *)
      note "policy.yaml: wardryx could not be asked whether it loads the file, so this run goes on without knowing. docker said:"
      printf '     %s\n' "${POLICY_WHY//$'\n'/$'\n     '}"
      ;;
  esac
}
# An older wardryx refuses the hold's two keys at load.
tool_hold_reads() { # FILE
  chmod 0644 "$1" || return 1
  policy_ask "$1" && return 0
  TOOL_HOLD_WHY="${POLICY_WHY%%$'\n'*}"
  return 1
}
policy_rules_schemeless() { # stdin: a policy file. The names of its rules on agent://*
  # A rule's own keys only: hold_if_signal has a name of its own, further in.
  awk 'function out() { if (hit) print (name == "" ? "a rule with no name" : name); hit = 0; name = "" }
    /^[ \t]*#/ { next }
    { line = $0; sub(/\r$/, "", line); sub(/[ \t]+#.*$/, "", line); gsub(/["\047]/, "", line) }
    match(line, /^ *- +/) { if (at == "" || match(line, /[^ ]/) <= dash) { out(); dash = match(line, /[^ ]/); match(line, /^ *- +/); at = RLENGTH } }
    { match(line, /^[ -]*/); if (RLENGTH != at) next; line = substr(line, at + 1) }
    line ~ /^name[ \t]*:/ { name = line; sub(/^name[ \t]*:[ \t]*/, "", name) }
    line ~ /^target[ \t]*:[ \t]*agent:\/\/\*[ \t]*$/ { hit = 1 }
    END { out() }'
}
tool_hold_schemeless_say() { # one line: the file is the operator's, so a rule that lets an id past is named, not changed
  local names
  names="$(policy_rules_schemeless <"$STACK_DIR/policy.yaml" | paste -sd, - | sed 's/,/, /g')"
  [ -z "$names" ] || note "policy.yaml: $names target agent://*, which an agent id with no agent:// scheme passes by. \"*\" is every agent. The rules are yours and were not changed."
}
tool_hold_policy_apply() { # reads TOOL_HOLD_ON; sets TOOL_HOLD_POLICY_CHANGED
  local file="$STACK_DIR/policy.yaml" tmp="$STACK_DIR/policy.yaml.tool-hold.$$"
  TOOL_HOLD_POLICY_CHANGED=0
  [ -f "$file" ] || die "policy.yaml is missing, so the tool hold has nowhere to go. Nothing was changed."
  tool_hold_markers_ok "$file" || die "policy.yaml has a '# tool-hold:' marker with no partner, so the block cannot be told from your own lines. Correct the file and run again."
  # A block that already says the right thing stays where it is. Taken out and put back, it
  # would land below the error-budget block, and each run would restart wardryx for nothing.
  tool_hold_preview_keep
  if [ "$TOOL_HOLD_ON" = 1 ] && [ "$(sed -n '/^# tool-hold: begin/,/^# tool-hold: end/p' "$file")" = "$(tool_hold_block)" ]; then return 0; fi
  tool_hold_render "$file" "$tmp" "$TOOL_HOLD_ON" || die "could not read policy.yaml to manage the tool hold"
  if cmp -s "$file" "$tmp"; then
    rm -f "$tmp"
    return 0
  fi
  if [ "$TOOL_HOLD_ON" = 1 ] && ! tool_hold_reads "$tmp"; then
    rm -f "$tmp"
    # Refused without the hold as well: the fault is a line of the operator's, not the hold.
    tool_hold_render "$file" "$tmp" 0 || die "could not read policy.yaml to manage the tool hold"
    chmod 0644 "$tmp"
    local rc=0
    policy_ask "$tmp" || rc=$?
    rm -f "$tmp"
    [ "$rc" != 1 ] || policy_file_refused
    policy_file_restore
    die "the wardryx this box runs does not load the tool hold, so policy.yaml is as it was before this run. It said: ${TOOL_HOLD_WHY:-nothing}. Run a wardryx of 2.7.0 or later, or set TOOL_HOLD=0."
  fi
  { chmod 0644 "$tmp" && mv -f "$tmp" "$file"; } || die "could not write policy.yaml with the tool hold"
  TOOL_HOLD_POLICY_CHANGED=1
  if [ "$TOOL_HOLD_ON" = 1 ]; then
    note "tool hold: policy.yaml now holds, for a person, a tool call nothing grants"
  else
    note "tool hold: policy.yaml no longer carries the hold or its grants"
  fi
}
# A response on stdin: its body, with the chunks joined. wardryx sends a long list chunked,
# and a chunk can end inside a string.
tool_hold_body() {
  LC_ALL=C awk 'BEGIN { RS = "\001" } { s = s $0 } END {
    i = index(s, "\r\n\r\n"); head = tolower(substr(s, 1, i - 1)); b = substr(s, i + 4)
    if (head !~ /transfer-encoding: *chunked/) { printf "%s", b; exit }
    while (length(b) > 0) {
      j = index(b, "\r\n"); n = 0; hex = tolower(substr(b, 1, j - 1))
      for (k = 1; k <= length(hex); k++) n = n * 16 + index("0123456789abcdef", substr(hex, k, 1)) - 1
      if (n <= 0) break
      printf "%s", substr(b, j + 2, n); b = substr(b, j + 2 + n + 2)
    }
  }'
}
# JSON on stdin: each object of the top level on a line of its own, with the white space wardryx
# indents it with taken out. A string can hold anything, so this keeps track of strings rather
# than looking for "},{".
tool_hold_objects() {
  LC_ALL=C awk 'BEGIN { RS = "\001" } { s = s $0 } END {
    n = length(s)
    for (i = 1; i <= n; i++) {
      c = substr(s, i, 1)
      if (str) { cur = cur c; if (esc) esc = 0; else if (c == "\\") esc = 1; else if (c == "\"") str = 0; continue }
      if (c == "{") depth++
      if (depth == 0 || c == " " || c == "\n" || c == "\r" || c == "\t") continue
      cur = cur c
      if (c == "\"") str = 1
      if (c == "}") { depth--; if (depth == 0) { print cur; cur = "" } }
    }
  }'
}
tool_hold_request() { # METHOD PATH [BODY]: sets TOOL_HOLD_STATUS and TOOL_HOLD_BODY. The key rides on stdin, never on argv.
  local out hdrs
  hdrs="Authorization: Bearer $(tool_hold_env_get WARDRYX_ADMIN)"$'\r\n'
  [ -z "${3:-}" ] || hdrs+="Content-Type: application/json"$'\r\n'
  # wardryx answers at once, or in 3 s with a store that is gone, so 4 s is enough, and an owner waits for this.
  out="$(HTTP_WAIT="${HTTP_WAIT:-2}" http_request "$1" "http://wardryx:8090$2" "$hdrs" "${3:-}" 2>/dev/null || true)"
  TOOL_HOLD_STATUS="$(status_of "$out")"
  TOOL_HOLD_BODY="$(tool_hold_body <<<"$out" | tool_hold_objects)"
}
tool_hold_stored() { # prints what the store holds, one policy a line; fails when wardryx did not answer
  docker network inspect "$NET" >/dev/null 2>&1 || return 1
  tool_hold_request GET /v1/policies
  [ "$TOOL_HOLD_STATUS" = 200 ] || return 1
  [ -z "$TOOL_HOLD_BODY" ] || printf '%s\n' "$TOOL_HOLD_BODY"
}
tool_hold_field() { # NAME OBJECT: the first text of NAME in one object of the store
  local key="\"$1\":\"" rest
  rest="${2#*"$key"}"
  [ "$rest" != "$2" ] || return 0
  sed -E 's/^(([^"\\]|\\.)*)".*/\1/' <<<"$rest"
}
tool_hold_list() { # NAME OBJECT: the texts of the list NAME in one object, comma and no space
  sed -nE 's/.*"'"$1"'":\[([^]]*)\].*/\1/p' <<<"$2" | tr -d '"'
}
# Puts the box's own decisions to the policy this run would write. wardryx runs from the image
# this tree pins, on no network, as the uid that owns the stream, and can only read. Sets
# TOOL_HOLD_WHY when it could not ask, and writes DIR/report.json when it could.
tool_hold_ask() { # DIR
  local d="$1" volume="${NET%_core}_events"
  install -d "$d/candidate" || return 1
  tool_hold_render "$STACK_DIR/policy.yaml" "$d/candidate/policy.yaml" 1 || { TOOL_HOLD_WHY="policy.yaml could not be read"; return 1; }
  # What agent-allow wrote is in force too, and in no file. The store keeps two fields of its
  # own that a policy file refuses. A wardryx that is down leaves the file alone, which errs
  # toward listing more.
  tool_hold_stored 2>/dev/null \
    | sed -E 's/^\{"id":"([^"\\]|\\.)*",?/{/; s/,?"updated_at":"([^"\\]|\\.)*"\}$/}/' >"$d/candidate/stored.json" || true
  [ -s "$d/candidate/stored.json" ] || rm -f "$d/candidate/stored.json"
  chgrp -R 10001 "$d" 2>/dev/null || chmod -R o+rX "$d"
  chmod -R g+rX "$d"
  if ! docker volume inspect "$volume" >/dev/null 2>&1; then
    printf '{\n  "total": 0,\n  "unexamined": 0,\n  "would_hold": []\n}\n' >"$d/report.json"
    return 0
  fi
  # A replay that finds a row its own version no longer reproduces exits 1 and still prints the
  # report, so the report is what is read, and the count of what it could not ask decides.
  docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges --user 20001:10001 \
    -v "$volume:/var/lib/stack/events:ro" -v "$d/candidate:/candidate:ro" "$TOOL_HOLD_WARDRYX_IMAGE" replay \
    -events /var/lib/stack/events/wardryx.ndjson -archive /var/lib/stack/events/wardryx-policy-archive \
    -policy /candidate -format json >"$d/report.json" 2>"$d/report.err" || true
  if [ -z "$(tool_hold_count total "$d/report.json")" ] || [ -z "$(tool_hold_count unexamined "$d/report.json")" ]; then
    TOOL_HOLD_WHY="$(head -c 300 "$d/report.err" | tr -d '\r' | head -n 1)"
    return 1
  fi
}
tool_hold_count() { # NAME FILE: one figure of the report
  sed -nE 's/^  "'"$1"'": ([0-9]+),?$/\1/p' "$2"
}
tool_hold_rows() { # FILE: what the report would hold, one tab-separated line each: agent, tool, calls, last
  awk '
    function text(line) { sub(/^ *"[a-z_]+": "/, "", line); sub(/",?$/, "", line); return line }
    /^  "would_hold": \[$/ { on = 1; next }
    on && /^  \]/ { on = 0 }
    on && /^      "agent_id": / { agent = text($0) }
    on && /^      "tool": / { tool = text($0) }
    on && /^      "calls": / { calls = $2; sub(/,$/, "", calls) }
    on && /^      "last": / { printf "%s\t%s\t%s\t%s\n", agent, tool, calls, text($0) }
  ' "$1" | LC_ALL=C tr -c '[:print:]\t\n' '?'
}
tool_hold_table() { # FILE: at most forty rows, because an agent id is whatever a caller wrote
  local agent tool calls last shown=0 all
  all="$(tool_hold_rows "$1")"
  printf '   %-6s  %-20s  %-24s  %s\n' CALLS 'LAST SEEN' TOOL AGENT
  while IFS=$'\t' read -r agent tool calls last; do
    shown=$((shown + 1))
    [ "$shown" -le 40 ] || continue
    printf '   %-6s  %-20s  %-24s  %s\n' "$calls" "${last%%.*}" "$tool" "$agent"
  done <<<"$all"
  [ "$shown" -le 40 ] || printf '   ... and %s more\n' "$((shown - 40))"
}
# The commands to paste. An agent id and a tool name are whatever a caller wrote, so a command
# is printed only for text that means nothing to a shell, and the row is counted otherwise.
tool_hold_commands() { # FILE
  local agent tool calls last prev="" tools="" left=0 printed=0
  while IFS=$'\t' read -r agent tool calls last; do
    if ! [[ "$agent" =~ ^agent://[A-Za-z0-9._~-]+(:[0-9]+)?(/[A-Za-z0-9._~:/-]*)?$ ]] || ! [[ "$tool" =~ ^[A-Za-z0-9._:/-]+$ ]]; then
      left=$((left + 1))
      continue
    fi
    if [ "$agent" != "$prev" ]; then
      if [ -n "$prev" ] && [ "$printed" -lt 40 ]; then printf "     ./install.sh agent-allow '%s' '%s' --why 'what it is for'\n" "$prev" "$tools"; printed=$((printed + 1)); fi
      prev="$agent"
      tools="$tool"
    else
      tools="$tools,$tool"
    fi
  done < <(tool_hold_rows "$1" | sort)
  if [ -n "$prev" ] && [ "$printed" -lt 40 ]; then printf "     ./install.sh agent-allow '%s' '%s' --why 'what it is for'\n" "$prev" "$tools"; fi
  [ "$left" -eq 0 ] || printf '   %s row(s) have no command: no grant can name an id without agent://, and text a shell reads is not printed to paste.\n' "$left"
}
tool_hold_verify() { # DIR: fetches cosign there, and asks it about the image
  local STACK_DIR="$1"
  cosign_install
  image_verify "$TOOL_HOLD_WARDRYX_IMAGE"
}
tool_hold_upgrade_check() {
  local d rows total unexamined pulled=0 stop
  [ "$TOOL_HOLD_ON" = 1 ] || return 0
  [ -f "$STACK_DIR/policy.yaml" ] || return 0
  if grep -q '^# tool-hold: begin' "$STACK_DIR/policy.yaml"; then return 0; fi
  say "this box has a history: asking what the tool hold would stop, before anything changes"
  d="$(mktemp -d)" || die "could not make a temporary directory to ask in. Nothing was changed."
  TOOL_HOLD_WHY=""
  if ! docker image inspect "$TOOL_HOLD_WARDRYX_IMAGE" >/dev/null 2>&1; then
    # Invariant 44 holds here too: the signature is checked before the pull. cosign stays in
    # the scratch directory, so a run that stops leaves no file behind.
    if [ -x "$STACK_DIR/bin/cosign" ]; then mkdir -p "$d/bin" && cp -p "$STACK_DIR/bin/cosign" "$d/bin/cosign"; fi
    if ( tool_hold_verify "$d" ) \
       && docker pull -q "$TOOL_HOLD_WARDRYX_IMAGE" >/dev/null; then
      pulled=1
    else
      TOOL_HOLD_WHY="the image it runs in, $TOOL_HOLD_WARDRYX_IMAGE, could not be checked and pulled"
    fi
  fi
  if [ -z "$TOOL_HOLD_WHY" ] && tool_hold_ask "$d/ask"; then
    rows="$(tool_hold_rows "$d/ask/report.json")"
    total="$(tool_hold_count total "$d/ask/report.json")"
    unexamined="$(tool_hold_count unexamined "$d/ask/report.json")"
    if [ -z "$rows" ] && [ "$unexamined" = 0 ]; then
      note "tool hold: $total decision(s) on this box asked, and no call outside the seeds would wait for a person"
      rm -rf "$d"
      return 0
    fi
    if [ -n "$rows" ]; then
      printf '\n   With the tool hold on, these calls would wait for a person (%s of %s decisions could not be asked):\n\n' "$unexamined" "$total"
      tool_hold_table "$d/ask/report.json"
      stop="the tool hold would stop what the agents above do today."
    else
      printf '\n   %s of %s decisions on this box could not be asked, so no list here says what the tool hold would stop.\n' "$unexamined" "$total"
      stop="what the tool hold would stop on this box is not known."
    fi
  else
    printf '\n   wardryx could not be asked what the tool hold would stop: %s\n' "${TOOL_HOLD_WHY:-it answered nothing}"
    stop="what the tool hold would stop on this box is not known."
  fi
  if [ "$TOOL_HOLD_SAID" = 1 ]; then
    note "TOOL_HOLD=1 was said, so the hold goes on over that: an agent above waits for a person until something grants its tool"
    rm -rf "$d"
    return 0
  fi
  printf '\n   To give each agent what it needs, move the box first, with the hold off, then grant, then turn it on:\n\n'
  printf '     TOOL_HOLD=0 ./install.sh\n'
  if [ -n "${rows:-}" ]; then
    tool_hold_commands "$d/ask/report.json"
  else
    printf "     ./install.sh agent-allow '<agent>' '<tool[,tool]>' --why 'what it is for'\n"
  fi
  printf '     TOOL_HOLD=1 ./install.sh\n\n'
  printf '   A wardryx older than 2.6.0 cannot store a grant, which is why the box moves first. An agent that\n'
  printf '   calls with a static key adds --static-key. ./install.sh agent-list asks again at any time.\n'
  printf '   Or leave the hold off: TOOL_HOLD=0 ./install.sh, and nothing more.\n'
  rm -rf "$d"
  if [ "$pulled" = 1 ]; then docker image rm "$TOOL_HOLD_WARDRYX_IMAGE" >/dev/null 2>&1 || true; fi
  die "$stop Nothing was changed."
}
# What wardryx said at its last start: from 2.6.1 it says the floors it loaded in one line of its own
# log, `wardryx: policy set loaded ... no_grant_floors=[tool-hold] ...`, and no longer on the bus (SPEC
# 6.2 lists no such type for it). The bus is not read: a line 2.6.0 left there would name an older
# start. The container is compose's own name for the service. Prints on, off, or nothing for a
# wardryx that said no such line.
tool_hold_loaded() {
  local line
  line="$(docker logs "${NET%_core}-wardryx-1" 2>&1 | grep -F 'wardryx: policy set loaded ' | tail -n 1 || true)"
  [ -n "$line" ] || return 0
  if grep -qE 'no_grant_floors=\[[^]]*tool-hold' <<<"$line"; then printf on; else printf off; fi
}
tool_hold_status() { # one line; it only reads
  local file="$STACK_DIR/policy.yaml" state loaded infile=0 instore="not read" stored
  [ -f "$file" ] || { printf '   tool hold: no policy.yaml here, so it says nothing\n'; return 0; }
  state=off
  if grep -qE '^ *when_no_grant: *"?hold' "$file"; then state=on; fi
  infile="$(grep -cE '^ *grant_tool:' "$file" || true)"
  if stored="$(tool_hold_stored)"; then instore="$(grep -c '"grant_tool":' <<<"$stored" || true)"; fi
  loaded="$(tool_hold_loaded)"
  if [ -n "$loaded" ] && [ "$loaded" != "$state" ]; then
    printf '   tool hold: %s in policy.yaml and %s in the wardryx running, which reads the file at start; %s in policy.yaml, %s through agent-allow\n' "$state" "$loaded" "$infile" "$instore"
  else
    printf '   tool hold: %s, grants: %s in policy.yaml, %s through agent-allow\n' "$state" "$infile" "$instore"
  fi
}
tool_hold_file_grants() { # policy.yaml's grants, one tab-separated line each: agent, tools, name
  awk '
    function clean(v) { gsub(/^[ "\047\[]+|[ "\047\]]+$/, "", v); gsub(/[ "\047]/, "", v); return v }
    function flush() { if (tools != "") printf "%s\t%s\t%s\n", target, tools, name; name = target = tools = ""; open = 0 }
    /^- / { flush() }
    /^(- |  )name:/ { v = $0; sub(/^[- ]+name: */, "", v); name = v; open = 0 }
    /^(- |  )target:/ { v = $0; sub(/^[- ]+target: */, "", v); target = clean(v); open = 0 }
    /^(- |  )grant_tool:/ { v = $0; sub(/^[- ]+grant_tool: */, "", v); tools = clean(v); open = (tools == ""); next }
    open && /^ +- / { v = $0; sub(/^ +- */, "", v); tools = tools (tools == "" ? "" : ",") clean(v); next }
    /^[^ ]|^  [a-z]/ { open = 0 }
    END { flush() }
  ' "$1"
}
tool_hold_id() { # AGENT: the id of its policy in the store, which no two agents share
  local slug
  slug="$(printf '%s' "${1#agent://}" | tr -c 'A-Za-z0-9._-' '-')"
  printf 'grant-%s-%s' "$slug" "$(printf '%s' "$1" | sha256sum | cut -c1-8)"
}
tool_hold_json() { # A,B: the same as a JSON list
  local out="" one
  while IFS= read -r one; do
    [ -n "$one" ] || continue
    out="$out${out:+,}\"$one\""
  done <<<"$(tr -d ' ' <<<"$1" | tr ',' '\n')"
  printf '[%s]' "$out"
}
tool_hold_put() { # AGENT TOOLS SOURCES WHY: writes the one policy of AGENT; SOURCES empty requires none
  local body
  body="{\"name\":\"grant $1 $(date -u +%Y-%m-%d): $4\",\"target\":\"$1\",\"grant_tool\":$(tool_hold_json "$2")"
  [ -z "$3" ] || body="$body,\"require_identity_source\":$(tool_hold_json "$3")"
  tool_hold_request PUT "/v1/policies/$(tool_hold_id "$1")" "$body,\"deny_if_chain_unproven\":true}"
  [ "$TOOL_HOLD_STATUS" = 200 ] && return 0
  if grep -q 'grant_tool' <<<"$TOOL_HOLD_BODY"; then
    die "wardryx on this box refused the grant, and it is older than 2.6.0 or the target names no trust domain. It said: $(head -c 300 <<<"$TOOL_HOLD_BODY"). To move the box first: TOOL_HOLD=0 ./install.sh. Nothing was changed."
  fi
  die "wardryx did not take the grant: HTTP $TOOL_HOLD_STATUS $(head -c 300 <<<"$TOOL_HOLD_BODY"). Nothing was changed."
}
tool_hold_allow() { # AGENT TOOLS WHY STATIC
  local agent="$1" tools="$2" why="$3" static="$4" sources kept=""
  tool_hold_request GET "/v1/policies/$(tool_hold_id "$agent")"
  case "$TOOL_HOLD_STATUS" in
    200)
      kept="$(tool_hold_list grant_tool "$TOOL_HOLD_BODY")"
      # A grant that took a static key keeps taking one: this command adds tools, and takes nothing away.
      if [[ ",$(tool_hold_list require_identity_source "$TOOL_HOLD_BODY")," == *,client-key,* ]]; then static=static; fi
      ;;
    404) ;;
    *) die "wardryx did not answer about this agent: HTTP $TOOL_HOLD_STATUS. Nothing was changed." ;;
  esac
  sources="$(tool_hold_sources "$static")"
  if [ "$(tool_hold_env_get TOKENFUSE_AGENT_TOKENS)" = off ]; then
    sources=""
    note "agent tokens are off on this box, so this grant requires no source and the id is the caller's word"
  fi
  if [ "$tools" = all ] || [ "$kept" = '*' ]; then
    tools='*'
  elif [ -n "$kept" ]; then
    tools="$(tr ',' '\n' <<<"$kept,$tools" | sed '/^$/d' | sort -u | tr '\n' ',' | sed 's/,$//')"
  fi
  tool_hold_put "$agent" "$tools" "$sources" "$why"
  if [ "$tools" = '*' ]; then
    printf '\n   WARNING: %s may now call every tool the broker reaches, with no person in the way.\n' "$agent"
    printf '   A tool with root on this box gives the agent root. Name the tools it needs instead when you can.\n\n'
  fi
  note "granted $tools to $agent, in force now with no restart, and on the record as policy_updated"
  grep -qE '^ *when_no_grant: *"?hold' "$STACK_DIR/policy.yaml" 2>/dev/null \
    || note "the tool hold is off on this box, so this grant lifts nothing yet"
  if [ -n "$sources" ] && [ -z "$static" ]; then
    note "this grant asks for an agent token: an agent that calls with a static key is refused until you repeat this with --static-key"
  fi
}
tool_hold_deny() { # AGENT TOOLS WHY
  local agent="$1" tools="$2" why="$3" id kept left one sources
  id="$(tool_hold_id "$agent")"
  tool_hold_request GET "/v1/policies/$id"
  case "$TOOL_HOLD_STATUS" in
    200) ;;
    404) die "agent-allow wrote no grant for $agent. A grant in policy.yaml is edited there. Nothing was changed." ;;
    *) die "wardryx did not answer about this agent: HTTP $TOOL_HOLD_STATUS. Nothing was changed." ;;
  esac
  kept="$(tool_hold_list grant_tool "$TOOL_HOLD_BODY")"
  sources="$(tool_hold_list require_identity_source "$TOOL_HOLD_BODY")"
  left="$kept"
  if [ "$tools" = all ]; then
    left=""
  else
    [ "$kept" != '*' ] || die "$agent holds every tool, so one cannot be taken out: agent-deny '$agent' all, then agent-allow what it needs. Nothing was changed."
    for one in ${tools//,/ }; do
      [[ ",$left," == *",$one,"* ]] || die "$agent has no grant of $one through agent-allow. Nothing was changed."
      left="$(tr ',' '\n' <<<"$left" | grep -vxF "$one" | tr '\n' ',' | sed 's/,$//' || true)"
    done
  fi
  if [ -z "$left" ]; then
    tool_hold_request DELETE "/v1/policies/$id"
    [ "$TOOL_HOLD_STATUS" = 204 ] || die "wardryx did not take the grant away: HTTP $TOOL_HOLD_STATUS $(head -c 300 <<<"$TOOL_HOLD_BODY")"
  else
    tool_hold_put "$agent" "$left" "$sources" "$why"
  fi
  note "taken from $agent: $tools. Its next call waits for a person, in force now with no restart, and on the record as policy_updated"
}
tool_hold_print_grants() {
  local stored line tools name
  printf '\n   %-44s  %-26s  %s\n' AGENT TOOLS WHERE
  if [ -f "$STACK_DIR/policy.yaml" ]; then
    while IFS=$'\t' read -r line tools name; do
      [ -n "$line" ] || continue
      printf '   %-44s  %-26s  policy.yaml: %s\n' "$line" "$tools" "$name"
    done <<<"$(tool_hold_file_grants "$STACK_DIR/policy.yaml")"
  fi
  if stored="$(tool_hold_stored)"; then
    while IFS= read -r line; do
      grep -q '"grant_tool":' <<<"$line" || continue
      printf '   %-44s  %-26s  agent-allow: %s\n' "$(tool_hold_field target "$line")" "$(tool_hold_list grant_tool "$line")" "$(tool_hold_field name "$line")"
    done <<<"$stored"
  else
    printf '   wardryx did not answer, so what agent-allow wrote is not listed here\n'
  fi
}
tool_hold_preview() { # with the hold off: what it would stop, when the image is on the box
  local d
  docker image inspect "$TOOL_HOLD_WARDRYX_IMAGE" >/dev/null 2>&1 || return 0
  d="$(mktemp -d)" || return 0
  if tool_hold_ask "$d/ask"; then
    if [ -n "$(tool_hold_rows "$d/ask/report.json")" ]; then
      printf '\n   With the hold on, these calls would wait for a person:\n\n'
      tool_hold_table "$d/ask/report.json"
    else
      printf '\n   With the hold on, no call on this box would wait for a person (%s of %s decisions could not be asked).\n' \
        "$(tool_hold_count unexamined "$d/ask/report.json")" "$(tool_hold_count total "$d/ask/report.json")"
    fi
  else
    printf '\n   wardryx could not be asked what the hold would stop: %s\n' "${TOOL_HOLD_WHY:-it answered nothing}"
  fi
  rm -rf "$d"
}
# The three commands an owner has. They read .env, talk to wardryx and write nothing on the box:
# what they change is in the store, under wardryx's own record.
tool_hold_main() {
  local cmd="$1" agent="${2:-}" tools="${3:-}" why="" static=""
  shift
  [ -f "$STACK_DIR/.env" ] || die "nothing is installed in $STACK_DIR (there is no .env there). Set STACK_DIR if it lives elsewhere. Nothing was changed."
  [ -r "$STACK_DIR/.env" ] || die "$STACK_DIR/.env is not readable by this user: it holds the box's keys, mode 0600. Run this as root. Nothing was changed."
  EXPLAINED=1
  if [ "$cmd" = agent-list ]; then
    tool_hold_status
    tool_hold_print_grants
    grep -qE '^ *when_no_grant: *"?hold' "$STACK_DIR/policy.yaml" 2>/dev/null || tool_hold_preview
    exit 0
  fi
  [ "$#" -ge 2 ] || die "usage: ./install.sh $cmd <agent> <tool[,tool]|all> --why 'what it is for'"
  shift 2
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --why) [ "$#" -ge 2 ] || die "--why needs the reason after it. Nothing was changed."; why="$2"; shift 2 ;;
      --static-key) static=static; shift ;;
      *) die "$cmd does not read $1. Nothing was changed." ;;
    esac
  done
  [[ "$agent" =~ ^agent://[A-Za-z0-9._~-]+(:[0-9]+)?(/[A-Za-z0-9._~:/*-]*)?$ ]] \
    || die "$cmd takes an agent as agent://<domain>/<path>, and a * only after the domain: a grant must name the trust domain it is for. Nothing was changed."
  [[ "$tools" =~ ^[A-Za-z0-9._:/-]+(,[A-Za-z0-9._:/-]+)*$ ]] \
    || die "$cmd takes tools as one name, a,b or all. Nothing was changed."
  rollback_reason_ok "$why" \
    || die "$cmd needs --why: a written reason, one line of at most 300 characters with no quote or backslash, which goes in the policy's name. Nothing was changed."
  docker network inspect "$NET" >/dev/null 2>&1 || die "network $NET is missing, so there is no stack here to ask. Nothing was changed."
  if [ "$cmd" = agent-allow ]; then tool_hold_allow "$agent" "$tools" "$why" "$static"; else tool_hold_deny "$agent" "$tools" "$why"; fi
  exit 0
}
tool_hold_reach_note() {
  [ "$TOOL_HOLD_ON" = 1 ] || { printf '\n\n  The tool hold is OFF (TOOL_HOLD=0): an agent'"'"'s tool call passes unless a rule stops it.'; return 0; }
  printf '\n\n  The tool hold is ON: an agent'"'"'s tool call that nothing grants waits for a person, and model\n'
  printf '  calls pass. Give an agent a tool: ./install.sh agent-allow <agent> <tool[,tool]|all> --why '"'"'text'"'"'.'
}
# tool-hold: end

# keys: begin
# The keys keyryx custody holds are listed, rotated and revoked with one command (CLAUDE.md invariant 99).
# @decided 2026-12-29 (paraphrased): a key change is one command that also moves this box's own pins, asks
# every verifier, and leaves a line in a journal and an event the witness has covered.
#
# A key change can stop half way, so nothing here goes by memory alone. The journal says what was meant; what
# was done is read from the thing itself every time: custody's own list for the keys, .env for the pins, the
# container for the pin it runs with, the custody's stream and the witness's signed head for the event. `resume`
# is therefore the same steps again, and a step already done is seen to be done.
#
#   intent   written before custody is asked, so a change that was asked for is never unknown to the box
#   asked    custody said yes
#   good     every step holds
#   unannounced  every step holds but one: custody changed the key and has no announcement of it to give
#   refused  custody said no and its list is as it was, so there is nothing to finish
#
# One operation runs at a time, an install included: both write .env. A revocation is never held up by an
# unfinished rotation, because the key it takes away may be in somebody's hands.
#
# Nothing here reads a private key: custody makes each one and never gives it out. What this block handles are
# names, kids and times. What came in on the command line is never repeated in a message, because a key pasted
# by mistake would be repeated with it.
KEYS_JOURNAL="$STACK_DIR/.keys-history"
KEYS_KID='(mldsa65:)?[A-Za-z0-9_-]{43}'
KEYS_NAMES='wardryx-approval|trailryx-root|keyryx\.delegation-root'
KEYS_TIME='[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z'
KEYS_INTENT="^($KEYS_TIME) intent id=([1-9][0-9]{0,8}) op=(rotate|revoke) key=($KEYS_NAMES|vouchryx) kid=($KEYS_KID|-) before=($KEYS_KID(,$KEYS_KID)?|-) set=($KEYS_KID(,$KEYS_KID)*|-) why=\"([^\"]*)\"\$"
KEYS_AFTER="^$KEYS_TIME (asked|good|unannounced|refused) id=([1-9][0-9]{0,8})( now=($KEYS_KID(,$KEYS_KID)?|-))?\$"
KEYS_DOORS="tokenfuse-gateway tokenfuse-gateway-openai tokenfuse-mcp-broker"

# ---- one at a time ----
# The lock ends with the process, however that ends. It is on a file of root's own with mode 0600: anybody on the
# box can open the stack's directory, and so could hold a lock on it. The file is never removed, because a run
# that waits holds it open. The wait is for the last child of a run that was killed, which ends some seconds later.
KEYS_LOCK_HELD=0
keys_lock() { # false, with KEYS_LOCK_WHY, when another run holds it or the file cannot be trusted
  local file="$STACK_DIR/.keys-lock"
  KEYS_LOCK_WHY="$file cannot be opened and locked, so two runs could write .env at once."
  [ "$KEYS_LOCK_HELD" = 0 ] || return 0
  # No directory yet: there is no .env to protect, and the install that makes the directory asks again.
  [ -d "$STACK_DIR" ] || return 0
  if ! command -v flock >/dev/null 2>&1; then
    KEYS_LOCK_WHY="there is no flock on this machine (package util-linux), so two runs could write .env at once."
    return 1
  fi
  # noclobber opens with O_EXCL, which makes a new file and never goes through a link.
  [ -e "$file" ] || [ -L "$file" ] || (umask 077; set -C; : >"$file") 2>/dev/null || true
  if [ -L "$file" ] || [ ! -f "$file" ]; then
    KEYS_LOCK_WHY="$file could not be made, or is a link or no plain file, so two runs could write .env at once. Is the disk full? If something is there that is no plain file, remove it."
    return 1
  fi
  [ -O "$file" ] || chown 0:0 "$file" || return 1
  chmod 0600 "$file" || return 1
  exec 8<>"$file" || return 1
  KEYS_LOCK_WHY="another install.sh is changing this box. Wait for it to end and run this again."
  flock -w 20 8 || return 1
  KEYS_LOCK_HELD=1
}
keys_lock_install() { # every Debian and Ubuntu has flock; a machine without it has no `keys` command to run beside
  command -v flock >/dev/null 2>&1 || return 0
  keys_lock || die "$KEYS_LOCK_WHY Nothing was changed."
}

# A run cut off by a power cut leaves the copy it was writing. Called with the lock held, so no copy is in use.
keys_sweep() { rm -f "$STACK_DIR"/.env.keys.?????? "$STACK_DIR"/.keys-history.keys.?????? "$STACK_DIR"/.keys-room.keys.?????? "$STACK_DIR"/.keys-room; }

# ---- the journal ----
# Replaced whole, never appended to: on a full disk an append leaves half a line, and a half line would then
# stand between the box and its own `resume`.
keys_replace() { # FILE: puts stdin in FILE's place in one step, with FILE's owner and mode, or changes nothing
  local tmp
  tmp="$(mktemp "$1.keys.XXXXXX")" || return 1
  if { [ ! -e "$1" ] || cp -p "$1" "$tmp"; } && cat >"$tmp" && sync && mv -f "$tmp" "$1"; then
    # The rename itself is on disk only with the directory: a power cut before that brings the old file back.
    sync
    return 0
  fi
  rm -f "$tmp"
  return 1
}
keys_journal_add() { # LINE
  local before=""
  if [ -e "$KEYS_JOURNAL" ]; then before="$(cat "$KEYS_JOURNAL")" || return 1; fi
  printf '%s%s %s\n' "${before:+$before$'\n'}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" | keys_replace "$KEYS_JOURNAL" || return 1
  chmod 0640 "$KEYS_JOURNAL"
}
# Sets KEYS_OPEN (the ids with no end, oldest first), KEYS_LAST, and one entry of each KEYS_I_ array per id. False,
# with KEYS_JOURNAL_BAD, for a journal it cannot read whole.
keys_journal_scan() {
  # Byte by byte: a reason in any alphabet reads back the same whatever the locale of the run that reads it.
  local n=0 line id LC_ALL=C
  KEYS_OPEN=() KEYS_LAST=0 KEYS_JOURNAL_BAD=""
  KEYS_I_WHEN=() KEYS_I_OP=() KEYS_I_KEY=() KEYS_I_KID=() KEYS_I_BEFORE=() KEYS_I_SET=() KEYS_I_ASKED=() KEYS_I_END=()
  [ -e "$KEYS_JOURNAL" ] || return 0
  if [ ! -f "$KEYS_JOURNAL" ] || [ ! -r "$KEYS_JOURNAL" ]; then
    KEYS_JOURNAL_BAD="$KEYS_JOURNAL is not a file this user can read, so an unfinished key change would not be seen."
    return 1
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    if [[ "$line" =~ $KEYS_INTENT ]] && [ "${BASH_REMATCH[2]}" -gt "$KEYS_LAST" ]; then
      id="${BASH_REMATCH[2]}"
      KEYS_LAST="$id"
      KEYS_OPEN+=("$id")
      KEYS_I_WHEN[id]="${BASH_REMATCH[1]}" KEYS_I_OP[id]="${BASH_REMATCH[3]}" KEYS_I_KEY[id]="${BASH_REMATCH[4]}"
      KEYS_I_KID[id]="${BASH_REMATCH[5]}" KEYS_I_BEFORE[id]="${BASH_REMATCH[7]}" KEYS_I_SET[id]="${BASH_REMATCH[11]}" KEYS_I_ASKED[id]=0 KEYS_I_END[id]=""
    elif [[ "$line" =~ $KEYS_AFTER ]] && [ -n "${KEYS_I_OP[${BASH_REMATCH[2]}]:-}" ]; then
      id="${BASH_REMATCH[2]}"
      if [ "${BASH_REMATCH[1]}" = asked ]; then KEYS_I_ASKED[id]=1; else KEYS_I_END[id]="${BASH_REMATCH[1]}"; keys_close "$id"; fi
    else
      # Named and never skipped: the line can be the one that says a change is unfinished.
      KEYS_JOURNAL_BAD="line $n of $KEYS_JOURNAL cannot be read, so an unfinished key change could be missed. Correct or remove that line by hand."
      return 1
    fi
  done <"$KEYS_JOURNAL"
}
keys_journal_read() { keys_journal_scan || die "$KEYS_JOURNAL_BAD Nothing was changed.$KEYS_BY_HAND"; }
keys_unfinished() { # for an install and for status: a line for each change that is open, and no verdict
  local id
  if ! keys_journal_scan; then printf '   key changes: %s\n' "$KEYS_JOURNAL_BAD"; return 0; fi
  for id in ${KEYS_OPEN[@]+"${KEYS_OPEN[@]}"}; do
    printf '   key changes: NOT FINISHED: %s, started %s. A plane can be left with a key nobody accepts. Finish it: ./install.sh keys resume\n' "$(keys_said "$id")" "${KEYS_I_WHEN[id]}"
  done
}
keys_close() { # ID: takes it out of KEYS_OPEN
  local id
  local -a still=()
  for id in ${KEYS_OPEN[@]+"${KEYS_OPEN[@]}"}; do [ "$id" = "$1" ] || still+=("$id"); done
  KEYS_OPEN=(${still[@]+"${still[@]}"})
}
keys_said() { # ID: the change in words
  if [ "${KEYS_I_OP[$1]}" = rotate ]; then printf 'the rotation of %s' "${KEYS_I_KEY[$1]}"; else printf 'the revocation of %s (%s)' "${KEYS_I_KID[$1]}" "${KEYS_I_KEY[$1]}"; fi
}
keys_stop() { # WHY: the change stays open
  die "$1
   The change is not finished and stays open in $KEYS_JOURNAL. When that is put right:
     ./install.sh keys resume"
}

# ---- what custody holds ----
keys_fetch() { docker run --rm --network "$NET" "$BUSYBOX_IMAGE" wget -q -T5 -O - "$1" 2>/dev/null; }
# Sets KEYS_TABLE, a line per key: name|kid|state|created|activate_at|retired|revoked, a zero for a time custody
# does not give. False when custody did not answer, or answered something this cannot read whole.
keys_table() {
  local body line re="^[A-Za-z0-9._-]+[|]${KEYS_KID}[|](active|next|pending|retired|revoked|expired)[|][0-9]+[|][0-9]+[|][0-9]+[|][0-9]+\$"
  KEYS_TABLE=""
  body="$(keys_fetch http://keyryx:4340/v1/keys)" || return 1
  case "$body" in *'"keys"'*) ;; *) return 1 ;; esac
  # The only braces in the answer are each key's own, so each key is one piece.
  KEYS_TABLE="$(printf '%s\n' "$body" | sed 's/[{}]/\n/g' | awk '
    function field(k,   v) {
      if (!match($0, "\"" k "\" *: *(\"[^\"]*\"|[0-9]+)")) return ""
      v = substr($0, RSTART, RLENGTH); sub(/^"[a-z_]+" *: */, "", v); gsub(/"/, "", v); return v
    }
    /"kid"/ { print field("name") "|" field("kid") "|" field("state") "|" field("created") + 0 "|" field("activate_at") + 0 "|" field("retired") + 0 "|" field("revoked") + 0 }')"
  [ -n "$KEYS_TABLE" ] || return 1
  while IFS= read -r line; do [[ "$line" =~ $re ]] || { KEYS_TABLE=""; return 1; }; done <<<"$KEYS_TABLE"
}
keys_halves() { # KEY: the names custody lists it under. The delegation root is two keys, and a statement needs both.
  if [ "$1" = keyryx.delegation-root ]; then echo "keyryx.delegation-root.es384 keyryx.delegation-root.ml-dsa-65"; else echo "$1"; fi
}
keys_in() { awk -F'|' -v n="$1" -v s="$2" -v c="$3" '$1 == n && $3 == s { print $c }' <<<"$KEYS_TABLE"; } # NAME STATE COLUMN
keys_of() { awk -F'|' -v k="$1" -v c="$2" '$2 == k { print $c }' <<<"$KEYS_TABLE"; }                       # KID COLUMN
# Sets KEYS_NOW, the kid that signs in each half of KEY, comma-joined, and KEYS_PENDING, how many halves have a
# next key waiting. It asks for the key in state active. The first key of the set is the oldest: a retired key
# stays published so that what it signed can still be checked, and a pin of it is a pin of the wrong key.
keys_state() { # KEY
  local half kid
  KEYS_NOW="" KEYS_PENDING=0
  for half in $(keys_halves "$1"); do
    kid="$(keys_in "$half" active 2)"
    [[ "$kid" =~ ^$KEYS_KID$ ]] || return 1
    KEYS_NOW="${KEYS_NOW:+$KEYS_NOW,}$kid"
    [ -z "$(keys_in "$half" next 2)" ] || KEYS_PENDING=$((KEYS_PENDING + 1))
  done
}
# The kids custody serves for KEY, sorted: every key it has not revoked. A retired key stays in that set until it is
# revoked and nothing leaves with age, so the set changes only when a key is rotated or revoked.
keys_served() { # KEY
  local half
  for half in $(keys_halves "$1"); do
    awk -F'|' -v n="$half" '$1 == n && ($3 == "active" || $3 == "next" || $3 == "retired") { print $2 }' <<<"$KEYS_TABLE"
  done | LC_ALL=C sort | paste -sd, -
}
# The witness is pinned to that set, so a key somebody put in custody would be pinned with the rest at the next change.
# So the set is one this box approved, plus and minus what its own changes explain: a rotation adds one key to each
# half, a revocation takes its key and, when that one signed, adds one to its half. The key that is added is the one
# that signs, or the next one while a rotation is open. A set that is anything else is named and not pinned.
keys_adds() { # ID HALF STATE: true when that change can have put a key in that state there
  [ "${KEYS_I_KEY[$1]}" = keyryx.delegation-root ] || return 1
  if [ "${KEYS_I_OP[$1]}" = rotate ]; then [ "$3" != retired ]; return; fi
  if [ "$3" != active ] || [ "$(keys_of "${KEYS_I_KID[$1]}" 1)" != "$2" ]; then return 1; fi
  case ",${KEYS_I_BEFORE[$1]}," in *",${KEYS_I_KID[$1]},"*) ;; *) return 1 ;; esac
}
keys_revokes() { # ID KID
  [ "${KEYS_I_OP[$1]}" = revoke ] && [ "${KEYS_I_KID[$1]}" = "$2" ]
}
keys_unexplained() { # SET ID...: sets KEYS_STRANGE, served and in no way explained, and KEYS_MISSING, gone in the same way
  local base="$1" served half state kid id told # less KEYS_LEAVING, the kids that wait to be taken away
  shift
  served="$(keys_served keyryx.delegation-root)"
  KEYS_STRANGE="" KEYS_MISSING=""
  for half in $(keys_halves keyryx.delegation-root); do
    # One key a half and no more, and the one that signs first.
    told=0
    for state in active next retired; do
      for kid in $(keys_in "$half" "$state" 2); do
        case ",$base," in *",$kid,"*) continue ;; esac
        case " $KEYS_LEAVING " in *" $kid "*) continue ;; esac
        for id in "$@"; do
          if [ "$told" = 0 ] && keys_adds "$id" "$half" "$state"; then told=1; continue 2; fi
        done
        KEYS_STRANGE="${KEYS_STRANGE:+$KEYS_STRANGE }$kid"
      done
    done
  done
  for kid in ${base//,/ }; do
    case ",$served," in *",$kid,"*) continue ;; esac
    for id in "$@"; do
      if keys_revokes "$id" "$kid"; then continue 2; fi
    done
    KEYS_MISSING="${KEYS_MISSING:+$KEYS_MISSING }$kid"
  done
  [ -z "$KEYS_STRANGE$KEYS_MISSING" ]
}
# A key whose revocation is open is in no approved set and in no pin, however many changes are open: that it is to go
# explains why it is gone, and never why it is still served.
keys_leaving() { # [KID]: sets KEYS_LEAVING, the kids custody still serves for the root that wait to be taken away
  local id kid served
  local -a go=("$@")
  served="$(keys_served keyryx.delegation-root)"
  KEYS_LEAVING=""
  for id in ${KEYS_OPEN[@]+"${KEYS_OPEN[@]}"}; do
    if [ "${KEYS_I_OP[id]}" = revoke ]; then go+=("${KEYS_I_KID[id]}"); fi
  done
  for kid in ${go[@]+"${go[@]}"}; do
    case " $KEYS_LEAVING " in *" $kid "*) continue ;; esac
    case ",$served," in *",$kid,"*) KEYS_LEAVING="${KEYS_LEAVING:+$KEYS_LEAVING }$kid" ;; esac
  done
}
keys_difference() { printf '%s%s' "${KEYS_STRANGE:+ Served and not approved: $KEYS_STRANGE.}" "${KEYS_MISSING:+ Approved and no longer served: $KEYS_MISSING.}"; }
# Before custody is asked: sets KEYS_SET, the set this change starts from, for the journal.
keys_approve() { # OP KEY KID
  local pin kid open id=$((KEYS_LAST + 1))
  local -a changes=(${KEYS_OPEN[@]+"${KEYS_OPEN[@]}"})
  KEYS_SET=-
  [ "$2" = keyryx.delegation-root ] || return 0
  keys_leaving
  [ -z "$KEYS_LEAVING" ] || note "not in the approved set, because its revocation is not finished: $KEYS_LEAVING"
  if [ "$1" = revoke ]; then keys_leaving "$3"; fi
  pin="$(tool_hold_env_get KEYRYX_WITNESS_DELEGATION_ROOT_PIN)"
  # With no pin, an open change of the root still has the set it was approved with, so this one is not the first.
  for open in ${changes[@]+"${changes[@]}"}; do
    if [ -n "$pin" ] || [ "${KEYS_I_SET[open]}" = - ]; then continue; fi
    pin="${KEYS_I_SET[open]}"
    keys_since "$open"
    changes=("${KEYS_SINCE[@]}")
  done
  if [ -n "$pin" ]; then
    [[ "$pin" =~ ^$KEYS_KID(,$KEYS_KID)*$ ]] || die "KEYRYX_WITNESS_DELEGATION_ROOT_PIN in $STACK_DIR/.env is not a list of kids. Nothing was changed.$KEYS_BY_HAND"
    # The revocation that is about to start explains its own key, and what custody put in its place when it was
    # taken away by hand already.
    KEYS_I_OP[id]="$1" KEYS_I_KEY[id]="$2" KEYS_I_KID[id]="$3" KEYS_I_BEFORE[id]=-
    if [ "$1" = revoke ]; then
      [ "$(keys_of "$3" 3)" != revoked ] || KEYS_I_BEFORE[id]="$3"
      changes+=("$id")
    fi
    keys_unexplained "$pin" ${changes[@]+"${changes[@]}"} || die "custody does not serve the set of the delegation root this box approved.$(keys_difference)
   A key nobody here made can be one that somebody planted, and it would be pinned with the rest. To take one away:
     ./install.sh keys revoke <kid> --why '...'
   If you made this change yourself, with keyryx's own command, take the line KEYRYX_WITNESS_DELEGATION_ROOT_PIN out
   of $STACK_DIR/.env: the next change shows the whole set and pins it as the first one. Nothing was changed.$KEYS_BY_HAND"
  else
    note "the witness has no pin of the delegation root yet. This change pins it for the first time, on trust: every key"
    note "custody serves for it now is taken as yours. If one of these is not, revoke it with ./install.sh keys revoke:"
  fi
  KEYS_SET=""
  for kid in $(keys_served "$2" | tr ',' ' '); do
    case " $KEYS_LEAVING " in *" $kid "*) continue ;; esac
    KEYS_SET="${KEYS_SET:+$KEYS_SET,}$kid"
    [ -n "$pin" ] || note "  $kid ($(keys_of "$kid" 3))"
  done
  KEYS_SET="${KEYS_SET:--}"
}
keys_since() { # ID: sets KEYS_SINCE, that change, every one after it and any that is open
  local id
  KEYS_SINCE=()
  for id in "${!KEYS_I_OP[@]}"; do
    [ "${KEYS_I_END[id]}" != refused ] || continue
    if [ "$id" -ge "$1" ] || [ -z "${KEYS_I_END[id]}" ]; then KEYS_SINCE+=("$id"); fi
  done
}
# After it, and again in each resume: the set in the journal, and what the changes since then explain.
keys_set_holds() { # ID
  keys_leaving
  [ -z "$KEYS_LEAVING" ] || keys_stop "custody still serves $KEYS_LEAVING, whose revocation is not finished, so no pin moves before it is. The resume below asks custody for that one first."
  keys_since "$1"
  keys_unexplained "${KEYS_I_SET[$1]}" "${KEYS_SINCE[@]}" || keys_stop "custody serves a set of the delegation root that its changes do not explain, so no pin moves.$(keys_difference)
   A key nobody here made can be one that somebody planted. To take it away: ./install.sh keys revoke <kid> --why '...'"
}
# How many halves of KEY have a key custody did not have in BEFORE, active already or waiting to be, and how many
# wait.
keys_moved() { # KEY BEFORE: sets KEYS_MOVED, KEYS_WAIT and KEYS_HALVES
  local half i=0
  local -a old
  IFS=, read -r -a old <<<"$2"
  KEYS_MOVED=0 KEYS_WAIT=0 KEYS_HALVES=0
  for half in $(keys_halves "$1"); do
    if [ "$(keys_in "$half" active 2)" != "${old[i]:-}" ] || [ -n "$(keys_in "$half" next 2)" ]; then KEYS_MOVED=$((KEYS_MOVED + 1)); fi
    [ -z "$(keys_in "$half" next 2)" ] || KEYS_WAIT=$((KEYS_WAIT + 1))
    KEYS_HALVES=$((KEYS_HALVES + 1)) i=$((i + 1))
  done
}

# ---- asking custody ----
keys_admin() { # rotate|revoke ARG: sets KEYS_SAID, a refusal in custody's words, which are a status and no more
  KEYS_SAID="$("${COMPOSE[@]}" exec -T keyryx keyryx admin "$1" "$2" 2>&1 >/dev/null </dev/null)" || return 1
}
# Custody makes the key first and writes its announcement after, so a refusal, or an answer that was lost, can stand
# over a change that was made. Asking again is what heals it: while the new key waits, custody writes the
# announcement it has not written, rotates a half it owes, and otherwise says 409. So it is asked until it says yes,
# or 409 with nothing owed. Once the new key signs, asking again would be another rotation, and is not done.
keys_ask_rotate() { # ID: sets KEYS_OWED when custody still owes a part
  local id="$1" key="${KEYS_I_KEY[$1]}" before="${KEYS_I_BEFORE[$1]}" twice=0 left=5
  KEYS_OWED=""
  keys_moved "$key" "$before"
  if [ "${KEYS_I_ASKED[id]}" = 1 ] && [ "$KEYS_MOVED" -gt 0 ]; then
    note "custody has said yes to this rotation, so it is not asked again"
    return 0
  fi
  while [ "$left" -gt 0 ]; do
    if [ "$KEYS_MOVED" = "$KEYS_HALVES" ] && [ "$KEYS_WAIT" = 0 ]; then
      note "custody already signs with the new key of $key, so it is not asked again"
      return 0
    fi
    if keys_admin rotate "$key"; then break; fi
    keys_table || keys_stop "custody did not say yes to the rotation and does not answer now (${KEYS_SAID:-it said nothing})."
    keys_moved "$key" "$before"
    if [ "$KEYS_MOVED" = 0 ]; then
      keys_journal_add "refused id=$id" || true
      die "custody did not rotate $key and its keys are as they were: ${KEYS_SAID:-it said nothing}. The reason is in: ${COMPOSE[*]} logs keyryx"
    fi
    # 409 is custody saying that a rotation waits. With a half that has not moved, the first one can be the ask that
    # wrote the announcement and so made that half owed: only a second in a row says that nothing is.
    case "$KEYS_SAID" in
      *' 409 '*)
        if [ "$KEYS_MOVED" = "$KEYS_HALVES" ] || [ "$twice" = 1 ]; then break; fi
        twice=1
        continue ;;
    esac
    twice=0
    left=$((left - 1))
    sleep 3
  done
  if [ "$left" = 0 ]; then
    # Not a stop: what moved signs in two minutes, and the pins must be there by then.
    note "custody made a new key of $key and does not confirm it: ${KEYS_SAID:-it said nothing}. The planes are moved to it first"
    [ "$KEYS_MOVED" = "$KEYS_HALVES" ] || KEYS_OWED="custody rotated part of $key, and the box runs with that part: ${KEYS_SAID:-it said nothing}. The reason is in: ${COMPOSE[*]} logs keyryx"
    return 0
  fi
  keys_journal_add "asked id=$id" || keys_stop "custody rotated $key, and $KEYS_JOURNAL cannot be written."
  KEYS_I_ASKED[id]=1
}
# Asked every time: a revocation is the same however often it is asked for, and a key that is out of use in custody's
# memory can still have no line on its disk, or no announcement. The ask that says yes is the one that has both.
keys_ask_revoke() { # ID: sets KEYS_OWED when custody has not confirmed it
  local id="$1" kid="${KEYS_I_KID[$1]}" left=5
  KEYS_OWED=""
  while ! keys_admin revoke "$kid"; do
    keys_table || keys_stop "custody did not say yes to the revocation and does not answer now (${KEYS_SAID:-it said nothing})."
    if [ "$(keys_of "$kid" 3)" != revoked ]; then
      keys_journal_add "refused id=$id" || true
      # keyryx before 0.2.4 refuses the colon of an ML-DSA-65 kid on its command line, so its log says nothing.
      case "$KEYS_SAID" in *'is not a key name or a kid'*)
        [[ "$kid" != mldsa65:* ]] || die "the keyryx on this box is older than keyryx 0.2.4 and does not take the kid of an ML-DSA-65 half. Nothing was changed. Run ./install.sh (or move KEYRYX_IMAGE to 0.2.4 or later) and ask again. If the key is in the wrong hands and this cannot wait, revoke the ES384 half, which takes the pair out of use, and then rotate the root: ./install.sh keys revoke $(keys_in keyryx.delegation-root.es384 active 2) --why '...', then ./install.sh keys rotate keyryx.delegation-root --why '...'." ;;
      esac
      die "custody did not revoke $kid and its keys are as they were: ${KEYS_SAID:-it said nothing}. The reason is in: ${COMPOSE[*]} logs keyryx"
    fi
    left=$((left - 1))
    if [ "$left" = 0 ]; then
      # Not a stop: the planes let go of the key first.
      KEYS_OWED="custody has taken $kid out of use and does not confirm it: ${KEYS_SAID:-it said nothing}. A restart of custody before it does can bring the key back. The reason is in: ${COMPOSE[*]} logs keyryx"
      break
    fi
    sleep 3
  done
  note "custody no longer signs with $kid and no longer publishes it"
}
# A new key is published before it signs, so every verifier holds it first (KEYRYX_PUBLISH_AHEAD, 2 minutes on
# this box). The pins move only when it signs: a pin of a key that does not sign yet refuses every signature.
keys_wait_active() { # ID
  local id="$1" left=60
  note "waiting for the new key to sign (custody publishes it about 2 minutes before)"
  while [ "$left" -gt 0 ]; do
    if keys_table && keys_state "${KEYS_I_KEY[id]}" && [ "$KEYS_PENDING" = 0 ] && [ "$KEYS_NOW" != "${KEYS_I_BEFORE[id]}" ]; then return 0; fi
    sleep 5
    left=$((left - 1))
  done
  keys_stop "custody has not put the new key of ${KEYS_I_KEY[id]} to work within 5 minutes. Look at: ${COMPOSE[*]} logs keyryx"
}

# ---- the pins, in .env ----
keys_pin() { # NAME=VALUE...: puts these lines in .env in one step, in place of any line that set the names
  local env="$STACK_DIR/.env" line pat="" new="" body
  if [ -L "$env" ] || [ ! -f "$env" ]; then return 1; fi
  for line in "$@"; do pat="${pat:+$pat|}${line%%=*}"; new="$new$line"$'\n'; done
  body="$(cat "$env" && printf x)" || return 1
  body="${body%x}"
  [ -z "$body" ] || [ "${body%$'\n'}" != "$body" ] || body="$body"$'\n'
  { printf '%s' "$body" | { grep -vE "^[[:space:]]*(export[[:space:]]+)?($pat)=" || true; }; printf '%s' "$new"; } | keys_replace "$env"
}
keys_pins_of() { # KEY: the lines of .env that pin it, for the keys in KEYS_NOW
  case "$1" in
    # Read back by the installer as a bare value. Written with the record plane off too: custody keeps publishing
    # the retired key, and the installer takes a pin only from a set of one.
    trailryx-root) printf 'TRAILRYX_KEYRYX_KID=%s\n' "$KEYS_NOW" ;;
    keyryx.delegation-root)
      # Under the file signer vouchryx has no pin, and the installer takes that line out.
      [ "$(tool_hold_env_get VOUCHRYX_SIGNER)" = file ] || printf "VOUCHRYX_KEYRYX_ROOT_PIN='%s'\n" "$KEYS_NOW"
      # The witness holds the whole served set to its pin, for equality (keyryx's checkRoot): the pair that signs
      # alone would be a finding from the first retired key on. keys_set_holds has looked at this very list.
      printf "KEYRYX_WITNESS_DELEGATION_ROOT_PIN='%s'\n" "$(keys_served "$1")"
      ;;
  esac
}
keys_pins_apply() { # KEY
  local -a lines=()
  local line wrong=0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    lines+=("$line")
    # That line and no other for the name: compose takes the last one, and this script the first.
    [ "$(grep -E "^[[:space:]]*(export[[:space:]]+)?${line%%=*}=" "$STACK_DIR/.env")" = "$line" ] || wrong=1
  done <<<"$(keys_pins_of "$1")"
  [ "$wrong" = 1 ] || return 0
  keys_pin "${lines[@]}" || keys_stop "$STACK_DIR/.env could not be written, and it is as it was. Is the disk full?"
  for line in "${lines[@]}"; do
    case "$line" in
      KEYRYX_WITNESS_*) note "${line%%=*} in .env now names the set custody serves" ;;
      *) note "${line%%=*} in .env now names the key that signs" ;;
    esac
  done
}

# ---- the planes that hold a key ----
# Three answers and not two: it runs, it does not, and Docker did not say. The third is never taken for the second,
# because a plane that is there can hold the key that was just taken away.
keys_container() { # SERVICE: its running container, or nothing; false when Docker did not say
  local out
  out="$(docker ps -q --filter label=com.docker.compose.project=agent-stack --filter "label=com.docker.compose.service=$1" 2>/dev/null)" || return 1
  sed -n 1p <<<"$out"
}
keys_find() { # SERVICE: sets KEYS_CID, empty when it does not run; waits for Docker, and stops when it does not say
  local left=12
  while ! KEYS_CID="$(keys_container "$1")"; do
    left=$((left - 1))
    [ "$left" -gt 0 ] || keys_stop "Docker did not say whether $1 runs, so it can still hold what this change took away. Look at: systemctl status docker"
    sleep 5
  done
}
keys_look() { # SERVICE TEMPLATE: false when it does not run or Docker did not say
  local cid
  cid="$(keys_container "$1")" || return 1
  [ -n "$cid" ] || return 1
  docker inspect -f "$2" "$cid" 2>/dev/null
}
keys_see() { # SERVICE TEMPLATE, of one that runs: sets KEYS_SEEN; waits, and stops when it stays unknown
  local left=12
  while ! KEYS_SEEN="$(keys_look "$1" "$2")"; do
    left=$((left - 1))
    [ "$left" -gt 0 ] || keys_stop "Docker did not show the container of $1, or it has stopped. Look at: docker ps -a, and docker logs agent-stack-$1-1"
    sleep 5
  done
}
# Running, healthy where it has a health check, and the same start five seconds apart: a plane that cannot start
# is restarted by Docker, and is running each time somebody looks.
keys_up() { # SERVICE
  local left=36 last="" now
  while [ "$left" -gt 0 ]; do
    now="$(keys_look "$1" '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}healthy{{end}} {{.State.StartedAt}}')" || now=""
    case "$now" in "running healthy "*) [ "$now" != "$last" ] || return 0 ;; esac
    last="$now"
    sleep 5
    left=$((left - 1))
  done
  keys_stop "$1 did not come back. Look at: docker logs agent-stack-$1-1"
}
keys_recreate() { # SERVICE PROFILE NAME...: recreated by compose when it does not run with the pin .env holds
  local svc="$1" profile="$2" name line
  local -a up
  shift 2
  keys_find "$svc"
  if [ -z "$KEYS_CID" ]; then
    # A container that is stopped keeps the environment it was made with, whoever starts it.
    note "$svc is not running on this box. Started by ./install.sh or by compose up it gets the new pin; docker start would bring it back with the old one"
    return 0
  fi
  # In an array: the gates that order an install find its first start by the text of the command, and this is not one.
  up=(up -d --no-deps "$svc")
  if ! "${COMPOSE[@]}" ${profile:+--profile "$profile"} "${up[@]}" >/dev/null 2>&1 </dev/null; then
    keys_stop "$svc could not be recreated with the new pin. To see why: cd $STACK_DIR && ${COMPOSE[*]}${profile:+ --profile $profile} ${up[*]}"
  fi
  keys_up "$svc"
  for name in "$@"; do
    line="$name=$(tool_hold_env_get "$name")"
    # The template answers yes or nothing: a container's environment holds other values, and they stay in docker.
    keys_see "$svc" "{{range .Config.Env}}{{if eq . \"$line\"}}yes{{end}}{{end}}"
    [ "$KEYS_SEEN" = yes ] \
      || keys_stop "$svc runs, and not with the $name that .env holds. Does a compose override of yours set it?"
  done
  note "$svc runs with the new pin"
}
# Without wardryx every agent call is refused, and it does not start on a policy.yaml it cannot read. Asked of the
# image that runs here: 0 it loads, 1 it refuses the file, 2 Docker did not say, which is no verdict on the file.
keys_policy_loads() {
  local rc=0 image
  image="$(keys_look wardryx '{{.Config.Image}}')" || return 2
  policy_ask_image "$STACK_DIR/policy.yaml" "$image" || rc=$?
  return "$rc"
}
keys_iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%S 2>/dev/null || date -u -r "$1" +%Y-%m-%dT%H:%M:%S; } # EPOCH
keys_started_since() { # SERVICE SINCE
  keys_see "$1" '{{.State.StartedAt}}'
  [[ "${KEYS_SEEN%%.*}" > "$(keys_iso "$2")" ]]
}
# A key set is held in memory. Restarted, a plane holds the set custody serves now; one that has started since the
# change holds it already.
keys_restart() { # SERVICE SINCE: SINCE is when custody made the change
  local svc="$1" cid
  keys_find "$svc"
  cid="$KEYS_CID"
  if [ -z "$cid" ]; then note "$svc is not running on this box"; return 0; fi
  if ! keys_started_since "$svc" "$2"; then
    docker restart "$cid" >/dev/null 2>&1 || keys_stop "$svc could not be restarted. Look at: docker logs agent-stack-$svc-1"
  fi
  keys_up "$svc"
  note "$svc has started since the change"
}
keys_logs() { # SERVICE: what it has said since it started
  local cid started
  cid="$(keys_container "$1")" || return 1
  started="$(keys_look "$1" '{{.State.StartedAt}}')" || return 1
  docker logs --since "$started" "$cid" 2>&1
}
# The seal signs on each pass, and its first pass is at its start. Under a pin that is not the key custody signs
# with it signs nothing and says so; the roots wait in its queue and are signed on the pass after that is put right.
keys_seal_pass() {
  local left=120 again=1 log
  keys_find record-seal
  [ -n "$KEYS_CID" ] || return 0
  while [ "$left" -gt 0 ]; do
    log="$(keys_logs record-seal)" || log=""
    if grep -q 'keyryx did not sign' <<<"$log"; then
      [ "$again" = 1 ] || keys_stop "the record seal's roots were not signed. They wait in its queue. Look at: ${COMPOSE[*]} logs record-seal"
      again=0
      keys_find record-seal
      docker restart "$KEYS_CID" >/dev/null 2>&1 || keys_stop "record-seal could not be restarted."
      keys_up record-seal
    elif grep -qE "check it with somebody else's code|nothing sealed here to pack yet|no event files in|refusing before importing" <<<"$log"; then
      if grep -q '^keyryx signed ' <<<"$log"; then
        note "record seal: signed its waiting roots under the new key"
      else
        note "record seal: its first pass ended with no root waiting; the next one is signed under the new key"
      fi
      return 0
    fi
    sleep 5
    left=$((left - 1))
  done
  keys_stop "the record seal's first pass has not ended within 10 minutes. Look at: ${COMPOSE[*]} logs record-seal"
}
# What wardryx says when a set stays as it was: the approval keys come from custody, an agent token's from vouchryx.
keys_wardryx_stale() { # KEY
  if [ "$1" = vouchryx ]; then echo 'agent-token sources not refreshed'; else echo 'approval key set from Keyryx not refreshed'; fi
}
keys_wardryx() { # KEY SINCE KID
  local rc left=12
  keys_find wardryx
  if [ -n "$KEYS_CID" ] && ! keys_started_since wardryx "$2"; then
    while :; do
      rc=0
      keys_policy_loads || rc=$?
      case "$rc" in 0) break ;; 1) keys_wardryx_rereads "$1" "$3"; return 0 ;; esac
      left=$((left - 1))
      [ "$left" -gt 0 ] || keys_stop "Docker did not run wardryx's check of policy.yaml, so wardryx was not restarted and can still hold the key set from before. Look at: systemctl status docker"
      sleep 5
    done
  fi
  keys_restart wardryx "$2"
  keys_wardryx_reads "$1"
}
keys_wardryx_reads() { # KEY
  local left again=1 log
  keys_find wardryx
  [ -n "$KEYS_CID" ] || return 0
  while :; do
    left=12
    until probe http://wardryx:8090/readyz 2>/dev/null && log="$(keys_logs wardryx)"; do
      left=$((left - 1))
      [ "$left" -gt 0 ] || keys_stop "wardryx is not ready, or Docker did not give its log, so what it read is not known. Look at: ${COMPOSE[*]} logs wardryx"
      sleep 5
    done
    grep -q "$(keys_wardryx_stale "$1")" <<<"$log" || return 0
    # It keeps the set it has when it cannot read a newer one, which can be a set with the old key in it.
    [ "$again" = 1 ] || keys_stop "wardryx could not read its key set again. Look at: ${COMPOSE[*]} logs wardryx"
    again=0
    keys_find wardryx
    docker restart "$KEYS_CID" >/dev/null 2>&1 || keys_stop "wardryx could not be restarted."
    keys_up wardryx
  done
}
# A wardryx that does not load policy.yaml is left running: restarted it would not come back, and then every agent
# call is refused. It reads its key sets again every minute, each read ends within 10 seconds, and it says so when
# one fails. So it is given 80 seconds, and 75 with no word of a failed read hold a whole read after the change.
keys_wardryx_rereads() { # KEY KID
  local why="${POLICY_WHY%%$'\n'*}" left=16 was now cid log
  note "wardryx does not load policy.yaml, so it is left running; it reads its keys again every minute, and that is waited for"
  keys_see wardryx '{{.State.StartedAt}}'
  was="$KEYS_SEEN"
  sleep 80
  while [ "$left" -gt 0 ]; do
    # Stopped or restarted by somebody meanwhile: it holds no set from before the change. No answer is neither.
    if cid="$(keys_container wardryx)"; then
      if [ -z "$cid" ]; then note "wardryx is not running on this box"; return 0; fi
      if now="$(keys_look wardryx '{{.State.StartedAt}}')" && [ "$now" != "$was" ]; then
        keys_up wardryx
        keys_wardryx_reads "$1"
        return 0
      fi
    fi
    if [ -n "$cid" ] && log="$(docker logs --since 75s "$cid" 2>&1)" && ! grep -q "$(keys_wardryx_stale "$1")" <<<"$log" && probe http://wardryx:8090/readyz 2>/dev/null; then
      if [ "$2" = - ]; then note "wardryx has read its keys again"; else note "wardryx has read its keys again and no longer accepts $2"; fi
      note "policy.yaml still has to be put right before wardryx is next restarted. It said: $why"
      return 0
    fi
    left=$((left - 1))
    sleep 15
  done
  if [ "$2" = - ]; then keys_stop "wardryx has not read its keys again, and it was not restarted because it does not load policy.yaml. It said: $why"; fi
  keys_stop "wardryx STILL ACCEPTS $2. It has not read its keys again within 5 minutes, and it was not restarted because it does not load policy.yaml. It said: $why
   Put policy.yaml right, and resume restarts it. If the key cannot wait for that, stop wardryx now, and every agent call is refused until it runs again:
     docker stop agent-stack-wardryx-1"
}
keys_vouchryx_signs() {
  keys_find vouchryx
  [ -n "$KEYS_CID" ] || return 0
  note "waiting for vouchryx to hold a certified key (about 2 minutes; tokens already issued keep working)"
  vouchryx_can_sign 2>/dev/null || keys_stop "vouchryx has no key certified under the root it pins, so it issues no token. Look at: ${COMPOSE[*]} logs vouchryx"
}
keys_consumers() { # KEY SINCE KID: KID is the one that was revoked, or -
  local svc
  case "$1" in
    trailryx-root) keys_recreate record-seal record TRAILRYX_KEYRYX_KID; keys_seal_pass ;;
    keyryx.delegation-root)
      keys_recreate keyryx-witness "" KEYRYX_WITNESS_DELEGATION_ROOT_PIN
      if [ "$(tool_hold_env_get VOUCHRYX_SIGNER)" != file ]; then keys_recreate vouchryx delegation VOUCHRYX_KEYRYX_ROOT_PIN; keys_vouchryx_signs; fi
      ;;
    wardryx-approval) keys_wardryx "$1" "$2" "$3" ;;
    vouchryx)
      # vouchryx first: the doors and wardryx read its set, and must not read back the key that is gone.
      keys_restart vouchryx "$2"; keys_vouchryx_signs
      for svc in $KEYS_DOORS; do keys_restart "$svc" "$2"; done
      keys_wardryx "$1" "$2" "$3"
      ;;
  esac
}

# ---- the sets, the event, the witness ----
# shellcheck disable=SC2329,SC2317  # invoked indirectly: handed to keys_until
keys_sets() { # KEY: false until custody publishes each kid of KEYS_NOW
  local set kid
  set="$(keys_fetch "http://keyryx:4340/v1/jwks/$1")" || return 1
  for kid in ${KEYS_NOW//,/ }; do [ "$kid" = - ] || grep -qF "\"$kid\"" <<<"$set" || return 1; done
}
# shellcheck disable=SC2329,SC2317  # invoked indirectly: handed to keys_until
keys_gone() { # KEY KID: false while any set on this box still holds KID, or cannot be read
  local set cid
  set="$(keys_fetch "http://keyryx:4340/v1/jwks/$1")" || return 1
  # An answer that is no key set holds no kid either, and says nothing.
  grep -qF '"keys"' <<<"$set" || return 1
  ! grep -qF "\"$2\"" <<<"$set" || return 1
  cid="$(keys_container vouchryx)" || return 1
  if [ -n "$cid" ]; then
    set="$(keys_fetch http://vouchryx:4310/.well-known/jwks.json)" || return 1
    grep -qF '"keys"' <<<"$set" || return 1
    ! grep -qF "\"$2\"" <<<"$set" || return 1
  fi
}
# Where the event ends in custody's stream, and how far into that stream the witness's newest signed head reaches.
# The head counts lines of the witness's log, so only the lines under it are read: one after it is not signed yet.
# shellcheck disable=SC2329,SC2317  # invoked indirectly: handed to keys_until
keys_covered() { # TYPE KID [PREVIOUS]: false until an event of KID, or of what replaced PREVIOUS, is under the head
  local out
  # shellcheck disable=SC2016  # the container's own shell and awk
  out="$(docker run --rm --network none -v agent-stack_events:/e:ro -v agent-stack_keyryxwitness:/w:ro "$BUSYBOX_IMAGE" sh -c '
    size="$(tail -n 1 /w/heads.ndjson | sed -n "s/.*\"size\":\([0-9][0-9]*\).*/\1/p")"
    seen="$(head -n "${size:-0}" /w/log.ndjson | awk "/\"kind\":\"stream\"/ && /\"stream\":\"keyryx-custody.ndjson\"/ && match(\$0, /\"bytes\":[0-9]+/) { b = substr(\$0, RSTART + 8, RLENGTH - 8) } END { print b + 0 }")"
    awk -v t="\"type\":\"$1\"" -v k="\"kid\":\"$2\"" -v p="\"previous_kid\":\"${3:--}\"" -v seen="$seen" "
      { n += length(\$0) + 1 } index(\$0, t) && (index(\$0, k) || index(\$0, p)) { e = n }
      END { print (e == 0 ? \"unannounced\" : seen + 0 >= e ? \"covered\" : \"uncovered\") }" /e/keyryx-custody.ndjson' sh "$@" 2>/dev/null)" || out=""
  KEYS_EVENT="${out:-unread}"
  [ "$KEYS_EVENT" = covered ]
}
keys_until() { # WHAT COMMAND...: up to 5 minutes; WHAT is said when it never comes true
  local what="$1" left=20
  shift
  while ! "$@"; do
    left=$((left - 1))
    [ "$left" -gt 0 ] || return 1
    sleep 15
  done
}
keys_witnessed() { # ID TYPE KID [PREVIOUS]
  local id="$1" name="${KEYS_I_KEY[$1]}"
  shift
  keys_until "" keys_covered "$@" && return 0
  case "$KEYS_EVENT" in
    unannounced)
      # Custody said yes only with the announcement on its disk, so it is on its way. Without that yes, and with the
      # new key signing already, no ask can bring it: the change is closed as what it is, and blocks no other one.
      if [ "${KEYS_I_OP[id]}" = rotate ] && [ "${KEYS_I_ASKED[id]}" = 0 ]; then
        keys_journal_add "unannounced id=$id now=$KEYS_NOW" || keys_stop "$KEYS_JOURNAL cannot be written. Is the disk full?"
        keys_close "$id"
        die "$name has its new key and every plane on this box runs with it, but custody has not announced the change and did not confirm that it would, so there is no event for the witness to cover. This change is closed as unannounced. A new rotation is announced again: ./install.sh keys rotate $name --why '...'"
      fi
      keys_stop "custody has not announced the change in keyryx-custody.ndjson within 5 minutes. Look at: ${COMPOSE[*]} logs keyryx" ;;
    uncovered) keys_stop "custody announced the change and the witness has not covered it within 5 minutes. Is it running? ${COMPOSE[*]} logs keyryx-witness" ;;
    *) keys_stop "custody's stream or the witness's log could not be read." ;;
  esac
}
keys_verify() { # ID
  local id="$1" key="${KEYS_I_KEY[$1]}" i=0 kid
  local -a old
  keys_until "" keys_sets "$key" || keys_stop "custody does not publish the key it signs with for $key."
  if [ "${KEYS_I_OP[id]}" = revoke ]; then
    keys_until "" keys_gone "$key" "${KEYS_I_KID[id]}" || keys_stop "a key set on this box still holds ${KEYS_I_KID[id]}."
    note "no key set on this box holds ${KEYS_I_KID[id]}"
    keys_witnessed "$id" key_revoked "${KEYS_I_KID[id]}"
  else
    IFS=, read -r -a old <<<"${KEYS_I_BEFORE[id]}"
    for kid in ${KEYS_NOW//,/ }; do
      # By the new kid or by the one it replaced: the key can have been replaced again since.
      [ "$kid" = "${old[i]}" ] || keys_witnessed "$id" key_rotated "$kid" "${old[i]}"
      i=$((i + 1))
    done
  fi
  note "custody announced the change and the witness's signed head covers it"
}

# ---- the operations ----
keys_finish() { # ID: every step of one change, each of which looks first
  local id="$1" key="${KEYS_I_KEY[$1]}" since
  if [ "${KEYS_I_OP[id]}" = rotate ]; then
    keys_ask_rotate "$id"
    keys_wait_active "$id"
    since="$(keys_of "${KEYS_NOW%%,*}" 5)"
    [ "$since" != 0 ] || since="$(keys_of "${KEYS_NOW%%,*}" 4)"
  else
    keys_ask_revoke "$id"
    keys_table || keys_stop "custody does not answer."
    KEYS_NOW=-
    # vouchryx's own keys are pinned nowhere: they are certified by the root.
    [ "$key" = vouchryx ] || keys_state "$key" || keys_stop "custody shows no one key that signs for $key."
    since="$(keys_of "${KEYS_I_KID[id]}" 7)"
  fi
  [ "$key" != keyryx.delegation-root ] || keys_set_holds "$id"
  keys_pins_apply "$key"
  keys_consumers "$key" "$since" "${KEYS_I_KID[id]}"
  [ -z "$KEYS_OWED" ] || keys_stop "$KEYS_OWED"
  keys_verify "$id"
  keys_journal_add "good id=$id now=$KEYS_NOW" || keys_stop "every step holds, and $KEYS_JOURNAL cannot be written. Is the disk full?"
  keys_close "$id"
  say "done: $(keys_said "$id")"
  if [ "$key" = vouchryx ]; then return 0; fi
  note "signs now: ${KEYS_NOW//,/ and }"
}
keys_begin() { # OP KEY KID BEFORE WHY, after keys_approve: sets KEYS_LAST to the new id
  local id=$((KEYS_LAST + 1))
  # As much room as the change needs, asked for while there is nothing to finish.
  keys_replace "$STACK_DIR/.keys-room" <"$STACK_DIR/.env" \
    || { rm -f "$STACK_DIR/.keys-room"; die "$STACK_DIR has no room for a new copy of .env, and a change that starts must be able to end. Nothing was changed.$KEYS_BY_HAND"; }
  rm -f "$STACK_DIR/.keys-room"
  keys_journal_add "intent id=$id op=$1 key=$2 kid=$3 before=$4 set=$KEYS_SET why=\"$5\"" \
    || die "$KEYS_JOURNAL cannot be written. Nothing was changed.$KEYS_BY_HAND"
  KEYS_LAST="$id"
  KEYS_OPEN+=("$id")
  KEYS_I_WHEN[id]=now KEYS_I_OP[id]="$1" KEYS_I_KEY[id]="$2" KEYS_I_KID[id]="$3" KEYS_I_BEFORE[id]="$4" KEYS_I_SET[id]="$KEYS_SET" KEYS_I_ASKED[id]=0 KEYS_I_END[id]=""
}
keys_rotate() { # NAME WHY
  local key="$1" cid rc=0
  [ "$key" != vouchryx ] || die "vouchryx's own keys are not rotated by hand: it asks custody for a new one every 36 hours and at each start. If one is in the wrong hands, revoke it: ./install.sh keys revoke <kid>. Nothing was changed."
  [[ "$key" =~ ^($KEYS_NAMES)$ ]] || die "keys rotate takes one of wardryx-approval, trailryx-root and keyryx.delegation-root. Nothing was changed."
  keys_journal_read
  [ "${#KEYS_OPEN[@]}" = 0 ] || die "$(keys_said "${KEYS_OPEN[0]}"), started ${KEYS_I_WHEN[${KEYS_OPEN[0]}]}, is not finished. Finish it first: ./install.sh keys resume. Nothing was changed."
  keys_state "$key" || die "custody shows no one key that signs for $key. Nothing was changed. Look at: ${COMPOSE[*]} logs keyryx"
  if [ "$key" = wardryx-approval ]; then
    cid="$(keys_container wardryx)" || die "Docker did not say whether wardryx runs. Nothing was changed. Look at: systemctl status docker"
    if [ -n "$cid" ]; then
      keys_policy_loads || rc=$?
      [ "$rc" != 1 ] \
        || die "wardryx is restarted at the end of this and would not start: it does not load policy.yaml. It said: ${POLICY_WHY%%$'\n'*}. Nothing was changed."
      [ "$rc" = 0 ] || die "wardryx is restarted at the end of this, and Docker did not run its check of policy.yaml first. Nothing was changed. Look at: systemctl status docker"
    fi
  fi
  say "rotating $key"
  keys_approve rotate "$key" -
  keys_begin rotate "$key" - "$KEYS_NOW" "$2"
  keys_finish "$KEYS_LAST"
}
keys_revoke() { # KID WHY
  local kid="$1" name before=- id
  [[ "$kid" =~ ^$KEYS_KID$ ]] || die "keys revoke takes a kid, as ./install.sh keys list shows it. Nothing was changed."
  name="$(keys_of "$kid" 1)"
  [ -n "$name" ] || die "custody holds no key with this kid; ./install.sh keys list shows what it holds. Nothing was changed."
  case "$name" in keyryx.delegation-root.*) name=keyryx.delegation-root ;; esac
  [[ "$name" =~ ^($KEYS_NAMES|vouchryx)$ ]] || die "this box does not know who uses the key $name, so it cannot say who must be told. Nothing was changed."
  KEYS_BY_HAND="
   If the key is in the wrong hands and this cannot wait, custody takes it away without the rest:
     cd $STACK_DIR && ${COMPOSE[*]} exec keyryx keyryx admin revoke $kid
   Then make room and run this again."
  keys_journal_read
  for id in ${KEYS_OPEN[@]+"${KEYS_OPEN[@]}"}; do
    [ "${KEYS_I_KID[id]}" != "$kid" ] || die "$(keys_said "$id"), started ${KEYS_I_WHEN[id]}, is not finished. Finish it: ./install.sh keys resume. Nothing was changed."
  done
  if [ "$name" != vouchryx ]; then
    keys_state "$name" || die "custody shows no one key that signs for $name. Nothing was changed.$KEYS_BY_HAND"
    before="$KEYS_NOW"
  fi
  say "revoking a key of $name"
  keys_approve revoke "$name" "$kid"
  keys_begin revoke "$name" "$kid" "$before" "$2"
  keys_finish "$KEYS_LAST"
  if [ "$name" = keyryx.delegation-root ]; then
    note "the root's other half is as it was. To replace it too: ./install.sh keys rotate $name --why '...'"
  fi
  if [ "${#KEYS_OPEN[@]}" -gt 0 ]; then note "$(keys_said "${KEYS_OPEN[0]}") is still not finished: ./install.sh keys resume"; fi
}
keys_resume() {
  local id op
  keys_journal_read
  if [ "${#KEYS_OPEN[@]}" = 0 ]; then note "no key change is unfinished on this box"; return 0; fi
  # Revocations first: a key in the wrong hands does not wait for a rotation. And custody is asked for each of them
  # before one is finished, because no pin of the root moves while a key that is to go is still served.
  for id in "${KEYS_OPEN[@]}"; do
    [ "${KEYS_I_OP[id]}" = revoke ] || continue
    keys_table || keys_stop "custody does not answer."
    keys_ask_revoke "$id"
  done
  for op in revoke rotate; do
    for id in "${KEYS_OPEN[@]}"; do
      [ "${KEYS_I_OP[id]}" = "$op" ] || continue
      say "finishing $(keys_said "$id"), started ${KEYS_I_WHEN[id]}"
      keys_table || keys_stop "custody does not answer."
      keys_finish "$id"
    done
    [ "${#KEYS_OPEN[@]}" -gt 0 ] || return 0
  done
}
keys_list() {
  local name kid state created activate retired revoked at word pin key got want
  printf '\n   %-34s %-52s %-8s %s\n' KEY KID STATE SINCE
  while IFS='|' read -r name kid state created activate retired revoked; do
    at="$created"
    case "$state" in next) at="$activate" ;; retired) at="$retired" ;; revoked) at="$revoked" ;; active) [ "$activate" = 0 ] || at="$activate" ;; esac
    word=""
    [ "$state" != next ] || word=" (when it starts to sign)"
    printf '   %-34s %-52s %-8s %sZ%s\n' "$name" "$kid" "$state" "$(keys_iso "$at")" "$word"
  done <<<"$KEYS_TABLE"
  printf '\n   pins of this box, in .env, against the key that signs\n'
  for key in trailryx-root keyryx.delegation-root; do
    keys_state "$key" || KEYS_NOW=""
    for pin in TRAILRYX_KEYRYX_KID:trailryx-root VOUCHRYX_KEYRYX_ROOT_PIN:keyryx.delegation-root KEYRYX_WITNESS_DELEGATION_ROOT_PIN:keyryx.delegation-root; do
      [ "${pin#*:}" = "$key" ] || continue
      got="$(tool_hold_env_get "${pin%%:*}")"
      word=agree
      [ -n "$KEYS_NOW" ] || word=differ
      # The witness's pin is the whole set, and a kid too many is a difference as well.
      if [ "${pin%%:*}" = KEYRYX_WITNESS_DELEGATION_ROOT_PIN ]; then want="$(keys_served "$key")"; [ "$got" = "$want" ] || word=differ; fi
      for kid in ${KEYS_NOW//,/ }; do case ",$got," in *",$kid,"*) ;; *) word=differ ;; esac; done
      [ -n "$got" ] || word="not set"
      printf '   %-36s %-8s %s\n' "${pin%%:*}" "$word" "$key"
    done
  done
  printf '\n   last changes custody announced\n'
  at="$(docker run --rm --network none -v agent-stack_events:/e:ro "$BUSYBOX_IMAGE" sh -c 'if [ -e /e/keyryx-custody.ndjson ]; then tail -n 5 /e/keyryx-custody.ndjson; fi' 2>/dev/null)" || at="custody's stream could not be read"
  # Printable characters only: this is a file another uid writes, and it goes to root's terminal.
  if [ -n "$at" ]; then printf '%s\n' "$at" | LC_ALL=C tr -cd '\12\40-\176' | sed 's/^/   /'; else printf '   none\n'; fi
  keys_journal_read
  for key in ${KEYS_OPEN[@]+"${KEYS_OPEN[@]}"}; do
    printf '\n   not finished: %s, started %s. Finish it: ./install.sh keys resume\n' "$(keys_said "$key")" "${KEYS_I_WHEN[key]}"
  done
}
# A rekey that is open has custody down or half moved: `resume` finishes that one, and nothing else is begun. A rotation
# of the internal secrets that is open holds up another rotation, and never a revocation.
keys_beside_secrets() { # COMMAND
  local id rekey=""
  secrets_journal_scan || die "$SECRETS_BAD Nothing was changed."
  for id in ${SECRETS_OPEN[@]+"${SECRETS_OPEN[@]}"}; do [ "${SECRETS_I_OP[id]}" != rekey ] || rekey="$id"; done
  if [ -n "$rekey" ] && [ "$1" = resume ]; then secrets_main resume; fi
  if [ -n "$rekey" ] || { [ "$1" = rotate ] && [ "${#SECRETS_OPEN[@]}" -gt 0 ]; }; then
    die "$(secrets_said "${SECRETS_OPEN[0]}"), started ${SECRETS_I_WHEN[${SECRETS_OPEN[0]}]}, is not finished. Finish it first: ./install.sh secrets resume. Nothing was changed."
  fi
}
keys_usage() {
  die "usage: ./install.sh keys list
          ./install.sh keys rotate wardryx-approval|trailryx-root|keyryx.delegation-root --why 'what it is for'
          ./install.sh keys revoke <kid> --why 'what it is for'
          ./install.sh keys resume
          ./install.sh keys rekey --why 'what it is for'
   Nothing was changed."
}
keys_main() { # keys COMMAND ...
  local cmd="${2:-}" what="" why=""
  KEYS_BY_HAND=""
  if [ "$cmd" = rekey ]; then shift 2; secrets_main rekey "$@"; fi
  case "$cmd:$#" in
    list:2|resume:2) ;;
    rotate:5|revoke:5)
      what="$3" why="$5"
      [ "$4" = --why ] || keys_usage
      rollback_reason_ok "$why" || die "keys $cmd needs --why: a written reason, one line of at most 300 characters with no quote or backslash, which goes in $KEYS_JOURNAL. Nothing was changed."
      ;;
    rotate:*|revoke:*) die "keys $cmd needs what to $cmd and --why with a written reason. Nothing was changed." ;;
    *) keys_usage ;;
  esac
  [ "$(id -u)" = 0 ] || die "run as root: the pins are in $STACK_DIR/.env, which holds the box's keys. Nothing was changed."
  [ -f "$STACK_DIR/.env" ] || die "nothing is installed in $STACK_DIR (there is no .env there). Set STACK_DIR if it lives elsewhere. Nothing was changed."
  cd "$STACK_DIR"
  STACK_DIR="$PWD" KEYS_JOURNAL="$PWD/.keys-history" SECRETS_JOURNAL="$PWD/.secrets-history"
  if [ "$cmd" != list ]; then
    # Compose is not looked for yet, and what was typed is not repeated: a secret can have the shape of a kid.
    if [ "$cmd" = revoke ]; then
      KEYS_BY_HAND="
   If the key is in the wrong hands and this cannot wait, custody takes it away without the rest:
     cd $STACK_DIR && docker compose exec keyryx keyryx admin revoke <kid>
   Then run this again when the other run has ended."
    fi
    keys_lock || die "$KEYS_LOCK_WHY If it is a key change that waits, it can be stopped: ./install.sh keys resume finishes it later. Nothing was changed.$KEYS_BY_HAND"
    KEYS_BY_HAND=""
    keys_sweep
    keys_beside_secrets "$cmd"
  fi
  env_load .env || die "$STACK_DIR/.env was not read: $ENV_FAULTS. Correct it there. Nothing was changed."
  gateway_probe_resolve
  [ "$cmd" != list ] || secrets_unfinished # before custody is asked: in a rekey it is down
  # compose reads a variable of the shell before .env, and this run is about to change these in .env.
  unset TRAILRYX_KEYRYX_KID VOUCHRYX_KEYRYX_ROOT_PIN KEYRYX_WITNESS_DELEGATION_ROOT_PIN
  if docker compose version >/dev/null 2>&1; then COMPOSE=(docker compose)
  elif command -v docker-compose >/dev/null 2>&1; then COMPOSE=(docker-compose)
  else die "no docker compose on this machine. Nothing was changed."; fi
  KEYS_CID="$(keys_container keyryx)" || die "Docker did not say whether keyryx custody runs. Nothing was changed. Look at: systemctl status docker"
  [ -n "$KEYS_CID" ] || die "keyryx custody is not running on this box. Start the stack with ./install.sh and run this again. Nothing was changed."
  keys_table || die "keyryx custody did not answer with the list of its keys. Look at: ${COMPOSE[*]} logs keyryx. Nothing was changed."
  if [ "$cmd" = list ]; then keys_list; exit 0; fi
  # A box an older installer left: a custody with no such command, or a witness that would never be given its pin.
  keys_admin "" "" || true
  case "$KEYS_SAID" in *'admin rotate NAME'*) ;; *) die "the keyryx on this box has no command that changes a key. Run ./install.sh first. Nothing was changed." ;; esac
  grep -q 'KEYRYX_WITNESS_DELEGATION_ROOT_PIN:' compose.yaml 2>/dev/null \
    || die "the stack in $STACK_DIR was installed by an older version. Run ./install.sh first. Nothing was changed."
  case "$cmd" in
    rotate) keys_rotate "$what" "$why" ;;
    revoke) keys_revoke "$what" "$why" ;;
    resume) keys_resume ;;
  esac
  exit 0
}
# keys: end

# `tr </dev/urandom | head -c N` is the idiom everyone writes and it is a trap
# twice over, because tr reads a stream that never ends and only a closed pipe
# stops it. Under `set -o pipefail` the SIGPIPE that stops it fails the
# pipeline (141) and `set -e` ends the script here, silently, with no .env
# written. With SIGPIPE ignored, which is how git runs a hook, nothing stops
# it: macOS's tr never exits, and GNU tr prints "write error: Broken pipe" on
# every call. So the read is bounded and nothing closes a pipe early: 4096
# random bytes hold about 990 of the 62 characters on average, the longest
# secret asked for here is 64, tr reads to the end of its input, and the cut
# to N is bash's own. The length check is what refuses a short value.
# (gate: scripts/gen-is-bounded.sh runs this under ignored SIGPIPE for every N
# install.sh asks for; scripts/delegation-key-reused-on-rerun.sh lifts it.)
# gen: begin
gen() {
  local n="${1:-40}" v
  v="$(head -c 4096 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9')" || v=""
  v="${v:0:$n}"
  [ "${#v}" = "$n" ] || die "could not generate a $n-character secret (got ${#v}); /dev/urandom is not readable."
  printf '%s' "$v"
}
# gen: end

# What makes a secret, above the commands that make new ones.
# Two root keys, one per role, each 32 random bytes (64 hex characters), written ONCE: a root key
# that is replaced orphans every key wrapped under it, so this never rewrites
# or deletes one (the installer never deletes a key). Each is mode 0400 and
# owned by the uid of the one process that reads it (custody 20101, witness
# 20100). Neither reaches .env. The policy file and the consumers' socket
# directories are rebuilt from fixed text on every run; they hold no secret.
keyryx_root_key() { # FILE UID: create FILE with 32 random bytes when absent
  local f="$1" uid="$2" tmp
  if [ -e "$f" ]; then
    if ! { [ -f "$f" ] && [ -s "$f" ]; }; then die "$f exists but is not a non-empty file; refusing to replace a keyryx root key"; fi
    if ! { chown "$uid:$uid" "$f" && chmod 0400 "$f"; }; then die "could not set the owner or mode of $f"; fi
    return 0
  fi
  tmp="$f.tmp.$$"
  # Keyryx reads exactly 64 hex characters (its KEYRYX_ROOT_KEY_FILE check), so
  # 32 random bytes are written as hex, with no newline.
  ( umask 077; head -c 32 /dev/urandom | od -An -v -tx1 | tr -d ' \n' >"$tmp" ) || die "could not read 32 random bytes for $f"
  [ "$(wc -c <"$tmp" | tr -d ' ')" = 64 ] || { rm -f "$tmp"; die "the root key for $f came out short"; }
  if ! { chown "$uid:$uid" "$tmp" && chmod 0400 "$tmp" && mv -f "$tmp" "$f"; }; then die "could not put the root key in place at $f"; fi
  note "keyryx root key written at $f (32 bytes, 0400, uid $uid; its contents are never shown)"
}

# record-signer: begin
# CLAUDE.md invariant 62. The record seal signs its sealed roots through this box's keyryx,
# presenting a consumer credential. The custody holds only the credential's sha256 digest,
# in keyryx's key_digest form, never the credential; the seal holds the credential, read
# only. It is minted once, kept across re-runs, and never printed.
record_seal_key_prepare() { # POLICY: fills the record-seal consumer's digest in keyryx's policy
  local dir key digest tmp
  dir="$(dirname "$1")"
  key="$dir/record-seal.key"
  if [ ! -s "$key" ]; then
    tmp="$key.tmp.$$"
    ( umask 077; printf '%s' "$(gen 48)" >"$tmp" ) || { rm -f "$tmp"; die "could not mint the record seal's credential"; }
    mv -f "$tmp" "$key" || die "could not put the record seal's credential in place"
  fi
  { chown 10001:10001 "$key" && chmod 0400 "$key"; } || die "could not give the record seal's credential to its uid (10001), mode 0400"
  digest="$(openssl dgst -sha256 -hex <"$key" | sed 's/^.*= //')"
  [ "${#digest}" = 64 ] || die "could not compute the record seal credential's digest"
  tmp="$1.tmp.$$"
  { sed "s/__RECORD_SEAL_DIGEST__/sha256:$digest/" "$1" >"$tmp" && chmod 0444 "$tmp" && mv -f "$tmp" "$1"; } \
    || die "could not write the record seal's digest into $1"
}
# record-signer: end

# keyryx-prepare: begin
keyryx_prepare() { # [DIR]: where, when it is not custody's own place
  local kdir="${1:-$STACK_DIR/keyryx}" policy_before=""
  mkdir -p "$kdir/sock" || die "could not create $kdir/sock"
  # Set, not inherited: custody (uid 20101) goes through it, and a box made under a closed umask is healed here.
  chmod 0755 "$kdir/sock" || die "could not set the mode of $kdir/sock"
  [ ! -f "$kdir/policy.json" ] || policy_before="$(cat "$kdir/policy.json")"
  chmod 0700 "$kdir" || die "could not set the mode of $kdir"
  keyryx_root_key "$kdir/root.key" 20101
  keyryx_root_key "$kdir/witness-root.key" 20100
  # The policy: which keys exist, which consumer may use which, and how each
  # consumer is recognised (its socket). Fixed text, rewritten each run, 0444:
  # it holds no secret, and custody reads it as its own uid.
  ( umask 022; cat >"$kdir/policy.json.tmp" <<'POLICY' ) || die "could not write $kdir/policy.json"
{
  "version": 1,
  "keys": [
    {"name": "wardryx-approval", "alg": "ES256"},
    {"name": "trailryx-root", "alg": "ES384"},
    {"name": "vouchryx", "alg": "ES256", "mode": "delegated",
     "max_lifetime": "72h", "overlap": "10m"}
  ],
  "consumers": [
    {"name": "wardryx", "auth": {"socket": "wardryx"},
     "grants": {"wardryx-approval": ["sign"]}},
    {"name": "vouchryx", "auth": {"socket": "vouchryx"},
     "grants": {"vouchryx": ["delegate"]}},
    {"name": "record-seal", "auth": {"key_digest": "__RECORD_SEAL_DIGEST__"},
     "grants": {"trailryx-root": ["sign"]}}
  ]
}
POLICY
  mv -f "$kdir/policy.json.tmp" "$kdir/policy.json" || die "could not put $kdir/policy.json in place"
  chmod 0444 "$kdir/policy.json" || die "could not set the mode of $kdir/policy.json"
  # The seal's bearer credential, and the digest of it that the custody checks (invariant 62).
  record_seal_key_prepare "$kdir/policy.json"
  # Custody reads its policy at start, and `up` compares no mounted file, so a policy this run changed
  # takes effect only through keyryx_up. A first install has nothing running to restart.
  KEYRYX_POLICY_CHANGED=0
  [ -z "$policy_before" ] || [ "$policy_before" = "$(cat "$kdir/policy.json")" ] || KEYRYX_POLICY_CHANGED=1
  # One directory per consumer socket. Keyryx refuses a directory open to
  # other users, so each is owned by custody and entered only through a group
  # that is the consumer's own: the wardryx and vouchryx containers join theirs
  # with group_add, and record-seal's joins when its signer is wired. The bus
  # group (10001) is never given one of these, or any bus reader could speak as
  # a consumer over its socket (CLAUDE.md invariant 42).
  local name gid
  for name in wardryx:20001 vouchryx:20002 record-seal:30001; do
    gid="${name#*:}"; name="${name%:*}"
    mkdir -p "$kdir/sock/$name" || die "could not create $kdir/sock/$name"
    if ! { chown "20101:$gid" "$kdir/sock/$name" && chmod 0750 "$kdir/sock/$name"; }; then
      die "could not set the owner or mode of $kdir/sock/$name"
    fi
  done
  # The bus's own stream for the custody's alerts is pre-created by init-volumes;
  # nothing here touches the bus.
}
# keyryx-prepare: end

# secrets: begin
# Every secret this installer makes has a rotation class, and `secrets rotate` and `keys rekey` go by it (CLAUDE.md
# invariant 100). @decided 2026-12-29 (paraphrased): after a compromise the old keys are moved aside and never deleted.
#
#   internal  every place that holds the value is on this box, so the command changes all of them
#   minted    the same while the gateway's client keys are the installer's own; external on a box with its own keys file
#   external  somebody outside this box holds the other end, so the command says what to do and where
#   custody   a root of keyryx custody or of its witness: ./install.sh keys rekey
#
# A rotation is prepared whole, then swapped, then carried to the planes. Until the journal says `ready` nothing on
# the box has changed. The new values wait in a directory of root's beside the old ones, so a run that comes back
# knows both: .env changes in one rename for every name at once, each key file in one rename, and what a plane runs
# with is read from the plane. At the end each old value is shown to its plane, which must refuse it.
#
# NAME|CLASS|ends in .env, the first one is asked for the value|file under the stack's directory that holds it too
SECRETS_TABLE='POLICY_DB_PASSWORD|internal|POLICY_DB_PASSWORD POLICY_DB_DSN|
APPROVAL_SECRET|internal|APPROVAL_SECRET|
CLOUD_ADMIN|internal|CLOUD_ADMIN CLOUD_KEYS|
WARDRYX_ADMIN|internal|WARDRYX_ADMIN WARDRYX_KEYS|
WARDRYX_GATEWAY|internal|WARDRYX_GATEWAY WARDRYX_KEYS SCOPYX_WARDRYX_KEY|
GATEWAY_ADMIN|internal|GATEWAY_ADMIN|
GATEWAY_DECLASSIFY_KEY|internal|GATEWAY_DECLASSIFY_KEY|
SCOPYX_KEYS|internal|SCOPYX_KEYS|
TYPRYX_KEYS|internal|TYPRYX_KEYS TOKENFUSE_MCP_SECRETS|
VOUCHRYX_REVOKE_KEYS|internal|VOUCHRYX_REVOKE_KEYS|
CONSOLE_REVOKE_KEY|internal|CONSOLE_REVOKE_KEY|console-revoke/revoke.key
CLOSURE_SECRET|internal|CLOSURE_SECRET|closure/secret
TOKENFUSE_MCP_KEYS|minted|TOKENFUSE_MCP_KEYS GATEWAY_CLIENT_KEYS|
DRILLS_BROKER_KEY|minted|TOKENFUSE_MCP_KEYS GATEWAY_CLIENT_KEYS|drills/broker.key
GENARYX_COPILOT_FUSE_KEY|minted|GENARYX_COPILOT_FUSE_KEY GATEWAY_CLIENT_KEYS|
GATEWAY_DRILLS_KEY|minted|GATEWAY_DRILLS_KEY GATEWAY_CLIENT_KEYS|
GATEWAY_COSTCREW_KEY|minted|GATEWAY_COSTCREW_KEY GATEWAY_CLIENT_KEYS|
GATEWAY_BROKER_KEY|minted|GATEWAY_BROKER_KEY GATEWAY_CLIENT_KEYS|broker/key
RECORD_SEAL_KEY|internal||keyryx/record-seal.key
APPROVER_KEY|internal||approver/approver.pem
PREVIEW_KEY|internal|WARDRYX_PREVIEW_RECIPIENT|preview/preview.key
GATEWAY_AGENT_KEY|external|GATEWAY_AGENT_KEY|agent-key
GATEWAY_AGENT_KEYS|external|GATEWAY_AGENT_KEYS|
AGENT_ENROLMENT|external||agent-token.key
CONSOLE_LOGIN|external||console-password
FIRST_DEVICE|external||
VOUCHRYX_FILE_KEY|external||delegation/signing.pem
DEMO_ISSUER_KEY|external||delegation/idp.pem
TUNNEL_SERVER_KEY|external||
TLS_KEYS|external||
FINOPS_SESSION_KEY|external||
UPSTREAM_KEYS|external|GATEWAY_UPSTREAM_KEY_FILE OPENAI_DOOR_UPSTREAM_KEY_FILE|upstream
TYPED_PROVIDER_KEYS|external|TYPRYX_JEV_KEY_FILE TYPRYX_OPENAI_KEY_FILE|typed
OPENAI_DOOR_CLIENT_KEYS|external|OPENAI_DOOR_CLIENT_KEYS|
VOUCHRYX_KEYRYX_CREDENTIAL|external|VOUCHRYX_KEYRYX_CREDENTIAL_FILE|
SMTP_PASS|external|SMTP_PASS|
CLOUDFLARE_API_TOKEN|external|CLOUDFLARE_API_TOKEN|
SCOPYX_EXTERNAL_KEY|external|SCOPYX_EXTERNAL_KEY|
CUSTODY_ROOT|custody||keyryx/root.key
WITNESS_ROOT|custody||keyryx/witness-root.key'
# What to do about one whose other end is not on this box. Two lines at most: they are read in a bad hour.
secrets_advice() { # NAME
  if [ "$(secrets_row "$1" 2)" = minted ]; then
    echo "this box's client keys come from your own keys file: change this key's line there and in .env, and run ./install.sh with CLIENT_KEYS_FILE and IDENTITY_MAP_FILE"
    return 0
  fi
  case "$1" in
    GATEWAY_AGENT_KEY) echo "delete the line GATEWAY_AGENT_KEY from .env, run ./install.sh, and give the operator's agent the new key from $STACK_DIR/agent-key" ;;
    GATEWAY_AGENT_KEYS) echo "delete the line GATEWAY_AGENT_KEYS from .env, run ./install.sh with the same AGENT_NAMES, and give each agent its new key from $STACK_DIR/agent-keys/" ;;
    AGENT_ENROLMENT) echo "move $STACK_DIR/agent-token.key away, run ./install.sh, and give the enrolled agent the new secret from that file" ;;
    CONSOLE_LOGIN) echo "set a new password for the console as docs/after-a-compromise.md says, and enrol each person's passkey again if the console's volume could be read" ;;
    FIRST_DEVICE) echo "in the console, revoke each WireGuard device and issue it again; its config is a private key that lives on the person's phone or laptop" ;;
    TUNNEL_SERVER_KEY) echo "the tunnel's own private key is in the volume agent-stack_wgstate, where the wg container made it, and a copy of that volume is enough to answer as this box. A new one ends the config of every device: docs/after-a-compromise.md says how" ;;
    TLS_KEYS) echo "the TLS keys of the console's name and the ACME account key are in the volume agent-stack_caddydata, where Caddy made them. Revoke the certificate at the authority and let Caddy take a new one: docs/after-a-compromise.md says how" ;;
    FINOPS_SESSION_KEY) echo "only where you run the FinOps console: it signs its sessions with .session-secret in its own volume, and whoever has that can sign in as anybody. docs/after-a-compromise.md says what to do" ;;
    VOUCHRYX_FILE_KEY) echo "used only with VOUCHRYX_SIGNER=file: move $STACK_DIR/delegation/signing.pem away and run ./install.sh with WITH_DELEGATION=1; each peer site that pins your key set needs the new one" ;;
    DEMO_ISSUER_KEY) echo "the demo identity provider's key: move $STACK_DIR/delegation/idp.pem away and run ./install.sh as it was installed; tokens it signed before are refused" ;;
    UPSTREAM_KEYS) echo "make a new key at the model provider, delete the old one there, and give the new file to ./install.sh the way the first one was given (docs/install.md)" ;;
    TYPED_PROVIDER_KEYS) echo "the keys the typed judge calls its model with, in $STACK_DIR/typed: make a new one at each provider, delete the old one there, and give the new file to ./install.sh the way the first one was given" ;;
    OPENAI_DOOR_CLIENT_KEYS) echo "the second door's client keys come from your own keys file: change every line there, run ./install.sh with OPENAI_DOOR_CLIENT_KEYS_FILE and OPENAI_DOOR_IDENTITY_MAP_FILE, and give each client its new key" ;;
    VOUCHRYX_KEYRYX_CREDENTIAL) echo "the credential vouchryx shows a custody that is not on this box: make a new one there, take the old one off its policy, and put the new one in the file VOUCHRYX_KEYRYX_CREDENTIAL_FILE names" ;;
    SMTP_PASS) echo "change it at the mail provider, write it into SMTP_PASS in .env, and run ./install.sh" ;;
    CLOUDFLARE_API_TOKEN) echo "roll the token at Cloudflare, write it into .env, and run ./install.sh" ;;
    SCOPYX_EXTERNAL_KEY) echo "make a new key at the fetching service, write it into .env, and run ./install.sh" ;;
    *) return 1 ;;
  esac
}
SECRETS_JOURNAL="$STACK_DIR/.secrets-history"
SECRETS_INTENT="^($KEYS_TIME) intent id=([1-9][0-9]{0,8}) op=(rotate|rekey) stamp=([0-9]{8}T[0-9]{6}Z) names=([A-Z_]+(,[A-Z_]+)*|-) kids=($KEYS_KID(,$KEYS_KID)*|-) head=([0-9]+|-) why=\"([^\"]*)\"\$"
SECRETS_AFTER="^($KEYS_TIME) (ready|swapped|saved|revoked|stopped|moved|emptied|rooted|pinned|started|good|dropped) id=([1-9][0-9]{0,8})\$"

# ---- the table and the values ----
secrets_row() { awk -F'|' -v n="$1" -v c="$2" '$1 == n { print $c }' <<<"$SECRETS_TABLE"; } # NAME COLUMN
secrets_class() { # NAME: internal, external or custody, as it is on this box
  local class
  class="$(secrets_row "$1" 2)"
  if [ "$class" = minted ]; then
    class=external
    [ "$(tool_hold_env_get GATEWAY_IDENTITY_MINTED)" != 1 ] || class=internal
  fi
  printf '%s' "$class"
}
# The values this installer made for a name, one a line, and none of the entries an operator added to the same list.
secrets_values() { # NAME
  local item all vault
  local -a items
  case "$1" in
    SCOPYX_KEYS)
      # The door's own key, and the key of each agent that lies in the broker's vault.
      all="$(tool_hold_env_get SCOPYX_KEYS)"
      vault=",$(tool_hold_env_get TOKENFUSE_MCP_SECRETS),"
      IFS=, read -r -a items <<<"$all"
      for item in ${items[@]+"${items[@]}"}; do
        case "$item" in
          *=agent://local.invalid/default-agent) printf '%s\n' "${item%%=*}" ;;
          *) case "$vault" in *"=${item%%=*},"*) printf '%s\n' "${item%%=*}" ;; esac ;;
        esac
      done ;;
    TYPRYX_KEYS) all="$(tool_hold_env_get TYPRYX_KEYS)"; printf '%s\n' "${all%%=*}" ;;
    VOUCHRYX_REVOKE_KEYS) all="$(tool_hold_env_get VOUCHRYX_REVOKE_KEYS)"; printf '%s\n' "${all%%,*}" ;;
    TOKENFUSE_MCP_KEYS|DRILLS_BROKER_KEY)
      all=stack-single
      [ "$1" = TOKENFUSE_MCP_KEYS ] || all="drills-broker"
      IFS=, read -r -a items <<<"$(tool_hold_env_get TOKENFUSE_MCP_KEYS)"
      for item in ${items[@]+"${items[@]}"}; do case "$item" in *":$all") printf '%s\n' "${item%":$all"}" ;; esac; done ;;
    RECORD_SEAL_KEY|APPROVER_KEY) ;; # a file and no line of .env
    *) all="$(secrets_row "$1" 3)"; tool_hold_env_get "${all%% *}"; echo ;;
  esac | sed '/^$/d'
}
secrets_holds() { # TEXT VALUE: VALUE stands in TEXT, and is no part of a longer word
  local LC_ALL=C rest="$1" before="" b a
  while [ "${rest#*"$2"}" != "$rest" ]; do
    before="${rest%%"$2"*}" rest="${rest#*"$2"}"
    b="${before: -1}" a="${rest:0:1}"
    case "$b$a" in *[A-Za-z0-9_-]*) ;; *) return 0 ;; esac
  done
  return 1
}
# In this shell alone: a value on the argument list of sed or awk is there for every user of the box to read.
secrets_swapped() { # TEXT, for the pairs in SECRETS_OLD and SECRETS_NEW: sets SECRETS_TEXT
  local LC_ALL=C rest="$1" out i b a before
  for i in "${!SECRETS_OLD[@]}"; do
    out=""
    while [ "${rest#*"${SECRETS_OLD[i]}"}" != "$rest" ]; do
      before="${rest%%"${SECRETS_OLD[i]}"*}" rest="${rest#*"${SECRETS_OLD[i]}"}"
      b="${out: -1}"
      [ -z "$before" ] || b="${before: -1}"
      a="${rest:0:1}"
      case "$b$a" in
        *[A-Za-z0-9_-]*) out="$out$before${SECRETS_OLD[i]}" ;;
        *) out="$out$before${SECRETS_NEW[i]}" ;;
      esac
    done
    rest="$out$rest"
  done
  SECRETS_TEXT="$rest"
}
secrets_faults() { # NAME: why its ends do not hold one value, or nothing. It names lines and files, never a value
  local v end file line
  file="$(secrets_row "$1" 4)"
  while IFS= read -r v; do
    [ -n "$v" ] || continue
    if [ "${#v}" -lt 12 ]; then echo "the value is shorter than 12 characters, so it cannot be told from other text in .env"; return 0; fi
    for end in $(secrets_row "$1" 3); do
      line="$(tool_hold_env_get "$end")"
      # An end a box does not have, the client keys before the first run that mints them say, holds nothing to differ.
      if [ -n "$line" ] && ! secrets_holds "$line" "$v"; then echo "$end in .env does not hold it"; fi
    done
    case "$1" in PREVIEW_KEY) continue ;; esac
    if [ -n "$file" ] && [ -e "$STACK_DIR/$file" ] && [ "$(cat "$STACK_DIR/$file" 2>/dev/null)" != "$v" ]; then echo "$file does not hold it"; fi
  done <<<"$(secrets_values "$1")"
}
secrets_there() { # NAME: whether this box has it at all
  local end
  # Made by a container, in a volume, so nothing in .env or this directory says whether it is there.
  case "$1" in UPSTREAM_KEYS|FIRST_DEVICE|TUNNEL_SERVER_KEY|TLS_KEYS|FINOPS_SESSION_KEY) return 0 ;; esac
  [ -n "$(secrets_values "$1")" ] && return 0
  if [ "$(secrets_class "$1")" = external ]; then
    for end in $(secrets_row "$1" 3); do [ -z "$(tool_hold_env_get "$end")" ] || return 0; done
    [ ! -d "$STACK_DIR/$(secrets_row "$1" 4)" ] || return 1
  fi
  [ -n "$(secrets_row "$1" 4)" ] && [ -s "$STACK_DIR/$(secrets_row "$1" 4)" ]
}
# The entries somebody added by hand to a list the installer began. A rotation leaves them, because their other end is
# not known here, so each is named: by its label, and by its place where it has none that is surely no part of a key.
secrets_added() {
  local name list item key label n known
  local -a items
  known="$(while IFS='|' read -r name _; do secrets_values "$name"; done <<<"$SECRETS_TABLE")"
  for list in SCOPYX_KEYS TYPRYX_KEYS TOKENFUSE_MCP_KEYS TOKENFUSE_MCP_SECRETS VOUCHRYX_REVOKE_KEYS CLOUD_KEYS WARDRYX_KEYS GATEWAY_CLIENT_KEYS; do
    n=0
    IFS=, read -r -a items <<<"$(tool_hold_env_get "$list")"
    for item in ${items[@]+"${items[@]}"}; do
      n=$((n + 1)) label="entry $n" key="$item"
      [ -n "$item" ] || continue
      case "$list" in
        SCOPYX_KEYS|TYPRYX_KEYS) key="${item%=agent://*}"; [[ ! "$item" =~ =(agent://[A-Za-z0-9._/-]+)$ ]] || label="${BASH_REMATCH[1]}" ;;
        TOKENFUSE_MCP_SECRETS) key="${item#*=}"; [[ ! "$item" =~ ^([a-z][a-z0-9_]{0,40})=. ]] || label="${BASH_REMATCH[1]}" ;;
        TOKENFUSE_MCP_KEYS|GATEWAY_CLIENT_KEYS) key="${item%:*}"; [[ ! "$item" =~ ^[^:]+:([A-Za-z0-9._-]+)$ ]] || label="${BASH_REMATCH[1]}" ;;
        CLOUD_KEYS|WARDRYX_KEYS) key="${item%%:*}"; [[ ! "$item" =~ ^[^:]+:([A-Za-z0-9._-]+:[a-z]+)$ ]] || label="${BASH_REMATCH[1]}" ;;
      esac
      if [ -n "$key" ] && secrets_holds "$known" "$key"; then continue; fi
      printf '%s: %s\n' "$list" "$label"
    done
  done
}
secrets_internal() { # the names a rotation of the whole class takes on this box
  local name
  while IFS='|' read -r name _; do
    [ "$(secrets_class "$name")" = internal ] && secrets_there "$name" && printf '%s\n' "$name"
  done <<<"$SECRETS_TABLE"
  return 0
}

# ---- the journal, by the rules of the other one ----
secrets_mark() { # MARK ID
  local before
  before="$(cat "$SECRETS_JOURNAL")" || return 1
  printf '%s\n%s %s\n' "$before" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1 id=$2" | keys_replace "$SECRETS_JOURNAL" || return 1
  SECRETS_MARKS="$SECRETS_MARKS$2:$1 "
}
secrets_marked() { case "$SECRETS_MARKS" in *" $2:$1 "*) ;; *) return 1 ;; esac; } # MARK ID
secrets_must_mark() { secrets_mark "$1" "$2" || secrets_stop "$SECRETS_JOURNAL cannot be written. Is the disk full?"; }
# Sets SECRETS_OPEN, the ids with no end, SECRETS_LAST, SECRETS_MARKS and an entry of each SECRETS_I_ array per id.
secrets_journal_scan() {
  local n=0 line id LC_ALL=C
  SECRETS_OPEN=() SECRETS_LAST=0 SECRETS_MARKS=" " SECRETS_BAD=""
  SECRETS_I_WHEN=() SECRETS_I_OP=() SECRETS_I_STAMP=() SECRETS_I_NAMES=() SECRETS_I_KIDS=() SECRETS_I_SWAPPED=()
  if [ ! -e "$SECRETS_JOURNAL" ] && [ ! -L "$SECRETS_JOURNAL" ]; then return 0; fi
  if [ -L "$SECRETS_JOURNAL" ] || [ ! -f "$SECRETS_JOURNAL" ] || [ ! -r "$SECRETS_JOURNAL" ]; then
    SECRETS_BAD="$SECRETS_JOURNAL is not a plain file this user can read, so an unfinished rotation would not be seen."
    return 1
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    if [[ "$line" =~ $SECRETS_INTENT ]] && [ "${BASH_REMATCH[2]}" -gt "$SECRETS_LAST" ]; then
      id="${BASH_REMATCH[2]}"
      SECRETS_LAST="$id"
      SECRETS_OPEN+=("$id")
      SECRETS_I_WHEN[id]="${BASH_REMATCH[1]}" SECRETS_I_OP[id]="${BASH_REMATCH[3]}" SECRETS_I_STAMP[id]="${BASH_REMATCH[4]}"
      SECRETS_I_NAMES[id]="${BASH_REMATCH[5]}" SECRETS_I_KIDS[id]="${BASH_REMATCH[7]}"
    elif [[ "$line" =~ $SECRETS_AFTER ]] && [ -n "${SECRETS_I_OP[${BASH_REMATCH[3]}]:-}" ]; then
      id="${BASH_REMATCH[3]}"
      SECRETS_MARKS="$SECRETS_MARKS$id:${BASH_REMATCH[2]} "
      if [ "${BASH_REMATCH[2]}" = swapped ]; then SECRETS_I_SWAPPED[id]="${BASH_REMATCH[1]}"; fi
      case "${BASH_REMATCH[2]}" in good|dropped) secrets_close "$id" ;; esac
    else
      SECRETS_BAD="line $n of $SECRETS_JOURNAL cannot be read, so an unfinished rotation could be missed. Correct or remove that line by hand."
      return 1
    fi
  done <"$SECRETS_JOURNAL"
}
secrets_close() { # ID
  local id
  local -a still=()
  for id in ${SECRETS_OPEN[@]+"${SECRETS_OPEN[@]}"}; do [ "$id" = "$1" ] || still+=("$id"); done
  SECRETS_OPEN=(${still[@]+"${still[@]}"})
}
secrets_said() { # ID
  if [ "${SECRETS_I_OP[$1]}" = rekey ]; then printf 'the rekey of custody'; else printf 'the rotation of %s' "${SECRETS_I_NAMES[$1]//,/, }"; fi
}
secrets_unfinished() { # for an install and for status
  local id
  if ! secrets_journal_scan; then printf '   secrets: %s\n' "$SECRETS_BAD"; return 0; fi
  for id in ${SECRETS_OPEN[@]+"${SECRETS_OPEN[@]}"}; do
    printf '   secrets: NOT FINISHED: %s, started %s. One end can be new and the other old. Finish it: ./install.sh secrets resume\n' "$(secrets_said "$id")" "${SECRETS_I_WHEN[id]}"
    if [ "${SECRETS_I_OP[id]}" = rekey ] && ! secrets_marked emptied "$id"; then rekey_undo_words "$id"; echo; fi
  done
}
# An install starts custody and every plane. Between two ends of a rotation, or with custody's state half moved, that
# would start a new custody over the old one's volume.
secrets_over=""
secrets_install_guard() {
  local id
  secrets_journal_scan || die "$SECRETS_BAD Nothing was changed."
  secrets_tidy
  [ "${#SECRETS_OPEN[@]}" -gt 0 ] || return 0
  id="${SECRETS_OPEN[0]}"
  # A rotation whose new values are all in .env is carried by an install as well, and a plane that keeps it from ending
  # can need just that. Half of a rekey is no box to install over.
  if [ "${#SECRETS_OPEN[@]}" = 1 ] && [ "${SECRETS_I_OP[id]}" = rotate ] && secrets_marked swapped "$id"; then
    if [ -z "${SECRETS_UNFINISHED_OK:-}" ]; then
      die "$(secrets_said "$id"), started ${SECRETS_I_WHEN[id]}, is not finished. Finish it first: ./install.sh secrets resume. If it cannot end before an install puts a plane right, give the reason: SECRETS_UNFINISHED_OK='why' ./install.sh. Nothing was changed."
    fi
    rollback_reason_ok "$SECRETS_UNFINISHED_OK" || die "SECRETS_UNFINISHED_OK needs a written reason, one line of at most 300 characters with no quote or backslash. Nothing was changed."
    secrets_over="$SECRETS_UNFINISHED_OK" # for the attempt line of the install journal
    note "the install goes on over $(secrets_said "$id"), which is not finished: $SECRETS_UNFINISHED_OK. Run ./install.sh secrets resume after it"
    return 0
  fi
  die "$(secrets_said "${SECRETS_OPEN[0]}"), started ${SECRETS_I_WHEN[${SECRETS_OPEN[0]}]}, is not finished, and an install in the middle of it would start planes that do not know each other. Finish it first: ./install.sh secrets resume. Nothing was changed."
}
secrets_stop() { # WHY: it stays open
  local undo="" id="${SECRETS_PREPARING:-}" why
  if [ -n "$id" ]; then
    # Nothing on the box has changed yet, so there is nothing to finish. Unwritten, the mark leaves it open, and a
    # resume prepares it again.
    SECRETS_PREPARING=""
    if secrets_mark dropped "$id"; then
      rm -rf "$STACK_DIR/secrets.retired-${SECRETS_I_STAMP[id]}"
      [ -n "${SECRETS_REKEY:-}" ] || die "$1 Nothing was changed."
    fi
  fi
  # A plane can need another at its start or to answer, and one that is stopped is nowhere else in the message.
  why="$(awk 'NF && $1 !~ /init/ { print $1 }' <<<"${SECRETS_SLEEPS:-}" | sort -u | paste -sd' ' -)"
  [ -z "$why" ] || why="
   Stopped on this box, which another plane can need: $why. Start it with docker start and resume."
  if [ -n "${SECRETS_REKEY:-}" ] && ! secrets_marked emptied "$SECRETS_REKEY"; then undo="$(rekey_undo_words "$SECRETS_REKEY")"; fi
  die "$1$why
   It is not finished and stays open in $SECRETS_JOURNAL. When that is put right:
     ./install.sh secrets resume$undo"
}
secrets_no_start() { # WHY: a change is not begun. Inside a rekey much has been changed by then
  if [ -n "${SECRETS_REKEY:-}" ]; then secrets_stop "$1"; else die "$1 Nothing was changed."; fi
}
secrets_begin() { # OP NAMES KIDS HEAD WHY: sets SECRETS_LAST
  local id=$((SECRETS_LAST + 1)) stamp before="" left=5
  # A directory of its own for each change: a second one in the same second waits for the next.
  while :; do
    stamp="$(date -u +%Y%m%dT%H%M%SZ)"
    [ -e "$STACK_DIR/keyryx.retired-$stamp" ] || [ -L "$STACK_DIR/keyryx.retired-$stamp" ] || [ -e "$STACK_DIR/secrets.retired-$stamp" ] || [ -L "$STACK_DIR/secrets.retired-$stamp" ] || break
    left=$((left - 1))
    [ "$left" -gt 0 ] || secrets_no_start "$STACK_DIR/keyryx.retired-$stamp or secrets.retired-$stamp is there already, and what is moved aside goes into a directory of its own."
    sleep 1
  done
  keys_replace "$STACK_DIR/.keys-room" <"$STACK_DIR/.env" \
    || { rm -f "$STACK_DIR/.keys-room"; secrets_no_start "$STACK_DIR has no room for a new copy of .env, and a change that starts must be able to end."; }
  rm -f "$STACK_DIR/.keys-room"
  if [ -e "$SECRETS_JOURNAL" ]; then before="$(cat "$SECRETS_JOURNAL")" || secrets_no_start "$SECRETS_JOURNAL cannot be read."; fi
  printf '%s%s intent id=%s op=%s stamp=%s names=%s kids=%s head=%s why="%s"\n' "${before:+$before$'\n'}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$id" "$1" "$stamp" "$2" "$3" "$4" "$5" \
    | keys_replace "$SECRETS_JOURNAL" || secrets_no_start "$SECRETS_JOURNAL cannot be written."
  chmod 0640 "$SECRETS_JOURNAL" || die "could not set the mode of $SECRETS_JOURNAL. Run ./install.sh secrets resume."
  secrets_journal_scan || die "$SECRETS_BAD"
}
secrets_dir() { # DIR: root's own, 0700, and never one that somebody put a link in the place of
  if [ -L "$1" ] || { [ -e "$1" ] && [ ! -d "$1" ]; }; then secrets_stop "$1 is a link or no directory, and secrets are not written through one. Remove it."; fi
  { { [ -d "$1" ] || mkdir -m 0700 "$1"; } && chown 0:0 "$1" && chmod 0700 "$1"; } || secrets_stop "could not make $1. Is the disk full?"
}

# ---- what runs ----
# Every container of this stack that runs, by compose's own name for it. A one-off, a drill say, is not one of them.
# A stopped one is listed as well: `docker start` brings it back with the environment it was made with.
secrets_running() { # sets SECRETS_RUNS and SECRETS_SLEEPS, a line for each: SERVICE ID
  local left=12 out
  while ! out="$(docker ps -a --filter label=com.docker.compose.project=agent-stack --filter label=com.docker.compose.oneoff=False --format '{{.Label "com.docker.compose.service"}} {{.ID}} {{.State}}' 2>/dev/null)"; do
    left=$((left - 1))
    [ "$left" -gt 0 ] || secrets_stop "Docker did not say what runs, so a plane could keep an old value unseen. Look at: systemctl status docker"
    sleep 5
  done
  SECRETS_SLEEPS="$(awk '$3 ~ /^(exited|created|dead)$/ { print $1, $2 }' <<<"$out")"
  SECRETS_RUNS="$(awk 'NF && $3 !~ /^(exited|created|dead)$/ { print $1, $2 }' <<<"$out")"
}
secrets_runs() { grep -q "^$1 " <<<"$SECRETS_RUNS"; } # SERVICE
secrets_stale() { # sets SECRETS_STALE and SECRETS_ASLEEP, the services that run, or are stopped, with an old value in their environment
  secrets_running
  secrets_holders "$SECRETS_RUNS"
  SECRETS_STALE="$SECRETS_HOLDERS"
  secrets_holders "$SECRETS_SLEEPS"
  SECRETS_ASLEEP="$SECRETS_HOLDERS"
}
secrets_holders() { # LINES of SERVICE ID: sets SECRETS_HOLDERS
  local svc cid env old left
  SECRETS_HOLDERS=""
  while read -r svc cid; do
    [ -n "$svc" ] || continue
    left=12
    while ! env="$(docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$cid" 2>/dev/null)" || [ -z "$env" ]; do
      left=$((left - 1))
      [ "$left" -gt 0 ] || secrets_stop "Docker did not show what $svc was made with, so it can still hold an old value. Look at: docker ps -a"
      sleep 5
    done
    for old in ${SECRETS_OLD[@]+"${SECRETS_OLD[@]}"}; do
      if secrets_holds "$env" "$old"; then SECRETS_HOLDERS="${SECRETS_HOLDERS:+$SECRETS_HOLDERS }$svc"; break; fi
    done
  done <<<"$1"
}
# A stopped container is made again and stays stopped. Its volumes are not touched.
secrets_asleep() {
  local p svc
  local -a profiles=()
  for p in $PROFILES_INSTALLED $PROFILES_OPERATOR; do profiles+=(--profile "$p"); done
  for svc in $SECRETS_ASLEEP; do
    "${COMPOSE[@]}" "${profiles[@]}" up --no-start --no-deps "$svc" >/dev/null 2>&1 </dev/null \
      || secrets_stop "$svc is stopped and holds an old value, and compose could not make its container again. To see why: cd $STACK_DIR && ${COMPOSE[*]} up --no-start --no-deps $svc. If it is not needed: docker rm agent-stack-$svc-1"
    note "$svc is stopped. Its container was made again with the new values, and not started"
  done
}
# What `docker compose run` left behind is no service, so nothing makes it again. The value opens nothing any more, and
# Docker still shows it to everybody who may ask.
secrets_oneoffs() {
  local left=12 out name
  while ! out="$(docker ps -a --filter label=com.docker.compose.project=agent-stack --filter label=com.docker.compose.oneoff=True --format '{{.Names}} {{.ID}}' 2>/dev/null)"; do
    left=$((left - 1))
    [ "$left" -gt 0 ] || secrets_stop "Docker did not say what docker compose run left here. Look at: systemctl status docker"
    sleep 5
  done
  secrets_holders "$out"
  for name in $SECRETS_HOLDERS; do note "$name was left by docker compose run and was made with an old value, which no plane takes. Remove it: docker rm $name"; done
}
# The image of a service that has a container here, running or stopped.
secrets_image() { # SERVICE
  local cid
  cid="$(docker ps -aq --filter label=com.docker.compose.project=agent-stack --filter label=com.docker.compose.oneoff=False --filter "label=com.docker.compose.service=$1" 2>/dev/null)" || return 1
  [ -n "$cid" ] || return 1
  docker inspect -f '{{.Config.Image}}' "${cid%%$'\n'*}" 2>/dev/null
}
# compose takes a variable of the shell before a line of .env, and this shell has read .env.
secrets_env_private() {
  local name
  while IFS= read -r name; do
    # shellcheck disable=SC2163  # the name in the variable is the one meant
    export -n "$name"
  done <<<"$(sed -nE 's/^[[:space:]]*(export[[:space:]]+)?([A-Za-z_][A-Za-z0-9_]*)=.*/\2/p' "$STACK_DIR/.env")"
}
secrets_env_again() {
  secrets_env_private
  env_load "$STACK_DIR/.env" || secrets_stop "$STACK_DIR/.env was not read: $ENV_FAULTS."
  secrets_env_private
  gateway_probe_resolve
}
secrets_up() { # SERVICE...: made again by compose where .env says something else than the container
  local p
  local -a profiles=() up=(up -d --no-deps)
  [ "$#" -gt 0 ] || return 0
  for p in $PROFILES_INSTALLED $PROFILES_OPERATOR; do profiles+=(--profile "$p"); done
  "${COMPOSE[@]}" "${profiles[@]}" "${up[@]}" "$@" >/dev/null 2>&1 </dev/null \
    || secrets_stop "compose could not start $*. To see why: cd $STACK_DIR && ${COMPOSE[*]} ${up[*]} $1"
}
secrets_policy_loads() { # a wardryx that has to start again must be able to
  local rc=0
  [ -n "$(keys_container wardryx)" ] || return 0
  keys_policy_loads || rc=$?
  [ "$rc" != 1 ] || { SECRETS_WHY="wardryx has to start again, and it does not load policy.yaml, so every agent call would be refused. It said: ${POLICY_WHY%%$'\n'*}. Put policy.yaml right first"; return 1; }
  [ "$rc" = 0 ] || { SECRETS_WHY="wardryx has to start again, and Docker did not run its check of policy.yaml first. Look at: systemctl status docker"; return 1; }
}
# The held calls whose arguments a person can no longer be shown once the preview pair changes. False when wardryx did
# not say, which is never read as none.
secrets_pending() { # sets SECRETS_HELD, their ids
  local line id
  SECRETS_HELD=""
  [ -s "$STACK_DIR/preview/preview.key" ] || return 0
  tool_hold_request GET /v1/approvals
  [ "$TOOL_HOLD_STATUS" = 200 ] || return 1
  while IFS= read -r line; do
    case "$line" in *'"pending":true'*) ;; *) continue ;; esac
    # Counted whether or not its id can be shown: this text goes to root's terminal.
    id="$(tool_hold_field approval_id "$line")"
    [[ "$id" =~ ^[A-Za-z0-9._:-]{1,80}$ ]] || id="one-with-an-unreadable-id"
    SECRETS_HELD="${SECRETS_HELD:+$SECRETS_HELD }$id"
  done <<<"$TOOL_HOLD_BODY"
}
secrets_pending_said() {
  # shellcheck disable=SC2086  # one word each
  set -- $SECRETS_HELD
  if [ "$#" = 0 ]; then note "no held call waits for a person, so no preview is lost"; return 0; fi
  note "$# held call(s) wait for a person, and their arguments can no longer be shown after this. Refuse them, or let them lapse:"
  for _ in "$@"; do note "  $1"; shift; done
}

# ---- a rotation ----
# Everything new is made here, before anything on the box changes: a console that makes no key or a full disk stops
# the run with the box as it was.
secrets_prepare() { # ID
  local id="$1" dir new name v n line img got f
  dir="$STACK_DIR/secrets.retired-${SECRETS_I_STAMP[$1]}"
  new="$dir/new"
  SECRETS_PREPARING="$id"
  secrets_dir "$dir"
  rm -rf "$new" "$dir/values"
  secrets_dir "$new"
  # No glob of the caller's, and the file is private before its first byte.
  ( umask 077
    for name in ${SECRETS_I_NAMES[id]//,/ }; do
      case "$name" in PREVIEW_KEY) continue ;; esac
      while IFS= read -r v; do
        [ -n "$v" ] || continue
        n="${#v}"
        [ "$n" -ge 40 ] || n=40
        [ "$n" -le 64 ] || n=64
        printf '%s\t%s\t%s\n' "$name" "$v" "$(gen "$n")" || exit 1
      done <<<"$(secrets_values "$name")"
    done >"$dir/values" ) || secrets_stop "the new values could not be written to $dir. Is the disk full?"
  for name in ${SECRETS_I_NAMES[id]//,/ }; do
    f="$(secrets_row "$name" 4)"
    case "$name" in
      RECORD_SEAL_KEY)
        ( keyryx_prepare "$new/custody" ) >/dev/null || secrets_stop "the record seal's new credential could not be made."
        { mv -f "$new/custody/record-seal.key" "$new/record-seal.key" && mv -f "$new/custody/policy.json" "$new/policy.json" && rm -rf "$new/custody"; } \
          || secrets_stop "the record seal's new credential could not be put in $new."
        ;;
      APPROVER_KEY)
        ( umask 077; openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$new/approver.pem" ) >/dev/null 2>&1 || secrets_stop "openssl did not make the console's new approver key."
        { chown 10001:10001 "$new/approver.pem" && chmod 0600 "$new/approver.pem"; } || secrets_stop "the approver key could not be given to the console."
        if ! img="$(secrets_image console)" || [ -z "$img" ]; then secrets_stop "the console has no container here or Docker did not say, and it is the console that prints the public half of its approver key."; fi
        got="$(docker run --rm --network none --user 10001:10001 -v "$new/approver.pem:/run/approver.pem:ro" --entrypoint /usr/local/bin/genaryx-web "$img" approver-jwks --key-file /run/approver.pem 2>/dev/null)" || got=""
        grep -q '"kid"' <<<"$got" || secrets_stop "the console did not print the public half of its new approver key."
        { printf '%s\n' "$got" >"$new/approver-jwks.json" && chmod 0644 "$new/approver-jwks.json"; } || secrets_stop "$new cannot be written. Is the disk full?"
        ;;
      PREVIEW_KEY)
        if ! img="$(secrets_image console)" || [ -z "$img" ]; then secrets_stop "the console has no container here or Docker did not say, and it is the console that makes the preview pair."; fi
        { mkdir -m 0700 "$new/mint" && chown 10001:10001 "$new/mint"; } || secrets_stop "$new cannot be written. Is the disk full?"
        got="$(docker run --rm --network none --user 10001:10001 -v "$new/mint:/out" --entrypoint /usr/local/bin/genaryx-web "$img" preview-key --out /out/preview.key 2>/dev/null | head -1)" || got=""
        # Another uid wrote it: it is taken only as one plain file, and root copies its bytes into a file of its own.
        if ! [[ "$got" =~ ^hpke:647a:[A-Za-z0-9_-]+$ ]] || [ ! -f "$new/mint/preview.key" ] || [ -L "$new/mint/preview.key" ] \
          || [ "$(stat -c '%h' "$new/mint/preview.key" 2>/dev/null || stat -f '%l' "$new/mint/preview.key" 2>/dev/null)" != 1 ]; then
          secrets_stop "the console did not make a new preview pair."
        fi
        ( umask 077; head -c 8192 "$new/mint/preview.key" >"$new/preview.key" ) || secrets_stop "$new cannot be written. Is the disk full?"
        rm -rf "$new/mint"
        { [ "$(wc -l <"$new/preview.key" | tr -d ' ')" = 1 ] && grep -qE '^hpke-private:647a:[A-Za-z0-9_-]+$' "$new/preview.key"; } || secrets_stop "what the console wrote is no preview key."
        { chown 10001:10001 "$new/preview.key" && chmod 0400 "$new/preview.key" && printf '%s\n' "$got" >"$new/recipient" && chmod 0644 "$new/recipient"; } || secrets_stop "$new cannot be written. Is the disk full?"
        # The public half is a line of .env, so it moves with the rest of them.
        v="$(tool_hold_env_get WARDRYX_PREVIEW_RECIPIENT)"
        [ -z "$v" ] || ( umask 077; printf '%s\t%s\t%s\n' "$name" "$v" "$got" >>"$dir/values" ) || secrets_stop "$dir cannot be written. Is the disk full?"
        ;;
      *)
        if [ -z "$f" ] || [ ! -e "$STACK_DIR/$f" ]; then continue; fi
        line="$(awk -F'\t' -v n="$name" '$1 == n { print $3 }' "$dir/values")"
        ( umask 077; printf '%s' "$line" >"$new/$name" ) || secrets_stop "$new cannot be written. Is the disk full?"
        case "$name" in GATEWAY_BROKER_KEY) v=20012:10001 ;; DRILLS_BROKER_KEY) v=65532:10001 ;; *) v=10001:10001 ;; esac
        { chown "$v" "$new/$name" && chmod 0400 "$new/$name"; } || secrets_stop "$new/$name could not be given to the uid that reads it."
        ;;
    esac
  done
  sync
  secrets_must_mark ready "$id"
  SECRETS_PREPARING=""
}
secrets_load() { # ID: the pairs, from the file, into SECRETS_OLD, SECRETS_NEW and SECRETS_OF
  local name old new dir
  dir="$STACK_DIR/secrets.retired-${SECRETS_I_STAMP[$1]}"
  SECRETS_OLD=() SECRETS_NEW=() SECRETS_OF=()
  if [ ! -d "$dir" ] || [ -L "$dir" ] || [ ! -f "$dir/values" ] || [ -L "$dir/values" ]; then secrets_stop "$dir/values is gone, and it holds the new values of this rotation."; fi
  while IFS=$'\t' read -r name old new; do
    { [ -n "$old" ] && [ -n "$new" ]; } || secrets_stop "$dir/values cannot be read whole."
    SECRETS_OF+=("$name") SECRETS_OLD+=("$old") SECRETS_NEW+=("$new")
  done <"$dir/values"
}
secrets_place() { # ID FILE LIVE: puts new/FILE where LIVE is, and LIVE beside it as old/FILE; each step looks first
  local dir="$STACK_DIR/secrets.retired-${SECRETS_I_STAMP[$1]}"
  local live="$STACK_DIR/$3"
  [ -e "$dir/new/$2" ] || return 0
  if [ -L "${live%/*}" ]; then secrets_stop "${live%/*} is a link, and a key is not written through one. Remove it."; fi
  if [ ! -e "$dir/old/$2" ] && [ ! -L "$dir/old/$2" ] && { [ -e "$live" ] || [ -L "$live" ]; }; then
    mv "$live" "$dir/old/$2" || secrets_stop "$live could not be moved to $dir/old."
  fi
  mv -f "$dir/new/$2" "$live" || secrets_stop "$live could not be put in place."
}
secrets_swap() { # ID
  local id="$1" name dir="$STACK_DIR/secrets.retired-${SECRETS_I_STAMP[$1]}" body
  secrets_dir "$dir/old"
  body="$(cat "$STACK_DIR/.env" && printf x)" || secrets_stop "$STACK_DIR/.env could not be read."
  body="${body%x}"
  secrets_swapped "$body"
  if [ "$SECRETS_TEXT" != "$body" ]; then
    printf '%s' "$SECRETS_TEXT" | keys_replace "$STACK_DIR/.env" || secrets_stop "$STACK_DIR/.env could not be written, and it is as it was. Is the disk full?"
  fi
  for name in ${SECRETS_I_NAMES[id]//,/ }; do
    case "$name" in
      RECORD_SEAL_KEY) secrets_place "$id" policy.json keyryx/policy.json; secrets_place "$id" record-seal.key keyryx/record-seal.key ;;
      APPROVER_KEY) secrets_place "$id" approver-jwks.json approver-public/approver-jwks.json; secrets_place "$id" approver.pem approver/approver.pem ;;
      PREVIEW_KEY) secrets_place "$id" recipient preview-public/recipient; secrets_place "$id" preview.key preview/preview.key ;;
      *) secrets_place "$id" "$name" "$(secrets_row "$name" 4)" ;;
    esac
  done
  sync
  if ! secrets_marked swapped "$id"; then
    secrets_must_mark swapped "$id"
    SECRETS_I_SWAPPED[id]="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  fi
  note "every new value is in place in .env and in the key files, both ends at once"
}
# The database keeps its own copy of the password. Asked over its own socket, where the image trusts its owner, so the
# new one can always be set, whatever was set before. The statement goes in on stdin and is kept out of the log.
secrets_db_alter() { # NEW
  local left=24 sql="SET log_min_error_statement = panic; SET log_statement = 'none'; ALTER ROLE wardryx PASSWORD '${1//\'/\'\'}';"
  while ! printf '%s\n' "$sql" | docker exec -i "$KEYS_CID" psql -q -v ON_ERROR_STOP=1 -U wardryx -d wardryx >/dev/null 2>&1; do
    left=$((left - 1))
    [ "$left" -gt 0 ] || secrets_stop "the policy database did not take its new password. Look at: ${COMPOSE[*]} logs policy-db"
    sleep 5
  done
}
# By the name of the service and not the loopback, which the image trusts with any password.
secrets_db_door() { # PASSWORD: prints taken, refused or unknown
  local out rc=0
  # shellcheck disable=SC2016  # the container's own shell
  out="$(printf '%s\n' "$1" | docker exec -i "$KEYS_CID" sh -c 'IFS= read -r PGPASSWORD; export PGPASSWORD; exec psql -w -h policy-db -U wardryx -d wardryx -Atc "select 1"' 2>&1)" || rc=$?
  case "$rc:$out" in 0:1) echo taken ;; *'password authentication failed'*) echo refused ;; *) echo unknown ;; esac
}
# What a plane says to a value: taken, refused or unknown. Only its own words count, and no answer is unknown.
secrets_door() { # NAME VALUE
  local code="" out json=$'Content-Type: application/json\r\n'
  case "$1" in
    POLICY_DB_PASSWORD) keys_find policy-db; if [ -n "$KEYS_CID" ]; then secrets_db_door "$2"; else echo unknown; fi; return 0 ;;
    CLOUD_ADMIN) code="$(http_status http://tokenfuse-cloud:8080/v1/runs "$2")" ;;
    WARDRYX_ADMIN) code="$(http_status http://wardryx:8090/v1/policies "$2")" ;;
    # A key for decisions is known and may not read policies: 403. One nobody knows is 401.
    WARDRYX_GATEWAY) code="$(http_status http://wardryx:8090/v1/policies "$2")"; [ "$code" != 403 ] || code=200 ;;
    GATEWAY_ADMIN) code="$(http_status http://tokenfuse-gateway:4100/v1/runs "$2")" ;;
    GATEWAY_DECLASSIFY_KEY)
      # Always 200, with the reason in the body. A request that names no run lifts nothing.
      out="$(http_request POST http://tokenfuse-gateway:4100/v1/fuse/declassify "$json""x-fuse-declassify-key: $2"$'\r\n' '{"run_id":"","labels":[]}')"
      case "$out" in *'did not match'*) echo refused ;; *'run_id is required'*) echo taken ;; *) echo unknown ;; esac
      return 0 ;;
    SCOPYX_KEYS) code="$(status_of "$(http_request POST http://scopyx:4300/ "$json""X-Scopyx-Key: $2"$'\r\n' '{"jsonrpc":"2.0","id":1,"method":"tools/list"}')")" ;;
    TYPRYX_KEYS) code="$(status_of "$(http_request GET http://typryx:4320/v1/templates "X-Typryx-Key: $2"$'\r\n' "")")" ;;
    VOUCHRYX_REVOKE_KEYS|CONSOLE_REVOKE_KEY) code="$(console_revoke_status "$2")"; [ "$code" != 400 ] || code=200 ;;
    TOKENFUSE_MCP_KEYS)
      code="$(status_of "$(http_request POST http://tokenfuse-mcp-broker:4200/mcp "$json"$'X-Fuse-Mcp-Upstream: typryx\r\nx-fuse-agent-id: agent://local.invalid/install-check\r\n'"x-fuse-key: $2"$'\r\n' '{"jsonrpc":"2.0","id":1,"method":"tools/list"}')")" ;;
    RECORD_SEAL_KEY)
      # A request with nothing to sign: 401 to a caller custody does not know, 400 to the seal.
      code="$(status_of "$(http_request POST http://keyryx:4340/v1/keys/trailryx-root/sign "$json""Authorization: Bearer $2"$'\r\n' '{}')")"
      [ "$code" != 400 ] || code=200 ;;
    *)
      # A client key of the gateway.
      [ "$(secrets_row "$1" 2)" = minted ] || { echo unknown; return 0; }
      # A metered call that names no agent and a budget of one micro-dollar, so nothing of it reaches a provider.
      code="$(status_of "$(http_request POST http://tokenfuse-gateway:4100/v1/messages "$json"$'x-fuse-run-id: install-check\r\nx-fuse-budget-usd: 0.000001\r\n'"x-fuse-key: $2"$'\r\n' \
        '{"model":"claude-haiku-4-5","max_tokens":1,"messages":[{"role":"user","content":"rotation check"}]}')")"
      case "$code" in 400|402|403) code=200 ;; esac ;;
  esac
  case "$code" in 200) echo taken ;; 401|403) echo refused ;; *) echo unknown ;; esac
}
secrets_door_of() { # NAME: the service that holds the door, or nothing for a value no plane is asked with
  case "$1" in
    POLICY_DB_PASSWORD) echo policy-db ;;
    CLOUD_ADMIN) echo tokenfuse-cloud ;;
    WARDRYX_ADMIN|WARDRYX_GATEWAY) echo wardryx ;;
    GATEWAY_ADMIN|GATEWAY_DECLASSIFY_KEY) echo tokenfuse-gateway ;;
    SCOPYX_KEYS) echo scopyx ;;
    TYPRYX_KEYS) echo typryx ;;
    VOUCHRYX_REVOKE_KEYS|CONSOLE_REVOKE_KEY) echo vouchryx ;;
    TOKENFUSE_MCP_KEYS) echo tokenfuse-mcp-broker ;;
    RECORD_SEAL_KEY) echo keyryx ;;
    *) [ "$(secrets_row "$1" 2)" != minted ] || echo tokenfuse-gateway ;;
  esac
}
secrets_judge() { # NAME OLD NEW: the plane takes the new one and refuses the old one, or the run stops
  local svc left=12 new_said old_said HTTP_WAIT=2
  svc="$(secrets_door_of "$1")"
  [ -n "$svc" ] || return 0
  if ! secrets_runs "$svc"; then note "$1: $svc is not running on this box, so nothing there takes the old value; started again it reads the new one"; return 0; fi
  while :; do
    # The new one first: a plane that refuses everybody refuses the old value too, and says nothing by it.
    new_said="$(secrets_door "$1" "$3")" old_said="$(secrets_door "$1" "$2")"
    # Under agent tokens a static key that is on no list is answered like an unknown one, so of these only the old one
    # is judged.
    case "$1:$new_said" in
      TOKENFUSE_MCP_KEYS:*|GENARYX_COPILOT_FUSE_KEY:*|GATEWAY_BROKER_KEY:*) ;;
      *:refused) [ "$(secrets_row "$1" 2)" != minted ] || new_said=taken ;;
    esac
    if [ "$new_said" = taken ] && [ "$old_said" = refused ]; then note "$1: $svc takes the new value and refuses the old one"; return 0; fi
    left=$((left - 1))
    [ "$left" -gt 0 ] || break
    sleep 5
  done
  if [ "$old_said" = taken ]; then secrets_stop "$svc STILL TAKES the old value of $1. Look at: ${COMPOSE[*]} logs $svc"; fi
  secrets_stop "$svc did not take the new value of $1 and refuse the old one (new: $new_said, old: $old_said). Look at: ${COMPOSE[*]} logs $svc"
}
secrets_restart() { # ID SERVICE: a plane that reads a file at its start, unless it has started since the swap
  local since="${SECRETS_I_SWAPPED[$1]%Z}"
  secrets_runs "$2" || return 0
  keys_see "$2" '{{.State.StartedAt}}'
  [[ "${KEYS_SEEN%%.*}" > "$since" ]] && return 0
  keys_find "$2"
  [ -n "$KEYS_CID" ] || return 0
  docker restart "$KEYS_CID" >/dev/null 2>&1 || secrets_stop "$2 could not be restarted. Look at: docker logs agent-stack-$2-1"
}
secrets_carry() { # ID: every plane runs with the new values
  local id="$1" name i svc rest="" names=",${SECRETS_I_NAMES[$1]},"
  secrets_stale
  # The database first: wardryx does not come up on a password the database does not have.
  case "$names" in *,POLICY_DB_PASSWORD,*)
    case " $SECRETS_STALE " in *" policy-db "*) secrets_up policy-db ;; esac
    keys_find policy-db
    if [ -z "$KEYS_CID" ]; then secrets_stop "the policy database does not run, and it holds its own copy of the password. Start it: cd $STACK_DIR && ${COMPOSE[*]} start policy-db"; fi
    keys_up policy-db
    keys_find policy-db
    for i in "${!SECRETS_OF[@]}"; do [ "${SECRETS_OF[i]}" != POLICY_DB_PASSWORD ] || secrets_db_alter "${SECRETS_NEW[i]}"; done ;;
  esac
  for svc in $SECRETS_STALE; do [ "$svc" = policy-db ] || rest="$rest $svc"; done
  case " $rest " in *" wardryx "*) secrets_policy_loads || secrets_stop "$SECRETS_WHY." ;; esac
  # shellcheck disable=SC2086  # one word each
  secrets_up $rest
  # What is read from a file. Custody before the seal, whose credential custody checks.
  case "$names" in *,RECORD_SEAL_KEY,*) secrets_restart "$id" keyryx; ! secrets_runs keyryx || keys_up keyryx; secrets_restart "$id" record-seal; rest="$rest record-seal" ;; esac
  case "$names" in *,GATEWAY_BROKER_KEY,*) secrets_restart "$id" tokenfuse-mcp-broker; rest="$rest tokenfuse-mcp-broker" ;; esac
  case "$names" in *,APPROVER_KEY,*)
    secrets_policy_loads || secrets_stop "$SECRETS_WHY."
    secrets_restart "$id" wardryx; rest="$rest wardryx" ;;
  esac
  case "$names" in *,CONSOLE_REVOKE_KEY,*|*,CLOSURE_SECRET,*|*,APPROVER_KEY,*|*,PREVIEW_KEY,*) secrets_restart "$id" console; rest="$rest console" ;; esac
  secrets_running
  for svc in $(tr ' ' '\n' <<<"$rest" | sort -u); do ! secrets_runs "$svc" || keys_up "$svc"; done
  secrets_stale
  secrets_asleep
  secrets_stale
  [ -z "$SECRETS_ASLEEP" ] || secrets_stop "$SECRETS_ASLEEP is stopped and still holds an old value, which it would come back with. Does a compose override of yours set it?"
  [ -z "$SECRETS_STALE" ] || secrets_stop "$SECRETS_STALE still run(s) with an old value. Does a compose override of yours set it?"
  note "no service container of this stack, running or stopped, holds an old value"
  secrets_oneoffs
}
secrets_check() { # ID
  local id="$1" i name dir="$STACK_DIR/secrets.retired-${SECRETS_I_STAMP[$1]}" f
  secrets_swapped "$(cat "$STACK_DIR/.env")"
  [ "$SECRETS_TEXT" = "$(cat "$STACK_DIR/.env")" ] || secrets_stop "$STACK_DIR/.env holds an old value again. Did somebody put a copy of it back?"
  for name in ${SECRETS_I_NAMES[id]//,/ }; do
    f="$(secrets_faults "$name")"
    [ -z "$f" ] || secrets_stop "$name: ${f%%$'\n'*}."
  done
  for i in "${!SECRETS_OF[@]}"; do secrets_judge "${SECRETS_OF[i]}" "${SECRETS_OLD[i]}" "${SECRETS_NEW[i]}"; done
  case ",${SECRETS_I_NAMES[id]}," in *,RECORD_SEAL_KEY,*)
    f="$dir/old/record-seal.key"
    if [ -s "$f" ]; then secrets_judge RECORD_SEAL_KEY "$(cat "$f")" "$(cat "$STACK_DIR/keyryx/record-seal.key")"; fi ;;
  esac
  # Anything of the operator's that holds an old value, by name. The pattern is a file, never an argument.
  ( umask 077; cut -f2 "$dir/values" >"$dir/old/values" ) || secrets_stop "$dir cannot be written. Is the disk full?"
  f="$(cd "$STACK_DIR" && grep -rlF --exclude-dir=.git --exclude-dir='*.retired-*' -f "$dir/old/values" . 2>/dev/null)" || true
  if [ -s "$dir/old/values" ] && [ -n "$f" ]; then
    while IFS= read -r i; do note "a file of your own still holds an old value, which no plane takes any more: ${i#./}"; done <<<"$f"
  fi
}
secrets_tidy() { # the old values are of no use to anybody once every plane refuses them; the old key files stay
  local id stamp
  for id in "${!SECRETS_I_OP[@]}"; do
    if [ "${SECRETS_I_OP[id]}" != rotate ] || ! secrets_marked good "$id"; then continue; fi
    stamp="${SECRETS_I_STAMP[id]}"
    if [ -L "$STACK_DIR/secrets.retired-$stamp" ] || [ ! -d "$STACK_DIR/secrets.retired-$stamp" ]; then continue; fi
    rm -rf "$STACK_DIR/secrets.retired-$stamp/values" "$STACK_DIR/secrets.retired-$stamp/new" "$STACK_DIR/secrets.retired-$stamp/old/values"
    rmdir "$STACK_DIR/secrets.retired-$stamp/old" "$STACK_DIR/secrets.retired-$stamp" 2>/dev/null || true
  done
}
secrets_finish() { # ID
  local id="$1"
  if ! secrets_marked ready "$id"; then secrets_prepare "$id"; fi
  secrets_load "$id"
  secrets_swap "$id"
  secrets_env_again
  secrets_carry "$id"
  secrets_check "$id"
  secrets_must_mark good "$id"
  secrets_close "$id"
  secrets_tidy
  say "done: $(secrets_said "$id")"
  [ ! -d "$STACK_DIR/secrets.retired-${SECRETS_I_STAMP[id]}" ] || note "the old key files are in $STACK_DIR/secrets.retired-${SECRETS_I_STAMP[id]} (root, 0700). No plane takes them; keep them or delete them"
}
# Two names with one value could not be told apart: the second would find nothing to replace, and its plane never judged.
secrets_twins() { # NAME...: prints the two that hold one value
  local name v i
  local -a of=() values=()
  for name in "$@"; do
    while IFS= read -r v; do
      [ -n "$v" ] || continue
      for i in ${of[@]+"${!of[@]}"}; do
        if [ "${values[i]}" = "$v" ] && [ "${of[i]}" != "$name" ]; then printf '%s and %s' "${of[i]}" "$name"; return 0; fi
      done
      of+=("$name") values+=("$v")
    done <<<"$(secrets_values "$name")"
  done
}
secrets_logs_said() { note "$1each plane that is made again loses its docker logs. To keep them first: cd $STACK_DIR && ${COMPOSE[*]} logs --no-color >logs-before.txt"; }
secrets_rotate() { # NAMES WHY
  local names="$1" name f
  if [[ ",$names," =~ ,(POLICY_DB_PASSWORD|APPROVAL_SECRET|WARDRYX_ADMIN|WARDRYX_GATEWAY|APPROVER_KEY|PREVIEW_KEY), ]]; then
    secrets_policy_loads || die "$SECRETS_WHY. Nothing was changed."
  fi
  case ",$names," in *,POLICY_DB_PASSWORD,*)
    [ -n "$(keys_container policy-db)" ] || die "the policy database does not run, and it keeps its own copy of the password. Start it: cd $STACK_DIR && ${COMPOSE[*]} start policy-db. Nothing was changed." ;;
  esac
  for name in ${names//,/ }; do
    f="$(secrets_faults "$name")"
    [ -z "$f" ] || die "the ends of $name do not agree: ${f%%$'\n'*}. Changing one of two values would leave the other in use. Put that right in $STACK_DIR/.env, run ./install.sh, and rotate again. Nothing was changed."
  done
  # shellcheck disable=SC2086  # one word each
  f="$(secrets_twins ${names//,/ })"
  [ -z "$f" ] || die "$f hold one value. Give each its own in $STACK_DIR/.env and run ./install.sh. Nothing was changed."
  case ",$names," in *,PREVIEW_KEY,*)
    secrets_pending || die "wardryx did not list the held calls (status $TOOL_HOLD_STATUS), and the new preview pair makes the arguments of every one that waits unreadable. Nothing was changed. Look at: ${COMPOSE[*]} logs wardryx"
    secrets_pending_said ;;
  esac
  say "rotating ${names//,/, }"
  note "agent calls are refused for about a minute while the planes start again"
  case ",$names," in *,APPROVAL_SECRET,*) note "approvals already given are refused after this; the agent asks again" ;; esac
  secrets_logs_said ""
  secrets_begin rotate "$names" - - "$2"
  secrets_finish "$SECRETS_LAST"
}
secrets_external() { # what is left to do by hand, one entry for each that this box has
  local name
  note "the other end of these is not on this box, so nothing here can change them:"
  while IFS='|' read -r name _; do
    [ "$(secrets_class "$name")" = external ] || continue
    secrets_there "$name" || continue
    printf '     %s\n       %s\n' "$name" "$(secrets_advice "$name")"
  done <<<"$SECRETS_TABLE"
  name="$(secrets_added)"
  [ -n "$name" ] || return 0
  note "these entries were added by hand and are left as they are. Change each in .env and where it is used, and run ./install.sh:"
  while IFS= read -r name; do printf '     %s\n' "$name"; done <<<"$name"
}
secrets_list() {
  local name class word f
  printf '\n   %-26s %-9s %-8s %s\n' SECRET CLASS ENDS 'WHERE IT IS'
  while IFS='|' read -r name _; do
    class="$(secrets_class "$name")" word=-
    secrets_there "$name" || continue
    if [ "$class" = internal ]; then
      f="$(secrets_faults "$name")"
      word=agree
      [ -z "$f" ] || word=differ
    fi
    f="$(secrets_row "$name" 3)"
    printf '   %-26s %-9s %-8s %s\n' "$name" "$class" "$word" "${f:+.env: ${f// /, }}${f:+ }$(secrets_row "$name" 4)"
    [ "$word" != differ ] || printf '   %-26s %s\n' "" "$(secrets_faults "$name" | paste -sd';' -)"
  done <<<"$SECRETS_TABLE"
  printf '\n   internal: ./install.sh secrets rotate NAME --why ..., or all of them with --class internal\n   custody:  ./install.sh keys rekey --why ...\n'
  secrets_external
  secrets_unfinished
}

# ---- keys rekey ----
# For a root key or a copy of the key directory in somebody's hands. Custody and its witness start again from new roots,
# beside the old ones, which are moved and never deleted. Up to `emptied` everything can be put back by hand; from there
# it only goes forward.
REKEY_VOLUMES="keyryxstate keyryxwitness keyryxattest"
REKEY_PLANES="record-seal vouchryx wardryx keyryx-witness keyryx" # the order they are stopped in
rekey_dir() { printf '%s/keyryx.retired-%s' "$STACK_DIR" "${SECRETS_I_STAMP[$1]}"; }
rekey_undo_words() { # ID
  local dir
  dir="$(rekey_dir "$1")"
  printf '\n   Or go back: nothing is lost yet. The old keys that were revoked stay revoked, so custody makes new ones and the pins are taken again:\n     cd %s\n     [ ! -d %s/keyryx ] || mv %s/keyryx keyryx\n     [ ! -e %s/keys-history ] || mv %s/keys-history .keys-history\n     mv .secrets-history .secrets-history.undone\n     sed -i -E %s .env\n     ./install.sh' \
    "$STACK_DIR" "$dir" "$dir" "$dir" "$dir" "'/^(TRAILRYX_KEYRYX_KID|VOUCHRYX_KEYRYX_ROOT_PIN|KEYRYX_WITNESS_DELEGATION_ROOT_PIN)=/d'"
}
rekey_head() { # prints how many entries the witness's newest head covers, or -
  local out
  out="$(docker run --rm --network none -v agent-stack_keyryxwitness:/w:ro "$BUSYBOX_IMAGE" sh -c 'tail -n 1 /w/heads.ndjson | sed -n "s/.*\"size\":\([0-9][0-9]*\).*/\1/p"' 2>/dev/null)" || out=""
  [[ "$out" =~ ^[0-9]+$ ]] || out=-
  printf '%s' "$out"
}
rekey_save() { # ID: what an auditor needs of the old custody, all of it public, and what ran
  local dir name
  dir="$(rekey_dir "$1")"
  secrets_dir "$dir"
  secrets_dir "$dir/before"
  secrets_running
  cut -d' ' -f1 <<<"$SECRETS_RUNS" >"$dir/before/running" || secrets_stop "$dir cannot be written. Is the disk full?"
  if keys_fetch http://keyryx:4340/v1/keys >"$dir/before/keys.json"; then
    for name in wardryx-approval trailryx-root keyryx.delegation-root; do
      keys_fetch "http://keyryx:4340/v1/jwks/$name" >"$dir/before/$name.jwks.json" || secrets_stop "custody did not give the public half of $name, and what it signed is checked against that"
    done
  else
    rm -f "$dir/before/keys.json"
    note "custody does not answer, so its public keys are not saved; they are in its own state, which is moved aside whole"
  fi
  # It has no network, so it is asked in its own.
  keys_find keyryx-witness
  if [ -n "$KEYS_CID" ]; then
    if ! docker run --rm --network "container:$KEYS_CID" "$BUSYBOX_IMAGE" wget -q -T5 -O - http://127.0.0.1:4341/v1/witness/keys >"$dir/before/witness-keys.json" 2>/dev/null || [ ! -s "$dir/before/witness-keys.json" ]; then
      rm -f "$dir/before/witness-keys.json"
      note "the witness does not answer, so its public keys are not saved; they are in its own state, which is moved aside whole"
    fi
  fi
  sync
  secrets_must_mark saved "$1"
}
rekey_revoke() { # ID: a revocation in the stream the witness watches, for each key custody still publishes
  local dir kid last="" said=0 left=0 old=0
  dir="$(rekey_dir "$1")"
  if [ -e "$dir/before/keys.json" ] && keys_table; then
    while IFS= read -r kid <&7; do
      [ -n "$kid" ] || continue
      # Made since by the revocation of the one before it: it signs nothing, and goes aside with the rest.
      grep -qF "\"$kid\"" "$dir/before/keys.json" || continue
      if keys_admin revoke "$kid"; then said=$((said + 1)) last="$kid"; continue; fi
      case "$kid:$KEYS_SAID" in mldsa65:*'is not a key name or a kid'*) old=$((old + 1)) ;; *) left=$((left + 1)) ;; esac
    done 7<<<"$(awk -F'|' '$3 != "revoked" && $3 != "expired" { print $2 }' <<<"$KEYS_TABLE")"
    note "custody revoked $said key(s) in its own stream"
    [ "$left" = 0 ] || note "custody did not confirm $left more. They go aside with its state, and no plane will take them"
    [ "$old" = 0 ] || note "the keyryx on this box is older than keyryx 0.2.4 and takes no kid of an ML-DSA-65 half, so $old ML-DSA-65 key(s) are not revoked in its stream. They go aside with its state, and no plane will take them. Move KEYRYX_IMAGE to 0.2.4 or later"
    if [ -n "$last" ] && [ -n "$(keys_container keyryx-witness)" ]; then
      if keys_until "" keys_covered key_revoked "$last"; then note "the witness's signed head covers the revocations"; else note "the witness has not covered the revocations within 5 minutes; its log goes aside as it is"; fi
    fi
  else
    note "custody does not answer, so its keys are not revoked in its own stream. They stop being taken when the pins move"
  fi
  secrets_must_mark revoked "$1"
}
rekey_quiet() { # ID: nothing signs, and nothing writes the volumes that are moved
  local svc left why again=1 passes=4
  # Docker can list a container for a moment after its stop, and an early plane can be up again while a later one
  # is stopped. So each is given 30 seconds, and it ends on a pass that found none of them running.
  while [ "$again" = 1 ]; do
    again=0
    passes=$((passes - 1))
    for svc in $REKEY_PLANES; do
      left=15
      [ "$passes" -gt 0 ] || left=0
      why="still runs."
      while keys_find "$svc"; [ -n "$KEYS_CID" ]; do
        [ "$left" -gt 0 ] || secrets_stop "$svc $why"
        [ "$left" = 15 ] || sleep 2
        left=$((left - 1))
        again=1
        why="still runs."
        docker stop "$KEYS_CID" >/dev/null 2>&1 || why="could not be stopped. Look at: docker ps"
      done
    done
  done
}
rekey_move() { # ID
  local dir vol
  dir="$(rekey_dir "$1")"
  secrets_dir "$dir/volumes"
  for vol in $REKEY_VOLUMES; do
    [ ! -e "$dir/volumes/$vol" ] || continue
    # Copied under another name, compared file by file, and only then given its own name.
    # shellcheck disable=SC2016  # the container's own shell
    docker run --rm --network none -v "agent-stack_$vol:/v" -v "$dir/volumes:/r" "$BUSYBOX_IMAGE" sh -c '
      set -e
      find /v -type s -exec rm -f {} +
      rm -rf "/r/$1.part"; mkdir "/r/$1.part"; cp -a /v/. "/r/$1.part/"
      a="$(cd /v && find . -type f -exec sha256sum {} + | sort)"; b="$(cd "/r/$1.part" && find . -type f -exec sha256sum {} + | sort)"
      [ "$a" = "$b" ]
      sync; mv "/r/$1.part" "/r/$1"; sync' sh "$vol" >/dev/null 2>&1 || secrets_stop "the volume $vol could not be copied to $dir/volumes. Is the disk full? Nothing in it was changed."
  done
  if [ ! -e "$dir/keyryx" ]; then
    if [ -L "$STACK_DIR/keyryx" ] || [ ! -d "$STACK_DIR/keyryx" ]; then secrets_stop "$STACK_DIR/keyryx is a link or no directory, so custody's key directory is not where this moves it from."; fi
    mv "$STACK_DIR/keyryx" "$dir/keyryx" || secrets_stop "$STACK_DIR/keyryx could not be moved."
  fi
  # That journal is about keys of the old custody. An unfinished change in it ends here: the key it is about is gone.
  if [ -e "$KEYS_JOURNAL" ] && [ ! -e "$dir/keys-history" ]; then mv "$KEYS_JOURNAL" "$dir/keys-history" || secrets_stop "$KEYS_JOURNAL could not be moved."; fi
  sync
  secrets_must_mark moved "$1"
}
rekey_empty() { # ID: from here it only goes forward
  local dir vol
  dir="$(rekey_dir "$1")"
  for vol in $REKEY_VOLUMES; do
    [ -d "$dir/volumes/$vol" ] || secrets_stop "$dir/volumes/$vol is gone, and it is the only copy the volume may be emptied after."
  done
  secrets_must_mark emptied "$1"
}
rekey_root() { # ID: custody has not started on the new roots yet, so the volumes hold the old state or nothing
  local dir vol
  dir="$(rekey_dir "$1")"
  for vol in $REKEY_VOLUMES; do
    docker run --rm --network none -v "agent-stack_$vol:/v" "$BUSYBOX_IMAGE" sh -c 'find /v -mindepth 1 -delete && [ -z "$(ls -A /v)" ]' >/dev/null 2>&1 \
      || secrets_stop "the volume $vol could not be emptied. What was in it is in $dir/volumes/$vol."
  done
  if [ ! -e "$STACK_DIR/keyryx" ]; then
    rm -rf "$dir/fresh"
    ( keyryx_prepare "$dir/fresh" ) >/dev/null || secrets_stop "the new roots could not be made."
    sync
    mv "$dir/fresh" "$STACK_DIR/keyryx" || secrets_stop "the new roots could not be put in place."
  fi
  # Docker makes a missing mount source a directory, so a compose up by hand meanwhile leaves a keyryx/ of its own.
  if [ -L "$STACK_DIR/keyryx" ] || [ ! -f "$STACK_DIR/keyryx/root.key" ] || [ ! -f "$STACK_DIR/keyryx/witness-root.key" ] || [ ! -s "$STACK_DIR/keyryx/record-seal.key" ]; then
    secrets_stop "$STACK_DIR/keyryx is there and does not hold the new roots. Did something start the stack meanwhile? Move it away."
  fi
  sync
  secrets_must_mark rooted "$1"
  note "new roots are in $STACK_DIR/keyryx (never shown). The old ones, and the state of custody and its witness, are in $dir"
}
rekey_new() { # KID: false for a key of the old custody
  case ",$REKEY_OLD," in *",$1,"*) return 1 ;; esac
}
rekey_pin() { # ID: the keys are this box's own, made by the custody this run has just started
  local key kid left=36
  REKEY_OLD="${SECRETS_I_KIDS[$1]}"
  secrets_up keyryx
  until keys_table && keys_state trailryx-root && keys_state keyryx.delegation-root && keys_state wardryx-approval; do
    left=$((left - 1))
    [ "$left" -gt 0 ] || secrets_stop "the new custody does not answer with its keys. Look at: ${COMPOSE[*]} logs keyryx"
    sleep 5
  done
  for key in trailryx-root keyryx.delegation-root; do
    keys_state "$key"
    for kid in ${KEYS_NOW//,/ }; do rekey_new "$kid" || secrets_stop "custody signs with a key of the old root, $kid."; done
    keys_pins_apply "$key"
  done
  secrets_must_mark pinned "$1"
}
rekey_start() { # ID: every plane that ran, on the new pins
  local dir svc
  local -a all=()
  dir="$(rekey_dir "$1")"
  secrets_policy_file_loads || secrets_stop "$SECRETS_WHY."
  while IFS= read -r svc; do [ -z "$svc" ] || all+=("$svc"); done <"$dir/before/running"
  secrets_env_again
  secrets_up ${all[@]+"${all[@]}"}
  for svc in ${all[@]+"${all[@]}"}; do keys_up "$svc"; done
  # One that was stopped before holds a pin of the old custody.
  IFS=, read -r -a SECRETS_OLD <<<"${SECRETS_I_KIDS[$1]}"
  if [ "${SECRETS_OLD[0]:-}" != - ]; then secrets_stale; secrets_asleep; fi
  # keys_consumers asks each plane for the pin it runs with, the seal for its first pass, vouchryx for a certified key.
  for svc in trailryx-root keyryx.delegation-root wardryx-approval; do keys_consumers "$svc" 0 -; done
  secrets_must_mark started "$1"
}
secrets_policy_file_loads() { # as secrets_policy_loads, for a wardryx that is stopped: asked of the image it ran
  local rc=0 image
  grep -qx wardryx "$(rekey_dir "$SECRETS_REKEY")/before/running" || return 0
  if ! image="$(secrets_image wardryx)" || [ -z "$image" ]; then
    SECRETS_WHY="Docker did not say which wardryx ran here, so policy.yaml was not checked. Look at: systemctl status docker"
    return 1
  fi
  policy_ask_image "$STACK_DIR/policy.yaml" "$image" || rc=$?
  [ "$rc" != 1 ] || { SECRETS_WHY="wardryx does not load policy.yaml, so it would not start. It said: ${POLICY_WHY%%$'\n'*}"; return 1; }
  [ "$rc" = 0 ] || { SECRETS_WHY="Docker did not run wardryx's check of policy.yaml. Look at: systemctl status docker"; return 1; }
}
rekey_check() { # ID: no key of the old custody is served anywhere, and the new witness signs
  local kid left=20 key
  REKEY_OLD="${SECRETS_I_KIDS[$1]}"
  for key in trailryx-root keyryx.delegation-root wardryx-approval; do
    for kid in ${REKEY_OLD//,/ }; do
      [ "$kid" = - ] || keys_until "" keys_gone "$key" "$kid" || secrets_stop "a key set on this box still holds $kid of the old custody, or could not be read."
    done
  done
  note "no key set on this box holds a key of the old custody"
  kid="$(rekey_dir "$1")/keyryx/record-seal.key"
  [ ! -s "$kid" ] || secrets_judge RECORD_SEAL_KEY "$(cat "$kid")" "$(cat "$STACK_DIR/keyryx/record-seal.key")"
  if grep -qx keyryx-witness "$(rekey_dir "$1")/before/running"; then
    until [[ "$(rekey_head)" =~ ^[1-9] ]]; do
      left=$((left - 1))
      [ "$left" -gt 0 ] || secrets_stop "the new witness has signed no head within 5 minutes. Look at: ${COMPOSE[*]} logs keyryx-witness"
      sleep 15
    done
    note "the new witness has signed its first head"
  else
    note "no witness ran on this box, so none was started, and nothing signs over what custody announces"
  fi
}
rekey_finish() { # ID
  local id="$1" n open="" names
  SECRETS_REKEY="$id"
  secrets_marked saved "$id" || rekey_save "$id"
  secrets_marked revoked "$id" || rekey_revoke "$id"
  if ! secrets_marked emptied "$id"; then
    rekey_quiet "$id"
    secrets_marked stopped "$id" || secrets_must_mark stopped "$id"
    note "the planes that sign are stopped, and every agent call is refused until they are back"
    secrets_marked moved "$id" || rekey_move "$id"
    rekey_empty "$id"
  fi
  # A run that ends here left custody down or on empty volumes, and Docker does not start what was stopped.
  if ! secrets_marked rooted "$id"; then rekey_quiet "$id"; rekey_root "$id"; fi
  secrets_marked pinned "$id" || rekey_pin "$id"
  secrets_marked started "$id" || rekey_start "$id"
  # The internal secrets, as a rotation of its own in the journal. One begun after this rekey is that one.
  for n in "${!SECRETS_I_OP[@]}"; do
    if [ "$n" -gt "$id" ] && [ "${SECRETS_I_OP[n]}" = rotate ] && ! secrets_marked dropped "$n"; then open="$n"; fi
  done
  if [ -z "$open" ]; then
    names="$(secrets_internal | grep -vx RECORD_SEAL_KEY | paste -sd, -)" || names=""
    if [ -n "$names" ]; then
      secrets_begin rotate "$names" - - "part of the rekey"
      open="$SECRETS_LAST"
    fi
  fi
  [ -z "$open" ] || secrets_marked good "$open" || secrets_finish "$open"
  keys_table || secrets_stop "custody does not answer."
  rekey_check "$id"
  secrets_must_mark good "$id"
  secrets_close "$id"
  say "done: custody and its witness run on new roots, and every internal secret is new"
  note "the old keys and the old state are in $(rekey_dir "$id") (root, 0700). Nothing was deleted. Keep them off this box if you can"
  note "what the old record key signed is checked against $(rekey_dir "$id")/before/trailryx-root.jwks.json"
  secrets_external
  names="$(tool_hold_env_get VOUCHRYX_ISSUER)"
  if grep -qx vouchryx "$(rekey_dir "$id")/before/running" && [ -n "$names" ]; then
    note "a peer site that pins this site's key set still takes the old root: send it the new set, ${names%/}/.well-known/jwks.json, today"
  fi
  note "what else a compromise asks for: docs/after-a-compromise.md"
}
rekey_begin() { # WHY
  local word="" kids name alive=0
  keys_journal_scan || note "$KEYS_JOURNAL_BAD It goes aside with the old custody"
  secrets_policy_loads || die "$SECRETS_WHY. Nothing was changed. If this cannot wait, stop wardryx, which stops every agent call: docker stop agent-stack-wardryx-1"
  if [ -L "$STACK_DIR/keyryx" ] || [ ! -d "$STACK_DIR/keyryx" ]; then die "$STACK_DIR/keyryx is a link or no directory, so there is no custody here to rekey. Nothing was changed."; fi
  ! grep -qxE 'APPROVER_KEY|PREVIEW_KEY' <<<"$(secrets_internal)" || [ -n "$(secrets_image console)" ] || die "the console has no container here or Docker did not say, and it is the console that makes two of the new keys. Nothing was changed."
  for name in $(secrets_internal); do
    [ -z "$(secrets_faults "$name")" ] || die "the ends of $name do not agree, so its rotation, which is a part of this, could not end: ./install.sh secrets list. Nothing was changed."
  done
  # shellcheck disable=SC2046  # one word each
  name="$(secrets_twins $(secrets_internal))"
  [ -z "$name" ] || die "$name hold one value. Give each its own in $STACK_DIR/.env and run ./install.sh. Nothing was changed."
  # Without custody, what .env pins of it is what is known of its keys.
  kids="$(tool_hold_env_get TRAILRYX_KEYRYX_KID),$(tool_hold_env_get VOUCHRYX_KEYRYX_ROOT_PIN)"
  kids="${kids#,}" kids="${kids%,}"
  [[ "$kids" =~ ^$KEYS_KID(,$KEYS_KID)*$ ]] || kids=-
  if keys_table; then alive=1; kids="$(awk -F'|' '$3 != "revoked" && $3 != "expired" { print $2 }' <<<"$KEYS_TABLE" | paste -sd, -)"; fi
  [ -n "$kids" ] || kids=-
  say "keys rekey: what this does"
  note "1. saves the public keys custody serves now, and revokes each of them in the stream its witness watches"
  [ "$alive" = 1 ] || note "   (custody does not answer, so nothing is saved or revoked there)"
  [ -z "$(tool_hold_env_get SMTP_HOST)" ] || note "   With mail set up, each revoked key is one mail"
  note "2. stops what signs: $REKEY_PLANES. Every agent call is refused until step 5, for some minutes"
  note "3. moves $STACK_DIR/keyryx and the state of custody and its witness into $STACK_DIR/keyryx.retired-<time>/. Nothing is deleted"
  note "4. makes new roots, starts custody on them and moves the three pins. From here it only goes forward"
  note "5. starts every plane, makes every internal secret new, and shows each old one to its plane, which must refuse it"
  note "6. lists the secrets whose other end is not on this box"
  for name in ${KEYS_OPEN[@]+"${KEYS_OPEN[@]}"}; do note "$(keys_said "$name") is not finished. It ends with the old custody"; done
  if secrets_pending; then secrets_pending_said; else note "wardryx did not list the held calls, so how many previews are lost is NOT KNOWN: the arguments of every call that waits can no longer be shown"; fi
  note "Approvals already given are signed by the old custody, and are refused after this."
  secrets_logs_said "In 2 and 5 "
  note "This answers a copied key. If somebody had root here, the box itself is lost: docs/after-a-compromise.md, first."
  if [ -n "${REKEY_WORD:-}" ]; then
    word="$REKEY_WORD"
  else
    printf '\n   Type rekey to go on: '
    { IFS= read -r word </dev/tty; } 2>/dev/null || die "there is no terminal to type the word on. A script gives it as REKEY_WORD=rekey. Nothing was changed."
  fi
  [ "$word" = rekey ] || die "that was not the word rekey. Nothing was changed."
  secrets_begin rekey - "$kids" "$(rekey_head)" "$1"
  rekey_finish "$SECRETS_LAST"
}

secrets_resume() {
  local id
  # A rekey holds the rotation that is a part of it, so the oldest goes first.
  while [ "${#SECRETS_OPEN[@]}" -gt 0 ]; do
    id="${SECRETS_OPEN[0]}"
    say "finishing $(secrets_said "$id"), started ${SECRETS_I_WHEN[id]}"
    if [ "${SECRETS_I_OP[id]}" = rekey ]; then rekey_finish "$id"; else secrets_finish "$id"; fi
  done
}
secrets_usage() {
  die "usage: ./install.sh secrets list
          ./install.sh secrets rotate NAME --why 'what it is for'
          ./install.sh secrets rotate --class internal --why 'what it is for'
          ./install.sh secrets resume
          ./install.sh keys rekey --why 'what it is for'
   Nothing was changed."
}
secrets_main() { # secrets COMMAND ..., and keys rekey --why TEXT as rekey
  local cmd="$1" name="" why="" what
  shift
  case "$cmd:$#" in
    list:0|resume:0) ;;
    rekey:2) [ "$1" = --why ] || secrets_usage; why="$2" ;;
    rotate:3) [ "$2" = --why ] || secrets_usage; name="$1" why="$3" ;;
    rotate:4) { [ "$1" = --class ] && [ "$2" = internal ] && [ "$3" = --why ]; } || secrets_usage; why="$4" ;;
    *) secrets_usage ;;
  esac
  case "$cmd" in rotate|rekey)
    rollback_reason_ok "$why" || die "$cmd needs --why: a written reason, one line of at most 300 characters with no quote or backslash, which goes in $SECRETS_JOURNAL. Nothing was changed." ;;
  esac
  # What was typed is not repeated: a secret pasted in the place of a name would be repeated with it.
  if [ -n "$name" ]; then
    if ! [[ "$name" =~ ^[A-Z_]+$ ]] || [ -z "$(secrets_row "$name" 2)" ]; then die "there is no secret of that name; ./install.sh secrets list shows them. Nothing was changed."; fi
  fi
  [ "$(id -u)" = 0 ] || die "run as root: the secrets are in $STACK_DIR/.env. Nothing was changed."
  [ -f "$STACK_DIR/.env" ] || die "nothing is installed in $STACK_DIR (there is no .env there). Set STACK_DIR if it lives elsewhere. Nothing was changed."
  cd "$STACK_DIR"
  STACK_DIR="$PWD" KEYS_JOURNAL="$PWD/.keys-history" SECRETS_JOURNAL="$PWD/.secrets-history" KEYS_BY_HAND="" SECRETS_REKEY="" SECRETS_PREPARING=""
  # What the functions of the block above say when one of them stops: this is the change that is open.
  keys_stop() { secrets_stop "$@"; }
  NET="agent-stack_core"
  if [ "$cmd" != list ]; then
    keys_lock || die "$KEYS_LOCK_WHY Nothing was changed."
    keys_sweep
    rm -f "$STACK_DIR"/.secrets-history.keys.??????
  fi
  env_load .env || die "$STACK_DIR/.env was not read: $ENV_FAULTS. Correct it there. Nothing was changed."
  gateway_probe_resolve
  unset TRAILRYX_KEYRYX_KID VOUCHRYX_KEYRYX_ROOT_PIN KEYRYX_WITNESS_DELEGATION_ROOT_PIN
  secrets_journal_scan || die "$SECRETS_BAD Nothing was changed."
  if [ "$cmd" = list ]; then secrets_list; exit 0; fi
  if [ "$cmd" = rotate ] && [ -n "$name" ]; then
    case "$(secrets_class "$name")" in
      external) note "$name has its other end outside this box, so it is changed by hand:"; note "  $(secrets_advice "$name")"; note "Nothing was changed."; exit 0 ;;
      custody) die "$name is a root of custody, and everything it wrapped goes with it: ./install.sh keys rekey --why '...'. Nothing was changed." ;;
    esac
    secrets_there "$name" || die "this box has no $name. Nothing was changed."
  fi
  if docker compose version >/dev/null 2>&1; then COMPOSE=(docker compose)
  elif command -v docker-compose >/dev/null 2>&1; then COMPOSE=(docker-compose)
  else die "no docker compose on this machine. Nothing was changed."; fi
  keys_container policy-db >/dev/null || die "Docker did not say what runs. Nothing was changed. Look at: systemctl status docker"
  grep -q 'KEYRYX_WITNESS_DELEGATION_ROOT_PIN:' compose.yaml 2>/dev/null \
    || die "the stack in $STACK_DIR was installed by an older version. Run ./install.sh first. Nothing was changed."
  secrets_tidy
  if [ "$cmd" = resume ]; then
    if [ "${#SECRETS_OPEN[@]}" = 0 ]; then note "no rotation is unfinished on this box"; exit 0; fi
    secrets_resume
    exit 0
  fi
  [ "${#SECRETS_OPEN[@]}" = 0 ] || die "$(secrets_said "${SECRETS_OPEN[0]}"), started ${SECRETS_I_WHEN[${SECRETS_OPEN[0]}]}, is not finished. Finish it first: ./install.sh secrets resume. Nothing was changed."
  if [ "$cmd" = rekey ]; then rekey_begin "$why"; exit 0; fi
  if keys_journal_scan && [ "${#KEYS_OPEN[@]}" -gt 0 ]; then
    die "$(keys_said "${KEYS_OPEN[0]}") is not finished, and both change the planes. Finish it first: ./install.sh keys resume. Nothing was changed."
  fi
  what="$name"
  [ -n "$what" ] || what="$(secrets_internal | paste -sd, -)"
  [ -n "$what" ] || die "this box has no internal secret, so there is nothing to rotate. Nothing was changed."
  secrets_rotate "$what" "$why"
  exit 0
}
# secrets: end

# ---- status: the same checks, against the stack already installed -------------
# `./install.sh status` changes nothing. It reads .env and the running stack, runs
# stack_checks (the list section 8 runs, not a copy of it), and prints one line per
# check. No package, image, container or file is touched; the checks that would write
# are skipped and marked so. It runs as root: .env is 0600. It ends 0 when every check
# passed, 1 when a check failed or the drift check found a difference, and 2 when it
# could not measure: no Docker, no pins, no stack, nothing to compare.
status_facts() { # what the install decided, read back from .env and the running stack
  IDENTITY_KEYS_COUNT=0; IDENTITY_MAP_ON=0; IDENTITY_openai_KEYS_COUNT=0; IDENTITY_MINTED=0
  DOOR_ON=0; TYPED_PLANE=off; TYPED_RISK_ON=0; PEER_SYNC_ON=0
  if [ "${GATEWAY_IDENTITY_MINTED:-}" = 1 ]; then IDENTITY_MINTED=1; fi
  if [ -n "${GATEWAY_CLIENT_KEYS:-}" ]; then
    IDENTITY_KEYS_COUNT=$(( $(printf '%s' "$GATEWAY_CLIENT_KEYS" | tr -cd ',' | wc -c) + 1 ))
  fi
  if [ -n "${GATEWAY_IDENTITY_MAP:-}" ]; then IDENTITY_MAP_ON=1; fi
  if [ -n "${OPENAI_DOOR_CLIENT_KEYS:-}" ]; then
    IDENTITY_openai_KEYS_COUNT=$(( $(printf '%s' "$OPENAI_DOOR_CLIENT_KEYS" | tr -cd ',' | wc -c) + 1 ))
  fi
  if compose_has tokenfuse-gateway-openai; then DOOR_ON=1; fi
  if compose_has vouchryx-peer-sync; then PEER_SYNC_ON=1; fi
  if compose_has typryx; then
    TYPED_PLANE=stub
    case "${TYPED_MODE:-}" in jev) TYPED_PLANE=jev ;; own-model) TYPED_PLANE='own-model' ;; esac
  fi
  if compose_has typryx-wardryx-proxy; then TYPED_RISK_ON=1; fi
}
status_main() {
  STATUS=1
  [ -f "$STACK_DIR/.env" ] || cannot_measure "nothing is installed in $STACK_DIR (there is no .env there), so there is no stack to check. Set STACK_DIR if it lives elsewhere. Nothing was changed."
  [ -r "$STACK_DIR/.env" ] || cannot_measure "$STACK_DIR/.env is not readable by this user: it holds the box's keys, mode 0600. Run status as root. Nothing was changed."
  cd "$STACK_DIR"
  env_load .env \
    || cannot_measure "$STACK_DIR/.env was not read: $ENV_FAULTS. Correct it there. Nothing was changed."
  gateway_probe_resolve
  [ -n "${GATEWAY_CLIENT_KEYS:-}" ] \
    || cannot_measure "$STACK_DIR/.env holds no client keys: this box was installed before the gateway required them, and compose will not start it without them. Run ./install.sh once to mint them. Nothing was changed."
  if docker compose version >/dev/null 2>&1; then COMPOSE=(docker compose)
  elif command -v docker-compose >/dev/null 2>&1; then COMPOSE=(docker-compose)
  else cannot_measure "no docker compose on this machine, so the stack cannot be read. Nothing was changed."; fi
  docker version --format '{{.Server.Version}}' >/dev/null 2>&1 \
    || cannot_measure "Docker on this box did not answer, so nothing here says what runs. Nothing was changed."
  status_facts
  printf 'status of the stack in %s\n' "$STACK_DIR"
  fail=0
  unmeasured=0
  stack_checks
  browser_profile_status
  journal_status
  keys_unfinished
  secrets_unfinished
  tool_hold_status
  EXPLAINED=1
  if [ "$fail" -eq 0 ] && [ "$unmeasured" -eq 0 ]; then printf '\nevery check passed\n'; exit 0; fi
  # What was found outranks what was not: a failed check beside an empty reading is still 1.
  if [ "$fail" -eq 0 ]; then printf '\n%s check(s) could not measure\n' "$unmeasured"; exit 2; fi
  printf '\n%s check(s) failed\n' "$fail"
  exit 1
}
if [ "${1:-}" = status ]; then status_main; fi
case "${1:-}" in agent-allow|agent-deny|agent-list) tool_hold_main "$@" ;; esac
if [ "${1:-}" = keys ]; then keys_main "$@"; fi
if [ "${1:-}" = secrets ]; then shift; secrets_main "${@:-usage}"; fi

# ---- 0. preflight -----------------------------------------------------------
[ "$(id -u)" = "0" ] || die "run as root: this installs packages and a firewall rule."
env_preflight
# What the environment gives for the notifications is judged here, and what a person types where it is asked.
grep -q '^ALERT_TO=' "$STACK_DIR/.env" 2>/dev/null || env_quotable ALERT_TO SMTP_HOST SMTP_FROM SMTP_USER SMTP_PASS SMTP_TLS
[ -r /etc/os-release ] || die "no /etc/os-release: this expects Debian or Ubuntu."
# shellcheck disable=SC1091  # lives on the target machine, not in this repo
. /etc/os-release
case "${ID:-}${ID_LIKE:-}" in
  *debian*|*ubuntu*) ;;
  *) die "this expects Debian or Ubuntu; found ${PRETTY_NAME:-unknown}." ;;
esac
# Before anything else that reads or asks, because this one refuses the whole tree.
rollback_floor_check

# env-guard: begin
# .env holds every secret this box has, the Postgres password among them, and pgdata knows only the
# password it was created with. A re-run with .env gone used to write a fresh one, with a new
# POLICY_DB_PASSWORD the existing database refuses: wardryx restart-looped on `open postgres` and both
# doors failed closed until somebody noticed (stack-single#62, measured 2026-09-17 on the appliance
# run). So a run that finds no .env asks Docker whether this project's volumes are already there, and
# refuses before anything is changed, naming the file to restore. FRESH_ENV=1, read from the
# environment only, is the operator saying a new .env over those volumes is what they mean; the
# database's own password then has to be reset by hand or its volume removed. A box with no Docker
# yet has no volumes, and a Docker that does not answer cannot say, so that refuses too
# (CLAUDE.md invariant 81).
env_guard_check() {
  local envf="$STACK_DIR/.env" vols
  [ -s "$envf" ] && return 0
  command -v docker >/dev/null 2>&1 || return 0
  if ! docker info >/dev/null 2>&1; then
    [ "${FRESH_ENV:-}" = 1 ] && { note "FRESH_ENV=1: Docker does not answer, so whether this box already holds a stack was not read"; return 0; }
    die "there is no $envf, and Docker does not answer, so this run cannot tell whether a stack's volumes are already on this box. A fresh .env over them would give the policy database a password it does not know. Start Docker and run again, restore .env first if this box had a stack, or set FRESH_ENV=1 if you mean a new one. Nothing was changed."
  fi
  # The name filter matches anywhere in a name, so `foo-agent-stack_x` would count: keep the names that begin
  # with this project's prefix.
  vols="$( { docker volume ls -q --filter label=com.docker.compose.project=agent-stack; docker volume ls -q --filter name=agent-stack_ | { grep '^agent-stack_' || true; }; } 2>/dev/null | sort -u | tr '\n' ' ')" \
    || die "Docker answered and then could not list its volumes, so this run cannot tell whether a stack is on this box. Nothing was changed."
  vols="${vols% }"
  [ -n "$vols" ] || return 0
  if [ "${FRESH_ENV:-}" = 1 ]; then
    note "FRESH_ENV=1: writing a new .env over this stack's existing volumes ($vols). The policy database keeps its old password: reset it, or remove the agent-stack_pgdata volume, or wardryx will not start."
    return 0
  fi
  die "there is no $envf, and this box already holds the stack's volumes: $vols. A re-run would write a new .env with a new Postgres password that agent-stack_pgdata does not know, and wardryx would stop with both doors closed. Restore your backup of .env to $envf (mode 0600) and run again; see the README, \"Back up .env\". If you mean a new .env over these volumes, set FRESH_ENV=1. Nothing was changed."
}
env_guard_check
# env-guard: end

# smtp-tls: begin
# heraldyx 0.8.0 sends mail only over TLS: STARTTLS by default, implicit TLS on port 465 on its own, and
# plain only to a loopback host. SMTP_TLS is written into .env as HERALDYX_SMTP_TLS. Unset is heraldyx's
# own default and writes nothing new. A value it does not read is refused here, before anything is installed,
# because heraldyx itself refuses to start on one. The refusal never echoes the value.
smtp_tls_valid() { # VALUE: one of the modes heraldyx reads, or empty for its default
  case "$1" in ""|starttls|implicit|plain) return 0 ;; *) return 1 ;; esac
}
smtp_tls_loopback() { # HOST[:PORT]: true when the host is one plain may be used with
  case "${1%:*}" in 127.*|localhost|'[::1]'|::1) return 0 ;; *) return 1 ;; esac
}
smtp_tls_resolve() {
  smtp_tls_valid "${SMTP_TLS:-}" \
    || die "SMTP_TLS must be starttls, implicit or plain, or unset for heraldyx's default (STARTTLS, or implicit on port 465). Nothing was installed."
  if [ "${SMTP_TLS:-}" = plain ] && [ -n "${SMTP_HOST:-}" ] && ! smtp_tls_loopback "$SMTP_HOST"; then
    die "SMTP_TLS=plain is for a loopback host only (127.0.0.0/8, ::1 or localhost), and SMTP_HOST is not one. Nothing was installed."
  fi
}
smtp_tls_resolve
# smtp-tls: end

# image-verify: begin
# CLAUDE.md invariant 44. The images this project publishes are signed keyless by
# the release workflows of the TAIPANBOX repositories, by digest, with the job's
# GitHub OIDC identity, and carry a provenance attestation. Before this installer
# pulls one of them it checks that signature, and a signature that does not check
# stops the install before anything is started. Third-party images (busybox,
# postgres) are pinned by digest and are not signature-checked.
COSIGN_VERSION="v3.1.3"
# The SHA-256 of each cosign release binary, copied from that release's own
# cosign_checksums.txt. That file is signed by the sigstore release identity
# (keyless@projectsigstore.iam.gserviceaccount.com, issuer accounts.google.com),
# and the signature was checked before these values were copied.
# shellcheck disable=SC2034 # both are read by name, as ${!want}, in cosign_install below
COSIGN_SHA256_amd64="4629c757b7618056f8ddd7e2625ae9fdd94c0372a65049520bc7d9df9efc7f71"
# shellcheck disable=SC2034 # read by name, as ${!want}, in cosign_install below
COSIGN_SHA256_arm64="c5d324e091826b0d7a78eb16fef316450b4eb9aaec045611c08ba06f5e73220a"
# A signature is accepted only from the workflow of the image's OWN repository, run on a
# version tag and signed through GitHub's own OIDC issuer. One line an image: its name under
# ghcr.io/taipanbox/, the TAIPANBOX repository that owns it, and the workflow file there that
# signs it. One identity for the whole account would let the release workflow of any
# repository sign for the gateway. An image with no line here is refused, so a new one is
# added here first. stack-k8s keeps the same table in policy/image-policy.yaml.
IMAGE_SIGNERS='
agent-conform agent-stack-go release.yml
costcrew costcrew release.yml
genaryx genaryx release.yml
heraldyx heraldyx release.yml
idryx idryx release.yml
keyryx keyryx release.yml
mockryx mockryx release.yml
scopyx scopyx release.yml
stack-caddy stack-k8s tunnel-images.yml
stack-wg stack-k8s tunnel-images.yml
tokenfuse tokenfuse release.yml
tokenfuse-control-plane tokenfuse release.yml
trailryx-node trailryx release.yml
typryx typryx release.yml
vouchryx vouchryx release.yml
wardryx wardryx release.yml
'
TAIPANBOX_ISSUER='https://token.actions.githubusercontent.com'

cosign_install() {
  local arch want dest url
  case "$(uname -m)" in
    x86_64|amd64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) die "no pinned cosign for $(uname -m): image signatures are checked on amd64 and arm64 only" ;;
  esac
  want="COSIGN_SHA256_$arch"
  want="${!want}"
  dest="$STACK_DIR/bin/cosign"
  # A binary already in place with the pinned bytes is kept, so a re-run downloads nothing.
  if [ -f "$dest" ] && printf '%s  %s\n' "$want" "$dest" | sha256sum -c --status; then
    return 0
  fi
  url="https://github.com/sigstore/cosign/releases/download/$COSIGN_VERSION/cosign-linux-$arch"
  mkdir -p "$STACK_DIR/bin"
  note "fetching cosign $COSIGN_VERSION for $arch"
  # curl names the host that failed in its own message. The file is served by github.com,
  # which redirects it to release-assets.githubusercontent.com, so either can be the one.
  if ! fetch_err="$(fetch "$dest.download" "$url" -L 2>&1)"; then
    rm -f "$dest.download"
    die "could not download cosign $COSIGN_VERSION (needs outbound HTTPS to github.com and release-assets.githubusercontent.com; see README, \"What the install needs from the network\"). curl said: ${fetch_err%%$'\n'*}"
  fi
  # The bytes are checked before anything can run them. A download that does not match
  # the SHA-256 pinned above is removed and never installed.
  if ! printf '%s  %s\n' "$want" "$dest.download" | sha256sum -c --status; then
    rm -f "$dest.download"
    die "the cosign binary from $url does not match its pinned SHA-256, so it was not installed"
  fi
  chmod 0755 "$dest.download"
  mv -f "$dest.download" "$dest"
}

# The one identity REF may be signed by, as the regexp cosign takes. 1: no signer is known for
# this image. 2: its name can be ours, and it names no whole digest. The name is the path, never the
# tag, and it matches a line of the table whole.
image_signer_for() { # REF
  local name repo wf
  [[ "$1" =~ ^ghcr\.io/taipanbox/[a-z0-9._-]+([:@].*)?$ ]] || return 1
  [[ "$1" =~ ^ghcr\.io/taipanbox/([a-z0-9._-]+)(:[A-Za-z0-9_][A-Za-z0-9._-]*)?@sha256:[0-9a-f]{64}$ ]] || return 2
  while read -r name repo wf; do
    [ "$name" = "${BASH_REMATCH[1]}" ] || continue
    printf '^https://github\\.com/TAIPANBOX/%s/\\.github/workflows/%s@refs/tags/v[0-9][A-Za-z0-9._+-]*$\n' "$repo" "${wf//./\\.}"
    return 0
  done <<<"$IMAGE_SIGNERS"
  return 1
}

image_verify() {
  local ref="$1" out why name signer rc=0
  name="${ref%%@*}"
  signer="$(image_signer_for "$ref")" || rc=$?
  case "$rc" in
    0) ;;
    2) die "$ref names no digest (ghcr.io/taipanbox/<name>:<tag>@sha256:<64 hex>), so a signature on it would not say which bytes run. It was not pulled and the stack was not started. If a line in .env sets it, add the digest or remove the line" ;;
    *) die "no signer is known for $name, so it was not pulled and the stack was not started. This installer runs only the images it can hold to their own repository's release workflow. If a line in .env sets it, remove that line" ;;
  esac
  # cosign's stderr is kept, so a refusal can say whether the image has no signature or
  # cosign could not reach the services that check one.
  if ! cosign_retry "$STACK_DIR/bin/cosign" verify --certificate-identity-regexp "$signer" --certificate-oidc-issuer "$TAIPANBOX_ISSUER" "$ref"; then
    out="$COSIGN_OUT"
    why="$(grep -i -m1 'error' <<<"$out" || printf '%s' "${out%%$'\n'*}")"
    if grep -qiE 'no matching CertificateIdentity' <<<"$out"; then
      die "$name is signed, but not by the release workflow of its own repository, so it was not pulled and the stack was not started. cosign said: $why"
    elif grep -qiE 'no matching signatures|no signatures found' <<<"$out"; then
      die "$name has no signature from the release workflow of its own repository for its digest, so it was not pulled and the stack was not started"
    elif grep -qiE 'tuf|trusted root|trusted_root' <<<"$out"; then
      die "could not reach the Sigstore trust root at tuf-repo-cdn.sigstore.dev, so $name was not checked and was not pulled. This install needs outbound HTTPS to tuf-repo-cdn.sigstore.dev (see README, \"What the install needs from the network\"). cosign said: $why"
    elif grep -qi 'ghcr.io' <<<"$out"; then
      die "could not reach the registry ghcr.io to check $name, so it was not pulled. This install needs outbound HTTPS to ghcr.io. cosign said: $why"
    else
      die "could not check the signature of $name, so it was not pulled. cosign said: $why"
    fi
  fi
  note "signature verified: $name"
}

# An image compose names that is not on ghcr.io, so no signature of ours is on it. busybox and
# postgres are the tree's own, pinned by digest in compose.yaml. Anything else is the operator's
# (a local build, a line in .env, compose.override.yaml) and runs only when it is on this box
# already: put there on purpose, never pulled by this run on the word of one line. The names of
# images built here have a rule of their own (the local-images block).
image_outside() { # REF
  [[ ! "$1" =~ ^(busybox|postgres):[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}$ ]] || return 0
  if image_local_check "$1"; then return 0; fi
  docker image inspect "$1" >/dev/null 2>&1 \
    || die "$1 is not one of ours and is not on this box, so nobody checked it. It was not pulled and the stack was not started. If you chose it, run: docker pull $1. If not, remove the line that names it from .env or compose.override.yaml"
  note "$1 is not one of ours, so its signature is not checked. It runs because it is on this box already"
}
# image-verify: end

# tree-bootstrap: begin
# CLAUDE.md invariant 84. A piped install (`curl ... | bash`, so no tree beside this script) installs the LATEST
# RELEASE, and every file it uses comes from one tarball whose cosign bundle checks against this repository's own
# release workflow, on that tag. Nothing from `main` unless INSTALL_FROM_MAIN=1 says so, and then it says plainly
# that nothing was checked. It runs before anything is installed or written: it touches a temporary directory and
# nothing else, and any failure stops the run with the box as it was. A run from a clone is the operator's own
# tree and is not touched here.
#
#   STACK_TAG=vX.Y.Z       a release to install instead of the latest (still checked; invariant 68's floor
#                          refuses one below the box's)
#   STACK_RELEASE_BASE     where the release assets are fetched from (a mirror); never changes whose
#                          signature is required
#   INSTALL_FROM_MAIN=1    the main branch, unsigned and unchecked, by name only, never as a fallback
#
# The identity is exact, built from the tag the tarball is for: the release workflow of TAIPANBOX/stack-single on
# that tag. Not the images' signer: that regexp accepts any TAIPANBOX repository's release workflow.
STACK_TREE_SIGNER_PREFIX='https://github.com/TAIPANBOX/stack-single/.github/workflows/release.yml@refs/tags/'
STACK_TREE_ISSUER='https://token.actions.githubusercontent.com'
STACK_TREE_ASSET='stack-single.tar.gz'

# fetch: begin
# CLAUDE.md invariants 44 and 84. A download the install depends on is tried again, and so is a signature
# check that could not be finished, both within a time limit. Neither changes what is accepted: the hash or
# the signature is judged after the last try, on the bytes that try left. curl's own --retry covers
# timeouts, 408, 429 and 5xx, waits longer each time and obeys Retry-After, and --retry-connrefused a refused
# connection. It does not cover a connection cut in the middle of a body (18, 56, 92), so those, and a
# name or TLS failure, are tried again here. --retry-all-errors is not used: it would repeat a 404 too.
FETCH_LIMIT=300
fetch() { # OUT URL [CURL_OPTION ...]: what curl prints (-w) is printed once, from the try that worked
  local out="$1" url="$2" got rc try=1 end=$((SECONDS + FETCH_LIMIT))
  shift 2
  while :; do
    rc=0
    got="$(curl -fsS --connect-timeout 20 --speed-limit 1024 --speed-time 30 --retry 4 --retry-connrefused \
      --retry-max-time "$FETCH_LIMIT" "$@" -o "$out" "$url")" || rc=$?
    if [ "$rc" = 0 ]; then printf '%s' "$got"; return 0; fi
    case "$rc" in 6|7|16|18|28|35|52|55|56|92) ;; *) return "$rc" ;; esac
    { [ "$try" -lt 4 ] && [ "$SECONDS" -lt "$end" ]; } || return "$rc"
    sleep $((try * 2))
    try=$((try + 1))
  done
}

# What cosign says when it could not finish the check. A signature by another identity is an answer, never
# retried. "no valid bundles" was seen from ghcr.io for an image that had verified minutes before.
COSIGN_TRANSIENT='no valid bundles exist in registry|tuf|trusted root|trusted_root|dial tcp|timeout|deadline exceeded|connection reset|connection refused|broken pipe|unexpected EOF|: EOF|TLS handshake|no such host|temporary failure|too many requests|toomanyrequests|internal server error|bad gateway|service unavailable'
cosign_retry() { # COSIGN ARG...: cosign's status; what it wrote is left in COSIGN_OUT
  local rc try=1 end=$((SECONDS + 120))
  while :; do
    rc=0
    COSIGN_OUT="$("$@" 2>&1 >/dev/null)" || rc=$?
    [ "$rc" != 0 ] || return 0
    if grep -qi 'no matching CertificateIdentity' <<<"$COSIGN_OUT"; then return "$rc"; fi
    grep -qiE "$COSIGN_TRANSIENT" <<<"$COSIGN_OUT" || return "$rc"
    { [ "$try" -lt 4 ] && [ "$SECONDS" -lt "$end" ]; } || return "$rc"
    note "cosign could not finish the check (try $try of 4), trying again"
    sleep $((try * 3))
    try=$((try + 1))
  done
}
# fetch: end

# The one way out of this block once the temporary directory exists: it goes with the run, and the installer's
# own EXIT trap (which narrates a crash) is left as it is.
tree_tmp_valid() { # VALUE: whether it is a directory of exactly the name tree_bootstrap makes, and no link
  local base="${TMPDIR:-/tmp}" v="$1"
  [[ "$v" == "$base"/stack-single-tree.* ]] || return 1
  [[ "${v#"$base"/stack-single-tree.}" =~ ^[A-Za-z0-9]{8}$ ]] || return 1
  [ -d "$v" ] && [ ! -L "$v" ]
}
tree_die() {
  if tree_tmp_valid "${TREE_TMP:-}"; then rm -rf "$TREE_TMP"; fi
  die "$@"
}

tree_cosign_install() { # DIR: the pinned cosign into DIR/bin, the way tool_hold_verify fetches it into its own
  local STACK_DIR="$1"
  cosign_install
}

tree_is_beside() { # whether this script was read from a file that has the stack's tree beside it
  local src="$SELF" dir
  if [ -z "$src" ] || [ ! -f "$src" ]; then return 1; fi
  # A path, or the very name bash was handed: not a word that happens to name a file here.
  [[ "$src" == */* ]] || [ "$src" = "$0" ] || return 1
  dir="$(cd "$(dirname "$src")" 2>/dev/null && pwd)" || return 1
  [ -f "$dir/compose.yaml" ] && [ -f "$dir/install.sh" ]
}

tree_unpack() { # TARBALL DEST: refuses an absolute path, a `..`, or more than one top directory, then extracts
  local tb="$1" dest="$2" names top
  names="$(tar -tzf "$tb" 2>/dev/null)" || tree_die "the fetched tree is not a gzip tarball. Nothing was changed."
  if grep -qE '(^/|(^|/)\.\.(/|$))' <<<"$names"; then
    tree_die "the fetched tree names a path outside itself, so it was not unpacked. Nothing was changed."
  fi
  top="$(cut -d/ -f1 <<<"$names" | sort -u)"
  [ "$(grep -c . <<<"$top")" = 1 ] || tree_die "the fetched tree has more than one top directory, so it was not unpacked. Nothing was changed."
  if ! mkdir -p "$dest" || ! tar -xzf "$tb" -C "$dest" --no-same-owner --no-same-permissions; then
    tree_die "could not unpack the fetched tree. Nothing was changed."
  fi
  TREE_ROOT="$dest/$top"
  if [ ! -f "$TREE_ROOT/install.sh" ] || [ ! -f "$TREE_ROOT/compose.yaml" ]; then
    tree_die "the fetched tree has no install.sh and compose.yaml at its top. Nothing was changed."
  fi
}

tree_bootstrap() {
  local d tag base latest want got
  [ -z "${STACK_TREE_VERIFIED:-}" ] || return 0
  tree_is_beside && return 0
  if [ "${INSTALL_FROM_MAIN:-}" = 1 ] && [ -n "${STACK_TAG:-}" ]; then
    die "INSTALL_FROM_MAIN=1 and STACK_TAG=${STACK_TAG} name two trees; set one. Nothing was changed."
  fi
  command -v curl >/dev/null 2>&1 || die "a piped install needs curl to fetch its tree. Nothing was changed."
  d="$(mktemp -d "${TMPDIR:-/tmp}/stack-single-tree.XXXXXXXX")" || die "could not make a temporary directory. Nothing was changed."
  TREE_TMP="$d"
  chmod 0700 "$d"
  if [ "${INSTALL_FROM_MAIN:-}" = 1 ]; then
    say "fetching main, UNSIGNED: this is not a release, and no signature is checked"
    fetch "$d/main.tar.gz" "${STACK_MAIN_TARBALL:-https://github.com/TAIPANBOX/stack-single/archive/refs/heads/main.tar.gz}" -L \
      || tree_die "could not fetch the main branch's tree. Nothing was changed."
    tree_unpack "$d/main.tar.gz" "$d/tree"
    tree_run main-unsigned "$@"
  fi
  base="${STACK_RELEASE_BASE:-https://github.com/TAIPANBOX/stack-single/releases}"
  base="${base%/}"
  tag="${STACK_TAG:-}"
  if [ -z "$tag" ]; then
    latest="$(fetch "$d/latest.headers" "$base/latest" -I -w '%{redirect_url}' 2>/dev/null)" \
      || tree_die "could not ask $base/latest which release is the latest. Nothing was changed."
    tag="${latest##*/}"
  fi
  [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || tree_die "the release to install is '${tag:0:40}', which is not a tag of the form vX.Y.Z. Nothing was changed."
  # Whoever serves the releases also answers which one is the latest, so a mirror (or anyone in its path) could
  # name an older release that is genuinely signed. A release found that way may not be older than this script:
  # the bootstrap is the release's own install.sh, or main's, which is never behind it. STACK_TAG is the operator
  # asking for a release by name, and the box's rollback floor (invariant 68) still judges it.
  if [ -z "${STACK_TAG:-}" ] && [ "$(printf '%s\n%s\n' "${tag#v}" "$STACK_VERSION" | sort -V | head -n 1)" != "$STACK_VERSION" ]; then
    tree_die "$base/latest names $tag, older than this script ($STACK_VERSION), so it was not used. Name a release with STACK_TAG if that is the one you mean. Nothing was changed."
  fi
  say "fetching release $tag and checking its signature"
  fetch "$d/$STACK_TREE_ASSET" "$base/download/$tag/$STACK_TREE_ASSET" -L \
    || tree_die "could not fetch $STACK_TREE_ASSET of release $tag. Nothing was changed."
  fetch "$d/$STACK_TREE_ASSET.sigstore.json" "$base/download/$tag/$STACK_TREE_ASSET.sigstore.json" -L \
    || tree_die "release $tag carries no signature bundle ($STACK_TREE_ASSET.sigstore.json), so its tree was not used. Nothing was changed."
  tree_cosign_install "$d" || tree_die "could not install cosign to check the release. Nothing was changed."
  if ! cosign_retry "$d/bin/cosign" verify-blob --bundle "$d/$STACK_TREE_ASSET.sigstore.json" \
        --certificate-identity "$STACK_TREE_SIGNER_PREFIX$tag" --certificate-oidc-issuer "$STACK_TREE_ISSUER" \
        "$d/$STACK_TREE_ASSET"; then
    tree_die "the tree of release $tag does not carry a signature from this repository's release workflow on $tag, so it was not unpacked. Nothing was changed. cosign said: ${COSIGN_OUT%%$'\n'*}"
  fi
  note "signature verified: $STACK_TREE_ASSET of $tag, signed by the release workflow on $tag"
  tree_unpack "$d/$STACK_TREE_ASSET" "$d/tree"
  want="${tag#v}"
  got="$(sed -n 's/^STACK_VERSION="\([^"]*\)"$/\1/p' "$TREE_ROOT/install.sh" | head -n 1)"
  [ "$got" = "$want" ] || tree_die "release $tag carries a tree of version '${got:0:20}', not $want, so it was not used. Nothing was changed."
  tree_run "$tag" "$@"
}

# Runs the unpacked tree's install.sh as a child and ends this script with its status. Not `exec`: this way the
# temporary directory (the tree and the cosign binary) is removed whatever the tree does, a refusal before its
# section 1 included. The rest of the piped script is read first and dropped: the tree must not read it as input
# (its questions use /dev/tty), and curl, writing into a pipe nobody reads, would end with "(23)". This is a
# function, so bash has already read all of it; nothing after the call is read from stdin.
tree_run() { # LABEL ARGS...: STACK_TREE_VERIFIED for the tree, then install.sh's own arguments
  local label="$1" rc=0
  shift
  [ -t 0 ] || cat >/dev/null
  env STACK_TREE_VERIFIED="$label" STACK_TREE_TMP="$TREE_TMP" bash "$TREE_ROOT/install.sh" "$@" </dev/null || rc=$?
  if tree_tmp_valid "${TREE_TMP:-}"; then rm -rf "$TREE_TMP"; fi
  exit "$rc"
}
tree_bootstrap "$@"
# tree-bootstrap: end

# One writer of .env at a time (CLAUDE.md invariant 99): a run beside a key change would put its old pin back.
# Taken here and not above: a piped install runs the tree's own install.sh as a child, which is the run that
# writes, and which would wait for a lock its parent holds. Nothing above this line writes or keeps what .env says.
keys_lock_install
rollback_floor_check
secrets_install_guard
keys_unfinished

# ---- 0b. typed answers: where does the data go? ------------------------------
# @decided 2026-09-30: an operator chooses where typed answers come from, one
# of three, and the choice is made and checked HERE, before a package is
# installed or a file is written (invariant 6, fail before doing half the job):
#
#   TYPED_MODE=jev        the named fields of each question go to TypeSafe's
#                         hosted Jev API. Needs TYPED_JEV_KEY_FILE, the PATH of
#                         a file holding the key (never the key itself).
#   TYPED_MODE=own-model  a model server the operator runs (Ollama, vLLM).
#                         Needs TYPED_MODEL_URL (ending in /v1) and
#                         TYPED_MODEL_NAME; TYPED_MODEL_KEY_FILE is optional.
#   TYPED_MODE=off        typryx is not installed. The default.
#
# WITH_TYPED=1 with no TYPED_MODE is exactly what it was before this existed:
# typryx on its stub backend, which makes no outbound call. The installer records
# that as TYPED_MODE=stub in .env, so a plain re-run keeps the stub, and
# TYPED_MODE=off turns it off.
#
# TYPED_TRAINING=1 (@decided 2026-09-30, off by default) sets typryx's
# TYPRYX_TRAINING_DIR to a directory inside the typryxdata volume, beside the
# ledger, so the operator can fine-tune a model of their own. It needs typryx
# installed (refused otherwise), it is independent of the mode and survives a
# change of mode, and TYPED_TRAINING=0 turns it off. It writes no .env line
# unless asked: off renders exactly what it rendered before.
#
# TYPED_RISK_SIGNAL=1 (@claude 2026-10-04, from the estate audit's launcher spec; off
# by default) puts typryx in front
# of wardryx on the MCP path only: `typryx wardryx-proxy` asks typryx
# `action.risk_class` about each tool call the broker is about to make and adds
# the answer as a signal, which a `hold_if_signal` policy rule can turn into a
# hold for a person, never a deny. It needs typryx installed (refused
# otherwise, naming what to set), it is independent of the mode and survives a
# change of mode, and TYPED_RISK_SIGNAL=0 turns it off. It writes three .env
# lines only when asked: off renders exactly what it rendered before. Nothing
# seeds a policy that reads the signal; until the operator writes one the
# signal changes nothing. (gate: scripts/typed-risk-signal.sh lifts this block
# too.)
#
# A key is only ever a FILE. It is copied into ./typed (0400, owned by the uid
# typryx runs as), mounted read only, named in .env by its path inside the
# container, and never expanded into a print call, an environment value or a
# log line. (gate: scripts/typed-data-mode.sh lifts this block out and runs it.)
#
# The block is functions only, so the gate can run it on its own; the calls are
# below: typed_resolve now, typed_apply once .env exists (section 3).
# typed-mode: begin
TYPED_PLANE=off        # off | stub | jev | own-model, what this run installs
TYPED_EXPLICIT=0       # 1 when this run's environment chose or changed the mode
TYPED_SAVED_MODE=""    # what .env already holds for TYPED_MODE, if anything
TYPED_URL=""
TYPED_NAME=""
TYPED_TIMEOUT=""
TYPED_TRAIN=""         # "" (this run says nothing), 1 (log on) or 0 (log off)
TYPED_RISK=""          # "" (this run says nothing), 1 (signal on) or 0 (signal off)
TYPED_RISK_ON=0        # 1 when this box runs the risk-signal proxy after this run

# The variables compose's typryx service reads that this block owns. Dropped as
# a set when the mode changes, so a switch never leaves the old mode's lines
# behind to be read by the new one.
TYPED_OWNED=(TYPRYX_BACKEND TYPRYX_JEV_KEY_FILE TYPRYX_OPENAI_URL TYPRYX_OPENAI_MODEL TYPRYX_OPENAI_KEY_FILE TYPRYX_TIMEOUT_MS)
# The risk signal's own three lines: the flag itself, and the two values compose
# hands the MCP broker's wardryx client (mode `enforce`, URL the proxy). Apart
# from TYPED_OWNED on purpose: the signal is the operator's own choice and
# survives a change of mode, like the training log.
TYPED_RISK_OWNED=(TYPED_RISK_SIGNAL TYPED_RISK_WARDRYX_MODE TYPED_RISK_WARDRYX_URL)

typed_env_get() { # NAME: what .env holds for NAME, single quotes removed
  local v
  [ -f "$STACK_DIR/.env" ] || return 0
  v="$(sed -n "/^$1=/{s///p;q;}" "$STACK_DIR/.env")"
  v="${v%$'\r'}"   # a file with CR LF line ends
  v="${v#\'}"
  v="${v%\'}"
  printf '%s' "$v"
}

# A readable regular file with something other than whitespace in it. Prints
# nothing: what is in the file is the one thing this block never shows.
typed_file_ok() {
  [ -n "$1" ] && [ -f "$1" ] && [ -r "$1" ] && LC_ALL=C grep -q '[^[:space:]]' "$1"
}

typed_url_ok() {
  local re='^https?://[^[:space:]/?#@]+(/[^[:space:]?#@]*)?/v1$'
  case "$1" in *\'*) return 1 ;; esac   # it is written to .env between single quotes
  [[ "$1" =~ $re ]]
}

typed_set_env() { # NAME VALUE: replace or add NAME in .env, single-quoted
  local tmp
  case "$2" in *\'*|*$'\n'*|*$'\r'*) die "the value for $1 holds a quote or a line break, so it was not written to .env" ;; esac
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$tmp"
  printf "%s='%s'\n" "$1" "$2" >>"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
}

typed_forget_env() { # NAME...: drop these lines from .env
  local tmp pat
  pat="^($(IFS='|'; printf '%s' "$*"))="
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -Ev "$pat" "$STACK_DIR/.env" || true; } >"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
}

# SRC DST: a copy of a key file the container can read and nothing else can
# change. A copy rather than a mount of the operator's own file, because a bind
# mount keeps host ownership and a key the operator keeps 0600 for themselves
# is unreadable by uid 20005 (typryx, CLAUDE.md invariant 41).
typed_install_key() {
  local dir="$STACK_DIR/typed"
  mkdir -p "$dir" || die "could not create $dir"
  chmod 0755 "$dir" || die "could not set the mode of $dir"
  ( umask 077; cat "$1" >"$dir/$2.tmp" ) || die "could not copy the key file into $dir"
  chown 20005:20005 "$dir/$2.tmp" || die "could not hand the key file to the uid typryx runs as"
  chmod 0400 "$dir/$2.tmp" || die "could not set the mode of the key file"
  mv -f "$dir/$2.tmp" "$dir/$2" || die "could not put the key file in place"
  note "key file installed at $dir/$2 (read only; its contents are never shown)"
}

# Decide what this run installs, and refuse, naming what is missing, before
# anything has been touched. Sets TYPED_PLANE.
typed_resolve() {
  local want="${TYPED_MODE:-}" mode

  TYPED_SAVED_MODE="$(typed_env_get TYPED_MODE)"
  case "$TYPED_SAVED_MODE" in
    ""|jev|own-model|stub|off) ;;
    *) die ".env holds an unknown TYPED_MODE; it must be jev, own-model, stub or off. Nothing was changed." ;;
  esac
  case "$want" in
    ""|jev|own-model|off) ;;
    *) die "TYPED_MODE must be jev, own-model or off. Nothing was installed." ;;
  esac

  # @decided 2026-09-30: typryx's local training log is opt-in and off by
  # default. TYPED_TRAINING=1 turns it on, 0 turns it off again, and nothing
  # set leaves a box as it is. It is read apart from TYPED_EXPLICIT on purpose:
  # asking for the log is not choosing a mode, so it must not trip the "a
  # setting with no mode" refusal below when WITH_TYPED=1 is the stub.
  TYPED_TRAIN="${TYPED_TRAINING:-}"
  case "$TYPED_TRAIN" in
    ""|0|1) ;;
    *) die "TYPED_TRAINING must be 1 (log on) or 0 (log off). Nothing was installed." ;;
  esac

  # @claude 2026-10-04: the typed risk signal is opt-in and off by default,
  # read apart from TYPED_EXPLICIT for the training log's reason: asking for it
  # is not choosing a mode.
  TYPED_RISK="${TYPED_RISK_SIGNAL:-}"
  case "$TYPED_RISK" in
    ""|0|1) ;;
    *) die "TYPED_RISK_SIGNAL must be 1 (signal on) or 0 (signal off). Nothing was installed." ;;
  esac

  TYPED_EXPLICIT=0
  if [ -n "$want" ] || [ -n "${TYPED_JEV_KEY_FILE:-}${TYPED_MODEL_URL:-}${TYPED_MODEL_NAME:-}${TYPED_MODEL_KEY_FILE:-}${TYPED_MODEL_TIMEOUT_MS:-}" ]; then
    TYPED_EXPLICIT=1
  fi

  # The order: this run's TYPED_MODE, then a jev or own-model choice an earlier
  # run saved, then WITH_TYPED=1 or a stub an earlier run saved, then off. A
  # saved `off` is the weakest of these on purpose: an explicit WITH_TYPED=1 is a
  # newer, louder answer than "not asked for yet".
  if [ -n "$want" ]; then
    mode="$want"
  elif [ "$TYPED_SAVED_MODE" = jev ] || [ "$TYPED_SAVED_MODE" = own-model ]; then
    mode="$TYPED_SAVED_MODE"
  elif [ -n "${WITH_TYPED:-}" ] || [ "$TYPED_SAVED_MODE" = stub ]; then
    mode=stub
  else
    mode=off
  fi
  if [ "$TYPED_EXPLICIT" = 1 ] && [ -z "$want" ] && { [ "$mode" = off ] || [ "$mode" = stub ]; }; then
    die "a TYPED_* setting was given without TYPED_MODE, so it would be ignored. Set TYPED_MODE=jev or TYPED_MODE=own-model with it. Nothing was installed."
  fi
  if [ "$TYPED_TRAIN" = 1 ] && [ "$mode" = off ]; then
    die "TYPED_TRAINING=1 has no typryx to log for: typed answers are off. Set WITH_TYPED=1 or TYPED_MODE=jev or TYPED_MODE=own-model with it. Nothing was installed."
  fi

  # @decided 2026-12-09 (paraphrased, CLAUDE.md invariant 89): Jev's typed answer is a signal
  # wardryx holds on, so choosing Jev also chooses what happens when Jev does not answer: the
  # call waits for a person (the seeded rule holds when the signal is absent) rather than passing. A run
  # that names TYPED_MODE=jev turns the risk signal on unless that same run says 0. Only a run
  # that names the mode: a bare re-run keeps whatever the operator last said, an off included.
  if [ "$want" = jev ] && [ -z "$TYPED_RISK" ]; then
    TYPED_RISK=1
  fi
  if [ "$TYPED_RISK" = 1 ] && [ "$mode" = off ]; then
    die "TYPED_RISK_SIGNAL=1 has no typryx to ask: typed answers are off. Set WITH_TYPED=1 or TYPED_MODE=jev or TYPED_MODE=own-model with it. Nothing was installed."
  fi
  # What this box runs once the run is over: this run's word if it said one,
  # else what an earlier run saved, and never with typryx off.
  case "$TYPED_RISK" in
    1) TYPED_RISK_ON=1 ;;
    0) TYPED_RISK_ON=0 ;;
    *) if [ "$(typed_env_get TYPED_RISK_SIGNAL)" = 1 ]; then TYPED_RISK_ON=1; else TYPED_RISK_ON=0; fi ;;
  esac
  if [ "$mode" = off ]; then
    if [ "$TYPED_RISK_ON" = 1 ]; then
      note "TYPED_RISK_SIGNAL is saved in .env and does nothing while typed answers are off"
    fi
    TYPED_RISK_ON=0
  fi

  case "$mode" in
    off)
      if [ "$want" = off ] && [ -n "${WITH_TYPED:-}" ]; then
        note "TYPED_MODE=off: typryx is not installed, and WITH_TYPED=1 does not override it"
      fi
      ;;
    stub)
      if [ -n "${WITH_TYPED:-}" ]; then
        note "typed answers: WITH_TYPED=1 with no TYPED_MODE, so typryx runs on its stub backend (no outbound call), as before TYPED_MODE existed"
      else
        note "typed answers: the stub backend (no outbound call), kept from an earlier run. TYPED_MODE=off turns it off"
      fi
      ;;
    jev)
      if [ -n "${TYPED_JEV_KEY_FILE:-}" ]; then
        typed_file_ok "$TYPED_JEV_KEY_FILE" \
          || die "TYPED_MODE=jev: TYPED_JEV_KEY_FILE does not name a readable, non-empty file. It must be the PATH of a file holding your Jev key, never the key itself. Nothing was installed."
      elif typed_file_ok "$STACK_DIR/typed/jev-key"; then
        note "typed answers (jev): using the key file an earlier run installed in $STACK_DIR/typed"
      else
        die "TYPED_MODE=jev needs TYPED_JEV_KEY_FILE=/path/to/a/file/holding/your/Jev/key (a file, not the key itself). Nothing was installed."
      fi
      ;;
    own-model)
      TYPED_URL="${TYPED_MODEL_URL:-}"
      [ -n "$TYPED_URL" ] || TYPED_URL="$(typed_env_get TYPRYX_OPENAI_URL)"
      TYPED_NAME="${TYPED_MODEL_NAME:-}"
      [ -n "$TYPED_NAME" ] || TYPED_NAME="$(typed_env_get TYPRYX_OPENAI_MODEL)"
      [ -n "$TYPED_URL" ] \
        || die "TYPED_MODE=own-model needs TYPED_MODEL_URL, the base URL of an OpenAI-compatible server ending in /v1 (http://host.docker.internal:11434/v1 for an Ollama on this box). Nothing was installed."
      typed_url_ok "$TYPED_URL" \
        || die "TYPED_MODEL_URL must be an http or https URL with a host, no credentials, and ending in /v1 (an OpenAI-compatible base URL). Nothing was installed."
      [ -n "$TYPED_NAME" ] \
        || die "TYPED_MODE=own-model needs TYPED_MODEL_NAME, the model the server should run (qwen2.5:7b for an Ollama). Nothing was installed."
      case "$TYPED_NAME" in
        *[[:space:]]*|*\'*) die "TYPED_MODEL_NAME must not contain whitespace or a single quote. Nothing was installed." ;;
      esac
      if [ -n "${TYPED_MODEL_KEY_FILE:-}" ]; then
        typed_file_ok "$TYPED_MODEL_KEY_FILE" \
          || die "TYPED_MODEL_KEY_FILE does not name a readable, non-empty file. It must be the PATH of a file holding the server's key, never the key itself. Nothing was installed."
      fi
      # A model on a CPU answers in about two seconds (measured p50 2130 ms for
      # qwen2.5:7b on 8 vCPUs) and typryx's own default bound is 2000 ms, so
      # left alone most answers would be refused as timed out. Kept if an
      # earlier run or the operator already set one.
      TYPED_TIMEOUT="${TYPED_MODEL_TIMEOUT_MS:-}"
      [ -n "$TYPED_TIMEOUT" ] || TYPED_TIMEOUT="$(typed_env_get TYPRYX_TIMEOUT_MS)"
      [ -n "$TYPED_TIMEOUT" ] || TYPED_TIMEOUT=30000
      case "$TYPED_TIMEOUT" in
        *[!0-9]*) die "TYPED_MODEL_TIMEOUT_MS must be a whole number of milliseconds. Nothing was installed." ;;
      esac
      ;;
  esac
  if [ "$mode" != jev ] && [ -n "${TYPED_JEV_KEY_FILE:-}" ]; then
    note "TYPED_JEV_KEY_FILE is ignored: TYPED_MODE is not jev"
  fi
  if [ "$mode" != own-model ] && [ -n "${TYPED_MODEL_URL:-}${TYPED_MODEL_NAME:-}${TYPED_MODEL_KEY_FILE:-}" ]; then
    note "TYPED_MODEL_* is ignored: TYPED_MODE is not own-model"
  fi
  TYPED_PLANE="$mode"
}

# Write the decision where compose reads it. Called once .env exists. Touches
# nothing when this run chose nothing: a re-run never changes a box (invariant 2).
typed_apply() {
  case "$TYPED_PLANE" in
    off)
      [ "$TYPED_EXPLICIT" = 0 ] || typed_set_env TYPED_MODE off
      ;;
    stub)
      # A box whose mode this block has managed goes back to compose's own
      # default, the stub. A box it never managed keeps what its operator
      # wrote in .env, which is what WITH_TYPED=1 has always done. The stub is
      # recorded as TYPED_MODE=stub, so a plain re-run keeps it (invariant 18);
      # a box that already records it is left as it is.
      if [ "$TYPED_SAVED_MODE" != stub ]; then
        [ -z "$TYPED_SAVED_MODE" ] || typed_forget_env "${TYPED_OWNED[@]}"
        typed_set_env TYPED_MODE stub
      fi
      mkdir -p "$STACK_DIR/typed" || die "could not create $STACK_DIR/typed"
      ;;
    jev)
      mkdir -p "$STACK_DIR/typed" || die "could not create $STACK_DIR/typed"
      if [ "$TYPED_EXPLICIT" = 1 ]; then
        typed_forget_env "${TYPED_OWNED[@]}"
        typed_set_env TYPED_MODE jev
        typed_set_env TYPRYX_BACKEND jev
        typed_set_env TYPRYX_JEV_KEY_FILE /run/typed/jev-key
        [ -z "${TYPED_JEV_KEY_FILE:-}" ] || typed_install_key "$TYPED_JEV_KEY_FILE" jev-key
        note "typed answers: jev. The named fields of each question leave this box for TypeSafe's API"
      fi
      ;;
    own-model)
      mkdir -p "$STACK_DIR/typed" || die "could not create $STACK_DIR/typed"
      if [ "$TYPED_EXPLICIT" = 1 ]; then
        typed_forget_env "${TYPED_OWNED[@]}"
        typed_set_env TYPED_MODE own-model
        typed_set_env TYPRYX_BACKEND openai-logprobs
        typed_set_env TYPRYX_OPENAI_URL "$TYPED_URL"
        typed_set_env TYPRYX_OPENAI_MODEL "$TYPED_NAME"
        [ -z "$TYPED_TIMEOUT" ] || typed_set_env TYPRYX_TIMEOUT_MS "$TYPED_TIMEOUT"
        if [ -n "${TYPED_MODEL_KEY_FILE:-}" ]; then
          typed_install_key "$TYPED_MODEL_KEY_FILE" model-key
          typed_set_env TYPRYX_OPENAI_KEY_FILE /run/typed/model-key
        fi
        note "typed answers: own-model. Questions go to $TYPED_URL and nowhere else"
      fi
      ;;
  esac
  [ ! -d "$STACK_DIR/typed" ] || chmod 0755 "$STACK_DIR/typed" || die "could not set the mode of $STACK_DIR/typed"
  # The training log, apart from the mode: it is the operator's own record and
  # survives a change of mode. The path is inside the typryxdata volume, beside
  # the ledger (compose.yaml sets TYPRYX_LEDGER_DIR there) that holds the human
  # truths `typryx export --training` pairs the log with.
  case "$TYPED_TRAIN" in
    1)
      typed_set_env TYPRYX_TRAINING_DIR /var/lib/typryx/training
      note "typed answers: the local training log is ON (volume typryxdata, never leaves this box). Export it with the command in the README"
      ;;
    0) typed_forget_env TYPRYX_TRAINING_DIR ;;
  esac
  # The risk signal, apart from the mode like the log above. On: the flag and
  # the two values compose reads for the MCP broker's policy client. The URL is
  # the proxy, never wardryx itself; the LLM gateway keeps its own direct URL.
  case "$TYPED_RISK" in
    1)
      typed_set_env TYPED_RISK_SIGNAL 1
      typed_set_env TYPED_RISK_WARDRYX_MODE enforce
      typed_set_env TYPED_RISK_WARDRYX_URL http://typryx-wardryx-proxy:4330
      note "typed risk signal: ON. The MCP broker now asks wardryx about every tool call through typryx's proxy, enforces what wardryx decides, and needs x-fuse-agent-id on each call"
      case "$TYPED_PLANE" in
        stub) note "  the backend is the stub: its answer is a fixed pick, not a classification, so this only shows the wiring" ;;
        jev)  note "  the backend is Jev: every tool call through the broker is one metered ask at TypeSafe, capped per hour by typryx" ;;
      esac
      note "  a tool call with no signal, and one marked destructive, external_send or financial at 0.8 or more, is held for a person (policy.yaml, typed-risk-hold-when-absent); other classes or thresholds need your own hold_if_signal rule (README)"
      ;;
    0) typed_forget_env "${TYPED_RISK_OWNED[@]}" ;;
  esac
}
# typed-mode: end
# slo-signal: begin
# An agent whose error budget is spent is held for a person (CLAUDE.md invariant 66). Three things
# go together, so one flag holds them: the verdryx-slo routine that measures the budget, wardryx's
# WARDRYX_SIGNAL_EVENTS, and one rule in policy.yaml between two marker lines this block alone
# writes. Every line outside the markers is the operator's, byte for byte. wardryx reads policy.yaml
# at start, so a run that changes it restarts wardryx after `up` (section 5).
#
# On unless SLO_SIGNAL=0. SLO_HOLD_TARGET narrows the rule to one agent glob or a comma-separated list of
# them (one rule each, slo-burn-hold, slo-burn-hold-2, ...), and `none` leaves the rule out: the budget
# is measured and every decision records it, and nothing is held. Both are saved in .env and survive a
# re-run. A glob is never expanded by the shell: entries are read, not word-split.
#
# The block is functions only, so scripts/slo-signal-is-wired.sh can run it on its own.
SLO_EVENTS_FILE=/var/lib/stack/events/verdryx.ndjson
SLO_SIGNAL_ON=1
SLO_HOLD_RULE_TARGET='*'
slo_env_get() { # NAME: what .env holds for NAME, single quotes removed
  local v
  [ -f "$STACK_DIR/.env" ] || return 0
  v="$(sed -n "/^$1=/{s///p;q;}" "$STACK_DIR/.env")"
  v="${v%$'\r'}"   # a file with CR LF line ends
  v="${v#\'}"
  v="${v%\'}"
  printf '%s' "$v"
}
slo_resolve() { # reads SLO_SIGNAL and SLO_HOLD_TARGET, then .env; sets SLO_SIGNAL_ON and SLO_HOLD_RULE_TARGET
  local on="${SLO_SIGNAL:-}" target="${SLO_HOLD_TARGET:-}"
  [ -n "$on" ] || on="$(slo_env_get SLO_SIGNAL)"
  [ -n "$target" ] || target="$(slo_env_get SLO_HOLD_TARGET)"
  case "${on:-1}" in
    1) SLO_SIGNAL_ON=1 ;;
    0) SLO_SIGNAL_ON=0 ;;
    *) die "SLO_SIGNAL must be 1 (on) or 0 (off). Nothing was installed." ;;
  esac
  # Every agent is `*`: wardryx takes an id of any shape, and agent://* passes one with no scheme by. An earlier
  # release saved agent://* for the same meaning, so that is read as `*`.
  case "$target" in ''|'agent://*') target='*' ;; esac
  slo_target_check "$target"
  SLO_HOLD_RULE_TARGET="$target"
}
slo_target_check() { # LIST: none, one agent glob, or comma-separated agent globs; refuses before anything is installed
  local list="$1" entry n=0 seen=,
  local msg="SLO_HOLD_TARGET must be an agent glob such as agent://acme.example/*, a comma-separated list of them, or none. Nothing was installed."
  [ "$list" = none ] && return 0
  [ "$list" = '*' ] && return 0
  case "$list" in *,) die "$msg" ;; ,*) die "$msg" ;; esac
  local -a entries
  # read, not an unquoted expansion: a `*` in a glob must never meet pathname expansion; -d '' keeps a newline in an entry, which the next case refuses
  IFS=, read -rd '' -a entries < <(printf '%s' "$list") || true
  for entry in "${entries[@]}"; do
    case "$entry" in
      agent://*[!A-Za-z0-9._~:/*-]*) die "$msg" ;;
      agent://*) ;;
      *) die "$msg" ;;
    esac
    n=$((n + 1))
    case "$seen" in *",$entry,"*) die "$msg" ;; esac
    seen="$seen$entry,"
  done
  [ "$n" -le 16 ] || die "$msg"
  if [ "$n" -gt 1 ]; then
    case "$seen" in *,agent://\*,*) die "$msg" ;; esac
  fi
}
slo_env_drop() { # NAME: remove NAME from .env
  local tmp
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
}
slo_apply() { # writes the choice to .env; compose hands wardryx the path
  typed_set_env SLO_SIGNAL "$SLO_SIGNAL_ON"
  # Every agent is kept as agent://*, the form each release reads, so a rollback finds nothing it refuses.
  if [ "$SLO_HOLD_RULE_TARGET" = '*' ]; then typed_set_env SLO_HOLD_TARGET 'agent://*'
  else typed_set_env SLO_HOLD_TARGET "$SLO_HOLD_RULE_TARGET"; fi
  if [ "$SLO_SIGNAL_ON" = 1 ]; then
    typed_set_env WARDRYX_SIGNAL_EVENTS "$SLO_EVENTS_FILE"
  else
    slo_env_drop WARDRYX_SIGNAL_EVENTS
  fi
}
slo_policy_block() { # one rule per glob: wardryx takes one target a rule; the first keeps the name a single glob has
  local entry n=0 name
  local -a entries
  IFS=, read -rd '' -a entries < <(printf '%s' "$SLO_HOLD_RULE_TARGET") || true
  printf '%s\n' '# slo-burn-hold: begin (managed by install.sh; SLO_SIGNAL and SLO_HOLD_TARGET, invariant 66)'
  for entry in "${entries[@]}"; do
    n=$((n + 1))
    name=slo-burn-hold
    [ "$n" -eq 1 ] || name="slo-burn-hold-$n"
    printf '%s\n' \
      "- name: $name" \
      "  target: \"$entry\"" \
      '  hold_if_signal:' \
      '    name: slo_burn' \
      '    values: [exhausted, fast_burn]' \
      '    min_probability: 1'
  done
  printf '%s\n' '# slo-burn-hold: end'
}
slo_policy_apply() { # sets SLO_POLICY_CHANGED
  local tmp="policy.yaml.slo-burn.$$"
  SLO_POLICY_CHANGED=0
  [ -f policy.yaml ] || die "policy.yaml is missing, so the error-budget hold has nowhere to go. Nothing was changed."
  awk '/^# slo-burn-hold: begin/ { skip = 1; next } /^# slo-burn-hold: end/ { skip = 0; next } !skip' policy.yaml >"$tmp" \
    || die "could not read policy.yaml to manage the error-budget hold"
  if [ "$SLO_SIGNAL_ON" = 1 ] && [ "$SLO_HOLD_RULE_TARGET" != none ]; then
    if [ -s "$tmp" ] && [ "$(tail -c 1 "$tmp" | od -An -c | tr -d ' ')" != '\n' ]; then printf '\n' >>"$tmp"; fi
    slo_policy_block >>"$tmp"
  fi
  if cmp -s policy.yaml "$tmp"; then
    rm -f "$tmp"
  else
    { chmod 0644 "$tmp" && mv -f "$tmp" policy.yaml; } || die "could not write policy.yaml with the error-budget hold"
    SLO_POLICY_CHANGED=1
    if grep -q '^# slo-burn-hold: begin' policy.yaml; then
      note "error budget: policy.yaml now holds $SLO_HOLD_RULE_TARGET for a person while its budget is spent (managed slo-burn-hold rules, one per glob)"
    else
      note "error budget: policy.yaml no longer carries the hold"
    fi
  fi
}
# slo-signal: end

# routines: begin
# Two routines of the box that need an answer from .env (CLAUDE.md invariants 103 and 104). The quality drift check
# compares against a verdryx baseline somebody chose, so it runs where ROUTINE_VERDRYX_BASELINE names one and is
# removed where the name was taken away. The identity sweep names its findings under the box's trust domain, and
# idryx stops at start on one no agent id can carry (`Acme.Example`, `my_box`), so it is handed one it takes.
VERDRYX_DRIFT_ON=0
routines_resolve() { # reads ROUTINE_VERDRYX_BASELINE of this run, then .env; an empty one of this run means none
  local base="${ROUTINE_VERDRYX_BASELINE-}"
  if [ -z "${ROUTINE_VERDRYX_BASELINE+given}" ]; then
    base="$(slo_env_get ROUTINE_VERDRYX_BASELINE)"
    [ "$base" != '""' ] || base=""
  fi
  case "$base" in *\'*|*$'\n'*|*$'\r'*) die "ROUTINE_VERDRYX_BASELINE holds a quote or a line break, which .env cannot keep: name a baseline without one. Nothing was installed." ;; esac
  VERDRYX_DRIFT_ON=0
  [ -z "$base" ] || VERDRYX_DRIFT_ON=1
}
routines_apply() { # writes this run's baseline, and the sweep's trust domain only when the box's own will not do
  local td low
  if [ -n "${ROUTINE_VERDRYX_BASELINE:-}" ]; then typed_set_env ROUTINE_VERDRYX_BASELINE "$ROUTINE_VERDRYX_BASELINE"
  elif [ -n "${ROUTINE_VERDRYX_BASELINE+given}" ]; then slo_env_drop ROUTINE_VERDRYX_BASELINE; fi
  td="$(slo_env_get RECORD_TRUST_DOMAIN)"
  [ -n "$td" ] || td="${RECORD_TRUST_DOMAIN:-local}"
  low="$(printf '%s' "$td" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
  case "$low" in
    *[!a-z0-9.-]*)
      note "RECORD_TRUST_DOMAIN is not a name an agent id can carry, so the identity sweep names its findings under agent://local"
      low=local ;;
  esac
  if [ "$low" = "$td" ]; then slo_env_drop IDRYX_TRUST_DOMAIN; else typed_set_env IDRYX_TRUST_DOMAIN "$low"; fi
}
# routines: end

typed_resolve
slo_resolve
routines_resolve

# ---- 0c. the run-budget ceiling --------------------------------------------
# tokenfuse 1.5.0 (invariant 73) can clamp the budget a caller declares for a
# run. A run's budget used to be whatever the agent said in x-fuse-budget-usd,
# and the next call of an open run could widen it, so on a box with no client
# keys and no identity map the per-run ceiling was the agent's own word. The
# gateway reads TOKENFUSE_MAX_RUN_BUDGET_USD; compose.yaml sets it from
# RUN_BUDGET_CEILING_USD with a default of 5.00, which is tokenfuse's own
# default run budget, so an ordinary run is unchanged and only a caller-declared
# larger budget is clamped. A budget set in the Cloud is never clamped.
#
# One variable moves it: RUN_BUDGET_CEILING_USD, a positive number of dollars
# with at most six decimals, the one form tokenfuse reads (it exits 2 on
# anything else, and a gateway that exits at start is a stack that does not
# come up). So the value is checked HERE, before a package is installed or a
# file written, whether it came from this run's environment or was left in
# .env by a hand edit; a refusal never echoes what it was given. Nothing set
# writes nothing: a default box carries no line and compose supplies 5.00. A
# run that sets it replaces the .env line. (gate: scripts/run-budget-ceiling.sh
# lifts this block out and runs it.)
# run-budget-ceiling: begin
CEILING_SET=""   # what this run puts in .env, "" when it says nothing

ceiling_valid() { # VALUE: digits, optionally a point and 1-6 digits, above zero
  local LC_ALL=C   # [0-9] means ASCII digits here, as it does to tokenfuse
  [[ "$1" =~ ^[0-9]{1,12}(\.[0-9]{1,6})?$ ]] && [[ "$1" =~ [1-9] ]]
}

ceiling_resolve() {
  local saved=""
  CEILING_SET="${RUN_BUDGET_CEILING_USD:-}"
  if [ -n "$CEILING_SET" ] && ! ceiling_valid "$CEILING_SET"; then
    die "RUN_BUDGET_CEILING_USD must be a positive number of US dollars with at most six decimals (5 or 2.50, never 0, a sign or an exponent): tokenfuse refuses to start on anything else. Nothing was installed."
  fi
  if [ -f "$STACK_DIR/.env" ]; then
    saved="$(sed -n "/^RUN_BUDGET_CEILING_USD=/{s///p;q;}" "$STACK_DIR/.env")"
    saved="${saved%$'\r'}"
    saved="${saved#\'}"
    saved="${saved%\'}"
  fi
  if [ -n "$saved" ] && ! ceiling_valid "$saved"; then
    die ".env holds a RUN_BUDGET_CEILING_USD that is not a positive number of dollars with at most six decimals, so the gateway would refuse to start. Fix or remove that line. Nothing was changed."
  fi
}

# Write the decision where compose reads it. Called once .env exists.
ceiling_apply() {
  local tmp
  [ -n "$CEILING_SET" ] || return 0
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^RUN_BUDGET_CEILING_USD=" "$STACK_DIR/.env" || true; } >"$tmp"
  printf 'RUN_BUDGET_CEILING_USD=%s\n' "$CEILING_SET" >>"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
  note "run-budget ceiling: $CEILING_SET USD per run (a caller-declared budget above it is clamped; a Cloud budget is not)"
}
# run-budget-ceiling: end
ceiling_resolve
# key-limits: begin
# A rate on every key and a monthly budget on every unit the installer mints (CLAUDE.md invariant 93). One key per
# agent (invariant 92) splits who speaks; these bound what one key, leaked or looping, can spend: KEY_RPS calls a
# second, a bucket of KEY_BURST, KEY_CONCURRENCY in flight (tokenfuse's TOKENFUSE_KEY_RPS, _BURST, _CONCURRENCY on
# both gateways, defaults 2, 10 and 8 in compose.yaml), and UNIT_BUDGETS, unit=usd,... over the minted units
# (defaults below; a peer site's agents keep VOUCHRYX_PEER_BUDGET_USD). The run id stays the caller's: tokenfuse
# neither assigns one nor binds one, so a caller that names a new run per call is bounded by its key's rate and its
# unit's month, not by the run ceiling. UNIT_BUDGETS is checked in mint_resolve, beside the units it budgets (the
# identity-mint block). Each value is checked before anything is installed, refused by name and
# never echoed, and a value given is kept in .env for the next run.
KEY_LIMITS_SET=""    # NAME=VALUE lines this run writes to .env

key_limit_valid() { # KIND VALUE: rps (0 < n <= 1000000, three decimals), burst (1..1000000), conc (whole 1..1000000)
  local LC_ALL=C
  case "$1" in
    rps) [[ "$2" =~ ^[0-9]{1,7}(\.[0-9]{1,3})?$ ]] && [[ "$2" =~ [1-9] ]] && awk -v v="$2" 'BEGIN { exit !(v > 0 && v <= 1000000) }' ;;
    burst) [[ "$2" =~ ^[0-9]{1,7}(\.[0-9]{1,3})?$ ]] && awk -v v="$2" 'BEGIN { exit !(v >= 1 && v <= 1000000) }' ;;
    conc) [[ "$2" =~ ^[1-9][0-9]{0,6}$ ]] && [ "$2" -le 1000000 ] ;;
    *) return 1 ;;
  esac
}

key_limits_resolve() {
  local name kind v saved
  KEY_LIMITS_SET=""
  for name in KEY_RPS:rps KEY_BURST:burst KEY_CONCURRENCY:conc; do
    kind="${name#*:}"; name="${name%%:*}"
    v="${!name:-}"
    if [ -n "$v" ]; then
      key_limit_valid "$kind" "$v" || die "$name is not a value tokenfuse reads (KEY_RPS: calls a second above 0 and at most 1000000, at most three decimals; KEY_BURST: 1 to 1000000; KEY_CONCURRENCY: a whole number 1 to 1000000). Its value is not printed. Nothing was installed."
      KEY_LIMITS_SET="$KEY_LIMITS_SET$name=$v"$'\n'
    elif [ -f "$STACK_DIR/.env" ]; then
      saved="$(sed -n "/^$name=/{s///p;q;}" "$STACK_DIR/.env")"; saved="${saved%$'\r'}"; saved="${saved#\'}"; saved="${saved%\'}"
      [ -z "$saved" ] || key_limit_valid "$kind" "$saved" \
        || die ".env holds a $name the gateway would refuse to start on. Fix or remove that line. Nothing was changed."
    fi
  done
}

# Write what this run was given where compose and the next run read it. Called once .env exists.
key_limits_apply() {
  local line name tmp tmpd
  [ -n "$KEY_LIMITS_SET" ] || return 0
  # A copy of .env holds every secret of the box: it lives in a directory only this user can enter (mktemp -d is
  # 0700), whatever the umask, and is removed again.
  tmpd="$(mktemp -d)" || die "could not make a temporary directory to update .env"
  tmp="$tmpd/env"
  cp "$STACK_DIR/.env" "$tmp" || { rm -rf "$tmpd"; die "could not read $STACK_DIR/.env"; }
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    name="${line%%=*}"
    case "$line" in *\'*|*$'\r'*) rm -rf "$tmpd"; die "the value for $name holds a quote or a line break, so it was not written to .env" ;; esac
    { grep -v "^$name=" "$tmp" || true; } >"$tmp.n"
    printf "%s='%s'\n" "$name" "${line#*=}" >>"$tmp.n"
    mv -f "$tmp.n" "$tmp"
  done <<<"$KEY_LIMITS_SET"
  cat "$tmp" >"$STACK_DIR/.env" || { rm -rf "$tmpd"; die "could not update $STACK_DIR/.env"; }
  rm -rf "$tmpd"
  note "per-key limits and unit budgets: kept in .env (KEY_RPS, KEY_BURST, KEY_CONCURRENCY, UNIT_BUDGETS)"
}
# key-limits: end
key_limits_resolve
# costcrew-runner: begin
# CostCrew's runner (costcrew-run) spends by calling a model, and COSTCREW_CEILING
# bounds what one run may spend, in dollars: a decimal with at most two places, zero
# or more. Unset, it is 0, which spends nothing (CLAUDE.md invariant 60). The runner
# is not started here, and install.sh names it in this block alone, with the one
# call below that writes the figure to .env.
costcrew_ceiling_valid() { # VALUE: a decimal dollar figure, zero allowed, at most two places
  local LC_ALL=C
  [[ "$1" =~ ^[0-9]{1,9}(\.[0-9]{1,2})?$ ]]
}

costcrew_ceiling_resolve() { # before anything is installed: the value, given or saved, must be a figure
  local saved=""
  COSTCREW_CEILING_SET="${COSTCREW_CEILING:-}"
  if [ -n "$COSTCREW_CEILING_SET" ] && ! costcrew_ceiling_valid "$COSTCREW_CEILING_SET"; then
    die "COSTCREW_CEILING must be a decimal number of US dollars with at most two places, zero or more: 0, 25 or 25.00, never a sign, an exponent or a comma. Nothing was installed."
  fi
  if [ -f "$STACK_DIR/.env" ]; then
    saved="$(sed -n "/^COSTCREW_CEILING=/{s///p;q;}" "$STACK_DIR/.env")"
    saved="${saved%$'\r'}"
    saved="${saved#\'}"
    saved="${saved%\'}"
  fi
  if [ -n "$saved" ] && ! costcrew_ceiling_valid "$saved"; then
    die ".env holds a COSTCREW_CEILING that is not a decimal number of dollars, so the runner would refuse to start. Fix or remove that line. Nothing was changed."
  fi
  [ -n "$COSTCREW_CEILING_SET" ] || COSTCREW_CEILING_SET="${saved:-0}"
}

costcrew_ceiling_apply() { # once .env exists: writes the figure, replacing a line an earlier run wrote
  local tmp
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^COSTCREW_CEILING=" "$STACK_DIR/.env" || true; } >"$tmp"
  printf 'COSTCREW_CEILING=%s\n' "$COSTCREW_CEILING_SET" >>"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
  if [ "$COSTCREW_CEILING_SET" = 0 ]; then
    note "CostCrew runner: ceiling 0, so a run spends nothing. The runner is not started by this install."
  else
    note "CostCrew runner: ceiling $COSTCREW_CEILING_SET USD per run, the smaller of it and the console's cadence ceiling. The runner is not started by this install."
  fi
}
# costcrew-runner: end
costcrew_ceiling_resolve
[ "$(uname -m)" = "x86_64" ] || note "architecture $(uname -m): the images build from source, so this should work, but it is untested off x86_64."

# ---- 0d. the agent firewall's mode -----------------------------------------
# tokenfuse runs an agent firewall: taint tracking that judges what a run may do
# after it has read untrusted input. Its mode is TOKENFUSE_FIREWALL, one of
# enforce, shadow or off. This launcher runs it in enforce by default, from
# compose.yaml (`${TOKENFUSE_FIREWALL:-enforce}`), a decision made for every box
# (CLAUDE.md invariant 27). The one switch back is this variable.
#
# tokenfuse exits at start on any other value (crates/gateway/src/firewall.rs,
# from_env, since v1.11.1), so a misspelling stops the gateway rather than running
# it in shadow. The value is checked HERE, before a
# package is installed or a file written, whether it came from this run's
# environment or was left in .env; a refusal never echoes what it was given.
# Nothing set writes nothing: a default box carries no line and compose supplies
# enforce. A run that sets it replaces the .env line. (gate:
# scripts/firewall-is-enforce.sh lifts this block out and runs it.)
# firewall-mode: begin
FIREWALL_SET=""   # what this run puts in .env, "" when it says nothing

firewall_valid() { # VALUE: exactly one of the three modes tokenfuse reads
  case "$1" in
    off|shadow|enforce) return 0 ;;
    *) return 1 ;;
  esac
}

firewall_resolve() {
  local saved=""
  FIREWALL_SET="${TOKENFUSE_FIREWALL:-}"
  if [ -n "$FIREWALL_SET" ] && ! firewall_valid "$FIREWALL_SET"; then
    die "TOKENFUSE_FIREWALL must be enforce, shadow or off. tokenfuse refuses to start on any other value. Nothing was installed."
  fi
  if [ -f "$STACK_DIR/.env" ]; then
    saved="$(sed -n "/^TOKENFUSE_FIREWALL=/{s///p;q;}" "$STACK_DIR/.env")"
    saved="${saved%$'\r'}"
    saved="${saved#\'}"
    saved="${saved%\'}"
  fi
  if [ -n "$saved" ] && ! firewall_valid "$saved"; then
    die ".env holds a TOKENFUSE_FIREWALL that is not enforce, shadow or off, which tokenfuse refuses to start on. Fix or remove that line. Nothing was changed."
  fi
}

# Write the decision where compose reads it. Called once .env exists.
firewall_apply() {
  local tmp
  [ -n "$FIREWALL_SET" ] || return 0
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^TOKENFUSE_FIREWALL=" "$STACK_DIR/.env" || true; } >"$tmp"
  printf 'TOKENFUSE_FIREWALL=%s\n' "$FIREWALL_SET" >>"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
  note "agent firewall: $FIREWALL_SET (enforce is the default; shadow and off are the way back)"
}
# firewall-mode: end
firewall_resolve

# ---- 0e. personal data in prompts and tool arguments (PII) ------------------
# tokenfuse runs two PII scanners (email, card and phone numbers): TOKENFUSE_DLP_PII
# on the gateway and TOKENFUSE_MCP_DLP_PII on the MCP broker. This launcher runs
# both in shadow by default, from compose.yaml (`${TOKENFUSE_DLP_PII:-shadow}`), a
# decision made for every box (CLAUDE.md invariant 28). This one variable is the
# switch for both: off, mask or block.
#
# Shadow records and forwards: it adds a note to the response, and the prompt and
# the tool arguments go on unchanged. Mask rewrites them and block refuses the
# call. tokenfuse exits at start on any other value (defaults.rs,
# dlp_pii_mode_from, and main.rs for the broker, since v1.12.0), so a misspelling
# stops the gateway or the broker rather than switching detection off. The value is checked HERE, before a
# package is installed or a file written; a refusal never echoes what it was given.
# Nothing set writes nothing: a default box carries no line and compose supplies
# shadow. A run that sets it replaces the .env line. (gate:
# scripts/pii-is-shadow.sh lifts this block out and runs it.)
# pii-mode: begin
PII_SET=""   # what this run puts in .env, "" when it says nothing
# The line as compose reads it: blanks in front and `export` are passed over.
PII_LINE='^[[:blank:]]*(export[[:blank:]]+)?TOKENFUSE_DLP_PII='

pii_valid() { # VALUE: exactly one of the four modes tokenfuse reads
  case "$1" in
    off|shadow|mask|block) return 0 ;;
    *) return 1 ;;
  esac
}

# The word .env holds. The last line of the name is the one compose reads.
pii_saved() {
  local v
  [ -f "$STACK_DIR/.env" ] || return 0
  v="$(sed -nE "s/$PII_LINE//p" "$STACK_DIR/.env" | tail -n 1)"
  v="${v%$'\r'}"
  case "$v" in \'*\'|\"*\") v="${v:1:${#v}-2}" ;; esac
  printf '%s' "$v"
}

pii_resolve() {
  local saved
  PII_SET="${TOKENFUSE_DLP_PII:-}"
  if [ -n "$PII_SET" ] && ! pii_valid "$PII_SET"; then
    die "TOKENFUSE_DLP_PII must be off, shadow, mask or block. tokenfuse refuses to start on any other value. Nothing was installed."
  fi
  saved="$(pii_saved)"
  if [ -n "$saved" ] && ! pii_valid "$saved"; then
    die ".env holds a TOKENFUSE_DLP_PII that is not off, shadow, mask or block, which tokenfuse refuses to start on. Fix or remove that line. Nothing was changed."
  fi
}

# Write the decision where compose reads it. Called once .env exists.
pii_apply() {
  local tmp
  [ -n "$PII_SET" ] || return 0
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -vE "$PII_LINE" "$STACK_DIR/.env" || true; } >"$tmp"
  printf 'TOKENFUSE_DLP_PII=%s\n' "$PII_SET" >>"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
  note "personal data (PII): $PII_SET (shadow is the default; off, mask and block are the other positions)"
}
# pii-mode: end
pii_resolve

# ---- 0e, continued: files no scanner reads ------------------------------------
# A PDF, an office document, an archive, a sound or a film: tokenfuse (v1.43.0 on) refuses one where a scanner stops calls,
# and TOKENFUSE_DLP is `block` unless it is set. Pictures go on. TOKENFUSE_DLP_UNREAD is tokenfuse's own variable and the
# one switch for every gateway: `note` lets all of it go on and says so in the answer, `refuse` stops pictures too,
# `pictures` is the default (CLAUDE.md invariant 108). The word is judged HERE, before a package is installed, because tokenfuse does not start on any other. It stays in .env, so a
# run that says nothing keeps it; a default box carries no line. (gate: scripts/dlp-unread-is-the-operators.sh lifts this
# block out and runs it.)
# dlp-unread: begin
DLP_UNREAD_SET=""   # what this run puts in .env, "" when it says nothing
DLP_UNREAD_NOW=""   # what holds after it, "" for the default
DLP_UNREAD_SAID=""  # whether an older image was named
# The line as compose reads it: blanks in front and `export` are passed over.
DLP_UNREAD_LINE='^[[:blank:]]*(export[[:blank:]]+)?TOKENFUSE_DLP_UNREAD='

dlp_unread_valid() { case "$1" in pictures|refuse|note) return 0 ;; *) return 1 ;; esac; }

dlp_unread_resolve() {
  local saved=""
  DLP_UNREAD_SET="${TOKENFUSE_DLP_UNREAD:-}"
  DLP_UNREAD_NOW="$DLP_UNREAD_SET"
  if [ -n "$DLP_UNREAD_SET" ]; then
    dlp_unread_valid "$DLP_UNREAD_SET" \
      || die "TOKENFUSE_DLP_UNREAD must be exactly pictures, refuse or note. tokenfuse refuses to start on a word it does not know. Nothing was installed."
    return 0
  fi
  [ -f "$STACK_DIR/.env" ] || return 0
  # The last line of the name is the one compose reads.
  saved="$(sed -nE "s/$DLP_UNREAD_LINE//p" "$STACK_DIR/.env" | tail -n 1)"
  saved="${saved%$'\r'}"
  case "$saved" in \'*\'|\"*\") saved="${saved:1:${#saved}-2}" ;; esac
  [ -z "$saved" ] || dlp_unread_valid "$saved" \
    || die ".env holds a TOKENFUSE_DLP_UNREAD that is not exactly pictures, refuse or note. Write the word alone, with nothing after it, or remove that line, or give the word to this run. Nothing was changed."
  DLP_UNREAD_NOW="$saved"
}

# Write the decision where compose reads it. Called once .env exists.
dlp_unread_apply() {
  local tmp said
  if [ -n "$DLP_UNREAD_SET" ]; then
    tmp="$(mktemp)" || die "could not make a temporary file to update .env"
    { grep -vE "$DLP_UNREAD_LINE" "$STACK_DIR/.env" || true; } >"$tmp"
    printf 'TOKENFUSE_DLP_UNREAD=%s\n' "$DLP_UNREAD_SET" >>"$tmp"
    cat "$tmp" >"$STACK_DIR/.env" || { rm -f "$tmp"; die "could not update $STACK_DIR/.env"; }
    rm -f "$tmp"
  fi
  case "$DLP_UNREAD_NOW" in
    note)   said="go on unread, and each answer says so" ;;
    refuse) said="are refused, pictures too" ;;
    *)      said="are refused, pictures go on (TOKENFUSE_DLP_UNREAD=note lets files go on)" ;;
  esac
  note "files no scanner reads, such as PDFs: $said"
}

# LOGS IMAGE: what the gateway image of this box printed when it started. One from before v1.43.0 (a TOKENFUSE_IMAGE of the
# operator's own) passes over the word and lets every file go on: false for `refuse`, said aloud otherwise.
dlp_unread_known() {
  ! grep -qF 'documents that no scanner reads' <<<"$1" || return 0
  [ "$DLP_UNREAD_NOW" != refuse ] || return 1
  [ -z "$DLP_UNREAD_SAID" ] || return 0
  DLP_UNREAD_SAID=1
  note "files no scanner reads: what was said above does not hold here. The gateway image ($2) is older than tokenfuse v1.43.0, does not read TOKENFUSE_DLP_UNREAD and lets every file go on without a word. Move TOKENFUSE_IMAGE."
}
# dlp-unread: end
dlp_unread_resolve

# ---- 0e, continued: the countries whose personal numbers are looked for -------
# @decided 2026-12-30 (paraphrased): off until an operator turns countries on, by one setting, and every gateway and
# the MCP broker read the same file. TOKENFUSE_PII_CONFIG names tokenfuse's JSON file (its docs/13, from v1.42.0 on);
# `off` ends it. It is no secret and may hold values the operator allows, so nothing here prints what it says.
# The operator's file is read once, into a private directory, and that copy is what is judged and what is installed. It is
# kept as $STACK_DIR/pii/pii-<its sha256>.json, 0444 like the identity map, because each door runs as a uid of its own.
# A door reads it once, at start, so its NAME says what it holds: GATEWAY_PII_CONFIG in .env, and with it each door's
# environment, changes with the file, and compose makes the doors anew by itself. A run cut short leaves nothing to
# remember: the next one finds .env ahead of the doors. A file is removed only when no door reads it any more.
# GATEWAY_PII_CONFIG has another name than the operator's: compose takes a variable of the shell over .env, and the
# shell's is a path of the host.
# Checked twice, like the identity map: here, before a package is installed, and in section 3e by the gateway image
# itself, which knows the packs, before a door changes. tokenfuse does not start on a file it cannot use.
# pii-config: begin
PII_CONFIG_DIR=/etc/tokenfuse/pii   # where every door has it
PII_CONFIG_TMP=""       # the private directory of the copy
PII_CONFIG_READ=""      # the file the doors read after this run: that copy, or the one kept
PII_CONFIG_OFF=0        # 1 when this run was told off

pii_config_sum() { # FILE
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -c1-64; else shasum -a 256 "$1" | cut -c1-64; fi
}

# FILE: prints why it is no JSON object, nothing when it is, and never what it holds. A box with no python3 yet is
# told by the first character here, and by the gateway image in section 3e.
pii_config_json_why() {
  if ! command -v python3 >/dev/null 2>&1; then
    [ "$(sed -n '/[^[:space:]]/{s/^[[:space:]]*//;s/^\(.\).*/\1/p;q;}' "$1")" = "{" ] || printf 'names a file that is not a JSON object'
    return 0
  fi
  python3 -I -c '
import json, sys
def no(_): raise ValueError
try:
    whole = json.loads(open(sys.argv[1], "rb").read().decode("utf-8"), parse_constant=no)
    why = "" if isinstance(whole, dict) else "names a file that is not a JSON object"
except json.JSONDecodeError as e:
    why = "names a file that is not JSON: line %d, column %d" % (e.lineno, e.colno)
except (ValueError, RecursionError):
    why = "names a file that is not JSON in UTF-8"
sys.stdout.write(why)' "$1"
}

pii_config_resolve() {
  local why kept
  if [ "${TOKENFUSE_PII_CONFIG:-}" = off ]; then PII_CONFIG_OFF=1; return 0; fi
  if [ -n "${TOKENFUSE_PII_CONFIG:-}" ]; then
    why="$(identity_file_why "$TOKENFUSE_PII_CONFIG" 262144)"
    if [ -z "$why" ]; then
      PII_CONFIG_TMP="$(mktemp -d)" || die "could not make a private directory for the file of countries. Nothing was installed."
      PII_CONFIG_READ="$PII_CONFIG_TMP/pii.json"
      head -c 262145 <"$TOKENFUSE_PII_CONFIG" >"$PII_CONFIG_READ" || die "could not read the file TOKENFUSE_PII_CONFIG names. Nothing was installed."
      why="$(identity_file_why "$PII_CONFIG_READ" 262144)"
      [ -n "$why" ] || why="$(pii_config_json_why "$PII_CONFIG_READ")" || why="names a file that could not be read as JSON"
    fi
    [ -z "$why" ] || die "TOKENFUSE_PII_CONFIG $why. It must name tokenfuse's JSON file of countries, or be off (docs/what-comes-up.md). Nothing was installed."
    return 0
  fi
  kept="$(identity_env_get GATEWAY_PII_CONFIG)"
  [ -n "$kept" ] || return 0
  [[ "$kept" =~ ^$PII_CONFIG_DIR/pii-[0-9a-f]{64}\.json$ ]] \
    || die ".env holds a GATEWAY_PII_CONFIG this installer did not write. Give TOKENFUSE_PII_CONFIG again, or remove that line. Nothing was changed."
  PII_CONFIG_READ="$STACK_DIR/pii/${kept##*/}"
  { [ -s "$PII_CONFIG_READ" ] && [ "pii-$(pii_config_sum "$PII_CONFIG_READ").json" = "${kept##*/}" ]; } \
    || die "the file of countries .env names, $PII_CONFIG_READ, is missing or was changed where it is kept. Give the file you want as TOKENFUSE_PII_CONFIG, or TOKENFUSE_PII_CONFIG=off. Nothing was changed."
}

# After the gateway image has read the file (section 3e). The directory is there on every box, since compose mounts it.
pii_config_apply() {
  local d="$STACK_DIR/pii" name tmp
  { mkdir -p "$d" && chmod 0755 "$d"; } || die "could not make $d"
  if [ "$PII_CONFIG_OFF" = 1 ]; then
    if [ -n "$(identity_env_get GATEWAY_PII_CONFIG)" ]; then
      tmp="$(mktemp)" || die "could not make a temporary file to update .env"
      { grep -v "^GATEWAY_PII_CONFIG=" "$STACK_DIR/.env" || true; } >"$tmp"
      cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
      rm -f "$tmp"
    fi
    note "personal numbers of countries: off"
    return 0
  fi
  [ -n "$PII_CONFIG_READ" ] || return 0
  if [ -n "$PII_CONFIG_TMP" ]; then
    name="pii-$(pii_config_sum "$PII_CONFIG_READ").json"
    # The file first, then .env: a run cut short between the two leaves the doors on the file they have.
    # It may hold values the operator allows, so it is for root and the doors' group and no other account of the host.
    { cat "$PII_CONFIG_READ" >"$d/new" && chown 0:10001 "$d/new" && chmod 0440 "$d/new" && mv -f "$d/new" "$d/$name"; } \
      || die "could not put the file of countries in place in $d"
    [ "$(identity_env_get GATEWAY_PII_CONFIG)" = "$PII_CONFIG_DIR/$name" ] || identity_env_set GATEWAY_PII_CONFIG "$PII_CONFIG_DIR/$name"
    rm -rf -- "$PII_CONFIG_TMP"
    PII_CONFIG_TMP=""
    PII_CONFIG_READ="$d/$name"
  fi
  if [ "$(pii_saved)" = off ]; then
    note "personal numbers of countries: from $PII_CONFIG_READ, but TOKENFUSE_DLP_PII is off, so nothing is looked for"
  else
    note "personal numbers of countries: from $PII_CONFIG_READ, on every gateway and the MCP broker"
  fi
}

# Once compose has made the doors anew: the copies .env does not name, and nothing else an operator keeps there.
pii_config_prune() {
  local f kept
  kept="$(identity_env_get GATEWAY_PII_CONFIG)"
  for f in "$STACK_DIR"/pii/*; do
    if [ ! -f "$f" ] || [ "${f##*/}" = "${kept##*/}" ]; then continue; fi
    [[ "${f##*/}" =~ ^(new|pii-[0-9a-f]{64}\.json)$ ]] || continue
    rm -f -- "$f" || die "could not remove $f, which no door reads any more"
  done
}
# pii-config: end

# record-plane: begin
# 1.4.0 (CLAUDE.md invariant 51, D10): the record plane is a core control, so it is ON by default, from
# the pinned trailryx-node image (no build). WITH_RECORD=0 is the explicit way off. Before 1.4.0 an unset
# WITH_RECORD meant off, and WITH_RECORD=1 built trailryx from source. BUILD_FROM_SOURCE=1 still builds it.
RECORD_ON=1
record_resolve() {
  case "${WITH_RECORD:-}" in
    ""|1) RECORD_ON=1 ;;
    0) RECORD_ON=0 ;;
    *) die "WITH_RECORD must be unset or 1 (the record plane, on by default) or 0 (off), not what it was given. Nothing was installed." ;;
  esac
}
record_resolve
# record-plane: end

# ---- 0f. client keys and the identity map ------------------------------------
# Who may call the gateway, which agent ids each caller may speak as, and which
# business unit its spend lands in (tokenfuse docs/20). On by default since
# 2026-10-17: compose refuses to start the gateway without client keys, and a box
# given no files gets keys this installer mints (the block after this one,
# CLAUDE.md invariant 35). The files below are how an operator brings their own.
#
# @decided 2026-10-13 (paraphrased): the installer takes the identity map and the
# client keys as FILES that a person or an onboarding agent prepares, keeps them
# across re-runs, checks them before anything restarts, mounts the map read only
# into the gateway, and says at the end which header an agent sends. CLAUDE.md
# invariant 29.
#
#   CLIENT_KEYS_FILE=/path/keys.txt       one secret:key_id per line, the line the
#                                         console's Onboard tab prints; blank lines
#                                         and # comments are ignored
#   IDENTITY_MAP_FILE=/path/identity.json tokenfuse's identity map, JSON: units[],
#                                         keys[] and prefixes[] (docs/20)
#
# The keys go into .env (0600) as GATEWAY_CLIENT_KEYS, single-quoted, and are never
# printed. The map is copied to ./identity/identity.json, 0444 like policy.yaml:
# it names units, owners, key ids and agent patterns, and holds no secret, so any
# uid the gateway runs as can read it through the bind mount, which keeps host
# ownership. Compose mounts ./identity read only at /etc/tokenfuse/identity.
#
# Checked twice, and neither check changes the running stack:
#   here, before a package is installed: each file is a readable regular file with
#     something in it and no NUL byte; each key line is secret:key_id, split on the
#     LAST colon as tokenfuse splits it, with a secret of 24 to 256 of
#     A-Z a-z 0-9 . _ ~ + / = @ : - and a key id of 1 to 128 of A-Z a-z 0-9 . _ -
#     (no comma, quote, dollar or space can reach .env or the spec), and no secret
#     given twice; the map starts with {. A value an earlier run left in .env is
#     held to the same grammar.
#   in section 3e, after the images are there and before anything restarts: the
#     gateway image this box runs reads the pair itself, in a throwaway container
#     with no network, as the uid it runs as, so its own parser is the judge, not a
#     copy of it here. Anything it refuses to start on is refused, and so are three
#     things it only warns about: a map that configures nothing (an empty file and
#     {} read as no map at all), a map key_id no client key carries, and a client
#     key the map does not bind (under strict=enforce, which this box runs, every
#     call with it is refused 403).
# Only then is anything written. A re-run that names neither file keeps both and
# checks them again; one that names a file replaces what it names, and a changed
# map restarts the gateway, which reads the map only at start. The map can be
# turned off by removing GATEWAY_IDENTITY_MAP from .env and running docker compose
# up -d tokenfuse-gateway; the keys cannot, the gateway requires them. (gate:
# scripts/identity-files-are-checked.sh lifts this block out and runs it.)
#
# The OpenAI door (section 0g) is a second gateway with a keys file and a map of its
# own, checked by this same block, run once for that door by name: identity_door
# main or identity_door openai says which gateway the functions act on, and every
# name below (the input variables, the .env lines, the directory, the service, the
# wire the check container serves) comes from it. One block for both doors, not a
# copy per door, because two copies of a security check drift apart.
# identity-files: begin
IDENTITY_MAP_PATH=/etc/tokenfuse/identity/identity.json  # where a gateway reads it, on either door
IDENTITY_KEYS_GIVEN=0    # 1 when this run named the door's keys file
IDENTITY_KEYS_NEW=""     # the spec this run's file gives, comma-joined; never printed
IDENTITY_MAP_SRC=""      # the absolute path of the map this run was given
IDENTITY_KEYS_COUNT=0    # client keys the gateway holds after this run (0 = off)
IDENTITY_MAP_ON=0        # 1 when the gateway reads an identity map after this run
IDENTITY_MAP_CHANGED=0   # 1 when this run installed a different map
IDENTITY_STAGE=""        # this run's staging directory, from identity_check to identity_apply
IDENTITY_DOOR=""         # the door the state above belongs to: main or openai

# NAME: which gateway the functions below act on. `main` is tokenfuse-gateway on
# 4100; `openai` is tokenfuse-gateway-openai, the OpenAI door on 4110 (CLAUDE.md
# invariant 32). The state above belongs to the door named last. The door it leaves
# keeps its own as IDENTITY_<door>_<field> (IDENTITY_openai_KEYS_COUNT), saved here
# and loaded back when that door is named again. printf -v and ${!name}, which bash
# 3.2 has, and no associative array or nameref, which it does not.
IDENTITY_FIELDS="KEYS_GIVEN KEYS_NEW MAP_SRC KEYS_COUNT MAP_ON MAP_CHANGED STAGE"
identity_door() {
  local f v
  if [ -n "$IDENTITY_DOOR" ]; then
    for f in $IDENTITY_FIELDS; do
      v="IDENTITY_$f"
      printf -v "IDENTITY_${IDENTITY_DOOR}_$f" '%s' "${!v}"
    done
  fi
  case "$1" in
    main)
      ID_KEYS_FILE_VAR=CLIENT_KEYS_FILE ID_MAP_FILE_VAR=IDENTITY_MAP_FILE
      ID_KEYS_ENV=GATEWAY_CLIENT_KEYS ID_MAP_ENV=GATEWAY_IDENTITY_MAP
      ID_DIR=identity ID_SERVICE=tokenfuse-gateway ID_LABEL="the gateway" ID_CHECK=""
      ID_WIRE=anthropic ID_ROUTE=/v1/messages ID_UPSTREAM=https://api.anthropic.com/v1/messages
      ;;
    openai)
      ID_KEYS_FILE_VAR=OPENAI_DOOR_CLIENT_KEYS_FILE ID_MAP_FILE_VAR=OPENAI_DOOR_IDENTITY_MAP_FILE
      ID_KEYS_ENV=OPENAI_DOOR_CLIENT_KEYS ID_MAP_ENV=OPENAI_DOOR_IDENTITY_MAP
      ID_DIR=identity-openai ID_SERVICE=tokenfuse-gateway-openai ID_LABEL="the OpenAI door" ID_CHECK=-openai
      # The door's own upstream, from section 0g: the gateway refuses the openai
      # wire with no upstream, so its check has to start with the one it will have.
      ID_WIRE=openai ID_ROUTE=/v1/chat/completions ID_UPSTREAM="${DOOR_UPSTREAM:-}"
      ;;
    *) die "internal: identity_door was given '$1', which is neither main nor openai" ;;
  esac
  IDENTITY_DOOR="$1"
  for f in $IDENTITY_FIELDS; do
    v="IDENTITY_${1}_$f"
    case "$f" in
      KEYS_NEW|MAP_SRC|STAGE) printf -v "IDENTITY_$f" '%s' "${!v:-}" ;;
      *) printf -v "IDENTITY_$f" '%s' "${!v:-0}" ;;
    esac
  done
}

identity_env_set() { # NAME VALUE: replace or add NAME in .env, single-quoted
  local tmp
  case "$2" in *\'*|*$'\n'*|*$'\r'*) die "the value for $1 holds a quote or a line break, so it was not written to .env" ;; esac
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$tmp"
  printf "%s='%s'\n" "$1" "$2" >>"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
}

# FILE MAXBYTES: prints why FILE cannot be read as an input, nothing when it can.
identity_file_why() {
  local f="$1" size
  if [ ! -e "$f" ]; then printf 'names nothing that exists'; return 0; fi
  if [ ! -f "$f" ]; then printf 'does not name a regular file'; return 0; fi
  if [ ! -r "$f" ]; then printf 'names a file this script cannot read'; return 0; fi
  size=$(( $(wc -c <"$f") ))
  if [ "$size" -gt "$2" ]; then printf 'names a file larger than %s bytes' "$2"; return 0; fi
  if [ "$(( $(tr -d '\000' <"$f" | wc -c) ))" != "$size" ]; then printf 'names a file holding a NUL byte'; return 0; fi
  if ! LC_ALL=C grep -q '[^[:space:]]' "$f"; then printf 'names an empty file'; return 0; fi
}

# ENTRY: prints why ENTRY is not a usable secret:key_id, nothing when it is. Never
# prints the entry: the secret is the one thing this block does not show.
identity_entry_why() {
  local LC_ALL=C secret key_id re_id='^[A-Za-z0-9._-]{1,128}$' re_chars='^[A-Za-z0-9._~+/=@:-]+$'
  case "$1" in
    *:*) ;;
    *) printf 'is not secret:key_id (it has no colon)'; return 0 ;;
  esac
  secret="${1%:*}"
  key_id="${1##*:}"
  if [[ ! "$key_id" =~ $re_id ]]; then
    printf 'has a key id (after its last colon) that is not 1 to 128 of A-Z a-z 0-9 . _ -'
  elif [ "${#secret}" -lt 24 ] || [ "${#secret}" -gt 256 ]; then
    printf 'has a secret that is not 24 to 256 characters long'
  elif [[ ! "$secret" =~ $re_chars ]]; then
    printf 'has a secret with a character outside A-Z a-z 0-9 . _ ~ + / = @ : -'
  fi
}

# Decide what this run was given, and refuse, naming what is wrong and never what
# a secret is, before anything has been touched.
identity_resolve() {
  local f why line secret n=0 count=0 spec="" seen=$'\n' kept first
  [ -n "$IDENTITY_DOOR" ] || die "internal: identity_resolve ran before identity_door named a door"
  if [ -n "${!ID_KEYS_FILE_VAR:-}" ]; then
    f="${!ID_KEYS_FILE_VAR}"
    why="$(identity_file_why "$f" 262144)"
    [ -z "$why" ] || die "$ID_KEYS_FILE_VAR $why. It must name a file of secret:key_id lines (README, \"Client keys and the identity map\"). Nothing was installed."
    while IFS= read -r line || [ -n "$line" ]; do
      n=$((n + 1))
      line="${line%$'\r'}"
      line="${line#"${line%%[![:space:]]*}"}"
      line="${line%"${line##*[![:space:]]}"}"
      case "$line" in ""|"#"*) continue ;; esac
      why="$(identity_entry_why "$line")"
      [ -z "$why" ] || die "$ID_KEYS_FILE_VAR: line $n $why. Each line is secret:key_id. Nothing was installed."
      secret="${line%:*}"
      case "$seen" in
        *$'\n'"$secret"$'\n'*) die "$ID_KEYS_FILE_VAR: line $n gives a secret an earlier line already gave, and $ID_LABEL would keep only one of the two. Nothing was installed." ;;
      esac
      seen="$seen$secret"$'\n'
      spec="${spec:+$spec,}$line"
      count=$((count + 1))
    done <"$f"
    [ "$count" -gt 0 ] || die "$ID_KEYS_FILE_VAR names no key: every line in it is blank or a comment. Nothing was installed."
    [ "${#spec}" -le 65536 ] || die "$ID_KEYS_FILE_VAR gives more keys than fit in one environment value (65536 bytes). Nothing was installed."
    IDENTITY_KEYS_NEW="$spec"
    IDENTITY_KEYS_GIVEN=1
  else
    kept="$(identity_env_get "$ID_KEYS_ENV")"
    if [ -n "$kept" ]; then
      while IFS= read -r -d ',' line; do
        n=$((n + 1))
        why="$(identity_entry_why "$line")"
        [ -z "$why" ] || die ".env holds a $ID_KEYS_ENV whose entry $n $why. Give $ID_KEYS_FILE_VAR again, or remove that line. Nothing was changed."
      done <<<"$kept,"
    fi
  fi

  if [ -n "${!ID_MAP_FILE_VAR:-}" ]; then
    f="${!ID_MAP_FILE_VAR}"
    why="$(identity_file_why "$f" 1048576)"
    [ -z "$why" ] || die "$ID_MAP_FILE_VAR $why. It must name tokenfuse's identity map, a JSON file (README, \"Client keys and the identity map\"). Nothing was installed."
    first="$(sed -n '/[^[:space:]]/{s/^[[:space:]]*//;s/^\(.\).*/\1/p;q;}' "$f")"
    [ "$first" = "{" ] || die "$ID_MAP_FILE_VAR is not a JSON object: an identity map starts with {. Nothing was installed."
    IDENTITY_MAP_SRC="$(readlink -f -- "$f")" || die "could not resolve the path $ID_MAP_FILE_VAR names. Nothing was installed."
  else
    kept="$(identity_env_get "$ID_MAP_ENV")"
    if [ -n "$kept" ]; then
      [ "$kept" = "$IDENTITY_MAP_PATH" ] \
        || die ".env holds a $ID_MAP_ENV other than $IDENTITY_MAP_PATH, the one place this installer keeps the map. Fix or remove that line. Nothing was changed."
      [ -s "$STACK_DIR/$ID_DIR/identity.json" ] \
        || die ".env names an identity map and $STACK_DIR/$ID_DIR/identity.json is missing or empty, so $ID_LABEL would refuse to start. Give $ID_MAP_FILE_VAR again, or remove $ID_MAP_ENV from .env. Nothing was changed."
    fi
  fi
}

# IMAGE: the gateway image this box runs reads the pair this run will leave, the
# new file where one was given and the kept one where not, and the answer is read
# from what it prints. Called once the image is on the box and before anything
# restarts. Writes nothing outside the staging directory, which identity_apply
# moves into place or removes.
identity_check() {
  local img="$1" spec map="" stage name
  local logs="" status="" left=40 orphans unbound
  [ -n "$IDENTITY_DOOR" ] || die "internal: identity_check ran before identity_door named a door"
  # One name per STACK_DIR and door: a run cut short leaves its container behind,
  # and the next run on the same box removes it by this name before starting its
  # own. The gateway's has no door in it, the name it had before the OpenAI door.
  name="agent-stack-identity-check$ID_CHECK-$(printf '%s' "$STACK_DIR" | cksum | cut -d' ' -f1)"
  spec="$IDENTITY_KEYS_NEW"
  [ "$IDENTITY_KEYS_GIVEN" = 1 ] || spec="$(identity_env_get "$ID_KEYS_ENV")"
  if [ -n "$IDENTITY_MAP_SRC" ]; then
    map="$IDENTITY_MAP_SRC"
  elif [ -n "$(identity_env_get "$ID_MAP_ENV")" ]; then
    map="$STACK_DIR/$ID_DIR/identity.json"
  fi
  # What a run cut short left behind, for this door only (identity.check.* and
  # identity-openai.check.* do not match each other).
  rm -rf -- "${STACK_DIR:?}/$ID_DIR".check.*
  IDENTITY_STAGE=""
  IDENTITY_KEYS_COUNT=0
  IDENTITY_MAP_ON=0
  # A word of the operator's, or an image of theirs, is asked about on a first install too, which has no keys yet.
  [ -n "$spec$map${PII_CONFIG_READ:-}" ] || [ -n "${DLP_UNREAD_NOW:-}${TOKENFUSE_IMAGE:-}" ] || return 0
  [ -n "$img" ] || die "could not tell which gateway image this box runs for $ID_LABEL, so its identity files cannot be checked. Nothing was changed."
  [ -n "$ID_UPSTREAM" ] || die "internal: $ID_LABEL has no upstream to start its check with"

  # A new directory every run, never a path an earlier run removed: Docker
  # Desktop's file sharing has shown a container a re-created path as it was
  # before, an empty directory, and the gateway then reported the map missing
  # (measured 2026-10-13 on macOS; a Linux bind mount reads the path at start).
  stage="$(mktemp -d "${STACK_DIR:?}/$ID_DIR.check.XXXXXX")" || die "could not create a staging directory in $STACK_DIR"
  IDENTITY_STAGE="$stage"
  chmod 0755 "$stage" || die "could not set the mode of $stage"
  if [ -n "$map" ]; then
    cat "$map" >"$stage/identity.json" || die "could not stage the identity map"
    chmod 0444 "$stage/identity.json" || die "could not set the mode of the identity map"
  fi
  # The file of countries (section 0e), read by the same start and kept from the other accounts of the host.
  if [ -n "${PII_CONFIG_READ:-}" ]; then
    { cat "$PII_CONFIG_READ" >"$stage/pii.json" && chown 0:10001 "$stage/pii.json" && chmod 0440 "$stage/pii.json"; } || die "could not stage the file of countries"
  fi

  docker rm -f "$name" >/dev/null 2>&1 || true
  # The keys travel in this command's environment and `-e NAME` with no value,
  # never on a command line. The command is compose's own for the gateway: the
  # published image's ENTRYPOINT is the binary already, and the image
  # BUILD_FROM_SOURCE builds has none, so with no command it would not start
  # (measured 2026-10-13 with the entrypoint emptied: docker refused, no command).
  # The wire and the upstream are the door's own: the gateway refuses the openai
  # wire with no upstream, and with no network the upstream is never dialled.
  TOKENFUSE_CLIENT_KEYS="$spec" docker run -d --name "$name" --network none --user 10001:10001 \
      -e "TOKENFUSE_WIRE=$ID_WIRE" \
      -e "TOKENFUSE_UPSTREAM=$ID_UPSTREAM" \
      -e TOKENFUSE_CLIENT_KEYS \
      -e "TOKENFUSE_IDENTITY_MAP=${map:+$IDENTITY_MAP_PATH}" \
      -e "TOKENFUSE_PII_CONFIG=${PII_CONFIG_READ:+/etc/tokenfuse/identity/pii.json}" \
      -v "$stage:/etc/tokenfuse/identity:ro" \
      "$img" /usr/local/bin/tokenfuse >/dev/null \
    || die "could not start $img to check the identity files of $ID_LABEL. Nothing was changed."
  while [ "$left" -gt 0 ]; do
    logs="$(docker logs "$name" 2>&1)"
    case "$logs" in *"tokenfuse gateway listening"*) break ;; esac
    status="$(docker inspect -f '{{.State.Status}}' "$name" 2>/dev/null || true)"
    [ "$status" = running ] || [ "$status" = created ] || break
    sleep 0.5
    left=$((left - 1))
  done
  logs="$(docker logs "$name" 2>&1)"
  docker rm -f "$name" >/dev/null 2>&1 || true

  case "$logs" in
    *"tokenfuse gateway listening"*) ;;
    *)
      rm -rf -- "$stage"
      printf '%s\n' "$logs" | grep '^tokenfuse: ' | sed 's/^/   /' >&2 || true
      # tokenfuse's invariant 159 (CLAUDE.md invariant 92): an entry that can speak as more than one agent loads
      # only with "shared": true. What to do about it, in words, beside the gateway's own.
      local why159=""
      case "$logs" in
        *"refusing to start: TOKENFUSE_PII_CONFIG"*) why159=" What it refuses is the file of countries, TOKENFUSE_PII_CONFIG (TokenFuse docs/13-security-hardening.md says what the file may hold)." ;;
        *"(invariant 159)"*) why159=" A keys[] entry of the map can speak as more than one agent (a pattern ending in *, several agents, or none), and this gateway refuses that: give each agent its own key whose entry names exactly that agent, or add \"shared\": true to the entry where one process speaks for many agents and name each of them (README, \"Client keys and the identity map\")." ;;
      esac
      die "the gateway image ($img) would not start as $ID_LABEL with these identity files (its own words are above).$why159 Nothing was changed, and the running stack is as it was."
      ;;
  esac
  # A tokenfuse before v1.42.0 passes over the setting without a word.
  if [ -n "${PII_CONFIG_READ:-}" ] && ! grep -qF 'packs of personal data' <<<"$logs"; then
    rm -rf -- "$stage"
    die "the gateway image ($img) does not read TOKENFUSE_PII_CONFIG, which tokenfuse does from v1.42.0 on, so no country's numbers would be looked for. Move TOKENFUSE_IMAGE, or give TOKENFUSE_PII_CONFIG=off. Nothing was changed."
  fi
  # The gates and labs that lift this block without the word's own have nothing to ask.
  if [ -n "${DLP_UNREAD_NOW+set}" ] && ! dlp_unread_known "$logs" "$img"; then
    rm -rf -- "$stage"
    die "the gateway image ($img) does not read TOKENFUSE_DLP_UNREAD, which tokenfuse does from v1.43.0 on, so nothing would be refused. Move TOKENFUSE_IMAGE, or give another word. The running stack is as it was."
  fi
  # The wire it served, from its own start-up line: a check that started on the
  # other wire read the files as a different gateway than the one that will.
  grep -q "serving one door.*$ID_ROUTE" <<<"$logs" || {
    rm -rf -- "$stage"
    die "the check of $ID_LABEL's identity files did not serve its wire ($ID_ROUTE), so it did not read them as $ID_LABEL will. Nothing was changed."
  }
  if [ -n "$spec" ]; then
    IDENTITY_KEYS_COUNT=$(( $(printf '%s' "$spec" | tr -cd ',' | wc -c) + 1 ))
    grep -qF "client auth: ON ($IDENTITY_KEYS_COUNT key(s))" <<<"$logs" || {
      rm -rf -- "$stage"
      die "$ID_LABEL did not take all $IDENTITY_KEYS_COUNT client key(s) it was given. Nothing was changed."
    }
  fi
  if [ -n "$map" ]; then
    grep -qF 'identity map: ON (' <<<"$logs" || {
      rm -rf -- "$stage"
      die "the identity map of $ID_LABEL configures nothing: no unit, no key binding, no prefix. An empty file and {} read as no map at all, and it would run with the map off. Nothing was changed."
    }
    IDENTITY_MAP_ON=1
  fi
  # The backticks are the gateway's own quoting around a key id, matched as text.
  # shellcheck disable=SC2016
  orphans="$(sed -n 's/^tokenfuse: identity map key_id `\([^`]*\)` has no matching TOKENFUSE_CLIENT_KEYS entry.*/\1/p' <<<"$logs" | sort -u | tr '\n' ' ')"
  if [ -n "$orphans" ]; then
    rm -rf -- "$stage"
    die "the identity map of $ID_LABEL binds key id(s) ${orphans}that no client key carries, so its bindings could never match a call. Give a secret:key_id line for each in $ID_KEYS_FILE_VAR, or drop the binding. Nothing was changed."
  fi
  # shellcheck disable=SC2016  # the gateway's backticks again, matched as text
  unbound="$(sed -n 's/^tokenfuse: client key `\([^`]*\)` has no keys\[\] binding.*/\1/p' <<<"$logs" | sort -u | tr '\n' ' ')"
  if [ -n "$unbound" ]; then
    rm -rf -- "$stage"
    die "client key id(s) ${unbound}have no keys[] binding in the identity map of $ID_LABEL, and under strict=enforce, which this box runs, every call with them is refused 403. Bind each in the map, or drop it from the keys file. Nothing was changed."
  fi
}

# IMAGE LABEL MAP: names, as a warning, each keys[] entry of MAP that can speak as more than one agent and does not
# say "shared": true (CLAUDE.md invariant 92). tokenfuse v1.29.0 loaded such a map; v1.30.0, the pin since 1.17.0, refuses it at
# start (its invariant 159), so this names the keys while the operator can still change them, and a box that
# runs an older image of its own still loads it. A shell cannot read JSON, so
# python3 reads it in a throwaway container of IMAGE (the console's image, as door_units_shared does) with no
# network. A map the gateway image already refused never reaches this; a check that could not run says so and
# stops nothing, because the gateway image is the judge.
identity_many_warn() {
  local out
  [ -n "$1" ] && [ -n "$3" ] && [ -f "$3" ] || return 0
  if ! out="$(docker run --rm --network none --entrypoint python3 -v "$3:/maps/m.json:ro" "$1" -c '
import json, re
m = json.load(open("/maps/m.json"))
out = []
for k in (m.get("keys") or []) if isinstance(m, dict) else []:
    if not isinstance(k, dict):
        continue
    a = k.get("agents")
    one = isinstance(a, list) and len(a) == 1 and isinstance(a[0], str) and "*" not in a[0]
    if not one and k.get("shared") is not True:
        kid = k.get("key_id")
        out.append(kid if isinstance(kid, str) and re.fullmatch(r"[A-Za-z0-9._-]{1,128}", kid) else "(an id that is not printed)")
print(" ".join(out))
' 2>/dev/null)"; then
    note "WARNING: could not read the identity map of $2 for keys that speak for more than one agent (python3 in ${1}); tokenfuse v1.30.0 and later refuse such a key at start unless its entry says \"shared\": true"
    return 0
  fi
  [ -z "$out" ] || note "WARNING: in the identity map of $2, key id(s) $out can each speak as more than one agent and say nothing of \"shared\". tokenfuse refuses it at start since v1.30.0, the version pinned here (its invariant 159), and an older image of your own takes it, because whoever holds such a key can speak as any of those agents and spend under its budget. Give each agent its own key whose entry names exactly that agent, or add \"shared\": true where one process speaks for many (README, \"Client keys and the identity map\")"
  return 0
}

# Write what identity_check passed. Touches nothing that this run was not given:
# a re-run that names no file leaves .env and the map exactly as they were.
identity_apply() {
  local stage="$IDENTITY_STAGE"
  [ -n "$IDENTITY_DOOR" ] || die "internal: identity_apply ran before identity_door named a door"
  mkdir -p "$STACK_DIR/$ID_DIR" || die "could not create $STACK_DIR/$ID_DIR"
  chmod 0755 "$STACK_DIR/$ID_DIR" || die "could not set the mode of $STACK_DIR/$ID_DIR"
  if [ "$IDENTITY_KEYS_GIVEN" = 1 ]; then
    # The same keys again (a re-run of a minted box gives them on every run) leave
    # the line where it is: a re-run changes nothing it does not have to.
    [ "$(identity_env_get "$ID_KEYS_ENV")" = "$IDENTITY_KEYS_NEW" ] || identity_env_set "$ID_KEYS_ENV" "$IDENTITY_KEYS_NEW"
    note "client keys ($ID_LABEL): $IDENTITY_KEYS_COUNT key(s), kept in .env as $ID_KEYS_ENV (never printed)"
  fi
  if [ -n "$IDENTITY_MAP_SRC" ]; then
    if cmp -s "$stage/identity.json" "$STACK_DIR/$ID_DIR/identity.json"; then
      note "identity map ($ID_LABEL): the same as the one already installed, left as is"
    else
      mv -f "$stage/identity.json" "$STACK_DIR/$ID_DIR/identity.json" \
        || die "could not put the identity map in place"
      IDENTITY_MAP_CHANGED=1
      note "identity map ($ID_LABEL): installed at $STACK_DIR/$ID_DIR/identity.json (read only for $ID_SERVICE)"
    fi
    [ "$(identity_env_get "$ID_MAP_ENV")" = "$IDENTITY_MAP_PATH" ] \
      || identity_env_set "$ID_MAP_ENV" "$IDENTITY_MAP_PATH"
  fi
  [ -z "$stage" ] || rm -rf -- "$stage"
  IDENTITY_STAGE=""
}

# What the end of the run says about Felyx, the console's copilot, which calls
# this gateway like any agent does. With client keys on it needs a key, and
# whether it has one depends on GENARYX_COPILOT_FUSE_KEY in .env (compose hands
# it to a console from v1.1.44 on as GENARYX_COPILOT_FUSE_KEY_REF, CLAUDE.md
# invariant 16): set, Felyx presents it as x-fuse-key; empty, the default, it
# sends none and the gateway refuses it 401. The note used to say "sends no
# x-fuse-key" whatever the box held (found 2026-10-13 on a box that had given
# Felyx a key). Says nothing when client keys are off or Felyx has no provider
# key, since then it makes no call that could be refused. On a box whose keys the
# installer minted (the block below), Felyx's key is one of them and is bound, so
# the note says so and asks nothing of the operator. Prints no key value.
# (gate: scripts/felyx-through-the-gateway.sh lifts this and runs it.)
felyx_gateway_note() {
  [ "$IDENTITY_KEYS_COUNT" -gt 0 ] || return 0
  if [ "${IDENTITY_MINTED:-0}" = 1 ]; then
    printf '\n  Felyx, the console'"'"'s copilot, calls this gateway too, with the key this\n'
    printf '  installer minted for it (GENARYX_COPILOT_FUSE_KEY in .env, sent as x-fuse-key and\n'
    printf '  not printed here), bound in the identity map to its own agent id and no other.'
  elif [ -n "${GENARYX_COPILOT_FUSE_KEY:-}" ]; then
    printf '\n  Felyx, the console'"'"'s copilot, calls this gateway too. GENARYX_COPILOT_FUSE_KEY is\n'
    printf '  set, so a console from v1.1.44 on sends that key as x-fuse-key (an older one\n'
    printf '  ignores the setting and sends none). The key has to be one of the secrets in\n'
    printf '  your keys file, and with an identity map its key id needs a keys[] binding\n'
    printf '  whose agents include Felyx'"'"'s agent id, or the gateway refuses its calls\n'
    printf '  (README, "Client keys and the identity map").'
  else
    printf '\n  Felyx, the console'"'"'s copilot, calls this gateway and, with GENARYX_COPILOT_FUSE_KEY\n'
    printf '  empty (the default), sends no x-fuse-key, so while client keys are on its calls\n'
    printf '  are refused 401. To give it a key of its own, add a line for it to the keys\n'
    printf '  file, bind its key id in the identity map if you use one, and put the same\n'
    printf '  secret in %s/.env as GENARYX_COPILOT_FUSE_KEY (README, "Client keys and the\n' "$STACK_DIR"
    printf '  identity map").'
  fi
}
# identity-files: end

# ---- 0f, continued: keys for a box that was given none ---------------------------
# @decided 2026-10-17 (paraphrased): close the agent-security findings of the
# 2026-10-17 review, defaults first. The gateway never answers an unnamed caller:
# compose refuses to start it without GATEWAY_CLIENT_KEYS, and a box given no keys
# file gets keys this installer mints itself (CLAUDE.md invariant 35):
#
#   felyx   the console's copilot, bound to exactly agent://<td>/genaryx/felyx; its
#           secret is GENARYX_COPILOT_FUSE_KEY in .env, which the console sends
#   agents  the operator's own agent, bound to exactly agent://<td>/agents/operator (invariant 92); its secret is
#           GATEWAY_AGENT_KEY in .env and the file $STACK_DIR/agent-key (0600), whose
#           PATH the end of the run prints, never the key
#
# <td> is RECORD_TRUST_DOMAIN (from .env, else this run's environment, else local),
# the domain compose already names Felyx in. The agents' pattern stops short of
# Felyx's id, so an agent cannot speak as the copilot. The map has a unit each and no
# budget: it binds and attributes, and a budget is the operator's decision. A secret
# already in .env is never rewritten; an absent or empty one is minted with gen. The
# spec and the map are rebuilt from .env on every run, the same bytes each time, so a
# re-run restarts nothing, and they go through section 3e exactly like an operator's
# files: the gateway image reads them before anything restarts.
# GATEWAY_IDENTITY_MINTED=1 in .env says the installer owns them. An operator's own
# files replace them, both files together, because the minted map binds the minted
# key ids and nothing else. (gate: scripts/metered-doors-require-keys.sh lifts this
# block out and runs it.)
# identity-mint: begin
MINT_ON=0              # 1 when this run's client keys and map are the installer's own
MINT_DOMAIN=""         # the trust domain the minted map names
MINT_MAP=""            # the map composed for section 3e, removed once it is installed
IDENTITY_MINTED=0      # 1 when the gateway runs minted keys after this run
# The monthly budget of each minted unit unless UNIT_BUDGETS says otherwise (CLAUDE.md invariant 93, the key-limits block).
KEY_LIMITS_DEFAULT_BUDGETS="console=50,agents=100,drills=10,broker=25,install-check=5,costcrew=50"
KEY_LIMITS_UNITS="$(printf '%s' "$KEY_LIMITS_DEFAULT_BUDGETS" | sed 's/=[^,]*//g; s/,/ /g')"   # the units the installer mints

# LIST: why a UNIT_BUDGETS list is not unit=usd,... over the minted units, each once, above 0; nothing when it is.
unit_budgets_why() {
  local LC_ALL=C e u v seen=" "
  local -a es
  [ -n "$1" ] || { printf 'is empty'; return 0; }
  case "$1" in *$'\n'*|*$'\r'*) printf 'holds a line break'; return 0 ;; esac
  case "$1" in ,*|*,|*,,*) printf 'holds an empty entry between its commas'; return 0 ;; esac
  IFS=, read -r -a es <<<"$1"
  for e in "${es[@]}"; do
    u="${e%%=*}"; v="${e#*=}"
    [ "$u" != "$e" ] || { printf 'holds an entry that is not unit=usd'; return 0; }
    [ "$u" != peer ] || { printf 'names unit peer, whose budget is VOUCHRYX_PEER_BUDGET_USD'; return 0; }
    case " $KEY_LIMITS_UNITS " in *" $u "*) ;; *) printf 'names a unit that is not one of: %s' "$KEY_LIMITS_UNITS"; return 0 ;; esac
    case "$seen" in *" $u "*) printf 'names unit %s twice' "$u"; return 0 ;; esac
    seen="$seen$u "
    { [[ "$v" =~ ^[0-9]{1,9}(\.[0-9]{1,6})?$ ]] && [[ "$v" =~ [1-9] ]]; } \
      || { printf 'gives unit %s a budget that is not a number of US dollars a month above 0 with at most six decimals' "$u"; return 0; }
  done
}

# UNIT_BUDGETS, from this run or kept in .env, checked before anything is installed; a value given is kept (the
# key-limits block's key_limits_apply writes it). Refused by name, never echoed.
mint_budgets_resolve() {
  local why saved
  if [ -n "${UNIT_BUDGETS+x}" ]; then
    why="$(unit_budgets_why "$UNIT_BUDGETS")"
    [ -z "$why" ] || die "UNIT_BUDGETS $why. It is unit=usd,... (for example agents=100,drills=10), each unit once; unset it to keep the budgets in force. Its value is not printed. Nothing was installed."
    KEY_LIMITS_SET="${KEY_LIMITS_SET:-}UNIT_BUDGETS=$UNIT_BUDGETS"$'\n'
  elif [ -f "$STACK_DIR/.env" ]; then
    saved="$(sed -n "/^UNIT_BUDGETS=/{s///p;q;}" "$STACK_DIR/.env")"; saved="${saved%$'\r'}"; saved="${saved#\'}"; saved="${saved%\'}"
    [ -z "$saved" ] || [ -z "$(unit_budgets_why "$saved")" ] \
      || die ".env holds a UNIT_BUDGETS that is not unit=usd,... over the minted units. Fix or remove that line. Nothing was changed."
  fi
}
MINT_AGENT_NAMES=""    # the operator's named agents (AGENT_NAMES, or what .env kept), space-separated
MINT_REMINT=0          # 1 when this run mints the agents' key again (CLAUDE.md invariant 92)
# A key speaks for one agent (CLAUDE.md invariant 92, tokenfuse invariant 159): the next tokenfuse refuses at start
# a keys[] entry that can speak as more than one agent unless it says "shared": true, because whoever holds such a
# key can name any of those agents and spend under its identity and budget. Only a process that speaks for many
# agents by design holds a shared key, and its entry names exactly those agents. The fire drills speak as these ids:
# the agent_id values of the pinned mockryx image's scenarios, its broker drills and this box's own copy
# (drill-scenarios/); scripts/a-key-speaks-for-one-agent.sh compares both lists with the image.
MINT_DRILL_AGENTS="agent://mockryx.local/allow-list-rehearsal agent://mockryx.local/rehearsal/game-day agent://mockryx.local/rehearsal/game-day-429 agent://mockryx.local/rehearsal/game-day-5xx agent://mockryx.local/rehearsal/game-day-timeout agent://mockryx.local/rehearsal/notetaker agent://mockryx.local/rehearsal/ops-helper agent://mockryx.local/rehearsal/payments-bot agent://mockryx.local/rehearsal/reaction-chain agent://mockryx.local/rehearsal/researcher agent://mockryx.local/rehearsal/support-bot agent://mockryx.local/rehearsal/tier1-bot"
MINT_DRILLS_BROKER_AGENTS="agent://mockryx.local/rehearsal/notetaker agent://mockryx.local/rehearsal/support-bot agent://mockryx.local/rehearsal/tool-hold agent://ungranted.invalid/rehearsal/no-grant"

# UNIT: the monthly budget of a minted unit: UNIT_BUDGETS (this run, else .env), else the default.
unit_budget_of() {
  local list e
  list="${UNIT_BUDGETS:-}"
  [ -n "$list" ] || list="$(identity_env_get UNIT_BUDGETS 2>/dev/null || true)"
  for e in ${list//,/ } ${KEY_LIMITS_DEFAULT_BUDGETS//,/ }; do
    [ "${e%%=*}" = "$1" ] && { printf '%s' "${e#*=}"; return 0; }
  done
  return 1
}

# KEY_ID UNIT AGENT...: one keys[] entry of the map. It says "shared": true exactly when it names more than one
# agent or a pattern, the entries the next tokenfuse loads only with that word, and names every agent it speaks for.
mint_key_entry() {
  local id="$1" unit="$2" a list="" shared=""
  shift 2
  for a in "$@"; do list="$list${list:+, }\"$a\""; done
  if [ "$#" -gt 1 ]; then
    shared=', "shared": true'
  else
    case "${1:-}" in *'*'*) shared=', "shared": true' ;; esac
  fi
  printf '{"key_id": "%s", "unit": "%s"%s, "agents": [%s]}' "$id" "$unit" "$shared" "$list"
}

# SPEC ID: the secret of the entry for key id ID in a secret:key_id,... list, nothing when there is none.
mint_spec_secret() {
  local IFS=',' e
  for e in $1; do
    if [ "${e##*:}" = "$2" ]; then printf '%s' "${e%:*}"; return 0; fi
  done
  return 0
}

# Section 0f: the operator's named agents, from AGENT_NAMES (comma-separated, `none` for none) or what .env kept.
# Each gets a key of its own; a value that is not a list of names is refused before anything is installed, and a
# value the operator gave is never printed.
mint_names_resolve() {
  local raw from n seen="" count=0
  local -a ns
  if [ -n "${AGENT_NAMES:-}" ]; then raw="$AGENT_NAMES"; from="AGENT_NAMES"; else raw="$(identity_env_get GATEWAY_AGENT_NAMES)"; from="GATEWAY_AGENT_NAMES in .env (AGENT_NAMES from an earlier run)"; fi
  [ "$raw" != none ] || raw=""
  case "$raw" in
    *$'\n'*|*$'\r'*) die "$from holds a line break. Its value is not printed. Nothing was installed." ;;
  esac
  if [ -n "$raw" ]; then
    case "$raw" in
      ,*|*,|*,,*) die "$from holds an empty name between its commas. Its value is not printed. Nothing was installed." ;;
    esac
    IFS=, read -r -a ns <<<"$raw"
    for n in "${ns[@]}"; do
      [[ "$n" =~ ^[a-z0-9][a-z0-9-]{0,62}$ ]] \
        || die "$from holds an entry that is not an agent name (a-z, 0-9 and -, starting with a letter or a digit, at most 63 characters, comma separated). Its value is not printed. Nothing was installed."
      [ "$n" != none ] \
        || die "$from names none inside a list; none alone clears the names. Nothing was installed."
      [ "$n" != operator ] \
        || die "$from names operator, the agent the agents' key (agent-key) already speaks for. Leave it out. Nothing was installed."
      case " $seen " in *" $n "*) die "$from names the agent $n twice. Nothing was installed." ;; esac
      seen="$seen $n"
      count=$((count + 1))
    done
    [ "$count" -le 64 ] || die "$from names more than 64 agents. Give the rest your own keys file and identity map (README, \"Client keys and the identity map\"). Nothing was installed."
  fi
  MINT_AGENT_NAMES="${seen# }"
}

mint_env_forget() { # NAME: drop NAME's line from .env
  local tmp
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
}

# Section 0f, after identity_resolve and before anything is installed: whether this
# run mints, refusing a pair that cannot work. Writes nothing.
mint_resolve() {
  local LC_ALL=C marker keys map td
  [ "$IDENTITY_DOOR" = main ] || die "internal: mint_resolve ran with the ${IDENTITY_DOOR:-no} door selected"
  mint_budgets_resolve
  marker="$(identity_env_get GATEWAY_IDENTITY_MINTED)"
  keys="$(identity_env_get GATEWAY_CLIENT_KEYS)"
  map="$(identity_env_get GATEWAY_IDENTITY_MAP)"
  case "$marker" in
    ""|1) ;;
    *) die ".env holds a GATEWAY_IDENTITY_MINTED other than 1. Fix or remove that line. Nothing was changed." ;;
  esac
  case "$(identity_env_get GATEWAY_KEYS_PER_AGENT)" in
    ""|1) ;;
    *) die ".env holds a GATEWAY_KEYS_PER_AGENT other than 1. Fix or remove that line. Nothing was changed." ;;
  esac
  MINT_ON=0
  if [ "$marker" = 1 ]; then
    if [ -n "${CLIENT_KEYS_FILE:-}" ] && [ -z "${IDENTITY_MAP_FILE:-}" ]; then
      die "this box's client keys were minted by the installer, and the map it wrote binds those keys only. Give IDENTITY_MAP_FILE with CLIENT_KEYS_FILE, a map that binds your keys. Nothing was installed."
    fi
    if [ -z "${CLIENT_KEYS_FILE:-}" ] && [ -n "${IDENTITY_MAP_FILE:-}" ]; then
      die "this box's client keys were minted by the installer, and your map would not bind them. Give CLIENT_KEYS_FILE with IDENTITY_MAP_FILE. Nothing was installed."
    fi
    [ -n "${CLIENT_KEYS_FILE:-}" ] || MINT_ON=1
  elif [ -n "${CLIENT_KEYS_FILE:-}" ] || [ -n "$keys" ]; then
    MINT_ON=0
  elif [ -n "${IDENTITY_MAP_FILE:-}" ]; then
    die "IDENTITY_MAP_FILE needs CLIENT_KEYS_FILE: the gateway requires client keys, and a map's bindings name keys this box does not have. Give both, or neither and the installer mints keys and a map. Nothing was installed."
  elif [ -n "$map" ]; then
    die ".env names an identity map (GATEWAY_IDENTITY_MAP) and holds no client keys, and the gateway now requires them. Give CLIENT_KEYS_FILE with IDENTITY_MAP_FILE, or remove GATEWAY_IDENTITY_MAP from .env and the installer mints keys and a map. Nothing was changed."
  else
    MINT_ON=1
  fi
  if [ "$MINT_ON" != 1 ]; then
    [ -z "${AGENT_NAMES:-}" ] \
      || die "AGENT_NAMES mints a key for each named agent, and this box's client keys are your own files, which the installer never writes. Give each agent a line in your keys file and an entry in your identity map naming exactly that agent. Nothing was installed."
    return 0
  fi
  mint_names_resolve
  td="$(identity_env_get RECORD_TRUST_DOMAIN)"
  [ -n "$td" ] || td="${RECORD_TRUST_DOMAIN:-local}"
  [[ "$td" =~ ^[A-Za-z0-9.-]{1,253}$ ]] \
    || die "RECORD_TRUST_DOMAIN must be a name of A-Z a-z 0-9 . and -: the keys this installer mints are bound to agent ids in it. Nothing was installed."
  [ "$td" != ungranted.invalid ] \
    || die "RECORD_TRUST_DOMAIN is ungranted.invalid, the domain of the broker drill that must be refused, so an agent of this box could speak as it. Give another name. Nothing was installed."
  [ "$td" != mockryx.local ] \
    || die "RECORD_TRUST_DOMAIN is mockryx.local, the domain the fire drills' key is bound to, so an agent of this box could speak as a drill. Give another name. Nothing was installed."
  MINT_DOMAIN="$td"
}

# NAME: a secret in .env under NAME, minted when the line is absent or empty. A value
# already there is kept byte for byte: an agent holding it keeps working.
mint_env_secret() {
  [ -z "$(identity_env_get "$1")" ] || return 0
  identity_env_set "$1" "$(gen 40)"
  note "minted $1 into .env (never printed)"
}

# Section 3, once .env exists: the secrets, the spec and the map, handed to section
# 3e as if they were the operator's files.
mint_prepare() {
  local felyx agents drills costcrew broker why seen s bid bsecret bbind bc_spec="" bc_units="" bc_keys=""
  local n nk_old nk_new="" named_spec="" named_keys=""
  [ "$MINT_ON" = 1 ] || return 0
  mint_env_secret GENARYX_COPILOT_FUSE_KEY
  # The agents' key an earlier release minted spoke for every agent under agents/, so any agent the operator
  # handed it to can hold it. Bound now to the operator's agent alone, it would let each of them speak as that
  # agent, so it is minted again, once (CLAUDE.md invariant 92); GATEWAY_KEYS_PER_AGENT=1 records that it was.
  MINT_REMINT=0
  if [ "$(identity_env_get GATEWAY_KEYS_PER_AGENT)" != 1 ] && [ -n "$(identity_env_get GATEWAY_AGENT_KEY)" ]; then
    identity_env_set GATEWAY_AGENT_KEY ""
    MINT_REMINT=1
  fi
  mint_env_secret GATEWAY_AGENT_KEY
  [ "$MINT_REMINT" != 1 ] \
    || note "the agents' key spoke for every agent under agent://$MINT_DOMAIN/agents/; it speaks for agent://$MINT_DOMAIN/agents/operator alone now, so it was minted again (the gateway refuses the old one once this run has installed the new key set). Give each other agent its own key with AGENT_NAMES (README, \"Client keys and the identity map\")"
  mint_env_secret GATEWAY_DRILLS_KEY
  # The operator's named agents (AGENT_NAMES): one key each, agent-<name>, kept in .env as GATEWAY_AGENT_KEYS and
  # in agent-keys/<name>. A key already there is kept byte for byte; a name dropped loses its key.
  nk_old="$(identity_env_get GATEWAY_AGENT_KEYS)"
  for n in $MINT_AGENT_NAMES; do
    s="$(mint_spec_secret "$nk_old" "agent-$n")"
    if [ -z "$s" ]; then
      s="$(gen 40)"
      note "minted a key for agent://$MINT_DOMAIN/agents/$n into GATEWAY_AGENT_KEYS in .env and agent-keys/$n (never printed)"
    fi
    why="$(identity_entry_why "$s:agent-$n")"
    [ -z "$why" ] || die "GATEWAY_AGENT_KEYS in .env, the key of the agent $n, $why. Remove that entry and the installer mints one. Nothing was started."
    nk_new="$nk_new${nk_new:+,}$s:agent-$n"
    named_spec="$named_spec,$s:agent-$n"
    named_keys="$named_keys"$',\n    '"$(mint_key_entry "agent-$n" agents "agent://$MINT_DOMAIN/agents/$n")"
  done
  if [ "$nk_new" != "$nk_old" ]; then
    if [ -n "$nk_new" ]; then identity_env_set GATEWAY_AGENT_KEYS "$nk_new"; else mint_env_forget GATEWAY_AGENT_KEYS; fi
  fi
  if [ "$(identity_env_get GATEWAY_AGENT_NAMES)" != "$(printf '%s' "$MINT_AGENT_NAMES" | tr ' ' ',')" ]; then
    if [ -n "$MINT_AGENT_NAMES" ]; then identity_env_set GATEWAY_AGENT_NAMES "$(printf '%s' "$MINT_AGENT_NAMES" | tr ' ' ',')"; else mint_env_forget GATEWAY_AGENT_NAMES; fi
  fi
  # The CostCrew runner's key exists only when a run may spend: a ceiling above 0
  # (the costcrew-runner block). At 0 the key is dropped, so no unused credential is ever
  # accepted by the gateway (CLAUDE.md invariant 60).
  costcrew_on=0
  case "${COSTCREW_CEILING_SET:-0}" in *[1-9]*) costcrew_on=1 ;; esac
  costcrew=""
  if [ "$costcrew_on" = 1 ]; then
    mint_env_secret GATEWAY_COSTCREW_KEY
    costcrew="$(identity_env_get GATEWAY_COSTCREW_KEY)"
  else
    mint_env_forget GATEWAY_COSTCREW_KEY
  fi
  felyx="$(identity_env_get GENARYX_COPILOT_FUSE_KEY)"
  agents="$(identity_env_get GATEWAY_AGENT_KEY)"
  drills="$(identity_env_get GATEWAY_DRILLS_KEY)"
  why="$(identity_entry_why "$felyx:felyx")"
  [ -z "$why" ] || die "GENARYX_COPILOT_FUSE_KEY in .env, Felyx's client key, $why. Empty that line and the installer mints one. Nothing was started."
  why="$(identity_entry_why "$agents:agents")"
  [ -z "$why" ] || die "GATEWAY_AGENT_KEY in .env, the agents' client key, $why. Empty that line and the installer mints one. Nothing was started."
  why="$(identity_entry_why "$drills:drills")"
  [ -z "$why" ] || die "GATEWAY_DRILLS_KEY in .env, the fire drills' key, $why. Empty that line and the installer mints one. Nothing was started."
  if [ "$costcrew_on" = 1 ]; then
    why="$(identity_entry_why "$costcrew:costcrew")"
    [ -z "$why" ] || die "GATEWAY_COSTCREW_KEY in .env, the CostCrew runner's client key, $why. Empty that line and the installer mints one. Nothing was started."
  fi
  # The broker's own key exists only with agent tokens on (agent_tokens_apply mints it).
  broker=""
  if [ "${AGENT_TOKENS_ON:-0}" = 1 ]; then broker="$(identity_env_get GATEWAY_BROKER_KEY)"; fi
  seen=""
  for s in "$felyx" "$agents" "$drills" ${costcrew:+"$costcrew"} ${broker:+"$broker"} $(printf '%s' "$nk_new" | tr ',' '\n' | sed 's/:[^:]*$//'); do
    case " $seen " in
      *" $s "*) die "two of the client keys in .env (GENARYX_COPILOT_FUSE_KEY, GATEWAY_AGENT_KEY, GATEWAY_DRILLS_KEY, GATEWAY_COSTCREW_KEY, GATEWAY_AGENT_KEYS) hold the same secret, so one agent could speak as another. Empty one of those lines and the installer mints a new one. Nothing was started." ;;
    esac
    seen="$seen $s"
  done
  # The broker's static callers (invariant 75): each key the broker admits without a token is also a gateway key of
  # the same id and secret, bound as narrowly as its caller. The secrets are the broker's own, from TOKENFUSE_MCP_KEYS
  # (written before this runs), so a re-run builds the same spec and the same map. With agent tokens off too: from
  # tokenfuse v1.30.0 the broker holds every static key it admits to the gateway's map and refuses one the map does
  # not bind (key_has_no_unit_binding), and a key the map binds must be one the gateway holds (section 3e).
  for bid in $(broker_static_ids); do
    bbind="$(broker_caller_binding "$bid")"
    if [ -z "$bbind" ] && broker_caller_covered "$bid" "$felyx:felyx,$agents:agents,$drills:drills${costcrew:+,$costcrew:costcrew}${broker:+,$broker:broker}"; then continue; fi
    [ -n "$bbind" ] || die "the MCP broker admits the static key $bid, which this installer did not mint, so it cannot say which agent ids the gateway's key for it may speak as. The broker asks the gateway with that caller's own key, and a key the gateway does not hold is refused there. Give CLIENT_KEYS_FILE with IDENTITY_MAP_FILE (your keys file holds a line '<secret>:$bid' with the broker's secret, and your map binds it), or take $bid out of TOKENFUSE_MCP_KEYS in $STACK_DIR/.env. Nothing was started."
    bsecret="$(client_key_secret "$(identity_env_get TOKENFUSE_MCP_KEYS)" "$bid")"
    why="$(identity_entry_why "$bsecret:$bid")"
    [ -z "$why" ] || die "the MCP broker's key $bid in TOKENFUSE_MCP_KEYS (.env), $why. Remove that entry and the installer mints one. Nothing was started."
    case " $seen " in
      *" $bsecret "*) die "the MCP broker's key $bid holds the same secret as a gateway client key, so one caller could speak as another. Remove that entry of TOKENFUSE_MCP_KEYS and the installer mints a new one. Nothing was started." ;;
    esac
    seen="$seen $bsecret"
    bc_spec="$bc_spec,$bsecret:$bid"
    case "${bbind%%|*}" in
      drills) ;;
      *) bc_units="$bc_units"$',\n    '"{\"id\": \"${bbind%%|*}\", \"name\": \"The installer's own checks of the MCP broker\", \"budget_usd_month\": $(unit_budget_of "${bbind%%|*}")}" ;;
    esac
    # shellcheck disable=SC2086  # the binding's agent ids, one word each
    bc_keys="$bc_keys"$',\n    '"$(mint_key_entry "$bid" "${bbind%%|*}" ${bbind#*|})"
  done
  MINT_MAP="$(mktemp)" || die "could not make a temporary file for the minted identity map"
  {
    # Every minted unit carries a monthly budget (CLAUDE.md invariant 93): UNIT_BUDGETS, else the defaults.
    printf '{\n  "units": [\n    {"id": "console", "name": "Felyx, the console copilot", "budget_usd_month": %s},\n    {"id": "agents", "name": "The operator agents", "budget_usd_month": %s},\n    {"id": "drills", "name": "The fire drills", "budget_usd_month": %s}' \
      "$(unit_budget_of console)" "$(unit_budget_of agents)" "$(unit_budget_of drills)"
    [ -z "$broker" ] || printf ',\n    {"id": "broker", "name": "The MCP broker, relaying tool-call checks", "budget_usd_month": %s}' "$(unit_budget_of broker)"
    printf '%s' "$bc_units"
    if [ "$costcrew_on" = 1 ]; then
      printf ',\n    {"id": "costcrew", "name": "The CostCrew runner, through the gateway", "budget_usd_month": %s}' "$(unit_budget_of costcrew)"
    fi
    # A peer site's agents spend here in unit peer, with the budget VOUCHRYX_PEER_BUDGET_USD names
    # (CLAUDE.md invariant 91); without peer agents there is no such unit.
    [ -z "${VX_PEER_BUDGET:-}" ] || printf ',\n    {"id": "peer", "name": "A peer site agents (VOUCHRYX_PEER_AGENTS)", "budget_usd_month": %s}' "$VX_PEER_BUDGET"
    # One key per agent (CLAUDE.md invariant 92): felyx, the operator's agent and the broker each name one id; the
    # drills are one process speaking for many, so they say shared and name exactly those agents; the crew's runner
    # speaks for whichever analysts the operator hires in the console, so it names the crew's namespace, shared, and
    # no other agent of the domain. The broker names the operator's agent alone and no peer site's agent: the
    # gateway's tool-call check reads no map, and a peer agent's token carries unit peer, which the gateway refuses
    # 403 unit_contradicts_map once a key names that agent in another unit (CLAUDE.md invariant 91).
    printf '\n  ],\n  "keys": [\n    %s,\n    %s,\n    ' \
      "$(mint_key_entry felyx console "agent://$MINT_DOMAIN/genaryx/felyx")" \
      "$(mint_key_entry agents agents "agent://$MINT_DOMAIN/agents/operator")"
    # shellcheck disable=SC2086  # the drills' agent ids, one word each
    mint_key_entry drills drills $MINT_DRILL_AGENTS
    [ -z "$broker" ] || printf ',\n    %s' "$(mint_key_entry broker broker "agent://$MINT_DOMAIN/agents/operator")"
    if [ "$costcrew_on" = 1 ]; then
      printf ',\n    %s' "$(mint_key_entry costcrew costcrew "agent://$MINT_DOMAIN/costcrew/*")"
    fi
    printf '%s' "$bc_keys"
    printf '%s' "$named_keys"
    printf '\n  ]\n}\n'
  } >"$MINT_MAP" || die "could not write the minted identity map"
  IDENTITY_KEYS_NEW="$felyx:felyx,$agents:agents,$drills:drills${costcrew:+,$costcrew:costcrew}${broker:+,$broker:broker}$bc_spec$named_spec"
  IDENTITY_KEYS_GIVEN=1
  IDENTITY_MAP_SRC="$MINT_MAP"
}

# Section 3e, after identity_apply wrote the spec and installed the map: the agents'
# key in its own file for the operator, and the marker. On a box the operator took
# over, the marker goes and the file is left where it is.
mint_apply() {
  local f="$STACK_DIR/agent-key" agents
  [ -z "$MINT_MAP" ] || rm -f "$MINT_MAP"
  MINT_MAP=""
  if [ "$MINT_ON" != 1 ]; then
    IDENTITY_MINTED=0
    if [ -n "$(identity_env_get GATEWAY_IDENTITY_MINTED)" ]; then
      mint_env_forget GATEWAY_IDENTITY_MINTED
      note "client keys: yours now, from the files you gave; the minted keys are no longer accepted ($f is left in place)"
    fi
    return 0
  fi
  agents="$(identity_env_get GATEWAY_AGENT_KEY)"
  [ -n "$agents" ] || die "internal: mint_apply found no GATEWAY_AGENT_KEY in .env"
  if [ ! -f "$f" ] || [ "$(cat "$f")" != "$agents" ]; then
    ( umask 077; printf '%s\n' "$agents" >"$f.tmp" ) || die "could not write the agents' key to $f"
    mv -f "$f.tmp" "$f" || die "could not put the agents' key in place at $f"
    note "the agents' client key: in $f (0600), never printed"
  fi
  chmod 0600 "$f" || die "could not set the mode of $f"
  mint_named_files
  [ "$(identity_env_get GATEWAY_IDENTITY_MINTED)" = 1 ] || identity_env_set GATEWAY_IDENTITY_MINTED 1
  [ "$(identity_env_get GATEWAY_KEYS_PER_AGENT)" = 1 ] || identity_env_set GATEWAY_KEYS_PER_AGENT 1
  IDENTITY_MINTED=1
}

# The named agents' keys, one file each in agent-keys/ (0600, the directory 0700), the secret .env holds for
# agent-<name>. A file of a name no longer named is removed; the directory is the installer's own.
mint_named_files() {
  local dir="$STACK_DIR/agent-keys" spec n s e base
  spec="$(identity_env_get GATEWAY_AGENT_KEYS)"
  [ ! -L "$dir" ] || die "$dir is a link, and this installer writes the named agents' keys into a directory of its own, never through a link. Remove it and run again. Nothing was started."
  if [ -n "$MINT_AGENT_NAMES" ]; then
    mkdir -p "$dir" || die "could not make $dir for the named agents' keys"
    chmod 0700 "$dir" || die "could not set the mode of $dir"
  fi
  [ -d "$dir" ] || return 0
  for n in $MINT_AGENT_NAMES; do
    s="$(mint_spec_secret "$spec" "agent-$n")"
    [ -n "$s" ] || die "internal: no key in GATEWAY_AGENT_KEYS for the agent $n"
    [ ! -d "$dir/$n" ] || die "$dir/$n is a directory, where the key of the agent $n goes as a file. Remove it and run again. Nothing was started."
    if [ -L "$dir/$n" ] || [ ! -f "$dir/$n" ] || [ "$(cat "$dir/$n")" != "$s" ]; then
      ( umask 077; printf '%s\n' "$s" >"$dir/.$n.tmp" ) || die "could not write the key of the agent $n"
      mv -f "$dir/.$n.tmp" "$dir/$n" || die "could not put the key of the agent $n in place"
    fi
    chmod 0600 "$dir/$n" || die "could not set the mode of $dir/$n"
  done
  for e in "$dir"/* "$dir"/.[!.]*; do
    [ -e "$e" ] || [ -L "$e" ] || continue
    base="${e##*/}"
    case " $MINT_AGENT_NAMES " in *" $base "*) continue ;; esac
    rm -f -- "$e" || die "could not remove $e, the key of an agent AGENT_NAMES no longer names"
    note "removed agent-keys/$base: AGENT_NAMES no longer names that agent, and its key is refused from this run on"
  done
  [ -n "$MINT_AGENT_NAMES" ] || rmdir "$dir" 2>/dev/null || true
}

# What the end of the run says about the minted keys: the file and the ids, never a
# secret. Says nothing on a box running the operator's own keys.
# KEY_ID: what the closing report says of a static key under agent tokens, which admit one only by name (invariant 47).
mint_static_mark() {
  [ "${AGENT_TOKENS_ON:-0}" = 1 ] || return 0
  if static_keep_ok "$1"; then printf '  (admitted: STATIC_KEY_IDS names it)'; else printf '  (not admitted: STATIC_KEY_IDS=%s on every run admits it, or the agent uses a token)' "$1"; fi
}

mint_reach_note() {
  [ "${IDENTITY_MINTED:-0}" = 1 ] || return 0
  local n
  printf '\n  Client keys are ON, minted by this installer because it was given no keys file.\n'
  printf '  Each key speaks for one agent (CLAUDE.md invariant 92). Every call to the gateway carries\n\n'
  printf '      x-fuse-key       the agent'"'"'s own key (not printed here)\n'
  printf '      x-fuse-agent-id  the one agent that key names\n'
  printf '      x-fuse-run-id    its run, as before\n\n'
  printf '  agent://%s/agents/operator  %s%s\n' "$MINT_DOMAIN" "$STACK_DIR/agent-key" "$(mint_static_mark agents)"
  for n in $MINT_AGENT_NAMES; do
    printf '  agent://%s/agents/%s  %s%s\n' "$MINT_DOMAIN" "$n" "$STACK_DIR/agent-keys/$n" "$(mint_static_mark "agent-$n")"
  done
  if [ "${AGENT_TOKENS_ON:-0}" = 1 ]; then
    printf '\n  A key above opens the gateway only. The MCP broker has keys of its own, and an agent reaches it with an\n'
    printf '  agent token (README, "Client keys and the identity map").\n'
  fi
  printf '\n  A call with no key, or one the gateway does not hold, is refused 401, and a key\n'
  printf '  speaking as any other agent is refused 403 identity_mismatch. To give another agent\n'
  printf '  a key, name it in AGENT_NAMES (comma-separated, kept for the next run), or bring a\n'
  printf '  keys file and an identity map, both together (README, "Client keys and the identity map").'
}
# identity-mint: end

# ---- 0h. the provider key each door holds (CLAUDE.md invariant 39) ------------------
# @decided 2026-10-17 (paraphrased): the gateway holds the provider key, not the agent.
# A door reads its provider key from a file this installer writes, mode 0400 and owned
# by that door's own uid (compose.yaml's `user:` for it: 20010 for tokenfuse-gateway,
# 20011 for tokenfuse-gateway-openai), mounted read only into that door alone:
# ./upstream/anthropic for tokenfuse-gateway and ./upstream/openai for the OpenAI door
# (compose.yaml). The operator gives the key as a FILE, ANTHROPIC_KEY_FILE or
# OPENAI_KEY_FILE, the way the typed plane's key is given (section 0b): the path, never
# the bytes. A refusal never prints what it was given. Who pays is the operator's word,
# never a side effect (@claude 2026-10-19, under the owner's delegation): a key the
# gateway holds pays for EVERY agent's calls and refuses a caller's own key, so a box
# that has only GENARYX_COPILOT_KEY in .env (the key Felyx held before 1.2.0) is stopped
# before anything is changed, and told the two explicit ways on: ANTHROPIC_KEY_FILE, or
# GATEWAY_HOLDS_COPILOT_KEY=1 to move that same .env value into the gateway's file. 1.2.0
# and 1.3.0 moved it silently; a key file they wrote stays and is re-owned to its door.
# With no file the gateway forwards the caller's own key as before and says so at
# startup, and the closing report says it is not brokered.
# gate: scripts/no-provider-key-outside-the-gateway.sh.
# upstream-key: begin
UP_ANTHROPIC_SRC=""   # the file ANTHROPIC_KEY_FILE names, checked by upstream_resolve
UP_OPENAI_SRC=""      # the file OPENAI_KEY_FILE names, checked by upstream_resolve
UP_ADOPT_COPILOT=0    # 1 when the operator said GATEWAY_HOLDS_COPILOT_KEY=1
# Each door's uid, as compose.yaml runs it; the gate holds the two equal.
UP_UID_ANTHROPIC=20010   # tokenfuse-gateway
UP_UID_OPENAI=20011      # tokenfuse-gateway-openai

upstream_why() { # FILE: why FILE cannot hold a provider key, nothing when it can. Never prints it.
  local LC_ALL=C f="$1" k
  [ -e "$f" ] || { printf 'does not exist'; return 0; }
  [ -f "$f" ] || { printf 'is not a regular file'; return 0; }
  [ -r "$f" ] || { printf 'is not readable'; return 0; }
  k="$(head -c 4097 "$f" 2>/dev/null)" || { printf 'could not be read'; return 0; }
  [ "${#k}" -le 4096 ] || { printf 'is over 4096 bytes'; return 0; }
  [ -n "$k" ] || { printf 'is empty'; return 0; }
  [[ "$k" != *[![:graph:]]* ]] || { printf 'holds a space or a control character, which a provider key does not'; return 0; }
}

# Section 0h, before anything is installed: refuses a file that cannot hold a key.
upstream_resolve() {
  local why
  if [ -n "${ANTHROPIC_KEY_FILE:-}" ]; then
    why="$(upstream_why "$ANTHROPIC_KEY_FILE")"
    [ -z "$why" ] || die "ANTHROPIC_KEY_FILE $why, so it cannot be the provider key the gateway holds. It names a file that holds the key, not the key itself. Nothing was installed."
    UP_ANTHROPIC_SRC="$ANTHROPIC_KEY_FILE"
  fi
  if [ -n "${OPENAI_KEY_FILE:-}" ]; then
    why="$(upstream_why "$OPENAI_KEY_FILE")"
    [ -z "$why" ] || die "OPENAI_KEY_FILE $why, so it cannot be the OpenAI door's provider key. It names a file that holds the key, not the key itself. Nothing was installed."
    UP_OPENAI_SRC="$OPENAI_KEY_FILE"
  fi
  case "${GATEWAY_HOLDS_COPILOT_KEY:-0}" in
    1) UP_ADOPT_COPILOT=1 ;;
    0|"") ;;
    *) die "GATEWAY_HOLDS_COPILOT_KEY must be 1 or unset, and the value it holds is not printed. Nothing was installed." ;;
  esac
  # Who pays is never changed in silence: Felyx's old key alone, with no key file and no
  # word from the operator, stops the run here, before anything is written.
  if [ -z "$UP_ANTHROPIC_SRC" ] && [ "$UP_ADOPT_COPILOT" = 0 ] \
     && [ ! -f "$STACK_DIR/upstream/anthropic/key" ] && [ -f "$STACK_DIR/.env" ] \
     && [ -n "$(identity_env_get GENARYX_COPILOT_KEY)" ]; then
    die "this box's .env holds GENARYX_COPILOT_KEY, the provider key Felyx used before 1.2.0. Since 1.2.0 the gateway holds the provider key itself and pays for every agent's calls with it, refusing a caller's own key, so that key is moved only when you say so. Nothing was installed. Either let the gateway hold it: GATEWAY_HOLDS_COPILOT_KEY=1 ./install.sh (the .env value is moved into the gateway's key file, never printed), or ANTHROPIC_KEY_FILE=<a file holding the key> ./install.sh. Or keep each caller paying with its own key: remove the GENARYX_COPILOT_KEY line from .env, and Felyx has no model until a key file is given."
  fi
}

upstream_put() { # KEY DIR UID: DIR/key holds KEY, 0400, owned by UID:10001. Never prints KEY.
  local k="$1" dir="$2" uid="$3" tmp
  [ -n "$uid" ] || die "upstream_put was not told whose key the file in $dir is"
  tmp="$dir/.key.tmp"
  ( umask 077; printf '%s' "$k" >"$tmp" ) || die "could not write the provider key into $dir"
  if ! { chown "$uid:10001" "$tmp" && chmod 0400 "$tmp" && mv -f "$tmp" "$dir/key"; }; then
    die "could not put the provider key in place in $dir (mode 0400, uid $uid)"
  fi
}

upstream_own() { # FILE UID: an existing key file goes to its door, 0400. 1.2.0 and 1.3.0 gave it uid 10001.
  [ -f "$1" ] || return 0
  { chown "$2:10001" "$1" && chmod 0400 "$1"; } || die "could not give $1 to uid $2 (mode 0400)"
}

# Section 3, once .env exists: the two directories every compose run mounts, the key
# files, and the .env lines that tell each door where its file is. The directories
# exist on every box so compose never creates one as root.
upstream_apply() {
  local k
  mkdir -p "$STACK_DIR/upstream/anthropic" "$STACK_DIR/upstream/openai" "$STACK_DIR/upstream/bedrock" \
    || die "could not make the provider key directories under $STACK_DIR/upstream"
  chmod 0755 "$STACK_DIR/upstream" "$STACK_DIR/upstream/anthropic" "$STACK_DIR/upstream/openai" "$STACK_DIR/upstream/bedrock" \
    || die "could not set the mode of the provider key directories"
  if [ -n "$UP_ANTHROPIC_SRC" ]; then
    k="$(head -c 4096 "$UP_ANTHROPIC_SRC")" || die "could not read ANTHROPIC_KEY_FILE"
    upstream_put "$k" "$STACK_DIR/upstream/anthropic" "$UP_UID_ANTHROPIC"
    note "the Anthropic key: in $STACK_DIR/upstream/anthropic/key (0400, uid $UP_UID_ANTHROPIC, never printed)"
  elif [ "$UP_ADOPT_COPILOT" = 1 ] && [ ! -f "$STACK_DIR/upstream/anthropic/key" ] && [ -n "$(identity_env_get GENARYX_COPILOT_KEY)" ]; then
    k="$(identity_env_get GENARYX_COPILOT_KEY)"
    upstream_put "$k" "$STACK_DIR/upstream/anthropic" "$UP_UID_ANTHROPIC"
    note "as GATEWAY_HOLDS_COPILOT_KEY=1 asked, the Anthropic key Felyx held in .env (GENARYX_COPILOT_KEY) is now in $STACK_DIR/upstream/anthropic/key (0400, uid $UP_UID_ANTHROPIC, never printed); the gateway pays for every agent's calls with it; the .env line stays, unused, until you remove it"
  fi
  upstream_own "$STACK_DIR/upstream/anthropic/key" "$UP_UID_ANTHROPIC"
  if [ -f "$STACK_DIR/upstream/anthropic/key" ]; then
    identity_env_set GATEWAY_UPSTREAM_KEY_FILE /run/upstream/key
  else
    mint_env_forget GATEWAY_UPSTREAM_KEY_FILE
  fi
  if [ -n "$UP_OPENAI_SRC" ]; then
    k="$(head -c 4096 "$UP_OPENAI_SRC")" || die "could not read OPENAI_KEY_FILE"
    upstream_put "$k" "$STACK_DIR/upstream/openai" "$UP_UID_OPENAI"
    note "the OpenAI door's key: in $STACK_DIR/upstream/openai/key (0400, uid $UP_UID_OPENAI, never printed)"
  fi
  upstream_own "$STACK_DIR/upstream/openai/key" "$UP_UID_OPENAI"
  # The Bedrock key (invariant 90): the same door, a directory of its own, so compose mounts
  # it only while the door forwards to Bedrock and never hands it to another provider.
  if [ -n "${BEDROCK_KEY_SRC:-}" ]; then
    k="$(head -c 4096 "$BEDROCK_KEY_SRC")" || die "could not read BEDROCK_KEY_FILE"
    upstream_put "$k" "$STACK_DIR/upstream/bedrock" "$UP_UID_OPENAI"
    note "the Bedrock door's key: in $STACK_DIR/upstream/bedrock/key (0400, uid $UP_UID_OPENAI, never printed)"
  fi
  upstream_own "$STACK_DIR/upstream/bedrock/key" "$UP_UID_OPENAI"
  # The door reads the key of the provider it forwards to, and no other.
  if [ -f "$STACK_DIR/upstream/${DOOR_PROVIDER:-openai}/key" ]; then
    identity_env_set OPENAI_DOOR_UPSTREAM_KEY_FILE /run/upstream/key
  else
    mint_env_forget OPENAI_DOOR_UPSTREAM_KEY_FILE
  fi
}

# What the closing report says about the provider key. Says whether the gateway holds
# it and where the file is, never the key.
upstream_reach_note() {
  if [ -f "$STACK_DIR/upstream/anthropic/key" ]; then
    printf '\n  The gateway holds the Anthropic key itself, in %s/upstream/anthropic/key (0400,\n' "$STACK_DIR"
    printf '  uid %s). An agent presents its gateway key and no provider key. A provider key\n' "$UP_UID_ANTHROPIC"
    printf '  sent by a caller is refused 401 provider_credential_refused (CLAUDE.md invariant 39).'
  else
    printf '\n  The gateway holds no provider key: it forwards the caller'"'"'s own key, as before, and\n'
    printf '  says so at startup. Give ANTHROPIC_KEY_FILE to hold the key on the gateway (CLAUDE.md\n'
    printf '  invariant 39).'
  fi
}
# upstream-key: end

# ---- 3b-agent. agent tokens: vouchryx enrols one agent, the doors verify its token ----
# agent-tokens: begin
# @decided 2026-10-19 (paraphrased, decision D8): agent tokens are the default credential.
# An agent presents a short-lived, sender-constrained token of its own, and the two doors
# that take one (the gateway and the MCP broker) run require: a static client key is refused
# unless its key id is named on an allow-list. WITH_AGENT_TOKENS=0 is the explicit way out:
# the doors run off, static keys are admitted as before, and the closing report calls that
# weaker (CLAUDE.md invariant 47). On, vouchryx starts with the delegation plane (invariant
# 15's profile, but no trusted issuer is invented: the agent's own registry line is the
# trust), enrols ONE agent, the doors verify its token offline for their own audience against
# a revocation list that fails closed, and wardryx verifies the token itself (wardryx 2.3.0)
# rather than taking the door's word for who the agent is. A stopped agent is one vouchryx
# revocation.
#
# What this does NOT do, named here and in the report: vouchryx reads its registry from one
# environment variable, so this installer enrols one agent per box (the operator's,
# `agent://<td>/agents/operator`). The enrolment secret never reaches .env or a log: it lives
# in $STACK_DIR/agent-token.key (0600), and .env holds only its SHA-256 digest.
#
# The broker's own gateway client key (taint relay, tokenfuse invariant 123) is minted only
# on a box the installer gives keys to (MINT_ON): a box with its own keys file must add a
# `broker` line itself, so the installer never edits a file it did not write.
AGENT_TOKENS_ON=0        # 1 when this run turns agent tokens on (the default)
DELEGATION_ON=0          # 1 when vouchryx runs this run: WITH_DELEGATION or agent tokens
AGENT_TOKEN_AGENT=""     # the one agent enrolled: agent://<td>/agents/operator
EXISTING_GATEWAY_IDS=""  # the gateway client key ids this box had before this run
EXISTING_MCP_IDS=""      # the broker's client key ids this box had before this run
STATIC_KEY_IDS_LIST=""   # STATIC_KEY_IDS as validated words, set by agent_tokens_resolve
STATIC_GATEWAY_LIST=""   # what this run wrote to TOKENFUSE_AGENT_TOKENS_STATIC_KEYS
STATIC_MCP_LIST=""       # what this run wrote to TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS
REMOVED_STATIC_IDS=""    # the installer's own agents and drills ids a re-run did not keep (1.4.0)

# The key id of each secret:key_id entry in SPEC, one per line. A key id is the text after
# the LAST colon, as tokenfuse splits it. Nothing here echoes a secret.
client_key_ids() {
  local IFS=',' e
  for e in $1; do
    e="${e##*:}"
    [ -z "$e" ] || printf '%s\n' "$e"
  done
}

# NAME: .env holds a line for NAME, whatever its value (an empty value is a line too).
identity_env_has() {
  [ -f "$STACK_DIR/.env" ] && grep -q "^$1=" "$STACK_DIR/.env"
}

# FILE: the `<secret>:broker` lines of a keys file, comments and blank lines skipped. Never printed.
keys_file_broker_lines() {
  grep -v -E '^[[:space:]]*(#|$)' "$1" | grep -E ':broker[[:space:]]*$' || true
}

# FILE: the secret of the first broker line of a keys file, and nothing else.
keys_file_broker_secret() {
  keys_file_broker_lines "$1" | head -1 | sed -e 's/:broker[[:space:]]*$//'
}

# FILE: the identity map binds a key id `broker` (a keys[] entry with that key_id).
identity_map_binds_broker() {
  grep -q -E '"key_id"[[:space:]]*:[[:space:]]*"broker"' "$1"
}

# FILE: the identity map binds a key in unit `agents` (a keys[] entry with that unit), the unit vouchryx
# enrols the operator agent in (VOUCHRYX_AGENTS below).
identity_map_has_agents_unit() {
  grep -q -E '"unit"[[:space:]]*:[[:space:]]*"agents"' "$1"
}

# The broker's static callers are gateway keys too (CLAUDE.md invariant 75). Refused here, before anything is
# installed, what can be told without the secrets: a minted box cannot bind an id this installer did not mint, and
# a box with its own files needs a line and a map binding for each static key the broker admits, or
# ADD_BROKER_KEY=1 for the lines. The secrets are compared in section 3, when the broker's keys exist. With agent
# tokens off as well: from tokenfuse v1.30.0 the broker refuses a static key the gateway's map does not bind.
broker_callers_resolve() {
  local bid bmissing=""
  if [ "$MINT_ON" = 1 ]; then
    for bid in $(broker_static_ids); do
      [ -n "$(broker_caller_binding "$bid")" ] || broker_caller_covered "$bid" "$(identity_env_get GATEWAY_CLIENT_KEYS)" \
        || die "the MCP broker admits the static key $bid, which this installer did not mint, so it cannot say which agent ids the gateway's key for it may speak as. The broker asks the gateway with that caller's own key, and a key the gateway does not hold is refused there. Give CLIENT_KEYS_FILE with IDENTITY_MAP_FILE (your keys file holds a line '<secret>:$bid' with the broker's secret, and your map binds it), or take $bid out of TOKENFUSE_MCP_KEYS in $STACK_DIR/.env. Nothing was installed."
    done
  elif [ -z "${CLIENT_KEYS_FILE:-}" ]; then
    # Agent tokens off on a box whose keys an earlier run took from the operator's files, kept in .env and the kept
    # map: each static key the broker admits must already be there, with the broker's secret (compared in section 3).
    for bid in $(broker_static_ids); do
      { [ -n "$(client_key_secret "$(identity_env_get GATEWAY_CLIENT_KEYS)" "$bid")" ] \
        && identity_map_binds_id "$STACK_DIR/identity/identity.json" "$bid"; } \
        || die "the MCP broker admits the static key $bid, and the client keys and identity map this box keeps from your files do not hold and bind it. From tokenfuse v1.30.0 the broker refuses a static key the gateway's map does not bind. Run again with CLIENT_KEYS_FILE=<your keys file> IDENTITY_MAP_FILE=<your identity map>, the map binding $(broker_caller_hint "$bid") and the file holding a line '<secret>:$bid' with the broker's secret (TOKENFUSE_MCP_KEYS in $STACK_DIR/.env; ADD_BROKER_KEY=1 appends the line). Nothing was installed."
    done
  else
    for bid in $(broker_static_ids future); do
      if [ -n "${IDENTITY_MAP_FILE:-}" ] && ! identity_map_binds_id "$IDENTITY_MAP_FILE" "$bid"; then
        die "your identity map does not bind key_id $bid, a static key the MCP broker admits. The broker asks the gateway's tool-call check with that caller's own key, so the gateway must hold it and bind it. Add $(broker_caller_hint "$bid") to the file named by IDENTITY_MAP_FILE, and a line '<secret>:$bid' to your keys file (the secret the broker holds for it, in TOKENFUSE_MCP_KEYS of $STACK_DIR/.env; ADD_BROKER_KEY=1 appends the lines), then run again. Nothing was installed."
      fi
      [ -n "$(keys_file_id_secrets "$CLIENT_KEYS_FILE" "$bid")" ] || bmissing="$bmissing $bid"
    done
    if [ -n "$bmissing" ] && [ "${ADD_BROKER_KEY:-}" != 1 ]; then
      die "the MCP broker admits the static key(s)${bmissing}, and your keys file holds no line for them. The broker asks the gateway's tool-call check with that caller's own key, so the gateway must hold each one too, or every tool call from it is refused (the check fails closed). Add a line '<secret>:<id>' for each to your keys file, with the secret the broker holds (TOKENFUSE_MCP_KEYS in $STACK_DIR/.env), and bind each in your identity map, or run again with ADD_BROKER_KEY=1 and the installer appends the lines to your file, keeping its mode. Nothing was installed."
    fi
  fi
}

# Section 0, before anything is installed: refuses a value it does not read, and a pair
# it cannot honour. Writes nothing. Runs after mint_resolve, which decides MINT_ON.
agent_tokens_resolve() {
  local td id
  # The delegation plane runs for its own switch as well as for agent tokens.
  [ -z "${WITH_DELEGATION:-}" ] || DELEGATION_ON=1
  case "${WITH_AGENT_TOKENS:-}" in
    ""|1) ;;
    0)
      # An agent reads the web through the MCP broker (G2.1), and the broker labels the run through the gateway with
      # its own client key, which exists only with agent tokens. Scopyx is on no network an agent is on.
      if [ -n "${WITH_EGRESS:-}" ] || [ -n "${WITH_BROWSER:-}" ]; then
        die "WITH_EGRESS and WITH_BROWSER need agent tokens: an agent reads the web through the MCP broker, which labels the run with the broker's own gateway key, and that key exists only with agent tokens on. Unset WITH_AGENT_TOKENS, or unset WITH_EGRESS and WITH_BROWSER. Nothing was installed."
      fi
      broker_callers_resolve
      return 0 ;;
    *) die "WITH_AGENT_TOKENS must be unset or 1 (agent tokens on, the default) or 0 (off: static keys only, the weaker way out), not what it was given. Nothing was installed." ;;
  esac
  AGENT_TOKENS_ON=1
  DELEGATION_ON=1
  td="$(identity_env_get RECORD_TRUST_DOMAIN)"
  [ -n "$td" ] || td="${RECORD_TRUST_DOMAIN:-local}"
  if ! { [[ "$td" =~ ^[A-Za-z0-9.-]{1,253}$ ]] && [ "$td" != mockryx.local ] && [ "$td" != ungranted.invalid ]; }; then
    die "RECORD_TRUST_DOMAIN must be a name of A-Z a-z 0-9 . and - other than mockryx.local and ungranted.invalid, because the agent's id is in it. Nothing was installed."
  fi
  AGENT_TOKEN_AGENT="agent://$td/agents/operator"
  # One audience for BOTH doors, an https identifier (tokenfuse 1.17.0 refuses an audience that is not an
  # absolute https URL, and one agent token must verify at the gateway and at the broker). Nothing serves
  # it, and it need not: it is a name the token is minted for.
  AGENT_AUDIENCE="https://stack-single.$td"
  # The key ids this box already has, read before this run writes anything. On a re-run every one of
  # them stays on the static allow-list, so nothing that worked yesterday stops working (invariant 47).
  # 1.4.0 (CLAUDE.md invariant 53): a re-run keeps EXACTLY the list the last run wrote, read back from
  # .env. Only a box whose .env predates the list takes its ids from its keys, and then never the two
  # keys the installer minted for the agents and the fire drills, which must go through a token.
  if identity_env_has TOKENFUSE_AGENT_TOKENS_STATIC_KEYS; then
    EXISTING_GATEWAY_IDS="$(identity_env_get TOKENFUSE_AGENT_TOKENS_STATIC_KEYS | tr ',' ' ')"
  else
    EXISTING_GATEWAY_IDS="$(client_key_ids "$(identity_env_get GATEWAY_CLIENT_KEYS)" | grep -v -x -E 'felyx|broker|agents|drills' | tr '\n' ' ' || true)"
  fi
  if identity_env_has TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS; then
    EXISTING_MCP_IDS="$(identity_env_get TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS | tr ',' ' ')"
  else
    EXISTING_MCP_IDS="$(client_key_ids "$(identity_env_get TOKENFUSE_MCP_KEYS)" | grep -v -x 'stack-single' | tr '\n' ' ' || true)"
  fi
  # The operator's own allow-list: STATIC_KEY_IDS, comma-separated key ids for clients that cannot sign
  # a proof. Each word is checked here, and a value that is not one is refused without being echoed.
  if [ -n "${STATIC_KEY_IDS:-}" ]; then
    local IFS=','
    for id in $STATIC_KEY_IDS; do
      [[ "$id" =~ ^[A-Za-z0-9._-]{1,128}$ ]] \
        || die "STATIC_KEY_IDS holds an entry that is not a key id (A-Z a-z 0-9 . _ - , 1 to 128 characters, comma separated). Its value is not printed. Nothing was installed."
      STATIC_KEY_IDS_LIST="$STATIC_KEY_IDS_LIST $id"
    done
    unset IFS
  fi
  # A box given its own keys file needs the broker's own key in it, as a line `<secret>:broker` (the
  # format the keys file reads: split on the LAST colon). 1.4.0 (CLAUDE.md invariant 48): with that line
  # the box is accepted and the broker's key is its secret; without it, ADD_BROKER_KEY=1 has the installer
  # mint the secret and append the line, and without either the refusal names both.
  BROKER_SOURCE="mint"
  if [ "$MINT_ON" != 1 ]; then
    local nbl
    case "${ADD_BROKER_KEY:-}" in
      ""|0|1) ;;
      *) die "ADD_BROKER_KEY is 1 (mint the broker's key and append it and the broker's static callers' keys to your keys file) or unset, not what it was given. Nothing was installed." ;;
    esac
    # A re-run need not name the keys file again: the keys an earlier run took from it are kept in .env.
    # The broker's line belongs in that file, so with no file this run can neither read the line nor add
    # it, and says so. Measured on forge 2026-10-25: reading the unset variable stopped the run on a shell
    # error and printed the refusal for a keys file it was never given.
    [ -n "${CLIENT_KEYS_FILE:-}" ] \
      || die "agent tokens are on (the default), and this box's client keys are the ones an earlier run took from your keys file, kept in .env, so this run has no keys file to read the MCP broker's key from. Run again with CLIENT_KEYS_FILE=<your keys file> IDENTITY_MAP_FILE=<your identity map>, the file holding a line '<secret>:broker' (the secret, a colon, then the word broker) bound in the map to agent://$td/agents/operator, or add ADD_BROKER_KEY=1 to that run and the installer mints the secret and appends the line. Or WITH_AGENT_TOKENS=0 keeps static keys only (the weaker way out). Nothing was installed."
    nbl="$(keys_file_broker_lines "$CLIENT_KEYS_FILE" | grep -c . || true)"
    if [ "$nbl" -gt 1 ]; then
      die "your keys file holds more than one '<secret>:broker' line, so the broker's key is not clear. Keep one. Nothing was installed."
    fi
    if [ "$nbl" = 1 ]; then
      BROKER_SOURCE="file"
    elif [ "${ADD_BROKER_KEY:-}" = 1 ]; then
      BROKER_SOURCE="add"
    else
      die "this box gave its own CLIENT_KEYS_FILE, and the MCP broker needs its own key in it, as a line '<secret>:broker' (the secret, a colon, then the word broker), bound in your identity map to agent://$td/agents/operator, the agent whose tool-call checks it relays. Add that line yourself, or set ADD_BROKER_KEY=1 and the installer mints the secret and appends the line, keeping the file's mode. Or WITH_AGENT_TOKENS=0 keeps static keys only (the weaker way out). Nothing was installed."
    fi
    if [ -n "${IDENTITY_MAP_FILE:-}" ] && ! identity_map_binds_broker "$IDENTITY_MAP_FILE"; then
      die "your identity map does not bind key_id broker. Add a keys[] entry with key_id broker and agents [\"agent://$td/agents/operator\"] to the file named by IDENTITY_MAP_FILE, then run again. Nothing was installed."
    fi
    # The operator agent is enrolled at vouchryx in unit agents, and the gateway refuses its token as
    # unit_contradicts_map unless the map binds that agent in the same unit. Measured on forge 2026-10-25: a map
    # binding agent://<td>/agents/* only to the broker's unit answered 403 to a valid token. The binding is the operator's
    # agent alone since invariant 92: a key that speaks for many agents is one the next tokenfuse refuses.
    if [ -n "${IDENTITY_MAP_FILE:-}" ] && ! identity_map_has_agents_unit "$IDENTITY_MAP_FILE"; then
      die "your identity map binds no key in unit agents, the unit this installer enrols agent://$td/agents/operator in at vouchryx, so the gateway would refuse that agent's token (unit_contradicts_map). Add a unit with id agents, a keys[] entry with key_id agents, unit agents and agents [\"agent://$td/agents/operator\"], and a matching '<secret>:agents' line in your keys file (the installer keeps that key off the static allow-list), then run again. Nothing was installed."
    fi
  fi
  broker_callers_resolve
}

# Section 3, after .env exists and before section 3e reads the keys: the enrolment secret into its
# file, the registry line and the settings the doors read, the settings that make wardryx verify the
# token itself, and the broker's own key into its file. With WITH_AGENT_TOKENS=0 the doors are written
# off and every line that turns the plane on is forgotten; the secrets it minted stay in their files.
agent_tokens_apply() {
  local f="$STACK_DIR/agent-token.key" secret digest broker why v
  # The broker's key directory exists on every box, so compose never creates it as root.
  mkdir -p "$STACK_DIR/broker" || die "could not make $STACK_DIR/broker for the broker's key"
  chmod 0755 "$STACK_DIR/broker" || die "could not set the mode of $STACK_DIR/broker"
  if [ "$AGENT_TOKENS_ON" != 1 ]; then
    if [ "${WITH_AGENT_TOKENS:-}" = 0 ]; then
      identity_env_set TOKENFUSE_AGENT_TOKENS off
      # tokenfuse 1.19.0 refuses a static-key list under any mode but require, so the lists go too.
      for v in VOUCHRYX_AGENTS VOUCHRYX_ALLOWED_AUDIENCES BROKER_TAINT_GATEWAY BROKER_GATEWAY_KEY_FILE BROKER_UPSTREAM_LABELS \
          MCP_BROKER_DELEGATION_AUDIENCE MCP_BROKER_DELEGATION_URL MCP_BROKER_DELEGATION_ORIGINS TOKENFUSE_DELEGATION_ORIGINS \
          WARDRYX_AGENT_TOKEN_ISSUER WARDRYX_AGENT_TOKEN_AUDIENCES WARDRYX_AGENT_TOKEN_JWKS_URL \
          WARDRYX_AGENT_TOKEN_REVOCATION_URL WARDRYX_AGENT_TOKEN_DOOR_ORIGINS \
          TOKENFUSE_AGENT_TOKENS_STATIC_KEYS TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS; do
        mint_env_forget "$v"
      done
      note "agent tokens: OFF (WITH_AGENT_TOKENS=0). Static keys only, as before this release, which is the weaker setting; the closing report says so. The enrolment secret and the broker key stay in their files"
    fi
    return 0
  fi
  if [ ! -s "$f" ]; then
    ( umask 077; printf '%s' "$(gen 40)" >"$f.tmp" ) || die "could not write the enrolment secret to $f"
    mv -f "$f.tmp" "$f" || die "could not put the enrolment secret in place at $f"
    note "minted the agent's enrolment secret into $f (0600, never printed)"
  fi
  chmod 0600 "$f" || die "could not set the mode of $f"
  secret="$(cat "$f")"
  digest="$(printf '%s' "$secret" | openssl dgst -sha256 -hex | awk '{print $NF}')"
  [[ "$digest" =~ ^[0-9a-f]{64}$ ]] || die "could not compute the enrolment digest. Nothing was started."
  identity_env_set VOUCHRYX_AGENTS "$AGENT_TOKEN_AGENT|agents|local|sha256:$digest"
  # vouchryx reads each audience as an absolute URL (RFC 8707 resources), and the two doors name the
  # same https identifier, so one token verifies at both (CLAUDE.md invariant 40).
  # A peer's issuer beside it, when VOUCHRYX_PEER_AUDIENCE names one (invariant 88): the first half of
  # vouchryx's peer exchange, a token from here addressed to the peer's vouchryx.
  identity_env_set VOUCHRYX_ALLOWED_AUDIENCES "$AGENT_AUDIENCE${VX_PEER_AUDIENCE:+,$VX_PEER_AUDIENCE}"
  identity_env_set TOKENFUSE_AGENT_TOKENS require
  # This site's own issuer, resolved by vx_issuer_resolve (CLAUDE.md invariant 88), and nothing else.
  [ -n "${VX_ISSUER:-}" ] || die "internal: the doors' issuer was asked for before this site's vouchryx issuer was resolved. Nothing was started."
  identity_env_set TOKENFUSE_DELEGATION_ISSUER "$VX_ISSUER"
  identity_env_set TOKENFUSE_DELEGATION_AUDIENCE "$AGENT_AUDIENCE"
  # The origins below follow the bind this box HAS. This block runs before section 3 sources .env, so on a
  # re-run GATEWAY_BIND is still the one this run started with (loopback when the environment names none).
  # Once .env is sourced its bind wins over the environment's, so it wins here too (gateway_probe_resolve,
  # CLAUDE.md invariant 11). Measured on forge 2026-10-25, GATEWAY_BIND=192.168.1.10 in .env: the origins
  # named 127.0.0.1, where the gateway is not published, and every agent token was refused.
  local bind_kept
  bind_kept="$(identity_env_get GATEWAY_BIND)"
  if [ -n "$bind_kept" ]; then
    GATEWAY_BIND="$bind_kept"
    gateway_probe_resolve
  fi
  # Every address each door is reached at (CLAUDE.md invariant 64). tokenfuse 1.20.0 and later accept a proof
  # for any origin on the list, so an agent on the compose network (the service name) and a client on the host
  # (the bind this box has) both verify. Each door lists its own two and nothing else; wardryx, which checks
  # either door's proof, takes the union below. Written on every run, like wardryx's, so a changed bind moves them.
  identity_env_set TOKENFUSE_DELEGATION_ORIGINS "http://tokenfuse-gateway:4100,http://$GATEWAY_PROBE:4100"
  identity_env_set MCP_BROKER_DELEGATION_ORIGINS "http://tokenfuse-mcp-broker:4200,http://$GATEWAY_PROBE:4200"
  identity_env_set TOKENFUSE_DELEGATION_URL "http://$GATEWAY_PROBE:4100"
  identity_env_set TOKENFUSE_DELEGATION_REVOCATIONS http://vouchryx:4310/v1/revocations
  identity_env_set TOKENFUSE_DELEGATION_REVOCATIONS_INTERVAL_MS 3000
  identity_env_set MCP_BROKER_DELEGATION_AUDIENCE "$AGENT_AUDIENCE"
  identity_env_set MCP_BROKER_DELEGATION_URL "http://$GATEWAY_PROBE:4200"
  identity_env_set BROKER_TAINT_GATEWAY http://tokenfuse-gateway:4100
  identity_env_set BROKER_GATEWAY_KEY_FILE /run/broker/key
  # What scopyx's answers carry (tokenfuse 1.21.0, invariant 143, G2.1): the web, labelled from the act by the broker.
  # Set only here, beside the taint gateway it needs and is forgotten with it above: a classification with no taint
  # gateway makes the broker exit 2, and a box with agent tokens off has none.
  identity_env_set BROKER_UPSTREAM_LABELS scopyx=web
  # wardryx verifies the agent's token itself (wardryx 2.3.0, CLAUDE.md invariant 47): the same issuer,
  # audience and key set the doors use, vouchryx's revocation list, and the origin each door is
  # addressed by, because a DPoP proof names the URL it was sent to.
  identity_env_set WARDRYX_AGENT_TOKEN_ISSUER "$VX_ISSUER"
  identity_env_set WARDRYX_AGENT_TOKEN_AUDIENCES "$AGENT_AUDIENCE"
  identity_env_set WARDRYX_AGENT_TOKEN_JWKS_URL http://vouchryx:4310/.well-known/jwks.json
  identity_env_set WARDRYX_AGENT_TOKEN_REVOCATION_URL http://vouchryx:4310/v1/revocations
  identity_env_set WARDRYX_AGENT_TOKEN_DOOR_ORIGINS "http://tokenfuse-gateway:4100,http://tokenfuse-mcp-broker:4200,http://$GATEWAY_PROBE:4100,http://$GATEWAY_PROBE:4200"
  if [ "$MINT_ON" = 1 ]; then
    mint_env_secret GATEWAY_BROKER_KEY
    broker="$(identity_env_get GATEWAY_BROKER_KEY)"
    why="$(identity_entry_why "$broker:broker")"
    [ -z "$why" ] || die "GATEWAY_BROKER_KEY in .env, the broker's client key, $why. Empty that line and the installer mints one. Nothing was started."
  else
    # A box with its own keys file: the broker's key is the secret of that file's broker line (1.4.0,
    # CLAUDE.md invariant 48), or, on ADD_BROKER_KEY=1, a secret minted now and appended to that file.
    # The file keeps its mode (>> does not change it), and the secret is never printed.
    case "$BROKER_SOURCE" in
      file)
        broker="$(keys_file_broker_secret "$CLIENT_KEYS_FILE")"
        ;;
      add)
        broker="$(gen 40)"
        if [ -s "$CLIENT_KEYS_FILE" ] && [ -n "$(tail -c1 "$CLIENT_KEYS_FILE")" ]; then
          printf '\n' >>"$CLIENT_KEYS_FILE" || die "could not add to the file named by CLIENT_KEYS_FILE. Nothing was started."
        fi
        printf '%s:broker\n' "$broker" >>"$CLIENT_KEYS_FILE" \
          || die "could not append the broker's line to the file named by CLIENT_KEYS_FILE. Nothing was started."
        note "ADD_BROKER_KEY=1: appended the broker's line to the file named by CLIENT_KEYS_FILE (its mode is kept, the secret is never printed)"
        # identity_resolve read the keys file before this line was in it, and section 3e checks the map
        # against what it read, so the line joins those keys too, as the minted broker key does. Measured on
        # forge 2026-10-25: without it the run appended the line, then refused its own map's broker binding.
        [ "$IDENTITY_DOOR" = main ] || die "internal: the broker's line was added while the ${IDENTITY_DOOR:-no} door was selected"
        IDENTITY_KEYS_NEW="${IDENTITY_KEYS_NEW:+$IDENTITY_KEYS_NEW,}$broker:broker"
        ;;
      *) die "internal: the broker's key has no source. Nothing was started." ;;
    esac
    [ -n "$broker" ] || die "the broker's key is empty. Nothing was started."
    why="$(identity_entry_why "$broker:broker")"
    [ -z "$why" ] || die "the broker's line in your keys file, $why. Nothing was started."
  fi
  # The broker runs as uid 20012 (CLAUDE.md invariant 41), so the key it reads is its own: owned by that uid,
  # 0400. A key owned by 10001 is unreadable to the broker, which then refuses to start (tokenfuse
  # mcpbroker.rs: "TOKENFUSE_MCP_TAINT_GATEWAY_KEY_FILE is not set") and restarts in a loop.
  upstream_put "$broker" "$STACK_DIR/broker" 20012
  note "the broker's key: in $STACK_DIR/broker/key (0400, uid 20012, never printed)"
}

# ---- the scopyx key of each agent (G2.1) ---------------------------------------------------------------------------
# scopyx-broker-keys: begin
# An agent reads the web through the MCP broker and holds a handle, never the key: `{{secret:scopyx_key_<agent>}}` in
# params._meta["scopyx/key"], filled in from the broker's vault on the last hop (scopyx 1.2.0, SCOPYX_ACCEPT_KEY_IN_META).
# One key per agent, because scopyx derives the agent from the key it is shown. The key is in three lines of .env that
# must agree: the broker's vault (TOKENFUSE_MCP_SECRETS), the rule that lets only that agent resolve it, and only for
# scopyx's two tools (TOKENFUSE_MCP_SECRET_SCOPES), and scopyx's own key list (SCOPYX_KEYS, `<key>=<agent>`). This
# installer enrols one agent per box, so it writes one key; a re-run keeps the key and rewrites the other two entries
# from the agent it has now. Nothing here prints a key.
csv_without() { # LIST PREFIX: the comma-separated LIST without the items that begin with PREFIX
  local item out="" items
  IFS=',' read -r -a items <<<"$1"
  for item in ${items[@]+"${items[@]}"}; do
    [ -n "$item" ] || continue
    case "$item" in "$2"*) continue ;; esac
    out="${out:+$out,}$item"
  done
  printf '%s' "$out"
}
env_set_if_changed() { # NAME VALUE: identity_env_set, unless .env already holds exactly that
  [ "$(identity_env_get "$1")" = "$2" ] || identity_env_set "$1" "$2"
}
scopyx_broker_keys_apply() {
  local agent name secret item vault scopes keys items
  [ "${AGENT_TOKENS_ON:-0}" = 1 ] || return 0
  agent="$AGENT_TOKEN_AGENT"
  [ -n "$agent" ] || die "internal: agent tokens are on and no agent is enrolled. Nothing was started."
  name="scopyx_key_${agent##*/}"
  vault="$(identity_env_get TOKENFUSE_MCP_SECRETS)"
  secret=""
  IFS=',' read -r -a items <<<"$vault"
  for item in ${items[@]+"${items[@]}"}; do
    case "$item" in "$name="*) secret="${item#"$name="}" ;; esac
  done
  [ -n "$secret" ] || secret="$(gen 40)"
  [[ "$secret" =~ ^[A-Za-z0-9]{24,128}$ ]] \
    || die "the scopyx key of $agent in TOKENFUSE_MCP_SECRETS (.env) is not 24 to 128 letters and digits. Remove that entry and the installer mints one. Nothing was started."
  vault="$(csv_without "$vault" "$name=")"
  vault="${vault:+$vault,}$name=$secret"
  scopes="$(csv_without "$(identity_env_get TOKENFUSE_MCP_SECRET_SCOPES)" "$name=")"
  scopes="${scopes:+$scopes,}$name=agents:$agent;tools:browse|fetch_url"
  keys="$(csv_without "$(identity_env_get SCOPYX_KEYS)" "$secret=")"
  keys="${keys:+$keys,}$secret=$agent"
  env_set_if_changed TOKENFUSE_MCP_SECRETS "$vault"
  env_set_if_changed TOKENFUSE_MCP_SECRET_SCOPES "$scopes"
  env_set_if_changed SCOPYX_KEYS "$keys"
  note "scopyx: the key of $agent is in the broker's vault as $name, scoped to that agent and to browse and fetch_url (never printed)"
}
# scopyx-broker-keys: end

# ---- the fire drills' key at the MCP broker (CLAUDE.md invariant 74) ---------------------------------------------------
# drills-broker-key: begin
# mockryx 0.5.0 sends the MCP broker a key of the broker's own (its invariant 19), never the gateway's client key. The
# drills' key is one entry of the broker's key list, `<secret>:drills-broker` in TOKENFUSE_MCP_KEYS, and the same
# secret in drills/broker.key (uid 65532, the mockryx-drill service's, mode 0400), the one file that service mounts.
# The id is not `drills`: that is the gateway's key for the drills, another secret in another key set, which the
# installer keeps off both static lists (invariant 53). Minted on every box, because compose mounts the file whether
# or not the broker runs. A re-run keeps the secret: the .env entry first, then the file, then a new one. Every other
# entry of the list stays byte for byte. Nothing here prints the secret.
DRILLS_BROKER_ID="drills-broker"
DRILLS_BROKER_UID=65532
drills_broker_key_apply() {
  local keys secret="" item items n=0 f="$STACK_DIR/drills/broker.key" tmp gwkeys
  keys="$(identity_env_get TOKENFUSE_MCP_KEYS)"
  IFS=',' read -r -a items <<<"$keys"
  for item in ${items[@]+"${items[@]}"}; do
    case "$item" in
      *":$DRILLS_BROKER_ID") n=$((n + 1)); secret="${item%":$DRILLS_BROKER_ID"}" ;;
    esac
  done
  [ "$n" -le 1 ] \
    || die "TOKENFUSE_MCP_KEYS in .env holds more than one entry for $DRILLS_BROKER_ID, so the drills' key at the broker is not clear. Keep one. Nothing was started."
  if [ -z "$secret" ] && [ -s "$f" ]; then
    secret="$(head -c 256 "$f")" || die "could not read $f"
  fi
  [ -n "$secret" ] || secret="$(gen 40)"
  [[ "$secret" =~ ^[A-Za-z0-9]{24,128}$ ]] \
    || die "the fire drills' key at the broker ($DRILLS_BROKER_ID in TOKENFUSE_MCP_KEYS, or $f) is not 24 to 128 letters and digits. Remove that entry and that file, and the installer mints one. Nothing was started."
  for item in ${items[@]+"${items[@]}"}; do
    case "$item" in
      *":$DRILLS_BROKER_ID") ;;
      "$secret:"*) die "the fire drills' key at the broker is also the secret of another entry of TOKENFUSE_MCP_KEYS, so a drill could speak as that caller. Remove the $DRILLS_BROKER_ID entry and $f, and the installer mints one. Nothing was started." ;;
    esac
  done
  # The gateway holds this very secret under this very id since 1.7.3 (the broker asks the gateway's check with the
  # drills' own key, invariant 75), so its own entry is not another key: every other entry is held to the rule.
  gwkeys=",$(identity_env_get GATEWAY_CLIENT_KEYS),"
  gwkeys="${gwkeys//,$secret:$DRILLS_BROKER_ID,/,}"
  case "$gwkeys" in
    *",$secret:"*) die "the fire drills' key at the broker is also a gateway client key, which mockryx refuses to send to the broker. Remove the $DRILLS_BROKER_ID entry of TOKENFUSE_MCP_KEYS and $f, and the installer mints one. Nothing was started." ;;
  esac
  if [ "$n" = 0 ]; then
    # In the form the line has: add_env_default writes it bare, and readers take its first key with sed.
    if grep -q "^TOKENFUSE_MCP_KEYS='" "$STACK_DIR/.env" 2>/dev/null; then
      identity_env_set TOKENFUSE_MCP_KEYS "${keys:+$keys,}$secret:$DRILLS_BROKER_ID"
    else
      tmp="$(mktemp)" || die "could not make a temporary file to update .env"
      { grep -v "^TOKENFUSE_MCP_KEYS=" "$STACK_DIR/.env" || true; } >"$tmp"
      printf 'TOKENFUSE_MCP_KEYS=%s\n' "${keys:+$keys,}$secret:$DRILLS_BROKER_ID" >>"$tmp"
      cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
      rm -f "$tmp"
    fi
  fi
  mkdir -p "$STACK_DIR/drills" || die "could not make $STACK_DIR/drills for the drills' broker key"
  chmod 0755 "$STACK_DIR/drills" || die "could not set the mode of $STACK_DIR/drills"
  if [ ! -f "$f" ] || [ "$(head -c 256 "$f")" != "$secret" ]; then
    tmp="$STACK_DIR/drills/.broker.key.tmp"
    ( umask 077; printf '%s' "$secret" >"$tmp" ) || die "could not write the drills' broker key into $STACK_DIR/drills"
    mv -f "$tmp" "$f" || die "could not put the drills' broker key in place at $f"
  fi
  { chown "$DRILLS_BROKER_UID:10001" "$f" && chmod 0400 "$f"; } \
    || die "could not give $f to uid $DRILLS_BROKER_UID (mode 0400)"
  secret=""
  note "fire drills: their key at the MCP broker is $DRILLS_BROKER_ID, in $f (0400, uid $DRILLS_BROKER_UID, never printed); run them with: docker compose run --rm mockryx-drill"
}
# drills-broker-key: end

# Section 3e, after mint_apply, when every client key is in .env: the static allow-lists the two doors
# read under require (CLAUDE.md invariant 47). A key id is a static key only when it is NAMED here: felyx,
# broker and costcrew, which cannot sign a proof and are in use on every box that has them; the operator's
# STATIC_KEY_IDS; and, on a re-run, every key id this box already had. A listed id must be a key the
# door holds, or the door refuses to start, so STATIC_KEY_IDS naming a key this box does not have is refused.
# ID: a key id a re-run may keep on a static list. The installer's own agents and fire-drills keys are
# never kept by a re-run: a 1.3.1 re-run had put them on both lists, and they stay only when STATIC_KEY_IDS
# names them (1.4.0, CLAUDE.md invariant 53).
static_keep_ok() {
  case "$1" in
    agents|drills|agent-*) case " $STATIC_KEY_IDS_LIST " in *" $1 "*) return 0 ;; *) return 1 ;; esac ;;
    *) return 0 ;;
  esac
}

# ---- the broker's static callers are gateway keys too (CLAUDE.md invariant 75) ---------------------------------------
# The broker asks the gateway's tool-call check before every tools/call, and for a static caller it asks with THAT
# caller's own key (tokenfuse invariant 118). The gateway answers only a key it holds and, under require, lists, so a
# static key only the broker knows gets a 401 there, which is "no answer", and TOKENFUSE_MCP_TAINT_FAILMODE=closed
# refuses the call. So every static key the broker admits is also a gateway key of the same id and secret: held in
# GATEWAY_CLIENT_KEYS, bound in the identity map, and named on the gateway's static list. The installer does this
# itself for the keys it mints; for a box with its own keys file it checks, and it adds the lines only under
# ADD_BROKER_KEY=1, because it never edits a file it did not write (invariant 48).

# ID: "unit|agent id..." the gateway key of a broker static caller is bound to, nothing for an id this installer did
# not mint. As narrow as the caller: the installer's own check speaks as one id, the drills as the ids their
# scenarios name (CLAUDE.md invariant 92).
broker_caller_binding() {
  case "$1" in
    stack-single) printf 'install-check|agent://local.invalid/install-check' ;;
    "$DRILLS_BROKER_ID") printf 'drills|%s' "$MINT_DRILLS_BROKER_AGENTS" ;;
  esac
}

# ID: what a map and a keys file must hold for ID, in words, for a refusal.
broker_caller_hint() {
  local b
  b="$(broker_caller_binding "$1")"
  if [ -n "$b" ]; then
    # shellcheck disable=SC2086  # the binding's agent ids, one word each
    printf 'a keys[] entry %s' "$(mint_key_entry "$1" "${b%%|*}" ${b#*|})"
  else
    printf 'a keys[] entry with key_id %s and the agent ids it speaks as' "$1"
  fi
}

# ID SPEC: SPEC (a secret:key_id,... list) already holds the key id ID with the secret the broker holds for it, so the
# gateway has that caller's key and nothing needs binding or adding.
broker_caller_covered() {
  local b g
  b="$(client_key_secret "$(identity_env_get TOKENFUSE_MCP_KEYS)" "$1")"
  g="$(client_key_secret "$2" "$1")"
  [ -n "$b" ] && [ "$b" = "$g" ]
}

# FILE ID: the secret of every line of a keys file whose key id is ID, one per line (comments and blanks skipped).
keys_file_id_secrets() {
  awk -v id="$2" '
    { sub(/\r$/, ""); gsub(/^[ \t]+|[ \t]+$/, "") }
    $0 == "" || substr($0, 1, 1) == "#" { next }
    { i = length($0) - length(id); if (i > 1 && substr($0, i, 1) == ":" && substr($0, i + 1) == id) print substr($0, 1, i - 1) }
  ' "$1"
}

# FILE ID: the identity map binds a key id ID (a keys[] entry with that key_id).
identity_map_binds_id() {
  grep -q -E "\"key_id\"[[:space:]]*:[[:space:]]*\"$2\"" "$1"
}

# [future]: the key ids the broker's static list names this run: the installer's own check key, the drills' key,
# the ids the last run named and the operator's STATIC_KEY_IDS, each only when the broker holds it, and never the
# installer's agents and drills keys unless named (invariant 53). With `future` the two keys this installer mints
# count as held, for the checks that run before .env exists. One copy: agent_static_keys_apply writes this list,
# the minted map and the keys-file check read it.
broker_static_ids() {
  local have_mcp id out=""
  have_mcp=" $(client_key_ids "$(identity_env_get TOKENFUSE_MCP_KEYS)" | tr '\n' ' ')"
  [ "${1:-}" != future ] || have_mcp="$have_mcp stack-single $DRILLS_BROKER_ID "
  for id in stack-single "$DRILLS_BROKER_ID" $EXISTING_MCP_IDS $STATIC_KEY_IDS_LIST; do
    case "$have_mcp" in *" $id "*) ;; *) continue ;; esac
    static_keep_ok "$id" || continue
    case " $out " in *" $id "*) ;; *) out="$out $id" ;; esac
  done
  printf '%s' "${out# }"
}

# Section 3, after the broker's keys exist and before mint_prepare: a box given its own keys file. Each static key
# the broker admits must be a line of that file with the broker's own secret. A missing line is added only when the
# run says ADD_BROKER_KEY=1, in the file's own mode; a line with another secret stops the run, because rewriting
# either side would refuse whoever holds it now. Nothing here prints a secret.
broker_callers_apply() {
  local id s n added=""
  [ "$MINT_ON" != 1 ] || return 0
  [ "$IDENTITY_DOOR" = main ] || die "internal: the broker's callers were checked while the ${IDENTITY_DOOR:-no} door was selected"
  if [ -z "${CLIENT_KEYS_FILE:-}" ]; then
    # Keys kept from an earlier run's files: compare, never write (invariant 48).
    for id in $(broker_static_ids); do
      [ "$(client_key_secret "$(identity_env_get GATEWAY_CLIENT_KEYS)" "$id")" = "$(client_key_secret "$(identity_env_get TOKENFUSE_MCP_KEYS)" "$id")" ] \
        || die "the client keys this box keeps from your files hold the key id $id with another secret than the MCP broker holds for it (TOKENFUSE_MCP_KEYS in $STACK_DIR/.env), or none. Run again with CLIENT_KEYS_FILE and IDENTITY_MAP_FILE, the file holding the broker's secret for $id. Nothing was started."
    done
    return 0
  fi
  for id in $(broker_static_ids); do
    s="$(client_key_secret "$(identity_env_get TOKENFUSE_MCP_KEYS)" "$id")"
    [ -n "$s" ] || die "internal: the broker holds no secret for $id. Nothing was started."
    n="$(keys_file_id_secrets "$CLIENT_KEYS_FILE" "$id" | grep -c . || true)"
    if [ "$n" -gt 1 ]; then
      die "your keys file holds more than one line for the key id $id, so the gateway's key for the broker's caller $id is not clear. Keep one. Nothing was started."
    elif [ "$n" = 1 ]; then
      [ "$(keys_file_id_secrets "$CLIENT_KEYS_FILE" "$id")" = "$s" ] \
        || die "your keys file holds a line for the key id $id with a different secret than the MCP broker holds for it (TOKENFUSE_MCP_KEYS in $STACK_DIR/.env). The broker asks the gateway with that caller's own key, so both doors must hold one secret. Put the broker's secret in your file, or run again with ADD_BROKER_KEY=1 after removing your line. Nothing was started."
    else
      added="$added $id"
    fi
  done
  [ -n "$added" ] || return 0
  [ "${ADD_BROKER_KEY:-}" = 1 ] \
    || die "the MCP broker admits the static key(s)${added}, and your keys file holds no line for them. The broker asks the gateway's tool-call check with that caller's own key, so the gateway must hold it too, or every tool call from it is refused. Add a line '<secret>:<id>' for each to your keys file with the secret the broker holds (TOKENFUSE_MCP_KEYS in $STACK_DIR/.env), bind each in your identity map, or run again with ADD_BROKER_KEY=1 and the installer appends the lines, keeping the file's mode. Nothing was started."
  if [ -s "$CLIENT_KEYS_FILE" ] && [ -n "$(tail -c1 "$CLIENT_KEYS_FILE")" ]; then
    printf '\n' >>"$CLIENT_KEYS_FILE" || die "could not add to the file named by CLIENT_KEYS_FILE. Nothing was started."
  fi
  for id in $added; do
    s="$(client_key_secret "$(identity_env_get TOKENFUSE_MCP_KEYS)" "$id")"
    [ -z "$(identity_entry_why "$s:$id")" ] || die "the broker's key $id, $(identity_entry_why "$s:$id"). Nothing was started."
    case ",$IDENTITY_KEYS_NEW," in *"$s:"*) die "the broker's key $id has the secret of a key already in your keys file. Remove the broker's entry from TOKENFUSE_MCP_KEYS and the installer mints one. Nothing was started." ;; esac
    printf '%s:%s\n' "$s" "$id" >>"$CLIENT_KEYS_FILE" \
      || die "could not append the line for the broker's caller $id to the file named by CLIENT_KEYS_FILE. Nothing was started."
    IDENTITY_KEYS_NEW="${IDENTITY_KEYS_NEW:+$IDENTITY_KEYS_NEW,}$s:$id"
  done
  note "ADD_BROKER_KEY=1: appended the gateway keys of the broker's static callers (${added# }) to the file named by CLIENT_KEYS_FILE (its mode is kept, the secrets are never printed); bind them in your identity map"
}

agent_static_keys_apply() {
  local have id gw="" mcp="" have_mcp named
  [ "$AGENT_TOKENS_ON" = 1 ] || return 0
  have=" $(client_key_ids "$(identity_env_get GATEWAY_CLIENT_KEYS)" | tr '\n' ' ')"
  for id in $STATIC_KEY_IDS_LIST; do
    case "$have" in *" $id "*) ;; *) die "STATIC_KEY_IDS names $id, which is not a client key this box holds. Nothing was started." ;; esac
  done
  # The broker's own list first, the same rule: its own held keys only, the operator's STATIC_KEY_IDS on either door,
  # the installer's own check key (stack-single) by design, and the fire drills' key at the broker (invariant 74),
  # which mockryx sends as a static key because it cannot sign a proof. One copy of the rule: broker_static_ids.
  have_mcp=" $(client_key_ids "$(identity_env_get TOKENFUSE_MCP_KEYS)" | tr '\n' ' ')"
  for id in stack-single "$DRILLS_BROKER_ID" $EXISTING_MCP_IDS $STATIC_KEY_IDS_LIST; do
    case "$have_mcp" in *" $id "*) ;; *) continue ;; esac
    if ! static_keep_ok "$id"; then
      REMOVED_STATIC_IDS="$REMOVED_STATIC_IDS $id"
    fi
  done
  mcp="$(broker_static_ids)"
  STATIC_MCP_LIST="$(printf '%s' "$mcp" | tr ' ' ',')"
  identity_env_set TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS "$STATIC_MCP_LIST"
  # felyx and the broker are named on every run the box holds them (1.4.0, supervisor review of f39c64b): a
  # list written empty by a box that held neither must not refuse a key added later. A re-run names what the
  # last run named (EXISTING_GATEWAY_IDS, read from .env), and the operator's STATIC_KEY_IDS, and nothing else.
  # costcrew cannot sign a proof either, and a box holds it only under a ceiling above 0 (invariant 60): without
  # it on this list the door refuses the runner's key, and the crew still cannot spend.
  named="felyx broker costcrew"
  for id in $named $EXISTING_GATEWAY_IDS $STATIC_KEY_IDS_LIST; do
    case "$have" in *" $id "*) ;; *) continue ;; esac
    if ! static_keep_ok "$id"; then
      REMOVED_STATIC_IDS="$REMOVED_STATIC_IDS $id"
      continue
    fi
    case " $gw " in *" $id "*) ;; *) gw="$gw $id" ;; esac
  done
  # Every static key the broker admits is a gateway key of the same id and is named here too (invariant 75): the
  # broker asks the gateway's check with the caller's own key, and under require the gateway answers a static key
  # only when its list names it. A broker key the gateway does not hold stays off this list, because a listed id
  # the gateway does not hold stops it from starting; status reads that gap and says so.
  for id in $mcp; do
    case "$have" in *" $id "*) ;; *) continue ;; esac
    case " $gw " in *" $id "*) ;; *) gw="$gw $id" ;; esac
  done
  gw="${gw# }"
  STATIC_GATEWAY_LIST="$(printf '%s' "$gw" | tr ' ' ',')"
  identity_env_set TOKENFUSE_AGENT_TOKENS_STATIC_KEYS "$STATIC_GATEWAY_LIST"
}

agent_tokens_reach_note() {
  if [ "$AGENT_TOKENS_ON" != 1 ]; then
    [ "${WITH_AGENT_TOKENS:-}" = 0 ] || return 0
    printf '\n  Agent tokens are OFF (WITH_AGENT_TOKENS=0). This is the WEAKER setting: the gateway and\n'
    printf '  the MCP broker admit every static client key, and wardryx verifies no agent token.\n'
    printf '  Unset WITH_AGENT_TOKENS and run this installer again to turn them back on (CLAUDE.md invariant 47).'
    return 0
  fi
  printf '\n  Agent tokens are ON (the default). The agent %s enrols at vouchryx, not published to the\n' "$AGENT_TOKEN_AGENT"
  printf '  host, with the secret in %s/agent-token.key (0600, never printed). It\n' "$STACK_DIR"
  printf '  exchanges that for a five-minute token bound to its DPoP key. It asks for the\n'
  printf '  audience with resource=%s (RFC 8707; audience= works too). A request that\n' "$AGENT_AUDIENCE"
  printf '  names none is refused audience_not_allowed. It then sends\n'
  printf '  Authorization: DPoP <token> with a proof (carrying ath, RFC 9449). Stop the agent with one call:\n'
  printf '  POST http://vouchryx:4310/v1/revoke with ban, using VOUCHRYX_REVOKE_KEYS from .env.\n'
  if [ -n "${REMOVED_STATIC_IDS// /}" ]; then
    local removed_id removed_list=""
    for removed_id in $REMOVED_STATIC_IDS; do
      case " $removed_list " in *" $removed_id "*) ;; *) removed_list="$removed_list $removed_id" ;; esac
    done
    printf '  Removed from the static allow-lists on this run:%s, the installer'"'"'s own keys for the agents and the\n' "$removed_list"
    printf '  fire drills (a re-run does not keep them). To keep one, name it in STATIC_KEY_IDS, for example\n'
    printf '  STATIC_KEY_IDS=agents ./install.sh.\n'
  fi
  printf '  The MCP broker'"'"'s tool-call check fails closed (CLAUDE.md invariant 75): a tools/call the gateway'"'"'s check does not answer,\n'
  printf '  or that names no x-fuse-run-id, is refused. Each static key the broker admits is also a gateway key of the same id and\n'
  printf '  secret, bound to the one agent it speaks as, and named on the gateway'"'"'s static list below.\n'
  printf '  Static keys still admitted at the gateway: %s\n' "${STATIC_GATEWAY_LIST:-none}"
  printf '  Static keys still admitted at the MCP broker: %s (stack-single is the installer'"'"'s own check key there; felyx and broker at the gateway are the console and the broker'"'"'s taint relay)\n' "${STATIC_MCP_LIST:-none}"
  printf '  static keys still admitted; move these agents to tokens, or name each one in STATIC_KEY_IDS on purpose.'
}
# agent-tokens: end


# ---- 0f-vx. this site's own vouchryx issuer, and the doors that trust it ------
# vouchryx puts VOUCHRYX_ISSUER on every token it mints as `iss`, and checks
# every DPoP proof's `htu` against it (vouchryx api.expectedHTU), so it is the
# URL a client addresses vouchryx by. Until 1.16.0 compose.yaml wrote it as the
# literal http://vouchryx:4310, which every site of this estate has, stack-k8s
# included, so a token minted at one site carried the same `iss` as a token
# minted at another, and a peer vouchryx (vouchryx invariant 34, `|peer`) could
# not tell the two sites apart. @decided 2026-12-09 (paraphrased): each site has
# an issuer of its own, the doors trust exactly that issuer, and a site that
# federates with a peer names one (CLAUDE.md invariant 88).
#
#   VOUCHRYX_ISSUER=https://...    this site's issuer: an absolute http or https
#                                  URL with a host and no userinfo, query or
#                                  fragment, and the URL its clients send their
#                                  DPoP proofs to. Unset keeps what .env holds,
#                                  else http://vouchryx:4310.
#   VOUCHRYX_PEER_AUDIENCE=https://...  another site's issuer that agents here may
#                                  ask this vouchryx for a token addressed to (the
#                                  first half of vouchryx's peer exchange); `none`
#                                  forgets it. Needs agent tokens on, and an issuer
#                                  of this site's own.
#
#   VOUCHRYX_PEER_ISSUER=https://...  the receiving side (CLAUDE.md invariant 91): another
#   VOUCHRYX_PEER_JWKS_FILE=/path      site's vouchryx trusted as a `|peer` workload issuer
#                                  (vouchryx invariant 34), with its public key set,
#                                  copied to ./delegation/peer.jwks.json. The peer's
#                                  issuer is an audience here too, so the two sites name
#                                  each other. Both come together, with this site's own
#                                  issuer; `VOUCHRYX_PEER_ISSUER=none` takes the peer away.
#   VOUCHRYX_PEER_AGENTS=...       comma-separated `<local id>=<peer subject>` pairs, given
#                                  with the two above: each one registry line
#                                  `<local id>|peer|local|workload:<peer>#<peer subject>`,
#                                  the local id `agent://peer.<trust domain>/<name>`.
#
# The same settings and rules as the cluster launcher's (stack-k8s, its invariant 99).
# vouchryx reads its registry one agent per line, and this installer keeps .env one
# line per value, so a site with a peer has its registry in a file, ./delegation/agents
# (VOUCHRYX_AGENTS_FILE), this site's own agent first and the peer's after it, and every
# setting is kept in .env until it is changed.
#
# The doors' issuers (TOKENFUSE_DELEGATION_ISSUER on the gateway and the MCP
# broker, WARDRYX_AGENT_TOKEN_ISSUER on wardryx) are written from VX_ISSUER and
# from nothing else, and vx_doors_issuer_check reads .env back before anything
# starts and refuses a door that names another issuer. (gate:
# scripts/vouchryx-issuer-is-the-doors.sh lifts this block out and runs it.)
# vouchryx-issuer: begin
VX_ISSUER=""            # this site's issuer after this run
VX_ISSUER_NEW=""        # the issuer this run named, "" when it named none
VX_PEER_AUDIENCE=""     # the peer issuer agents here may address after this run, "" none
VX_PEER_AUDIENCE_SET="" # what this run said: "" nothing, a URL, or none

vx_env_set() { # NAME VALUE: replace or add NAME in .env, single-quoted
  local tmp
  case "$2" in *\'*|*$'\n'*|*$'\r'*) die "the value for $1 holds a quote or a line break, so it was not written to .env" ;; esac
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$tmp"
  printf "%s='%s'\n" "$1" "$2" >>"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
}

vx_env_forget() { # NAME: drop NAME's line from .env
  local tmp
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
}

# Section 0, before anything is installed: this site's issuer and its peer
# audience, refused here, naming what is wrong, with nothing touched. AGENT_TOKENS_ON
# is agent_tokens_resolve's answer and is read, not set.
vx_issuer_resolve() {
  VX_ISSUER_NEW="${VOUCHRYX_ISSUER:-}"
  VX_ISSUER="$VX_ISSUER_NEW"
  [ -n "$VX_ISSUER" ] || VX_ISSUER="$(vx_env_get VOUCHRYX_ISSUER)"
  [ -n "$VX_ISSUER" ] || VX_ISSUER="$VX_ISSUER_DEFAULT"
  vx_issuer_ok "$VX_ISSUER" \
    || die "VOUCHRYX_ISSUER (given now or kept in .env) must be an absolute http or https URL with a host and no userinfo, query or fragment, at most 255 characters: vouchryx puts it on every token and checks every DPoP proof's htu against it. Nothing was installed."
  VX_PEER_AUDIENCE_SET="${VOUCHRYX_PEER_AUDIENCE:-}"
  case "$VX_PEER_AUDIENCE_SET" in
    none) VX_PEER_AUDIENCE="" ;;
    "") VX_PEER_AUDIENCE="$(vx_env_get VOUCHRYX_PEER_AUDIENCE)" ;;
    *) VX_PEER_AUDIENCE="$VX_PEER_AUDIENCE_SET" ;;
  esac
  # A peer site this one takes tokens from is also an audience agents here may address (the two
  # sites name each other, as on the cluster launcher). One peer per site: an audience naming
  # another site than the peer is refused.
  vx_peer_resolve
  if [ -n "$VX_PEER" ]; then
    [ "$VX_PEER_AUDIENCE_SET" != none ] \
      || die "VOUCHRYX_PEER_AUDIENCE=none and a peer site (VOUCHRYX_PEER_ISSUER, given now or kept in .env) contradict each other: a site that takes a peer's agents names that peer as an audience too, as the cluster launcher does. Drop VOUCHRYX_PEER_AUDIENCE=none, or take the peer away with VOUCHRYX_PEER_ISSUER=none. Nothing was installed."
    [ -z "$VX_PEER_AUDIENCE" ] || vx_same "$VX_PEER_AUDIENCE" "$VX_PEER" \
      || die "VOUCHRYX_PEER_AUDIENCE and VOUCHRYX_PEER_ISSUER (given now or kept in .env) name two different sites. A site has one peer, and the peer's issuer is already an audience agents here may ask for. Drop VOUCHRYX_PEER_AUDIENCE (VOUCHRYX_PEER_AUDIENCE=none), or name the same site. Nothing was installed."
    VX_PEER_AUDIENCE="$VX_PEER"
  fi
  [ -n "$VX_PEER_AUDIENCE" ] || return 0
  vx_issuer_ok "$VX_PEER_AUDIENCE" \
    || die "VOUCHRYX_PEER_AUDIENCE (given now or kept in .env) must be the peer site's VOUCHRYX_ISSUER exactly: an absolute http or https URL with a host and no userinfo, query or fragment. Nothing was installed."
  [ "${AGENT_TOKENS_ON:-0}" = 1 ] \
    || die "VOUCHRYX_PEER_AUDIENCE lets this site's agents ask for a token addressed to a peer, and agent tokens are off (WITH_AGENT_TOKENS=0), so it would be ignored. Turn agent tokens on, or VOUCHRYX_PEER_AUDIENCE=none. Nothing was installed."
  if vx_same "$VX_ISSUER" "$VX_ISSUER_DEFAULT"; then
    die "VOUCHRYX_PEER_AUDIENCE names a peer, and this site's VOUCHRYX_ISSUER is still $VX_ISSUER_DEFAULT, the issuer every site of this estate starts with, so the peer could not tell this site's tokens from another's. Give this site an issuer of its own: VOUCHRYX_ISSUER=<the URL this site's clients reach vouchryx at>. Nothing was installed."
  fi
  if vx_same "$VX_PEER_AUDIENCE" "$VX_ISSUER_DEFAULT"; then
    die "VOUCHRYX_PEER_AUDIENCE is $VX_ISSUER_DEFAULT, the issuer every site of this estate starts with, so it names no one site. Give the peer site's own VOUCHRYX_ISSUER. Nothing was installed."
  fi
  if vx_same "$VX_PEER_AUDIENCE" "$VX_ISSUER"; then
    die "VOUCHRYX_PEER_AUDIENCE is this site's own VOUCHRYX_ISSUER ($VX_ISSUER). A peer is another site's vouchryx, with an issuer of its own. Nothing was installed."
  fi
}

VX_PEER=""          # the peer site this one takes tokens from after this run, "" none (invariant 91)
VX_PEER_SPEC=""     # its agents, the comma-separated pairs, "" none
VX_PEER_JWKS_SRC="" # the key set this run copies in, or the copy kept in ./delegation
VX_PEER_BUDGET=""   # unit peer's monthly budget for the map this installer mints, "" none
VX_PEER_SYNC_URL="" # the address of the peer's signed revocation list, "" none: the carrier runs only with one (invariant 94)
PEER_SYNC_ON=0      # 1 when the keyless carrier runs after this run

# Section 0, from vx_issuer_resolve, before anything is installed: the receiving side's settings,
# judged as the cluster launcher judges them, with nothing touched. A refusal names the variable and
# the rule, never the value.
vx_peer_resolve() {
  local set="${VOUCHRYX_PEER_ISSUER:-}" agents="${VOUCHRYX_PEER_AGENTS:-}" kept kspec why
  kept="$(vx_env_get VOUCHRYX_PEER_ISSUER)"
  kspec="$(vx_env_get VOUCHRYX_PEER_AGENTS)"
  VX_PEER=""; VX_PEER_SPEC=""; VX_PEER_JWKS_SRC=""; VX_PEER_BUDGET=""; VX_PEER_SYNC_URL=""; PEER_SYNC_ON=0
  case "$set" in
    none)
      { [ -z "${VOUCHRYX_PEER_REVOCATIONS_URL:-}" ] || [ "${VOUCHRYX_PEER_REVOCATIONS_URL:-}" = none ]; } \
        || die "VOUCHRYX_PEER_ISSUER=none takes the peer away, and a peer revocation list address was given with it. Nothing was installed."
      [ -z "${VOUCHRYX_PEER_JWKS_FILE:-}$agents${VOUCHRYX_PEER_BUDGET_USD:-}" ] \
        || die "VOUCHRYX_PEER_ISSUER=none takes the peer away, and a peer key set, peer agents or a peer budget were given with it. Nothing was installed."
      return 0 ;;
    "")
      [ -z "${VOUCHRYX_PEER_JWKS_FILE:-}" ] \
        || die "VOUCHRYX_PEER_JWKS_FILE needs VOUCHRYX_PEER_ISSUER, the peer it is the key set of, given with it. Nothing was installed."
      [ -z "$agents" ] \
        || die "VOUCHRYX_PEER_AGENTS needs VOUCHRYX_PEER_ISSUER and VOUCHRYX_PEER_JWKS_FILE given with it: the three come together. Nothing was installed."
      if [ -z "$kept" ]; then
        { [ -z "${VOUCHRYX_PEER_REVOCATIONS_URL:-}" ] || [ "${VOUCHRYX_PEER_REVOCATIONS_URL:-}" = none ]; } \
          || die "VOUCHRYX_PEER_REVOCATIONS_URL is the address of a peer site's signed revocation list, and no peer is named or kept (VOUCHRYX_PEER_ISSUER). Nothing was installed."
        [ -z "${VOUCHRYX_PEER_BUDGET_USD:-}" ] \
          || die "VOUCHRYX_PEER_BUDGET_USD is the monthly budget of a peer site's agents, and no peer is named or kept (VOUCHRYX_PEER_ISSUER). Nothing was installed."
        return 0
      fi
      VX_PEER="$kept"
      VX_PEER_SPEC="$kspec"
      VX_PEER_JWKS_SRC="$STACK_DIR/delegation/peer.jwks.json"
      { [ -f "$VX_PEER_JWKS_SRC" ] && [ ! -L "$VX_PEER_JWKS_SRC" ]; } \
        || die "a peer is kept in .env (VOUCHRYX_PEER_ISSUER) and the copy of its key set in $STACK_DIR/delegation is gone. Name VOUCHRYX_PEER_ISSUER and VOUCHRYX_PEER_JWKS_FILE again, or VOUCHRYX_PEER_ISSUER=none. Nothing was installed."
      [ "$(vx_sha256 "$VX_PEER_JWKS_SRC")" = "$(vx_env_get VOUCHRYX_PEER_JWKS_SHA256)" ] \
        || die "a peer is kept in .env (VOUCHRYX_PEER_ISSUER) and the copy of a key set in $STACK_DIR/delegation is not the one recorded with it (VOUCHRYX_PEER_JWKS_SHA256), so it may be another site's keys. Name VOUCHRYX_PEER_ISSUER and VOUCHRYX_PEER_JWKS_FILE again, or VOUCHRYX_PEER_ISSUER=none. Nothing was installed." ;;
    *)
      VX_PEER="$set"
      VX_PEER_JWKS_SRC="${VOUCHRYX_PEER_JWKS_FILE:-}"
      [ -n "$VX_PEER_JWKS_SRC" ] \
        || die "VOUCHRYX_PEER_ISSUER needs VOUCHRYX_PEER_JWKS_FILE, the peer's public key set, given with it. Nothing was installed."
      # The agents are kept until they are changed: a key set rotated with the same peer named and no
      # agents keeps the kept list, and the empty list is said by its word, VOUCHRYX_PEER_AGENTS=none.
      # Another peer over a kept list is refused, because the kept subjects are the old peer's.
      case "$agents" in
        none) VX_PEER_SPEC="" ;;
        "")
          if [ -n "$kspec" ]; then
            if [ -z "$kept" ] || ! vx_same "$set" "$kept"; then
              die "VOUCHRYX_PEER_ISSUER names another peer than the one kept in .env, and the peer agents kept there (VOUCHRYX_PEER_AGENTS) are that peer's subjects. Name VOUCHRYX_PEER_AGENTS for the new peer, or VOUCHRYX_PEER_AGENTS=none. Nothing was installed."
            fi
            VX_PEER_SPEC="$kspec"
          fi ;;
        *) VX_PEER_SPEC="$agents" ;;
      esac ;;
  esac
  vx_peer_issuer_ok "$VX_PEER" \
    || die "VOUCHRYX_PEER_ISSUER (given now or kept in .env) must be the peer site's VOUCHRYX_ISSUER exactly: http or https, a host of lower-case labels, a path of letters, digits, '.', '_', '~' and '-', and no trailing slash, '%', '+', bracketed address, userinfo, query, fragment, quote, '|', ',' or space. Nothing was installed."
  [ "${AGENT_TOKENS_ON:-0}" = 1 ] \
    || die "VOUCHRYX_PEER_ISSUER enrols a peer's agents for agent tokens, and agent tokens are off (WITH_AGENT_TOKENS=0), so the doors would take none of them. Turn agent tokens on, or VOUCHRYX_PEER_ISSUER=none. Nothing was installed."
  ! vx_same "$VX_ISSUER" "$VX_ISSUER_DEFAULT" \
    || die "a peer (VOUCHRYX_PEER_ISSUER) needs this site's own VOUCHRYX_ISSUER, an issuer of its own and not $VX_ISSUER_DEFAULT, which every site of this estate starts with: the peer's line names this site's issuer as the audience of its tokens. Nothing was installed."
  ! vx_same "$VX_PEER" "$VX_ISSUER_DEFAULT" \
    || die "VOUCHRYX_PEER_ISSUER is $VX_ISSUER_DEFAULT, the issuer every site of this estate starts with, so it names no one site. Nothing was installed."
  ! vx_same "$VX_PEER" "$VX_ISSUER" \
    || die "VOUCHRYX_PEER_ISSUER is this site's own VOUCHRYX_ISSUER: a peer is another site, and vouchryx refuses a peer line naming its own issuer. Nothing was installed."
  ! vx_in_trusted "$VX_PEER" "${VOUCHRYX_TRUSTED_ISSUERS:-$(vx_env_get VOUCHRYX_TRUSTED_ISSUERS)}" \
    || die "VOUCHRYX_TRUSTED_ISSUERS trusts the peer site too, and vouchryx refuses to start with a peer that is also a trusted issuer. Nothing was installed."
  why="$(vx_jwks_file_why "$VX_PEER_JWKS_SRC")"
  [ -z "$why" ] || die "VOUCHRYX_PEER_JWKS_FILE (or the copy of it kept in $STACK_DIR/delegation) $why. Nothing was installed."
  if [ -n "$VX_PEER_SPEC" ]; then
    why="$(vx_peer_agents_why "$VX_PEER_SPEC" "$(vx_td)")"
    [ -z "$why" ] || die "VOUCHRYX_PEER_AGENTS (given now or kept in .env) $why. Nothing was installed."
  fi
  vx_peer_budget_resolve
  vx_peer_sync_resolve
}

# The address of the peer's signed revocation list (CLAUDE.md invariant 94), given now or kept in .env:
# https or http, a lower-case host, a plain path ending in /v1/revocations.jws, nothing else. The carrier
# trusts it with delivery alone (vouchryx checks the signature, the issuer and the signed moment), so the
# rule is about what a shell and a compose command line can carry, not about trust. With no address the
# peer is written `<issuer>|unread` and no carrier runs. A new peer with only the old peer's address kept
# is refused: the address is the old site's.
vx_peer_sync_resolve() {
  local set="${VOUCHRYX_PEER_REVOCATIONS_URL:-}" kept
  kept="$(vx_env_get VOUCHRYX_PEER_REVOCATIONS_URL)"
  case "$set" in
    none) return 0 ;;
    "")
      [ -n "$kept" ] || return 0
      if ! vx_same "$VX_PEER" "$(vx_env_get VOUCHRYX_PEER_ISSUER)"; then
        die "VOUCHRYX_PEER_ISSUER names another peer than the one kept in .env, and the revocation list address kept there (VOUCHRYX_PEER_REVOCATIONS_URL) is that peer's. Name VOUCHRYX_PEER_REVOCATIONS_URL for the new peer, or VOUCHRYX_PEER_REVOCATIONS_URL=none. Nothing was installed."
      fi
      VX_PEER_SYNC_URL="$kept" ;;
    *) VX_PEER_SYNC_URL="$set" ;;
  esac
  [[ "$VX_PEER_SYNC_URL" =~ ^https?://[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{1,5})?(/[A-Za-z0-9._~-]+)*/v1/revocations\.jws$ ]] \
    || die "VOUCHRYX_PEER_REVOCATIONS_URL (given now or kept in .env) must be the address of the peer's signed list, https://<host>/v1/revocations.jws: http or https, a host of lower-case labels, a path of letters, digits, '.', '_', '~' and '-', and nothing after .jws. Nothing was installed."
  PEER_SYNC_ON=1
}

# FILE: true when the identity map FILE declares unit peer with a budget_usd_month above 0. A text
# rule over the units' flat objects; the gateway image reads the whole map in section 3e.
vx_map_peer_budget_ok() {
  local flat obj
  { [ -f "$1" ] && [ -r "$1" ]; } || return 1
  flat="$(LC_ALL=C tr -d ' \t\r\n' <"$1")"
  [[ "$flat" =~ \{[^{}]*\"id\":\"peer\"[^{}]*\} ]] || return 1
  obj="${BASH_REMATCH[0]}"
  [[ "$obj" =~ \"budget_usd_month\":([0-9]*\.?[0-9]+)[,}] ]] && [[ "${BASH_REMATCH[1]}" =~ [1-9] ]]
}

# The peer's agents spend through this site's gateway in unit peer, and a unit with no budget is
# attribution only (tokenfuse's identity map), so peer agents come with a budget for that unit: on a
# box whose map this installer mints, VOUCHRYX_PEER_BUDGET_USD (kept in .env); on a box whose map is
# the operator's, unit peer's budget_usd_month in that map. Section 0, writes nothing.
vx_peer_budget_resolve() {
  local given="${VOUCHRYX_PEER_BUDGET_USD:-}" b map
  VX_PEER_BUDGET=""
  if [ -z "$VX_PEER_SPEC" ]; then
    [ -z "$given" ] \
      || die "VOUCHRYX_PEER_BUDGET_USD is the monthly budget of a peer site's agents, and no peer agents are named or kept (VOUCHRYX_PEER_AGENTS), so it would limit nobody. Nothing was installed."
    return 0
  fi
  if [ "${MINT_ON:-1}" != 1 ]; then
    [ -z "$given" ] \
      || die "VOUCHRYX_PEER_BUDGET_USD is for a box whose identity map the installer mints. This box's gateway reads your identity map, where the peer's agents' budget is unit peer's budget_usd_month. Drop VOUCHRYX_PEER_BUDGET_USD and put it in your map. Nothing was installed."
    map="${IDENTITY_MAP_FILE:-$STACK_DIR/identity/identity.json}"
    vx_map_peer_budget_ok "$map" \
      || die "your identity map ($map) declares no unit peer with a budget_usd_month above 0, and vouchryx enrols the peer site's agents in unit peer: the gateway would let them spend through this site with no unit limit. Add {\"id\": \"peer\", \"budget_usd_month\": <dollars a month>} to its units, then run again. Nothing was installed."
    return 0
  fi
  b="$given"
  [ -n "$b" ] || b="$(vx_env_get VOUCHRYX_PEER_BUDGET_USD)"
  [ -n "$b" ] \
    || die "VOUCHRYX_PEER_AGENTS enrols a peer site's agents in unit peer, and the identity map this installer mints gives that unit a budget only from VOUCHRYX_PEER_BUDGET_USD (dollars a month, for example 25), which is not set: the peer's agents would spend through this site with no unit limit. Set it, then run again. Nothing was installed."
  { [[ "$b" =~ ^[0-9]{1,9}(\.[0-9]{1,2})?$ ]] && [[ "$b" =~ [1-9] ]]; } \
    || die "VOUCHRYX_PEER_BUDGET_USD (given now or kept in .env) must be a positive number of dollars a month with at most two decimals, for example 25 or 12.50. Nothing was installed."
  VX_PEER_BUDGET="$b"
}

# Section 3, once .env exists and before agent_tokens_apply writes the doors:
# this site's issuer where compose reads it. The default is written too, so the
# doors and vouchryx read one line.
vx_issuer_apply() {
  local old
  old="$(vx_env_get VOUCHRYX_ISSUER)"
  vx_env_set VOUCHRYX_ISSUER "$VX_ISSUER"
  # A door line an earlier run left in .env follows this site's issuer even when this run
  # writes no door (agent tokens off, no delegation): otherwise the startup check would
  # stop this run and every later one over a line nothing rewrites.
  local v
  for v in TOKENFUSE_DELEGATION_ISSUER WARDRYX_AGENT_TOKEN_ISSUER; do
    [ -z "$(vx_env_get "$v")" ] || [ "$(vx_env_get "$v")" = "$VX_ISSUER" ] || vx_env_set "$v" "$VX_ISSUER"
  done
  if [ -n "$old" ] && ! vx_same "$old" "$VX_ISSUER"; then
    note "vouchryx: this site's issuer is now $VX_ISSUER (it was $old). Tokens minted under the old issuer are refused by the doors from their next start; every client signs its DPoP proof for $VX_ISSUER/v1/token"
  fi
  case "$VX_PEER_AUDIENCE_SET" in
    none) vx_env_forget VOUCHRYX_PEER_AUDIENCE ;;
    "") ;;
    *) vx_env_set VOUCHRYX_PEER_AUDIENCE "$VX_PEER_AUDIENCE" ;;
  esac
  [ -z "$VX_PEER_AUDIENCE" ] || note "vouchryx: agents here may ask for a token addressed to the peer $VX_PEER_AUDIENCE (vouchryx's peer exchange); the peer takes it only if it lists $VX_ISSUER as a |peer issuer and binds the agent to it"
}

# Section 3, right after agent_tokens_apply, which writes this site's own agent as VOUCHRYX_AGENTS:
# with a peer, that line and the peer's agents are staged as ./delegation/agents.next and the key set
# as ./delegation/peer.jwks.next (root, 0444; vouchryx reads neither name). Nothing else changes here:
# .env and the files vouchryx reads change together in vx_peer_commit, once vouchryx's own image has
# read what was staged (vx_peer_parse_check), so a refusal leaves the box as the last run left it.
vx_peer_apply() {
  local d="$STACK_DIR/delegation" enrolled tmp
  [ -n "$VX_PEER" ] || return 0
  enrolled="$(vx_env_get VOUCHRYX_AGENTS)"
  [ -n "$enrolled" ] || enrolled="$(head -n 1 "$d/agents" 2>/dev/null)"
  [[ "$enrolled" =~ ^agent://[^\|]+\|agents\|local\|sha256:[0-9a-f]{64}$ ]] \
    || die "internal: this site's own agent was not enrolled (VOUCHRYX_AGENTS) before the peer's agents were written beside it. Nothing was started."
  # agent_tokens_apply wrote VOUCHRYX_AGENTS again; a box that already reads an agents file had it
  # forgotten by the last commit, so it is forgotten again here and a refusal leaves .env as it was.
  [ -z "$(vx_env_get VOUCHRYX_AGENTS_FILE)" ] || vx_env_forget VOUCHRYX_AGENTS
  mkdir -p "$d" || die "could not make $d"
  tmp="$(mktemp "$d/.agents.XXXXXX")" || die "could not make a temporary file in $d"
  if ! { { printf '%s\n' "$enrolled"; [ -z "$VX_PEER_SPEC" ] || vx_peer_lines "$VX_PEER" "$VX_PEER_SPEC"; } >"$tmp" \
      && chmod 0444 "$tmp" && chown 0:0 "$tmp" && mv -f "$tmp" "$d/agents.next"; }; then
    rm -f "$tmp"
    die "could not stage the agents file $d/agents.next"
  fi
  tmp="$(mktemp "$d/.peer-jwks.XXXXXX")" || die "could not make a temporary file in $d"
  if ! { cat "$VX_PEER_JWKS_SRC" >"$tmp" && chmod 0444 "$tmp" && chown 0:0 "$tmp" && mv -f "$tmp" "$d/peer.jwks.next"; }; then
    rm -f "$tmp"
    die "could not stage the peer's key set in $d"
  fi
}

# Section 3e, once vouchryx's image is on the box (3c) and before anything starts: the image this box
# runs reads the files vx_peer_apply staged, in a throwaway container with no network, no capability
# and a read-only root, as vouchryx's own uid, under a throwaway signing key. It must start and enrol
# exactly the staged agents with the peer's one workload issuer. Anything else stops the run before
# the files are put in place: the shell rules above are a copy of vouchryx's grammar, and the running
# vouchryx, given a file it refuses, keeps the registry it holds (a removed agent goes on getting
# tokens) while every other check stays green. vouchryx's reason is printed with digests taken out.
vx_peer_parse_check() {
  local img="$1" d="$STACK_DIR/delegation" out="" want why
  [ -n "$VX_PEER" ] || return 0
  [ -n "$img" ] || die "no vouchryx image was resolved to read the peer's staged files with. Nothing was started."
  [ -f "$d/agents.next" ] || die "internal: the peer's agents file was not staged. Nothing was started."
  want="$(grep -c . "$d/agents.next" || true)"
  out="$(vx_registry_read "$img" "$d" "$VX_ISSUER" /etc/vouchryx/agents.next "$VX_PEER|$VX_ISSUER|/etc/vouchryx/peer.jwks.next|peer")" || {
    rm -f "$d/agents.next" "$d/peer.jwks.next"
    die "could not run vouchryx's image ($img) to read the peer's staged files. Nothing was started."
  }
  vx_registry_says "$want" "$out" && return 0
  why="$(sed -E 's/sha256:[0-9a-f]{64}/sha256:<digest>/g' <<<"$out" \
    | awk '/refusing to start/ && !d { sub(/.*refusing to start: /, ""); print; d = 1 }' | LC_ALL=C tr -cd '[:print:]' | cut -c1-400)"
  rm -f "$d/agents.next" "$d/peer.jwks.next"
  die "vouchryx itself does not take the peer's files this run staged, so they were not put in place and the running vouchryx keeps the ones it has: ${why:-it did not start enrolling exactly the $want staged agent(s) and one workload issuer, the peer}. Nothing was started."
}

# Section 3e, after vx_peer_parse_check: .env and the files vouchryx reads change together. The key
# set's digest is written first and the files renamed last, so any state a failure in between leaves
# is refused by the next run and by status (a copy that is not the recorded one is no peer's keys),
# never a new peer's issuer over an old peer's keys. With no peer, every peer line and file goes.
vx_peer_commit() {
  local d="$STACK_DIR/delegation" v had
  if [ -z "$VX_PEER" ]; then
    had="$(vx_env_get VOUCHRYX_PEER_ISSUER)"
    for v in VOUCHRYX_PEER_JWKS_SHA256 VOUCHRYX_PEER_ISSUER VOUCHRYX_PEER_AGENTS VOUCHRYX_PEER_BUDGET_USD VOUCHRYX_WORKLOAD_ISSUERS VOUCHRYX_AGENTS_FILE VOUCHRYX_PEER_REVOCATIONS VOUCHRYX_PEER_REVOCATIONS_URL; do
      vx_env_forget "$v"
    done
    rm -f "$d/agents" "$d/peer.jwks.json" "$d/agents.next" "$d/peer.jwks.next" || die "could not remove the peer's files from $d"
    if [ -n "$had" ]; then
      # A line nobody checked is not printed: it may hold anything a hand put there.
      if vx_peer_issuer_ok "$had"; then
        note "vouchryx: the peer site $had is no longer trusted, and its agents are no longer enrolled here"
      else
        note "vouchryx: the peer site kept in .env is no longer trusted, and its agents are no longer enrolled here"
      fi
    fi
    return 0
  fi
  { [ -f "$d/agents.next" ] && [ -f "$d/peer.jwks.next" ]; } \
    || die "internal: the peer's files were not staged before they were put in place. Nothing was started."
  vx_env_set VOUCHRYX_PEER_JWKS_SHA256 "$(vx_sha256 "$d/peer.jwks.next")"
  vx_env_set VOUCHRYX_PEER_ISSUER "$VX_PEER"
  if [ -n "$VX_PEER_SPEC" ]; then vx_env_set VOUCHRYX_PEER_AGENTS "$VX_PEER_SPEC"; else vx_env_forget VOUCHRYX_PEER_AGENTS; fi
  if [ -n "$VX_PEER_BUDGET" ]; then vx_env_set VOUCHRYX_PEER_BUDGET_USD "$VX_PEER_BUDGET"; else vx_env_forget VOUCHRYX_PEER_BUDGET_USD; fi
  vx_env_set VOUCHRYX_WORKLOAD_ISSUERS "$VX_PEER|$VX_ISSUER|$VX_PEER_JWKS_PATH|peer"
  # vouchryx 1.0 refuses a peer workload issuer with no revocations line: the file the carrier writes, or `unread`,
  # which keeps the exchange as it was (the peer's revocations are not read) and says so in vouchryx's start-up log.
  if [ -n "$VX_PEER_SYNC_URL" ]; then
    vx_env_set VOUCHRYX_PEER_REVOCATIONS_URL "$VX_PEER_SYNC_URL"
    vx_env_set VOUCHRYX_PEER_REVOCATIONS "$VX_PEER|$VX_PEER_REV_PATH"
  else
    vx_env_forget VOUCHRYX_PEER_REVOCATIONS_URL
    vx_env_set VOUCHRYX_PEER_REVOCATIONS "$VX_PEER|unread"
  fi
  vx_env_set VOUCHRYX_AGENTS_FILE "$VX_AGENTS_PATH"
  vx_env_forget VOUCHRYX_AGENTS
  { mv -f "$d/agents.next" "$d/agents" && mv -f "$d/peer.jwks.next" "$d/peer.jwks.json"; } \
    || die "could not put the peer's files in place in $d. Nothing was started."
  [ -z "$VX_PEER_SYNC_URL" ] || note "vouchryx: reads the peer's signed revocation list, carried by vouchryx-peer-sync from $VX_PEER_SYNC_URL every 3 seconds; a list older than a minute refuses the peer's exchanges, never this site's own"
  [ -n "$VX_PEER_SYNC_URL" ] || note "vouchryx: the peer's revocations are NOT read (VOUCHRYX_PEER_REVOCATIONS is $VX_PEER|unread): a subject the peer revoked keeps what it was issued here until its tokens expire. Give VOUCHRYX_PEER_REVOCATIONS_URL once both sites run vouchryx 1.0"
  note "vouchryx: takes tokens from the peer site $VX_PEER (a |peer workload issuer) for $(vx_peer_pairs "$VX_PEER_SPEC" | grep -c .) agent(s) bound to it, in unit peer${VX_PEER_BUDGET:+ ($VX_PEER_BUDGET USD a month)}; the registry is $d/agents"
}

# The startup check (CLAUDE.md invariant 88), run once every line is written and
# before anything starts: every door issuer in .env is this site's issuer, and a
# site with a peer has an issuer of its own that is not the peer's. Reads .env
# only, so it judges what compose will hand the containers.
vx_doors_issuer_check() {
  local own v door peer
  for v in VOUCHRYX_ISSUER TOKENFUSE_DELEGATION_ISSUER WARDRYX_AGENT_TOKEN_ISSUER VOUCHRYX_PEER_AUDIENCE; do
    ! vx_env_twice "$v" \
      || die "$STACK_DIR/.env holds $v more than once. compose and the shell take the last line, and this check would read the first. Keep one line. Nothing was started."
  done
  own="$(vx_env_get VOUCHRYX_ISSUER)"
  [ -n "$own" ] || own="$VX_ISSUER_DEFAULT"
  vx_issuer_ok "$own" || die "VOUCHRYX_ISSUER in $STACK_DIR/.env is not an absolute http or https URL with a host and no userinfo, query or fragment. Nothing was started."
  for v in TOKENFUSE_DELEGATION_ISSUER WARDRYX_AGENT_TOKEN_ISSUER; do
    door="$(vx_env_get "$v")"
    [ -n "$door" ] || continue
    [ "$door" = "$own" ] \
      || die "$v in $STACK_DIR/.env is not this site's issuer: vouchryx issues as $own (VOUCHRYX_ISSUER), and the door compares a token's iss with its line exactly. A door that trusts another issuer refuses every token this site's vouchryx mints, or takes tokens another site minted. Run the installer again and it writes the doors from VOUCHRYX_ISSUER. Nothing was started."
  done
  peer="$(vx_env_get VOUCHRYX_PEER_AUDIENCE)"
  [ -n "$peer" ] || return 0
  ! vx_same "$own" "$VX_ISSUER_DEFAULT" \
    || die "$STACK_DIR/.env names a peer (VOUCHRYX_PEER_AUDIENCE) and this site's VOUCHRYX_ISSUER is still $VX_ISSUER_DEFAULT, which every site of this estate starts with. Give this site an issuer of its own. Nothing was started."
  ! vx_same "$peer" "$own" \
    || die "VOUCHRYX_PEER_AUDIENCE in $STACK_DIR/.env is this site's own issuer. Nothing was started."
}
# vouchryx-issuer: end


# ---- 0g. a second door, on the OpenAI wire (opt-in) ----------------------------
# The gateway speaks the Anthropic wire, POST /v1/messages. An agent whose SDK
# speaks the OpenAI wire (POST /v1/chat/completions: an OpenAI client, an Ollama
# or vLLM one) needs a gateway that serves that door in front of an upstream that
# speaks it, because tokenfuse serves one wire per process and translates nothing
# (tokenfuse docs/26). OPENAI_DOOR=1 runs a second gateway, tokenfuse-gateway-openai:
# the same image with every hardened setting of the first, published on port 4110
# on the same bind as 4100 (CLAUDE.md invariant 32).
#
#   OPENAI_DOOR=1                          the door on; 0 turns it off; unset keeps
#                                          what an earlier run saved in .env
#   OPENAI_DOOR_UPSTREAM=https://...       the full endpoint it forwards to, ending
#                                          in /chat/completions, not a base URL
#   OPENAI_DOOR_CLIENT_KEYS_FILE=/path     the door's own keys file and identity
#   OPENAI_DOOR_IDENTITY_MAP_FILE=/path    map, in section 0f's formats
#
# The door hands each caller's Authorization header to the upstream, so this box
# keeps no provider key for it, and a metered upstream bills whoever's key the
# caller sends. That is why it never opens without keys and a map: with
# OPENAI_DOOR=1 and no upstream, no keys file or no map (given now, or kept in .env
# by an earlier run), this refuses HERE, before a package is installed, and never
# echoes what it was given. Keys and a map of its OWN, not the gateway's: a unit's
# month counter lives in one gateway process, so a unit in both maps would spend
# its cap once on each door, and section 3e refuses two maps that declare the same
# unit. The files themselves are checked by section 0f's block, run for this door
# by name. Off removes the container; its lines stay in .env for a later
# OPENAI_DOOR=1. (gate: scripts/openai-door.sh lifts this block out and runs it.)
# openai-door: begin
DOOR_ON=0             # 1 when this box runs the OpenAI door after this run
DOOR_SET=""           # what this run said: "" nothing, 1 on, 0 off
DOOR_UPSTREAM=""      # the endpoint the door forwards to after this run
DOOR_UPSTREAM_NEW=""  # the endpoint this run named, "" when it named none

door_env_get() { # NAME: what .env holds for NAME, single quotes removed
  local v
  [ -f "$STACK_DIR/.env" ] || return 0
  v="$(sed -n "/^$1=/{s///p;q;}" "$STACK_DIR/.env")"
  v="${v%$'\r'}"   # a file with CR LF line ends
  v="${v#\'}"
  v="${v%\'}"
  printf '%s' "$v"
}

door_env_set() { # NAME VALUE: replace or add NAME in .env, single-quoted
  local tmp
  case "$2" in *\'*|*$'\n'*|*$'\r'*) die "the value for $1 holds a quote or a line break, so it was not written to .env" ;; esac
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$tmp"
  printf "%s='%s'\n" "$1" "$2" >>"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
}

door_env_forget() { # NAME: drop NAME's line from .env
  local tmp
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  { grep -v "^$1=" "$STACK_DIR/.env" || true; } >"$tmp"
  cat "$tmp" >"$STACK_DIR/.env" || die "could not update $STACK_DIR/.env"
  rm -f "$tmp"
}

# URL: an http or https endpoint with a host, ending in /chat/completions, and
# nothing more: no credentials, no query, no fragment, and no space, quote or
# dollar, so the value is plain text to compose and to the shell that sources .env.
door_url_ok() {
  local LC_ALL=C re='^https?://([A-Za-z0-9._-]+|\[[0-9A-Fa-f:.]+\])(:[0-9]{1,5})?(/[A-Za-z0-9._~+-]+)*/chat/completions$'
  [[ "$1" =~ $re ]]
}

# Decide whether this box runs the door after this run, and refuse, naming what is
# missing, before anything has been touched.
door_resolve() {
  local saved
  DOOR_SET="${OPENAI_DOOR:-}"
  case "$DOOR_SET" in
    ""|0|1) ;;
    *) die "OPENAI_DOOR must be 1 (the OpenAI door on) or 0 (off). Nothing was installed." ;;
  esac
  saved="$(door_env_get OPENAI_DOOR)"
  case "$saved" in
    ""|1) ;;
    *) die ".env holds an OPENAI_DOOR other than 1. Fix or remove that line. Nothing was changed." ;;
  esac
  case "$DOOR_SET" in
    1) DOOR_ON=1 ;;
    0) DOOR_ON=0 ;;
    *) if [ "$saved" = 1 ]; then DOOR_ON=1; else DOOR_ON=0; fi ;;
  esac
  DOOR_UPSTREAM_NEW="${OPENAI_DOOR_UPSTREAM:-}"
  if [ "$DOOR_ON" != 1 ]; then
    [ -z "$DOOR_UPSTREAM_NEW${OPENAI_DOOR_CLIENT_KEYS_FILE:-}${OPENAI_DOOR_IDENTITY_MAP_FILE:-}" ] \
      || die "an OPENAI_DOOR_* setting was given with the OpenAI door off, so it would be ignored. Set OPENAI_DOOR=1 with it. Nothing was installed."
    DOOR_UPSTREAM=""
    return 0
  fi
  DOOR_UPSTREAM="$DOOR_UPSTREAM_NEW"
  [ -n "$DOOR_UPSTREAM" ] || DOOR_UPSTREAM="$(door_env_get OPENAI_DOOR_UPSTREAM)"
  [ -n "$DOOR_UPSTREAM" ] \
    || die "OPENAI_DOOR=1 needs OPENAI_DOOR_UPSTREAM, the full endpoint of an OpenAI-compatible provider, ending in /chat/completions (such as https://api.openai.com/v1/chat/completions). Nothing was installed."
  door_url_ok "$DOOR_UPSTREAM" \
    || die "OPENAI_DOOR_UPSTREAM must be an http or https URL with a host and no credentials, query or fragment, ending in /chat/completions: the full endpoint, not a base URL. Nothing was installed."
  [ -n "${OPENAI_DOOR_CLIENT_KEYS_FILE:-}" ] || [ -n "$(door_env_get OPENAI_DOOR_CLIENT_KEYS)" ] \
    || die "OPENAI_DOOR=1 needs OPENAI_DOOR_CLIENT_KEYS_FILE, a keys file of the door's own (secret:key_id lines): the door hands each caller's provider key to the upstream, so it never opens to callers it cannot name. Nothing was installed."
  [ -n "${OPENAI_DOOR_IDENTITY_MAP_FILE:-}" ] || [ -n "$(door_env_get OPENAI_DOOR_IDENTITY_MAP)" ] \
    || die "OPENAI_DOOR=1 needs OPENAI_DOOR_IDENTITY_MAP_FILE, an identity map of the door's own, with units no other map declares (README, \"A second door on the OpenAI wire\"). Nothing was installed."
}

# Write the decision where compose reads it. Called once .env exists. A run that
# says nothing changes nothing.
door_apply() {
  case "$DOOR_SET" in
    1) door_env_set OPENAI_DOOR 1 ;;
    0)
      door_env_forget OPENAI_DOOR
      note "OpenAI door: off. Its upstream, keys and map stay in .env for a later OPENAI_DOOR=1; remove the OPENAI_DOOR_ lines to forget them"
      ;;
  esac
  [ -z "$DOOR_UPSTREAM_NEW" ] || door_env_set OPENAI_DOOR_UPSTREAM "$DOOR_UPSTREAM_NEW"
  [ "$DOOR_ON" != 1 ] || note "OpenAI door: on, port 4110, forwarding to $DOOR_UPSTREAM"
}

# IMAGE MAP_A MAP_B: prints the ids of the units both maps declare, space-separated,
# nothing when they share none, and fails when the comparison could not run. A shell
# cannot read JSON, so python3 reads both, in a throwaway container of IMAGE (the
# console's image, which has it) with no network. Each map has already been read by
# the gateway image, so each is valid JSON.
door_units_shared() {
  local out
  [ -n "$1" ] || return 1
  out="$(docker run --rm --network none --entrypoint python3 \
      -v "$2:/maps/a.json:ro" -v "$3:/maps/b.json:ro" "$1" -c '
import json
def units(path):
    m = json.load(open(path))
    return {u["id"] for u in (m.get("units") or []) if isinstance(u, dict) and isinstance(u.get("id"), str)}
print(" ".join(sorted(units("/maps/a.json") & units("/maps/b.json"))))
' 2>/dev/null)" || return 1
  printf '%s' "$out"
}

# DOOR_IMAGE CONSOLE_IMAGE: section 3e for the door, once the gateway's own check
# has run and before anything is written. The door's pair is read by the gateway
# image it will run, as section 0f says; then the two maps the run will leave are
# compared, and two that declare one unit are refused. Leaves the gateway selected.
# A refusal removes both doors' staging directories, so nothing is left half done.
door_identity_check() {
  local a="" b="" shared
  [ "$DOOR_ON" = 1 ] || return 0
  identity_door openai
  identity_check "$1"
  [ -z "$IDENTITY_STAGE" ] || b="$IDENTITY_STAGE/identity.json"
  identity_door main
  [ -z "$IDENTITY_STAGE" ] || a="$IDENTITY_STAGE/identity.json"
  [ -n "$a" ] && [ -f "$a" ] && [ -n "$b" ] && [ -f "$b" ] || return 0
  if ! shared="$(door_units_shared "$2" "$a" "$b")"; then
    door_unstage
    die "could not compare the gateway's identity map with the OpenAI door's (python3 in ${2:-the console image}), so a unit in both could not be ruled out. Nothing was changed."
  fi
  if [ -n "$shared" ]; then
    door_unstage
    die "the gateway's identity map and the OpenAI door's both declare unit(s) $shared. A unit's month counter lives in one gateway process, so a unit in both maps would get its cap once on each door. Give each door units of its own. Nothing was changed."
  fi
}

# Both doors' staging directories, removed before a refusal of the pair. Run with the
# gateway selected, so its own is IDENTITY_STAGE and the door's was saved by name.
door_unstage() {
  local s
  for s in "$IDENTITY_STAGE" "${IDENTITY_openai_STAGE:-}"; do
    [ -z "$s" ] || rm -rf -- "$s"
  done
}

# Write what door_identity_check passed, as identity_apply does for the gateway.
door_identity_apply() {
  [ "$DOOR_ON" = 1 ] || return 0
  identity_door openai
  identity_apply
  identity_door main
}
# openai-door: end
# ---- 0g'. the OpenAI door toward Amazon Bedrock (CLAUDE.md invariant 90) -------------
# @decided 2026-12-09 (paraphrased): a door to Amazon Bedrock in eu-central-1, its key from
# the launcher's existing secrets mechanism, off by default, its spend in a FOCUS folder of
# its own. Bedrock serves the OpenAI chat-completions wire at
# https://bedrock-runtime.<region>.amazonaws.com/openai/v1/chat/completions with a Bedrock
# API key as the bearer, which is what the OpenAI door already speaks, so BEDROCK_DOOR=1 is
# a mode of that door and not a third gateway: this block names the door's upstream from the
# region, BEDROCK_KEY_FILE is the path of the key (never the bytes, as ANTHROPIC_KEY_FILE),
# and OPENAI_DOOR_PROVIDER='bedrock' in .env moves the door's trace to traces/gateway-bedrock
# and its key directory to ./upstream/bedrock (compose.yaml), so a key is never in the door
# while it forwards to another provider. The door keeps its own keys file and map (section 0g).
# BEDROCK_DOOR=0 turns the door off and forgets Bedrock's route; the key stays on the box.
# A refusal never prints what it was given. (gate: scripts/bedrock-door.sh)
# bedrock-door: begin
BEDROCK_ON=0          # 1 when the door forwards to Bedrock after this run
BEDROCK_SET=""        # what this run said: "" nothing, 1 on, 0 off
BEDROCK_REGION_NOW="" # the region the door's route names after this run
BEDROCK_KEY_SRC=""    # the file BEDROCK_KEY_FILE names, checked here
DOOR_PROVIDER=openai  # the provider the door's trace and key directories are named for

bedrock_region_ok() { # REGION: an AWS region name, such as eu-central-1, and nothing else
  local LC_ALL=C re='^[a-z]{2}(-[a-z]+)+-[0-9]{1,2}$'
  [ "${#1}" -le 32 ] && [[ "$1" =~ $re ]]
}

bedrock_route() { # REGION: Bedrock's OpenAI-compatible chat-completions endpoint there
  printf 'https://bedrock-runtime.%s.amazonaws.com/openai/v1/chat/completions' "$1"
}

bedrock_host() { # URL: true when URL is on a Bedrock runtime host, any spelling or variant (FIPS)
  local u host
  u="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  host="${u#*://}"
  host="${host%%/*}"
  host="${host%%:*}"
  host="${host%.}"
  case "$host" in
    bedrock-runtime*|*.bedrock-runtime*|*bedrock*.amazonaws.com) return 0 ;;
  esac
  return 1
}

# Before anything is installed: decide, refuse, and hand door_resolve the door it runs.
bedrock_resolve() {
  local saved why
  BEDROCK_SET="${BEDROCK_DOOR:-}"
  case "$BEDROCK_SET" in
    ""|0|1) ;;
    *) die "BEDROCK_DOOR must be 1 (the OpenAI door forwards to Amazon Bedrock) or 0 (it does not). Nothing was installed." ;;
  esac
  saved="$(door_env_get OPENAI_DOOR_PROVIDER)"
  case "$saved" in
    ""|openai|bedrock) ;;
    *) die ".env holds an OPENAI_DOOR_PROVIDER other than openai or bedrock, and compose names the door's key directory from it. Fix or remove that line. Nothing was changed." ;;
  esac
  case "$BEDROCK_SET" in
    1) BEDROCK_ON=1 ;;
    0) BEDROCK_ON=0 ;;
    *) if [ "$saved" = bedrock ]; then BEDROCK_ON=1; else BEDROCK_ON=0; fi ;;
  esac
  if [ "$BEDROCK_ON" != 1 ]; then
    DOOR_PROVIDER=openai
    [ -z "${BEDROCK_KEY_FILE:-}${BEDROCK_REGION:-}" ] \
      || die "a BEDROCK_* setting was given with the Bedrock door off, so it would be ignored. Set BEDROCK_DOOR=1 with it. Nothing was installed."
    if bedrock_host "${OPENAI_DOOR_UPSTREAM:-}"; then
      die "OPENAI_DOOR_UPSTREAM names a Bedrock runtime host. Use BEDROCK_DOOR=1 with BEDROCK_KEY_FILE instead, so the door holds the Bedrock key in a directory of its own and writes a trace of its own. Nothing was installed."
    fi
    if [ "$BEDROCK_SET" = 0 ] && [ "$saved" = bedrock ]; then
      # The door's saved upstream is Bedrock's route: leaving Bedrock turns the door off,
      # unless this run names the upstream it moves to.
      if [ -z "${OPENAI_DOOR_UPSTREAM:-}" ]; then
        [ "${OPENAI_DOOR:-}" != 1 ] \
          || die "BEDROCK_DOOR=0 with OPENAI_DOOR=1 needs OPENAI_DOOR_UPSTREAM, the endpoint the door moves to; its saved upstream is Bedrock's. Nothing was installed."
        OPENAI_DOOR=0
      fi
    fi
    return 0
  fi
  [ -z "${OPENAI_DOOR_UPSTREAM:-}" ] \
    || die "BEDROCK_DOOR=1 names the door's upstream itself, from BEDROCK_REGION; OPENAI_DOOR_UPSTREAM beside it would be ignored. Give one of the two. Nothing was installed."
  if [ "${OPENAI_DOOR:-}" = 0 ]; then
    [ "$BEDROCK_SET" = 1 ] \
      || die "OPENAI_DOOR=0 on a box whose OpenAI door forwards to Amazon Bedrock: turn it off with BEDROCK_DOOR=0, which also forgets Bedrock's route. Nothing was installed."
    die "BEDROCK_DOOR=1 with OPENAI_DOOR=0: the Bedrock door is the OpenAI door, so it cannot be on while that door is off. Nothing was installed."
  fi
  [ -z "${OPENAI_KEY_FILE:-}" ] \
    || die "BEDROCK_DOOR=1 with OPENAI_KEY_FILE: while it forwards to Bedrock the door holds the Bedrock key, given as BEDROCK_KEY_FILE. Nothing was installed."
  BEDROCK_REGION_NOW="${BEDROCK_REGION:-}"
  [ -n "$BEDROCK_REGION_NOW" ] || BEDROCK_REGION_NOW="$(door_env_get BEDROCK_REGION)"
  [ -n "$BEDROCK_REGION_NOW" ] || BEDROCK_REGION_NOW=eu-central-1
  bedrock_region_ok "$BEDROCK_REGION_NOW" \
    || die "BEDROCK_REGION must be an AWS region name such as eu-central-1, and the value given is not printed. Nothing was installed."
  if [ -n "${BEDROCK_KEY_FILE:-}" ]; then
    why="$(upstream_why "$BEDROCK_KEY_FILE")"
    [ -z "$why" ] || die "BEDROCK_KEY_FILE $why, so it cannot be the Bedrock door's key. It names a file that holds a Bedrock API key, not the key itself. Nothing was installed."
    BEDROCK_KEY_SRC="$BEDROCK_KEY_FILE"
  elif [ ! -f "$STACK_DIR/upstream/bedrock/key" ]; then
    die "BEDROCK_DOOR=1 needs BEDROCK_KEY_FILE, a file holding a Bedrock API key, the bearer Bedrock's OpenAI-compatible route takes. Nothing was installed."
  fi
  # Handed to door_resolve only where .env does not already say it, so a re-run that says
  # nothing rewrites no line.
  [ "$(door_env_get OPENAI_DOOR)" = 1 ] || OPENAI_DOOR=1
  [ "$(door_env_get OPENAI_DOOR_UPSTREAM)" = "$(bedrock_route "$BEDROCK_REGION_NOW")" ] \
    || OPENAI_DOOR_UPSTREAM="$(bedrock_route "$BEDROCK_REGION_NOW")"
  DOOR_PROVIDER=bedrock
}

# Once .env exists, after door_apply and before upstream_apply.
bedrock_apply() {
  if [ "$BEDROCK_ON" = 1 ]; then
    [ "$(door_env_get OPENAI_DOOR_PROVIDER)" = bedrock ] || door_env_set OPENAI_DOOR_PROVIDER bedrock
    [ "$(door_env_get BEDROCK_REGION)" = "$BEDROCK_REGION_NOW" ] || door_env_set BEDROCK_REGION "$BEDROCK_REGION_NOW"
    note "Bedrock door: the OpenAI door forwards to Amazon Bedrock in $BEDROCK_REGION_NOW; its trace is traces/gateway-bedrock and its spend the FOCUS folder gateway-bedrock"
    return 0
  fi
  [ -f "$STACK_DIR/.env" ] || return 0
  if [ -n "$(door_env_get OPENAI_DOOR_PROVIDER)" ]; then
    door_env_forget OPENAI_DOOR_PROVIDER
    door_env_forget BEDROCK_REGION
    note "Bedrock door: off. Its key stays in $STACK_DIR/upstream/bedrock/key for a later BEDROCK_DOOR=1"
  fi
  # Bedrock's route is never left as the door's upstream once the door is not Bedrock's,
  # so a later OPENAI_DOOR=1 cannot send an OpenAI key to AWS.
  if bedrock_host "$(door_env_get OPENAI_DOOR_UPSTREAM)"; then
    door_env_forget OPENAI_DOOR_UPSTREAM
  fi
}
# bedrock-door: end
bedrock_resolve
door_resolve
identity_door main
identity_resolve
if [ "$DOOR_ON" = 1 ]; then
  identity_door openai
  identity_resolve
  identity_door main
fi
pii_config_resolve
mint_resolve
upstream_resolve
agent_tokens_resolve
vx_issuer_resolve
tool_hold_resolve
tool_hold_upgrade_check

say "installing docker and git"
export DEBIAN_FRONTEND=noninteractive
# `--no-remove` on every apt line here, and it is not decoration. On Debian 13
# the distro's `docker-buildx` depends on Debian's `docker-cli`, which
# conflicts with Docker's own `docker-ce-cli`, so on a box running Docker CE
# `apt-get install docker-buildx` resolves to `Remv docker-ce` and `Remv
# docker-ce-cli` (#55, measured 2026-09-17 with `apt-get install -s`): this
# installer would have taken Docker off the box it was about to run Docker's
# workloads on. `--no-remove` makes that resolution an error rather than a
# removal, whichever package is being asked for.
if ! command -v docker >/dev/null 2>&1; then
  apt-get update -qq
  # docker.io from the distro, not get.docker.com: one less script piped from
  # the internet on a box that is about to hold an enforcement plane.
  # docker-buildx as well: the distro's docker.io does not include it, and
  # without it every build runs on the deprecated legacy builder.
  apt-get install -y -qq --no-remove docker.io docker-buildx git curl >/dev/null 2>&1 \
    || apt-get install -y -qq --no-remove docker.io git curl >/dev/null
else
  apt-get update -qq >/dev/null 2>&1 || true
  apt-get install -y -qq --no-remove git curl >/dev/null 2>&1 || true
  # buildx here too, not only on the first-install branch: a box that already
  # had docker may not have it, and every build then runs on the deprecated
  # legacy builder while telling you so twice per image. But asked for only
  # when it is missing: a box with Docker CE already has it, as
  # docker-buildx-plugin, and the distro's package is the one that removes
  # Docker CE. And when it is missing on a Docker CE box, asked for from
  # Docker's own repository, which is where that box's packages come from.
  # Either install may fail and the box goes on without it: a build is the
  # BUILD_FROM_SOURCE path, and a pull needs no builder at all.
  if ! docker buildx version >/dev/null 2>&1; then
    if grep -q '^Status: install ok installed' <<<"$(dpkg -s docker-ce 2>/dev/null)"; then
      apt-get install -y -qq --no-remove docker-buildx-plugin >/dev/null 2>&1 || true
    else
      apt-get install -y -qq --no-remove docker-buildx >/dev/null 2>&1 || true
    fi
  fi
fi
systemctl enable --now docker >/dev/null 2>&1 || die "docker did not start."
# Compose v2 as a plugin, or the standalone binary, or neither.
if docker compose version >/dev/null 2>&1; then
  COMPOSE=(docker compose)
elif command -v docker-compose >/dev/null 2>&1; then
  COMPOSE=(docker-compose)
else
  apt-get install -y -qq --no-remove docker-compose-v2 >/dev/null 2>&1 || apt-get install -y -qq --no-remove docker-compose >/dev/null 2>&1 || true
  if docker compose version >/dev/null 2>&1; then COMPOSE=(docker compose)
  elif command -v docker-compose >/dev/null 2>&1; then COMPOSE=(docker-compose)
  else die "no docker compose available; install the docker-compose-v2 package."; fi
fi
note "docker $(docker --version | awk '{print $3}' | tr -d ,), compose present"



# ---- 1. this repo, whether cloned or piped ----------------------------------
# The browser's profile, which compose.yaml names by a path beside itself.
BROWSER_SECCOMP=seccomp/chromium-v1.json
# HERE is the tree this script was read from, and only that: a piped script has no file, and the directory the
# operator happens to stand in is not a tree (with `$0` as the fallback, a compose.yaml in the current directory
# was taken for one). A piped install never reaches here: tree_bootstrap above has already run the verified
# tree's own install.sh, which has its tree beside it (invariant 84).
# What a tree is, by name (scripts/keys-verb-is-safe.sh holds this to git's own list). A tree copied from a box also
# holds that box's .env, journals, locks, keys and policy, and none of it is copied: what is not named here is the
# box's own, whether this box has one or not.
STACK_TREE_FILES=".git .githooks .github .gitignore .secretscan-allow CLAUDE.md LICENSE README.md SECURITY.md apparmor assets components.json compose.yaml docs drill-scenarios evidence examples features guest-door/Caddyfile hardening-exceptions.json install.sh scripts seccomp"
tree_copy() { # FROM TO
  local f to
  for f in $STACK_TREE_FILES; do
    if [ ! -e "$1/$f" ] && [ ! -L "$1/$f" ]; then continue; fi
    to="$2"
    case "$f" in */*) to="$2/${f%/*}"; mkdir -p "$to" || return 1 ;; esac
    cp -a "$1/$f" "$to/" || return 1
  done
}
# What an operator writes for a box. An older installer copied these from a checkout with the rest, so one that
# lies there and is not what the box has is named, and its content is not.
STACK_OPERATOR_FILES=".env compose.override.yaml environments guest-callbacks.txt guests.txt policy.yaml"
tree_left_behind() { # FROM TO
  local f
  for f in $STACK_OPERATOR_FILES; do
    if [ ! -e "$1/$f" ] || diff -rq "$1/$f" "$2/$f" >/dev/null 2>&1; then continue; fi
    note "$f in $1 is not copied. If it is for this box, put it in $2 and run this again"
  done
}
HERE=""
if tree_is_beside; then HERE="$(cd "$(dirname "$SELF")" && pwd)"; fi
mkdir -p "$STACK_DIR"
# A first install had no directory to lock until now.
keys_lock_install
rollback_floor_check
secrets_install_guard
if [ -n "$HERE" ]; then
  stack_version_check "$HERE/compose.yaml"
  journal_begin "$HERE"
  if [ "$HERE" != "$STACK_DIR" ]; then
    tree_copy "$HERE" "$STACK_DIR" || die "could not copy the tree to $STACK_DIR. Is the disk full? Run this again when that is put right."
    tree_left_behind "$HERE" "$STACK_DIR"
  fi
else
  die "no tree beside this script, and no verified tree was fetched for it. Nothing was changed."
fi
# Mounted into containers from the tree, and `cp -a` keeps what a checkout made under a closed umask gave them.
for f in drill-scenarios policy.yaml; do
  [ ! -e "$STACK_DIR/$f" ] || chmod -R a+rX "$STACK_DIR/$f" || die "could not make $STACK_DIR/$f readable"
done
cd "$STACK_DIR"

# ---- 1a. the guests' two proxies (CLAUDE.md invariant 77) ----------------------
# guest-door and guest-callback run as nobody and read their configuration through a read-only mount,
# so it is world-readable whatever umask copied the tree. guest-callbacks.txt is read here, before
# anything long, and a line that is not one call back stops the run. guest-callback's configuration
# names core's subnets, which exist once the stack is up, so it is written after `up` (section 7);
# here it only has to exist, because Docker makes a missing mount source a directory owned by root.
GCB_GUESTS="$( { sed 's/#.*//' guests.txt 2>/dev/null || true; } | awk 'NF == 1 { print $1 }')"
guest_callbacks_read "$GCB_GUESTS" || die "$GCB_WHY. Nothing was started."
mkdir -p guest-door/callback || die "could not make guest-door/callback for guest-callback's configuration"
if [ ! -e guest-door/callback/Caddyfile ]; then
  GCB_KEEP="$GCB"
  GCB=""
  guest_callbacks_caddyfile "" >guest-door/callback/Caddyfile || die "could not write guest-door/callback/Caddyfile"
  GCB="$GCB_KEEP"
fi
if ! chmod 0755 guest-door guest-door/callback || ! chmod 0644 guest-door/Caddyfile guest-door/callback/Caddyfile; then
  die "could not make guest-door's configuration readable by the proxies, which run as nobody"
fi

# ---- 1b. notifications, asked BEFORE anything long ---------------------------
# Asked here for the same reason the cluster installer asks its questions at the
# top: an operator should answer everything they have to answer before a long
# build, not after it. Blank is a real answer and the default one.
#
# On a re-run this asks nothing. `.env` already holds the answer, and invariant
# 2 (works twice, untouched) means a second run must not re-interrogate an
# operator or quietly change what the first run set up.
ALERT_TO="${ALERT_TO:-}"
SMTP_HOST="${SMTP_HOST:-}"
SMTP_FROM="${SMTP_FROM:-}"
SMTP_USER="${SMTP_USER:-}"
SMTP_PASS="${SMTP_PASS:-}"
SMTP_TLS="${SMTP_TLS:-}"
ALERT_CONFIGURED_NOW=0
if grep -q '^ALERT_TO=' .env 2>/dev/null; then
  note "notifications already configured in .env, left as is"
elif [ -n "$ALERT_TO" ]; then
  note "notifications configured from the environment"
  ALERT_CONFIGURED_NOW=1
elif { exec 4<>/dev/tty; } 2>/dev/null; then
  cat >&4 <<'TXT'

   Notifications. This box can write to you when one of your own agents
   crosses a line: a budget gone, a policy denial, a run killed, an agent
   behaving unlike itself. The mail comes from this box, it carries a link
   into this box's console, and it never carries a button that acts.

   Leave the address blank for no notifications. The notifier still runs and
   still watches, it simply has nobody to write to.

TXT
  printf '   address for alerts (blank = none): ' >&4
  IFS= read -r ans <&4 || ans=""
  ALERT_TO="$(printf '%s' "$ans" | tr -d '[:space:]')"
  if [ -n "$ALERT_TO" ]; then
    while [ -z "$SMTP_HOST" ]; do
      printf '   mail server as host:port (e.g. smtp.example.com:587): ' >&4
      IFS= read -r ans <&4 || ans=""
      ans="$(printf '%s' "$ans" | tr -d '[:space:]')"
      case "$ans" in
        "")  printf '   without one, this box has nothing to hand the mail to.\n' >&4 ;;
        *:*) SMTP_HOST="$ans" ;;
        *)   printf '   needs a port too: %s:587 for submission, :465 for implicit TLS.\n' "$ans" >&4 ;;
      esac
    done
    if [ -z "$SMTP_TLS" ]; then
      while :; do
        printf '   TLS: blank for STARTTLS (implicit on port 465), or starttls, implicit, plain (loopback only): ' >&4
        IFS= read -r ans <&4 || ans=""
        ans="$(printf '%s' "$ans" | tr -d '[:space:]')"
        case "$ans" in
          ""|starttls|implicit) SMTP_TLS="$ans"; break ;;
          plain)
            if smtp_tls_loopback "$SMTP_HOST"; then SMTP_TLS=plain; break; fi
            printf '   plain is for a loopback host only, and %s is not one.\n' "$SMTP_HOST" >&4 ;;
          *) printf '   not a TLS mode: starttls, implicit, plain, or blank.\n' >&4 ;;
        esac
      done
    fi
    printf '   sender address [%s]: ' "$ALERT_TO" >&4
    IFS= read -r ans <&4 || ans=""
    ans="$(printf '%s' "$ans" | tr -d '[:space:]')"
    SMTP_FROM="${ans:-$ALERT_TO}"
    printf '   username (blank = server wants no authentication): ' >&4
    IFS= read -r ans <&4 || ans=""
    SMTP_USER="$(printf '%s' "$ans" | tr -d '[:space:]')"
    if [ -n "$SMTP_USER" ]; then
      printf '   password: ' >&4
      IFS= read -rs SMTP_PASS <&4 || SMTP_PASS=""; printf '\n' >&4
    fi
    ALERT_CONFIGURED_NOW=1
  fi
  exec 4>&-
else
  note "no terminal to ask on: no notifications. Set ALERT_TO and SMTP_HOST in the"
  note "environment and re-run, or edit .env afterwards, to add them."
fi
if [ "$ALERT_CONFIGURED_NOW" = 1 ]; then env_quotable ALERT_TO SMTP_HOST SMTP_FROM SMTP_USER SMTP_PASS SMTP_TLS; fi

# ---- 1c. typed answers, asked BEFORE anything long -----------------------------
# Asked only when nothing has answered it: no TYPED_MODE or TYPED_* in the
# environment, no WITH_TYPED=1 (that is the stub, unchanged, and is not
# re-asked), and .env holds no TYPED_MODE from an earlier run. Blank is a real
# answer, off, and it is written down so the next run does not ask again
# (invariant 2). With no terminal it asks nothing, and the choice is the
# environment's alone; see README, "Typed answers: choose where your data goes".
if [ "$TYPED_PLANE" = off ] && [ "$TYPED_EXPLICIT" = 0 ] && [ -z "$TYPED_SAVED_MODE" ] \
   && [ -z "${WITH_TYPED:-}" ]; then
  if { exec 4<>/dev/tty; } 2>/dev/null; then
    cat >&4 <<'TXT'

   Typed answers. typryx answers a typed question (a choice, a score, a yes or
   no) with a probability, so an agent can be checked against something other
   than its own say-so. Where should the answers come from?

     jev        a hosted service, TypeSafe's Jev. The fields each question names
                (and its instructions) leave this box for api.typesafe.ai. Metered.
     own-model  a model server you run, Ollama or vLLM. Questions go to that
                server and nowhere else: nothing leaves your own hardware.
     off        typryx is not installed. Nothing leaves. This is the default.

TXT
    tans=""
    while [ -z "$tans" ]; do
      printf '   Typed answers: jev / own-model / off [off]: ' >&4
      IFS= read -r ans <&4 || ans=""
      ans="$(printf '%s' "$ans" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
      case "$ans" in
        ""|off) tans=off ;;
        jev|own-model) tans="$ans" ;;
        *) printf '   choose jev, own-model or off (or press enter for off).\n' >&4 ;;
      esac
    done
    if [ "$tans" = jev ]; then
      tpath=""
      while [ -z "$tpath" ]; do
        printf '   path of a file holding your Jev key (blank = off instead): ' >&4
        IFS= read -r ans <&4 || ans=""
        ans="$(printf '%s' "$ans" | tr -d '[:space:]')"
        if [ -z "$ans" ]; then tans=off; break; fi
        if typed_file_ok "$ans"; then tpath="$ans"; else printf '   that is not a readable, non-empty file. It has to be the path of a file, not the key itself.\n' >&4; fi
      done
      [ "$tans" != jev ] || TYPED_JEV_KEY_FILE="$tpath"
    elif [ "$tans" = own-model ]; then
      turl=""
      while [ -z "$turl" ]; do
        printf '   server URL ending in /v1, e.g. http://host.docker.internal:11434/v1 (blank = off instead): ' >&4
        IFS= read -r ans <&4 || ans=""
        ans="$(printf '%s' "$ans" | tr -d '[:space:]')"
        if [ -z "$ans" ]; then tans=off; break; fi
        if typed_url_ok "$ans"; then turl="$ans"; else printf '   needs an http or https URL, no credentials, ending in /v1.\n' >&4; fi
      done
      if [ "$tans" = own-model ]; then
        tname=""
        while [ -z "$tname" ]; do
          printf '   model name, e.g. qwen2.5:7b (blank = off instead): ' >&4
          IFS= read -r ans <&4 || ans=""
          ans="$(printf '%s' "$ans" | tr -d '[:space:]')"
          if [ -z "$ans" ]; then tans=off; break; fi
          tname="$ans"
        done
      fi
      if [ "$tans" = own-model ]; then
        printf '   path of a file holding the server key (blank = the server needs none): ' >&4
        IFS= read -r ans <&4 || ans=""
        ans="$(printf '%s' "$ans" | tr -d '[:space:]')"
        if [ -n "$ans" ]; then
          if typed_file_ok "$ans"; then TYPED_MODEL_KEY_FILE="$ans"; else printf '   not a readable, non-empty file, so no key will be used.\n' >&4; fi
        fi
        TYPED_MODEL_URL="$turl"
        TYPED_MODEL_NAME="$tname"
      fi
    fi
    exec 4>&-
    TYPED_MODE="$tans"
    typed_resolve
  else
    note "no terminal to ask on: typed answers stay off. Set TYPED_MODE=jev or TYPED_MODE=own-model"
    note "in the environment and re-run to choose where they come from (README has the variables)."
  fi
fi

# ---- 2. images ---------------------------------------------------------------
# PULLED, not built. This section used to open with "Built here rather than
# pulled: there is no public registry for these, and a private one is another
# component to secure and another bill." That sentence was true when it was
# written and stopped being true on 2026-09-01, when the estate finished
# publishing every plane to ghcr.io and the CLUSTER launcher stopped building
# on its nodes. This launcher was left behind, so a person installing on their
# own box kept paying a compile for images that already existed, and the
# comment above told them it was necessary.
#
# What is still built here, and why: `caddy` and `wg`. They are the operator's
# door rather than a plane, they live in stack-k8s/images rather than in a
# service repository, and until stack-k8s publishes them there is nothing to
# pull. Both are small next to what used to be here.
#
# BUILD_FROM_SOURCE=1 restores the old path in full, for the two cases a
# registry does not serve: a change that is not released yet, and a plane of
# your own checkout. It still needs ghcr.io: the console's build starts from
# engine images there, and the planes it does not build run as published. It is
# the same escape hatch, and the same name, that stack-k8s/cloud/*/deploy-*.sh carries.
BUILD_FROM_SOURCE="${BUILD_FROM_SOURCE:-}"

# local-images: begin
# The images BUILD_FROM_SOURCE builds, and the .env line that points compose at each: the variable, then the name.
# Without these lines a build compiles every plane and then runs the PUBLISHED ones anyway, which is the worst of
# both: the wait is paid and the change being tested is not what runs.
#
# Each is built as `stack.invalid/<name>:dev`. Until 1.24.0 it was `stack/<name>:dev`, which is also a name on Docker
# Hub: with the image gone, or never built, docker pulls whatever somebody put there, checked by nobody. .invalid is
# a domain that never resolves (RFC 6761), so docker runs the image that is on this box or fails, now and when a
# person starts a profile later (CLAUDE.md invariant 44).
#
# An image counts as built here only when its id is the one this installer recorded right after its own build, in
# .local-images (root's, 0600). Its name says nothing: an image under an old `stack/<name>:dev` may be the one docker
# fetched from Docker Hub, so it is never given the new name, and never removed either. A line that names an image
# with no such record leaves .env, so compose goes back to the published image it pins and section 3c checks that
# one. A build from source points the line at the new name instead, which nothing can answer for until it is built.
# Only the exact names this installer writes are touched: another value is the operator's. What compose makes of
# the file, however a line is spelled, is judged by image_local_check before anything runs.
#
# One asymmetry worth the line: the published gateway and control plane are two images, and the local build is one
# carrying both binaries. The `command:` entries need no switch because stack-k8s/images/tokenfuse.Dockerfile
# installs the gateway under BOTH names, `tokenfuse` and `tokenfuse-gateway`, so the one compose names resolves.
LOCAL_IMAGES='
WARDRYX_IMAGE wardryx
IDRYX_IMAGE idryx
HERALDYX_IMAGE heraldyx
SCOPYX_IMAGE scopyx
SCOPYX_BROWSER_IMAGE scopyx-browser
TOKENFUSE_IMAGE tokenfuse
TOKENFUSE_CLOUD_IMAGE tokenfuse
CONSOLE_IMAGE genaryx
TRAILRYX_IMAGE trailryx
CADDY_IMAGE caddy
WG_IMAGE wg
'
# An image compose resolved, when it bears a name of the table. 1: it bears none. It dies on the older
# `stack/<name>:dev`, with Docker Hub's host before it or not: that name can be pulled, and no record is ever kept
# under it. Under the present name only the recorded id counts. A build from source passes a name nothing here
# answers to (the browser, not built), because docker cannot fetch it either.
image_local_check() { # REF
  local var name old="" host="${1%%/*}"
  host="${host,,}"
  if [[ "$1" =~ ^([^/]+/)?stack/([a-z-]+):dev(@.*)?$ ]]; then
    case "${BASH_REMATCH[1]:+$host}" in
      ""|docker.io|*.docker.io|docker.io:*|*.docker.io:*) old="${BASH_REMATCH[2]}" ;;
    esac
  fi
  while read -r var name; do
    [ -n "$var" ] || continue
    if [ "$old" = "$name" ] || [ "$old" = genaryx-console ]; then
      die "$1 is the name an earlier version gave an image it built here, and it is also a name on Docker Hub, so nothing says whose image it is. It was not used and the stack was not started. Remove the line that names it from .env or compose.override.yaml and run again, with BUILD_FROM_SOURCE=1 if you want a build of your own"
    fi
    [ "$1" = "stack.invalid/$name:dev" ] || continue
    if local_image_is_ours "$name"; then
      note "$name runs from the image this box built"
      return 0
    fi
    if docker image inspect "$1" >/dev/null 2>&1; then
      die "$1 is on this box, and it is not the image this installer recorded when it built $name. It was not used and the stack was not started. Remove it (docker rmi $1) and the line that names it in .env, or build it again with BUILD_FROM_SOURCE=1 (the browser: WITH_BROWSER=1 too)"
    fi
    [ -z "${BUILD_FROM_SOURCE:-}" ] || return 0
    die "$1 is a build that is not on this box. The stack was not started. Remove the line that names it from .env or compose.override.yaml, or build it with BUILD_FROM_SOURCE=1 (the browser: WITH_BROWSER=1 too)"
  done <<<"$LOCAL_IMAGES"
  return 1
}
# The ghcr.io images a Dockerfile names (a base, a copy out of one, an ARG's default) end up in what it builds, so
# each is held to its own repository's signature before the build pulls it.
build_bases_verify() { # DOCKERFILE
  local img bases
  bases="$(grep -v '^[[:space:]]*#' "$1" | grep -oiE "ghcr\.io/[^][:space:],\"'}]+" | sort -u)" || bases=""
  [ -n "$bases" ] || return 0
  cosign_install
  while read -r img; do image_verify "$img"; done <<<"$bases"
}
local_image_built() { # NAME: right after its `docker build`, the id of what was built, recorded
  local id rec="$STACK_DIR/.local-images"
  id="$(docker image inspect --format '{{.Id}}' "stack.invalid/$1:dev" 2>/dev/null)" || id=""
  [ -n "$id" ] || die "docker does not show the image it just built, stack.invalid/$1:dev"
  if ! ( umask 077
    { grep -v "^$1 " "$rec" 2>/dev/null || true; printf '%s %s\n' "$1" "$id"; } | sort >"$rec.new" ) \
    || ! mv -f "$rec.new" "$rec"; then
    die "could not record in $rec that this box built $1"
  fi
}
local_image_is_ours() { # NAME: the image under its name is the one the record holds
  local id
  id="$(docker image inspect --format '{{.Id}}' "stack.invalid/$1:dev" 2>/dev/null)" && [ -n "$id" ] || return 1
  grep -qxF -- "$1 $id" "$STACK_DIR/.local-images" 2>/dev/null
}
local_images_settle() {
  local var name cur want
  while read -r var name; do
    [ -n "$var" ] || continue
    want="stack.invalid/$name:dev"
    # The last line, which is the one compose takes, without its quotes.
    cur="$(sed -n "s/^$var=//p" "$STACK_DIR/.env" | tail -1)"
    cur="${cur%$'\r'}"
    cur="${cur#[\'\"]}"
    cur="${cur%[\'\"]}"
    case "$cur" in
      "stack/$name:dev"|"$want") ;;
      stack/genaryx-console:dev) [ "$var" = CONSOLE_IMAGE ] || continue ;; # the console's tag before 1.15.0
      "") # no line yet: a build writes one, as it always has, and leaves an empty one alone
        [ -n "$BUILD_FROM_SOURCE" ] || continue
        if grep -q "^$var=" "$STACK_DIR/.env"; then continue; fi
        ;;
      *) continue ;;
    esac
    if local_image_is_ours "$name"; then
      [ "$cur" = "$want" ] || typed_set_env "$var" "$want"
    elif [ -n "$BUILD_FROM_SOURCE" ]; then
      [ "$cur" = "$want" ] || typed_set_env "$var" "$want"
      note "$name was not built, so what runs it does not start until it is (the browser: WITH_BROWSER=1). $var names $want, which no registry has"
    else
      typed_forget_env "$var"
      note "$var named $cur, and this box has no record of building it, so the line left .env and the published image runs. For a build of your own, run BUILD_FROM_SOURCE=1 ./install.sh"
    fi
  done <<<"$LOCAL_IMAGES"
}
# local-images: end

# The image definitions, fetched ONLY on the build path (CLAUDE.md invariant 76). Every image this
# launcher runs is published, so the ordinary path reads nothing of stack-k8s, and a tarball of its
# main branch, unpacked as root with no pin and no check of what came, is a download the box does not
# need. It used to be fetched on every run, "because a build that discovers its Dockerfiles are
# missing ten minutes in is the failure that put this fetch here": that failure is the build path's,
# so the fetch is its first step, and a build still dies before it compiles anything.
#
# The whole of stack-k8s, not five URLs. This used to fetch exactly five
# `.Dockerfile` files by raw URL. It worked until `wg.Dockerfile` in that
# repository grew a `COPY images/uapi-proxy`, which is a DIRECTORY in its build
# context, and nothing here fetched it. A clean install then died ten minutes
# in with "failed to compute cache key: /images/uapi-proxy: not found", and
# neither repository's CI could have seen it: the break is in the seam between
# them, and this side had not changed. One tarball cannot drift file by file.
# (gate: scripts/no-unverified-download-outside-build.sh)
if [ -n "$BUILD_FROM_SOURCE" ]; then
  say "fetching the image definitions"
  mkdir -p "$SRC_DIR"
  rm -rf "$SRC_DIR/stack-k8s"
  mkdir -p "$SRC_DIR/stack-k8s"
  # To a file first: tar must not be fed a try that was cut short.
  fetch "$SRC_DIR/stack-k8s.tar.gz" "$REPO_TARBALL" -L \
    || die "could not fetch the image definitions from stack-k8s"
  tar -xzf "$SRC_DIR/stack-k8s.tar.gz" -C "$SRC_DIR/stack-k8s" --strip-components=1 \
    || die "could not unpack the image definitions from stack-k8s"
  rm -f "$SRC_DIR/stack-k8s.tar.gz"
  [ -f "$SRC_DIR/stack-k8s/images/wg.Dockerfile" ] \
    || die "the stack-k8s tarball has no images/wg.Dockerfile; the layout changed"
  cd "$SRC_DIR"
  note "BUILD_FROM_SOURCE is set: cloning every plane and compiling here"
  repos=(tokenfuse wardryx idryx qryx mockryx heraldyx scopyx verdryx engram)
  repos+=(trailryx)
  for r in "${repos[@]}"; do
    # A && B || C here is deliberate: the refresh is best-effort and C is `true`.
    # shellcheck disable=SC2015
    if [ -d "$r/.git" ]; then (cd "$r" && git pull -q --ff-only 2>/dev/null || true)
    else git clone --depth 1 -q "https://github.com/TAIPANBOX/$r.git" "$r" || die "could not clone $r"; fi
  done
  # The console is Apache-2.0 and public since 2026-07-27, so it clones like
  # everything else and needs no token. CONSOLE_TOKEN still works, for the one
  # case it is now good for: a private fork of your own.
  if [ -d "$SRC_DIR/genaryx-a360/.git" ]; then
    # shellcheck disable=SC2015
    (cd genaryx-a360 && git pull -q --ff-only 2>/dev/null || true)
  elif [ -d "$SRC_DIR/genaryx-a360" ]; then
    note "console source already present and not a checkout, leaving it alone"
  elif [ -n "$CONSOLE_TOKEN" ]; then
    # The token is handed to git by a credential helper that reads it from this command's
    # environment when git asks for it. It is in no URL and on no argument list, so git
    # writes it into neither the clone's .git/config nor its remote URL. The empty
    # credential.helper= first resets the helper list, so a system or global helper (store,
    # osxkeychain) is never handed the token to save after the clone.
    # (gate: scripts/no-secret-on-argv.sh)
    # shellcheck disable=SC2016  # the helper is a string git runs later: its $CONSOLE_TOKEN must not expand here
    CONSOLE_TOKEN="$CONSOLE_TOKEN" git -c credential.helper= -c credential.helper='!f() { echo username=x-access-token; printf "password=%s\n" "$CONSOLE_TOKEN"; }; f' \
      clone --depth 1 -q "https://github.com/TAIPANBOX/genaryx.git" genaryx-a360 \
      || die "could not clone the console with the token given; is it valid for your fork?"
  else
    git clone --depth 1 -q "https://github.com/TAIPANBOX/genaryx.git" genaryx-a360 \
      || die "could not clone the console"
  fi

  say "building images (first run is slow: Rust)"
  # The tags built here are the ones the *_IMAGE overrides in compose.yaml
  # accept, so this path needs no second copy of the compose file. An operator
  # taking this route sets them in .env; install.sh writes them below.
  for pair in wardryx:wardryx idryx:idryx heraldyx:heraldyx scopyx:scopyx; do
    name="${pair%%:*}"; repo="${pair##*:}"
    note "building $name"
    build_bases_verify stack-k8s/images/go-service.Dockerfile
    docker build -q -f stack-k8s/images/go-service.Dockerfile \
      --build-arg SERVICE="$name" --build-arg SRC="./$repo" -t "stack.invalid/$name:dev" . >/dev/null \
      || die "image build failed: $name"
    local_image_built "$name"
  done
  if [ -n "${WITH_BROWSER:-}" ]; then
    [ -f "$SRC_DIR/stack-k8s/images/scopyx-browser.Dockerfile" ] \
      || die "WITH_BROWSER is set but the stack-k8s tarball has no images/scopyx-browser.Dockerfile"
    note "building scopyx-browser (about 1GB, and slow: it installs chromium)"
    build_bases_verify stack-k8s/images/scopyx-browser.Dockerfile
    docker build -q -f stack-k8s/images/scopyx-browser.Dockerfile \
      --build-arg SRC=./scopyx -t stack.invalid/scopyx-browser:dev . >/dev/null \
      || die "image build failed: scopyx-browser"
    local_image_built scopyx-browser
  fi
  if [ -n "$BUILD_FROM_SOURCE" ]; then
    [ -f "$SRC_DIR/stack-k8s/images/trailryx.Dockerfile" ] \
      || die "BUILD_FROM_SOURCE is set but the stack-k8s tarball has no images/trailryx.Dockerfile"
    note "building trailryx (the record plane, and slow: Rust)"
    # The CONTEXT is ./trailryx, not `.` with a SRC build-arg. This file does
    # `COPY . .` into /src and takes no SRC, exactly like tokenfuse.Dockerfile,
    # and unlike go-service.Dockerfile, which is where the SRC form came from.
    # Built with the wrong context it dies at `cargo build` with "could not
    # find Cargo.toml in /src", ten minutes in.
    build_bases_verify stack-k8s/images/trailryx.Dockerfile
    docker build -q -f stack-k8s/images/trailryx.Dockerfile \
      -t stack.invalid/trailryx:dev ./trailryx >/dev/null \
      || die "image build failed: trailryx"
    local_image_built trailryx
  fi
  note "building tokenfuse (gateway + cloud)"
  build_bases_verify stack-k8s/images/tokenfuse.Dockerfile
  docker build -q -f stack-k8s/images/tokenfuse.Dockerfile -t stack.invalid/tokenfuse:dev ./tokenfuse >/dev/null \
    || die "image build failed: tokenfuse"
  local_image_built tokenfuse
  if [ -d genaryx-a360 ]; then
    note "building the console (four languages, it hosts the tools it runs)"
    # genaryx's own root Dockerfile, the one its release builds the published image from (v0.1.0 and
    # later); its four tools arrive as named build contexts, the checkouts cloned above. The stack-k8s
    # console.Dockerfile it replaced is no longer read.
    build_bases_verify genaryx-a360/Dockerfile
    docker build -q -f genaryx-a360/Dockerfile \
      --build-context qryx=./qryx --build-context mockryx=./mockryx \
      --build-context verdryx=./verdryx --build-context engram=./engram \
      -t stack.invalid/genaryx:dev genaryx-a360 >/dev/null \
      || die "image build failed: console"
    local_image_built genaryx
  fi
fi

# The operator's door is published too, since stack-k8s#49, so it is pulled with
# everything else in 3c and built here only when the operator asked to build.
if [ -n "$BUILD_FROM_SOURCE" ]; then
  note "building caddy (TLS for the console)"
  build_bases_verify stack-k8s/images/caddy.Dockerfile
  docker build -q -f stack-k8s/images/caddy.Dockerfile -t stack.invalid/caddy:dev stack-k8s >/dev/null \
    || die "image build failed: caddy"
  local_image_built caddy
  note "building wg (the operator's tunnel)"
  build_bases_verify stack-k8s/images/wg.Dockerfile
  docker build -q -f stack-k8s/images/wg.Dockerfile -t stack.invalid/wg:dev stack-k8s >/dev/null \
    || die "image build failed: wg"
  local_image_built wg
fi
cd "$STACK_DIR"

# ---- 3. secrets --------------------------------------------------------------
# Generated here, once, and never printed except the console sign-in at the
# end. 0600 and outside any git tree.
# Needed BEFORE .env is written, because the client WireGuard configs this box
# issues must name the address a phone dials from outside, and nothing on the
# interface can report it. `ipify` first (correct behind NAT, where the local
# address is not the reachable one), the primary local address otherwise. What
# comes back is taken only when it is one address (env-judge block above).
public_ip_find
host_or_address "$GATEWAY_BIND" || die "GATEWAY_BIND must be an address of this box (127.0.0.1, 0.0.0.0, or one of its own). Nothing was installed."

say "credentials"
wg_endpoint_had=0
if grep -q '^WG_ENDPOINT_HOST=' .env 2>/dev/null; then wg_endpoint_had=1; fi
if [ -s .env ]; then
  note ".env already exists, left as is"
else
  POLICY_DB_PASSWORD="$(gen 32)"
  # Three secrets, six variables. Both planes take a bearer-key SPEC of the
  # form `key:org[:role]` on the server side and the BARE key on the client
  # side, and the difference matters more than it looks: a value with no `:org`
  # half parses to zero valid keys, so the plane authenticates nobody and
  # answers 401 to everything, while starting cleanly and saying so in a single
  # line of log. That is what a random string in `TOKENFUSE_CLOUD_KEYS`
  # produces, and it looks exactly like a working deployment from the outside.
  CLOUD_SECRET="$(gen 40)"
  WARDRYX_ADMIN_SECRET="$(gen 40)"
  WARDRYX_GATEWAY_SECRET="$(gen 40)"
  # Private before the first secret is in it: the file would otherwise be as open as the shell's umask until
  # the chmod below (CLAUDE.md invariant 3).
  { ( umask 077; : >>.env ) && chmod 0600 .env; } || die "could not create a private .env"
  cat > .env <<EOF
# Generated by install.sh. Nothing here is a default: every value is unique to
# this box. Keep the file at 0600 and out of any repository.
POLICY_DB_PASSWORD=$POLICY_DB_PASSWORD
POLICY_DB_DSN=postgres://wardryx:$POLICY_DB_PASSWORD@policy-db:5432/wardryx?sslmode=disable
APPROVAL_SECRET=$(gen 64)

# The money plane. CLOUD_KEYS is the spec the plane accepts; CLOUD_ADMIN is the
# bare key the gateway and the console present.
CLOUD_KEYS=$CLOUD_SECRET:default:admin
CLOUD_ADMIN=$CLOUD_SECRET

# The policy plane, with two client keys on purpose. The console administers
# policy and needs admin. The gateway only asks for decisions (/v1/decide and
# /v1/filter-tools), so it gets a PEP key, the enforcement point's role: an
# enforcement point that can rewrite the policy it enforces is not one. wardryx
# 2.0.0 refuses a viewer key on those two routes, so a viewer here would refuse
# every governed call.
WARDRYX_KEYS=$WARDRYX_ADMIN_SECRET:default:admin,$WARDRYX_GATEWAY_SECRET:default:pep
WARDRYX_ADMIN=$WARDRYX_ADMIN_SECRET
WARDRYX_GATEWAY=$WARDRYX_GATEWAY_SECRET

GATEWAY_BIND=$GATEWAY_BIND

# The operator's WireGuard road in. WG_ENDPOINT_HOST is what an issued device
# config dials; get it wrong and the config looks perfect and never connects.
# Detected once, here, and editable afterwards: a box behind NAT or with a
# hostname you would rather hand out is a normal case, not a broken one.
WG_ENDPOINT_HOST=$PUBLIC_IP
WG_IFACE=wg-op
WG_LISTEN_PORT=51820
WG_BIND=0.0.0.0
EOF
  chmod 600 .env
  note "generated .env (0600)"
fi

# wardryx-role: begin
# wardryx 2.0.0 refuses a viewer key on POST /v1/decide and POST /v1/filter-tools,
# the two calls the gateway, the MCP broker and scopyx make on every governed call
# with this one key. A .env minted before that release still says viewer, and a
# re-run leaves .env as is, so this one entry is rewritten here, before the stack
# comes up: its role and nothing else. The secret, the org, any agent list, every
# other entry and every other line stay as they were, and the file keeps its mode.
wardryx_gateway_role() {
  [ -s .env ] || return 0
  local gw keys new tmp
  gw="$(sed -n 's/^WARDRYX_GATEWAY=//p' .env | head -n 1 | tr -d "'\"\r")"
  keys="$(sed -n 's/^WARDRYX_KEYS=//p' .env | head -n 1 | tr -d "'\"\r")"
  [ -n "$gw" ] && [ -n "$keys" ] || return 0
  new="$(printf '%s' "$keys" | awk -v gw="$gw" -F, '
    {
      out = ""
      for (i = 1; i <= NF; i++) {
        e = $i
        if (index(e, gw ":") == 1) {
          rest = substr(e, length(gw) + 2)
          c = index(rest, ":")
          if (c > 0) {
            org = substr(rest, 1, c - 1)
            tail = substr(rest, c + 1)
            role = tail
            sub(/:.*/, "", role)
            if (role == "viewer") e = gw ":" org ":pep" substr(tail, 7)
          }
        }
        out = (i == 1 ? e : out "," e)
      }
      printf "%s", out
    }')"
  [ "$new" != "$keys" ] || return 0
  tmp="$(mktemp)" || die "could not make a temporary file to update .env"
  awk -v v="$new" '/^WARDRYX_KEYS=/ && !done { print "WARDRYX_KEYS=" v; done = 1; next } { print }' .env >"$tmp" \
    || die "could not read .env to update WARDRYX_KEYS"
  cat "$tmp" >.env || die "could not update .env"
  rm -f "$tmp"
  note "WARDRYX_KEYS: the gateway's entry moves from viewer to pep (its secret is unchanged)"
}
# wardryx-role: end
wardryx_gateway_role

# Leaving .env alone is right for values that already exist, and wrong for
# values a NEWER release introduced: an installed box would otherwise fail on
# a variable compose now requires, with an error naming this script as the
# thing that was supposed to set it. So the upgrade path is additive - never
# overwrite, only fill in what is absent - which keeps credentials and the
# operator's own edits untouched while letting the stack grow.
add_env_default() {
  local name="$1" value="$2"
  grep -q "^${name}=" .env 2>/dev/null && return 0
  # sq_ put a quote at each end; a third one, or a line break, would end the value early for a reader.
  case "$value" in "'"*"'"*"'"|*$'\n'*|*$'\r'*) die "the value for $name holds a quote or a line break, so it was not written to .env" ;; esac
  printf '%s=%s\n' "$name" "$value" >>.env
  note "added $name to .env (new in this release)"
}
add_env_default WG_ENDPOINT_HOST "$PUBLIC_IP"
wg_endpoint_settle "$wg_endpoint_had"
add_env_default WG_IFACE wg-op
add_env_default WG_LISTEN_PORT 51820
add_env_default WG_BIND 0.0.0.0
# The console's name inside the tunnel. WebAuthn scopes credentials to a domain
# and refuses a bare IP, so the passkey ceremony needs one even here. The
# default is a private-use name that resolves nowhere: it gets a working TLS
# console immediately (Caddy's internal CA, trusted per device), and swapping
# in a real name plus CLOUDFLARE_API_TOKEN upgrades it to a publicly-trusted
# certificate with no other change.
add_env_default CONSOLE_DOMAIN console.genaryx.internal

# The gateway's admin key. It is the bare key the console presents on the
# gateway's five observability and kill routes (/v1/runs, /v1/runs/{id}/kill,
# /v1/keys, /v1/policy-plane, /v1/agent-ids). tokenfuse v0.4.4 enforces it on
# all five: no key or the wrong one is refused. There is no bridge variable
# left to fall back to.
add_env_default GATEWAY_ADMIN "$(gen 40)"

# The gateway's declassify key. `POST /v1/fuse/declassify` lifts a run's taint
# label (tokenfuse docs/07 B.4, the release valve) and is NOT behind the admin
# key above: it has a credential of its own, `TOKENFUSE_DECLASSIFY_KEY`, which
# the gateway reads from `x-fuse-declassify-key`. When that variable is unset
# the endpoint is open to anything that reaches the port, and a clearance is
# recorded only as `authenticated: false`. Nothing in this stack calls the
# endpoint, so minting a key that only the operator holds closes it by
# default and breaks nothing. Generated like every other key here, once, into
# .env (0600), read back from there and never printed; clearing a run needs it.
add_env_default GATEWAY_DECLASSIFY_KEY "$(gen 40)"

# Notifications, from the answers given before the build.
#
# Single-quoted, and this is not fussiness. `.env` has TWO readers: compose
# interpolates it, and `env_load` below reads it for THIS shell, by the rules a
# shell reads it by. Every other value in this file is a generated alphanumeric or an IP, so
# neither reader has ever met a character it minds. A mail password is the
# first value here an operator types, and it can hold a space, a dollar, a
# quote or a backtick. Unquoted, `SMTP_PASS=a b` is a value and a command to a
# shell, so env_load refuses it, and a backtick is refused too. Single quotes are the one form both readers treat
# literally: compose does not interpolate inside them, and the shell does not
# either. A quote inside them has no form both read (compose stops at '\''), so
# add_env_default refuses one, and the answers are judged when they are given
# (env_quotable).
#
# An EMPTY ALERT_TO is written on purpose. It records that the question was
# asked and answered, so the next run does not ask again (invariant 2: a second
# run changes nothing).
sq_() { printf "'%s'" "${1:-}"; }
add_env_default ALERT_TO   "$(sq_ "$ALERT_TO")"
add_env_default SMTP_HOST  "$(sq_ "$SMTP_HOST")"
add_env_default SMTP_FROM  "$(sq_ "$SMTP_FROM")"
add_env_default SMTP_USER  "$(sq_ "$SMTP_USER")"
add_env_default SMTP_PASS  "$(sq_ "$SMTP_PASS")"
add_env_default SMTP_TLS   "$(sq_ "$SMTP_TLS")"
add_env_default ALERT_MIN_SEVERITY high
# Where an alert's one link points, when the console domain is not how you
# reach this box. Empty means "use CONSOLE_DOMAIN", which is the tunnel. Set it
# to http://localhost:17420 if you reach the console over `ssh -L` instead, and
# the links in your mail will open. Mail itself needs neither: the notifier
# dials outward, and the tunnel is how you get IN.
add_env_default ALERT_CONSOLE_URL "$(sq_ "")"
# The egress enforcement point, new in this release.
#
# The credential carries the agent identity, and that is not decoration: the
# only authenticated fact scopyx has is which credential was presented, so it is
# the only thing an agent identity may be derived from. A header naming the
# agent would be the caller telling us who it is, and a policy carrying
# `deny_if_unattested` would then be satisfied by a string the caller wrote for
# itself.
#
# `agent://local.invalid/...` on purpose. `.invalid` is reserved by RFC 2606 and
# resolves nowhere, so a trust domain nobody configured cannot collide with a
# real one an operator later uses, and cannot be mistaken for one in a trail.
# Change it to your own domain when you have one.
add_env_default SCOPYX_KEYS "$(gen 40)=agent://local.invalid/default-agent"
# Its own pep key for the policy plane (the gateway's key, the same secret), for the reason the gateway has one:
# an enforcement point that can rewrite the policy it enforces is not an
# enforcement point.
#
# Read back from .env when it is not in this shell's memory, which is the case
# on EVERY re-run: WARDRYX_GATEWAY_SECRET is generated inside the block that
# writes .env for the first time, and that block is skipped once .env exists.
# Without this line an upgraded box would get SCOPYX_WARDRYX_KEY= empty, scopyx
# would fail every decision as unauthenticated, and it would fail CLOSED, so the
# symptom would be "nothing can fetch" with a reason pointing at the policy
# plane. Invariant 2 of this repo, works twice untouched, is exactly this.
WARDRYX_GATEWAY_SECRET="${WARDRYX_GATEWAY_SECRET:-$(sed -n 's/^WARDRYX_GATEWAY=//p' .env 2>/dev/null | head -1 | tr -d "'\r")}"
[ -n "$WARDRYX_GATEWAY_SECRET" ] || die "could not find WARDRYX_GATEWAY in .env, so scopyx would be given an empty credential for the policy plane"
add_env_default SCOPYX_WARDRYX_KEY "$(sq_ "$WARDRYX_GATEWAY_SECRET")"
# Finite, and lower than scopyx's own default of 500. This is a real box
# governing whatever fleet the operator points at it: an agent loop that
# discovers it can fetch will do so as fast as it is allowed, and the first
# anybody hears of it is a bill or a rate-limit from the site being fetched.
add_env_default SCOPYX_MAX_FETCHES_PER_HOUR 200
# The typed-answer plane's own door, handled exactly like scopyx's above:
# same generation, same file, empty refuses to start. `.invalid` for the same
# reason: a trust domain nobody configured cannot collide with a real one an
# operator later uses.
#
# @claude 2026-09-26: this identity is NOT derived from RECORD_TRUST_DOMAIN,
# matching SCOPYX_KEYS right above it rather than the record plane's own
# trust domain. It would not change what record-seal does with typryx's
# events either way. Trailryx 1.0 refused the four as unknown_schema; trailryx 1.4.0 reads
# that schema, and whether the record plane seals them is not measured here (the record
# plane is opt-in). So a matching trust domain would only keep the identity honest, and
# staying consistent with every other generated identity here is worth more than that.
add_env_default TYPRYX_KEYS "$(gen 40)=agent://local.invalid/default-agent"

# tokenfuse's MCP broker, fronting typryx (profile typed, same as above).
# @decided 2026-09-26: tokenfuse's own code is not touched for this; typryx
# joins it entirely by configuration, so everything below is a key spec and
# two variables, never a code change in either repository.
#
# The broker's OWN client-side door: whoever calls it for the typed plane
# presents this key. Generated once, like every other key here.
add_env_default TOKENFUSE_MCP_KEYS "$(gen 40):stack-single"
# The vault entry the broker resolves {{secret:typryx_key}} against, reusing
# TYPRYX_KEYS's own bare key rather than minting a second credential that
# could drift from the one typryx itself checks.
#
# Read back from .env rather than kept in this shell's memory, for
# WARDRYX_GATEWAY_SECRET's own reason above: TYPRYX_KEYS is generated inside
# the block that writes .env for the first time, which a re-run skips.
TYPRYX_KEY_BARE="${TYPRYX_KEY_BARE:-$(sed -n 's/^TYPRYX_KEYS=\([^=]*\)=.*/\1/p' .env 2>/dev/null | head -1)}"
[ -n "$TYPRYX_KEY_BARE" ] || die "could not find TYPRYX_KEYS in .env, so the broker would be given an empty secret for the typed plane"
add_env_default TOKENFUSE_MCP_SECRETS "typryx_key=$TYPRYX_KEY_BARE"
# Quoted: `|` is a pipe to a shell, so unquoted this line ran `ask_freeform` and
# `list_questions` as commands and stopped every install where .env was then
# sourced (v1.1.9 to v1.1.12, measured 2026-09-27 on Debian 13).
add_env_default TOKENFUSE_MCP_SECRET_SCOPES "$(sq_ 'typryx_key=tools:ask|ask_freeform|list_questions')"
# Where typed answers come from (section 0b): jev, own-model or off, written
# into .env only when this run chose or changed it, and the key file, if any,
# copied into ./typed. Refusals were made before anything was touched.
typed_apply
slo_apply
routines_apply
tool_hold_apply
# The ceiling on a run budget (section 0c): written only when this run set it.
ceiling_apply
key_limits_apply
costcrew_ceiling_apply
# The agent firewall's mode (section 0d): written only when this run set it.
firewall_apply
# The PII switch (section 0e): written only when this run set it.
pii_apply
# Files no scanner reads (section 0e), by the same rule, and what holds for them is said on every run.
dlp_unread_apply
# The OpenAI door (section 0g): written only when this run said something about it.
door_apply
# The Bedrock mode of that door (invariant 90): after door_apply, before upstream_apply picks the key.
bedrock_apply
# The gateway's client keys when this box was given none (section 0f, invariant 35):
# Felyx's and the agents' secrets minted into .env if absent, and the spec and map
# built from them for section 3e to check and install.
# This site's vouchryx issuer first (invariant 88): agent_tokens_apply writes the doors from it.
vx_issuer_apply
agent_tokens_apply
vx_peer_apply
scopyx_broker_keys_apply
# The fire drills' key at the MCP broker (invariant 74): before section 3e names it on the broker's static list.
drills_broker_key_apply
# Every static key the broker admits is a gateway key too (invariant 75): a box with its own keys file is checked here,
# a minted box has them written by mint_prepare, which is next.
broker_callers_apply
mint_prepare
# The provider keys the gateway and the OpenAI door hold (section 0h, invariant 39): the
# directories compose mounts, the files written from what the operator gave, and the
# .env lines naming them.
upstream_apply

# The delegation plane's own door (profile delegation), handled like every
# other opt-in plane's key above: generated whether or not WITH_DELEGATION is
# set this run, because vouchryx itself sits behind a profile no install
# enables on its own, so an unused credential here is as harmless as
# TYPRYX_KEYS is on a box that never sets WITH_TYPED.
#
# `POST /v1/revoke`'s own bearer key. Vouchryx's own convention, not this
# repo's spec-then-bare-key shape the other planes use: a plain bearer
# credential, no `:org` half to omit by mistake.
add_env_default VOUCHRYX_REVOKE_KEYS "$(gen 40)"
# The console's own revoke key, a second bare key vouchryx accepts beside the operator's (compose appends it to
# VOUCHRYX_REVOKE_KEYS), so taking the console's away never touches the operator's (CLAUDE.md invariant 82).
add_env_default CONSOLE_REVOKE_KEY "$(gen 40)"
# VOUCHRYX_TRUSTED_ISSUERS is deliberately NOT given an empty default here,
# unlike every key above: it is written to .env only once a real value
# exists, either the operator's own or WITH_DELEGATION_DEMO_ISSUER's minted
# one, in the WITH_DELEGATION block below (after .env is read back). A box
# that never asks for delegation simply never gets this line at all, and
# compose's own `${VOUCHRYX_TRUSTED_ISSUERS:-}` treats its absence exactly
# like an empty value.

# What BUILD_FROM_SOURCE built, or a line an earlier version left, settled in .env before any image is used
# (the local-images block in section 2).
local_images_settle

# Out of this shell's memory now that it is on disk at 0600.
SMTP_PASS=""

# Read back what is actually on this box rather than what this run's defaults
# would have written. On a re-run the block above left .env exactly as it was,
# so an existing deployment keeps its own binding and its own credentials, and
# every section below then reports and verifies the real values instead of
# announcing a boundary this run merely intended.
# A .env written by v1.1.9 to v1.1.12 carries one unquoted value with `|` in
# it, and add_env_default never rewrites a line that exists, so without this a
# box that installed one of those releases could not re-run any later one.
# env_load reads that value as the text it is, and the file stays as it was.
env_load .env || die "$STACK_DIR/.env was not read: $ENV_FAULTS. Correct it there and run this again. The stack that is up was not touched."
# The bind is now the one this box has, which may not be the one this run was
# given (see gateway_probe_resolve at the top).
gateway_probe_resolve
env_addresses "The stack that is up was not touched."

# ---- 3f. key custody and the witness (CLAUDE.md invariants 41 to 43) -------
# keyryx_root_key, record_seal_key_prepare and keyryx_prepare are above, before the `secrets` command, which makes
# new ones with the same functions.

# console-image: begin
# The image compose resolves for the console service itself (CLAUDE.md invariant 87). `config --images console`
# also lists the images of every service the console depends on, init-volumes' busybox first, so its first line is
# not the console's; the first 1.15.0 draft took it and every install stopped at the approver key set. `config
# console` prints those services as YAML, and the console's own `image:` is read from its block. awk reads to the
# end with no early exit, so compose never meets a closed pipe (invariant 65). Empty when compose cannot answer.
console_image() {
  GATEWAY_CLIENT_KEYS="${GATEWAY_CLIENT_KEYS:-not-written-before-section-3e:none}" "${COMPOSE[@]}" config console 2>/dev/null \
    | awk '/^[^ ]/ { top = $0 } /^  [^ ]/ { svc = (top == "services:" && $0 == "  console:") } svc && !done && /^    image: / { sub(/^    image: /, ""); print; done = 1 }'
}
# console-image: end

# approver-key: begin
# CLAUDE.md invariant 61. The console signs each approval's statement with an approver
# key after a passkey assertion, and wardryx 2.4.0 and later verify the statement against the
# console's public key set. install.sh mints the key once, PKCS#8 P-256, owned by the
# console's uid (10001), mode 0600, kept across re-runs and never printed. The public key
# set comes from the console image (`genaryx-web approver-jwks`), and WARDRYX_APPROVER_JWKS
# is set with it. WARDRYX_ALLOW_KEY_APPROVALS is never set here.
approver_key_prepare() {
  local key="$STACK_DIR/approver/approver.pem" tmp
  mkdir -p "$STACK_DIR/approver" "$STACK_DIR/approver-public" || die "could not create the approver directories"
  # The console (10001:10001) passes through this directory to its key, and nobody else may enter or list
  # it: root's, the console's group, 0710. Set here, not left to the umask of the shell that runs install.sh:
  # under 077 mkdir left 0700 and the console refused every grant at start ("the approver key file cannot be
  # used ... Permission denied", 2026-11-12); under 022 it left 0755, listable by every account on the host.
  { chown 0:10001 "$STACK_DIR/approver" && chmod 0710 "$STACK_DIR/approver"; } \
    || die "could not give $STACK_DIR/approver to root with the console's group (0:10001), mode 0710"
  chmod 0755 "$STACK_DIR/approver-public" || die "could not set the mode of $STACK_DIR/approver-public"
  if [ -s "$key" ]; then
    note "approver key kept at $key (never printed)"
  else
    tmp="$key.tmp.$$"
    ( umask 077; openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$tmp" ) >/dev/null 2>&1 \
      || { rm -f "$tmp"; die "could not mint the approver key with openssl (PKCS#8, P-256)"; }
    mv -f "$tmp" "$key" || die "could not put the approver key in place at $key"
    note "approver key minted at $key (PKCS#8 P-256, never printed)"
  fi
  { chown 10001:10001 "$key" && chmod 0600 "$key"; } || die "could not give the approver key to the console's uid (10001), mode 0600"
}

approver_jwks_apply() { # before `up`: writes the console's public key set and turns the check on
  local img json out="$STACK_DIR/approver-public/approver-jwks.json"
  img="$(console_image)" || img=""
  # No image is compose failing, never an operator's choice: off would decide every hold on a bearer key.
  [ -n "$img" ] || die "compose resolved no image for the console, so its approver key set could not be asked for. Nothing was started. Check: docker compose config console"
  if [ -n "$img" ] \
     && json="$(docker run --rm --network none --user 10001:10001 -v "$STACK_DIR/approver/approver.pem:/run/approver.pem:ro" --entrypoint /usr/local/bin/genaryx-web "$img" approver-jwks --key-file /run/approver.pem 2>/dev/null)" \
     && grep -q '"keys"' <<<"$json"; then
    { printf '%s\n' "$json" >"$out.tmp.$$" && chmod 0644 "$out.tmp.$$" && mv -f "$out.tmp.$$" "$out"; } \
      || die "could not write the console's public key set to $out"
    typed_set_env WARDRYX_APPROVER_JWKS /etc/wardryx/approver/approver-jwks.json
    note "approver statements: on. wardryx checks each approval's statement against the console's public key set. A console without a passkey enrolled cannot sign one, so its approvals are refused (CLAUDE.md invariant 61)."
    return 0
  fi
  # Off means a hold is decided on a bearer key with no person named, so it happens only on a box that chose
  # an older console itself. The pinned image always prints, so a failure there is a fault, and stops here.
  [ -n "$(typed_env_get CONSOLE_IMAGE)" ] || [ -n "${CONSOLE_IMAGE:-}" ] \
    || die "the pinned console image did not print its approver key set, so wardryx could not check who approved a hold. Nothing was started. Check: docker run --rm --entrypoint /usr/local/bin/genaryx-web <console image> approver-jwks --help"
  typed_forget_env WARDRYX_APPROVER_JWKS
  note "approver statements: off. CONSOLE_IMAGE names a console that cannot print its key set, so wardryx names no person on a decision (CLAUDE.md invariant 61)."
}
# approver-key: end

# console-revoke-key: begin
# CLAUDE.md invariant 82. The console's revoke button posts to vouchryx's /v1/revoke with a bearer key of its
# own, CONSOLE_REVOKE_KEY in .env, which compose adds to vouchryx's VOUCHRYX_REVOKE_KEYS. The console reads the
# key from a FILE (GENARYX_VOUCHRYX_REVOKE_KEY_FILE), so this writes .env's value to
# $STACK_DIR/console-revoke/revoke.key: printf with no newline, under umask 077, owned by the console's uid
# 10001, mode 0400, in a directory of root's with the console's group, 0710, the approver directory's shape. A
# key already in place and equal to .env is left alone; a changed .env value replaces it. Never printed.
console_revoke_key_prepare() {
  local rdir="$STACK_DIR/console-revoke" key want tmp
  key="$rdir/revoke.key"
  # Read here rather than through typed_env_get, so the block stands on its own (a gate lifts this section).
  want="$(sed -n "/^CONSOLE_REVOKE_KEY=/{s///p;q;}" "$STACK_DIR/.env")"
  want="${want%$'\r'}"
  want="${want#\'}"
  want="${want%\'}"
  [ -n "$want" ] || die "no CONSOLE_REVOKE_KEY in .env, so the console's revoke button would have no key. Run ./install.sh again; it mints one."
  mkdir -p "$rdir" || die "could not create $rdir"
  { chown 0:10001 "$rdir" && chmod 0710 "$rdir"; } || die "could not give $rdir to root with the console's group (0:10001), mode 0710"
  if [ -f "$key" ] && [ ! -L "$key" ] && [ "$(cat "$key")" = "$want" ]; then
    note "console revoke key kept at $key (never printed)"
  else
    if [ -e "$key" ] || [ -L "$key" ]; then CONSOLE_REVOKE_CHANGED=1; fi
    tmp="$key.tmp.$$"
    ( umask 077; printf '%s' "$want" >"$tmp" ) || die "could not write the console's revoke key"
    mv -f "$tmp" "$key" || die "could not put the console's revoke key in place at $key"
    note "console revoke key written to $key (never printed)"
  fi
  { chown -h 10001:10001 "$key" && chmod 0400 "$key"; } || die "could not give the console's revoke key to its uid (10001), mode 0400"
}
# console-revoke-key: end

# preview-key: begin
# CLAUDE.md invariant 78. A person approving a held tool call is shown its arguments: wardryx 2.7.0 and later
# seal a preview of them to the console's preview key (WARDRYX_PREVIEW_RECIPIENT, the public half), and only
# the console opens it, with the private half (GENARYX_PREVIEW_KEY_FILE). install.sh makes the pair once with
# the pinned console image (`genaryx-web preview-key`, X-Wing: ML-KEM-768 with X25519), because openssl does
# not make that key. The private key is owned by the console's uid (10001), mode 0400, in a directory only the
# console's group may pass through, kept across re-runs and never printed. The recipient is public and is
# kept beside it in preview-public/, so a re-run sets the same one. A pair is never rewritten: a preview
# sealed to the old key could not be opened.
preview_key_off() { # CONSOLE_IMAGE names a console that cannot make a preview key or open a preview
  if tool_hold_strands; then
    die "CONSOLE_IMAGE names a console that cannot show a held call's arguments, and policy.yaml lets nobody grant a held call unless they were opened (require_preview), so a held call with arguments could only be refused. Nothing was started. Remove CONSOLE_IMAGE to use the pinned console, or take out '  require_preview: true' under '- name: tool-hold' in $STACK_DIR/policy.yaml, and run install.sh again."
  fi
  typed_forget_env WARDRYX_PREVIEW_RECIPIENT
  note "argument preview: off. CONSOLE_IMAGE names a console that cannot make a preview key, so a held call is decided without its arguments shown, and recorded as unseen (CLAUDE.md invariant 78)."
}
preview_key_apply() { # before `up`
  local dir="$STACK_DIR/preview" key="$STACK_DIR/preview/preview.key" pub="$STACK_DIR/preview-public/recipient"
  local img tmp recipient=""
  mkdir -p "$dir" "$STACK_DIR/preview-public" || die "could not create the preview key directories"
  { chown 0:10001 "$dir" && chmod 0710 "$dir"; } \
    || die "could not give $dir to root with the console's group (0:10001), mode 0710"
  chmod 0755 "$STACK_DIR/preview-public" || die "could not set the mode of $STACK_DIR/preview-public"
  # A link in place of either file is refused, never followed: root chowns and reads them.
  if [ -L "$key" ] || [ -L "$pub" ]; then
    die "$key or $pub is a symbolic link. Nothing was started. Remove it and run install.sh again."
  fi
  if [ -s "$key" ] && [ -s "$pub" ]; then
    recipient="$(head -1 "$pub")"
    [[ "$recipient" =~ ^hpke:(647a|0020):[A-Za-z0-9_-]+$ ]] \
      || die "$pub does not hold a preview recipient (hpke:<KEM>:<base64url>). Nothing was started. Remove both $pub and $key to make a new pair."
    # A console the operator named since the pair was made may be too old to open what is sealed to it.
    if [ -n "$(typed_env_get CONSOLE_IMAGE)" ] || [ -n "${CONSOLE_IMAGE:-}" ]; then
      img="$(console_image)" || img=""
      if [ -z "$img" ] || ! docker run --rm --network none --entrypoint /usr/local/bin/genaryx-web "$img" preview-key --help >/dev/null 2>&1; then
        preview_key_off
        return 0
      fi
    fi
    note "preview key kept at $key (never printed)"
  elif [ -e "$key" ] || [ -e "$pub" ]; then
    die "the preview key and its recipient are not both in $STACK_DIR (one of $key, $pub is missing). A recipient the console's key does not match seals previews nobody can open, so nothing was started. Remove the one that is there and run install.sh again."
  else
    img="$(console_image)" || img=""
    [ -n "$img" ] || die "compose resolved no image for the console, so no preview key could be made. Nothing was started. Check: docker compose config console"
    tmp="$(mktemp -d "$STACK_DIR/.preview-mint.XXXXXX")" || die "could not create a private directory for the preview key"
    { chown 10001:10001 "$tmp" && chmod 0700 "$tmp"; } || { rm -rf "$tmp"; die "could not give $tmp to the console's uid (10001), mode 0700"; }
    if [ -n "$img" ]; then
      recipient="$(docker run --rm --network none --user 10001:10001 -v "$tmp:/out" --entrypoint /usr/local/bin/genaryx-web "$img" preview-key --out /out/preview.key 2>/dev/null | head -1)" || recipient=""
    fi
    # The whole value, one line of base64url: it lands in .env and in wardryx's environment.
    [[ "$recipient" =~ ^hpke:647a:[A-Za-z0-9_-]+$ ]] || recipient=""
    case "$recipient" in
      hpke:647a:*)
        # The container wrote into $tmp as uid 10001, so what it left is taken only if it is one plain file
        # with one link, and root copies its bytes into a file of its own: a link or a hard link planted there
        # would otherwise make the chown below change a file elsewhere on the host.
        if [ ! -f "$tmp/preview.key" ] || [ -L "$tmp/preview.key" ] \
           || [ "$(stat -c '%h' "$tmp/preview.key" 2>/dev/null || stat -f '%l' "$tmp/preview.key" 2>/dev/null)" != 1 ]; then
          rm -rf "$tmp"
          die "the console printed a preview recipient but left no plain key file. Nothing was started."
        fi
        ( umask 077; head -c 8192 "$tmp/preview.key" >"$key.tmp.$$" ) || { rm -rf "$tmp" "$key.tmp.$$"; die "could not copy the preview key into place"; }
        rm -rf "$tmp"
        if [ "$(wc -l <"$key.tmp.$$" | tr -d ' ')" != 1 ] || ! grep -qE '^hpke-private:647a:[A-Za-z0-9_-]+$' "$key.tmp.$$"; then
          rm -f "$key.tmp.$$"
          die "what the console wrote is not an X-Wing preview key. Nothing was started."
        fi
        mv -f "$key.tmp.$$" "$key" || { rm -f "$key.tmp.$$"; die "could not put the preview key in place at $key"; }
        { printf '%s\n' "$recipient" >"$pub.tmp.$$" && chmod 0644 "$pub.tmp.$$" && mv -f "$pub.tmp.$$" "$pub"; } \
          || die "could not write the preview recipient to $pub"
        note "preview key minted at $key (X-Wing, never printed)"
        ;;
      *)
        rm -rf "$tmp"
        # Off means a person decides a held call without its arguments in front of them, recorded as unseen.
        # It happens only on a box that chose an older console itself; the pinned image always makes the key.
        [ -n "$(typed_env_get CONSOLE_IMAGE)" ] || [ -n "${CONSOLE_IMAGE:-}" ] \
          || die "the pinned console image did not make a preview key, so no held call's arguments could be shown. Nothing was started. Check: docker run --rm --entrypoint /usr/local/bin/genaryx-web <console image> preview-key --help"
        preview_key_off
        return 0
        ;;
    esac
  fi
  { chown -h 10001:10001 "$key" && chmod 0400 "$key"; } || die "could not give the preview key to the console's uid (10001), mode 0400"
  typed_set_env WARDRYX_PREVIEW_RECIPIENT "$recipient"
  note "argument preview: on. wardryx seals each held call's arguments to the console's preview key, and the console shows them to the person deciding (CLAUDE.md invariant 78)."
}
# preview-key: end

keyryx_prepare
approver_key_prepare
console_revoke_key_prepare

# ---- 3b. delegation: vouchryx, opt-in -----------------------------------------
# @decided 2026-09-27: the launchers offer vouchryx as an opt-in delegation
# plane, off by default, so a gateway can verify a proved delegation chain
# instead of trusting a claimed one. Off, exactly as before this release, the
# gateway's own chainproof stays unset and `x-fuse-on-behalf-of` is whatever
# the caller typed; see README's "Delegation" section for the rest.
#
# WHY THIS REFUSES BEFORE ANYTHING ELSE STARTS (invariant 6, fail before doing
# half the job, and CLAUDE.md invariant 15). vouchryx itself refuses to start
# with zero trusted issuers (an empty VOUCHRYX_TRUSTED_ISSUERS parses to zero
# entries), so a stack that pulled every image and wrote every other
# credential and only THEN discovered vouchryx would not come up would leave
# every other plane running while the one thing the operator actually asked
# for, a verified chain, silently never happened. So this is checked here,
# before section 3c pulls a single image.
# demo-issuer: begin
# The demo IdP's line in .env. vouchryx 0.5.0 refuses a subject token with no cnf.jkt unless its issuer line
# ends in |unbound, and the demo IdP sends unbound tokens (vouchryx-demo keygen says so). add_env_default writes
# the line once, so a box installed before that release keeps the old one, and nothing rewrites a line that
# exists. Only that exact line is migrated: an operator's own line can never equal it.
DEMO_ISSUER_OLD="https://idp.stack-single.local|stack-single|/etc/vouchryx/idp.jwks.json"
DEMO_ISSUER_NEW="$DEMO_ISSUER_OLD|unbound"
demo_issuer_migrate() { # ENV_FILE: rewrite the old demo line in ENV_FILE to the new one, and nothing else
  local env_file="$1" tmp
  [ -f "$env_file" ] || return 0
  grep -qxF "VOUCHRYX_TRUSTED_ISSUERS='$DEMO_ISSUER_OLD'" "$env_file" || return 0
  tmp="$(mktemp)" || die "could not make a temporary file to update $env_file"
  awk -v old="VOUCHRYX_TRUSTED_ISSUERS='$DEMO_ISSUER_OLD'" -v new="VOUCHRYX_TRUSTED_ISSUERS='$DEMO_ISSUER_NEW'" \
    '$0 == old { print new; next } { print }' "$env_file" >"$tmp" || { rm -f "$tmp"; die "could not rewrite $env_file"; }
  cat "$tmp" >"$env_file" || { rm -f "$tmp"; die "could not update $env_file"; }
  rm -f "$tmp"
  note "vouchryx: the demo issuer's line in .env now ends in |unbound (vouchryx 0.5.0 and later need it)"
}
# demo-issuer: end

if [ "${DELEGATION_ON:-0}" = 1 ]; then
  say "delegation"
  # The value on this box now, whichever run put it there: an operator's own
  # VOUCHRYX_TRUSTED_ISSUERS in the environment this run, or .env already
  # carrying one from an earlier run (just sourced above).
  VOUCHRYX_TRUSTED_ISSUERS="${VOUCHRYX_TRUSTED_ISSUERS:-}"
  if [ -n "${WITH_DELEGATION:-}" ] && [ -z "$VOUCHRYX_TRUSTED_ISSUERS" ] && [ -z "${WITH_DELEGATION_DEMO_ISSUER:-}" ]; then
    die "WITH_DELEGATION=1 needs a trusted upstream issuer to verify the subject and actor \
tokens it exchanges against, and none is configured. Set VOUCHRYX_TRUSTED_ISSUERS='iss|aud|jwks-path' \
(the jwks-path readable inside $STACK_DIR/delegation once this run finishes), naming the identity \
provider your agents actually get their tokens from. There is no safe value to invent here, so \
nothing started. To try this out instead of wiring a real issuer, set WITH_DELEGATION_DEMO_ISSUER=1 \
for a clearly-labelled, self-signed issuer this installer mints for you; it is never a production \
posture and README says so."
  fi

  # vouchryx's own directory: its signing key, and the demo issuer's JWKS
  # when one is minted. Owned by the uid vouchryx runs as (20002 since invariant 41, distroless
  # nonroot) and closed to everyone else, the gateway included: a bind mount
  # keeps the host's ownership and mode, so a root-owned 0700 directory is one
  # the container cannot even enter (measured 2026-09-27 on Debian 13; Docker
  # Desktop on macOS ignores bind-mount ownership and hides this).
  mkdir -p delegation
  chown 20002:20002 delegation
  chmod 700 delegation

  # The signing key vouchryx issues delegation tokens with. Minted by
  # vouchryx's own reference client rather than by openssl here, because a
  # keygen tool built for a raw PEM would be this launcher holding an opinion
  # about vouchryx's own key format; reused on every later run, exactly like
  # every credential .env holds. `--user 0:0`: the image's own default user is
  # a distroless nonroot uid, which cannot create a file in a directory this
  # script just made 0700 for root, so the container runs as root to write it
  # and this script then hands the file to the uid vouchryx itself runs as,
  # the same shape init-volumes already uses for every volume in this file a
  # non-root plane has to write.
  #
  # Deliberately no `-kid`: vouchryx signs with the key's own RFC 7638
  # thumbprint, never a label a keygen run was given, so naming one here would
  # only mislabel a file nothing reads by that name.
  #
  # This runs before section 3c pulls and checks the images, so the image is checked here first: docker
  # would otherwise pull it for this run with nobody asking who signed it (invariant 44).
  VX_KEYGEN_IMAGE="${VOUCHRYX_IMAGE:-ghcr.io/taipanbox/vouchryx:v1.0.2@sha256:0aaf17ff07b47313fad59057432778bf36420e1fed8f6cf7c451be66cf9b55cd}"
  # A build from source is no exception: it does not build vouchryx.
  vx_keygen_image_check() { # IMAGE
    case "$1" in
      ghcr.io/*) cosign_install; image_verify "$1" ;;
      *) image_outside "$1" ;;
    esac
  }
  if [ ! -f delegation/signing.pem ]; then
    note "vouchryx: minting a signing key"
    vx_keygen_image_check "$VX_KEYGEN_IMAGE"
    docker run --rm --user 0:0 -v "$STACK_DIR/delegation:/out" \
        --entrypoint vouchryx-demo "$VX_KEYGEN_IMAGE" \
        keygen -out /out/signing >/dev/null \
      || die "could not mint vouchryx's signing key"
    chown 20002:20002 delegation/signing.pem delegation/signing.jwks.json
    chmod 600 delegation/signing.pem
  else
    note "vouchryx: signing key already present, reused"
  fi

  # The clearly-labelled demo issuer: a self-signed stand-in for the upstream
  # IdP a real deployment would point at instead, minted the same way the
  # signing key above is. Never a production posture, and never chosen unless
  # the operator names it explicitly (CLAUDE.md invariant 15).
  if [ -z "$VOUCHRYX_TRUSTED_ISSUERS" ] && [ -n "${WITH_DELEGATION_DEMO_ISSUER:-}" ]; then
    if [ ! -f delegation/idp.pem ]; then
      note "vouchryx: minting a demo issuer (WITH_DELEGATION_DEMO_ISSUER=1, never for production)"
      vx_keygen_image_check "$VX_KEYGEN_IMAGE"
      docker run --rm --user 0:0 -v "$STACK_DIR/delegation:/out" \
          --entrypoint vouchryx-demo "$VX_KEYGEN_IMAGE" \
          keygen -out /out/idp -kid stack-single-demo-idp >/dev/null \
        || die "could not mint the demo issuer key"
      chown 20002:20002 delegation/idp.pem delegation/idp.jwks.json
      chmod 600 delegation/idp.pem
    else
      note "vouchryx: demo issuer already present, reused"
    fi
    VOUCHRYX_TRUSTED_ISSUERS="$DEMO_ISSUER_NEW"
  fi
  demo_issuer_migrate .env
  if [ "$VOUCHRYX_TRUSTED_ISSUERS" = "$DEMO_ISSUER_OLD" ]; then VOUCHRYX_TRUSTED_ISSUERS="$DEMO_ISSUER_NEW"; fi
  add_env_default VOUCHRYX_TRUSTED_ISSUERS "$(sq_ "$VOUCHRYX_TRUSTED_ISSUERS")"

  # Written on every run from this site's issuer (invariant 88), never kept: add_env_default kept the
  # literal an earlier run wrote, which a site that names its own issuer would then disagree with.
  identity_env_set TOKENFUSE_DELEGATION_ISSUER "$VX_ISSUER"
  # Empty accepts any audience, which tokenfuse's own docs call out as a real
  # choice, not a lesser one, for a single-tenant deployment - and a box this
  # launcher installs is exactly that: one operator's own fleet, not a
  # multi-tenant door serving several distinct audiences at once.
  add_env_default TOKENFUSE_DELEGATION_AUDIENCE ""
  add_env_default TOKENFUSE_DELEGATION_URL "http://$GATEWAY_PROBE:4100"
  add_env_default TOKENFUSE_DELEGATION_REVOCATIONS http://vouchryx:4310/v1/revocations
  add_env_default TOKENFUSE_DELEGATION_REVOCATIONS_INTERVAL_MS 3000
  # TOKENFUSE_DELEGATION_JWKS is deliberately NOT written here: its value has
  # to name a file this run actually produced, fetched from vouchryx's own
  # live /.well-known/jwks.json once it is running (section 5), never from
  # this keygen step's own output. Compose.yaml's comment on the gateway's own
  # environment block names the trap that guards against: vouchryx signs with
  # the key's thumbprint as `kid`, not whatever label a keygen run gave it.
fi
# Every door's issuer is this site's vouchryx issuer, read back from .env before anything starts
# (CLAUDE.md invariant 88).
vx_doors_issuer_check

# ---- 3c. the images, pulled ---------------------------------------------------
# Here rather than in section 2, and the reason is mechanical: the list comes
# from `docker compose config`, which interpolates .env, and .env does not
# exist until section 3 has written it. Asked any earlier, compose refuses the
# whole file over the `:?` variables it is right to demand.
#
# Nothing is pulled here when the operator asked to build instead: section 2 already
# produced the local images, and compose fetches the published ones it still needs
# when it starts them. Every one of those is checked here first, all the same.
every_image() { # each image compose can name, every profile on
  # '*' is every profile, one that only compose.override.yaml has included. The names stay beside it for a
  # compose that does not know it. The two lists are the same on Compose 2.26.1 and 5.8.1 (measured 2026-12-29).
  local p every=(--profile '*')
  for p in $PROFILES_INSTALLED $PROFILES_OPERATOR; do every+=(--profile "$p"); done
  GATEWAY_CLIENT_KEYS="${GATEWAY_CLIENT_KEYS:-not-written-before-section-3e:none}" "${COMPOSE[@]}" "${every[@]}" config --images 2>/dev/null | sort -u
}
drill_image() { # the fire drills' image, which no list below names (invariant 74)
  GATEWAY_CLIENT_KEYS="${GATEWAY_CLIENT_KEYS:-not-written-before-section-3e:none}" "${COMPOSE[@]}" config --images mockryx-drill 2>/dev/null | head -1
}
if [ -z "$BUILD_FROM_SOURCE" ]; then
  say "pulling published images"
  # Invariant 44: the cosign binary that checks our images is fetched and checked first.
  cosign_install
  # The list is READ from compose.yaml rather than repeated here. A tag bumped
  # in one place and forgotten in the other would pull one version and run
  # another, and the symptom is a container that works until it restarts.
  # `config` resolves the ${VAR:-default} forms and the profile switches, so
  # this is the same set docker will actually run.
  profiles=()
  [ -z "${WITH_BROWSER:-}" ] || profiles+=(--profile egress-browser)
  if [ "$RECORD_ON" = 1 ]; then profiles+=(--profile record); fi
  [ -z "${WITH_EGRESS:-}" ]  || profiles+=(--profile egress)
  [ "$TYPED_PLANE" = off ]   || profiles+=(--profile typed)
  # The risk-signal proxy's image is the typryx image already pulled for the
  # typed profile, so this adds nothing to pull; it is named so that
  # `config --images` resolves the same set docker will run.
  if [ "$TYPED_PLANE" != off ] && [ "$TYPED_RISK_ON" = 1 ]; then profiles+=(--profile typed-risk-signal); fi
  if [ "${DELEGATION_ON:-0}" = 1 ]; then profiles+=(--profile delegation); fi
  # The keyless carrier of a peer's signed revocation list runs vouchryx's own image: nothing more to pull.
  if [ "$PEER_SYNC_ON" = 1 ]; then profiles+=(--profile peer-sync); fi
  # The error-budget routine runs the console's image, so this adds nothing to pull.
  if [ "$SLO_SIGNAL_ON" = 1 ]; then profiles+=(--profile slo-signal); fi
  # So does the quality drift check, on a box that names a baseline.
  if [ "$VERDRYX_DRIFT_ON" = 1 ]; then profiles+=(--profile routines); fi
  # The OpenAI door runs the gateway's own image, so this adds nothing to pull;
  # named so that `config --images` resolves the same set docker will run.
  [ "$DOOR_ON" != 1 ] || profiles+=(--profile openai-door)
  pulled=0
  checked=""
  # The client keys are written in section 3e, after this pull, and compose refuses
  # to render a file whose gateway has none. So a first install gives this READ of
  # the configuration a stand-in that is never written anywhere or started with;
  # the image list does not depend on it. compose_image below does the same.
  while read -r img; do
    case "$img" in
      ghcr.io/*)
        # Every ghcr.io image here is one of ours, and each is checked before it is pulled.
        image_verify "$img"
        note "pulling $img"
        docker pull -q "$img" >/dev/null || die "could not pull $img"
        pulled=$((pulled + 1))
        checked="$checked$img
"
        ;;
      ?*)
        image_outside "$img"
        checked="$checked$img
"
        ;;
    esac
  done < <(GATEWAY_CLIENT_KEYS="${GATEWAY_CLIENT_KEYS:-not-written-before-section-3e:none}" "${COMPOSE[@]}" "${profiles[@]}" config --images 2>/dev/null | sort -u)
  # The fire drills' image (invariant 74). mockryx-drill is a template a person runs, behind a profile no install
  # passes, so the list above never names it, and `docker compose run --rm mockryx-drill` would pull an image nobody
  # checked. Named on its own, compose resolves its image without its profile (measured on Compose 2.26.1 and 5.6.1,
  # 2026-11-08), so it is checked and pulled here like every other image of ours, and nothing is started.
  drill_img="$(drill_image)"
  [ -n "$drill_img" ] || die "compose resolved no image for mockryx-drill. Is compose.yaml the one this installer shipped?"
  if [[ "$drill_img" == ghcr.io/* ]]; then
    image_verify "$drill_img"
    note "pulling $drill_img (the fire drills, run by a person)"
    docker pull -q "$drill_img" >/dev/null || die "could not pull $drill_img"
    pulled=$((pulled + 1))
    checked="$checked$drill_img
"
  else
    image_outside "$drill_img"
  fi
  # The images of the profiles this run does not start. A person starts some of them later with
  # `docker compose --profile P up -d`, and section 5 re-ups a running one, and compose would pull each with nobody
  # asking who signed it. So each is checked here, by the digest compose will pull, and none is pulled.
  optional="$(every_image)" || optional=""
  [ -n "$optional" ] || die "compose named no image with every profile on, so the optional ones were not checked. Is compose.yaml the one this installer shipped?"
  while read -r img; do
    if grep -qxF -- "$img" <<<"$checked"; then continue; fi
    case "$img" in
      ghcr.io/*) image_verify "$img" ;;
      ?*) image_outside "$img" ;;
    esac
  done <<<"$optional"
  # A pull loop that pulled nothing is the failure this catches, and it is not
  # hypothetical: `config --images` printing an empty list, or every line
  # missing the `ghcr.io/` prefix after a rename, both leave every plane absent
  # while every line above still reads as success.
  [ "$pulled" -gt 0 ] || die "no ghcr.io image was pulled; compose named none. Is compose.yaml the one this installer shipped?"
  note "pulled $pulled published image(s); nothing was compiled"
else
  # A build from source holds what it did not build to the same table, before any of it runs: compose pulls those
  # by the digest checked here. Everything it built has to be the image it recorded.
  cosign_install
  named="$(every_image)" || named=""
  [ -n "$named" ] || die "compose named no image with every profile on, so none was looked at. Is compose.yaml the one this installer shipped?"
  while read -r img; do
    case "$img" in
      ghcr.io/*) image_verify "$img" ;;
      ?*) image_outside "$img" ;;
    esac
  done < <(printf '%s\n%s\n' "$named" "$(drill_image)" | sort -u)
fi

# ---- 3c. policy.yaml, read by the wardryx this run starts ---------------------
# Before anything below puts a new key, map or peer file in place: a stop here is a fault in the operator's
# own file, and a file installed by a stopped run reads as nothing to restart for on the next one.
compose_image() { # SERVICE [compose options]: the image compose resolves for SERVICE
  local svc="$1"
  shift
  { GATEWAY_CLIENT_KEYS="${GATEWAY_CLIENT_KEYS:-not-written-before-section-3e:none}" "${COMPOSE[@]}" "$@" config 2>/dev/null || true; } \
    | awk -v want="  $svc:" '/^  [^ ]/{s=($0==want)} s&&/^    image: /&&!d{print $2; d=1}'
}
# typed-risk-policy: begin
# With the typed risk signal on, a tool call that arrives with no risk signal is
# held for a person (CLAUDE.md invariant 57). It is one rule in policy.yaml,
# between two marker lines that this block alone writes: with the flag on it is
# there, with the flag off it is removed, and every line outside the markers is
# the operator's, byte for byte. wardryx reads policy.yaml at start, so a run that
# changes it restarts wardryx after `up` (section 5).
#
# The rule is the one stack-up seeds (its PR 57): a call with no signal is held,
# and so is one the classifier marks destructive, external_send or financial at
# 0.8 or more. A call the classifier marks read_only or reversible_change is not
# held by this rule, and neither is one under the threshold. Any other class or
# threshold is the operator's own hold_if_signal rule (README). Its target is
# every agent id wardryx can be asked about: agent://* would pass an id with no
# scheme by, which an operator's own identity map can bind a key to.
typed_risk_policy_block() {
  printf '%s\n' \
    '# typed-risk-hold: begin (managed by install.sh; TYPED_RISK_SIGNAL, invariant 57)' \
    '- name: typed-risk-hold-when-absent' \
    '  target: "*"' \
    '  hold_if_signal:' \
    '    name: action.risk_class' \
    '    values: [destructive, external_send, financial]' \
    '    min_probability: 0.8' \
    '    when_absent: hold' \
    '# typed-risk-hold: end'
}
typed_risk_policy_apply() { # reads TYPED_RISK_ON; sets TYPED_RISK_POLICY_CHANGED
  local tmp="policy.yaml.typed-risk.$$"
  TYPED_RISK_POLICY_CHANGED=0
  [ -f policy.yaml ] || die "policy.yaml is missing, so the typed risk hold has nowhere to go. Nothing was changed."
  # A block that already says the right thing stays where it is. Taken out and put back, it would land
  # below the error-budget block, and each run would rewrite the file and restart wardryx for nothing.
  if [ "$TYPED_RISK_ON" = 1 ] && [ "$(sed -n '/^# typed-risk-hold: begin/,/^# typed-risk-hold: end/p' policy.yaml)" = "$(typed_risk_policy_block)" ]; then return 0; fi
  awk '/^# typed-risk-hold: begin/ { skip = 1; next } /^# typed-risk-hold: end/ { skip = 0; next } !skip' policy.yaml >"$tmp" \
    || die "could not read policy.yaml to manage the typed risk hold"
  if [ "$TYPED_RISK_ON" = 1 ]; then
    if [ -s "$tmp" ] && [ "$(tail -c 1 "$tmp" | od -An -c | tr -d ' ')" != '\n' ]; then printf '\n' >>"$tmp"; fi
    typed_risk_policy_block >>"$tmp"
  fi
  if cmp -s policy.yaml "$tmp"; then
    rm -f "$tmp"
  else
    { chmod 0644 "$tmp" && mv -f "$tmp" policy.yaml; } || die "could not write policy.yaml with the typed risk hold"
    TYPED_RISK_POLICY_CHANGED=1
    if [ "$TYPED_RISK_ON" = 1 ]; then
      note "typed risk signal: policy.yaml now holds a tool call with no signal for a person (typed-risk-hold-when-absent)"
    else
      note "typed risk signal: policy.yaml no longer carries the absence hold"
    fi
  fi
}
# typed-risk-policy: end

# The preview key comes first: whether a held call can be shown decides what a new policy.yaml asks for
# (CLAUDE.md invariant 102). The images are checked by now, so the console may be run to make the key.
preview_key_apply
if [ ! -f policy.yaml ]; then
  tool_hold_preview_new
  cat > policy.yaml <<'EOF'
# Seeded scoped to fire-drill identities only, so a fresh box denies something
# real without touching a live fleet. Replace with your own.
#
# agent://mockryx.local/*, not agent://drill.local/*: this file and
# stack-k8s's equivalent had drifted onto "drill.local" while stack-up and
# taipan both seed "mockryx.local" for the identical rehearsal identity.
# Aligned here on mockryx.local because it names the actual tool that
# generates this traffic (mockryx), matching the convention every other
# agent://<component>.local/* identity in this stack already follows.
- name: starter-require-human-approval
  target: agent://mockryx.local/*
  require_human_above_usd: 1
# The allow-list rehearsal identity: under Wardryx v1.3.0's allow_tool, the one
# tool this identity may call is lookup_order_status; every other tool is denied.
- name: mockryx-allow-list
  target: "agent://mockryx.local/allow-list-rehearsal"
  allow_tool:
    - lookup_order_status
- name: starter-deny-shell-exec
  target: agent://mockryx.local/*
  deny_tool:
    - shell_exec
EOF
  note "wrote policy.yaml"
fi
policy_file_keep
typed_risk_policy_apply
# Between the two: the budget block is taken out and put back last, so it stays last and the
# tool hold, which leaves itself alone when it says the right thing, does not move.
tool_hold_policy_apply
tool_hold_preview_say
slo_policy_apply
tool_hold_schemeless_say
policy_file_check

# ---- 3d. closing a retained reservation, opt-in ------------------------------
# A retained reservation is a call the provider may have billed that the
# gateway could not settle (tokenfuse invariant 50). A person closes one with
# evidence: the console mints a short-lived token after a passkey assertion,
# and the gateway verifies it. Both are keyed by ONE shared secret.
# WITH_CLOSURE=1 mints that secret once into .env as CLOSURE_SECRET, and writes
# the same bytes to ./closure/secret, readable by uid 10001 alone, for
# the console, with no trailing newline: the console trims whitespace from the
# file and the gateway reads its variable as given, so a newline on one side
# would make every token fail. Off by default: with no CLOSURE_SECRET in .env,
# compose hands both sides an empty value, which each reads as off. A re-run
# keeps the secret; turning closing off is removing CLOSURE_SECRET and
# CLOSURE_SECRET_FILE from .env. Invariant 26.
mkdir -p closure || die "could not create ./closure"
chmod 0755 closure || die "could not set the mode of ./closure"
if [ "${WITH_CLOSURE:-}" = "1" ]; then
  add_env_default CLOSURE_SECRET "$(gen 48)"
  add_env_default CLOSURE_SECRET_FILE /run/closure/secret
  closure_secret="$(sed -n 's/^CLOSURE_SECRET=//p' .env | tail -n 1 | tr -d '\r')"
  [ "${#closure_secret}" -ge 32 ] \
    || die "CLOSURE_SECRET in .env is shorter than 32 characters; remove that line and re-run with WITH_CLOSURE=1"
  ( umask 077; printf '%s' "$closure_secret" >closure/secret.tmp ) \
    || die "could not write the closure secret for the console"
  chown 10001:10001 closure/secret.tmp || die "could not hand the closure secret to the uid the console runs as"
  chmod 0400 closure/secret.tmp || die "could not set the mode of the closure secret"
  mv -f closure/secret.tmp closure/secret || die "could not move the closure secret into place"
  note "closing retained reservations is on: one secret, in .env and in ./closure/secret"
fi

# ---- 3e. client keys and the identity map, read by the gateway itself ---------
# Section 0f checked what a shell can check without a JSON parser. Here, with the
# gateway image on the box and nothing restarted yet, that image reads the pair
# this run will leave (section 0f says how and what is refused), and only then are
# the keys written to .env and the map moved into ./identity. The image is the one
# compose resolves for tokenfuse-gateway, so a BUILD_FROM_SOURCE box checks with
# the gateway it built. awk reads to the end rather than exiting early: an early
# exit is a SIGPIPE for compose under pipefail.
#
# With the OpenAI door on (section 0g), its own pair is read the same way by the
# image compose resolves for tokenfuse-gateway-openai, and the two maps are compared
# in the console's image, which has python3; only when every check has passed is
# anything written, for either door.
IDENTITY_IMAGE="$(compose_image tokenfuse-gateway)"
DOOR_IMAGE=""
DOOR_CHECK_IMAGE=""
if [ "$DOOR_ON" = 1 ]; then
  DOOR_IMAGE="$(compose_image tokenfuse-gateway-openai --profile openai-door)"
  DOOR_CHECK_IMAGE="$(compose_image console)"
fi
identity_door main
identity_check "$IDENTITY_IMAGE"
door_identity_check "$DOOR_IMAGE" "$DOOR_CHECK_IMAGE"
# A key the next tokenfuse refuses (CLAUDE.md invariant 92), named while the operator can still change it.
MAP_CHECK_IMAGE="$(compose_image console)"
identity_many_warn "$MAP_CHECK_IMAGE" "the gateway" "${IDENTITY_STAGE:+$IDENTITY_STAGE/identity.json}"
identity_many_warn "$MAP_CHECK_IMAGE" "the OpenAI door" "${IDENTITY_openai_STAGE:+$IDENTITY_openai_STAGE/identity.json}"
# A peer site's staged files, read by vouchryx's own image before they are put in place, then the
# peer check over what is in place (CLAUDE.md invariant 91). A peer needs agent tokens, which turn the
# delegation profile on; with no image resolved, a peer stops the run in vx_peer_parse_check.
VX_PARSE_IMAGE=""
if [ "${DELEGATION_ON:-0}" = 1 ]; then VX_PARSE_IMAGE="$(compose_image vouchryx --profile delegation)"; fi
vx_peer_parse_check "$VX_PARSE_IMAGE"
vx_peer_commit
vx_peer_check
identity_apply
door_identity_apply
pii_config_apply
mint_apply
agent_static_keys_apply

# ---- 4. the files the services read -----------------------------------------
mkdir -p environments
if [ ! -f environments/single.json ]; then
  cat > environments/single.json <<'EOF'
{
  "name": "single",
  "host": "localhost",
  "services": {
    "cloud":   { "url": "http://tokenfuse-cloud:8080" },
    "gateway": { "url": "http://tokenfuse-gateway:4100", "mode": "enforce" },
    "wardryx": { "url": "http://wardryx:8090" },
    "idryx":   { "url": "http://idryx:8081" }
  },
  "events": {
    "dir": "/var/lib/stack/events",
    "files": {
      "tokenfuse": "/var/lib/stack/events/tokenfuse.ndjson",
      "wardryx": "/var/lib/stack/events/wardryx.ndjson"
    }
  }
}
EOF
  note "wrote environments/single.json"
fi
# The console's container reads them as its own user.
{ chmod 0755 environments && chmod a+r environments/*.json; } || die "could not set the modes under ./environments"
# Unconditionally, like environments/ above, whether or not WITH_DELEGATION is
# set: the gateway's own compose block always bind-mounts this directory (so
# TOKENFUSE_DELEGATION_JWKS names a path that exists once delegation is
# turned on without a second `docker compose up` to create the mount point),
# and a box that never asks for delegation gets an empty directory here, the
# same as an install with no console gets an unused environments/.
mkdir -p delegation delegation-public
chown 20002:20002 delegation
chmod 700 delegation
# The gateway's side: only the JWKS vouchryx SERVES, public by definition,
# readable by the gateway's own uid (10001) and never next to a private key.
chmod 755 delegation-public

# ---- 4b. a bind on one address, made to survive a reboot ---------------------
# A gateway published on ONE address depends on the host holding that address
# at the moment Docker starts, and after a reboot it may not. Measured
# 2026-09-17 on a box whose GATEWAY_BIND was its tailscale address:
# docker.service became active two seconds after tailscaled, before tailscale0
# carried the address, the port bind failed, the gateway ended `Exited (128)`
# with "driver failed programming external connectivity", and `unless-stopped`
# never retries a container whose START failed. A later `up -d` printed
# `Started` for a container with no port mapping at all, until
# `--force-recreate`. The agent in flight got 44 refused connections in 2.5
# minutes (#56).
#
# Two things put it right, proven by a second reboot (published, healthz 200,
# within 40 s). `ip_nonlocal_bind` lets Docker's proxy bind an address the
# host does not hold yet, so the mapping exists from the first start and
# traffic flows the moment the address arrives. And when tailscaled is what
# provides addresses on this box, docker.service is ordered after it (Wants=
# as well as After=, so a docker start pulls tailscaled up with it). Written
# on every run, the same bytes each time, and only for a bind that is one
# address: loopback and 0.0.0.0 are always there. A write that fails is a
# refusal with the reason, not a box that looks installed until it reboots.
case "$GATEWAY_BIND" in
  127.0.0.1|localhost|::1|0.0.0.0) ;;
  *)
    say "bind on $GATEWAY_BIND, made to survive a reboot"
    mkdir -p /etc/sysctl.d || die "could not create /etc/sysctl.d"
    printf 'net.ipv4.ip_nonlocal_bind = 1\n' > /etc/sysctl.d/90-agent-stack-bind.conf \
      || die "could not write /etc/sysctl.d/90-agent-stack-bind.conf: a gateway bound to $GATEWAY_BIND would not come back after a reboot"
    sysctl -q -p /etc/sysctl.d/90-agent-stack-bind.conf \
      || die "could not apply net.ipv4.ip_nonlocal_bind=1: a gateway bound to $GATEWAY_BIND would not come back after a reboot"
    note "net.ipv4.ip_nonlocal_bind = 1, from /etc/sysctl.d/90-agent-stack-bind.conf"
    if systemctl cat tailscaled.service >/dev/null 2>&1; then
      mkdir -p /etc/systemd/system/docker.service.d \
        || die "could not create /etc/systemd/system/docker.service.d"
      printf '[Unit]\nAfter=tailscaled.service\nWants=tailscaled.service\n' \
        > /etc/systemd/system/docker.service.d/10-after-tailscaled.conf \
        || die "could not write the docker.service drop-in: docker would start before tailscaled holds $GATEWAY_BIND"
      systemctl daemon-reload \
        || die "systemctl daemon-reload failed after writing the docker.service drop-in"
      note "docker.service starts after tailscaled.service (drop-in 10-after-tailscaled.conf)"
    fi
    ;;
esac

# ---- egress: the routes out that a box's own choices need ------------------
# egress-override: begin
# compose.yaml puts every service on a network that matches its job, and only
# the services that need a provider sit on edge, the one network with a route
# out. The typryx service and its typed risk signal proxy need edge only when
# TYPED_MODE names a provider (jev, own-model). Compose cannot make a membership
# conditional, so that choice is written here as compose.override.yaml, which
# compose v2 reads beside compose.yaml on every command, and removed when the
# choice is not made (CLAUDE.md invariant 38). The first line says the file is
# ours, so only this installer ever removes it. A file somebody else wrote is
# refused, before `up`, when this box needs one; it is left alone otherwise.
egress_override() { # $1: the stack directory. Reads TYPED_MODE.
  local dir="$1" f="$1/compose.override.yaml" marker='# written by install.sh'
  local typed=0
  case "${TYPED_MODE:-}" in jev | own-model) typed=1 ;; esac
  if [ "$typed" = 0 ]; then
    if [ -f "$f" ]; then
      case "$(head -n1 "$f")" in "$marker"*) rm -f "$f" ;; esac
    fi
    return 0
  fi
  if [ -f "$f" ]; then
    case "$(head -n1 "$f")" in "$marker"*) ;; *)
      die "$dir/compose.override.yaml is not ours (no '$marker' first line), and this box needs a route out for typryx. Move it aside or set TYPED_MODE=stub. Nothing was started."
      ;;
    esac
  fi
  {
    echo "$marker from .env on every run (CLAUDE.md invariant 38). Rewritten or removed each run; do not edit."
    echo "# It adds the network edge, the one route out, to the services named below and to no other."
    echo "services:"
    if [ "$typed" = 1 ]; then
      echo "  typryx:"
      echo "    networks: [edge]"
      echo "  typryx-wardryx-proxy:"
      echo "    networks: [edge]"
    fi
  } >"$f.tmp" && mv "$f.tmp" "$f"
}
# egress-override: end

browser_apparmor_apply

# ---- 5. up ------------------------------------------------------------------
say "starting the stack"
UP_PROFILES=()
# The typed plane is the one profile this launcher brings up automatically
# when asked, rather than leaving it for a second manual command the way
# `egress` and `record` do. Section 8 below verifies the broker answers and
# refuses a caller with no key, and a check that verifies a service nothing
# started would be verifying nothing.
if [ "$RECORD_ON" = 1 ]; then UP_PROFILES+=(--profile record); fi
[ "$TYPED_PLANE" = off ]      || UP_PROFILES+=(--profile typed)
# The typed risk signal (TYPED_RISK_SIGNAL=1) starts the proxy beside the broker
# it serves, and only with typed answers on: a flag with no typryx was refused
# in section 0b, and a saved flag is inert while typed answers are off.
if [ "$TYPED_PLANE" != off ] && [ "$TYPED_RISK_ON" = 1 ]; then UP_PROFILES+=(--profile typed-risk-signal); fi
if [ "${DELEGATION_ON:-0}" = 1 ]; then UP_PROFILES+=(--profile delegation); fi
if [ "$PEER_SYNC_ON" = 1 ]; then UP_PROFILES+=(--profile peer-sync); fi
if [ "$SLO_SIGNAL_ON" = 1 ]; then UP_PROFILES+=(--profile slo-signal); fi
if [ "$VERDRYX_DRIFT_ON" = 1 ]; then UP_PROFILES+=(--profile routines); fi
# The OpenAI door (OPENAI_DOOR=1, section 0g) is started like the typed plane, so
# section 8 can ask it the questions it asks the gateway.
[ "$DOOR_ON" != 1 ] || UP_PROFILES+=(--profile openai-door)

# keyryx-up: begin
keyryx_up() { # starts custody, and restarts it once when this run changed its policy
  local running
  running="$("${COMPOSE[@]}" ps -q keyryx 2>/dev/null || true)"
  "${COMPOSE[@]}" up -d keyryx >/dev/null || return 1
  if [ "${KEYRYX_POLICY_CHANGED:-0}" = 1 ] && [ -n "$running" ]; then
    "${COMPOSE[@]}" restart keyryx >/dev/null || return 1
    note "keyryx restarted to read the changed policy.json"
  fi
  KEYRYX_POLICY_CHANGED=0
}
# keyryx-up: end

# vouchryx-signer: begin
# vouchryx signs its delegation tokens with a working key that keyryx certifies,
# against a delegation root whose kids this box pins (CLAUDE.md invariant 58).
# @decided 2026-10-19 (paraphrased): keyryx is the default signer, and a box keeps
# the file signer only when its operator chooses it in .env. vouchryx 0.6.0 and later refuse
# to start in keyryx mode without VOUCHRYX_KEYRYX_ROOT_PIN, the kids of keyryx's
# delegation root. This block takes that pin once, from the keyryx on this box, on
# the first start that needs it, checks its shape, and keeps it. Trusting the box's
# own keyryx at that first start is the first-use trust keyryx's own witness takes
# until an operator pins the root. The pin is never refreshed here: `./install.sh keys rotate`
# moves it with the root (invariant 99), and a root changed otherwise stops vouchryx at its start. The working key under
# keyryx is renewed at half its 72 hours, so the doors poll the key set instead of reading a
# file once: a door on the file would refuse every token signed after the first renewal.
vouchryx_root_pin() { # prints the pin: every ES384 and ML-DSA-65 kid of keyryx's delegation root, or fails
  local body pieces es ml k re_es re_ml
  re_es='^[A-Za-z0-9_-]{43}$'
  re_ml='^mldsa65:[A-Za-z0-9_-]{43}$'
  body="$(docker run --rm --network agent-stack_core "$BUSYBOX_IMAGE" wget -q -T5 -O - \
    http://keyryx:4340/v1/jwks/keyryx.delegation-root 2>/dev/null)" || return 1
  # The braces are the only nesting in keyryx's key set, and no string holds one, so
  # each object is one piece with its alg and its kid on the same line.
  pieces="$(printf '%s' "$body" | sed 's/[{}]/\n/g')"
  es="$(printf '%s\n' "$pieces" | grep -E '"alg" *: *"ES384"' | sed -n 's/.*"kid" *: *"\([^"]*\)".*/\1/p')"
  ml="$(printf '%s\n' "$pieces" | grep -E '"alg" *: *"ML-DSA-65"' | sed -n 's/.*"kid" *: *"\([^"]*\)".*/\1/p')"
  [ -n "$es" ] && [ -n "$ml" ] || return 1
  while IFS= read -r k; do [[ "$k" =~ $re_es ]] || return 1; done <<<"$es"
  while IFS= read -r k; do [[ "$k" =~ $re_ml ]] || return 1; done <<<"$ml"
  { printf '%s\n' "$es"; printf '%s\n' "$ml"; } | sed '/^$/d' | tr '\n' ',' | sed 's/,$//'
}

vouchryx_pin_fetch() { # sets VOUCHRYX_ROOT_PIN from keyryx on this box; dies when it serves no usable root
  local left=15
  VOUCHRYX_ROOT_PIN=""
  keyryx_up || die "could not start keyryx, which certifies vouchryx's working key. Nothing was started for vouchryx."
  while [ "$left" -gt 0 ]; do
    VOUCHRYX_ROOT_PIN="$(vouchryx_root_pin)" && [ -n "$VOUCHRYX_ROOT_PIN" ] && break
    VOUCHRYX_ROOT_PIN=""
    sleep 1
    left=$((left - 1))
  done
  [ -n "$VOUCHRYX_ROOT_PIN" ] || die "keyryx did not serve its delegation root (an ES384 and an ML-DSA-65 kid) within 15s, and vouchryx refuses to start without its pin. Check: ${COMPOSE[*]} logs keyryx"
}

vouchryx_signer_apply() { # makes .env match the signer it names (keyryx by default); runs before vouchryx starts
  local signer
  if [ -z "$(typed_env_get VOUCHRYX_SIGNER)" ]; then
    typed_set_env VOUCHRYX_SIGNER keyryx
    note "vouchryx: signs with the key keyryx certifies (VOUCHRYX_SIGNER=keyryx; file in .env keeps the file key)"
  fi
  signer="$(typed_env_get VOUCHRYX_SIGNER)"
  case "$signer" in
    keyryx)
      [ -n "$(typed_env_get VOUCHRYX_KEYRYX_URL)" ] || typed_set_env VOUCHRYX_KEYRYX_URL http://keyryx:4340
      [ -n "$(typed_env_get VOUCHRYX_KEYRYX_CONSUMER)" ] || typed_set_env VOUCHRYX_KEYRYX_CONSUMER vouchryx
      [ -n "$(typed_env_get VOUCHRYX_KEYRYX_SOCKET)" ] || typed_set_env VOUCHRYX_KEYRYX_SOCKET /run/keyryx/sock/vouchryx/keyryx.sock
      if [ -z "$(typed_env_get VOUCHRYX_KEYRYX_ROOT_PIN)" ]; then
        vouchryx_pin_fetch
        typed_set_env VOUCHRYX_KEYRYX_ROOT_PIN "$VOUCHRYX_ROOT_PIN"
        note "vouchryx: pinned the kids of keyryx's delegation root from this box (VOUCHRYX_KEYRYX_ROOT_PIN in .env, kept on every run)"
      fi
      # One or the other, never both: tokenfuse refuses to start with the file and the URL set.
      typed_forget_env TOKENFUSE_DELEGATION_JWKS
      unset TOKENFUSE_DELEGATION_JWKS
      typed_set_env TOKENFUSE_DELEGATION_JWKS_URL http://vouchryx:4310/.well-known/jwks.json
      ;;
    file)
      typed_forget_env VOUCHRYX_KEYRYX_URL VOUCHRYX_KEYRYX_CONSUMER VOUCHRYX_KEYRYX_SOCKET VOUCHRYX_KEYRYX_CREDENTIAL_FILE VOUCHRYX_KEYRYX_ROOT_PIN TOKENFUSE_DELEGATION_JWKS_URL
      unset TOKENFUSE_DELEGATION_JWKS_URL
      note "vouchryx: signs with the file key (VOUCHRYX_SIGNER=file in .env)"
      ;;
    *) die "VOUCHRYX_SIGNER in .env is neither file nor keyryx. Nothing was started." ;;
  esac
}
# vouchryx-signer: end

# Delegation needs a head start, the same reason `stack-up` starts vouchryx
# before its own gateway (README, "Delegation: a proved chain"): the gateway
# reads TOKENFUSE_DELEGATION_JWKS once, at startup, and that file has to hold
# vouchryx's OWN live keys, fetched from its running `/.well-known/jwks.json`,
# never vouchryx-demo's own keygen output (the `kid` trap named on the
# gateway's own compose block). So vouchryx comes up alone first, this run
# fetches its JWKS onto disk, and only then does the gateway start for the
# first time with that file already in place.
if [ "${DELEGATION_ON:-0}" = 1 ]; then
  say "vouchryx"
  vouchryx_signer_apply
  "${COMPOSE[@]}" --profile delegation up -d vouchryx
  # Not published to the host (compose.yaml's own comment on the vouchryx
  # service says why), so this is fetched from inside the compose network,
  # the same throwaway-busybox shape section 8 uses for every other
  # container-side probe here. `agent-stack_core`: the fixed network name
  # `name: agent-stack` in compose.yaml produces, the same literal section 8
  # uses as `$NET`.
  fetched=0
  left=15
  while [ "$left" -gt 0 ]; do
    if docker run --rm --network agent-stack_core "$BUSYBOX_IMAGE" wget -q -T5 -O - \
         http://vouchryx:4310/.well-known/jwks.json >delegation-public/vouchryx.jwks.json.tmp 2>/dev/null \
       && [ -s delegation-public/vouchryx.jwks.json.tmp ]; then
      fetched=1
      break
    fi
    sleep 1; left=$((left - 1))
  done
  if [ "$fetched" -ne 1 ]; then
    rm -f delegation-public/vouchryx.jwks.json.tmp
    die "vouchryx did not answer /.well-known/jwks.json within 15s. WITH_DELEGATION=1 asked for a \
verified chain and nothing came up to verify it against. Check: ${COMPOSE[*]} logs vouchryx"
  fi
  mv delegation-public/vouchryx.jwks.json.tmp delegation-public/vouchryx.jwks.json
  chmod 644 delegation-public/vouchryx.jwks.json
  # A file path INSIDE the gateway's own container, not the host path above:
  # compose.yaml bind-mounts ./delegation-public there read only. Written here,
  # after the fetch succeeded, rather than earlier alongside this run's other
  # TOKENFUSE_DELEGATION_* defaults, because a value naming a file that does
  # not exist yet would be worse than the variable staying unset (the
  # gateway's own chainproof::base_config_from_env aborts rather than starting
  # with a JWKS it cannot read).
  # Under keyryx the doors poll the URL instead (the vouchryx-signer block): the file stays on disk as
  # a copy of the set this run read, and no door is pointed at it.
  [ "$(typed_env_get VOUCHRYX_SIGNER)" = keyryx ] || add_env_default TOKENFUSE_DELEGATION_JWKS /etc/tokenfuse/delegation/vouchryx.jwks.json
  env_load .env || die "$STACK_DIR/.env was not read again: $ENV_FAULTS. Correct it there and run this again."
  gateway_probe_resolve
fi

# The routes out this box's own choices need (invariant 38), written before `up`
# reads the files. A refusal here is before any container starts.
approver_jwks_apply
egress_override .
# wardryx reads policy.yaml at start. A run that changed it restarts wardryx
# after `up`, but only when wardryx was already running: a fresh start reads the
# file as written. Read before `up`, because `up` starts it.
WARDRYX_WAS_RUNNING=0
[ -z "$("${COMPOSE[@]}" ps -q wardryx 2>/dev/null)" ] || WARDRYX_WAS_RUNNING=1
# trailryx-root-pin: begin
# The record seal signs under custody's trailryx-root key set, and trailryx 1.5.0 refuses to start under
# the keyryx signer with no pin of the kid it signs under (CLAUDE.md invariant 63). This block takes that
# kid once, at install, from keyryx on this box. A set that does not hold exactly one ES384 key is refused
# with its reason: a guess would pin the wrong root. A later run keeps the pin; a rotation is done on
# purpose, with `./install.sh keys rotate trailryx-root` (invariant 99), which moves the pin.
trailryx_root_kid() { # prints the one ES384 kid of keyryx's trailryx-root set; 2 = not served yet, 3 = refused
  local body es n k
  body="$(docker run --rm --network agent-stack_core "$BUSYBOX_IMAGE" wget -q -T5 -O - \
    http://keyryx:4340/v1/jwks/trailryx-root 2>/dev/null)" || return 2
  [ -n "$body" ] || return 2
  es="$(printf '%s' "$body" | sed 's/[{}]/\n/g' | grep -E '"alg" *: *"ES384"' \
    | sed -n 's/.*"kid" *: *"\([^"]*\)".*/\1/p' || true)"
  n="$(printf '%s\n' "$es" | sed '/^$/d' | wc -l | tr -d ' ')"
  if [ "$n" != 1 ]; then
    echo "trailryx-root: keyryx serves $n ES384 key(s) in trailryx-root, and the record seal pins exactly one. Refusing to guess: ./install.sh keys rotate trailryx-root --why '...' pins the one that signs." >&2
    return 3
  fi
  k="$(printf '%s\n' "$es" | sed '/^$/d')"
  if ! grep -qE '^[A-Za-z0-9_-]{43}$' <<<"$k"; then
    echo "trailryx-root: the ES384 kid keyryx serves is not an RFC 7638 thumbprint (43 characters). Refusing." >&2
    return 3
  fi
  printf '%s\n' "$k"
}

trailryx_pin_apply() { # writes TRAILRYX_KEYRYX_KID into .env once; a box with the record plane off changes nothing
  local kid rc left
  if [ "${RECORD_ON:-0}" != 1 ]; then
    keyryx_up || die "could not start keyryx."
    return 0
  fi
  kid="$(grep -E '^TRAILRYX_KEYRYX_KID=.' "$STACK_DIR/.env" 2>/dev/null | tail -1 | cut -d= -f2- | tr -d '\r' || true)"
  if [ -n "$kid" ]; then
    note "record seal: keeps the pinned trailryx-root kid in .env (./install.sh keys rotate moves it)"
    keyryx_up || die "could not start keyryx, which holds trailryx-root for the record seal."
    return 0
  fi
  keyryx_up || die "could not start keyryx, which holds trailryx-root for the record seal. Nothing was started for the record seal."
  left=15
  while :; do
    rc=0
    kid="$(trailryx_root_kid)" || rc=$?
    [ "$rc" = 0 ] && break
    [ "$rc" = 3 ] && die "the record seal is not pinned: keyryx's trailryx-root set does not hold exactly one ES384 key (above). Nothing was started for the record seal; fix the key set and re-run."
    left=$((left - 1))
    [ "$left" -gt 0 ] || die "keyryx did not serve trailryx-root within 15s, and trailryx 1.5.0 refuses to start without its pin. Check: ${COMPOSE[*]} logs keyryx"
    sleep 1
  done
  # A kid is base64url characters only, so one plain line is exact.
  printf 'TRAILRYX_KEYRYX_KID=%s\n' "$kid" >>"$STACK_DIR/.env"
  note "record seal: pinned the kid of keyryx's trailryx-root set (TRAILRYX_KEYRYX_KID in .env, kept on every run)"
}
# trailryx-root-pin: end

trailryx_pin_apply
"${COMPOSE[@]}" "${UP_PROFILES[@]}" up -d --remove-orphans
# The console reads its revoke key once, at start, and `up` compares no mounted file, so a key this run replaced
# reaches a running console only through a restart (invariant 82). vouchryx is recreated by `up` itself: its
# VOUCHRYX_REVOKE_KEYS changed.
if [ "${CONSOLE_REVOKE_CHANGED:-}" = 1 ] && compose_has console; then
  "${COMPOSE[@]}" restart console >/dev/null || die "could not restart the console after its revoke key changed"
  note "console restarted: its revoke key changed"
fi


# `up --remove-orphans` does not remove a container whose profile this run does not name (measured 2026-10-04).
# So an installer-managed profile this run turns off has its containers removed by name, under that profile.
# An operator-started profile is never removed: a running container of it is re-upped at this run's pinned
# image (`up -d <service>`), and the closing report lists it with its image (CLAUDE.md invariant 50, 1.4.0).
profile_is_named() { # NAME: whether this run names the profile
  local a prev=""
  for a in "${UP_PROFILES[@]}"; do
    [ "$prev" = --profile ] && [ "$a" = "$1" ] && return 0
    prev="$a"
  done
  return 1
}
profile_kind() { # NAME: installer, operator, or unknown when the table does not list it
  case " $PROFILES_INSTALLED " in *" $1 "*) echo installer; return 0 ;; esac
  case " $PROFILES_OPERATOR " in *" $1 "*) echo operator; return 0 ;; esac
  echo unknown
}
# "PROFILE SERVICE IMAGE" lines of operator-started services kept on this run, for the closing report.
PROFILE_KEPT=""
profiles_off_remove() {
  local p s base named_svcs="" live_svcs="" installer_svcs="" live_here own_svcs list off_list="" svc img state now
  base="$("${COMPOSE[@]}" config --services 2>/dev/null | sort -u || true)"
  # The services of the profiles this run names: a service that also belongs to one is never removed.
  for p in $("${COMPOSE[@]}" config --profiles 2>/dev/null || true); do
    profile_is_named "$p" || continue
    named_svcs="$named_svcs $("${COMPOSE[@]}" --profile "$p" config --services 2>/dev/null | sort -u | comm -23 - <(printf '%s\n' "$base") | tr '\n' ' ' || true)"
  done
  # The services of the installer-managed profiles, for the shared ones below.
  for p in $PROFILES_INSTALLED; do
    installer_svcs="$installer_svcs $("${COMPOSE[@]}" --profile "$p" config --services 2>/dev/null | sort -u | comm -23 - <(printf '%s\n' "$base") | tr '\n' ' ' || true)"
  done
  # The services of an operator-started profile with something running in it. The MCP broker is in `typed` and in both
  # egress profiles (G2.1), so a box that runs scopyx and no typed plane would lose its only way to read the web if the
  # typed profile being off removed the broker. Such a service is neither removed here nor left stopped below. A service
  # an installer-managed profile also owns is not evidence that the operator's profile is running: the typed plane's
  # broker running does not make egress live.
  for p in $("${COMPOSE[@]}" config --profiles 2>/dev/null || true); do
    profile_is_named "$p" && continue
    [ "$(profile_kind "$p")" = operator ] || continue
    own_svcs=" $("${COMPOSE[@]}" --profile "$p" config --services 2>/dev/null | sort -u | comm -23 - <(printf '%s\n' "$base") | tr '\n' ' ' || true) "
    while IFS=' ' read -r svc img state; do
      case "$own_svcs" in *" $svc "*) ;; *) continue ;; esac
      case " $installer_svcs " in *" $svc "*) continue ;; esac
      [ "$state" = running ] || continue
      live_svcs="$live_svcs$own_svcs"
      break
    done < <("${COMPOSE[@]}" --profile "$p" ps --format '{{.Service}} {{.Image}} {{.State}}' 2>/dev/null || true)
  done
  for p in $("${COMPOSE[@]}" config --profiles 2>/dev/null || true); do
    profile_is_named "$p" && continue
    case "$(profile_kind "$p")" in
      operator)
        # The profile's OWN services only. `compose --profile P ps` also lists the core's services (the gateway,
        # the console, wardryx), so each operator profile would otherwise re-up the core once per profile.
        own_svcs=" $("${COMPOSE[@]}" --profile "$p" config --services 2>/dev/null | sort -u | comm -23 - <(printf '%s\n' "$base") | tr '\n' ' ' || true) "
        live_here=""
        while IFS=' ' read -r svc img state; do
          case "$own_svcs" in *" $svc "*) ;; *) continue ;; esac
          # A service an installer-managed profile shares is started below, once, when this profile is live.
          case " $installer_svcs " in *" $svc "*) continue ;; esac
          [ "$state" = running ] || continue
          "${COMPOSE[@]}" --profile "$p" up -d "$svc" >/dev/null 2>&1 \
            || die "could not re-up $svc, the running $p service, at this run's pinned image. Nothing else was removed by this step."
          now="$("${COMPOSE[@]}" --profile "$p" ps --format '{{.Image}}' "$svc" 2>/dev/null || true)"
          now="${now%%$'\n'*}"
          PROFILE_KEPT="$PROFILE_KEPT$p $svc ${now:-$img}
"
          live_here=1
        done < <("${COMPOSE[@]}" --profile "$p" ps --format '{{.Service}} {{.Image}} {{.State}}' 2>/dev/null || true)
        # A service this profile shares with an installer-managed one (the MCP broker, G2.1) is part of it, so a profile
        # with something running is brought up whole: a box that ran scopyx before G2.1 has no broker yet, and its agents
        # reach scopyx only through the broker. A profile with nothing running is left alone, as before.
        if [ -n "$live_here" ]; then
          for svc in $own_svcs; do
            case " $installer_svcs " in *" $svc "*) ;; *) continue ;; esac
            case " $named_svcs " in *" $svc "*) continue ;; esac
            "${COMPOSE[@]}" --profile "$p" up -d "$svc" >/dev/null 2>&1 \
              || die "could not start $svc, which the running $p profile shares with an installer-managed profile. Nothing else was removed by this step."
            now="$("${COMPOSE[@]}" --profile "$p" ps --format '{{.Image}}' "$svc" 2>/dev/null || true)"
            now="${now%%$'\n'*}"
            PROFILE_KEPT="$PROFILE_KEPT$p $svc ${now:-started}
"
          done
        fi
        ;;
      installer)
        list="$("${COMPOSE[@]}" --profile "$p" config --services 2>/dev/null | sort -u | comm -23 - <(printf '%s\n' "$base") || true)"
        off_list=""
        for s in $list; do
          case " $named_svcs $live_svcs " in *" $s "*) ;; *) off_list="$off_list $s" ;; esac
        done
        for s in $off_list; do
          "${COMPOSE[@]}" --profile "$p" rm -sf "$s" >/dev/null 2>&1 || true
        done
        ;;
      *)
        note "profile $p is in neither profile list in install.sh, so it is left alone"
        ;;
    esac
  done
}
profile_reach_note() {
  printf '\n  Operator-started profiles kept on this run. This installer never removes them; a running\n'
  printf '  container of one is re-upped at this run'"'"'s pinned image.'
  if [ -z "${PROFILE_KEPT// /}" ]; then
    printf '\n  none running on this box'
  else
    while IFS=' ' read -r p svc img; do
      [ -n "$p" ] || continue
      printf '\n  %s: %s, image %s' "$p" "$svc" "$img"
    done <<<"$PROFILE_KEPT"
  fi
}
profiles_off_remove
if { [ "${TYPED_RISK_POLICY_CHANGED:-0}" = 1 ] || [ "${SLO_POLICY_CHANGED:-0}" = 1 ] || [ "${TOOL_HOLD_POLICY_CHANGED:-0}" = 1 ]; } && [ "$WARDRYX_WAS_RUNNING" = 1 ]; then
  "${COMPOSE[@]}" restart wardryx >/dev/null || die "could not restart wardryx to read the changed policy.yaml"
  note "wardryx restarted to read the changed policy.yaml"
fi
# The gateway reads its identity map once, at start, and a new map behind the same
# GATEWAY_IDENTITY_MAP line changes nothing compose compares, so `up` above left
# the old map in force. A map this run installed is read only after a restart.
if [ "$IDENTITY_MAP_CHANGED" = 1 ]; then
  "${COMPOSE[@]}" restart tokenfuse-gateway >/dev/null \
    || die "could not restart the gateway to read the new identity map"
  note "gateway restarted to read the new identity map"
  # The MCP broker reads the same map, once, at start (CLAUDE.md invariant 92), whichever profile started it.
  BROKER_CID="$(docker ps -q --filter "label=com.docker.compose.project=${NET%_core}" --filter label=com.docker.compose.service=tokenfuse-mcp-broker)"
  if [ -n "$BROKER_CID" ]; then
    docker restart "$BROKER_CID" >/dev/null || die "could not restart the MCP broker (tokenfuse-mcp-broker) to read the new identity map"
    note "MCP broker restarted to read the new identity map"
  fi
fi
# And the OpenAI door's own map, for the same reason.
if [ "$DOOR_ON" = 1 ] && [ "${IDENTITY_openai_MAP_CHANGED:-0}" = 1 ]; then
  "${COMPOSE[@]}" --profile openai-door restart tokenfuse-gateway-openai >/dev/null \
    || die "could not restart the OpenAI door to read its new identity map"
  note "OpenAI door restarted to read its new identity map"
fi
pii_config_prune
# guest-callback's configuration (invariant 77), now that the stack is up and core has its subnets: each call back from
# guest-callbacks.txt answers a caller on core only. Rewritten and restarted only when it changes, so a
# second run leaves the proxy as it was.
guest_callbacks_install() {
  local subnets want have
  subnets="$(guest_core_subnets "$NET_CORE")"
  [ -n "$subnets" ] || die "Docker would not say the subnets of $NET_CORE, so guest-callback cannot be told who may call a guest back."
  want="$(guest_callbacks_caddyfile "$subnets")"
  have="$(cat guest-door/callback/Caddyfile 2>/dev/null || true)"
  if [ "$want" != "$have" ]; then
    { printf '%s\n' "$want" >guest-door/callback/Caddyfile.new \
        && chmod 0644 guest-door/callback/Caddyfile.new \
        && mv -f guest-door/callback/Caddyfile.new guest-door/callback/Caddyfile; } \
      || die "could not write guest-door/callback/Caddyfile"
    "${COMPOSE[@]}" restart guest-callback >/dev/null || die "guest-callback did not restart on its new configuration. Check: ${COMPOSE[*]} logs guest-callback"
  fi
  note "guest-callback: $(grep -c . <<<"$GCB" || true) call back(s) from guest-callbacks.txt, each for a caller on $NET_CORE only"
}
NET_CORE="agent-stack_core"
guest_callbacks_install
sleep 8

# ---- 6. the firewall ---------------------------------------------------------
# Docker publishes ports by writing its own iptables rules, which bypass ufw's
# INPUT chain: a `ufw deny` on 4100 would NOT stop traffic to a published
# container port, and an operator who assumes otherwise has an open plane and
# a green firewall status. So the boundary is drawn where it actually holds:
# only the gateway is published at all, everything else has no host port, and
# the console is bound to loopback.
say "network boundary"
case "$GATEWAY_BIND" in
  127.0.0.1|localhost|::1)
    note "loopback only: 4100 (gateway), 7420 (console)"
    note "no machine other than this one can reach any plane. That is the default."
    note "to let agents elsewhere call the gateway, see the end of this run" ;;
  *)
    note "published to the world: 4100 (gateway) only, bound $GATEWAY_BIND"
    note "loopback only: 7420 (console), reachable over your own tunnel" ;;
esac
[ "$DOOR_ON" != 1 ] || note "and 4110 (the OpenAI door), on the gateway's own bind ($GATEWAY_BIND) and no wider"
note "the operator's tunnel: ${WG_LISTEN_PORT:-51820}/udp, open on purpose"
note "  WireGuard answers nothing without a valid key: no banner, no handshake,"
note "  nothing for a scanner to find. It is the road in, not an exposed plane."
note "not published at all: cloud, wardryx, idryx, postgres"
if command -v ufw >/dev/null 2>&1 && grep -q '^Status: active' <<<"$(ufw status 2>/dev/null)"; then
  ufw allow 22/tcp >/dev/null 2>&1 || true
  note "ufw is active: ssh allowed. Note that ufw does NOT govern published container ports."
fi

# ---- 7. the console account --------------------------------------------------
# console-password: begin
# CLAUDE.md invariant 59. The console's first sign-in password is never printed,
# logged or put on an argument list. gen writes it straight into one file under
# STACK_DIR, made under umask 077 and set 0600; set-password reads that file on its
# standard input. No shell variable holds the value, and the closing report names
# the file and the one command that reads it.
console_password_file() { # FILE: writes a new console password to FILE; prints nothing
  local tmp="$1.tmp.$$"
  ( umask 077; { gen 28; printf '\n'; } >"$tmp" ) || { rm -f "$tmp"; die "could not write the console password file"; }
  { chmod 0600 "$tmp" && mv -f "$tmp" "$1"; } || { rm -f "$tmp"; die "could not put the console password file in place"; }
}
# console-password: end

CONSOLE_SIGNIN_FILE=""
if compose_has console; then
  say "console account"
  if "${COMPOSE[@]}" exec -T console test -s /var/lib/stack/.taipan/genaryx-web/operator.json >/dev/null 2>&1; then
    note "an operator already exists, left as is"
  else
    console_password_file "$STACK_DIR/console-password"
    if "${COMPOSE[@]}" exec -T console /usr/local/bin/genaryx-web set-password --username "$CONSOLE_USER" <"$STACK_DIR/console-password" >/dev/null 2>&1; then
      note "created operator '$CONSOLE_USER'; its password is in $STACK_DIR/console-password (mode 0600), not printed"
      CONSOLE_SIGNIN_FILE="$STACK_DIR/console-password"
      # A console older than v1.1.36 reads whether it has an operator once, at
      # startup (stack-k8s GOTCHAS 50), and it is already running here, so
      # until it restarts it refuses the password printed below with 503. The
      # pinned console (v1.1.36 or later, genaryx#106) picks the operator up at the next
      # sign-in on its own; the restart stays for a CONSOLE_IMAGE set to an
      # older one, and costs a few seconds otherwise.
      "${COMPOSE[@]}" restart console >/dev/null \
        || die "could not restart the console after creating its operator"
    else
      rm -f "$STACK_DIR/console-password"
      note "could not set the console password automatically; no sign-in was created on this run"
    fi
  fi
fi

# ---- 8. does it actually work -------------------------------------------------
say "verify"
fail=0
stack_checks                                 # the checks, below: section 8 runs them here

# ---- 8b. your first device ---------------------------------------------------
# With GENARYX_WEB_REQUIRE_PASSKEY=1 (compose.yaml), the five sensitive console
# commands refuse on a session cookie alone until a passkey is enrolled, and
# enrolment can only happen at https://$CONSOLE_DOMAIN over the tunnel:
# GENARYX_WEB_ORIGIN is that exact name, and WebAuthn refuses to enrol against
# any other origin, including an SSH port-forward to localhost. So the FIRST
# device cannot come from the browser (it needs a passkey, and none exists
# yet) and cannot come from enrolling one either (wrong origin over SSH).
# Somebody has to hand out the first device from outside the browser, and the
# only channel that exists before a tunnel does is this installer itself.
# stack-k8s's tunnel/up.sh solves the identical problem the identical way.
#
# Only when the tunnel and the console's UAPI access already checked out
# above: issuing a device this box cannot dial anywhere is not a step worth
# taking. Skipped with FIRST_DEVICE=0 on a re-run, or when the config already
# exists: a second run should not mint a peer nobody asked for, and existing
# devices are never touched either way.
# first-device: begin
if compose_has console; then
  CONF_OUT="$STACK_DIR/${CONSOLE_DOMAIN}.conf"
  if [ -s "$CONF_OUT" ]; then
    note "first device already issued: $CONF_OUT, left as is"
  elif [ "${FIRST_DEVICE:-1}" = "0" ]; then
    note "FIRST_DEVICE=0: skipping first-device issuance"
  elif loopback_host "${WG_ENDPOINT_HOST:-}"; then
    # The config would name this box as 127.0.0.1, which on a phone is the phone, and a config that exists is never
    # issued again.
    note "no first device: WG_ENDPOINT_HOST is ${WG_ENDPOINT_HOST:-empty}, which no other device can dial."
    note "Set it in $STACK_DIR/.env to this box's address or name, or run this again once the box has an address."
  else
    say "your first device"
    # stdout is the config and stderr is the QR plus the notes, so the redirect
    # saves the file. The QR is the device's private key: it reaches a terminal,
    # never a journal, a CI log or a remote command's record (SHOW_QR=1 shows it anyway).
    #
    # umask in a subshell, not chmod afterwards. This file carries the device's
    # private key from the moment the first byte lands, and a chmod after the
    # redirect leaves it world-readable for however long the write takes.
    # The QR is that same key, so what the console prints beside the config goes
    # into a directory only this run can enter, never to a name in /tmp that
    # another user of the machine could have made first (CLAUDE.md invariant 101).
    device_tmp="$(mktemp -d)" || die "could not make a temporary directory for the first device. The rest of the box is installed."
    if ( umask 077
         "${COMPOSE[@]}" exec -T console /usr/local/bin/genaryx-web issue-device --no-color \
           >"$CONF_OUT.tmp" 2>"$device_tmp/said" ); then
      mv "$CONF_OUT.tmp" "$CONF_OUT"
      if [ -t 2 ] || [ "${SHOW_QR:-0}" = 1 ]; then
        cat "$device_tmp/said" >&2
        note "saved to $CONF_OUT (mode 0600)"
      else
        note "saved to $CONF_OUT (mode 0600). It holds the device's private key, and this is not a terminal,"
        note "so neither it nor its QR code is printed. On a terminal: sudo cat $CONF_OUT"
        note "and for a QR code: sudo apt-get install -y --no-remove qrencode && sudo qrencode -t ansiutf8 -r $CONF_OUT"
      fi
      rm -rf "$device_tmp"; device_tmp=""
    else
      rm -f "$CONF_OUT.tmp"
      if [ -t 2 ] || [ "${SHOW_QR:-0}" = 1 ]; then
        sed 's/^/   /' "$device_tmp/said" >&2
      else
        # The reason, without the lines a key or its QR code would be on.
        { grep -vE '█|▀|▄|PrivateKey' "$device_tmp/said" || true; } | sed 's/^/   /' >&2
      fi
      rm -rf "$device_tmp"; device_tmp=""
      # Not `die`: the rest of the install is sound, and an operator can run
      # this by hand once they want the first device. Printing the exact
      # command is the point, not just the fact that it failed.
      note "could not issue the first device automatically. The rest of the box"
      note "is fine. Run it yourself when you are ready:"
      note "  cd $STACK_DIR && ${COMPOSE[*]} exec console genaryx-web issue-device"
    fi
  fi
fi
# first-device: end

# The notes below are the install's own output. The checks above are shared with status.
if compose_has tokenfuse-mcp-broker; then
  say "the typed plane, through tokenfuse's MCP broker"
  note "an agent reaches typryx at http://<this box>:4200/mcp ($GATEWAY_BIND unless you widen it)"
  note "  with the header X-Fuse-Mcp-Upstream: typryx, its own client key in x-fuse-key, and its"
  note "  agent id in x-fuse-agent-id: the broker asks wardryx about every tools/call (policy.yaml"
  note "  judges tool calls too), refuses one it cannot attribute, and refuses when wardryx cannot answer"
  note "  a tools/call carries the typed-plane credential as"
  note "  \"_meta\":{\"typryx/key\":\"{{secret:typryx_key}}\"}, never a real key value: a raw secret"
  note "  in tool arguments is refused, and so is a tool listing the broker's scanner flags"
  if [ "$TYPED_RISK_ON" = 1 ]; then
    note "the typed risk signal is ON: the broker asks wardryx through typryx's proxy, which adds the"
    note "  call's risk class. A call the signal does not reach is held for a person (policy.yaml,"
    note "  typed-risk-hold-when-absent); other risk classes or thresholds need your own hold_if_signal rule (README)."
  fi
  case "$TYPED_PLANE" in
    stub)      note "answers come from the stub backend: nothing leaves this box" ;;
    jev)       note "answers come from Jev: the fields each question names leave this box for api.typesafe.ai" ;;
    own-model) note "answers come from your own model at $TYPED_URL: nothing else leaves this box" ;;
  esac
  if grep -q '^TYPRYX_TRAINING_DIR=' "$STACK_DIR/.env" 2>/dev/null; then
    note "the local training log is on, on this box only: post a human truth for an answer to /v1/outcome,"
    note "  then run typryx export --training in the typryx container (README: Your own model, on your own data)"
  fi
fi

if compose_has vouchryx; then
  say "delegation"
  note "vouchryx issues delegation tokens and answers revocations on the compose"
  note "  network only, never published to the host (see the service's own comment"
  note "  in compose.yaml). The gateway polls its revocations at"
  note "  http://vouchryx:4310/v1/revocations and verifies a chain against the key set it polls"
  note "  there (or, with VOUCHRYX_SIGNER=file, the copy at $STACK_DIR/delegation-public/vouchryx.jwks.json)."
  note "  vouchryx signs with the key keyryx certifies (VOUCHRYX_SIGNER); the root pin is"
  note "  kept in .env as VOUCHRYX_KEYRYX_ROOT_PIN, named here, never its value."
  note "  POST /v1/revoke needs VOUCHRYX_REVOKE_KEYS from .env as a bearer key, and"
  note "  reaches vouchryx only from inside this compose network, the same way an"
  note "  operator revokes a policy plane key today: from a container on it, not the host."
fi

# The test message, but only on the run that CONFIGURED mail. A re-run must not
# post a message every time somebody upgrades the box, and a re-run is also the
# one case where the settings were already proven once.
#
# Sent from inside the container, which is the point: it proves that container's
# own network path and those credentials, not this shell's. A wrong setting
# caught here costs a minute. Caught the way it is otherwise caught, through an
# alert that never arrived, it costs whatever the alert was about.
if [ "$ALERT_CONFIGURED_NOW" = 1 ]; then
  say "notifications"
  if "${COMPOSE[@]}" exec -T heraldyx /usr/local/bin/service --test-mail 2>&1 | sed 's/^/  /'; then
    note "if that message does not arrive, the address or the server is wrong."
    note "Nothing else on this box depends on it."
  else
    note "the test message did NOT go out. The stack is fine and unaffected."
    note "Check ALERT_TO, SMTP_HOST and the credentials in $STACK_DIR/.env, then:"
    note "  cd $STACK_DIR && ${COMPOSE[*]} logs heraldyx"
    note "  cd $STACK_DIR && ${COMPOSE[*]} exec heraldyx /usr/local/bin/service --test-mail"
  fi
fi

# The console is HTTPS on a name now, which needs two things the operator has
# to do on their own device when that name is the private default. Printing the
# URL alone would send them to a page their browser refuses to load, with an
# error about the certificate rather than about the missing steps.
if [ -n "${CLOUDFLARE_API_TOKEN:-}" ]; then
  CONSOLE_ACCESS_NOTE="
  The certificate is publicly trusted, so nothing has to be installed on your
  devices. Point $CONSOLE_DOMAIN at 10.9.0.1 in DNS and open it inside the
  tunnel."
else
  CONSOLE_ACCESS_NOTE="
  That name is private and its certificate is self-issued, so each device you
  use needs two one-time steps:

      echo \"10.9.0.1 $CONSOLE_DOMAIN\" | sudo tee -a /etc/hosts
      # then trust this box's own CA:
      #   docker compose exec caddy cat /data/caddy/pki/authorities/local/root.crt

  Both disappear once you set a real domain and CLOUDFLARE_API_TOKEN in .env:
  the certificate becomes publicly trusted and nothing needs installing.
  A passkey cannot be enrolled until one of these is done - WebAuthn refuses a
  bare IP and refuses an untrusted certificate, so http://10.9.0.1 is not a
  place the ceremony can run."
fi

# What to tell the operator depends on the boundary this box actually has, and
# the closed case needs the longer answer: a re-run will NOT widen it, because
# .env is deliberately left alone once it exists. Saying "re-run with
# GATEWAY_BIND=0.0.0.0" would be advice that quietly does nothing.
case "$GATEWAY_BIND" in
  127.0.0.1|localhost|::1)
    REACH="  The gateway answers on this box only. Nothing here is reachable from another
  machine, which is the default on purpose. On the box itself:

      ANTHROPIC_BASE_URL=http://127.0.0.1:4100

  When you want agents elsewhere to call it, publish it deliberately. Editing
  .env is the way; re-running this script will not do it for you:

      cd $STACK_DIR
      sed -i 's/^GATEWAY_BIND=.*/GATEWAY_BIND=0.0.0.0/' .env
      ${COMPOSE[*]} up -d
      # then, from anywhere: ANTHROPIC_BASE_URL=http://$PUBLIC_IP:4100

  Port 4100 is then open to the internet. Put a cloud security group in front
  of it: ufw will not do it, because Docker's own iptables rules bypass ufw's
  INPUT chain and a published container port stays reachable through a 'deny'." ;;
  *)
    REACH="  Point an agent at the gateway. Its calls are then metered, budgeted and
  policy-checked wherever that agent runs:

      ANTHROPIC_BASE_URL=http://$PUBLIC_IP:4100" ;;
esac

# Which headers an agent sends, once client keys or an identity map are on. The
# secrets are named by where they live, never printed.
IDENTITY_REACH=""
if [ "$IDENTITY_MINTED" = 1 ]; then
  IDENTITY_REACH="$(mint_reach_note)"
elif [ "$IDENTITY_KEYS_COUNT" -gt 0 ]; then
  IDENTITY_REACH="
  Client keys are ON ($IDENTITY_KEYS_COUNT): every call carries its agent's own key in the
  x-fuse-key header (the secret on its line of the keys file you gave; it is in
  $STACK_DIR/.env as GATEWAY_CLIENT_KEYS and is not printed here), and
  x-fuse-run-id. A call without a key, or with one the gateway does not hold, is
  refused 401."
  if [ "$IDENTITY_MAP_ON" = 1 ]; then
    IDENTITY_REACH="$IDENTITY_REACH
  The identity map is ON: each call also names its agent in x-fuse-agent-id, an id
  the map binds to that key, or it is refused 403 identity_mismatch. Its spend
  lands in the unit the map binds the key to."
  fi
fi
# The gateway always holds client keys now (compose requires them), so the branch
# for a map with no keys, which used to follow, is gone with it.
IDENTITY_REACH="$IDENTITY_REACH$(felyx_gateway_note)$(upstream_reach_note)$(agent_tokens_reach_note)$(profile_reach_note)$(tool_hold_reach_note)"

# The OpenAI door, when this box runs it: where an agent points, what it sends,
# who pays, and what this box does not see of it. Its keys are named by where they
# live, never printed.
DOOR_REACH=""
if [ "$DOOR_ON" = 1 ]; then
  DOOR_REACH="

  The OpenAI door is ON (port 4110, on the gateway's bind). An agent whose SDK
  speaks the OpenAI wire sets its base URL to http://<this box>:4110/v1, and the
  door forwards each call to $DOOR_UPSTREAM.
  The agent sends its OWN provider key as Authorization, and the door passes it on:
  a metered upstream bills whoever's key that is. Every call also carries
  x-fuse-key (a secret from the door's own keys file, kept in .env as
  OPENAI_DOOR_CLIENT_KEYS and not printed here), x-fuse-agent-id (an id the door's
  map binds to that key) and x-fuse-run-id. Its units are counted by the door
  alone; its traces are not in the FOCUS export, and the console shows the
  gateway's runs, not the door's (README, \"A second door on the OpenAI wire\")."
fi

# The report below uses A && echo X || echo Y inside a substitution. C is `echo`,
# which does not fail, so it is a plain ternary rather than the trap SC2015 warns
# about. It cannot be silenced inside the heredoc: text in there is printed, not
# parsed as comments.
# shellcheck disable=SC2015
cat <<EOF

$(printf '\033[1m')$([ "$fail" -eq 0 ] && echo "Up, and every check passed." || echo "Up, with $fail failed check(s) above.")$(printf '\033[0m')

$REACH$IDENTITY_REACH$DOOR_REACH

${CONSOLE_SIGNIN_FILE:+  Console sign-in, created on this run. The password is not printed here: it is in one
  file, mode 0600, that holds nothing else:

      user      $CONSOLE_USER
      file      $CONSOLE_SIGNIN_FILE
      read it   sudo cat $CONSOLE_SIGNIN_FILE    (delete the file once you have saved the password)

}  The console is on loopback by design, so it is reached over a tunnel. This
  box runs the WireGuard side and issues your device its own peer config:
  sign in, open Remote, and take the QR. The config is shown once.

      console  https://$CONSOLE_DOMAIN   (once your tunnel is up)
      tunnel   $WG_ENDPOINT_HOST:${WG_LISTEN_PORT:-51820}/udp
$CONSOLE_ACCESS_NOTE

  Clearing a run's taint label (POST /v1/fuse/declassify on the gateway) needs
  its own key, GATEWAY_DECLASSIFY_KEY in $STACK_DIR/.env, sent as the
  x-fuse-declassify-key header. It is not the console or admin key, and it is
  not printed here.

  The gateway clamps the budget a caller declares for one run (the
  x-fuse-budget-usd header, or a policy's default) to ${RUN_BUDGET_CEILING_USD:-5.00} USD,
  so an agent cannot give its own run a bigger one. A budget set in the Cloud
  is yours and is never clamped. To move it, set RUN_BUDGET_CEILING_USD in
  $STACK_DIR/.env (a positive number of dollars, at most six decimals) and run
  ${COMPOSE[*]} up -d. It bounds one run, not an agent: a new run id starts a new one.

  The gateway's agent firewall runs in enforce: when a run has read untrusted
  input and the model then asks for an exec, write or network-egress action, the
  answer is withheld (HTTP 403, taint_blocked). To run it in shadow (record only)
  or off instead, set TOKENFUSE_FIREWALL to shadow or off in $STACK_DIR/.env and
  run ${COMPOSE[*]} up -d tokenfuse-gateway. Running ./install.sh with the same
  variable checks the value before it writes it.

  A chain verifier (agent-conform) re-checks the hash chain of every event
  stream on this box every five minutes. A break becomes a high alert on the
  same bus your notifier already reads. It can write one file, its own, and
  nothing else on the bus.

  Killing a run, setting a budget, deciding an approval, and issuing or
  revoking a device all need a passkey: a road into the control plane is not
  something a stolen session should be able to mint quietly. That passkey can
  only be enrolled at https://$CONSOLE_DOMAIN over the tunnel, so the sequence
  for your first session is:

      1. import $STACK_DIR/$CONSOLE_DOMAIN.conf (or scan the QR this run
         printed above, if it ran on a terminal) into your WireGuard client,
         and connect
      2. open https://$CONSOLE_DOMAIN, trusting this box's own CA first if
         no CLOUDFLARE_API_TOKEN was set (see above)
      3. sign in with the password above
      4. enrol a passkey under Session > Passkeys

  Only after step 4 do kill, budget, approval and device commands work. A
  passkey cannot be enrolled over the SSH forward below: WebAuthn checks the
  origin, and that forward is http://localhost, never $CONSOLE_DOMAIN.

  SSH stays as the way to read the console before the tunnel exists, not to
  act on it:

      ssh -L 17420:127.0.0.1:7420 root@$PUBLIC_IP
      open http://localhost:17420

  Manage it:

      cd $STACK_DIR && ${COMPOSE[*]} ps
      cd $STACK_DIR && ${COMPOSE[*]} logs -f tokenfuse-gateway
      cd $STACK_DIR && ${COMPOSE[*]} down     # stop, keeping every volume

  The error budget is measured every six hours (verdryx-slo; SLO_SIGNAL=0 turns
  it off), agent identities are swept once a day (idryx-detect), and every agent has
  a risk level in the console, counted from the gateways' records alone: registry,
  permissions, egress, mcp and skills are declared out (docs/what-does-not-run.md,
  "The risk level of an agent"). The gateway's
  spend is exported for FinOps every 15 minutes, over both doors (focus-export),
  where the FinOps console reads it once you start it. Quality drift is checked
  once you name a baseline: ROUTINE_VERDRYX_BASELINE=<id> ./install.sh. The crypto
  trend runs on no schedule here: run it by hand with ${COMPOSE[*]} exec, or see
  the README for how stack-up and stack-k8s do it.

EOF
keys_unfinished
# The banner above already said what failed, so the trap must not narrate a
# non-zero exit here as if the script had crashed: it ran to the end.
EXPLAINED=1
journal_end
# C here is `echo`, which does not fail, so the branch is a plain ternary.
# shellcheck disable=SC2015
exit "$([ "$fail" -eq 0 ] && echo 0 || echo 1)"
