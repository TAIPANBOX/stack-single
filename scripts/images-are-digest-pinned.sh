#!/usr/bin/env bash
#
# Enforces invariant 44 of CLAUDE.md, the part that can be read from text: every
# image reference this launcher runs is pinned by digest, in compose.yaml and in
# the places install.sh names an image itself.
#
# WHY
#
# A tag names a moving target. `ghcr.io/taipanbox/wardryx:v2.2.0` is whatever
# the registry holds under that name today, and a registry account that is
# compromised or a tag that is re-pushed changes what a box runs with no change
# in this repository. A digest names the bytes. The tag stays beside it, as a
# reader's clue and as the form every existing pin already uses, and docker
# pulls by the digest, not by the tag.
#
# WHAT THIS CHECKS
#
#   A. COMPOSE. Every `image:` line in compose.yaml, with its `${VAR:-...}`
#      default unwrapped, is `name:tag@sha256:<64 hex>` or, for a third-party
#      image, the same shape. A line with no digest, or a digest that is not a
#      full sha256, is reported by service line.
#   B. THE INSTALLER. Every `ghcr.io/taipanbox/...` reference in install.sh that
#      is not a comment carries a digest, and the digest is the one compose.yaml
#      runs for that same repository and tag. Two pins for one image that differ
#      is a box that starts one build and checks another.
#   C. WHAT THE INSTALLER RUNS. Every `docker run` in install.sh names its image
#      as a variable or by digest, never by tag: these calls run as root, some
#      with a volume of the box mounted and some with a credential on their
#      stdin. The one helper image is named once, as BUSYBOX_IMAGE, and is the
#      busybox compose.yaml runs.
#   D. WHAT THE REPOSITORY RUNS OR TELLS SOMEONE TO RUN. No script, workflow or
#      page under docs/ (dated evidence and release notes aside) names busybox by
#      tag alone, and a digest written there is compose.yaml's.
#
# WHAT IT DOES NOT CHECK
#
# That the digest is signed. That is the other half of invariant 44, and
# scripts/images-are-verified.sh judges it. A pinned digest that nobody signed
# is still pinned, and this gate says only that.
#
# AND IT REFUSES TO REPORT OK ON NOTHING
#
# No image line in compose.yaml, or no compose.yaml, is reported and fails: a
# gate that found nothing to judge has not judged anything.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

python3 - <<'PY'
import re
import subprocess
import sys

problems = []
DIGEST = re.compile(r"^[a-z0-9][a-z0-9._/-]*:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}$")

try:
    compose = open("compose.yaml").read()
except OSError:
    print("FAIL: compose.yaml is not there, so this gate measured NOTHING.")
    sys.exit(1)

images = []  # (line, reference)
for n, line in enumerate(compose.split("\n"), 1):
    m = re.match(r"^\s+image:\s+(\S+)\s*$", line)
    if not m:
        continue
    value = m.group(1)
    unwrapped = re.match(r"^\$\{[A-Z_]+:-(.+)\}$", value)
    images.append((n, unwrapped.group(1) if unwrapped else value))

if not images:
    print("FAIL: compose.yaml has no image: line, so this gate measured NOTHING.")
    sys.exit(1)

for n, ref in images:
    if not DIGEST.match(ref):
        problems.append(f"compose.yaml:{n}: {ref} is not pinned by a full sha256 digest")

# The digests compose runs, by repository and tag, for the installer check below.
pinned = {}
for _, ref in images:
    m = re.match(r"^([a-z0-9][a-z0-9._/-]*:[A-Za-z0-9._-]+)@(sha256:[0-9a-f]{64})$", ref)
    if m:
        pinned[m.group(1)] = m.group(2)

try:
    install = open("install.sh").read().split("\n")
except OSError:
    print("FAIL: install.sh is not there, so this gate measured NOTHING about the installer.")
    sys.exit(1)

literals = 0
for n, line in enumerate(install, 1):
    if line.lstrip().startswith("#"):
        continue
    for m in re.finditer(r"ghcr\.io/taipanbox/[A-Za-z0-9._/-]+:[A-Za-z0-9._-]+(@sha256:[0-9a-f]+)?", line):
        literals += 1
        ref = m.group(0)
        name_tag = ref.split("@", 1)[0]
        if "@sha256:" not in ref:
            problems.append(f"install.sh:{n}: {name_tag} is named by tag only")
            continue
        if not re.fullmatch(r"sha256:[0-9a-f]{64}", ref.split("@", 1)[1]):
            problems.append(f"install.sh:{n}: the digest of {name_tag} is not a full sha256")
            continue
        want = pinned.get(name_tag)
        if want is None:
            problems.append(f"install.sh:{n}: {name_tag} is not one compose.yaml runs, so the two pins can disagree")
        elif want != ref.split("@", 1)[1]:
            problems.append(f"install.sh:{n}: {name_tag} is pinned to a digest compose.yaml does not run")

# ---- C. every `docker run` in install.sh ------------------------------------------
TAKES = {"-v", "-e", "-w", "-u", "-p", "-l", "--volume", "--env", "--network", "--name", "--user", "--group-add",
         "--entrypoint", "--security-opt", "--label", "--mount", "--cap-add", "--cap-drop", "--tmpfs", "--memory",
         "--pids-limit", "--workdir", "--network-alias", "--env-file", "--pull"}


def words(text):
    """Shell words of text, quotes kept off, a quoted part never split."""
    out, cur, q, i = [], None, "", 0
    while i < len(text):
        c = text[i]
        if q:
            if c == q:
                q = ""
            elif c == "\\" and q == '"':
                cur += text[i + 1:i + 2]
                i += 1
            else:
                cur += c
        elif c in "\"'":
            q, cur = c, cur or ""
        elif c in " \t\n":
            if cur is not None:
                out.append(cur)
            cur = None
        elif c == "\\" and text[i + 1:i + 2] == "\n":
            i += 1
        else:
            cur = (cur or "") + c
        i += 1
    if cur is not None:
        out.append(cur)
    return out


body = "\n".join("" if l.lstrip().startswith("#") else l for l in install)
runs = 0
for m in re.finditer(r"docker run (?=-)", body):
    n = body.count("\n", 0, m.start()) + 1
    if re.search(r"Check: $", body[:m.start()]):
        continue  # a command printed for a person, with a placeholder for the image
    # Inside a check's own double quotes the variable stands between escaped ones.
    rest = words(re.sub(r'\\"(\\\$\{?\w+\}?)\\"', r"\1", body[m.end():m.end() + 1500]))
    k = 0
    while k < len(rest) and (rest[k].startswith("-") or rest[k] == "${groups[@]}"):
        k += 2 if rest[k] in TAKES else 1
    image = rest[k] if k < len(rest) else ""
    runs += 1
    if not (re.match(r"^\\?\$\{?[A-Za-z0-9_]+\}?$", image) or DIGEST.match(image)):
        problems.append(f"install.sh:{n}: docker run names its image as {image or 'nothing'}, not by digest")
if runs < 10:
    problems.append(f"install.sh: only {runs} docker run(s) were read, so what the installer runs was not measured")

busy = {ref for _, ref in images if ref.startswith("busybox:")}
named = [l.split("=", 1)[1].strip("\"'") for l in install if l.startswith("BUSYBOX_IMAGE=")]
if len(busy) != 1:
    problems.append(f"compose.yaml names {len(busy)} busybox images, and the helper image is one")
if len(named) != 1:
    problems.append(f"install.sh sets BUSYBOX_IMAGE {len(named)} time(s), and the helper image is named in one place")
elif named[0] not in busy:
    problems.append(f"install.sh: BUSYBOX_IMAGE is {named[0]}, which compose.yaml does not run")

# ---- D. the rest of the repository ------------------------------------------------
read = 0
for path in subprocess.run(["git", "ls-files", "-z", "scripts", ".github", "docs", "README.md", "install.sh"],
                           capture_output=True, text=True, check=True).stdout.split("\0"):
    if not path or path.startswith(("docs/evidence/", "docs/releases/")):
        continue
    if path in ("scripts/gates-have-teeth.sh", "scripts/images-are-digest-pinned.sh"):
        continue  # the first plants faults, the second is this text
    read += 1
    for n, line in enumerate(open(path, errors="replace"), 1):
        if path.startswith("scripts/") and "docker run" not in line:
            continue  # a stub's answer, not an image this repository runs
        for ref in re.findall(r"\bbusybox:[A-Za-z0-9._-]+(?:@sha256:[0-9a-f]+)?", line):
            if "@sha256:" not in ref:
                problems.append(f"{path}:{n}: busybox is named by tag only")
            elif re.fullmatch(r".*@sha256:[0-9a-f]{64}", ref) and ref not in busy:
                problems.append(f"{path}:{n}: busybox is pinned to a digest compose.yaml does not run")
if read < 20:
    problems.append(f"only {read} file(s) of the repository were read, so what they run was not measured")

if problems:
    for p in problems:
        print("FAIL: " + p)
    print()
    print(f"{len(problems)} problem(s). See CLAUDE.md invariant 44.")
    sys.exit(1)

print(f"OK: all {len(images)} image reference(s) in compose.yaml are pinned by digest, and the "
      f"{literals} ghcr.io/taipanbox reference(s) install.sh names match the digest compose runs; its {runs} docker run(s) "
      f"name no image by tag, and nothing in {read} files names busybox but by that digest.")
PY
