#!/usr/bin/env bash
#
# Enforces the first half of CLAUDE.md invariant 100: every secret install.sh makes has a rotation class, and a
# class somebody can act on.
#
# WHAT IT CHECKS, by reading install.sh
#   A. every line that makes a secret (gen, openssl, /dev/urandom, the console's preview-key, vouchryx-demo's keygen)
#      is one of the sites listed below, and each site names a row of SECRETS_TABLE. A new secret with no row is red.
#   B. every site is found, so a list that has gone stale says so instead of passing.
#   C. every row has a class of the four. A row with an outside end has advice, and one without has a place: a line
#      of .env or a file.
#   D. nothing but the installer's own state waits in the tree: the directories and journals a rotation leaves are in
#      .gitignore and in none of the files an install copies.
#
# It reads names. That a rotation reaches both ends is scripts/secrets-verb-is-safe.sh.
#
# (teeth cases: scripts/gates-have-teeth.sh, "minted-secret: ...")
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
if [ ! -f install.sh ] || [ ! -f .gitignore ]; then
  echo "FAIL: no install.sh or .gitignore, so nothing was measured"
  exit 1
fi
python3 - <<'PY'
import re, sys
src = open("install.sh").read()
bad = []
# The text a line that makes a secret holds, and the row it belongs to. "-" is a line that makes no secret of this
# box, with the reason.
SITES = [
    ('POLICY_DB_PASSWORD="$(gen 32)"', "POLICY_DB_PASSWORD"),
    ("APPROVAL_SECRET=$(gen 64)", "APPROVAL_SECRET"),
    ('CLOUD_SECRET="$(gen 40)"', "CLOUD_ADMIN"),
    ('WARDRYX_ADMIN_SECRET="$(gen 40)"', "WARDRYX_ADMIN"),
    ('WARDRYX_GATEWAY_SECRET="$(gen 40)"', "WARDRYX_GATEWAY"),
    ('add_env_default GATEWAY_ADMIN "$(gen 40)"', "GATEWAY_ADMIN"),
    ('add_env_default GATEWAY_DECLASSIFY_KEY "$(gen 40)"', "GATEWAY_DECLASSIFY_KEY"),
    ('add_env_default SCOPYX_KEYS "$(gen 40)=', "SCOPYX_KEYS"),
    ('add_env_default TYPRYX_KEYS "$(gen 40)=', "TYPRYX_KEYS"),
    ('add_env_default TOKENFUSE_MCP_KEYS "$(gen 40):', "TOKENFUSE_MCP_KEYS"),
    ('add_env_default VOUCHRYX_REVOKE_KEYS "$(gen 40)"', "VOUCHRYX_REVOKE_KEYS"),
    ('add_env_default CONSOLE_REVOKE_KEY "$(gen 40)"', "CONSOLE_REVOKE_KEY"),
    ('add_env_default CLOSURE_SECRET "$(gen 48)"', "CLOSURE_SECRET"),
    ("mint_env_secret GENARYX_COPILOT_FUSE_KEY", "GENARYX_COPILOT_FUSE_KEY"),
    ("mint_env_secret GATEWAY_AGENT_KEY", "GATEWAY_AGENT_KEY"),
    ("mint_env_secret GATEWAY_DRILLS_KEY", "GATEWAY_DRILLS_KEY"),
    ("mint_env_secret GATEWAY_COSTCREW_KEY", "GATEWAY_COSTCREW_KEY"),
    ("mint_env_secret GATEWAY_BROKER_KEY", "GATEWAY_BROKER_KEY"),
    ('      s="$(gen 40)"', "GATEWAY_AGENT_KEYS"),
    ("printf '%s' \"$(gen 40)\" >\"$f.tmp\"", "AGENT_ENROLMENT"),
    ('        broker="$(gen 40)"', "GATEWAY_BROKER_KEY"),
    ("printf '%s' \"$(gen 48)\" >\"$tmp\"", "RECORD_SEAL_KEY"),
    ('head -c 32 /dev/urandom | od -An -v -tx1', "CUSTODY_ROOT"),
    ('openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$tmp"', "APPROVER_KEY"),
    ("preview-key --out /out/preview.key 2>/dev/null | head -1)\" || recipient", "PREVIEW_KEY"),
    ("keygen -out /out/signing", "VOUCHRYX_FILE_KEY"),
    ("keygen -out /out/idp", "DEMO_ISSUER_KEY"),
    ("{ gen 28; printf", "CONSOLE_LOGIN"),
    ("genaryx-web issue-device --no-color", "FIRST_DEVICE"),
    ("keyryx_root_key \"$kdir/witness-root.key\"", "WITNESS_ROOT"),
    ("ecparam -name prime256v1 -genkey -noout -out \"$tmp/key.pem\"", "-"),          # thrown away with its directory
    ('identity_env_set "$1" "$(gen 40)"', "-"),                                       # mint_env_secret itself
    ("$(gen \"$n\")", "-"),                                                           # the rotation's own new value
    ("-out \"$new/approver.pem\"", "-"),                                              # the same, the approver key
    ("preview-key --out /out/preview.key 2>/dev/null | head -1)\" || got", "-"),      # the same, the preview pair
    ('head -c 4096 /dev/urandom', "-"),                                               # gen itself
]
TWICE = {'[ -n "$secret" ] || secret="$(gen 40)"': ("SCOPYX_KEYS", "DRILLS_BROKER_KEY")}
MAKES = re.compile(r"\bgen [0-9\"$]|\bopenssl (?:genpkey|genrsa|ecparam|rand|req)\b|/dev/u?random|preview-key --out|\bkeygen\b.*-out|issue-device --no-color|^\s*mint_env_secret [A-Z]|^\s*keyryx_root_key \"")
table = re.search(r"^SECRETS_TABLE='(.*?)'$", src, re.M | re.S)
if not table:
    print("FAIL: install.sh has no SECRETS_TABLE, so no secret it makes has a rotation class:")
rows = {}
for line in table.group(1).split("\n") if table else []:
    f = line.split("|")
    if len(f) != 4 or not re.fullmatch(r"[A-Z_]+", f[0]):
        bad.append(f"the row {line!r} of SECRETS_TABLE is not NAME|CLASS|lines of .env|file")
        continue
    if f[0] in rows:
        bad.append(f"{f[0]} has two rows")
    rows[f[0]] = f
seen, made = {}, 0
for n, line in enumerate(src.split("\n"), 1):
    # What comes after die, note or echo is a message, which can name the command that makes a key.
    code = re.split(r"\b(?:die|note|echo) \"", line.split(" #")[0])[0]
    if line.lstrip().startswith("#") or not MAKES.search(code):
        continue
    if 'keyryx_root_key "$kdir/root.key"' in code:
        continue  # the first of the two calls; the function's own line stands for it
    made += 1
    names = [name for text, name in SITES if text in line]
    for text, both in TWICE.items():
        if text in line:
            names = [both[min(seen.get(text, 0), 1)]]
            seen[text] = seen.get(text, 0) + 1
    for text, _ in SITES:
        if text in line:
            seen[text] = seen.get(text, 0) + 1
    if not names:
        bad.append(f"install.sh:{n} makes a secret that no row of SECRETS_TABLE is for: {line.strip()[:110]}")
    for name in names:
        if name != "-" and name not in rows:
            bad.append(f"install.sh:{n} makes {name}, which has no rotation class (no row in SECRETS_TABLE)")
if made < 20:
    bad.append(f"only {made} lines that make a secret were found, so this measured nothing")
for text, name in SITES + [(t, "both") for t in TWICE]:
    if table and not seen.get(text):
        bad.append(f"the site of {name} is gone from install.sh ({text[:60]}): correct the list in this gate")
advice = re.search(r"^secrets_advice\(\) \{.*?^\}$", src, re.M | re.S)
told = set()
for l in (advice.group(0).split("\n") if advice else []):
    m = re.match(r"\s+([A-Z_|]+)\)", l)
    if m:
        told |= set(m.group(1).split("|"))
for name, f in rows.items():
    if f[1] not in ("internal", "minted", "external", "custody"):
        bad.append(f"{name} has the class {f[1]!r}, and there are four: internal, minted, external, custody")
    if f[1] == "minted" and '"$1" 2)" = minted ]; then' not in (advice.group(0) if advice else ""):
        bad.append(f"{name} is external on a box with its own keys file, and secrets_advice does not say what to do about it")
    if f[1] == "external" and name not in told:
        bad.append(f"{name} can have its other end outside the box, and secrets_advice does not say what to do about it")
    if f[1] in ("internal", "minted", "custody") and not (f[2] or f[3]):
        bad.append(f"{name} is changed by the box, and its row names neither a line of .env nor a file")
if table:
    ignored = open(".gitignore").read().split("\n")
    for want in ("keyryx.retired-*/", "secrets.retired-*/", ".secrets-history*"):
        if want not in ignored:
            bad.append(f".gitignore does not name {want}, so a box's old keys could be committed from its directory")
    tree = re.search(r'^STACK_TREE_FILES="(.*)"$', src, re.M)
    if not tree or re.search(r"retired|history", tree.group(1)):
        bad.append("STACK_TREE_FILES is gone or copies the state of a box")
for b in bad:
    print("FAIL:", b)
if bad or not table:
    sys.exit(1)
print(f"OK: {made} lines of install.sh make a secret, each has one of {len(rows)} rows, and each row has a class and a way to change it")
PY
