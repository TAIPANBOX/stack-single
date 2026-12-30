# The agent stack on one machine

One command puts the whole governed stack on a box you own, ready for agents
that live somewhere else entirely.

```bash
curl -fsSL https://github.com/TAIPANBOX/stack-single/releases/latest/download/install.sh | bash
```

That installs the latest release, and only a tree that is provably that release:
the script fetches the release's tarball and its cosign bundle, and unpacks and
runs it only when the bundle checks against this repository's own release
workflow on that tag (see "What a piped install runs" below). Nothing comes from
`main` unless you ask for it by name.

<div align="center">

<img src="assets/diagram.svg" alt="The whole stack as compose services on one box, with the gateway published to loopback so opening it is a deliberate act. Two directions cross the boundary and they are not the same: an operator comes in through a tunnel the box issues their device, and the notifier dials out to a mail server on its own, needing none of the tunnel" width="960">

</div>

It comes up closed. The gateway is published to the host's **loopback**, so a
box that just ran an install script does not acquire an internet-facing
enforcement plane because nobody typed anything. Opening it to the agents you
actually have is one word:

```bash
GATEWAY_BIND=0.0.0.0 ./install.sh
```

Then point an agent at the gateway. Wherever that agent runs, in EKS, in a CI
job, on a laptop, its calls are metered, budgeted and policy-checked:

```bash
ANTHROPIC_BASE_URL=http://<your box>:4100
```

Every call carries a client key. The gateway does not answer a caller without
one, and the installer mints a key for your agent when you bring none: it is in
`/opt/agent-stack/agent-key`, and each call sends it as `x-fuse-key`, with
`agent://local/agents/operator` as `x-fuse-agent-id`. Each other agent gets a key of
its own with `AGENT_NAMES` (see "Client keys and the identity map" below).

On a box that is already installed, edit `GATEWAY_BIND` in
`/opt/agent-stack/.env` and `docker compose up -d`. Re-running the installer
will NOT widen it: `.env` is left alone once it exists, which is the same
property that stops a re-run rotating your credentials.

## What a piped install runs

A piped install (`curl ... | bash`, so there is no tree beside the script) runs
one tree, the latest release's, and checks it before it unpacks a byte of it. It
asks `github.com/TAIPANBOX/stack-single/releases/latest` which tag that is,
fetches that release's `stack-single.tar.gz` and `stack-single.tar.gz.sigstore.json`,
and runs `cosign verify-blob` (the pinned cosign the image checks use) with the
exact identity
`https://github.com/TAIPANBOX/stack-single/.github/workflows/release.yml@refs/tags/<that tag>`
and GitHub's OIDC issuer. Only then does it unpack the tarball, check that its
`install.sh` is that version, and hand over to it. Any failure on the way (no
bundle, a signature that does not check, a tree of another version, a path that
climbs out of the tarball) stops the run with the box as it was. The release
workflow (`.github/workflows/release.yml`) is what signs the tarball, on the tag,
when the tag is pushed, into a draft release; a person publishes each release, so
nothing becomes the latest without that step.

- `STACK_TAG=vX.Y.Z` installs that release instead, checked the same way, and the
  rollback index still refuses one below the box's ("Going backwards by mistake").
- `INSTALL_FROM_MAIN=1` installs the main branch's tree. It is unsigned and
  nothing checks it; the run says so, and the install journal records the tree as
  `main-unsigned`. It is never a fallback: a release that fails its check stops
  the run and does not reach for `main`.
- `STACK_RELEASE_BASE` points the fetch at a mirror of the releases. It changes
  where the bytes come from, never whose signature they need.
- If the download itself fails, `curl -f` prints its error and bash is handed an
  empty script, which installs nothing and ends 0. To stop at a failed download
  instead, fetch it to a file first:
  `curl -fsSL https://github.com/TAIPANBOX/stack-single/releases/latest/download/install.sh -o install.sh && sudo bash install.sh`
  (a lone `install.sh` with no `compose.yaml` beside it is a piped install, and
  takes the signed release the same way).
- The bootstrap script itself is fetched over TLS and trusted on that alone, as
  any `curl | bash` is. To check it before it runs, take it from the release with
  the tree and its bundle, and check the tree's signature yourself first (the
  bootstrap is the tree's own `install.sh`, so comparing the two shows it is the
  signed one):

  ```bash
  tag=$(curl -fsSI -o /dev/null -w '%{redirect_url}' https://github.com/TAIPANBOX/stack-single/releases/latest); tag=${tag##*/}
  for f in install.sh stack-single.tar.gz stack-single.tar.gz.sigstore.json; do curl -fsSLO "https://github.com/TAIPANBOX/stack-single/releases/download/$tag/$f"; done
  cosign verify-blob --bundle stack-single.tar.gz.sigstore.json \
    --certificate-identity "https://github.com/TAIPANBOX/stack-single/.github/workflows/release.yml@refs/tags/$tag" \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com stack-single.tar.gz
  tar -xzOf stack-single.tar.gz stack-single/install.sh | cmp - install.sh && sudo bash install.sh
  ```

From a clone (`./install.sh`) none of this runs: the tree
you cloned is the one you chose.

## What the install needs from the network

Outbound HTTPS to GitHub, the Sigstore trust root and `ghcr.io`, among others; a
step that cannot reach one stops there and names the host. A download that is cut
or a signature check that could not finish is tried again a few times first; a
file that is not there, or a signature that does not check, is refused. The table of hosts is
in [docs/install.md](docs/install.md#what-the-install-needs-from-the-network).

## Checking an installed box again: `./install.sh status`

```bash
STACK_DIR=/opt/agent-stack ./install.sh status
```

It runs the install's own checks against the stack that is already up, and a
drift check of what runs against the pins, and changes nothing. Exit 0 is all
passed, 1 is a failed check or a difference, 2 is could not measure. See
[docs/status-command.md](docs/status-command.md).

## Changing a key: `./install.sh keys`

```bash
STACK_DIR=/opt/agent-stack ./install.sh keys list
STACK_DIR=/opt/agent-stack ./install.sh keys rotate trailryx-root --why 'the yearly change'
```

`keys rotate` and `keys revoke` change a key Keyryx custody holds, move this box's pins to
the key that signs now, restart the planes that hold it and check each. A change that stops
half way is finished by `keys resume`. See [docs/keyryx.md](docs/keyryx.md).

## Changing a secret, and after a compromise: `./install.sh secrets`

```bash
STACK_DIR=/opt/agent-stack ./install.sh secrets list
STACK_DIR=/opt/agent-stack ./install.sh secrets rotate --class internal --why 'a backup was read'
STACK_DIR=/opt/agent-stack ./install.sh keys rekey --why 'the key directory was in it'
```

`secrets rotate` changes both ends of every secret that lives on this box and shows each plane the old value, which it
must refuse. `keys rekey` starts custody and its witness from new roots and moves the old ones aside. Both are finished
by `secrets resume`. Which one to use, and what is left to do by hand, is in
[docs/after-a-compromise.md](docs/after-a-compromise.md).

## Going backwards by mistake: the install journal and the rollback index

Every run is written to a journal on the box, and a tree below the box's rollback
index is refused before anything changes. It is a guard against mistakes, not
protection against an attacker. What it covers, and the way through, is in
[docs/rollback.md](docs/rollback.md).

## Back up .env

`/opt/agent-stack/.env` (mode 0600) holds every secret this box has: the policy
database's password, the planes' keys, the gateway's client keys and the
console's. It is the one file to back up, and to keep off the box, because the
volumes cannot be used without it: the policy database (`agent-stack_pgdata`)
knows only the password it was created with. Copy it somewhere only you can read
after the first install and after any run that changes it:

```bash
sudo install -m 0600 /opt/agent-stack/.env ~/agent-stack.env.backup   # then move it off the box
```

What a re-run does without it: the installer finds no `.env`, asks Docker whether
this stack's volumes are already on the box, and if they are it stops before it
changes anything, names the volumes and asks for the file back. Restore it to
`/opt/agent-stack/.env` with mode 0600 and run again. `FRESH_ENV=1 ./install.sh`
is the way to say a new `.env` over those volumes is what you mean; the policy
database then keeps its old password, so reset it or remove `agent-stack_pgdata`
(and with it every policy and approval it held), or wardryx will not start. A box
whose Docker does not answer cannot be asked, and is refused the same way.

## Reaching the console: this box issues your device its own tunnel

The console is on loopback. You reach it over a WireGuard tunnel the box issues
your device: import the `.conf` that `install.sh` printed the path to, open
`https://<your CONSOLE_DOMAIN>`, sign in, and enrol a passkey. Kill, budget,
approval and device commands work only after that. The tunnel, a real name for
passkeys, the notifier's settings and what the console shows:
[docs/console.md](docs/console.md).

## What comes up

Ten containers and a one-shot `init-volumes`, on separate Docker networks: the
gateway, the money, policy and identity planes, the database, the console behind
Caddy and WireGuard, the notifier and the chain verifier, plus opt-in services.
By default the one port another machine can reach is WireGuard's `51820/udp`;
the gateway is on loopback unless `GATEWAY_BIND` says otherwise. The service
table, the networks and every gateway setting are in
[docs/what-comes-up.md](docs/what-comes-up.md). The
[appliance shape](docs/appliance.md) puts the box at your premises and the agents
in two clouds.

## What is guarded by default

### Client keys and the identity map (on by default)

The gateway answers no caller without a client key, and a key may speak only as
the agent ids the identity map binds it to. By default the gateway and the MCP
broker also require an agent token. Given no files, the installer mints both the
keys and the map. See
[docs/what-comes-up.md](docs/what-comes-up.md#client-keys-and-the-identity-map-on-by-default).

### The provider key and the run ceiling

The gateway holds your model provider's key (`ANTHROPIC_KEY_FILE`), so an agent
never needs it. One run is held to 5.00 USD unless `RUN_BUDGET_CEILING_USD` says
otherwise. The agent firewall runs in enforce, and personal data in prompts is
scanned in shadow. See
[docs/what-comes-up.md](docs/what-comes-up.md#the-most-one-run-can-be-allowed-to-spend).

### Holds, custody and the record

An agent whose error budget is spent waits for a person, and so does a tool call
that nothing grants. `./install.sh agent-allow` grants one. Keyryx holds the
signing keys, a witness reads the event record, and the record is sealed by
default. See [docs/holds-and-record.md](docs/holds-and-record.md) and
[docs/keyryx.md](docs/keyryx.md).

### Containers

Every service runs read-only, with all capabilities dropped, no new privileges,
limits on processes and memory, and not as root, unless a named line says why
not. See [docs/hardening.md](docs/hardening.md).

## Opt-in parts

### A second door on the OpenAI wire (opt-in, off by default)

`OPENAI_DOOR=1` runs a second gateway on port 4110 for agents that speak
`/v1/chat/completions`; `BEDROCK_DOOR=1` points it at Amazon Bedrock. See
[docs/what-comes-up.md](docs/what-comes-up.md#a-second-door-on-the-openai-wire-opt-in-off-by-default).

### How an agent reads the web

Opt-in. Through tokenfuse's MCP broker, with scopyx (`WITH_EGRESS=1`);
`WITH_BROWSER=1` adds a real browser.
**About the sandbox**, if the install says this host cannot run it, is in
[docs/what-comes-up.md](docs/what-comes-up.md#how-an-agent-reads-the-web-through-the-broker).

### Typed answers: choose where your data goes

`WITH_TYPED=1` turns on typed answers about whether a task was met. `TYPED_MODE`
is `jev`, `own-model` or `off`, and you pick it; the installer never picks for
you. The modes, the risk signal on tool calls, your own model and the training
log export command: [docs/typed-answers.md](docs/typed-answers.md).

### Delegation: a proved chain instead of a claimed one

`WITH_DELEGATION=1` turns it on, including a peer site's issuer. See
[docs/delegation.md](docs/delegation.md).

### The FinOps console and guests

[CostCrew](docs/costcrew.md) is a FinOps console you start yourself
(`docker compose --profile finops up -d costcrew`). A container of another project
can be let in through [the guests network](docs/guests-network.md).

## This is not the sandbox

[`stack-up`](https://github.com/TAIPANBOX/stack-up) is the local try: it binds
`127.0.0.1` on purpose, needs Rust, Go and Node on your machine, and stops when
you press Ctrl-C. It says as much about itself, and it is right to.

This is the other thing. The differences are the whole point:

| | `stack-up` | here |
|---|---|---|
| Reachable by an agent elsewhere | no, and it cannot be | yes, one variable away |
| Toolchains on your host | Rust, Go, Node, Python | docker and git |
| Where the planes come from | compiled on your machine | pulled from ghcr.io, pinned |
| Survives a reboot | no | yes |
| Console sign-in | no console at all | generated into a 0600 file under `STACK_DIR`, never printed |
| Credentials | a dev key | unique per box, 0600, never printed twice |
| Governance routines on a schedule | six by default, plus an opt-in drill, as OS timers | five by default, plus quality drift once a baseline is named, as services |

That "yes" is measured once, 2026-09-17: on a gateway bound to the box's
tailnet address, the first reboot came back failed and the fix described
below made the second succeed in 40 s; the default loopback bind has not
yet been rebooted under measurement.

## What the installer will not do quietly

It verifies itself and tells you what it found. Three of its checks have to
FAIL to pass: the money plane, the policy plane and the store must not be
reachable from the host. Two more ask the gateway itself to refuse a call with no
client key and one with a key it does not hold. Three more test the CREDENTIAL rather than the port,
because a plane with a malformed key spec starts cleanly, stays reachable and
authenticates nobody: the admin key must get 200, an unknown key 401, and the
gateway's own key 403 when it tries to read policy. And one reads back the
rule Docker actually wrote for port 4100, rather than trusting the variable
that was supposed to produce it. A green install with an open plane is the outcome
worth designing against.

A gateway published on one address that is not loopback (a tailnet address,
say) needs two things from the host that the installer writes rather than
leaves for the first reboot to reveal: `net.ipv4.ip_nonlocal_bind = 1` in
`/etc/sysctl.d/90-agent-stack-bind.conf`, so Docker can bind the address
before the host holds it, and, where `tailscaled.service` exists, a
`docker.service` drop-in that starts Docker after tailscaled. Without them the
gateway came back from a reboot as `Exited (128)` and was never retried, and a
later `up` said `Started` of a container with no port mapping, which is why
one check now reads the mapping from `docker port` rather than believing
`Started`. If either file cannot be written the installer refuses and says so;
a bind changed by hand in `.env` afterwards gets them on the next run.

If the console source is not present it says so and installs the governed
stack without it, which is a real deployment: the planes enforce with or
without a UI in front of them.

Who can write what on the bus. The `events` volume is shared by every plane
that writes it, and each plane writes one file of its own: every stream is owned
by its one writer's uid, mode 0640, and the bus directory is root's (0751), so no
plane can append to, rename, link or replace another plane's file or create a new
one (CLAUDE.md invariant 41, held in `compose.yaml` by
`scripts/no-plane-writes-another-planes-stream.sh`). Every install also asks the
running box: a throwaway container per producer, as that producer's uid and
groups, must append to its own stream and be refused on everyone else's, and on
creating a file (invariant 83). Since heraldyx 0.3.0 and idryx 1.1.0 a line is
also read as the source its FILE may carry (`wardryx.ndjson` carries `wardryx`,
`tokenfuse-cloud.ndjson` and `tokenfuse-mcp.ndjson` carry `tokenfuse`), so a line
claiming another plane inside the wrong file is refused and said once
(`scripts/bus-names-match-their-source.sh`). What the layout cannot stop is a plane
writing false lines into its own file, under its own name: the record takes a
line as that plane's word.

The other thing this used to say here, delegation being verified nowhere on
this box, is the gap [delegation](docs/delegation.md) closes.

## What this box does not run

The crypto-inventory trend that `stack-up` schedules is not scheduled here, and the
quality drift check waits for a baseline. Read
[the list](docs/what-does-not-run.md#what-this-box-does-not-run) before you
choose between `stack-up`, this and `stack-k8s`.

## Traps, already fixed here

What a first install would have walked into, and how it is closed:
[docs/hardening.md](docs/hardening.md#traps-already-fixed-here).

## Documentation

| File | What is in it |
|---|---|
| [docs/install.md](docs/install.md) | Network hosts, compose profiles, image pins |
| [docs/status-command.md](docs/status-command.md) | `./install.sh status`, exit codes and the drift check |
| [docs/rollback.md](docs/rollback.md) | The install journal and the rollback index |
| [docs/what-comes-up.md](docs/what-comes-up.md) | Services, networks, run ceiling, firewall, client keys, agent tokens, OpenAI and Bedrock doors, web access |
| [docs/console.md](docs/console.md) | The tunnel, a real name and passkeys, the notifier, approvals, what the console shows |
| [docs/holds-and-record.md](docs/holds-and-record.md) | Error budget and tool call holds, the sealed record |
| [docs/after-a-compromise.md](docs/after-a-compromise.md) | What to do when a secret or the box was in somebody else's hands |
| [docs/keyryx.md](docs/keyryx.md) | Key custody, the witness, rotating and revoking a key |
| [docs/typed-answers.md](docs/typed-answers.md) | Typed answers, risk signal, data modes, your own model |
| [docs/delegation.md](docs/delegation.md) | Delegation chains, this site's issuer and a peer site |
| [docs/costcrew.md](docs/costcrew.md) | The optional FinOps console and its runner |
| [docs/guests-network.md](docs/guests-network.md) | Letting another project's container in |
| [docs/appliance.md](docs/appliance.md) | A box at your premises, agents in two clouds |
| [docs/hardening.md](docs/hardening.md) | Container baseline and named exceptions, traps already fixed |
| [docs/what-does-not-run.md](docs/what-does-not-run.md) | Routines and parts this box does not run |

## Releases and security

Releases are on the [releases page](https://github.com/TAIPANBOX/stack-single/releases),
with notes in [docs/releases](docs/releases). To report a vulnerability, see
[SECURITY.md](SECURITY.md).

## Licence

Apache 2.0. See [LICENSE](LICENSE).
