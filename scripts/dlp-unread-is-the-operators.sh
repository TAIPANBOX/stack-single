#!/usr/bin/env bash
# CLAUDE.md invariant 108: what happens to a file that no scanner reads (a PDF, an office document, an archive, a sound, a
# film) is tokenfuse's default until an operator chooses, and one choice holds at every gateway and across upgrades.
#
# WHAT IT HOLDS
#
#   A. every gateway in compose.yaml (the tokenfuse image and the bare binary as its command) sets
#      TOKENFUSE_DLP_UNREAD: ${TOKENFUSE_DLP_UNREAD:-pictures}, tokenfuse's own default, and runs tokenfuse v1.43.0 or
#      later: an older one passes over the variable without a word. A literal could not be moved by the operator.
#   B. the block `# dlp-unread: begin` .. `end` of install.sh, lifted out and run in a scratch STACK_DIR. Nothing set writes
#      nothing. pictures, refuse and note are written, a later word replaces the earlier line, a run that says nothing keeps
#      it, and each run says what happens to a file. Any other word is refused before .env is touched, by name and never
#      echoed, in the environment and in .env alike.
#      .env is read as compose reads it: `export`, blanks in front, quotes, and the last line of the name.
#      An image that does not read the word, by what it prints at start, stops a run that says refuse and is named once
#      otherwise. No other line of install.sh names the variable.
#   C. the word is judged before the first package is installed, and written once .env is there. The name is one install.sh
#      reads from .env. A first install mints its client keys before it asks the image, so the image is asked there too.
#
# It refuses to report OK when it measured nothing: no gateway, no block.
#
# Scenarios: features/an-operator-chooses-what-happens-to-files-nobody-reads.feature. Teeth: scripts/gates-have-teeth.sh,
# "dlp-unread: ...".
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 - <<'PY'
import os, re, subprocess, sys, tempfile

VAR = "TOKENFUSE_DLP_UNREAD"
bad = []

# --- A
services, section, current = {}, None, None
for line in open("compose.yaml").read().split("\n"):
    if re.match(r"^[a-z][\w-]*:", line):
        section, current = line.split(":")[0], None
    m = re.match(r"^  ([a-z0-9-]+):\s*$", line)
    if m and section == "services":
        current = services.setdefault(m.group(1), [])
    elif section == "services" and current is not None and not line.lstrip().startswith("#"):
        current.append(line)
gateways = []
for name, lines in sorted(services.items()):
    text = "\n".join(lines)
    image = re.search(r"(?m)^\s*image:\s*.*ghcr\.io/taipanbox/tokenfuse:v(\d+)\.(\d+)\.(\d+)", text)
    if not image or not re.search(r'(?m)^\s*command:\s*\["/usr/local/bin/tokenfuse"\]\s*$', text):
        continue
    gateways.append(name)
    got = re.findall(r"(?m)^\s*" + VAR + r":\s*(.+?)\s*$", text)
    if got != ["${%s:-pictures}" % VAR]:
        bad.append(f"{name} sets {VAR} to {got or 'nothing'}, not to the one word of .env with tokenfuse's default, pictures")
    if tuple(map(int, image.groups())) < (1, 43, 0):
        bad.append(f"{name} runs a tokenfuse before v1.43.0, which passes over {VAR} without a word")
if not gateways:
    print("FAIL: no gateway in compose.yaml, so this measured NOTHING. See CLAUDE.md invariant 108.")
    sys.exit(1)

# --- B
text = open("install.sh").read()
block = re.search(r"(?ms)^# dlp-unread: begin$.*?^# dlp-unread: end$", text)
if not block:
    print("FAIL: install.sh has no '# dlp-unread: begin' .. 'end' block, so this measured NOTHING of the installer. See CLAUDE.md invariant 108.")
    sys.exit(1)
reader = re.search(r"(?ms)^# env-read: begin$.*?^# env-read: end$", text)
if not reader:
    print("FAIL: install.sh has no '# env-read:' block, so nothing reads the word from .env and this measured NOTHING of the installer. See CLAUDE.md invariant 108.")
    sys.exit(1)
work = tempfile.TemporaryDirectory(prefix="dlp-unread-")
KEEP = "SENTINEL=1\n"


def run(word=None, env=KEEP):
    path = os.path.join(work.name, ".env")
    if env is None:
        if os.path.exists(path):
            os.remove(path)
    else:
        open(path, "w", newline="").write(env)
    e = {"PATH": os.environ["PATH"], "STACK_DIR": work.name, "HOME": work.name}
    if word is not None:
        e[VAR] = word
    r = subprocess.run(["bash", "-c", 'set -euo pipefail\nnote() { printf "note: %s\\n" "$*"; }\ndie() { printf "die: %s\\n" "$*"; exit 1; }\n'
                        + reader.group(0) + "\n" + block.group(0) + '\ndlp_unread_resolve\n[ -f "$STACK_DIR/.env" ] || echo SENTINEL=1 >"$STACK_DIR/.env"\ndlp_unread_apply\n'],
                       env=e, capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr, open(path, newline="").read() if os.path.exists(path) else None


SAYS = {"pictures": "are refused, pictures go on", "refuse": "pictures too", "note": "go on unread"}
for word in (None, ""):
    for env in (KEEP, None):
        rc, out, after = run(word, env)
        if rc or after != KEEP or SAYS["pictures"] not in out:
            bad.append("nothing is set, and .env is changed or the run does not say what holds: " + out.strip()[:200])
for w, says in SAYS.items():
    for env in (KEEP, None, KEEP + f"{VAR}=refuse\n", f"{VAR}='note'\n" + KEEP):
        rc, out, after = run(w, env)
        if rc or sorted(after.split()) != sorted([KEEP.strip(), f"{VAR}={w}"]) or says not in out:
            bad.append(f"{w} does not reach .env as the one line of its name, or the run says something else: {out.strip()[:200]}")
    other = "refuse" if w != "refuse" else "note"
    for line in (f"{VAR}={w}\n", f"{VAR}='{w}'\n", f'{VAR}="{w}"\n', f"{VAR}={w}\r\n", f"export {VAR}={w}\n", f"  {VAR}={w}\n", f"\texport  {VAR}='{w}'\n",
                 f"{VAR}={other}\nexport {VAR}={w}\n"):
        rc, out, after = run(None, KEEP + line)
        if rc or after != KEEP + line or says not in out:
            bad.append(f"a run that says nothing does not keep {w} as compose reads it from {line!r}, or does not say so: {out.strip()[:200]}")
        rc, out, after = run(other, KEEP + line)
        if rc or after != KEEP + f"{VAR}={other}\n":
            bad.append(f"{other} does not replace {line!r}, so compose reads two lines: {out.strip()[:200]}")
for w in ("Note", "notes", "off", "shadow", " note", "note ", "pictures,refuse", "1", "$(touch x)", "note;touch x", "note\nA=1"):
    rc, out, after = run(w)
    if rc == 0 or after != KEEP:
        bad.append(f"the word {w!r} is taken, and tokenfuse does not start on it or reads it as another")
    elif not all(x in out for x in (VAR, "pictures", "refuse", "note", "Nothing was installed")):
        bad.append(f"the word {w!r} is refused without the name, the three words and that nothing was installed: {out.strip()[:200]}")
    elif w in ("notes", "shadow", "$(touch x)", "note;touch x") and w in out:
        bad.append("the refusal echoes the value")
    if "\n" not in w and w.strip() == w:
      for front in ("", "export ", "  "):
        env = KEEP + f"{front}{VAR}={w}\n"
        for given in (None, "note"):
            rc, out, after = run(given, env)
            if given is None and (rc == 0 or after != env or VAR not in out):
                bad.append(f"the word {w!r} left in .env is taken, and the gateway would not start: {out.strip()[:200]}")
            if given and (rc or after.split("\n").count(f"{VAR}=note") != 1 or env[len(KEEP):] in after):
                bad.append(f"a good word does not replace {w!r} in .env: {out.strip()[:200]}")


# The image is asked by install.sh's own identity_check, with a docker that says what $LOGS holds. It asks a box
# that holds client keys, and a first install holds them by then (section C).
lift = [reader] + [re.search(p, text) for p in (r"(?ms)^# identity-files: begin$.*?^# identity-files: end$",)]
START = "tokenfuse gateway listening serving one door /v1/messages client auth: ON (1 key(s))\n"
READS = "INFO tokenfuse: documents that no scanner reads dlp_unread=%s\n"   # crates/gateway/src/main.rs; the real image: scripts/identity-files-are-checked.sh


def image(word, logs, keys):
    open(os.path.join(work.name, ".env"), "w").write(KEEP + keys)
    r = subprocess.run(["bash", "-c", 'set -euo pipefail\nnote() { printf "note: %s\\n" "$*"; }\ndie() { printf "die: %s\\n" "$*"; exit 9; }\nsleep() { :; }\n'
                        'docker() { case "$1" in logs) printf "%s" "$LOGS" ;; run) echo ran >>"$STACK_DIR/ran" ;; esac; }\n'
                        + "\n".join(m.group(0) for m in lift) + "\n" + block.group(0)
                        + '\nDLP_UNREAD_NOW="$1"; identity_door main; identity_check img:old; identity_check img:old\n', "_", word],
                       env={"PATH": os.environ["PATH"], "STACK_DIR": work.name, "LOGS": logs}, capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


if not all(lift):
    bad.append("install.sh has no identity_env_get or no identity-files block, so this measured NOTHING of the image")
else:
    keys = "GATEWAY_CLIENT_KEYS='aaaaaaaaaaaaaaaaaaaaaaaa:k'\n"
    for w in ("", *SAYS):
        rc, out = image(w, READS % "Pictures" + START, keys)
        if rc or out:
            bad.append(f"an image that reads the word is not taken with {w or 'no word'}: {out.strip()[:200]}")
        rc, out = image(w, START, keys)
        if w == "refuse":
            if rc == 0 or "does not read TOKENFUSE_DLP_UNREAD" not in out:
                bad.append(f"an image from before the setting is taken with refuse: {out.strip()[:200]}")
        elif rc or out.count("img:old") != 1 or "lets every file go on" not in out:
            bad.append(f"an image from before the setting is taken with {w or 'no word'}, and the run does not say once that files go on: {out.strip()[:200]}")

# --- C
code = [l.strip() for l in text.split("\n")]


def at(line):
    return code.index(line) if line in code else -1


apt = next((i for i, l in enumerate(code) if l.startswith("apt-get ")), len(code))
if not 0 <= at("dlp_unread_resolve") < apt:
    bad.append("install.sh does not judge the word before the first package is installed")
if at("dlp_unread_apply") < apt:
    bad.append("install.sh never writes the word, so what the operator said is dropped")
if not 0 <= at("mint_prepare") < at('identity_check "$IDENTITY_IMAGE"'):
    bad.append("a first install has no client key when the gateway image is asked, so the image is not asked about the word")
outside = text.replace(block.group(0), "")
for line in outside.split("\n"):
    if VAR in line and not line.lstrip().startswith("#") and not re.match(r"\s*die \"", line) and not re.match(r"[A-Z_0-9 ]+$", line):
        bad.append(f"install.sh names {VAR} outside its block, where nothing holds what it writes: {line.strip()[:120]}")
names = re.search(r'(?ms)^ENV_SETTINGS="\n(.*?)^"', text)
if not names or VAR not in names.group(1).split():
    bad.append(f"{VAR} is not a name install.sh reads from .env (ENV_SETTINGS)")

bad = list(dict.fromkeys(bad))
for b in bad:
    print("FAIL: " + b)
if bad:
    print(f"{len(bad)} problem(s). See CLAUDE.md invariant 108.")
    sys.exit(1)
print(f"OK: {', '.join(gateways)} take one word for the files no scanner reads, tokenfuse's default until the operator gives one, kept by a run that says nothing.")
PY
