# Installing: the network, compose profiles and images

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## What the install needs from the network

The installer runs as root on a Debian or Ubuntu box you own (v1.15.0 was installed on a fresh Ubuntu 26.04.1 VM on 2026-11-27: 5 min 12 s with the cosign check, 70 checks ok, 0 failed; the output is in `TAIPANBOX/stack-k8s` under `cloud/aws/evidence/aws-run-2026-11-27/`). Outbound HTTPS is
needed to these hosts. A step that cannot reach one stops there, and the message
names the host and what cosign or curl reported.

| Host | What it is for | When |
|---|---|---|
| `github.com`, `release-assets.githubusercontent.com` | the pinned cosign v3.1.3 binary. github.com redirects the file to the release-assets host, so both are needed | each install and re-run, until the binary in `/opt/agent-stack/bin/cosign` matches its pinned SHA-256 |
| `tuf-repo-cdn.sigstore.dev` | the Sigstore trust root that cosign checks each signature against | before each signature check |
| `ghcr.io` (and the blob host it redirects to) | the image manifests, the signatures, and the pulls | as before this release |
| `github.com`, `release-assets.githubusercontent.com` (a piped install) | the latest release's tarball and its signature bundle; with `INSTALL_FROM_MAIN=1`, main's tarball from `codeload.github.com` | once per piped install. A clone fetches none of it |
| `api.ipify.org` | the box's public address, taken only when the answer is one address | no longer `raw.githubusercontent.com`: a piped install reads nothing from `main` |

Checked on 2026-10-19 with cosign v3.1.3: a signature check does not contact the
Rekor transparency log or Fulcio, because the inclusion proof travels with the
signature. Blocking either host did not stop the check. Blocking the trust root
host or the registry did.

`BUILD_FROM_SOURCE=1` builds the planes locally, and needs the same hosts. The planes it does
not build (vouchryx and keyryx among them) run as published, and the console's build starts
from engine images on `ghcr.io`. Each of those is held to its own repository's signature
first, so this path fetches cosign too.

## Your own files go in the stack's directory

An install from a checkout copies the files of the release to the stack's directory (`/opt/agent-stack`) and
nothing else. `.env`, `compose.override.yaml`, `environments/`, `guests.txt`, `guest-callbacks.txt` and `policy.yaml` are
yours: put them in the stack's directory. One that lies in the checkout and differs from the box's, or is missing
there, is named in a line and is not copied. Up to 1.24.0 it was copied.

## Compose profiles: what a re-run does to each one

Every profile in `compose.yaml` is one of two kinds, and the installer treats each by its own rule. The
two lists are one table in `install.sh` (`PROFILES_INSTALLED` and `PROFILES_OPERATOR`).

- **Installer-managed** (`record`, `typed`, `typed-risk-signal`, `delegation`, `openai-door`, `slo-signal`, `peer-sync`,
  `routines`): this installer
  starts them from its own flags. A run that turns one off stops and removes its containers, by name.
- **Operator-started** (`egress`, `egress-browser`, `finops`, `manual`, `crew`): you start them with
  `docker compose --profile P up -d`, and the installer never removes them. A running container of one is
  started again at this run's pinned image, so an upgrade leaves no old image behind. A stopped one stays
  stopped. The closing report lists each one it kept, with its image.

A profile in `compose.yaml` that is in neither list, or in both, is refused by the gate
`scripts/profiles-off-are-removed.sh`, so a new profile cannot fall through either rule.

## Images: pinned by digest, and ours checked before they start

Every image the stack runs is pinned to the digest of the bytes it names. The
tag stays beside it for reading. A tag can be moved by whoever controls the
registry; a digest cannot, so a box running `wardryx:v2.7.0@sha256:91dc...` runs
that build and nothing else.

The images this project publishes (`ghcr.io/taipanbox/...`) are also signed,
keyless, by the release workflow that built them, and carry a provenance
attestation. Before the installer pulls one of them it checks that signature
against the release workflow of that image's own repository, on a version tag: a
gateway image signed by another TAIPANBOX repository is refused. An image with no
known signer is refused too. The images of the profiles this run does not start are
checked and not pulled, so a profile you start later pulls bytes that were checked.
The installer fetches a pinned cosign release,
checks its SHA-256 before anything can run it, and refuses to start the stack
if one of our images does not verify. The refusal names the image and stops
before anything is pulled further or started.

An image you name yourself in `.env` or `compose.override.yaml`:

- one of ours needs its digest (`ghcr.io/taipanbox/<name>:<tag>@sha256:...`). A tag alone
  is refused, because a tag can move after the check;
- one from another organisation on `ghcr.io` is refused, on the box or not, because no
  signer is known for it. Give it a name of your own (`docker tag`) if you mean to run it;
- one from another registry, or with a name of your own, runs only when it is on the box
  already. Build it there, or `docker pull` it yourself first. The installer never pulls
  it, and says that its signature is not checked;
- `stack/<name>:dev`, the name earlier versions gave a local build, is refused however the
  line is written, because it is also a name on Docker Hub.

What this does not do:

- Third-party images (`busybox`, `postgres`) are pinned by digest but are not
  signature-checked. Nothing here verifies who published them.
- `BUILD_FROM_SOURCE=1` builds the planes on your own box. Nothing built that way
  is signed. The published images beside it, and those a build starts from, are checked like
  any other. It is your choice to make, and the installer says so. In `.env`
  such an image is named `stack.invalid/<name>:dev`, a name no registry can answer for,
  so a build that is missing fails to start and is never fetched from Docker Hub. The
  installer records the id of each image it builds, and a later run keeps only those. An image under such a name with another id stops the install. A line
  that names any other build is dropped, and the pinned image is checked and used. Versions
  before 1.24.0 kept no record, so on such a box run `BUILD_FROM_SOURCE=1` again if you want
  your own build. The older images stay on the box, unused.
- A digest says which bytes a box runs. It does not say those bytes are safe.
  The signature says which release workflow built them.
- A `*_IMAGE` line in `.env` replaces a pin for that service, and a pin in
  `compose.yaml` is then not what the box runs. `./install.sh status` shows every such
  line as an override, beside what `compose.yaml` pins (see "The drift check").

To move a pin, change the tag and its digest together in `compose.yaml` and in
`components.json`, and in the one place `install.sh` names the same image.
`scripts/images-are-digest-pinned.sh` refuses a pair that disagrees.
