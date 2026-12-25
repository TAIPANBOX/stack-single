# CLAUDE.md, working instructions for stack-single

These instructions apply to any model working in this repo. Read this file
before changing anything. It holds process and invariants only: **no status.**
Status goes stale, and a stale instruction file is worse than none.

## Read before you change anything

1. `README.md`, for what the installer promises an operator, and the files in
   its Documentation table under `docs/`, where the detail lives. A gate that
   reads a promise reads it in the file that carries it.
2. `install.sh`, in full, before editing any part of it. It is one file and it
   runs as root on somebody else's machine.
3. `GOTCHAS.md` in the sibling repo `TAIPANBOX/stack-k8s`. Most traps this
   installer can hit were already paid for there.

## What this is

The agent-governance stack on one machine: the same wiring stack-k8s proved on
a cluster, minus Kubernetes, as a curl-pipe-bash installer plus a compose file.
Public, Apache-2.0.

## Blast radius

This is a `curl | bash` installer that runs as root on a machine the operator
cares about. There is no undo, there is no dry run by default, and the person
running it has already decided to trust us before reading a line of it. Every
change here is a change to something with root on somebody else's box.

## The working loop

1. Branch off `main`, one logical increment per branch.
2. Run the gate below.
3. **Test the second run, not just the first.** See invariant 2.
4. Commit with Conventional Commits, ending with the standard co-author
   trailer.
5. Open a PR with `gh`. **Ask the user before merging.**

## Gates

```sh
./scripts/shell-lint.sh
./scripts/closed-by-default.sh
./scripts/fail-before-half-the-job.sh
./scripts/build-context-complete.sh
./scripts/manifest-is-true.sh
./scripts/record-is-not-on-the-bus.sh
./scripts/bus-has-a-writer.sh
./scripts/bind-is-honoured.sh
./scripts/apt-never-removes-docker.sh
./scripts/gateway-cache-is-off.sh
./scripts/declassify-is-keyed.sh
./scripts/run-budget-ceiling.sh
./scripts/chain-verifier-is-contained.sh
./scripts/bus-names-match-their-source.sh
./scripts/delegation-off-by-default.sh
./scripts/delegation-key-not-printed.sh
./scripts/delegation-dirs-are-split.sh
./scripts/felyx-through-the-gateway.sh
./scripts/env-sources-cleanly.sh
./scripts/delegation-key-reused-on-rerun.sh
./scripts/typed-data-mode.sh
./scripts/typed-risk-signal.sh
./scripts/tool-hold-is-seeded.sh
./scripts/policy-is-read-before-the-swap.sh
./scripts/finops-is-opt-in.sh
./scripts/closure-off-by-default.sh
./scripts/no-owner-quotes.sh
./scripts/firewall-is-enforce.sh
./scripts/pii-is-shadow.sh
./scripts/identity-files-are-checked.sh
./scripts/demo-issuer-and-smtp-tls.sh
./scripts/checks-survive-a-closed-pipe.sh
./scripts/gen-is-bounded.sh
./scripts/no-reader-leaves-a-pipe-early.sh
./scripts/openai-door.sh
./scripts/features-are-bound.sh
./scripts/status-is-read-only.sh
./scripts/status-calls-only-what-is-defined.sh
./scripts/status-reads-what-runs.sh
./scripts/containers-carry-the-baseline.sh
./scripts/browser-sandbox-is-measured.sh
./scripts/browser-profile-is-docker-default-plus-userns.sh
./scripts/rollback-floor.sh
./scripts/version-is-one-number.sh
./scripts/health-checks-are-declared.sh
./scripts/metered-doors-require-keys.sh
./scripts/broker-blocks-raw-secrets.sh
./scripts/wardryx-gateway-key-is-pep.sh
./scripts/network-membership.sh
./scripts/no-provider-key-outside-the-gateway.sh
./scripts/agent-tokens-are-wired.sh
./scripts/no-plane-writes-another-planes-stream.sh
./scripts/keyryx-root-is-not-in-env.sh
./scripts/witness-is-separate.sh
./scripts/keyryx-alerts-reach-readers.sh
./scripts/images-are-digest-pinned.sh
./scripts/images-are-verified.sh
./scripts/no-secret-on-argv.sh
./scripts/broker-key-is-the-keys-file-line.sh
./scripts/volumes-are-reowned.sh
./scripts/profiles-off-are-removed.sh
./scripts/record-plane-is-on-by-default.sh
./scripts/costcrew-can-reach-its-stream.sh
./scripts/scopyx-reads-go-through-the-broker.sh
./scripts/console-proofs-have-their-inputs.sh
./scripts/no-key-in-a-message.sh
./scripts/console-password-is-not-printed.sh
./scripts/costcrew-runner-spends-through-the-gateway.sh
./scripts/approver-key-is-wired.sh
./scripts/preview-key-is-wired.sh
./scripts/record-is-signed-by-keyryx.sh
./scripts/trailryx-root-is-pinned.sh
./scripts/door-origins-are-named.sh
./scripts/drills-reach-the-broker.sh
./scripts/broker-callers-are-gateway-keys.sh
./scripts/no-unverified-download-outside-build.sh
./scripts/broker-ask-retries-a-held-call.sh
./scripts/costcrew-reads-the-gateway-spend.sh
./scripts/env-is-not-regenerated-over-a-stack.sh
./scripts/console-revoke-is-wired.sh
./scripts/bus-writers-are-probed.sh
./scripts/every-service-has-a-memory-limit.sh
./scripts/piped-tree-is-verified.sh
./scripts/keyryx-custody-announces-on-the-bus.sh
./scripts/console-reads-the-assure-tabs.sh
./scripts/vouchryx-issuer-is-the-doors.sh
./scripts/bedrock-door.sh
./scripts/a-key-speaks-for-one-agent.sh
./scripts/keys-and-units-are-bounded.sh
./scripts/peer-revocations-are-carried.sh
./scripts/teeth-shards-cover-every-case.sh
./scripts/gates-have-teeth.sh   # invariant 8; needs a clean tree; TEETH_ONLY=REGEX runs the matching cases
```

The same list, in the same order, as `.github/workflows/gates.yml` runs. The
last one reaches the network, because what it checks lives in another
repository.

## Where the gates run

Two callers, one copy of each check: `.github/workflows/gates.yml` and
`.githooks/pre-push`. Never inline a check into either.

```sh
git config core.hooksPath .githooks   # once, per clone, for the local half
```

**Until 2026-08-01 the hook was the only caller, and that was a hole.**
`core.hooksPath` is local configuration: it is not committed and does not travel
with a clone, so these gates enforced nothing for anybody who cloned this repo.
CI is what makes them travel. This repo is public, so standard runners cost
nothing. `git push --no-verify` still skips the local half, and should be rare
enough to be worth explaining.

## Hard invariants

Each one carries how it is held today. Use `(gate: ...)`, `(test: ...)`,
`(partly gated: ...)` or `(not enforced)`, and use the weakest one that is
true. An invariant with no check, written as though it had one, is worse than
an absent invariant.

1. **The stack comes up closed.** `GATEWAY_BIND` defaults to `127.0.0.1` and
   the console is on loopback. Publishing a service beyond the host is the
   operator's decision, made explicitly, never a default. A default that
   exposes is a security decision taken on somebody else's behalf.
   *(gate: `scripts/closed-by-default.sh`)*
2. **The second run is the real test: works twice, from empty, untouched.** An
   installer that succeeds once and cannot be re-run is a demonstration, not a
   deployment. Every failure this project has had in this area was a step that
   was correct once and impossible twice. *(not enforced)*
3. **A verification check must be able to fail.** The installer's own checks
   have to be shown catching a broken stack, otherwise a green install reports
   silence rather than health. *(not enforced)*
4. **Never assume GNU beyond what the preflight has already guaranteed.** The
   premise here is narrower than it reads: `install.sh` refuses anything that is
   not Debian or Ubuntu, at line 64, before it touches the machine. Inside that
   fence GNU coreutils are a fact, not an assumption. The rule binds anything
   that runs OUTSIDE the fence, and it binds the day the fence is widened.
   *(partly gated: `scripts/fail-before-half-the-job.sh` holds the fence itself,
   failing if the distro refusal is removed. Nothing checks the portability of
   code added outside it.)*
5. **Every file an image copies is a file this installer fetched.** The
   Dockerfiles come from `TAIPANBOX/stack-k8s`, which does not know this
   consumer exists, so a change there breaks an install here with nothing in
   this repository having changed and neither side's CI seeing it. That is not
   hypothetical: `wg.Dockerfile` grew a `COPY images/uapi-proxy`, a directory,
   and a clean `curl | bash` died ten minutes in on a cache-key error. The
   fetch is a whole tarball now rather than five raw URLs, because a tarball
   cannot drift file by file.
   *(gate: `scripts/build-context-complete.sh`, verified by hiding
   `images/uapi-proxy` and watching it name that exact file. It judges paths
   under `images/` only: build ARGs, globs and the sibling repositories this
   installer clones are things it cannot judge, and its first draft reported
   eleven failures on a tree that builds perfectly.)*
6. **Fail before doing half the job.** Check preconditions up front and refuse,
   rather than starting and leaving the machine in a state neither installed nor
   clean. *(gate: `scripts/fail-before-half-the-job.sh`, which requires every
   refusal to precede the first side effect, and every fetch, clone and service
   start to carry `|| die`)*

8. **A check must be able to tell "did not fail" from "did not run", and every
   gate here has been made to fail on purpose to prove it can.** This
   repository is one of the two where writing the harness found a real hole
   rather than confirming a sound gate.

   `build-context-complete.sh` printed "OK: 0 build-context path(s) across 5
   Dockerfiles, every one present" and exited 0 when no COPY or ADD source
   matched the `images/` prefix. The count is already only 1, so ONE Dockerfile
   refactor in stack-k8s empties this check without touching this repository at
   all. That seam, between two repositories neither of which knows the other
   exists, is the exact thing the gate was written for, and it would have gone
   on reporting every path present while checking none.

   None of the four gates here said anything about measuring nothing before
   2026-08-09, which is why all four were checked by hand for that property
   rather than trusted.
   *(gate: `scripts/gates-have-teeth.sh`, 176 cases (`@measured SRC=~/Development/stack-k8s
   ./scripts/gates-have-teeth.sh` in a clean checkout of this branch 2026-10-04,
   `OK: 176 cases`, exit 0; this line said 11 for a long time after that stopped
   being true, so the last line the script prints is the figure to trust). The
   first eleven were six real faults, one non-fault and four subjects taken
   away. Two cases mutate the stack-k8s TREE
   rather than this repo, because that is what the gate reads; the tree is
   resolved once per run, the same three ways the gate resolves it, so a run
   costs at most one fetch. Verified on both paths: with a sibling checkout,
   and in a worktree with no sibling, which is what CI does.)*

   **What it does not cover.** It cannot test itself. It proves each gate
   catches the faults named in it, not every fault of that kind.
   `shell-lint.sh` has only a non-fault case: its subject is `install.sh` by
   name, and a missing `install.sh` makes shellcheck itself fail, which is not
   a property of the gate.

9. **The record reads the bus and writes somewhere else.** `events` is a bus:
   four components append to it, anything may read it, and an operator clearing
   disk space deletes from it. The record plane writes a hash-chained store of
   sealed segments whose whole value is that nobody can quietly change what it
   says. Keeping that store on the bus's own volume means an operator tidying
   up the bus deletes the evidence about it, and nothing looks wrong while it
   happens: the stack comes up, the seal runs, the pack verifies.

   So `record-seal` mounts `events` READ ONLY, writes the separate `records`
   volume, and is the only writer of it. The last part is not tidiness: the
   store takes no cross-process lock, so a second writer is two minters of one
   shard. The cluster gets the same property from `concurrencyPolicy: Forbid`
   on its CronJob; here it is one container running one serial loop.

   The profile is off by default, like `egress`. `WITH_RECORD=1 ./install.sh`
   builds `stack/trailryx:dev`, and `docker compose --profile record up -d
   record-seal` starts it.
   *(gate: `scripts/record-is-not-on-the-bus.sh`, which also refuses to report
   OK when there is no `record-seal` service left to judge)*

10. **The bus has a writer, and every volume a non-root service writes has an
    owner.** Two faults of one shape were live on every install until
    2026-09-13 and passed every check. The gateway had no
    `TOKENFUSE_EVENTS_PATH`, so its exporter was off, the file init-volumes
    pre-creates for idryx stayed at 0 bytes, idryx loaded an empty log, heraldyx
    had nothing from the money plane and the record sealed none of it. And
    init-volumes chowned `/vol/records` without mounting `records`, and did
    nothing for `scopyxevents` or `focus`, so on a fresh box scopyx crash-looped
    on "permission denied", record-seal ran and stored nothing while printing
    "nothing sealed here to pack yet", and focus-export could not write a CSV.
    A fresh named volume is root:root 0755; a service that is not root cannot
    write it until something says who owns it.

    So `tokenfuse-gateway` names its events file inside a volume it mounts
    read-write, every `--load tokenfuse:` in compose.yaml names that same file,
    and every named volume a non-root service mounts read-write is mounted by
    `init-volumes` and given to that uid or gid there. install.sh section 8
    reads the gateway's own "export enabled" line, because on a fresh box the
    file is legitimately empty and its size proves nothing.

    The control plane is the second writer of the same bus and had the same
    fault until 2026-09-17 (#57): no `TOKENFUSE_EVENTS_PATH`, so a budget gone
    and a sustained loop stayed inside `/v1/incidents`, unseen by the notifier
    and the record. And naming the file is not enough for either tokenfuse
    image: they run as uid 10001 with gid 999, which cannot CREATE a file in
    the `root:10001 2775` events directory, and the exporter swallows the open
    error. So each money-plane writer names its own file, and `init-volumes`
    pre-creates both by name, owned by that uid.

    Since invariant 32 the box can run a second gateway, the OpenAI door, so
    "the gateway's file" reads "a file some gateway writes": every service that
    runs the gateway image with no subcommand is a writer, no two writers name one
    file (two gateways on one chained file fork its chain), `init-volumes`
    pre-creates each one, every `--load tokenfuse:` names a file some gateway
    writes, and every reader that loads the gateways' log loads each gateway's
    file, so idryx and `idryx-detect` load `tokenfuse-openai.ndjson` on every box
    (empty unless the door runs).
    *(gate: `scripts/bus-has-a-writer.sh`, which refuses to report OK when the
    gateway, init-volumes, or every writable volume has been taken away, and
    derives the gateways from their image and command lines rather than naming
    them; teeth in `scripts/gates-have-teeth.sh`)*

11. **The operator's bind is honoured end to end.** `GATEWAY_BIND` is the one
    address decision an operator makes here, and every check that depends on
    it reads it rather than assuming loopback. Check 1 probed
    `http://127.0.0.1:4100/healthz` whatever the variable said, so a box whose
    gateway was published on its tailscale address only, the shape an
    appliance wants, exited 1 on two runs while every other check passed and
    the same probe against that address answered 200 (#54, 2026-09-17).

    So the probe goes to `$GATEWAY_PROBE`, which is the bind with `0.0.0.0`
    mapped to loopback (every address includes it), and when the bind is ONE
    address the run also shows loopback REFUSING, a check that must fail to
    pass like the "NOT on the host" ones: a gateway that answers on an address
    the operator did not name is published wider than they decided.

    `@claude 2026-10-25` (1.4.1, D16): the agent-tokens block writes the doors' DPoP origins
    (`TOKENFUSE_DELEGATION_URL`, `MCP_BROKER_DELEGATION_URL`, `WARDRYX_AGENT_TOKEN_DOOR_ORIGINS`) from the
    bind, and it runs before section 3 sources `.env`. Measured on forge 2026-10-25, `GATEWAY_BIND=192.168.1.10`
    in `.env` and nothing in the environment: the origins named `127.0.0.1`, where the gateway is not
    published, so every valid agent token was refused at both doors. The block now takes the bind from
    `.env` first, as the later `. ./.env` would. *(test: `scripts/agent-tokens-are-wired.sh` section K, one
    teeth case.)*

    The same bind has to survive a reboot, and on that box it did not (#56):
    docker.service became active two seconds after tailscaled, before
    tailscale0 carried the address, the gateway's bind failed, the container
    ended `Exited (128)`, and `unless-stopped` never retries a start that
    failed. A later `up -d` said `Started` of a container with no port
    mapping. So for a bind that is one address the installer writes
    `net.ipv4.ip_nonlocal_bind = 1` into `/etc/sysctl.d/` and applies it, and
    where `tailscaled.service` exists a `docker.service` drop-in with
    `After=` and `Wants=tailscaled.service`, each with `|| die` (a box that
    looks installed until its first reboot is invariant 6's half-install),
    and section 8 reads the gateway's port mapping from `docker port` on the
    container rather than believing `Started`. Proven by a second reboot on
    that box: published, healthz 200, within 40 s.

    The probe follows the bind the box HAS, not the one this run was given.
    `@claude 2026-10-13`: `GATEWAY_PROBE` was worked out once, at the top of
    `install.sh`, before `.env` is read, and a re-run sources `.env` over the
    run's own default (the README's way to change the bind on an installed box is
    to edit `GATEWAY_BIND` there). So with nothing in the environment, check 1
    probed loopback on a healthy box whose gateway is published on one other
    address, and `TOKENFUSE_DELEGATION_URL` would have been minted from the same
    stale value on a re-run that first enables delegation. @measured `install.sh`
    v1.1.32 re-run on a Debian 13 box whose `.env` holds `GATEWAY_BIND=192.168.1.10`,
    2026-10-13: `FAIL gateway answers on 127.0.0.1:4100` with no `GATEWAY_BIND` in
    the environment, `ok gateway answers on 192.168.1.10:4100` with it exported,
    `curl http://192.168.1.10:4100/healthz` 200 throughout. So the mapping is one
    function, `gateway_probe_resolve`, called at the top and again on the next line
    of code after every `. ./.env`, and nothing else assigns `GATEWAY_PROBE`.
    *(gate: `scripts/bind-is-honoured.sh`, which refuses to report OK when the
    gateway check or the `case "$GATEWAY_BIND"` block is gone, and requires the
    single assignment, the call before the first read of `.env`, the call after
    every read of it, and runs the lifted function for loopback, `0.0.0.0`, an
    address and two IPv6 literals and across a `.env` that names another bind;
    `scripts/delegation-key-reused-on-rerun.sh` runs the real slice of `install.sh`
    over a `.env` naming `192.168.1.10` and requires the delegation origin to
    follow it; teeth in `scripts/gates-have-teeth.sh`; scenarios in
    `features/the-install-report-matches-the-box.feature`)*

12. **The package step never takes Docker away, and never asks apt for what
    the box already has.** On Debian 13 with Docker CE installed, the line
    this installer ran on any box that already had docker,
    `apt-get install docker-buildx`, resolved to `Remv docker-ce` and `Remv
    docker-ce-cli`: the distro's buildx depends on Debian's `docker-cli`,
    which conflicts with Docker's own (#55, measured 2026-09-17 with
    `apt-get install -s`). The box already had buildx, as
    `docker-buildx-plugin`. Every earlier run was on Ubuntu with no Docker
    present, where the line is harmless, which is how an installer that
    removes Docker shipped.

    So every `apt-get install` here carries `--no-remove`, which makes such a
    resolution an error rather than a removal whatever a distro's dependency
    graph says this year; buildx is asked for only when `docker buildx
    version` fails; and on a Docker CE box it is asked for from Docker's own
    repository, as `docker-buildx-plugin`.
    *(gate: `scripts/apt-never-removes-docker.sh`: the static half reads every
    apt line, the behavioural half runs the package step under stub `apt-get`,
    `docker` and `dpkg` and reads back what apt was asked for; it refuses to
    report OK when no apt line or the step's anchors are left; teeth in
    `scripts/gates-have-teeth.sh`)*

13. **The gateway's semantic cache is off, explicitly.** @decided 2026-09-24:
    the launcher turns the tokenfuse gateway's semantic response cache off by
    name, because its shadow-mode default serialises every call behind one
    lock while it walks the whole cache computing cosine similarity and serves
    nothing (tokenfuse#319). Every compose service that runs the gateway
    binary with no subcommand carries `TOKENFUSE_CACHE: "off"`.
    *(gate: `scripts/gateway-cache-is-off.sh`, subjects derived from
    compose.yaml's own image and command lines, not a hard-coded service name;
    refuses to report OK when no such service is left to judge; teeth in
    `scripts/gates-have-teeth.sh`)*

14. **The typed plane's bus writer and its network door are each closed the
    same way an existing door already is, not by a second mechanism to keep
    in sync.** @decided 2026-09-26: `typryx`'s journal moves onto the shared
    `events` volume now that agent-passport registers its four event types
    (typed_answer, typed_unanswered, typed_refused, calibration_drift), so
    heraldyx can alert on them. Under trailryx 1.0 `record-seal` refused the four
    as unknown_schema. trailryx 1.4.0 (`@claude 2026-10-19`, from its release notes, not run here)
    reads agent-event v1.0, so whether the record plane seals them is open; it is
    opt-in (`WITH_RECORD=1`).
    `tokenfuse-mcp-broker`, a new opt-in service fronting `typryx` by
    configuration alone (tokenfuse's own code is not touched), publishes on
    `${GATEWAY_BIND:-127.0.0.1}:4200`, the identical expression
    `tokenfuse-gateway` publishes 4100 on, so a box that never widened
    `GATEWAY_BIND` never widens this door either, and there is no second bind
    variable to forget. It sits behind the same `typed` profile as `typryx`
    itself, off by default; `TOKENFUSE_MCP_KEYS`, generated by `install.sh`
    like every other key here, is the credential a caller must present, and
    this launcher never sets `TOKENFUSE_MCP_ALLOW_OPEN_BIND`.
    *(gate: `scripts/bus-has-a-writer.sh`, invariant 10 above, extended to
    typryx's own `TYPRYX_EVENTS` writer; teeth in `scripts/gates-have-teeth.sh`.
    The broker's own port line reusing `${GATEWAY_BIND:-127.0.0.1}` is not
    separately checked, the same as every other service's own `ports:` line
    beyond the gateway's, which invariant 1 leaves to `closed-by-default.sh`'s
    one subject; *(not enforced)* for the broker specifically. install.sh's
    own end-of-run checks, only when the broker is running, prove the broker
    reaches typryx for a `tools/list` and refuses a `tools/call` with no
    client key. They also prove an actual typryx answer through the broker:
    `an ask through the broker is answered` sends an `ask` whose key travels
    only as `{{secret:typryx_key}}` and requires `"isError":false` in the body.
    It needs typryx v0.2.0 or later (`_meta` credential reading is typryx#6).
    @measured live on this Mac, 2026-09-26, against the compose project with
    the broker's own network: green on typryx v0.2.0, red on v0.1.0, red with
    a wrong broker key, red with typryx stopped)*

15. **The delegation plane is off by default, and enabling it needs a real
    trusted issuer, never an invented one.** `@decided 2026-09-27`: the
    launchers offer vouchryx as an opt-in delegation plane, off by default,
    so a gateway can verify a proved delegation chain instead of trusting a
    claimed one. A default install carries no `vouchryx` service and every
    `TOKENFUSE_DELEGATION_*` variable on the always-on gateway defaults to
    empty, which is the value tokenfuse's own chainproof reads as off.
    `WITH_DELEGATION=1 ./install.sh` needs either the operator's own
    `VOUCHRYX_TRUSTED_ISSUERS` or the explicit, clearly-labelled
    `WITH_DELEGATION_DEMO_ISSUER=1` (never a production posture); with
    neither, install.sh refuses before anything starts, naming what is
    missing. The signing key and the revocation key are minted once, into
    files this launcher owns, never printed, and reused on every later run.
    vouchryx is never published to the host: the gateway reaches it, and
    polls its revocations, over the compose network only. `./delegation`
    (the signing key) belongs to vouchryx's uid 65532 and is mounted into
    vouchryx alone; the gateway reads the served JWKS from
    `./delegation-public`. A bind mount keeps host ownership, so on Linux a
    root-owned 0700 directory stops both containers (measured 2026-09-27 on
    Debian 13: both exited 2); Docker Desktop on macOS hides it.
    `@claude 2026-10-19`, amended by invariant 47: agent tokens are on by default, and they start
    vouchryx, so a default box now runs it. `WITH_AGENT_TOKENS=0` is the way back to a box without it.
    The gate below names the delegation profile's own switch, `WITH_DELEGATION`; the agent-token default
    is judged by invariant 47's gate.
    *(gate: `scripts/delegation-off-by-default.sh`, `scripts/delegation-key-not-printed.sh`,
    `scripts/delegation-key-reused-on-rerun.sh`, `scripts/delegation-dirs-are-split.sh`;
    teeth in `scripts/gates-have-teeth.sh`)*

16. **Felyx, the console's copilot, reaches its model through this box's own
    gateway, by default.** `@decided 2026-09-27`: the launchers route Felyx
    through the stack's gateway by default, with its agent id in the trust
    domain. The console points it at `http://tokenfuse-gateway:4100` by
    service name, allow-lists that one name for its residency check
    (`GENARYX_COPILOT_LOCAL_HOSTNAMES`, genaryx invariant 14, console v1.1.17
    on), and names it `agent://${RECORD_TRUST_DOMAIN:-local}/genaryx/felyx`, so
    its calls are priced, budgeted and policy-checked like any agent's. No key
    ships: `GENARYX_COPILOT_KEY` in `.env` turns it on; without it Felyx says
    it is not configured. Nothing sets `GENARYX_COPILOT_ALLOW_REMOTE`. Measured
    2026-09-27 on a Linux Docker network with console v1.1.17 and a stub
    gateway: Felyx reported `local: true` and its question reached the gateway;
    without the allow-list it refused the endpoint.
    `@decided 2026-10-13` (paraphrased): the console gains an optional setting
    naming a gateway client key Felyx sends as `x-fuse-key` (genaryx invariant
    24), and this launcher passes it through. compose.yaml hands the console
    `GENARYX_COPILOT_FUSE_KEY_REF: env:GENARYX_COPILOT_FUSE_KEY` and
    `GENARYX_COPILOT_FUSE_KEY: ${GENARYX_COPILOT_FUSE_KEY:-}`: the key comes from
    `.env`, empty unless an operator gives Felyx one, never written into
    compose.yaml and never required. The operator gives Felyx its own line in
    the keys file and, with a map, a `keys[]` binding whose `agents` include
    Felyx's agent id (README, "Client keys and the identity map"). A console
    that does not read the reference ignores both lines.

    The closing report says which of the two the box has. `@claude 2026-10-13`:
    with client keys on and `GENARYX_COPILOT_KEY` set, `felyx_gateway_note` prints
    one of two notes. With `GENARYX_COPILOT_FUSE_KEY` set, Felyx presents it, and it
    has to be one of the keys and, with a map, bound to Felyx's agent id; empty,
    Felyx sends none and its calls are refused 401. The report used to say "sends no
    key" on both, including on a box that had given Felyx one. @measured two
    throwaway consoles `ghcr.io/taipanbox/genaryx-console:v1.1.44` on a Debian 13 box
    against its gateway with client keys on, 2026-10-13: with
    `GENARYX_COPILOT_FUSE_KEY` set to a key the gateway holds, `copilot_ask` answered
    HTTP 200 in 1611 ms; with it empty, it returned the gateway's 401 `unauthorized`
    ("requires a client credential in the `x-fuse-key` header").
    *(gate: `scripts/felyx-through-the-gateway.sh`, which also lifts
    `felyx_gateway_note` out of `install.sh` and runs it for a Felyx with a key, one
    without, client keys off and no provider key, and requires that it never prints
    the key; teeth in `scripts/gates-have-teeth.sh`, three of them for the key and
    five for the note; `features/felyx-presents-its-own-client-key.feature`. Not
    covered by a gate: a console presenting the key to a live gateway, which needs a
    running stack and was measured by hand once (above). The console pinned here
    (v1.1.45) carries genaryx invariant 24: @measured
    `git merge-base --is-ancestor 60ade51 d994ce5` in the genaryx checkout, 2026-10-13, exit 0,
    and `git merge-base --is-ancestor 60ade51 fd7a1ab` in the same checkout, 2026-10-14, exit 0,
    where fd7a1ab is the source label of v1.1.45.)*
    `@claude 2026-10-17`: since invariant 35 a box given no keys file mints
    `GENARYX_COPILOT_FUSE_KEY` and binds it to Felyx's id alone, and the closing
    note says the key is minted and bound rather than asking the operator to do it.

17. **The installer is run for real on every change, first install and
    re-run.** Every script gate here reads files; from v1.1.9 to v1.1.12 every
    install stopped at `. ./.env` (exit 127, an unquoted `|` in a default)
    while all of them stayed green, because nothing ran install.sh on a real
    box after the line went in. `.github/workflows/install.yml` runs it twice
    on a fresh Ubuntu runner, with the default profile, with the delegation
    profile and with the typed risk signal on (the stub backend), and requires
    "every check passed" both times.
    *(gate: `.github/workflows/install.yml`; red on a branch re-planting the
    unquoted default, 2026-09-27)*

18. **Typed answers come from the place the operator chose, and nothing is
    chosen for them.** `@decided 2026-09-30`: `TYPED_MODE` is `jev`,
    `own-model` or `off`, and off is the default, so a default install has no
    typryx, exactly as before. `WITH_TYPED=1` with no `TYPED_MODE` is unchanged:
    typryx on its stub backend, which makes no outbound call. `@claude
    2026-10-15`: that choice is written to `.env` as `TYPED_MODE='stub'`, and a
    re-run with nothing set keeps it; until then a plain re-run read no mode and
    turned the plane off, so the README's promise that a box keeps its mode was
    false for the stub. Only `TYPED_MODE=off` turns the stub off. `jev` needs
    `TYPED_JEV_KEY_FILE`, the PATH of a file holding the key; `own-model` needs
    `TYPED_MODEL_URL` (ending in `/v1`) and `TYPED_MODEL_NAME`. A missing input
    refuses in section 0b, before a package is installed or a file written, and
    a refusal never echoes what it was given (a key pasted where the path goes
    is not printed). A key is only ever a FILE: install.sh copies it into
    `./typed` (0400, uid 65532), compose mounts that directory read only at
    `/run/typed`, and `.env` and `docker compose config` name the path inside
    the container, never the bytes. It is not an environment value, it is not
    printed and it is not logged. A re-run with nothing set changes nothing; a
    run that sets a mode replaces the previous mode's lines rather than adding
    to them. `jev` is left unpriced because no prices are wired anywhere else
    here, and the installer's own ask-through-the-broker check is skipped in
    `jev` mode because it would spend at TypeSafe on every run.

    The local training log follows the same rule of nothing chosen for them.
    `@decided 2026-09-30`: typryx v0.3.0 (the pin here since 2026-09-30) can
    keep an opt-in training log, `TYPRYX_TRAINING_DIR`, and it is off by
    default. `TYPED_TRAINING=1` writes `TYPRYX_TRAINING_DIR=/var/lib/typryx/training`
    into `.env`: a directory inside the `typryxdata` volume, mounted writable,
    on the same volume as the ledger (`TYPRYX_LEDGER_DIR`), because
    `typryx export --training` pairs the log with the human truths the ledger
    holds. Nothing set writes no line, so a default install's `.env` and its
    resolved compose config are what they were (the typed profile's own render
    gains one empty `TYPRYX_TRAINING_DIR: ""` line, which typryx reads as
    unset). It is independent of the mode and survives a change of mode;
    `TYPED_TRAINING=0` turns it off; `TYPED_TRAINING=1` with typed answers off,
    or a value that is neither 1 nor 0, refuses before the box is touched. The
    export carries human truths only, so a Jev answer cannot become a training
    label (TypeSafe's terms), and the data stays in the volume on the box.
    `TYPRYX_OPENAI_TOP_LOGPROBS`, `_MAX_COMPLETION_TOKENS` and
    `_REASONING_EFFORT` (typryx v0.6.0) are named in `environment:` on typryx
    and on the proxy, because compose passes a container only what it names.
    A current OpenAI model refuses the request without them. Empty unless the
    operator writes them in `.env`, which is what leaves the request as a local
    server takes it. No block of the installer writes them, so they are not in
    `TYPED_OWNED` and survive a change of mode, like the training log.
    Every typryx image pin here is the one tag compose.yaml defaults to.
    *(gate: `scripts/typed-data-mode.sh`, which lifts the `# typed-mode:` block
    out of install.sh and runs it in a scratch directory for each case, reads
    `docker compose config` for the default, stub, jev and own-model, and
    requires `--profile typed` only on a line `TYPED_PLANE` decides, and, for
    the training log, runs the block for off, on, re-run, mode switch, 0 and the
    refusals, reads the resolved config for a writable volume under the
    training dir beside the ledger, and requires every `typryx:vX.Y.Z` in
    compose.yaml, components.json, README.md, docs/*.md and install.sh to be the one pin (v0.4.1
    since 2026-10-14; v0.4.0 from 2026-10-04, the release the risk-signal proxy needs;
    v0.3.0 was the first with the training log); it
    refuses to report OK on no block, no profile line, no typryx image or no
    Docker; teeth in `scripts/gates-have-teeth.sh`. Not covered: a real
    `install.sh` run on Debian in any typed mode, and the interactive prompt,
    which needs a terminal and is read, not run. @measured live on this Mac,
    2026-09-30 (Docker Desktop, compose project `typryxtrain`, the repo's own
    compose.yaml and the installer block's `.env`, typryx
    `ghcr.io/taipanbox/typryx:v0.3.0`, Ollama qwen2.5:7b): an ask carrying an
    extra `user_email` was answered with `held_back_fields` 1, a truth posted
    to `/v1/outcome`, and `docker compose exec -T typryx typryx export
    --training` wrote one row with only the template's fields and the posted
    label, no email; the training directory was 0700 and its file 0600.)*

19. **The gateway's declassify key is minted per install, and only the operator
    holds it.** `@decided 2026-10-04` (estate audit, wave 1): the tokenfuse
    gateway's `POST /v1/fuse/declassify` lifts a run's taint label, the release
    valve for its agent firewall. It is not behind `TOKENFUSE_ADMIN_KEYS`; its
    own credential, `TOKENFUSE_DECLASSIFY_KEY` (presented as
    `x-fuse-declassify-key`), is optional in the gateway, and with it unset
    anything that can reach the gateway port can clear a run, recorded only as
    `authenticated: false`. This launcher publishes that port on the operator's
    chosen bind and set no key. `install.sh` now mints `GATEWAY_DECLASSIFY_KEY`
    with `gen 40` into `.env` (0600, added by `add_env_default`, so an existing
    install gets it on the next run and a credential already there is never
    rewritten), compose passes it to the gateway as `TOKENFUSE_DECLASSIFY_KEY:
    ${GATEWAY_DECLASSIFY_KEY:?...}`, and the closing report says the key lives
    in `.env` and that clearing a run needs it, never printing the value. Nothing
    in this estate calls the endpoint, so minting a key closes it by default and
    breaks nothing. The reader of the variable is tokenfuse's `declassify.rs`,
    declared in its `components.json`.
    *(gate: `scripts/declassify-is-keyed.sh`, subjects derived from compose.yaml's
    own image and command lines like invariant 13's; it requires the value to be
    a `${VAR:?...}` interpolation (a literal or a `:-` default fails) and
    install.sh to mint that same VAR with `gen`; refuses to report OK with no
    gateway service or no install.sh to read; teeth in
    `scripts/gates-have-teeth.sh`. Not covered: that a running gateway actually
    refuses a call with no key, which needs a live install, and that the key is
    kept from the agent, which is the operator's own custody of `.env`.)*

20. **A run's budget has an operator's ceiling, on every gateway.**
    `@claude 2026-10-04`, from the estate audit's launcher spec (wave 1): a run's
    budget used to be whatever the agent said in `x-fuse-budget-usd`, widened
    again by its next call, so on a box with no client keys and no identity map
    the per-run limit was the agent's own word. tokenfuse 1.5.0 (its invariant
    73) clamps a budget that came from that header, a policy default or its
    built-in default to `TOKENFUSE_MAX_RUN_BUDGET_USD`, and is OFF unless that is
    set; its release notes say the launchers do not set it yet. Every compose
    service that runs the gateway binary with no subcommand sets it from one
    installer variable, `${RUN_BUDGET_CEILING_USD:-5.00}`. `@claude 2026-10-04`:
    the default 5.00 equals tokenfuse's own `DEFAULT_RUN_BUDGET`
    (`crates/gateway/src/proxy.rs`), so an ordinary run is unchanged and only a
    caller-declared larger budget is clamped. It is not on the Cloud budget:
    tokenfuse does not clamp a budget the Cloud sets, which is the operator's own
    word. It bounds one run, not an agent: a new run id gets a new ceiling's
    worth. `install.sh` checks a figure (a positive number of dollars, at most six
    decimals, the one form tokenfuse reads; it exits 2 on anything else) before a
    package is installed, whether it came from the run's environment or was left
    in `.env`, never echoes a refused value, and replaces the `.env` line rather
    than adding a second; section 8 reads the gateway's own start-up line, so a
    gateway older than 1.5.0 turns the check red. @measured `scratch compose
    project from this compose.yaml on Docker Desktop, TOKENFUSE_UPSTREAM pointed
    at a local python stub, wget with x-fuse-budget-usd` 2026-10-04: a declared
    budget of 100 came back with `x-fuse-budget-clamped: 5.00`, a declared 1 and 5
    without the header, and with `RUN_BUDGET_CEILING_USD=2.50` in `.env` a
    declared 5 came back `2.50`.
    *(gate: `scripts/run-budget-ceiling.sh`, subjects derived from compose.yaml's
    own image and command lines like invariant 13's; it lifts the
    `# run-budget-ceiling:` block out of install.sh and runs it per case, reads
    `docker compose config` for 5.00 and for 2.50, and refuses to report OK on no
    gateway, no block or no Docker; scenarios in
    `features/the-run-budget-ceiling.feature`; teeth in
    `scripts/gates-have-teeth.sh`. Not covered: a live call against a real model
    provider, and the clamp on the `cluster` feature.)*

21. **The on-box chain verifier reads every stream and writes exactly one file.**
    `@claude 2026-10-04`, from the estate audit's launcher spec (wave 1): until
    agent-stack-go#66 nothing on a box checked the `prev_hash` chain of the
    shared bus, and a flipped byte went unseen on the 2026-09-17 appliance run.
    `agent-conform watch-dir -every 5m` is a compose service, on by default (it
    spends nothing and a bus nobody verifies is the fault). Its stream
    `agent-conform.ndjson` has to be on the bus for heraldyx to read, so the bus
    is mounted read-write, and compose cannot mount one file of a named volume:
    the account is the whole containment. It runs `10002:10002`, outside both uid
    families (10001, 65532). `@claude 2026-10-18`, amended by invariant 41: the
    streams are 0640 and owned by their producers, so it joins the bus group
    (`group_add: ["10001"]`, the only group it may join) to READ them. The bus
    directory is `root:10001 0750`, so nothing in the group can create a file, and
    each stream is writable only by its owner, so it can write nothing it does not
    own. `init-volumes` pre-creates its stream and gives it to that uid, mode 0640; its state file
    is on its own volume, `conformstate`, never inside the directory it walks
    (it would be read as a stream and an operator clearing the bus would
    delete it and re-send every alert). It is read-only, drops every capability
    and runs one pinned tag. section 8 asks a throwaway busybox run as that uid
    that it CAN append to its own stream and CANNOT write another plane's or
    create a file (the last two must fail to pass), and that the verifier is
    running and has read the bus. @measured `scratch compose project, the
    verifier as 10002:10002 against the live volume` 2026-10-04: its first pass
    printed a line for each of seven streams; busybox as 10002 appended to
    `agent-conform.ndjson`, was refused on `wardryx.ndjson` and refused creating
    a file; one byte flipped in `wardryx.ndjson` produced `FAIL wardryx.ndjson:2:
    chain break` and one `chain_broken` (high) line in `agent-conform.ndjson`
    written by that uid; heraldyx v0.3.0 with file delivery mailed it as `[box]
    agent://agent-conform.internal/verifier: chain_broken`, body "raised an event
    this build does not have a description for", kind `prev_hash_mismatch`:
    neutral wording that names neither the stream nor the line (a finding for
    heraldyx, not fixed here).
    *(gate: `scripts/chain-verifier-is-contained.sh`, subject derived from the
    image name; `scripts/bus-has-a-writer.sh` treats a file `init-volumes` gives
    to a service's uid as an owner of that volume for it; scenarios in
    `features/the-chain-verifier-is-contained.feature`; teeth in
    `scripts/gates-have-teeth.sh`. Not covered: a break on a long-running live
    bus, a forged line that chains correctly, truncation from the end of a file,
    and what `record-seal` makes of the verifier's schema.)*

22. **The typed risk signal is off unless asked, and the network holds its proxy.**
    `@claude 2026-10-04`, from the estate audit's launcher spec (wave 1), whose
    J2 design records as decided that a signal may hold a tool call for a person
    and never deny it: wardryx 1.2.0 reads typed signals on `/v1/decide` and its
    `hold_if_signal` rule can turn an allow into a hold; typryx 0.4.0's
    `wardryx-proxy` asks `action.risk_class` about a tool call and adds the
    answer. `TYPED_RISK_SIGNAL=1` turns it on, only with typed answers on (any
    mode but off, the stub included) and refused otherwise, naming what to set,
    before the box is touched; it is independent of the mode and survives a
    change of mode; `TYPED_RISK_SIGNAL=0` removes its three `.env` lines. On, it
    starts `typryx-wardryx-proxy` (profile `typed-risk-signal`, the typryx image
    the typed plane pins) and points ONLY the MCP broker's policy client
    (`TOKENFUSE_WARDRYX_URL`, mode `enforce`, fail `closed`) at it; the LLM
    gateway keeps asking wardryx directly, because a model call has no pending
    tool call and typryx's latency does not belong in front of a 250 ms
    deadline. The broker's decide deadline is 7000 ms and the proxy's ask
    deadline 3000 ms (`TYPED_RISK_ASK_TIMEOUT_MS`, at most 5000): typryx's own
    150 ms default is shorter than a hosted model answers and the signal would
    almost never arrive. The one rule the launcher seeds holds a call with no
    signal and the three high-risk classes at 0.8 (invariant 57, written only
    with the flag). The README's one example carries
    `when_absent: hold` (`@claude 2026-10-14`, wardryx 1.4.0): a
    tool call that arrives with no `action.risk_class` signal is held for a person
    rather than passed. Without it the broker sends a call over 12 KiB with no
    arguments and no signal, so padding past the cap was a bypass. Under
    single-use (`WARDRYX_APPROVAL_SINGLE_USE` unset, the default) one approval
    lets exactly one padded call through. `@claude`: the
    broker was NOT a policy enforcement point on this launcher before (it never
    set `TOKENFUSE_WARDRYX_URL`; since invariant 36 it is one on every box, and the
    signal changes only where it asks), so turning the signal on makes every tool call
    subject to the operator's whole `policy.yaml`, requires `x-fuse-agent-id`
    (@measured `wget` through the broker of a scratch compose project with the signal on, 2026-10-04: no header came back `400 Bad Request`, with the header the call was answered) and fails closed. The proxy
    runs open on purpose: with `TYPRYX_KEYS` it demands an `X-Typryx-Key` the
    broker cannot send. So its protection is the network: `risk-signal` holds the
    proxy, the broker and wardryx and nobody else, the proxy is on that network
    alone and publishes nothing, and install.sh checks it is reachable from there
    and from nowhere else (the last two must fail to pass). It names no journal
    or ledger (a second typryx appender, and a file name the source rule would
    refuse). @measured `scratch compose project from this compose.yaml, stub
    backend, busybox on each network` 2026-10-04: the proxy answered `/healthz`
    from `risk-signal` (wardryx's, forwarded) and was a bad address from
    `default`; an MCP `tools/call` with `x-fuse-agent-id` through the broker was
    answered and wardryx's `policy_allow` event carried
    `signals:[{name:action.risk_class,source:typryx,value:read_only,...}]`; with
    a `hold_if_signal` rule for the stub's value the same call was refused
    `requires approval (approval ap_...)` and wardryx wrote `approval_requested`.
    *(gate: `scripts/typed-risk-signal.sh`, which lifts the `# typed-mode:` block
    and runs it per case, reads `docker compose config` for the proxy's
    network, ports, key, upstream and members, the broker's and the gateway's
    URLs, requires typryx 0.4.0, wardryx 1.2.0 and tokenfuse 1.5.0 or later,
    wardryx 1.4.0 or later for the README's `when_absent: hold`, the one seeded
    rule (invariant 57) and one in the README that carries `when_absent: hold`, and
    refuses to report OK on no
    block, no proxy or no Docker; scenarios in
    `features/the-typed-risk-signal.feature`; teeth in
    `scripts/gates-have-teeth.sh`; CI's third install leg runs it for real on
    the stub. Not covered: a real backend (no signal measured from Jev or an own
    model), the signal under load, and `install.sh` on Debian by hand.)* `@claude 2026-12-19` (typryx#55): the proxy exports its counters at `/metrics` on `0.0.0.0:4331` of the same network (`TYPRYX_PROXY_METRICS_ADDR`, no published port), the installer reads them from the network and checks they are not reachable from the planes' network. (gate: `scripts/typed-risk-signal.sh`, two teeth cases `typed-risk-signal: ...`.)

23. **Every stream file on the bus is one heraldyx and idryx accept for its
    writer's source.** `@claude 2026-10-04`, from the estate audit's launcher
    spec (wave 1): heraldyx 0.3.0 and idryx 1.1.0 refuse an event whose `source`
    the file it came from may not carry, and say so once; nothing fails loudly
    and a plane's alerts just stop. The default is `<source>.ndjson` carries
    `<source>` for the fourteen registered sources, plus `tokenfuse-cloud.ndjson`
    and `tokenfuse-mcp.ndjson` carrying `tokenfuse`. Every file this launcher
    writes already matches, so no stream was renamed and `HERALDYX_STREAMS` and
    `IDRYX_STREAMS` stay unset: the repair for a mismatch is a rename, and a
    declaration widens what the box takes from anything that can create a file
    in the bus directory. @measured `heraldyx v0.3.0 -once over a scratch bus, file
    delivery` 2026-10-04: with real events on `tokenfuse.ndjson`,
    `tokenfuse-cloud.ndjson`, `tokenfuse-mcp.ndjson`, `typryx.ndjson`,
    `wardryx.ndjson` and (an earlier run) `agent-conform.ndjson` it raised the
    expected notices and no `foreign_source` or `unknown_stream`, and idryx v1.1.0
    logged `prev_hash chain intact: 2 event(s) chained` for `tokenfuse.ndjson`;
    `vouchryx.ndjson` was not exercised. The pairs, derived from compose.yaml: `tokenfuse.ndjson`
    (gateway), `tokenfuse-cloud.ndjson` (control plane) and `tokenfuse-mcp.ndjson`
    (broker) carry `tokenfuse`; `wardryx.ndjson`, `typryx.ndjson`,
    `vouchryx.ndjson` and `agent-conform.ndjson` carry their own name; idryx and
    `idryx-detect` load `tokenfuse:` from `tokenfuse.ndjson`. `@claude 2026-10-20`: one
    stream heraldyx reads is off the bus, the Keyryx witness's findings (invariant 54),
    and it is held by the same rule: `keyryx.ndjson` carries `keyryx`, a row heraldyx has
    from 0.8.0, so the gate requires that pin or later. `@claude 2026-11-25`: Keyryx custody's own stream (invariant 86) is
    on the bus, `keyryx-custody.ndjson` carrying `keyryx`, a row heraldyx has from 0.10.0;
    idryx is never told to load it.
    *(gate: `scripts/bus-names-match-their-source.sh`, which prints the table it
    judged; scenarios in `features/stream-files-match-their-source.feature`;
    teeth in `scripts/gates-have-teeth.sh`. The allowed table and the source each
    image claims are copies of what heraldyx, idryx and each producer carry, and
    nothing holds them equal: the claimed sources were read from each producer's
    source constant, not from a run of every plane, and a stream a plane
    writes that this launcher does not configure is not seen.)*

24. **The FinOps console is an optional add-on: the core stays the core, as
    shipped it cannot spend, and it can write exactly one file on the bus.**
    `@decided 2026-09-25` (paraphrased): an optional add-on joins the core by
    configuration alone and leaves the core unchanged, so a box that never
    enables it runs what it ran without it. `@claude 2026-10-07`: CostCrew, the
    FinOps console, is such an add-on. `costcrew` and its one-shot
    `costcrew-init` sit behind the `finops` profile and nothing else; the only
    way to start it is `docker compose --profile finops up -d costcrew`, typed
    by a person.
    1.4.0: the profile table in install.sh (invariant 50) names the profile once, in PROFILES_OPERATOR, so
    the installer never removes a running one and re-ups it at this run's pins. That table line is the only
    line of install.sh that names the add-on; a start, a `--profile finops`, or a row in PROFILES_INSTALLED is
    still refused by finops-is-opt-in.sh. `install.sh` has no flag for it and no line that names it,
    because the other ways of switching a profile on (`--profile`,
    `COMPOSE_PROFILES`) are each one line in a script that runs as root on
    somebody else's box, for a console that script has nothing to verify about.
    Nothing outside the add-on names it: it has its own one-shot rather than a
    mount in `init-volumes`, which every install runs, and a default and a
    `--profile finops` rendering of `compose.yaml` differ by exactly those two
    services and the `costcrewdata` volume.
    It reads the gateway's spend, read only, from focus-export's folders
    (invariant 80). The console cannot spend: no `-gateway`, `-gateway-openai` or
    `COSTCREW_GATEWAY*` is named for it, which the console itself reports as "cannot
    spend at all". The crew's model calls are the runner's, `costcrew-run`, in
    profile `crew`, which is started by a person and spends only through the gateway
    under a ceiling (invariant 60). The installer mints the runner's client key and
    validates its ceiling in the `identity-mint` and `costcrew-runner` blocks, and
    names the add-on nowhere else. Its stream is `/var/lib/stack/events/costcrew.ndjson` (genaryx keys
    its read offset off the stem) under `-stack-host ${RECORD_TRUST_DOMAIN}`,
    the one trust domain the record plane takes; `-stack-passports` (inside its
    own data volume, nothing here has a passports location) and `-stack-owner`
    (`COSTCREW_OWNER`, else `ALERT_TO`) are the pair the console refuses to start
    without, and with neither set it exits at start naming the owner. It runs as
    `10003:10003`, outside both bus uid families and the bus group, with no
    `group_add`, read-only, no capabilities, one pinned tag, so on a
    `root:10001 2775` bus it can create nothing and write the one 0644 file
    `costcrew-init` gave it, which the chain verifier reads through the "other"
    bits. Published on `127.0.0.1:8321` only, written as a literal: stack-caddy
    serves one site, baked into an image in another repository, so a second
    would change the core; no `-behind-tls` for the same reason. `@claude 2026-10-19`: costcrew 0.10.0 refuses a non-loopback
    `-addr` without `-behind-tls` or `-insecure-http`, so the console now starts with `-insecure-http`;
    the port stays on `127.0.0.1` and is reached through an SSH tunnel. Prompt data stays `masked`, the
    0.10.0 default, and the console's `.session-secret` rule is unchanged for this box. @measured
    `docker compose config` of origin/main's compose.yaml against this one,
    same fake `.env`, project path normalised, 2026-10-07: the default rendering
    is identical. @measured scratch compose project `finopstest` on Docker
    Desktop (arm64), `ghcr.io/taipanbox/costcrew:v0.3.0`, 2026-10-07: with no
    owner the console exits "a passport with no owner is not a valid document";
    with `ALERT_TO` set it served `/healthz` 200 with no redirect on
    `127.0.0.1:8321` and from a busybox on the compose network, published 39
    passports and wrote 26 lines to `costcrew.ndjson` (owned
    10003:10003, 0644); a busybox as 10003 could append to that file and was
    refused on `wardryx.ndjson`, on `agent-conform.ndjson` and on creating a
    file; `agent-conform:v1.1.0` as 10002 printed `PASS costcrew.ndjson (hash
    chain: 25 chained, 1 head(s))`; after `down` and `up` it published the
    passports again, logged `9 anomalies, 0 of them new` and left the file untouched.

    Its read-only root has a writable temp: a 128 MB tmpfs at `/tmp`. SQLite
    writes a VACUUM's working copy and a sort too big for memory to a temp
    file, and Go spools a large upload to one; with no writable directory
    SQLite answers `disk I/O error (6410)`, its "no temp path" error. Found by
    the v0.4.0 pin (#93): the first start over a v0.3.0 volume dropped the
    clear-text session tokens and then could not VACUUM their bytes out of the
    file, and said so only as a WARNING, so nothing went red. The gate takes a
    TMPDIR inside a volume mounted read-write as equally good. @measured
    `scratch compose projects on Docker Desktop (arm64), costcrew v0.3.0 with
    one signed-in session, then v0.4.0 on the same volume, origin/main's
    compose.yaml against this one` 2026-10-08: without the tmpfs, `WARNING: old
    session tokens were dropped but the database could not be vacuumed ...
    disk I/O error (6410)` and app.db 3,444,736 bytes; with it, no warning,
    `sessions_reset` journaled with `ended: 1`, app.db 3,284,992 bytes, the old
    cookie's 43 bytes found 0 times in app.db and in app.db-wal, the old cookie
    sent back to `/login` and a fresh sign-in served.
    *(gate: `scripts/finops-is-opt-in.sh`, subjects derived from the image name
    and from what the console waits for; `scripts/manifest-is-true.sh` lists the
    two services under `optional_addons` and requires the profile, an
    `install.sh` that never passes it and no `COMPOSE_PROFILES` line naming it;
    `scripts/bus-has-a-writer.sh` and `scripts/bus-names-match-their-source.sh`
    judge the add-on's volume and stream, reading `costcrew-init` as a preparer
    beside `init-volumes`; scenarios in
    `features/the-finops-console-is-an-optional-addon.feature`; teeth in
    `scripts/gates-have-teeth.sh`. Not covered: an `install.sh` run on Debian
    with the profile enabled afterwards, the console under a reboot, the UI in
    a browser, and anything on this box reading the passports it writes (the
    notifier mounts no passports directory, so an alert about a CostCrew agent
    names the agent and not the owner). The first start seeds a generated
    estate, not a bill of yours. Nor whether 128 MB is enough for the database
    a real box grows: at the limit one statement fails "database or disk is
    full", the console carries on.)*

25. **A public repository carries no quote of the owner.** `@decided
    2026-09-09` (paraphrased): in a public repository there is no verbatim
    quote of the owner, no provenance marker naming the owner and no sentence
    attributing a decision to the owner by name. A decision is still recorded,
    so a later reader does not re-derive it: `@decided YYYY-MM-DD` and a
    paraphrase in our own words, not edited afterwards. The verbatim words live
    in private places only. The owner's name as copyright holder or author is
    ownership, not a quote. This tree was already clean when the gate arrived
    (@measured `git grep` for the marker, Cyrillic and guillemets, 2026-10-08:
    none); the sibling stack-k8s was not, and the same script is its gate.
    *(gate: `scripts/no-owner-quotes.sh`, over every tracked text file: the
    owner's marker, any Cyrillic, any guillemet, and the owner's first name or
    surname outside a copyright, author or maintainer line; it refuses to report
    OK on no tracked text file; scenarios in
    `features/public-text-carries-no-owner-quotes.feature`; teeth in
    `scripts/gates-have-teeth.sh`, including a pass case for the owner as
    copyright holder. Not covered: a quote in English with no name beside it,
    and git history, which keeps whatever an earlier commit said.)*

26. **Closing a retained reservation is off by default, and when it is on the
    gateway and the console hold the same secret.** `@decided 2026-10-11`
    (paraphrased, recorded in tokenfuse): a retained reservation is closed by a
    person after a passkey assertion in the console, which mints a short-lived
    token the gateway verifies; both are keyed by one shared secret.
    `@claude 2026-10-12`: on this box that secret is the operator's choice. A
    default install leaves both sides off: compose hands the gateway
    `TOKENFUSE_CLOSURE_SECRET: ${CLOSURE_SECRET:-}` and the console
    `GENARYX_CLOSURE_SECRET_FILE: ${CLOSURE_SECRET_FILE:-}`, and each reads an
    empty value as off. `WITH_CLOSURE=1 ./install.sh` mints the secret once with
    `gen 48` into `.env` and writes the same bytes to `./closure/secret` (0400,
    uid 10001, the console's), which the console mounts read only at
    `/run/closure`. The file is written with `printf '%s'`: the console trims
    whitespace from it and the gateway reads its variable as given, so a
    trailing newline would make every token fail. The secret is never printed.
    A re-run keeps it; turning closing off is removing `CLOSURE_SECRET` and
    `CLOSURE_SECRET_FILE` from `.env`. It takes effect only with a tokenfuse
    image that serves `POST /v1/retained/close` and a console image that has the
    close command: tokenfuse v1.9.0 and console v1.1.34, pinned here since
    1.1.24, are the first that do, and an older image ignores the variable.
    *(gate: `scripts/closure-off-by-default.sh`, which refuses to report OK on
    no gateway, no console, no variable, no guarded mint or no write of the
    file; scenarios in `features/closing-is-off-by-default.feature`; teeth in
    `scripts/gates-have-teeth.sh`. A token minted by a real console and
    verified by a real gateway: @measured stack-k8s
    `evidence/closure-e2e/run.sh` (this compose file's wiring of the gateway,
    the control plane and the console, tokenfuse v1.9.0, console v1.1.34)
    2026-10-12, 29 of 29 twice. Not covered: a live install with
    `WITH_CLOSURE=1`, and a re-run that turns closing off.)*

27. **The gateway's agent firewall runs in enforce on every box, and one
    installer variable is the only way back.** `@decided 2026-10-13`
    (paraphrased): the launcher runs tokenfuse's agent firewall in enforce by
    default, shipped as its own change after a test stack; an operator keeps
    one switch to run it in shadow or off. `@claude 2026-10-13`: tokenfuse reads
    `TOKENFUSE_FIREWALL` as `enforce`, `shadow` or `off`, and reads any other
    value as its default, shadow, without a word
    (`crates/gateway/src/firewall.rs`, `from_env`, at tokenfuse v1.11.0), so a
    misspelt value would run shadow on a box that looked enforced. `@claude 2026-10-13`,
    correction: that holds for tokenfuse v1.11.0 only. From v1.11.1 a value outside the
    three words exits 2 before the listener binds (tokenfuse release notes, v1.11.1), so
    a misspelt value stops the gateway instead of running it in shadow. So every
    gateway service sets `${TOKENFUSE_FIREWALL:-enforce}` in `compose.yaml`, and
    `install.sh` refuses any value other than the three before it installs
    anything, writes a usable one to `.env`, and replaces the line an earlier run
    wrote. In enforce, tokenfuse withholds a model answer that asks a run for
    exec, write or network egress once the run carries an untrusted label, a
    secrets label with network egress, or the suspected-injection label
    (tokenfuse invariants 25 to 27 and 93). The model call has already happened
    and been billed by then, and the response-side judgment does not run on a
    streamed answer. The MCP broker, `focus-export` and the control plane are not
    gateways and do not read the switch.
    *(gate: `scripts/firewall-is-enforce.sh`, subjects derived from compose.yaml's
    own image and command lines like invariant 13's; it requires the default to
    be exactly `${TOKENFUSE_FIREWALL:-enforce}`, lifts the `# firewall-mode:`
    block out of install.sh and runs it per case, and reads `docker compose
    config` for enforce, shadow and off; it refuses to report OK on no gateway
    service, no installer block or no Docker; scenarios in
    `features/the-agent-firewall-is-enforce-by-default.feature`; teeth in
    `scripts/gates-have-teeth.sh`. Not covered: that a running gateway withholds
    a call under enforce, which needs a live stack; the streamed path; the
    broker's own taint decisions under enforce; and whether an operator keeps the
    switch set.)*

28. **Personal data in prompts and tool arguments is recorded in shadow by
    default, on every box, and one installer variable is the only way to move
    it.** `@decided 2026-10-13` (paraphrased): the launchers run TokenFuse's two
    PII scanners, the gateway's and the MCP broker's, in shadow by default, and an
    operator keeps one switch to move them to off, mask or block. Shadow records
    and forwards: the prompt or the tool arguments go on unchanged. The gateway
    adds an `x-fuse-dlp` note (the kinds and a count, never the values) to its
    response and logs nothing; the broker logs a warning and, on a tool response,
    marks `_tokenfuse.dlp_pii`. Neither is an event on the bus. `@claude
    2026-10-13`: TokenFuse reads an unset or unrecognised value as off without a
    word (`crates/gateway/src/defaults.rs`, `dlp_pii_mode_from`, and the broker's
    `TOKENFUSE_MCP_DLP_PII` in `crates/gateway/src/main.rs`, at tokenfuse v1.11.0,
    the tag this launcher pins), so a misspelling would silently switch detection
    off. `@claude 2026-10-13`, correction: that holds for tokenfuse v1.11.0 only. From
    v1.12.0 a set value outside the accepted words exits 2 before the listener binds
    (tokenfuse release notes, v1.12.0, invariant 98); an unset value still takes the
    `shadow` default that compose supplies. Every gateway sets `TOKENFUSE_DLP_PII` and
    the MCP broker sets
    `TOKENFUSE_MCP_DLP_PII`, each from `${TOKENFUSE_DLP_PII:-shadow}` in
    `compose.yaml`. `install.sh` section 0e refuses any value outside off, shadow,
    mask and block before it installs anything. *(gate:
    `scripts/pii-is-shadow.sh`, which lifts the `# pii-mode:` block out of
    install.sh and runs it per case, checks the validation runs before the first
    package install, reads `docker compose --profile typed config` for the
    default, off and block, and refuses to report OK on no subject, no block or no
    Docker; 18 teeth cases in `scripts/gates-have-teeth.sh`. Not covered: a live
    call recording a finding, the streamed path, mask and block against a real
    provider, and whether an operator keeps the switch set.)*

29. **Client keys and the identity map come in as files, the gateway image reads
    them before anything restarts, and a re-run keeps them.** `@decided
    2026-10-13` (paraphrased): the installer takes the gateway's client keys and
    identity map as files that a person or an onboarding agent prepares; keeps
    them across re-runs, never rotating a secret or dropping the map; checks them
    before anything restarts, refusing an unknown unit, an empty file and a map
    that names a key with no secret; mounts the map read only into the gateway;
    and ends by saying which header an agent sends.

    `@claude 2026-10-13`, the shape chosen. `CLIENT_KEYS_FILE` holds one
    `secret:key_id` per line, the line the console's Onboard tab prints (blank
    lines and `#` comments ignored), and `IDENTITY_MAP_FILE` is tokenfuse's map
    (docs/20). Files rather than keys minted here: the onboarding side already
    mints a secret per agent and hands it over, and a second minter would be a
    second copy of every secret to deliver. The keys go into `.env` (0600) as
    `GATEWAY_CLIENT_KEYS`, single-quoted, because a secret may hold `:~:` and a
    shell that sources `.env` expands that `~`; they are never printed. The map
    is copied to `./identity/identity.json`, 0444 like `policy.yaml` (it holds no
    secret, and a bind mount keeps host ownership, so any uid can read it), and
    compose mounts `./identity` read only at `/etc/tokenfuse/identity`. Compose
    passes both as `${...:-}`, which tokenfuse reads as off, so a box that gave no
    file runs as before.

    Checked twice, and nothing is written until both pass. Section 0f, before a
    package is installed, is what a shell can check with no JSON parser: each file
    readable, regular, not empty, no NUL byte, at most 256 KiB (keys) or 1 MiB
    (map); each key line split on its LAST colon as tokenfuse splits it, a secret
    of 24 to 256 of `A-Z a-z 0-9 . _ ~ + / = @ : -` and a key id of 1 to 128 of
    `A-Z a-z 0-9 . _ -`, so no comma, quote, dollar or space reaches `.env` or
    the spec; no secret given twice; the map starts with `{`; a value an earlier
    run left in `.env` held to the same grammar; a refusal names the line, never
    the secret. Section 3e, once the images are on the box and before anything
    starts, hands the pair to the gateway image compose resolves for
    `tokenfuse-gateway`, in a throwaway container with no network and the uid it
    runs as, so tokenfuse's own parser is the judge, not a copy of it here.
    Refused: whatever it would exit 2 on (an unknown unit, a bad pattern, a
    non-positive budget, invalid JSON), and three things it only warns about and
    then runs with: a map that configures nothing (an empty file and `{}` read as
    no map at all), a map `key_id` no client key carries, and a client key the map
    does not bind, which under strict=enforce is refused 403 on every call. This
    launcher never sets `TOKENFUSE_IDENTITY_STRICT`; tokenfuse's default is
    enforce (its invariant 37). A re-run that names no file keeps both and checks
    them again; one that names a file replaces what it names and is checked
    against the kept other half; a changed map restarts the gateway, which reads
    the map only at start. Turning either off is removing its `.env` line.
    `@claude 2026-10-17`: that holds for the map only now. Invariant 35 makes the
    keys required on the gateway every box runs, mints them when no file is given,
    and writes `TOKENFUSE_IDENTITY_STRICT: enforce` out on every gateway, so the
    sentence above about this launcher never setting it is history; a map can no
    longer come without keys.

    Section 8 reads the running gateway: its own start-up lines, and two calls it
    must refuse 401 (no key, an unknown key). It names no agent, because a
    mismatch is a high-severity event on the bus and an installer must not page
    its operator on every run; CI's `identity` leg sends that call. Felyx, the
    console's copilot, sends an `x-fuse-key` only when `GENARYX_COPILOT_FUSE_KEY`
    is set (invariant 16; a console from v1.1.44 on, where v1.1.36 sent none), so
    with client keys on and that key empty its calls are refused 401; when
    `GENARYX_COPILOT_KEY` is set the closing report says which of the two the box
    has. @measured `scratch compose project from this
    compose.yaml (tokenfuse v1.11.0, wardryx v1.3.0, a python stub as the
    upstream), .env and ./identity prepared by this block, curl from the compose
    network` 2026-10-13: no key 401 `unauthorized`; an unknown key 401; the
    treasury key as a research agent 403 `identity_mismatch`
    (`agent_id_not_allowed`); the treasury key with no agent id 403
    (`agent_id_missing`); each key as its own agent 200 from the stub; a re-run
    naming no file left `.env` and the map byte for byte; a wider map stayed out
    of force through `up` (403) and was in force after the restart (200); with the
    keys taken out, section 8's call was answered 400 `identity_required` and 402
    with an agent id, never 401, so its check goes red on a gateway that does not
    hold the keys.
    *(gate: `scripts/identity-files-are-checked.sh`, subjects derived from
    compose.yaml's image and command lines like invariant 13's; it lifts the
    `# identity-files:` block out of install.sh and runs the first half per case
    against hostile files and the second half against the pinned gateway image
    and against that image with its ENTRYPOINT emptied, the shape BUILD_FROM_SOURCE
    builds,
    reads the call order in install.sh and `docker compose config`, and refuses
    to report OK on no gateway, no block, no Docker or no image; scenarios in
    `features/client-keys-and-the-identity-map.feature`; teeth in
    `scripts/gates-have-teeth.sh`; CI's `identity` install leg runs install.sh
    twice with both files and asserts 401, 401, 403 `identity_mismatch` and a 402
    past identity. Not covered: the unit budget refusing a call at its monthly
    cap, a box with more than a few keys, a hand-edited `./identity/identity.json`
    (read only at the next start, and only re-checked by the next install.sh
    run), Felyx calling with a key (measured by hand once, invariant 16, not
    gated), and stack-k8s, which has none of this yet.)*

    One block, every door. `@claude 2026-10-14`: the OpenAI door (invariant 32)
    takes a keys file and a map of its own, and they are checked by this same
    block, run for that door by name: `identity_door main` or `identity_door
    openai` names the input variables (`CLIENT_KEYS_FILE` or
    `OPENAI_DOOR_CLIENT_KEYS_FILE`, and the two map variables), the `.env` lines
    (`GATEWAY_CLIENT_KEYS` or `OPENAI_DOOR_CLIENT_KEYS`), the directory
    (`./identity` or `./identity-openai`), the service, and the wire and upstream
    the check container starts with (the gateway refuses the openai wire with no
    upstream). Each door's state is kept under its own name when the other is
    named (`printf -v` and `${!name}`, which bash 3.2 has), and the check now
    requires the container's own `serving one door` line to name the door's route,
    so a check started on the other wire is refused. Not a copy per door: two
    copies of a security check drift apart (stack-k8s GOTCHAS 101).
    *(gate: `scripts/identity-files-are-checked.sh` reads the doors from
    identity_door's own case labels and runs sections A to E once per door, and
    requires every gateway in compose.yaml to be exactly one door's service; it
    also runs one process through both doors and back and requires each to keep
    its own state; teeth for the door dimension in `scripts/gates-have-teeth.sh`)*

30. **A check reports the box, not which of two processes finished first.**
    `@claude 2026-10-13`, from upgrading an installed box to v1.1.32. `install.sh`
    runs under `set -o pipefail`, and several of its verification checks read a
    container's log through a pipe: `docker compose logs <service> 2>&1 | grep -q
    <line>`. `grep -q` exits at its first match, compose is still writing, meets
    the closed pipe and exits 255, and pipefail fails the pipeline although the
    line was in the log. @measured `set -o pipefail; docker compose logs
    tokenfuse-gateway 2>&1 | grep -qF 'client auth: ON (3 key(s))'` five times on
    a Debian 13 box (Docker 26.1.5, Compose 2.26.1), 2026-10-13: exit 0, 255, 255,
    0, 255; the same without `-q`, where grep reads everything: 0 five times. Two
    installs on that box reported `FAIL client keys: the gateway holds 3` and
    `FAIL identity map: the gateway reads it` on a healthy gateway, while CI on
    GitHub's runners happened to pass. The negative form, `! docker compose logs
    ... | grep -qE '<a bad line>'`, reads ok with the bad line present: the 255
    fails the pipeline and `!` turns that into a pass. `@claude`: that direction
    was reproduced with a stub `docker` (below), not seen on the box.

    So `check()` and `check_log()` evaluate a command string in a subshell with
    pipefail off, and a pipeline's verdict is its reader's, the last command's:
    the line was there, or it was not. Once, in the helpers, so a check added next
    month cannot bring the race back. A producer that cannot run at all leaves the
    reader nothing to find, so a positive check still FAILs; the one negative log
    check (`identity map: every key is bound ...`) reads ok on an unreadable log
    and is paired, on the same log, with a positive one that does not. The
    installer's own `if` that asks whether a service exists is `compose_has`,
    which reads the service list to its end before it looks, because a wrong "no"
    there skips a whole group of checks and the run still ends "every check
    passed".
    *(gate: `scripts/checks-survive-a-closed-pipe.sh`. It lifts the
    `# check-helpers:` and `# compose-has:` blocks out of `install.sh` and runs
    them under `set -euo pipefail` against a stub `docker` on PATH that prints a
    log (the line first, then four megabytes) and, like compose, exits 255 when its
    reader goes; it first shows the stub breaks the unwrapped pipeline every time.
    It extracts every `check` and `check_log` of `install.sh` that reads a log or
    the service list through a pipe, as written, and runs each in six situations (a
    healthy box, a silent log, nothing running, unreadable logs, a refused line in
    both logs, a refused line in the gateway's): a positive check must be ok on the
    line and FAIL without it, a refused line must never read ok. A log check added
    without a case here, or a case whose check is gone, is reported. It also
    refuses any other line that pipes `compose logs` or `compose ps` into an
    early-exit reader. Refuses to report OK on no helper block, no check or a stub
    that did not break the pipe. Scenarios in
    `features/the-install-report-matches-the-box.feature`; teeth in
    `scripts/gates-have-teeth.sh`. Not covered: a Compose or a Docker other than
    the pair measured; a log wording that no longer matches the running tokenfuse
    (the fixtures carry the phrases `install.sh` looks for, not tokenfuse's whole
    lines); a short command (`docker port`, `curl`) piped into `grep -q`, which the
    helpers also make safe but this gate does not run.)*

31. **A secret is minted from a bounded read, so minting one ends on its own
    whatever SIGPIPE is set to.** `@claude 2026-10-14`, from a pre-push hook that
    hung on a Mac. The idiom `tr -dc A-Za-z0-9 </dev/urandom | head -c N` reads a
    stream that never ends, and only the pipe head closes stops tr. Git runs a
    hook with SIGPIPE ignored, so tr's next write just fails: macOS's tr never
    exits, and GNU tr exits printing `write error: Broken pipe`. @measured on
    macOS 2026-10-14: `perl -e '$SIG{PIPE}="IGNORE"; alarm 5; exec @ARGV' bash -c
    'LC_ALL=C tr -dc A-Za-z0-9 </dev/urandom | head -c 5'` was killed by the
    alarm at 5 s (exit 142), and so were install.sh's `gen 40` and
    `scripts/delegation-key-reused-on-rerun.sh`, whose own copy of the generator
    was that line (the hook hung there); in debian:12-slim (GNU coreutils 9.1),
    install.sh's `gen 40` under `trap '' PIPE` returned 40 characters and printed
    `tr: write error: Broken pipe`, three runs of three. install.sh runs on
    Debian or Ubuntu, where tr exits, so no install was stuck; the gates and the
    hook on a Mac were.

    So `gen` reads 4096 bytes with `head -c`, keeps the 62 characters with tr
    (about 990 on average; the longest secret asked for is 64), and cuts to N in
    bash: nothing closes a pipe early, so nothing depends on what SIGPIPE is. Its
    length check still refuses a short value. It lives once, between the
    `# gen:` markers, and the gate that mints keys with it lifts it rather than
    keeping a copy.
    *(gate: `scripts/gen-is-bounded.sh`. In install.sh, `.githooks/*` and
    `scripts/*.sh`, every read of `/dev/urandom` in code (not a comment, not a
    message) is the file operand of `head -c <count>`. A control first runs the
    unbounded line with SIGPIPE ignored and a 3 s bound and requires it either not
    to end or to write to stderr, so the harness is known to reproduce the fault.
    Then every `gen()` defined in those files is run with SIGPIPE ignored and a
    10 s bound, 20 times for each length install.sh asks for: each run must end,
    exit 0, print exactly N of A-Za-z0-9 and nothing on stderr, and no value may
    repeat. Refuses to report OK on no `gen`, no length or no read.
    `scripts/delegation-key-reused-on-rerun.sh` refuses on no `# gen:` block.
    Scenarios in `features/a-secret-is-minted-whatever-sigpipe-is.feature`; teeth
    in `scripts/gates-have-teeth.sh`. Not covered: a generator that is not named
    `gen`, a read of the random source by another path (`/dev/random`,
    `openssl rand`), and the randomness itself, which only "no value repeats in
    100 runs" touches.)*

32. **The OpenAI door is opt-in, a gateway like the first in every hardened
    setting, on keys and a map of its own, on the operator's bind, and never on a
    box that did not ask for it.** `@decided 2026-10-13` (paraphrased): an opt-in
    second tokenfuse gateway serves the OpenAI wire on port 4110, in front of an
    OpenAI-compatible upstream the operator chooses, with every hardened setting
    the first gateway has; the notifier and the identity plane read its stream as
    tokenfuse through a built-in row each of them ships (heraldyx v0.5.0, idryx
    v1.2.0), so invariant 23 stays as written and no stream declaration is set on
    the box; and it takes a keys file and an identity map of its own rather than
    the gateway's, because a unit's month counter lives in one gateway process
    (tokenfuse docs/20) and a unit in both maps would get its cap once on each
    door.

    `@claude 2026-10-14`, the shape. compose.yaml's `tokenfuse-gateway-openai`
    runs the gateway's own image default and bare command, so every gate that
    derives its subjects from those lines judges it, behind `profiles:
    ["openai-door"]`, with every hardened line written out in its own block, not
    through a YAML anchor. It sets `TOKENFUSE_WIRE: openai`, publishes
    `${GATEWAY_BIND:-127.0.0.1}:4110:4100`, exports to
    `tokenfuse-openai.ndjson`, keeps `traces/gateway-openai` (both made by
    `init-volumes` on every box), reads its map from `./identity-openai`, and sets
    no delegation or closure variable (a hand-off proof's DPoP `htu` is checked
    against the 4100 origin, and the console closes reservations through one
    gateway). Its keys are `${OPENAI_DOOR_CLIENT_KEYS:-}` and its map
    `${OPENAI_DOOR_IDENTITY_MAP:-}`; its upstream is
    `${OPENAI_DOOR_CLIENT_KEYS:+${OPENAI_DOOR_IDENTITY_MAP:+${OPENAI_DOOR_UPSTREAM:-}}}`,
    empty unless keys and a map are set, and tokenfuse refuses to start with no
    upstream, so a door started by hand without them does not open. Not
    `${VAR:?}`: compose interpolates every service, a profile's too, so a
    required variable on the door stops `docker compose up` on every box that
    never asked for it. @measured `docker compose config` of a two-service file
    whose profile-only service sets `${DOOR_X:?}`, Docker Compose v5.6.0 on
    macOS, 2026-10-14: "required variable DOOR_X is missing a value" with the
    profile off. @measured the nested `:+` form in `docker compose --profile door
    config` under Compose v2.22.0, v2.26.1 and v2.29.1 (images docker:23.0-cli,
    docker:26.0-cli, docker:24.0.9-cli) and v5.6.0, 2026-10-14: the upstream with
    all three set, empty with any one unset. @measured `docker run --rm
    --network none -e TOKENFUSE_WIRE=openai -e TOKENFUSE_UPSTREAM=
    ghcr.io/taipanbox/tokenfuse:v1.13.1 /usr/local/bin/tokenfuse`, 2026-10-14:
    exit 2, "refusing to start: TOKENFUSE_UPSTREAM is not set" (the gate re-runs
    this on every pass).

    install.sh section 0g reads `OPENAI_DOOR` (1 on, 0 off, unset keeps what
    `.env` saved) and, before any package is installed, refuses the door without
    `OPENAI_DOOR_UPSTREAM` (http or https, a host, no credentials, query or
    fragment, ending in `/chat/completions`), without a keys file and without a
    map (given now or kept in `.env`), and refuses a door setting given with the
    door off; a refusal never echoes the upstream. The door's files go through
    section 0f's block by name (invariant 29). Section 3e checks the gateway's
    pair, then the door's with the image compose resolves for the door, then
    compares the two maps with python3 in a throwaway, network-less container of
    the console's image (@measured `docker run --rm --network none --entrypoint
    python3 ghcr.io/taipanbox/genaryx-console:v1.1.44 -c ...`, 2026-10-14: Python
    3.12.15) and refuses two that declare one unit id, removing both staging
    directories; only then is either written. Both profile lists gain
    `--profile openai-door` on a line `DOOR_ON` decides; off, the container is
    removed by name after `up` (a profile's container survives an `up` that does
    not name it); a new door map restarts the door. Section 8, on every box that
    asked and never skipped there, asks the door what it asks the gateway: 4110 on
    the bind and loopback refusing on a one-address bind, the published rule, the
    wire, the export line, the ceiling line, its keys and map, and 401 with no key
    and with an unknown key. The closing report says a metered upstream bills
    whoever's key the caller sends. `OPENAI_DOOR=0` drops `OPENAI_DOOR` and keeps
    the door's other lines.

    The limits, named rather than implied. The door's traces are not in the FOCUS
    export (`focus-export` reads `traces/gateway`, stack-single#61). The console
    reaches one gateway's admin routes, so a 4110 run shows in the Cloud and on
    the bus and not in the console's runs view. Counters are per gateway process:
    a unit is counted by its door alone (hence distinct units), and a run id used
    on both doors gets a run budget on each, two budgets. A metered upstream is
    billed to whoever's key the caller sends; budgets limit the spend, not whose
    account pays. The door holds the gateway's admin, declassify, Cloud and
    wardryx credentials, so it has the gateway's blast radius. stack-k8s and
    stack-up have no door, and nothing there pre-creates `tokenfuse-openai.ndjson`.
    *(gate: `scripts/openai-door.sh`: the door's compose block against the
    gateway's, the installer block run per case, two maps sharing a unit against
    the pinned gateway and console images, the order in install.sh, the resolved
    configuration with and without the profile, and the pinned image refusing an
    empty upstream; refuses to report OK on no door service, no block, no Docker
    or no image. The firewall, PII and run-budget gates read the resolved
    configuration with `--profile openai-door` and require every gateway section A
    found; `scripts/bus-has-a-writer.sh` and
    `scripts/bus-names-match-their-source.sh` (row `tokenfuse-openai.ndjson ->
    tokenfuse`, and readers pinned at or after the releases that carry it) hold
    its stream; `scripts/checks-survive-a-closed-pipe.sh` runs its log checks.
    Scenarios in `features/the-openai-door.feature`; teeth in
    `scripts/gates-have-teeth.sh`; CI's `openai-door` install leg runs install.sh
    twice with the door on against a stub upstream on the runner, asserts 401,
    401, 403 `identity_mismatch`, 402 and a 200 whose upstream received the
    caller's own Authorization, and turns the door off. Not covered: a real
    metered upstream, a streamed call through the door, a box with a one-address
    bind, `docker-compose` v1, and the forge upgrade from its hand-written
    override, which is an operator step.)*

33. **`status` reads the installed stack and changes nothing.** `./install.sh status`
    runs the verification list section 8 runs, from one function, `stack_checks`,
    which both callers run, against a stack that is already up. It installs,
    pulls, starts, stops, restarts and removes nothing, issues no device, sends no
    mail, and writes nothing to the event bus: the checks that would are marked
    `install_only` and print as `skip` under status. It refuses a directory with no
    `.env` before it calls any tool. `@claude 2026-11-07`, with invariant 67: it ends 0
    when every check passed, 1 when a check failed, and 2 when it could not measure: no
    `.env`, a `.env` this user cannot read (it is 0600, so status runs as root), no keys in
    it, no compose, a Docker that does not answer, no stack network. A 2 from any of these
    stops before a check runs, so no line talks about a box nothing read. *(gate:
    `scripts/status-is-read-only.sh`, a stub docker, curl, apt-get, systemctl, ufw and
    cosign that log every call, a list of the docker verbs status may use, and a run with
    Docker down and with the network gone; 17 teeth cases in
    `scripts/gates-have-teeth.sh`; scenarios in
    `features/status-checks-the-installed-stack.feature`.)*

34. **Docker watches every service that exposes a health path, and no distroless
    one.** Each service the installer probes at `/healthz` (the gateway, the
    OpenAI door, the cloud and the console) has a compose healthcheck that asks the
    same path on the port it listens on, with a tool its image already has (bash's
    `/dev/tcp`). `wardryx`, `idryx`, `typryx-wardryx-proxy` and `vouchryx` are
    distroless and carry no healthcheck, by a list in the gate. *(gate:
    `scripts/health-checks-are-declared.sh`, 6 teeth cases; scenarios in
    `features/docker-watches-the-services-with-a-health-path.feature`.)*

35. **The gateway never answers an unnamed caller: it requires client keys on
    every box, its identity map is strict, and a box given no keys file gets keys
    the installer mints, each bound to its own agent ids.** `@decided 2026-10-17`
    (paraphrased): close the agent-security findings of the 2026-10-17 review,
    starting with the defaults; here finding F-001's launcher half. `@claude
    2026-10-17`: with `TOKENFUSE_CLIENT_KEYS` unset tokenfuse admits every caller
    and takes `x-fuse-agent-id` as written, so an agent could speak as another and
    take its policy, its budget and its place in the record; compose passed
    `${GATEWAY_CLIENT_KEYS:-}` and the installer set keys only from an operator's
    file (invariant 29).

    So compose passes `TOKENFUSE_CLIENT_KEYS: ${GATEWAY_CLIENT_KEYS:?...}` on the
    gateway every box runs (the declassify key's shape, invariant 19; the OpenAI
    door keeps `:-` because compose reads a profile's variables on every box, and
    its upstream already keeps it shut), and `TOKENFUSE_IDENTITY_STRICT: enforce`
    on every gateway, written out rather than left to tokenfuse's default. The
    built-in callers of the metered doors, read from compose.yaml, are one: Felyx,
    the console's copilot, which presents `GENARYX_COPILOT_FUSE_KEY` (genaryx
    invariant 24, console v1.1.45 on). Given no keys file, `install.sh` (the
    `# identity-mint:` block after section 0f) mints two keys: `felyx`, bound to
    exactly `agent://<td>/genaryx/felyx` in unit `console`, its secret
    `GENARYX_COPILOT_FUSE_KEY` in `.env`; and `agents`, bound to
    `agent://<td>/agents/operator` (until invariant 92, `agent://<td>/agents/*`)
    in unit `agents`, its secret `GATEWAY_AGENT_KEY` in
    `.env` and in `$STACK_DIR/agent-key` (0600), whose path, never the value, the
    closing report prints with the namespace and the headers. `<td>` is
    `RECORD_TRUST_DOMAIN` (`.env`, else the environment, else `local`, compose's own
    default for Felyx's id), refused before any package unless it is a name. The
    agents' pattern stops short of Felyx's id. The map carries no
    prefixes: it binds and attributes (since invariant 93 every minted unit carries a monthly budget).

    A secret already in `.env` is never rewritten; an absent or empty one is minted
    with `gen 40`. The spec and the map are rebuilt from `.env` on every run, the
    same bytes each time, and pass through section 3e like an operator's files, so
    the gateway image reads them before anything restarts and a re-run restarts
    nothing. `GATEWAY_IDENTITY_MINTED=1` marks the keys as the installer's. An
    operator's own files replace them, both together on a minted box (the minted map
    binds the minted key ids only); a map with no keys, and a map-only box, are
    refused before anything is installed, naming what to give. Section 3c's pull and
    3e's image lookup read the configuration before the keys are written, so each
    hands compose a stand-in for that read alone. Section 8 checks the agents' key
    file (0600, the key `.env` holds) and that Felyx holds its key, bound to the id
    the console names it with; it names no agent, and CI's install legs send the
    calls. `./install.sh status` refuses a `.env` with no keys, naming the re-run.
    Breaking, on purpose: an agent that called with no key is refused 401 after the
    first run of this release, and `docker compose up` on a `.env` from before it
    stops at the missing variable.
    *(gate: `scripts/metered-doors-require-keys.sh`: the compose subjects from their
    image and command lines, the resolved configuration with and without the keys,
    the lifted `# gen:`, `# identity-files:` and `# identity-mint:` blocks run in
    scratch directories (first install, re-run, a Felyx key set by hand or empty, the
    trust domain, the operator's own keys, the four refusals, the operator taking
    over), the minted pair read by the pinned gateway image, and the order in
    `install.sh`; refuses OK on no gateway, no mint block or no Docker;
    `features/the-metered-doors-need-a-key.feature`; teeth in
    `scripts/gates-have-teeth.sh`; CI's install legs call the gateway with and
    without the minted keys. Not covered: one key for all of the operator's agents
    (an agent holding it can speak as any id under `agents/`), rotation (empty a
    line and re-run), a hand-edited minted map (rebuilt on the next run), stack-k8s
    and stack-up.)*

36. **The MCP broker blocks raw secrets and flagged tool listings, and asks the
    policy plane about every tool call, failing closed.** `@decided 2026-10-17`
    (paraphrased, as invariant 35); here finding F-009's launcher half. `@claude
    2026-10-17`: unset, tokenfuse's broker runs `TOKENFUSE_MCP_DLP` shadow (it
    forwards a raw secret it found in tool arguments), `TOKENFUSE_MCP_SCAN` warn
    (it passes a tool listing its scanner flags) and its wardryx hook off, and this
    launcher set none of them, so a denied tool was called and a raw AWS key id was
    forwarded (the review's live rows G5.6 and G6.6, 2026-10-17). So the broker sets
    DLP and the scan to `block`, `TOKENFUSE_WARDRYX_MODE` to
    `${TYPED_RISK_WARDRYX_MODE:-enforce}`, `TOKENFUSE_WARDRYX_URL` to
    `${TYPED_RISK_WARDRYX_URL:-http://wardryx:8090}` (the typed risk signal still
    points it at its proxy, invariant 22), `TOKENFUSE_WARDRYX_FAILMODE: closed` and
    a required `TOKENFUSE_WARDRYX_KEY`. Every `tools/call` therefore carries
    `x-fuse-agent-id`, `policy.yaml` judges tool calls, and an unreachable policy
    plane refuses them. A `{{secret:NAME}}` handle is not a raw secret and resolves
    as before. `TOKENFUSE_MCP_LOCK` stays unset: pinning tool definitions needs a
    lock file somebody approved. @measured scratch compose project from this
    compose.yaml (`docker compose -p ssbroker --profile typed up -d init-volumes
    policy-db wardryx typryx tokenfuse-mcp-broker`, tokenfuse v1.14.0, typryx
    v0.4.1, wardryx v1.5.0, probed from a busybox on its network) 2026-10-17:
    `tools/list` 200 with typryx's tools under the block scan, an `ask` with an agent
    id answered, without one 400, a raw AWS example key id `-32002`, no broker key
    401, `shell_exec` for a drill identity `-32004` by the starter policy, and with
    wardryx stopped `-32004 ... failmode=Closed applied`.
    *(gate: `scripts/broker-blocks-raw-secrets.sh`: the compose subjects from their
    image and `mcp-broker` command, the resolved configuration with nothing set, and
    the image compose resolves run with those switches and no network, which must
    refuse a raw AWS key id `-32002` and a harmless call `-32004` closed; refuses OK
    on no broker, no Docker or an image that never answered;
    `features/the-mcp-broker-blocks-raw-secrets.feature`; teeth in
    `scripts/gates-have-teeth.sh`. Not covered: the scan's block mode in the running
    image (no upstream serves it a poisoned listing here; held by the static and
    resolved halves and the measurement above), tool pinning, a real typed backend
    behind the broker, and stack-k8s's broker manifest.)*

37. **The gateway's policy-plane key is a `pep`, on a new box and on a box re-run.**
    `@decided 2026-10-18` (paraphrased, from the wardryx 2.0.0 release that
    closes the policy-plane findings of the 2026-10-17 review): an enforcement
    point asks for decisions and does not rewrite policy, so the release refuses
    a viewer key on `POST /v1/decide` and `POST /v1/filter-tools`. `@claude
    2026-10-18`: the gateway, the MCP broker and scopyx present this one key on
    every governed call, and with failmode closed a refused decision refuses the
    call, so a viewer key would refuse every governed call the moment wardryx took
    the new image. install.sh mints the entry as `:default:pep`, and a `.env`
    minted before this release keeps `viewer` on every re-run, which leaves
    `.env` as is. So `wardryx_gateway_role` (between the `# wardryx-role:`
    markers) rewrites that one entry, role only, before the first `up`: the
    secret, the org, an agent list, every other entry and every other line stay
    byte for byte, and the admin key is never rewritten.
    *(gate: `scripts/wardryx-gateway-key-is-pep.sh`: the fresh `.env` line gives
    the gateway's key `pep` and no line in install.sh gives it `viewer`; the
    lifted block, run in scratch `.env` files, moves the gateway's own entry and
    nothing else, leaves a `pep` entry, a key that only begins with the gateway's
    secret and a `.env` with no gateway line alone, and creates no `.env`; the
    call comes before the first `up`. Scenarios in
    `features/the-gateway-key-is-a-pep.feature`; nine teeth cases in
    `scripts/gates-have-teeth.sh`. Not covered: that wardryx 2.0.0 answers `pep`
    on `/v1/decide` (the install's own checks, which CI's install.yml runs on a
    fresh runner, not run here), and an `.env` edited by hand to hold a second
    gateway entry.)*

38. **An agent has no route out of the box except through the doors, and no
    plane is on an agent's network.** `@decided 2026-10-18` (paraphrased, wave 1
    of the 2026-10-17 agent-security review, design decision D6 a: containers
    only, with no host firewall change): an agent that could reach a
    model provider directly did not need the metered gateway, because every
    container shared one network with a route to the internet (finding F-014).
    `@claude 2026-10-18`: the networks are declared in compose.yaml. `edge` is
    the one network with a route out, and its members are the services that need
    the internet, listed in `scripts/network-membership.sh`. `agents` is internal
    and holds only the doors (the two gateways and the MCP broker), the console
    and costcrew; since invariant 55 neither scopyx nor the browser is on it. `core` is internal and holds the planes.
    `guests` is internal and holds guest-door alone, where containers of other projects reach the doors, and
    `callbacks` is internal and holds guest-callback alone, where the stack calls such a container back (invariant 77).
    `risk-signal` is internal, as it was in use, now declared so. `front` is not
    internal and has masquerade off, so a published port reaches the host without
    a route out. The browser is on `browser-broker`, `edge` and `browser-policy`, not on
    `core`; `browser-policy` is internal and holds exactly scopyx-browser and
    wardryx, the browser's one path to a decision, and `browser-broker` is
    internal and holds exactly scopyx-browser and the MCP broker. typryx and
    its risk-signal proxy also get `edge`, through `compose.override.yaml`, only
    when `TYPED_MODE` is `jev` or `own-model`; install.sh writes that file and no
    other. The host firewall is not touched (design decision D6 a).
    `.github/workflows/install.yml` runs a container on `agents` on a fresh runner:
    it must reach the gateway, and must not resolve or reach example.com or
    1.1.1.1, or reach wardryx by name, after a positive control on `edge`. A second
    container, on `browser-policy`, must reach wardryx and neither the gateway nor
    example.com.
    *(gate: `scripts/network-membership.sh`: the resolved configuration against
    the table in the gate, for the stock box and each egress choice, the network
    properties, the install probes present; teeth in `scripts/gates-have-teeth.sh`;
    scenarios in `features/the-agent-networks-are-internal.feature`. Not covered:
    a container failing to reach the internet on the fresh runner is proven only
    by that workflow step, and it has not run yet; the `front` network's masquerade
    behaviour was measured on Docker Desktop only; the browser's own route over
    `edge` is open by design; and no fetch through the `egress-browser` profile has
    been decided by wardryx in CI, only the network path to wardryx is checked.)*

39. **The provider key is held by the gateway, read from a file, and no agent-facing
    service carries it.** `@decided 2026-10-18` (paraphrased, wave 1 of the
    2026-10-17 agent-security review, its design section 2 and decision D9): an
    agent that holds the provider key can call the model with no gateway in the
    way, and the gateway used to forward whatever key a caller sent (finding F-002).
    So each door reads its provider key from a file, `TOKENFUSE_UPSTREAM_KEY_FILE`,
    that the installer writes mode 0400 and owned by that door's own uid (20010 for
    the Anthropic door, 20011 for the OpenAI door, as compose.yaml runs them; until
    1.3.1 it was uid 10001 and the gateway could not read it), mounted read only into
    that door alone: `./upstream/anthropic` for the
    Anthropic door, `./upstream/openai` for the OpenAI door. `@claude 2026-10-18`:
    the agent presents its gateway credential and the door supplies the provider
    credential. Once the key is held, a caller's own provider key is refused 401
    `provider_credential_refused` (tokenfuse invariant 122, tokenfuse v1.16.0). The
    installer takes the key as a file, `ANTHROPIC_KEY_FILE` or `OPENAI_KEY_FILE`,
    and never prints it. Felyx, the console's copilot, presents its own gateway key,
    `GENARYX_COPILOT_FUSE_KEY` (invariant 35), and no longer has the provider key as
    `GENARYX_COPILOT_KEY`. A key the gateway holds pays for every agent's calls, so
    who pays changes only on the operator's word (`@claude 2026-10-19`, under the
    owner's delegation to choose the more secure and future-proof way): a box whose only
    provider key is `GENARYX_COPILOT_KEY` is stopped before anything is changed and
    told the two ways on, `ANTHROPIC_KEY_FILE` or `GATEWAY_HOLDS_COPILOT_KEY=1` (which
    moves that `.env` value into the gateway's file, never printed); the `.env` line
    stays, unused. 1.2.0 and 1.3.0 moved it silently; a file they wrote is kept and
    re-owned to its door on every run. With no key file the gateway forwards the caller's
    own key as before and says so at startup and in the closing report.
    *(gate: `scripts/no-provider-key-outside-the-gateway.sh`: the resolved
    configuration of every gateway; no service carries a provider key as an
    environment value or by reference; each door reads its own file from its own
    read-only directory and no other service mounts one; the installer's
    `# upstream-key:` block writes each door's file 0400 for the uid compose.yaml gives
    the service that mounts it (read from compose.yaml, not written into the gate),
    copies `GENARYX_COPILOT_KEY` only under `GATEWAY_HOLDS_COPILOT_KEY=1`, and stops a
    box whose only key is that one; refuses to report
    OK on no gateway subject, no compose file or no installer block; 10 teeth cases
    in `scripts/gates-have-teeth.sh`; `features/the-provider-key-stays-with-the-gateway.feature`.
    Not covered: a live refused call from a caller that holds a provider key, which
    needs a running stack; the MCP broker, which holds no provider key and is not
    judged here; the fire drills' key, `GATEWAY_DRILLS_KEY`, is minted into the map
    but the console does not present it until a console image carries mockryx's
    key flag (release lane); CostCrew, which is not given a gateway here, because
    invariant 24 keeps the add-on out of the core until the owner decides otherwise.)*

40. **An agent can present its own short-lived token, and the doors that accept it
    verify it where it is judged, for their own audience, against a revocation list that
    fails closed. Required by default since invariant 47; off only with WITH_AGENT_TOKENS=0.** `@decided 2026-10-18` (paraphrased, wave 1
    design sections 1.2 to 1.7, decisions D1 a, D2 a and D8 a): a static client key is one
    secret per namespace that cannot be stopped for one agent at runtime (findings F-001 and
    F-005, launcher half). `@claude 2026-10-18`: `WITH_AGENT_TOKENS=1` writes
    `TOKENFUSE_AGENT_TOKENS=accept` into `.env`, starts vouchryx with the delegation profile
    (this is the opt-in that starts it; invariant 15's default is unchanged, and no trusted
    issuer is invented), enrols ONE agent (`agent://<td>/agents/operator`), and gives the
    gateway and the MCP broker one audience between them, an https identifier
    `https://stack-single.<trust domain>`. `@claude 2026-10-19`: tokenfuse 1.17.0
    refuses an agent audience that is not an absolute https URL, and one agent
    token must verify at both doors (the door checks `aud` exactly). Nothing serves
    that identifier, so the broker's protected-resource document names an https URL
    no server answers: MCP discovery by a third-party client does not work on this
    box. Agents in the stack get their tokens from vouchryx directly. The revocation
    list at vouchryx fails closed. The
    enrolment secret lives in `agent-token.key` (0600) and only its SHA-256 digest is in
    `.env`. The broker's taint relay uses its own `broker` client key from a file, and the
    installer mints that key only on a box it gives keys to; a box with its own keys file must add the line itself, or set `ADD_BROKER_KEY=1` (invariant 48). The OpenAI door keeps static keys only.
    `@claude 2026-10-19`, amended by invariant 47: the switch is no longer off by default. Unset, the
    gateway and the broker run `require`; `WITH_AGENT_TOKENS=0` is the way off, and `accept` is no longer
    written. Where the text below says the switch is off by default, it describes the 2026-10-18 shape.
    *(gate: `scripts/agent-tokens-are-wired.sh`: with the switch off, the gateway and the broker
    read it as off and vouchryx enrols nobody; with it on, the gateway and the broker verify
    against vouchryx's issuer and key set for one https audience they share, poll the
    revocation list and fail closed, the broker reads its key from a read-only mount, vouchryx
    publishes no port and signs for that audience; the installer block writes the secret
    0600 and never into .env; refuses to report OK on no gateway, broker or vouchryx service,
    or no installer block; scenarios in `features/an-agent-presents-its-own-token.feature`;
    10 teeth cases in `scripts/gates-have-teeth.sh`. Not covered: more than one agent per box
    (vouchryx reads its registry from one variable; a registry file is a vouchryx change), the
    OpenAI door, a live stop measured on a real agent framework, the SDK helper (T5, outside
    this repo), and the broker's relayed check, which the local measurement did not exercise.)*

41. **No plane can write another plane's stream, and nobody but the setup script
    can create a file on the bus.** `@decided 2026-10-18` (paraphrased, the
    per-producer layout of the wave-2 design, decision D8 a): every producer runs
    under its own uid, so a compromised plane cannot rewrite what another plane
    wrote, and the record says who wrote each line. `@claude 2026-10-18`: each
    stream is created by `init-volumes`, owned by its one writer and mode 0640,
    group 10001 to read; the bus directory is `root:10001 0750`, so no uid can
    create a file in it. The writers are the gateway (20010), the OpenAI door
    (20011), the MCP broker (20012), the control plane (20013), wardryx (20001),
    typryx (20005), vouchryx (20002) and, since 1.15.0, Keyryx custody (20101,
    `keyryx-custody.ndjson`, invariant 86); costcrew keeps its own uid (10003) and the
    chain verifier its own (10002). The checkpoint files are per producer, owned
    like their stream.
    `@claude 2026-11-12`: the console is a writer too, and was left out. It journals every
    privileged command in `console.ndjson`, a person's grant of a held call among them, and
    refuses a command it cannot journal; it mounted the bus read-write, no file was made for
    it, and every passkey approval failed with "was NOT journaled: io: Permission denied"
    while this gate said OK. `init-volumes` now makes `console.ndjson` 10001:10001 0640, and
    compose.yaml pins the console's user to `10001:10001`. That uid is the bus group's, shared
    with record-seal, focus-export and verdryx-drift; none of them mounts the bus read-write,
    and the gate requires every service that does to write a stream of its own, so the mount
    keeps them out of the console's file. The console names no file (it appends
    `console.ndjson` in the events directory of `environments/single.json`), so the gate names
    it as that file's writer and checks the descriptor's directory is the bus it mounts.
    *(gate: `scripts/no-plane-writes-another-planes-stream.sh`, which resolves
    compose.yaml and runs the one-shot scripts in a sandbox with `chown` and
    `chmod` recorded, so it judges the owners and modes the scripts would set;
    every service that mounts the bus read-write must write a stream of its own;
    refuses OK on no stream and no root one-shot; teeth in
    `scripts/gates-have-teeth.sh`, cases "no-plane-writes: ...";
    `features/a-plane-writes-only-its-own-stream.feature`. Not covered: a
    writer that gets a stream it does not own through a file descriptor passed in
    by another process; and the checkpoint writes, which no producer makes yet. The
    keyryx witness's findings are not on the bus; invariant 54 judges who writes them.)*

42. **Keyryx signs for a consumer only over that consumer's own socket, and a
    socket directory is entered only by that consumer's group.** `@decided
    2026-10-18` (paraphrased, design decision D1 b): a consumer is recognised by
    the socket it reaches, so no bearer secret exists for it where the platform
    gives an identity. `@claude 2026-10-18`: `install.sh` makes one directory per
    consumer, owned by the custody uid and of the consumer's own group (wardryx
    20001, vouchryx 20002, record-seal 30001), mode 0750; wardryx and vouchryx join
    their group with `group_add`. The bus group is never given a consumer's group,
    because a bus reader that could enter the directory could speak as that
    consumer. Keyryx refuses a socket directory open to other users at start
    (its `internal/config`).
    *(not enforced: `install.sh` sets the modes and keyryx checks them at start;
    no gate in this repository reads them yet. Not run: a bus reader being refused
    at wardryx's socket on a live box.)*

43. **The Keyryx root keys are files, never environment values or `.env` lines,
    and the witness is a process apart from custody.** `@decided 2026-10-18`
    (paraphrased, design sections 2.5 and 3.4): the key that wraps custody's
    private keys is a file the installer writes once and never replaces, mounted
    read only into custody alone; the witness has its own key, data and uid, no
    network, and reads the record without signing. `@claude 2026-10-18`:
    `keyryx_root_key` writes 32 random bytes, mode 0400, owned by the reading uid,
    and nothing in `install.sh` or the compose file puts those bytes in `.env` or
    an environment.
    *(gate: `scripts/keyryx-root-is-not-in-env.sh` and
    `scripts/witness-is-separate.sh`; scenarios in
    `features/keyryx-root-keys-are-files.feature` and
    `features/the-keyryx-witness-is-a-separate-process.feature`; teeth in
    `scripts/gates-have-teeth.sh`. Not covered: a live custody refusing a bad root
    file (keyryx's own tests), the witness's time-stamping authority (off), and
    checkpoint checks, since no producer writes one yet.)*

44. **Every image the launcher runs is pinned by digest, and every image this project publishes is signature-checked before it is pulled.** `@decided 2026-10-18` (paraphrased, wave 3 of the 2026-10-17 agent-security review, finding F-016): images are pinned by digest, and their signatures are verified before the stack starts. `@claude 2026-10-19`: a pin is written `${VAR:-ghcr.io/taipanbox/name:tag@sha256:...}` in `compose.yaml` (the form `keyryx` already used), mirrored in `components.json`, and in the one place `install.sh` names an image itself. The installer fetches cosign v3.1.3 and runs it only when its SHA-256 matches the value pinned in `install.sh`, which was copied from that release's own checksum file, whose signature was checked against the sigstore release identity. Each `ghcr.io/taipanbox` image is checked with `cosign verify` against the regexp (the release workflow of a TAIPANBOX repository, or stack-k8s's tunnel image workflow, on a version tag; since 1.15.0 the console is genaryx's own release, so stack-k8s's console-image workflow is no longer accepted) `^https://github\.com/TAIPANBOX/(?:[A-Za-z0-9._-]+/\.github/workflows/release\.yml|stack-k8s/\.github/workflows/tunnel-images\.yml)@refs/tags/v[0-9][A-Za-z0-9._+-]*$` and GitHub's OIDC issuer, inside the pull loop of section 3c, before its `docker pull`. A signature that does not check stops the install before the stack starts. Third-party images (`busybox`, `postgres`) are digest-pinned and not signature-checked. `BUILD_FROM_SOURCE` builds locally, and nothing it builds is signed or checked; that is the operator's explicit choice.
*(gate: `scripts/images-are-digest-pinned.sh` for the pins; `scripts/images-are-verified.sh` for the pinned cosign SHA-256, the signer and the issuer, the order in section 3c, and a run of the installer's block against stubs: a binary with the wrong bytes is refused and never installed, and a refused signature stops the run before that image is pulled; teeth in `scripts/gates-have-teeth.sh`; scenarios in `features/the-images-are-pinned-and-verified.feature`. Not covered: that every live image verifies, which is a registry measurement, and an end-to-end install on Debian or Ubuntu with signed images; CI's install legs are where that runs.)*

45. **The installer's own migrations are exact, and the mail TLS mode is refused
    before anything installs.** `@claude 2026-10-19`, from the pin move to the
    2026-10-17 agent-security wave (conflicts 3 and 5 of its compatibility check):
    vouchryx 0.5.0 and later refuse a subject token with no `cnf.jkt` unless its
    issuer line ends in `|unbound`, and the demo IdP sends unbound tokens, so the
    demo line `install.sh` writes carries that suffix. A `.env` from an earlier
    release holds the old demo line, which `add_env_default` never rewrites, so a
    rerun migrates exactly that line, byte for byte, and no other. An operator's
    own line can never match it. `SMTP_TLS` is written as `HERALDYX_SMTP_TLS`
    (heraldyx 0.8.0): unset is heraldyx's own default (STARTTLS, implicit on port
    465), a value heraldyx does not read is refused in preflight, and `plain` is
    refused for a host that is not loopback. The refusal never echoes the value.
    *(gate: `scripts/demo-issuer-and-smtp-tls.sh`, which lifts the `# demo-issuer:`
    and `# smtp-tls:` blocks out of install.sh and runs them in a scratch
    directory: the exact old line, operator lines, no `.env`, a second run, the TLS
    values and both refusals; teeth in `scripts/gates-have-teeth.sh`. Not covered:
    a live install over a box that ran an earlier release, which CI's install leg
    does on a fresh box only.)*

46. **No credential reaches a process's argument list in what the installer runs.**
    `@decided 2026-10-17` (paraphrased, finding F-015 of the 2026-10-17 agent-security
    review): a key or a token is not put where another local user can read it: not in
    `ps`, not on a container's command line, not in a git URL that git writes into a
    clone's configuration. `@claude 2026-10-19`: the checks that prove the stack answers
    its own keys (`http_status`, `fuse_refusal`, `mcp_status`, `mcp_ask_answered`) send each
    request through `http_request`, which writes the request, headers and key included,
    to a FIFO that a throwaway busybox reads into `nc`. The FIFO stays open until `nc`
    exits, because busybox `nc` exits as soon as its input ends, before a Go server has
    answered, and the server then cancels the request and sends nothing (measured 2026-10-19
    against tokenfuse v1.18.0: every check through a pipe failed, wget got 200). So no argument
    of `docker run` or of the container carries a key. The console clone hands git its
    token through a credential helper that reads `CONSOLE_TOKEN` from the environment of
    that one command, after an empty `credential.helper=` resets git's helper list, and the
    clone URL carries no credential. Content-Length counts bytes, under `LC_ALL=C`.
    *(gate: `scripts/no-secret-on-argv.sh`: no credential in a command-line URL, no
    `--header` or `-H` flag, no secret expanded on a line that runs an argument-carrying
    program unless it sits in single quotes or prefixes one command, no secret in a
    compose command, entrypoint, healthcheck or flag. It lifts the `# argv-free-http:`
    block and runs it against a stub docker, and lifts the console clone and runs it
    against a stub git; it refuses to report OK with no request helper, no clone line or
    no subject to read, and refuses a pipe into `nc` in install.sh. 12 teeth cases in `scripts/gates-have-teeth.sh`; scenarios in
    `features/no-secret-on-argv.feature`. `@measured` by hand 2026-10-19, not gated: the
    clone line run against a local git http-backend behind Basic authentication, with a
    fresh token, a wrong token and the old URL form: the new form's clone wrote no token
    into `.git/config`, a wrong token failed with "Authentication failed", and the old
    form left the token in `.git/config`. Not covered: a credential in a container's
    environment (`docker inspect` shows it for the container's life, as it shows every
    other environment value here), the database DSN the installer writes into `.env`,
    the CI workflow's own `curl -H` on its ephemeral runner, the gates' own fixtures with
    fake credentials, and a live `ps` during an install on a Debian box.)*

47. **Agent tokens are the default credential: the doors require them, a static key is admitted only
    by a named list, and wardryx verifies the token itself.** `@decided 2026-10-19` (paraphrased,
    decision D8 with D3(b) of the 2026-10-17 agent-security review): static client keys stop being the
    default credential. `@claude 2026-10-19`: a box that sets nothing runs the gateway and the MCP
    broker with `TOKENFUSE_AGENT_TOKENS=require` (tokenfuse 1.19.0, invariant 138), so a static client
    key is refused 401 `agent_token_required` unless its key id is named in
    `TOKENFUSE_AGENT_TOKENS_STATIC_KEYS` (the broker: `TOKENFUSE_MCP_AGENT_TOKENS_STATIC_KEYS`). The
    list is written by install.sh, and the closing report prints it under "static keys still admitted;
    move these agents to tokens": felyx and broker, which cannot sign a proof and are in use on every
    box that has them; the operator's `STATIC_KEY_IDS`; and, on a re-run, every key id the box already
    had. A listed id must be a key the door holds, or the door refuses to start, so the installer cuts
    the list to the keys held. `WITH_AGENT_TOKENS=0` writes `TOKENFUSE_AGENT_TOKENS=off`, clears both
    lists (tokenfuse refuses a list under any mode but require), and the closing report calls it the
    weaker setting. wardryx 2.3.0 verifies the agent's token and DPoP proof itself
    (`WARDRYX_AGENT_TOKEN_ISSUER`, `_AUDIENCES`, `_JWKS_URL`, `_REVOCATION_URL` and `_DOOR_ORIGINS`),
    written with the switch on and absent when off; wardryx reads an empty value as unset. The OpenAI
    door keeps static keys only (invariant 40) and is outside this rule.
    *(gate: `scripts/agent-tokens-are-wired.sh`: the resolved configuration with nothing set, with
    `off`, and with the token settings on; the doors' and wardryx's wiring; the lines the installer
    writes, checked as text; and section H, which lifts `agent_static_keys_apply` out of install.sh and
    runs it against scratch `.env` files for a fresh box, a re-run, a key the box does not hold, and a
    `STATIC_KEY_IDS` entry it does not hold. Teeth in `scripts/gates-have-teeth.sh`; scenarios in
    `features/an-agent-presents-its-own-token.feature`. Not covered: a live install (CI's install legs
    run it on a fresh Ubuntu runner, and were not run here), a real agent's token and proof measured
    against the running doors, the replay of a captured proof that wardryx 2.3.0 does not refuse, and a
    box whose static key was listed by hand.)*

48. **A box given its own client keys file carries the MCP broker's key in that file, as a `<secret>:broker` line.**
    `@claude 2026-10-19`: measured on forge 2026-10-19 (its logs 25 to 31): the README asked for `broker:<secret>`,
    the installer read `<secret>:broker`, and the refusal printed the README's form, so the README's own steps were
    refused. With the line the box is accepted and the broker's key is that secret. Without it the installer refuses
    before it writes anything, and names `ADD_BROKER_KEY=1`, which mints the secret, appends the line and keeps the
    file's mode, only when the identity map binds `broker`. `@claude 2026-10-25`: measured on forge 2026-10-25, the
    first live run of 1.4.0 from main: a box whose keys an earlier run took from its keys file keeps them in `.env`
    and re-runs with no `CLIENT_KEYS_FILE`, and the check read that unset variable, stopped on a shell error and
    printed the refusal for a keys file it was never given (and with `ADD_BROKER_KEY=1` wrote `.env` before
    stopping). Such a box is now refused by name before anything is written: the keys are kept in `.env`, so name
    the file and the map again, with `ADD_BROKER_KEY=1` if needed, or `WITH_AGENT_TOKENS=0`.
    `@claude 2026-10-25`, two more measured on forge the same day turning agent tokens on for its own files
    (1.4.1). `ADD_BROKER_KEY=1` appended the line and then refused the map's own broker binding, because the
    keys section 3e checks were read from the file before the line was added; the appended line now joins
    them, as the minted broker key does (D15). And a map that binds `agent://<td>/agents/*` only to the
    broker's unit was accepted, though vouchryx enrols the operator agent in unit `agents` and the gateway
    answered its valid token `403 unit_contradicts_map`; such a map is now refused before anything is
    written, naming unit `agents` (D17).
    *(gate: `scripts/broker-key-is-the-keys-file-line.sh`, which
    runs the installer's `# agent-tokens:` block against scratch files; 6 teeth cases plus a comment case in
    `scripts/gates-have-teeth.sh`; `features/the-broker-line-is-the-keys-file-line.feature`. Not covered: the map's
    binding being right (identity_check decides that at install), a live broker taking its key from the file.)*

49. **Every read-write volume of a non-root service is re-owned to its uid, recursively, on every up.**
    `@claude 2026-10-19`: measured on forge 2026-10-19 upgrading 1.1.35 to 1.3.1: the gateway's retained-reservation
    journal in `traces` was still uid 10001 (the gateway runs 20010), and typryx's ledger in `typryxdata` was still uid
    65532 (typryx runs 20005); a top-level chown in init-volumes does not reach a file an earlier release wrote. The
    one-shots (init-volumes, costcrew-init) now `chown -R` each volume to its service's uid, on every run. The uid is
    read from compose.yaml's `user:`. *(gate: `scripts/volumes-are-reowned.sh`, which runs each root one-shot's body in a
    scratch root with chown recorded and requires a recursive chown per read-write mount; `events` and `checkpoints` are
    excluded as shared bus volumes, judged by invariants 10 and 41; 3 teeth cases in `scripts/gates-have-teeth.sh`;
    `features/the-volumes-are-re-owned-on-every-up.feature`. Not covered: a service without a `user:` line, a file a
    process writes as another uid than its service, and an upgrade run on a live box.)*
    `@claude 2026-11-12`: the console's user is now pinned (`10001:10001`, invariant 61), so its state volume
    `consolestate` is re-owned here too; on a live box everything in it was 10001:10001 already, but the directory's
    group (999, from the image). Its other read-write volume, `wgapi`, is prepared by the wg container at every start
    (group `WG_SOCKET_GID`, mode 2770), and `scripts/bus-has-a-writer.sh` requires that group to be the console's gid.

50. **Every compose profile is installer-managed or operator-started, and the installer treats each kind by its own rule.**
    `@claude 2026-10-19`, revised 1.4.0. The first version removed every profile a run did not name, which also removed
    what the README tells an operator to start by hand (egress, egress-browser, finops, routines). One table in
    install.sh (`# profile-table:`) sorts each profile. Installer-managed (`record`, `typed`, `typed-risk-signal`,
    `delegation`, `openai-door`): started from the installer's flags; a run that turns one off stops and removes its
    containers by name. Operator-started (`egress`, `egress-browser`, `finops`, `routines`, `manual`): never removed by
    the installer; a RUNNING container of one is re-upped at this run's pinned image (`up -d <service>`), so an upgrade
    leaves no stale image (forge's costcrew stayed on v0.6.0 after 1.1.35 to 1.3.1); a stopped one stays stopped; the
    closing report lists each one kept, with its image. *(gate: `scripts/profiles-off-are-removed.sh`, which runs the
    installer's cleanup slice against a stub compose: a running finops costcrew and egress scopyx are re-upped and kept,
    the installer-managed profiles that are off are removed, WITH_RECORD=0 removes record-seal, and every compose
    profile is in exactly one list; 8 teeth cases in `scripts/gates-have-teeth.sh`;
    `features/every-profile-that-is-off-is-removed.feature`. Not covered: a re-upped operator service whose new image
    fails to start (the step dies and says so), and a profile this run names keeping a stale image; compose recreates a
    container whose configuration changed, which a digest pin does change, and no gate measures that on a live stack.)*
    `@claude 2026-11-07`: that last gap is what invariant 67 measures, at the end of every install and in every `status`.
    The table moved above `stack_checks`, because status ends long before its old place and the drift check reads it.
51. **The record plane is a core control: on by default, from the pinned trailryx-node image, and `WITH_RECORD=0` is the explicit way off.**
    `@claude 2026-10-19`: before this release an unset WITH_RECORD meant off, WITH_RECORD=1 built trailryx from
    source, and the `up` never named the record profile, so a default box ran no record plane. The image is the
    compose pin with no build; only BUILD_FROM_SOURCE=1 builds it. An install that had the plane running and is now
    run with WITH_RECORD=0 stops and removes record-seal (invariant 50). *(gate:
    `scripts/record-plane-is-on-by-default.sh`, which lifts the `# record-plane:` block and runs it per value, and
    reads both profile lists and the README; 4 teeth cases in `scripts/gates-have-teeth.sh`;
    `features/the-record-plane-is-on-by-default.feature`. Not covered: a live record seal on a fresh box, and whether
    trailryx 1.4.0 seals typryx's four event types, which invariant 14 leaves open.)*

52. **The bus directory is traversable by others and writable by nobody but the setup script, so the FinOps console reaches its own stream.**
    `@claude 2026-10-19`: a reading of Unix permissions, not a run. The bus directory was root:10001 0750, so costcrew
    (10003, outside the bus group, invariant 24) could not enter it, and got "permission denied" on open of
    `costcrew.ndjson`, which costcrew-init had created correctly (gcp2 logs 13b, 2026-10-19). The mode is 0751: others may
    enter, and read or write nothing in it; the stream's own mode still decides who reads it, and costcrew joins no group.
    *(gate: `scripts/costcrew-can-reach-its-stream.sh`, which reads the mode init-volumes gives `/vol/events` and
    costcrew's service block; 3 teeth cases in `scripts/gates-have-teeth.sh`;
    `features/costcrew-reaches-its-stream.feature`. `scripts/no-plane-writes-another-planes-stream.sh` accepts 0751.
    Not covered: a live costcrew start on a fresh box, and a container-level measurement of the traversal, which
    were not run here.)*

53. **A re-run keeps exactly the static allow-list the last run wrote, and never adds a key the installer minted for the agents or the fire drills.** Amends invariant 47.
    `@claude 2026-10-19`: measured on forge 2026-10-19: the second run of the installer admitted the agents' and the
    fire drills' keys without a token, because the list was built from every key the box held. Now the list comes from
    the `TOKENFUSE_AGENT_TOKENS_STATIC_KEYS` the last run wrote (and the MCP list from its own). Only a box whose `.env`
    predates the list takes its ids from its keys, and then not the two keys the installer minted. felyx and the broker are
    named on every run the box holds them (1.4.0). An upgrade removes
    agents and drills from both lists, a list a 1.3.1 re-run had widened, unless STATIC_KEY_IDS names them, and the
    closing report says which it removed (1.4.0). Named once, a key stays named only while a run names it:
    the choice is not sticky, so the operator names it on every run. *(gate: `scripts/agent-tokens-are-wired.sh`, section H (the list per case) and section I
    (two runs on one `.env`, the second must write what the first wrote); 2 teeth cases plus the existing ones in
    `scripts/gates-have-teeth.sh`; `features/a-re-run-keeps-its-allow-list.feature`. Not covered: a live second install on a
    box, and a box whose static key was listed by hand.)*
54. **The Keyryx witness's findings reach the console and the notifier, which read them
    read only, and the witness never writes the bus it witnesses.** `@decided 2026-10-20`
    (paraphrased): readers are given read-only access to the witness's own findings file,
    and the witness is never given write access to the bus it witnesses, because a witness
    that could write the record could add to what it vouches for. `@claude 2026-10-20`:
    until this the findings went to `alerts.ndjson` on the witness's private state volume,
    a temporary choice made while heraldyx could not render the keyryx source, so nothing
    read them. heraldyx 0.8.0, pinned here, renders the seven `witness_*` types
    (agent-passport SPEC 6.2, source `keyryx`). Now the witness writes
    `KEYRYX_WITNESS_ALERTS=/var/lib/keyryx-alerts/keyryx.ndjson` on a volume of its own,
    `keyryxalerts`. `init-volumes` makes the directory `0:10001 0750` and pre-creates
    the file `20100:10001 0640`: the witness writes its one file, the bus group reads,
    and the witness cannot add, rename or swap an entry beside it, because the directory
    is root's. A link or a non-file at the file's name, which a witness could have planted
    while it owned the directory, is removed before root touches the name, and the chown
    is `chown -h`, so root never follows a link the witness made. heraldyx mounts the
    volume read only and lists the file itself (never its directory) in `HERALDYX_EVENTS`
    beside the bus; the console mounts it read only and names the file in
    `GENARYX_EVENTS_EXTRA`, a setting of the console release that carries genaryx's
    extra read-only streams (the console pinned here, v1.8.6, reads it; an older console
    ignores it, and then only heraldyx reads the findings). The witness still mounts the bus and
    the checkpoints read only, and its state volume, with its log and keys, is mounted by
    no reader. The file's stem is what heraldyx reads as source `keyryx` (invariant 23).
    Mail goes out at `HERALDYX_MIN_SEVERITY`, `high` by default, so the medium findings
    (`witness_chain_restarted` when a checkpoint explains it, `witness_checkpoint_unsigned`,
    `witness_root_missing`) wait for the digest.
    *(gate: `scripts/keyryx-alerts-reach-readers.sh`, on the resolved configuration and a
    sandbox run of init-volumes with chown and chmod recorded and a link planted at the
    file's name first; it requires the directory to be root's and each reader's entry to
    be the file, not its directory; it refuses to report OK with
    no witness, no reader or no init-volumes; `scripts/bus-names-match-their-source.sh` for
    the stem and the heraldyx pin; scenarios in
    `features/the-witness-findings-reach-their-readers.feature`; teeth in
    `scripts/gates-have-teeth.sh`, cases "keyryx-alerts" and two "bus-names". Not covered:
    a live box where a witness finding is mailed or shown, which needs a running stack and
    was not run; the chain verifier and the record plane, which read the bus only and so
    neither check the findings file's own chain nor seal it; and a box upgraded from the
    earlier layout, whose old `alerts.ndjson` stays on the witness's state volume, unread.)*

55. **A read of the web by an agent passes the MCP broker in front of scopyx, which labels the run from the act, and no agent holds the key that opens scopyx.**
    `@claude 2026-11-04`, from the G2.1 entry of the estate gap list and the task that asked for the wiring: until
    tokenfuse 1.21.0 the `web` label of a run came from a tool name the agent reported, so a fetch under a name the
    policy trusted carried no label. From 1.21.0 the broker reports the act (`POST /v1/fuse/observed-act`, tokenfuse
    invariant 143) after a classified upstream answered, which only holds if the read cannot go round the broker.
    So the broker runs under `typed` and both egress profiles, names scopyx as an upstream
    (`TOKENFUSE_MCP_UPSTREAMS`, `scopyx=http://scopyx:4300`) and classifies it `scopyx=web`. The classification is
    `TOKENFUSE_MCP_UPSTREAM_LABELS: ${BROKER_UPSTREAM_LABELS:-}` and not a literal: the broker exits 2 on a
    classification with no taint gateway, and a box with agent tokens off has none (`BROKER_TAINT_GATEWAY` and
    `BROKER_GATEWAY_KEY_FILE` are written, and forgotten, with the agent tokens), so install.sh writes
    `BROKER_UPSTREAM_LABELS` in the same function and forgets it in the same list, and a box with the typed plane and
    agent tokens off keeps its broker. Scopyx and the browser take the key in `params._meta`
    (`SCOPYX_ACCEPT_KEY_IN_META`, scopyx 1.2.0), are on no network an agent is on, and the browser answers to the
    name `scopyx` on `browser-broker`, an internal network of the browser and the broker. One scopyx key per agent
    is in the broker's vault as `scopyx_key_<agent>`, scoped to `agents:<that agent>;tools:browse|fetch_url`, and in
    scopyx's list as `<key>=<agent>`; this installer enrols one agent, so it writes one, keeps it on a re-run and
    moves the agent and the scope with the trust domain. An agent calls the broker with
    `X-Fuse-Mcp-Upstream: scopyx`, `x-fuse-run-id` and `"_meta": {"scopyx/key": "{{secret:scopyx_key_<agent>}}"}`
    (README, "How an agent reads the web"). `WITH_EGRESS` or `WITH_BROWSER` with `WITH_AGENT_TOKENS=0` is refused
    before anything is installed: the broker's gateway key exists only with agent tokens. The broker is in `typed`
    and in two operator-started profiles, so `profiles_off_remove` leaves it when an operator profile with a
    service of its own running owns it, and starts it with that profile.
    *(partly gated: `scripts/scopyx-reads-go-through-the-broker.sh` holds the broker's profiles, upstream,
    classification, scopes and soft typryx dependency; the key in `params._meta` on both scopyx services and neither
    on `agents`; the installer's labels written and forgotten with the taint gateway; the real `agent_tokens_resolve`
    refusing egress with agent tokens off; and the lifted `# scopyx-broker-keys:` block run on scratch `.env` files
    (fresh, second run byte for byte, changed trust domain, tokens off, a key already held, a bad key). The networks
    are held by `scripts/network-membership.sh` and the profile rule by `scripts/profiles-off-are-removed.sh`;
    scenarios in `features/a-read-of-the-web-passes-the-broker.feature`; teeth in `scripts/gates-have-teeth.sh`,
    the cases named "scopyx-broker" and four of "network-membership" and three of "profiles-off-are-removed". The
    label a fetch earns on a running stack is held by tokenfuse's own suite (its invariant 143).)*

56. **The console reaches what its policy and budget proofs run on, and can only read it.**
    `@claude 2026-11-04`, from the task that wired genaryx's proofs into this launcher (it records no
    decision of the owner): the console proves a candidate policy by running `wardryx replay` over the
    decisions already on the bus against wardryx's policy archive, and a candidate budget by running
    `tokenfuse backtest` over the calls the gateway recorded (genaryx invariants 40 and 41). Both need a
    path in the console's environment and the right to read what is there. Measured on forge
    2026-11-04 with wardryx v2.4.1: the archive was 0600 and owned by wardryx, the console (uid 10001)
    could not open a file, and `wardryx replay` answered "not archived" for all 490 decisions, wardryx's
    word for a version it never kept, said of versions the console could not read; run as the owner it
    reproduced 490. wardryx v2.5.1 (pinned here) writes its directory 0750 and a new version 0640, in the
    group it runs in, which is 10001 here (`user: "20001:10001"`), the console's own group.

    So the console is given `WARDRYX_POLICY_ARCHIVE`, the directory wardryx writes in the events volume
    it already mounts, and `TOKENFUSE_DATA_DIR`, the Anthropic gateway's own data directory in the
    `traces` volume, which it mounts read only at the gateway's path (focus-export reads the same
    directory the same way, as 10001:10001). A version an earlier wardryx wrote is 0600 and stays so, so
    `init-volumes` makes every file in the archive 0640 on every up, after its recursive chown to wardryx's
    uid and the bus group; the directory stays 0750. Read-only is what the modes give: the group has read
    and search on the directory and read on a version, no write bit, and nothing for other; the bus
    directory above it is `root:10001 0751`, so the console cannot rename or remove the archive directory
    either. The console needs no `group_add`: its group is already wardryx's. A console image older than
    the proofs ignores both variables. This change does not move the console pin; the console that
    carries the proofs and its engine binaries is a release of its own.
    @measured `./scripts/console-proofs-have-their-inputs.sh` on this branch, 2026-11-04: OK; the same
    gate over origin/main's `compose.yaml` printed three FAIL lines (no archive path, no trace path, no
    repair of a version an earlier wardryx wrote).
    *(gate: `scripts/console-proofs-have-their-inputs.sh`, on the resolved configuration and a sandbox run
    of init-volumes with chown and chmod recorded and a version planted in the archive; it requires the
    console's archive to be the directory wardryx writes, on the same volume, the console's trace
    directory to be the gateway's and mounted read only, wardryx's group to be one the console runs in,
    the archive directory to be wardryx's uid and that group with no group write and nothing for other,
    and a planted version to be covered by the recursive chown and made 0640; it refuses to report OK on
    no console, wardryx, gateway or init-volumes, or no archive or trace path to compare; scenarios in
    `features/the-console-reaches-what-its-proofs-run-on.feature`; 18 teeth cases in
    `scripts/gates-have-teeth.sh`. It reads compose.yaml, not a running box: whether the console reads a
    version on a live volume is the console's own proof output, and the console backtests the Anthropic
    gateway's traces only, never the OpenAI door's.)*

57. **With the typed risk signal on, a tool call that arrives with no signal is held for a person, and so is one the classifier marks high-risk.** `@decided 2026-10-19` (paraphrased, wave 3 of the 2026-10-17 agent-security review): a protection a document described and the product did not give by default is given by the product, so the secure default is the product's. `@claude 2026-10-19`: with `TYPED_RISK_SIGNAL=1` the installer writes one rule, `typed-risk-hold-when-absent`, into `policy.yaml` between `# typed-risk-hold` marker lines. It targets `agent://*` and holds on `action.risk_class` with `when_absent: hold` (wardryx 1.4.0 or later), for the values `destructive`, `external_send` and `financial` at `min_probability: 0.8`: the rule stack-up seeds (its PR 57). A `read_only` or `reversible_change` answer holds nothing, and neither does a high-risk answer under the threshold. With the flag off, or on a re-run that clears it, the block between the markers is removed and no line outside them is touched. A wardryx that was already running is restarted when the block changed, because wardryx reads `policy.yaml` at start. *(gate: `scripts/typed-risk-signal.sh`, section E, which lifts the `# typed-risk-policy:` block and runs it in scratch boxes: nothing seeded with the flag off, one rule with it on with exactly those three values at 0.8 and `when_absent: hold` on agent://*, byte-identical on a re-run, and the managed rule removed while the operator's own rule stays; teeth `typed-risk-signal: the seeded hold ...` (values, threshold, target, absence) and `the policy block is gone`; `features/the-typed-risk-signal.feature`.)*

58. **vouchryx signs with a key keyryx certifies, against a delegation root this box pins, and the file key is an operator's explicit choice.** `@decided 2026-10-19` (paraphrased, wave 3 of the 2026-10-17 agent-security review, the signing item): the record and delegation signer is keyryx's by default. `@claude 2026-10-19`: compose sets `VOUCHRYX_SIGNER` to `keyryx` unless `.env` says otherwise, and makes vouchryx wait for keyryx. In keyryx mode install.sh writes the custody URL, the consumer `vouchryx` and its socket into `.env`, and takes `VOUCHRYX_KEYRYX_ROOT_PIN` from keyryx's `/v1/jwks/keyryx.delegation-root` on this box once, before vouchryx first starts, keeping it on every later run. The pin must hold at least one ES384 and one ML-DSA-65 kid of the expected shape, or nothing starts. Under `file` the keyryx lines are removed, so vouchryx gets no keyryx variable it would refuse. The working key under keyryx is renewed at half its 72 hours and the doors' file is read once at start, so a door on the file would refuse every token signed after the first renewal: under keyryx install.sh names `TOKENFUSE_DELEGATION_JWKS_URL`, which the gateway and the broker poll, and drops the file line, and under `file` it does the reverse, because tokenfuse refuses to start with both. vouchryx holds its working key in memory, so a restart asks for a new key while the old one is still valid, and custody starts it `KEYRYX_PUBLISH_AHEAD` later: no new token is issued for that long. The default 15 minutes is for verifiers far away; on one box the slowest path is vouchryx's 10-second poll plus a door's 60, so compose sets 2 minutes. Measured on forge 2026-11-05: `not_before` minus `issued_at` was 900 seconds, and install.sh reported every check passed while every token was refused 503 `no_certified_signing_key`, so the checks now read vouchryx's `/healthz` and wait out that window. *(gate: `scripts/agent-tokens-are-wired.sh`, sections K to K7: the resolved default, keyryx and file configurations, the pin call before the first start of vouchryx, and the pin reader against stub key sets (one ES384 and one ML-DSA-65 kid, two ES384 kids during a rotation, and the malformed shapes that must be refused); teeth `agent-tokens-are-wired: vouchryx ...`; `features/vouchryx-signs-with-keyryx.feature`.)*

59. **The console's first sign-in password is never printed, logged or put on an argument list.** `@decided 2026-10-19` (paraphrased, the wave-3 rule that a defect a live run finds is fixed at once): found on a live install of 1.3.1, where the closing report printed the password. `@claude 2026-10-19`: `console_password_file` writes the password straight from `gen` into `STACK_DIR/console-password`, under umask 077 and mode 0600, and set-password reads that file on standard input. No shell variable holds the value. The closing report names the file and the one command that reads it. *(gate: `scripts/console-password-is-not-printed.sh`: the helper's umask and mode, no `CONSOLE_PASSWORD` identifier and no `gen 28` outside the helper, set-password reading only from a file with no command substitution, and the helper run in a scratch directory under umask 022 for mode, length and output; teeth `console-password-is-not-printed: ...`; `features/the-console-password-is-not-printed.feature`. A box installed on 1.3.1 keeps the password its install log printed, and that password has to be changed.)*

60. **CostCrew's runner is the only part of the add-on that spends, and it spends only through this box's gateway, with the crew's own client key, under a ceiling an operator chose.** `@claude 2026-10-19`, wave 3 of stack-single, from the defect a forge run found: the console cannot spend (invariant 24) and the crew's runner was never started, so the crew could not spend at all, and nothing said what its ceiling was. The mirror of stack-k8s's invariant 66. The runner is `costcrew-run` (`tools/run` in the costcrew image), a one-shot compose service in profile `crew`, so `docker compose --profile finops --profile crew run --rm costcrew-run` is the only way to start it: no install starts it, and nothing schedules it here. With the console's cadence switch off it exits 2 and touches nothing (`-due`). `-live` is what makes the calls: without it the runner only prices the work, so the crew still could not spend. Its `-gateway` is `http://tokenfuse-gateway:4100`, its `ANTHROPIC_API_KEY` holds `GATEWAY_COSTCREW_KEY`, the crew's client key that install.sh mints, bound to `agent://<domain>/costcrew/*` in unit `costcrew`, and it holds no provider key. It joins `agents` alone, so it has no route out (invariant 38). `COSTCREW_CEILING` is the dollar ceiling a run may spend, a decimal with at most two places, validated before anything is installed; unset, it is 0, which spends nothing. The crew's client key `GATEWAY_COSTCREW_KEY` exists only while the ceiling is above 0: install.sh mints it then and drops it from the gateway's keys and the identity map on any run where the ceiling is 0, so no unused credential is ever accepted. Under agent tokens a door admits a static key only by name (invariant 47), and the crew cannot sign a proof, so `agent_static_keys_apply` names `costcrew` beside felyx and the broker; a box that holds no crew key names nothing. The runner refuses above the smaller of it and the console's own cadence ceiling. The runner runs the add-on's own pin: the two share one store. The runner writes no event to the bus: the console is the one writer of `costcrew.ndjson` (invariant 41), and its runs are recorded in the costcrew store the console reads. *(gate: `scripts/costcrew-runner-spends-through-the-gateway.sh`: the resolved runner (profile, command, gateway, ceiling, network, read-only root, environment), the console carrying no gateway, the ceiling's validation and default run in scratch, and the minted key's binding in the identity-mint block; fifteen teeth cases `costcrew-runner-spends-through-the-gateway: ...`; `features/the-crew-spends-through-the-gateway.feature`.)*

61. **The console signs each approval's statement with a key only it holds, and wardryx checks it: the approver key is minted once as PKCS#8 P-256 and never printed, and a bare key cannot approve once statements are on.** `@claude 2026-10-19`, amended 2026-11-05, from wardryx 2.4.0 (approver statements, single-use DPoP proofs) and genaryx #132 (the console signs the statement after a passkey assertion and refuses an approval it cannot sign). install.sh mints `approver/approver.pem` (openssl, PKCS#8 P-256, umask 077, owned by the console's uid 10001, mode 0600) in a directory it gives to root with the console's group, `0:10001 0710`, whatever the umask of the shell that runs it, keeps it across re-runs, and mounts it read only into the console alone; wardryx mounts only `approver-public/`. It writes the console's public key set, from `genaryx-web approver-jwks`, and sets `WARDRYX_APPROVER_JWKS`. A pinned console that cannot print it stops the install, because off would decide every hold on a bearer key with no person named; only a `CONSOLE_IMAGE` the operator named can turn the check off, and the run says so and drops the variable. `WARDRYX_ALLOW_KEY_APPROVALS` is never set. wardryx is at v2.4.0 or later by digest. `@claude 2026-11-12`: the directory used to be whatever mkdir left. Under umask 077 that is 0700, the console cannot pass through it, and it refuses every grant at start ("the approver key file cannot be used ... Permission denied"), found on a live box on a person's first passkey grant; under 022 it is 0755, listable by every account on the host. compose.yaml pins the console's user to `10001:10001`, the uid and gid the key and the directory are given to. *(gate: `scripts/approver-key-is-wired.sh`: the compose mounts and the empty default, the console's pinned user, the switch named nowhere in code, and the block run in scratch with stub docker and a recording chown for the key's format, mode and owner, the directory's owner and mode under umask 077 and 022, its stability across a re-run, and the pinned and operator's console states; sixteen teeth cases `approver-key-is-wired: ...`; `features/the-approver-key-signs-the-statements.feature`.)*

62. **The record seal signs its sealed roots through this box's keyryx, with a credential the custody holds only as a digest, and the keyryx witness attests to the records the seal reads.** `@claude 2026-11-05`, from trailryx 1.5.0 (`TRAILRYX_SIGNER=keyryx`, `TRAILRYX_KEYRYX_URL`, `TRAILRYX_KEYRYX_CREDENTIAL_FILE`, `TRAILRYX_WITNESS_ATTESTATIONS`) and keyryx 0.1.2 and later (`KEYRYX_WITNESS_RECORDS`, `tenant|directory`, attestations under `attestations/<tenant>/`, 0640 in 0750 directories). install.sh mints the seal's credential once (`record-seal.key`, no trailing newline, umask 077, mode 0400, uid 10001), puts its sha256 digest into keyryx's policy for the `record-seal` consumer as a `key_digest`, and keeps both across re-runs; the credential is never printed. The seal mounts the credential read only. The witness reads the records as tenant `acme`, the seal's default tenant, read only, and keeps no network. It writes its attestations to `keyryxattest`, a volume of their own, the shape of `keyryxalerts` (invariant 54): the seal mounts that volume read only and nothing else of the witness's, so the witness's data and key stay out of its reach, and no engine floor is added, as a volume `subpath` would. Custody reads `policy.json` at start and `up` compares no mounted file, so an upgrade that moves the seal to a digest would leave custody on the old policy and refuse every signature: `keyryx_prepare` records a changed policy and `keyryx_up` restarts custody once, on every path that reaches `up`. *(gate: `scripts/record-is-signed-by-keyryx.sh`: the resolved seal and witness, the block's credential and digest in scratch, and `keyryx_up` against a stub compose; thirteen teeth cases `record-is-signed-by-keyryx: ...`; `features/the-record-is-signed-by-keyryx.feature`.)*

63. **The record seal pins the one ES384 kid of custody's trailryx-root key set, taken once at install, and refuses to pin a set that does not hold exactly one.** `@claude 2026-10-20`, from trailryx 1.5.0, which refuses to start under the keyryx signer with no `TRAILRYX_KEYRYX_KID`. install.sh reads `/v1/jwks/trailryx-root` from keyryx once the record plane is on, writes the kid into `.env`, and keeps it on every later run. A set with zero, two or a malformed ES384 key stops the install with its reason, before the record seal starts, so a guess never becomes the pin. A rotation is done on purpose: once keyryx holds exactly one ES384 key again, remove the line from `.env` and re-run. The kid is printed; the key's coordinates never leave the function. *(gate: `scripts/trailryx-root-is-pinned.sh`, the static wiring, the compose variable and the function run against stub key sets; 5 teeth cases `trailryx-root-is-pinned: ...` in `scripts/gates-have-teeth.sh`; `features/the-record-root-is-pinned-and-the-doors-name-their-addresses.feature`.)*

64. **Each tokenfuse door accepts a proof for its own addresses and no other door's, and wardryx, which checks either door's proof, takes the union.** `@claude 2026-11-05`, the mirror of stack-k8s's invariant 74, and the closing of the D13 note this file carried: tokenfuse 1.20.0 and later read `TOKENFUSE_DELEGATION_ORIGINS` beside `TOKENFUSE_DELEGATION_URL`, and `TOKENFUSE_MCP_PROOF_ORIGINS` at the broker's proof door, and the single origin and the list are one set. install.sh writes them on every run, from `GATEWAY_PROBE`, the bind this box has (invariant 11): `TOKENFUSE_DELEGATION_ORIGINS` names the gateway's service name and bind, `MCP_BROKER_DELEGATION_ORIGINS` names the broker's, and compose hands the broker's line to both of the broker's variables. No default is baked into compose.yaml, because `GATEWAY_BIND` can be `0.0.0.0`, which is no address a proof can name. `WARDRYX_AGENT_TOKEN_DOOR_ORIGINS` stays exactly the union. `WITH_AGENT_TOKENS=0` forgets both lines. *(gate: `scripts/door-origins-are-named.sh`: the resolved doors with and without the lines, each list's two entries, the union, the forget list, and no D13 TODO; seven teeth cases `door-origins-are-named: ...`; `features/the-record-root-is-pinned-and-the-doors-name-their-addresses.feature`.)*
65. **A check says what the text holds, not which of a writer and its reader finished first.** `@claude 2026-11-06`, the mirror of stack-k8s's invariant 81, and the general form of invariant 30, which holds this for the installer's checks on compose. `printf ... | grep -q` under `set -o pipefail` reports the writer as well as the reader: grep -q leaves at its first match, a writer with more to write takes SIGPIPE, the pipeline returns 141, and `if ! ...` says a line that is there is missing. Text of one write cannot fail and text over one buffer can, so the rate follows the load on the machine. @measured forge, 4 cores, bash 5.2, GNU grep 3.11, 2026-11-06, each gate in a loop beside six busy loops: stack-k8s's `scripts/costcrew-ceiling-is-set.sh` at `f3eb0fd` failed 181 of 300 runs, and the fixed tree 0 of 300. Thirty runs of each gate that carried the construct failed 16 of 180 in stack-k8s and 17 of 720 in stack-single at `6ee1655`, and 0 of 180 and 0 of 720 once fixed. Every pipe into `grep -q`, `--quiet`, `--silent`, `-m`, `--max-count`, `-l` or `-L` in live shell code here moved, 189 in 27 files: to a here-string, `grep -q x <<<"$text"`, and in `scripts/apt-never-removes-docker.sh`, whose `-v` on empty input must stay false, to a pipe into `grep -cv x >/dev/null`. The strings handed to `check` and `check_log` keep their pipes: those run with pipefail off, and invariant 30 holds them.
    *(gate: `scripts/no-reader-leaves-a-pipe-early.sh`, in both callers. (A) A control: 2.7 MB into grep -q under pipefail must fail five times of five, and pass five of five with pipefail off, through a here-string and into grep -c. (B) Lines with a known answer go through the reader before any file does, because a reader that has stopped matching reports what a clean tree reports. (C) Every tracked `*.sh`, `.githooks/*`, bash-shebang file and workflow `run:` step is masked down to live code and read: comments, quoted text and here-documents go, a `$(...)` inside double quotes stays. It refuses to report OK on no shell file, no pipe, no workflow step, or a file it lost its place in. Eighteen cases in `scripts/gates-have-teeth.sh`; scenarios in `features/a-check-does-not-depend-on-which-process-finished-first.feature`, held to the cases by `scripts/features-are-bound.sh`. It reads grep: every `| head` here takes a few lines from a writer of a few lines, which is one write.)*
66. **An agent whose error budget is spent is held for a person, on a box where nobody chose anything, and a hold does not keep itself alive.** `@decided 2026-11-07` (paraphrased): both stacks connect the signal, the shared event file and the policy, so that a spent budget actually puts an agent's calls to a person. `@claude 2026-11-07`, the shape, under delegated authority and open to reversal: `verdryx-slo` runs the console's image with its entrypoint replaced, behind the installer-managed profile `slo-signal`, on no network, read only, reading both doors' traces read only, every six hours (`ROUTINE_SLO_INTERVAL`), over a 28-day window (`ROUTINE_SLO_WINDOW`). It appends to `verdryx.ndjson` on the bus under uid 20020, which nothing else runs as; init-volumes pre-creates the file 0640, and the bus directory is root's, so no plane can write, rename or remove it, which is what wardryx's own README asks of the file. `SLO_SIGNAL` (on unless 0) sets the routine, `WARDRYX_SIGNAL_EVENTS` and one rule between markers in policy.yaml as a set; `SLO_HOLD_TARGET` narrows the rule to one agent glob or a comma-separated list of up to 16, and `none` leaves it out. `@claude 2026-12-19`, stack-single#231: a list writes one rule per glob (wardryx takes one `target` a rule), `slo-burn-hold` for the first, which is byte for byte today's rule for a single glob, then `slo-burn-hold-2`, `-3` and so on, each with the same signal body; `slo_target_check` refuses an empty entry, a space or any character outside the glob alphabet, a repeated glob, `none` beside a glob, `agent://*` beside another glob and more than 16 entries before anything is installed, and the list is saved in `.env` like the single glob. stack-k8s carries the rule in its `wardryx-policy` ConfigMap and has no such variable. The rule has no `when_absent`, on purpose: a file that cannot be believed holds nobody, because the signal can only add a hold and a broken file must not stop every tool call on a box. It passes `--holds-spend-no-budget` (verdryx invariant 16): `wardryx_hold` is a refusal to containment, so otherwise a hold spends the budget that caused it and a working agent can never earn it back. The routine swallows no failure: one that cannot measure restarts where `docker compose ps` shows it, since a file with no lines reads as `none`. Found on the way: `verdryx-drift` ran the console's image with no entrypoint, so the console server refused `/bin/sh` as an argument and it could never have started; it now has one. Two managed blocks share policy.yaml, and the budget block is written last, so the risk block leaves itself alone when it already says the right thing: taken out and put back, it landed below the budget block and every run rewrote the file and restarted wardryx, which forge showed on the second run of 1.6.3. A rule on `agent://*` covers rehearsal identities too, and a spent budget also holds model calls, because a present signal holds any decision and only an absent one needs a tool call. *(gate: `scripts/slo-signal-is-wired.sh`: the routine, the file, the reader, and the installer block run in scratch boxes (default, second run, narrowing, `none`, off, refusals, the operator's lines byte for byte); a list of globs (two and three rules, a re-run with and without the variable, a shorter list, thirteen refused lists, sixteen globs accepted, and a planted directory `agent:` leaving every glob a glob); twenty teeth cases `slo-signal-is-wired: ...`; `features/the-budget-holds-the-agent.feature`.)*
67. **`status` says what Docker runs against the pins, one line per container, and it is a drift check: every run says what it cannot tell.** `@decided 2026-11-07` (paraphrased): `./install.sh status` compares what Docker really runs with the pin in compose.yaml, strictly by reading, with no network and no cosign, and it is called a drift check everywhere, because what reports and what is reported on are one box under one root. `@claude 2026-11-07`, the shape. `running_images`, between `# running-images:` markers, is the last line of `stack_checks`, so an install runs it too, and there a could-not-measure counts as a failed check, because an install has two verdicts. It reads the pins once, from `docker compose --profile '*' config`, and the defaults separately from compose.yaml as written, because the resolved value of `${WARDRYX_IMAGE:-...}` is whatever `.env` says: a `*_IMAGE` line in `.env` is a value that has left the pins, and it would otherwise agree with itself. For each container of the project it reads `.Image` and every `RepoDigests` entry of that image, never `.Config.Image`, which is only the name compose wrote and matches whatever the bytes are. The pin matches when `.Image` is its digest (the containerd store) or when its digest is among RepoDigests in the pin's own repository (the classic store, where `.Image` is the config digest). Otherwise the line is FAIL. An override the box really runs is a `note`, with the default beside it. No digest and no RepoDigests is `built on this box`, a `note` and not a match; no digest and a RepoDigest is `no digest pinned`, FAIL, because a tag can move; a digest pin over an image with no RepoDigests is FAIL, because a local image cannot be that digest. A one-shot (`restart: "no"`) is expected to have ended 0. A service in a profile with no container is `skip`, and so is a stopped service whose every profile is in `PROFILES_OPERATOR`; any other service that is stopped, restarting or paused is FAIL with its state, even on the right image. A one-off run is a `note`. A container of this project with no service in the file, or one with no project label on one of the project's networks, is FAIL: `unknown container`; a container of another project that `guests.txt` names, on the guests network, is a `note` instead (invariant 77). A stranger is read twice, a moment apart, and not filtered by `--rm` or by the probes' image, because a person's debug shell looks exactly like a probe and only the shell is still there. Exit 2 means nothing was read: no pins, no container, no network, or nothing compared. A failed check beside it still ends 1, because what was found outranks what was not. The run says, in one line, that it compares what Docker on this box says with what compose.yaml on this box says and that root on this box can change either side, and no line or README paragraph about it claims more. Compose 2.26.1 takes `--profile '*'`, and Compose 2 and 5 quote `restart: "no"` differently, which the gate's render of the real file found. @measured `sudo env STACK_DIR=/opt/agent-stack ./install.sh status` on a Debian 13 box (Docker 26.1.5, classic store, Compose 2.26.1), 2026-11-07: `22 on their pin, 0 failed, 6 skipped, 1 noted`, twice, with every container's start time, restart count and image and `.env` and compose.yaml unchanged across both runs. An open control on the same live containers, reading a scratch compose.yaml and a stand-in `.env`: another digest for wardryx in the file printed `FAIL wardryx ... (not the image the pin names)`, one in `.env` the same with `.env override`, a tag in `.env` `no digest pinned`, and the digest the box really runs under an `.env` line `note`. No `.env`, a `.env` the user cannot read and a Docker that does not answer each ended 2. *(gate: `scripts/status-reads-what-runs.sh`: the lifted block and profile table run against a stub docker that fills Go templates field by field from fixtures for both image stores, every state above and every could-not-measure, with the calls held to a list of reads and no network tool allowed; the repository's own compose.yaml rendered by the real Compose, all on their pins and with every profile off; `status_main` lifted for the three exit codes; refuses OK on no block, no function, no profile table, no Compose or no services. Teeth in `scripts/gates-have-teeth.sh`, cases `status-reads-what-runs: ...`; `features/status-reads-what-runs.feature`. It holds the words: `verified`, `attested` and `attestation` in no output and not in the README's status section.)*
68. **A tree below the box's rollback index is refused before anything changes, the floor moves only after a run with no failed check, and this is a guard against mistakes.** `@decided 2026-11-07` (paraphrased): the installer keeps a journal on the box and a plain integer rollback index in the tree, raised only when an older tree becomes unsafe, so releases share an index and the rollback trees kept on a box still pass; it refuses only a lower index than the recorded floor and says what to do; the override needs a written reason, which goes in the journal; a box with no journal is new; `status` prints one line; and the docs say this is a guard against mistakes and not protection against an attacker, because the check lives inside the tree it checks and the tree is not signed, and no sentence claims the stack cannot be rolled back. `@claude 2026-11-07`, the shape. `STACK_ROLLBACK_INDEX` and `STACK_VERSION` are plain lines between `# install-journal:` markers, so no environment sets them. `rollback_floor_check` stands right after the distro check and reads only; `journal_begin` writes the run's first lines in section 1, after every refusal and before `cp -a`; `journal_end` is the last thing before the final `exit`. `$STACK_DIR/.install-history` is root's, 0640, append only, one line per event: `first-seen`, `attempt`, `rollback`, `good`, `failed`. The word is `good` and not `verified`, because all it says is that the run ended with `fail=0`. The floor is the highest index of a `good` line. An `attempt`, a `failed` run and an override move nothing, so after a failed upgrade going back needs no override, and after an override the next run of that tree needs a reason of its own. A line that cannot be read stops the run and names the line, because a skipped line can be the one that held the floor, and `ALLOW_ROLLBACK=1` with a reason goes through it too. A reason is one line of the file the floor is read from: any alphabet, at most 300 characters, no control character, quote or backslash, because a reason with a new line in it is a forged run. An `ALLOW_ROLLBACK=1` that is not needed records nothing. The check reads the environment and never `.env`, so a line left in a file cannot hold the door open. `cp -a` would put the journal of a tree copied from a box over this box's, so the journal is kept through the copy. A piped install fetched compose.yaml to a name of its own, compared its `x-stack-version` with `STACK_VERSION`, and only then replaced the box's file; since invariant 84 a piped install runs the verified release tree, which section 1 copies as it copies a clone, after the same version check. `STACK_VERSION` is the newest notes file, so the PR that adds one moves it and `x-stack-version`; a top-level `x-` key recreates no container. @measured `docker compose --profile '*' config --hash '*'` on this file with and without the line, in one directory (a second directory changes the hash of every service with a bind mount), Compose 2.26.1 on a Debian 13 box and a stand-in `.env`, 2026-11-07: all 28 hashes identical. A raise of the index needs a `security:` or `irreversible:` line in a release's notes that names `rollback index N`. What this does not cover is said in the README and held there by the gate: a tree older than this change has no check at all, a `*_IMAGE` line in `.env`, `docker compose up` by hand, root, and a restore from a backup, which brings the floor back with it. *(gate: `scripts/rollback-floor.sh`: the lifted block run in scratch boxes for every row (below, equal, above, indices that sort differently as strings, no journal, an empty one, the override with and without a reason, hostile reasons, hostile journals, a good and a failed end, status), section 1 lifted for a clone, a tree that is not beside the script and a verified tree handed over (invariant 84), a copy of the real install.sh on stub tools (a refusal calls no tool and changes no byte; a tree at the floor reaches the package step), the order in install.sh, no version compared in the block, and the README's sentences; `scripts/version-is-one-number.sh`: install.sh, compose.yaml, the newest notes and a tag are one number; refuses OK on no block, no function, no call, no README section, no constant or no notes. Teeth in `scripts/gates-have-teeth.sh`, cases `rollback-floor: ...` and `version-is-one-number: ...`; `features/the-box-does-not-go-backwards-by-accident.feature`. CI's default install leg runs a tree one index below the floor on a real box: refused with `.env`, the journal and compose.yaml unchanged, the way through keeps its reason, and the same tree is refused again.)*
69. **Every container carries the baseline, or a named line says why not, and the three a certified key hangs on stay as they were until G3.11 closes.** `@decided 2026-11-07` (paraphrased): a compose anchor gives every service `read_only`, `cap_drop: [ALL]`, `no-new-privileges:true` and `ulimits: core: 0`, with a `pids_limit` of its own and no default memory limit, except `init-volumes`, `keyryx` and `vouchryx`, which stay untouched because on a Compose below 2.35 changing them recreates vouchryx and spends a certified key; a gate holds every service to the baseline or a named exception with a reason; the numbers are measured on Compose 2.26.1 in a project of their own. `@claude 2026-11-07`, the shape. `x-baseline` merges beside `x-restart` as `<<: [*restart, *baseline]`. Because a merged line is invisible to a reader of the file, the gate reads the RESOLVED configuration, every profile on. Lines other gates read by text stay written out in the services that had them. `hardening-exceptions.json` is the one place an exception lives: service, key from a closed list, value, why, until. An exception that excuses nothing fails, and a `cap_add` wider or narrower than its line fails. `pids_limit` is the larger of the starting table and four times the peak under load. policy-db runs as 70:70, and `pgdata` is the one writable volume `init-volumes` does not own: a named volume takes the owner of the image's directory, and `init-volumes` stays untouched, so invariants 10 and 49 name it as image-owned. The browser has `init: true`, `shm_size`, `mem_limit` and `pids_limit` as one set, because a zombie counts against the limit. The drift check (invariant 67) holds running containers to what compose.yaml gives them, read without `compose.override.yaml`. @measured project `hardlab` on a Debian 13 box, Compose 2.26.1, Docker 26.1.5, test values only, ports removed with `!reset []`, 2026-11-07, 21 containers and two one-shots, torn down after: all up on the first start once their test keys were set; `config --hash` of the file against main changed 25 services and left `init-volumes`, `keyryx` and `vouchryx` identical; a second `up` recreated nothing. policy-db first started on an empty volume as 70:70, kept a row across a restart, and opened a volume the root entrypoint had made. Without `FSETID` `/var/run/wireguard` came up 770 where it comes up 2770; a device issued through the console survived a restart of wg. caddy obtained its certificate and answered on 443, logging one error for the root store it cannot write. The console took `set-password` and `issue-device`, ran VACUUM and `wardryx replay` and `tokenfuse backtest` on a read-only root. record-seal sealed, signed through keyryx and wrote a pack that checked. Peak processes under 360 parallel requests per round and 90 database connections: 194 for policy-db, 23 for wg, 13 at most elsewhere; the browser 149 to 202 at 202 MiB on one page. Without `init` the browser left 66 zombies after eleven fetches, with it none. A fork bomb in record-seal stopped at its limit with `can't fork`. No log held a read-only error. Found on the way: `focus-export` had never started, because the image's entrypoint is the gateway and it took the script as arguments (it now has an entrypoint, as `verdryx-drift` got in invariant 66); and AppArmor decides whether Chrome's sandbox starts, and the two supported hosts disagree: on Debian 13, Docker 26.1.5, `docker-default` stops it with or without this baseline and `apparmor=unconfined` renders a page (ten of ten, in the lab); on Ubuntu 24.04, Docker 28.0.4, in CI, the default renders and `apparmor=unconfined` answers `No usable sandbox`, with `kernel.apparmor_restrict_unprivileged_userns` at 1. So no line in compose.yaml is right for both, and the README gives the table. *(gate: `scripts/containers-carry-the-baseline.sh`: the resolved configuration against the rules, the exceptions file, the browser's set, the override install.sh writes; refuses OK on no compose.yaml, no service, no Compose or no exceptions file; teeth `containers-carry-the-baseline: ...` in `scripts/gates-have-teeth.sh`; `features/every-container-carries-the-baseline.feature`; `scripts/status-reads-what-runs.sh` for what runs. CI's `upgrade` job pins Compose 2.26.1, installs the previous tag, upgrades, and a second run recreating nothing; until 1.7.1 it also required the three untouched and the vouchryx key count unchanged, and invariant 72 says what it holds since.)*
70. **A tool call of an agent nothing grants waits for a person on a box where nobody chose anything, model calls pass, only an explicit grant lifts the hold, and a box with a history stops the upgrade with the list and changes nothing.** `@decided 2026-11-07` (paraphrased): the owner decided the default: a tool call nothing grants is held for a person, a model call passes, only an explicit grant lifts the hold, and an existing box stops the upgrade with a list and changes nothing. `@claude 2026-11-07`, the shape. `TOOL_HOLD` (on unless 0, kept in `.env`) writes one block in policy.yaml between `# tool-hold:` markers: the floor (`target: "*"`, `when_no_grant: hold`, wardryx 2.6.0) and the seeds, `grant-drills` for `agent://mockryx.local/*`, `grant-install-check` for `ask`, and `grant-operator-web` for `fetch_url` and `browse` when this run names `WITH_EGRESS` or `WITH_BROWSER`, a scopyx of this project runs, or the block already carries it; never with agent tokens off. Seeds and floor are one block because a wardryx older than 2.6.0 refuses both keys at load, so `TOOL_HOLD=0` has to leave a file it can read. Felyx and costcrew get nothing: read again in the code on this day, Felyx calls its model through the gateway and reaches Engram over stdio in the console's own process, and no `tools/call` exists in costcrew. Where the code disagreed with the design written first, the code won, three times. The install check comes with the broker's static key, and the broker reports `client-key`, so a grant asking for an agent token would deny it: `grant-install-check` names `client-key`. scopyx asks wardryx about the same agent's fetch and sends no identity source, which wardryx reads as `none`, and rule 8 runs on that question too, so a grant asking for `agent-token` alone denies the read it exists for: the web grant and every `agent-allow` grant carry `[agent-token, none]`. A static key still cannot borrow the name, because the broker says `client-key` for it, and a box whose static list names `agents` has said its agent comes that way, so its seed adds `client-key`. And a wardryx older than 2.6.0 refuses `grant_tool` on `PUT` (it decodes a body strictly), so a grant cannot be written before the upgrade: the list says to move the box with `TOOL_HOLD=0`, grant, then `TOOL_HOLD=1`. Three blocks share policy.yaml: this one leaves itself alone when it says the right thing and sits between the risk block and the budget block, which is taken out and put back last. `./install.sh agent-allow <agent> <tool[,tool]|all> --why 'text'`, `agent-deny` and `agent-list` read the admin key from `.env`, send it on stdin (`http_request`) and write through `PUT /v1/policies` and `DELETE`: in force with no restart, `policy_updated` on the record, the date and the reason in the policy's name. One policy per agent, its id the agent's text and eight hex of its hash, so two agents cannot share one. `all` prints a warning. `--static-key` adds `client-key`. `agent-deny` takes the grant back, so the next call is held: it writes no `deny_tool`. An existing box is asked in `tool_hold_upgrade_check`, after every refusal and before the package step, so before the journal's first line: the only thing it can touch is the store of images, and a pulled image is removed again on a stop. It runs `wardryx replay -policy <candidate> -format json` from the image this tree pins, verified before it is pulled (invariant 44, with cosign in a scratch directory), on no network, read only, as uid 20001 with the events volume read only. The candidate is policy.yaml with the block, plus what the store holds. A row in `would_hold`, or decisions it could not examine, or no report, stops the run. A new box (no policy.yaml) and a box that carries the block are not asked: asked again, its own holds would stop every re-run. `TOOL_HOLD=1` in the environment goes on over the list and shows it, the conscious decision, read from the environment and never from `.env`, like `ALLOW_ROLLBACK`. Text a caller wrote is printed in the table and printed as a command only when a shell reads nothing in it. This change also moves tokenfuse to 1.23.0, whose `-32004` carries the policy's reason, and the console to 1.8.6, which shows a person's grant as the raw token once. The rollback index stays at 1: going back in the wrong order leaves a wardryx that refuses to start, which is loud and closed, and with `TOOL_HOLD=0` first an older tree is safe, so no older tree became unsafe. `wardryx loaded the tool hold` is a check read from wardryx's own start line, `wardryx: policy set loaded ... no_grant_floors=[...]` in `docker logs`, since 2.6.1 put it there instead of `policy_loaded` on the bus (SPEC 6.2 lists no such type for wardryx); a record 2.6.0 left on the bus is never read, because it names an older start. `status` prints one line from the file, the store and that line. The file is checked with `wardryx check` in the image this box will run before it is written, so an operator's older `WARDRYX_IMAGE` leaves it alone. *(gate: `scripts/tool-hold-is-seeded.sh`: the pin in its three places and the order in install.sh; the block run in scratch boxes (default, second run with all three blocks, off, refusals, the web grant, a broken marker, a wardryx that refuses); the stop on a stub docker fed replay reports (who is asked, the table, the commands, hostile ids, no byte changed, no journal line, verify before pull, the image removed); the parsers on a chunked answer; and the pinned image serving the block on a network of its own: each seed asked what it was written for, the three commands through a real `PUT` with every docker argument logged, a real replay. Refuses OK on no block, no call or no Docker; teeth `tool-hold-is-seeded: ...` in `scripts/gates-have-teeth.sh`; `features/a-tool-call-nothing-grants-waits-for-a-person.feature`. CI's typed-risk leg runs the hold and the commands through the real broker on a real box, and `upgrade-tool-hold` installs the previous tag, makes a real tool call, and requires the stop, the way through and the way back.)*

71. **The browser keeps both sandboxes, on either supported host, with nothing for the owner to do.** `@decided 2026-11-07` (paraphrased): `seccomp:unconfined` leaves `scopyx-browser` for a versioned profile file, `seccomp/chromium-v1.json`, Docker's default plus exactly what Chrome's sandbox needs, and the AppArmor split between Debian 13 and Ubuntu 24.04 is solved so the browser starts on both with no owner step, by the installer measuring per host or by a shipped AppArmor profile, whichever is smaller. `@claude 2026-11-07`, the shape. Measuring is the smaller: one line in `compose.yaml` and a throwaway, where a shipped profile is a copy of `docker-default` to keep in step with Docker, a load into the host's kernel and a file in `/etc/apparmor.d` that outlives the stack. `install.sh` writes `SCOPYX_BROWSER_APPARMOR` to `.env` on every run: `browser_apparmor_apply` starts a busybox throwaway under the browser's user, filter, capabilities and read-only root, and asks it for Chrome's steps (`unshare -Ur chroot / /bin/true`), under `docker-default` first and `unconfined` second. A throwaway that does not start at all is the open control: it reads as "not measured", never as a host that refused, and `.env` keeps what it held; a host that refuses both says so and the install goes on. busybox, because the browser's image is a gigabyte most boxes never pull, and the answer is the host's. The cost of the second row is that the browser on Debian 13 runs with no AppArmor profile (since invariant 73 that is only a host that cannot load the profile of our own), and the rest of the baseline holds: the filter still refuses a mount namespace and `mount` and `setns`, with no capabilities and a read-only root. The cause on Debian 13 is the kernel's `apparmor="DENIED" operation="userns_create" profile="docker-default"`: the profile has no `userns` rule. Compose hashes the line that names a profile and never the file, so a profile is pinned by digest in the gate and a change is a new name. A piped install has it in the verified release tree (invariant 84). `drift_baseline` holds a running service to the profile the file names, read as `seccomp={` in `SecurityOpt`, because Compose hands the daemon the file's text. @measured `docs/evidence/browser-sandbox/lab.sh` in project `browserlab` on a Debian 13 box, Docker 26.1.5, Compose 2.26.1, 2026-11-07, `docs/evidence/browser-sandbox/output-2026-11-07-debian13.txt`, test values and wardryx in memory: the installer's block picked `unconfined`, a real Wikipedia page rendered eleven of eleven times, the renderer in its own PID and user namespaces under two seccomp filters, and `docker-default` answered `credentials.cc`, the default filter `No usable sandbox`, and each of the three rules taken out failed: `chroot` at `sys_chroot`, `clone` and `unshare` at `No usable sandbox`; clone with the pid flag or the net flag out closed the browser, unshare needs the user flag alone, and clone needs no mount, cgroup, uts or ipc namespace. A second `up` recreated nothing. With Chrome's sandbox off `measure.sh` went red on all three renderer checks. @measured CI's `browser` job on Ubuntu 24.04, Docker 28.0.4, Compose 2.38.2, `kernel.apparmor_restrict_unprivileged_userns` 1, 2026-11-07, `output-2026-11-07-ubuntu2404.txt`: the same lab with `https://example.com/` picked `docker-default`, rendered, and `apparmor=unconfined` answered `No usable sandbox`; then the operator's path: `WITH_BROWSER=1 ./install.sh`, the README's command, a fetch decided by the wardryx the installer started, a re-run that kept the container, and `status` green. That first re-run with the browser up found that the typed plane's checks ran on the broker alone, which the egress profiles start too, so they now ask for typryx as well. *(gate: `scripts/containers-carry-the-baseline.sh`: no service with `seccomp:unconfined`, no exception can excuse it, a profile's digest, Docker's default under it, the three rules and their masks, the throwaway's flags, `docker-default` first; `scripts/browser-sandbox-is-measured.sh`: the block run against five kinds of host; refuses OK on no block; teeth `containers-carry-the-baseline: ...` and `browser-sandbox-is-measured: ...` in `scripts/gates-have-teeth.sh`; `features/the-browser-keeps-both-sandboxes.feature`; `scripts/status-reads-what-runs.sh` for what runs; CI's `browser` job.)*

72. **The three a certified key hangs on carry the baseline, under a custody that retires the owner's oldest key at the bound.** `@claude 2026-11-07`, from G3.12 in the estate register; it records no decision of the owner, and the shape is mine. Invariant 69 kept `init-volumes`, `keyryx` and `vouchryx` out of the baseline until G3.11 closed: vouchryx keeps its working key in memory, so each start asks custody for a new one; custody keeps at most four live keys of a name, each for 72 hours and ten minutes; and on a Compose below 2.35 a change to any of the three starts vouchryx again, so a fifth start inside that time got no key. keyryx v0.1.4 (keyryx#27, its invariant 42) closes it: at the bound a new key retires the owner's oldest once the owner's next key has been signing for the name's overlap, ten minutes here, so no token the old key signed is still alive; a retired key is not revoked; a burst of starts is still refused until the pause has passed, and vouchryx asks again every five minutes. So in 1.7.1 the three take the anchor in one release: `keyryx` and `vouchryx` merge `<<: [*restart, *baseline]` with `pids_limit` 128 and 256, the numbers `keyryx-witness` and the other Go planes start from; `init-volumes` merges `<<: *baseline` (a one-shot, so no restart) with `pids_limit` 32, stays root under its `permanent` line, and takes back `CHOWN`, `DAC_OVERRIDE` and `FOWNER`, each measured by taking it out. No exception may wait on G3.11, the three may carry no baseline exception, permanent or not, and every keyryx pin in compose.yaml is v0.1.4 or later, because changing the three under an older custody puts G3.11 back. caddy's root line waited on G3.11 too, for its volumes; it now names `caddy-own-uid`, because its binary also takes `NET_BIND_SERVICE` from a file capability. Both root one-shots run each chown as its own command (`chown A; chmod B`), because `sh -e` does not stop on a command before `&&`: with three capabilities a chown can be refused, and `chown A && chmod B` then went on to `volumes ready`, exit 0. @measured project `g312lab` on forge (Debian 13, Docker 26.1.5, Compose 2.26.1), test values, nothing published, torn down after, scripts and output in `docs/evidence/three-take-the-baseline`, 2026-11-07: v1.7.0's compose.yaml with keyryx v0.1.3 and four vouchryx starts held four live keys; a fifth start under v0.1.3, past the overlap, got `too_many_live_keys` and `/healthz` 503; one `up` of this tree recreated the three, keyryx v0.1.4 retired the oldest key at vouchryx's first request, and `/healthz` was 200 after 124 seconds, the publish-ahead; `GET /v1/keys` read four live before and four live after; a second `up` recreated nothing and spent no key; an `up` where only `init-volumes` changed took `keyryx` and `vouchryx` with it, retired the next oldest, and served after 123 seconds; peaks under 6 rounds of 360 parallel requests were 10 and 7 processes; each capability of `init-volumes` taken out stopped it with the operation named, and before each chown was its own command, without `CHOWN` it ended 0. *(gate: `scripts/volumes-are-reowned.sh` check F, each chown of each root one-shot made to fail in turn, teeth `volumes-are-reowned: init-volumes goes on past a failed chown`, `... costcrew-init goes on past a failed chown` and the pass case `... a chown and its chmod on two lines still stop the body (must pass)`; `scripts/containers-carry-the-baseline.sh`, the block for the three: an `until` naming a closed item, a baseline exception for any of the three, a missing service of the three, a keyryx pin below v0.1.4, and no keyryx pin by tag and digest, which is measured NOTHING; teeth `containers-carry-the-baseline: keyryx loses its process limit and waits on G3.11 again`, `... vouchryx leaves the anchor under a permanent line`, `... keyryx is pinned back to v0.1.3`, `... keyryx is pinned by no digest (measured nothing)` and the pass case `... the comment above the keyryx pin is reworded (must pass)` in `scripts/gates-have-teeth.sh`; `features/every-container-carries-the-baseline.feature`; CI's `upgrade` job on Compose 2.26.1: the previous tag, the upgrade, between one and four live vouchryx keys after it, and a second run that recreates nothing and spends no key.)*

73. **The browser runs under an AppArmor profile of our own, and the installer no longer chooses `unconfined` where it can load it.** `@decided 2026-11-08` (paraphrased): a profile of our own for `scopyx-browser`, so that on Debian 13 the installer stops choosing `unconfined`; it is Docker's default profile plus exactly what Chrome's sandbox needs, nothing added without a measurement. `@claude 2026-11-08`, the shape. `apparmor/scopyx-browser` is `docker-default` of Docker 26.1.5, rule by rule, under its own name, plus one rule, `userns,`: the only thing the kernel refused (`apparmor="DENIED" operation="userns_create"`). Everything docker-default denies stays: writes under `/proc/sys` beyond `kernel/shm*`, `/proc/sysrq-trigger`, `/proc/kcore`, `mount`, the parts of `/sys` outside cgroups, `/sys/firmware`, `/sys/kernel/security`. `install.sh` (the `# browser-apparmor:` block) loads it where `/sys/module/apparmor/parameters/enabled` is `Y` and `apparmor_parser` exists: `apparmor_parser -r`, then the file into `/etc/apparmor.d/scopyx-browser`, because Docker restarts the container at boot before any installer runs and a profile only the installer loaded would be gone, so the container would not start. The throwaway then asks `scopyx-browser`, `docker-default`, `unconfined`, in that order, and a host that cannot load the profile (no AppArmor, no parser, a parser that refuses the file, no root) asks the last two as before, with nothing left in `/etc/apparmor.d`. A second run loads nothing (the same file in place and the kernel listing it), an edited file is loaded again. The profile is offered only where dockerd itself is unconfined: `install.sh` reads `/proc/<pid of dockerd>/attr/apparmor/current` (or `attr/current`), and a label that is not `unconfined`, or cannot be read though AppArmor is on, keeps the profile out (a snap-confined dockerd signals from its own profile, and `docker stop` would not reach the browser), so the throwaway asks `docker-default` and `unconfined` as in 1.7.1, and `status` says one line why instead of going red for `unconfined`. The load happens after the control throwaway starts, so a host that cannot run a throwaway is not touched. `./install.sh status` reads the running browser's profile from Docker (`.AppArmorProfile`) and is a FAIL for `unconfined` where the host could have confined it, for `scopyx-browser` with a host copy that is not the stack's, and for any profile `.env` does not name. The profile is not pinned by a digest: its rules are compared with docker-default's list, because the only difference allowed is `userns,`, and a change to a rule is a new name, since Compose hashes the line that names a profile and never the profile. A piped install has it in the verified release tree (invariant 84). `hardening-exceptions.json` keeps the apparmor line, with `until: permanent` and the new order in its reason; `compose.yaml` keeps `docker-default` as the default for a box that never ran the installer. @measured `docs/evidence/browser-sandbox/lab.sh` and `denials.sh` on a Debian 13 box, kernel 6.12.107, apparmor_parser 4.1.0, Docker 26.1.5, Compose 2.26.1, 2026-11-08, `docs/evidence/browser-sandbox/output-2026-11-08-debian13-scopyx-browser.txt`: the installer's block loaded the profile, kept it in `/etc/apparmor.d` and picked `scopyx-browser`; the busybox throwaway passed under it and failed with `unshare: Permission denied` under `docker-default` and under a copy of the profile without `userns,`; the real image `scopyx:v1.3.1-chromium` with compose.yaml's options rendered a real Wikipedia page eleven of eleven times with Chrome's sandbox on (renderer `NSpid: 227 14 1`, a user namespace of one mapped id, two seccomp filters, no `--no-sandbox`); under `docker-default` on the same host it failed at `credentials.cc`; as root with `CAP_SYS_ADMIN`, `mount`, a write under `/proc/sys/vm` and `/proc/sys/kernel/printk` and a write to `/proc/sysrq-trigger` were denied under `scopyx-browser` and `docker-default` and allowed under `unconfined`; a second run reloaded nothing; with Chrome's sandbox off `measure.sh` went red on all three renderer checks. The Ubuntu 24.04 leg is CI's `browser` job. *(gate: `scripts/browser-profile-is-docker-default-plus-userns.sh`: the file against docker-default's rule list, `userns,` the only addition, the name, the order in install.sh; refuses OK on no file and no rule; `scripts/browser-sandbox-is-measured.sh`: the block against ten kinds of host (AppArmor on with the profile starting, both starting, off, no parser, a parser that refuses, loaded and still refused, a file that changed between two runs), what was loaded, what was kept for the next boot, what was asked, and ten readings of status; `scripts/containers-carry-the-baseline.sh`: the order `scopyx-browser`, `docker-default`, `unconfined`; teeth `browser-profile-is-docker-default-plus-userns: ...`, `browser-sandbox-is-measured: ...` and `containers-carry-the-baseline: ...` in `scripts/gates-have-teeth.sh`; `features/the-browser-has-a-profile-of-its-own.feature`; CI's `browser` job.)*

74. **The fire drills reach this box's MCP broker with a key of the broker's own, and a person runs them.** `@decided 2026-11-08` (paraphrased): the fire drills get a key of their own for the MCP broker in both stacks, separate from the gateway's client key, and the broker drills run against the stack's own broker. `@claude 2026-11-08`, the shape on this box. `mockryx-drill` is a compose service behind the `manual` profile, run with `docker compose run --rm mockryx-drill`, the shape `idryx-detect` has and stack-k8s gives its suspended drill CronJobs; no install passes the profile. It runs the pinned mockryx image (v0.5.0 or later, the first that sends the broker a key of its own, mockryx invariant 19) as 65532:10001 on `core` alone, and runs `/scenarios/mcp`, the broker drills the image carries, against `http://tokenfuse-mcp-broker:4200/mcp`. Only the broker drills: the gateway drills need a client key the gateway admits without a token, and invariant 53 keeps the drills' gateway key off that list. The key is `drills-broker`, one entry of `TOKENFUSE_MCP_KEYS`, and the same secret in `drills/broker.key` (uid 65532, mode 0400, no trailing newline), the one file the service mounts, read only, through `MOCKRYX_MCP_BROKER_KEY_FILE`. The id is not `drills`, which is the gateway's key for the drills, another secret in another key set; stack-k8s names its broker key `drills-broker` for the same reason. The `# drills-broker-key:` block mints it with `gen 40` on every box (compose mounts the file whether or not the broker runs), appends it after every earlier entry, which stay byte for byte, and keeps it on a re-run: the `.env` entry first, then the file. Two entries, a malformed secret, a secret another broker entry holds and a secret the gateway holds are refused before anything starts, and the secret is never printed. `agent_static_keys_apply` names `drills-broker` on the broker's static list beside `stack-single`, because under `require` the broker admits a static key only by name and mockryx cannot sign a proof; this amends invariant 53, whose rule about the installer's drills key is about the gateway's `drills` key and stands. The broker has no identity map here, so the drills' key, like the installer's check key, can name any agent id; wardryx is told `client-key`, and the tool hold decides. Section 3c resolves the service's image by naming the service, which compose resolves without its profile (Compose 2.26.1 and 5.6.1, measured 2026-11-08), and checks its signature before it pulls it, so `run` starts an image this install verified. The broker runs only with `WITH_TYPED`, `WITH_EGRESS` or `WITH_BROWSER`; without it mockryx refuses the run with exit 2. mockryx's own tool-hold drill asks its second call for a result, which needs an MCP server behind the broker that answers `search_notes`; no server of this box does, and a drill that is red on every box teaches a reader to skip red. So the box carries its own copy, `drill-scenarios/mcp-ungranted-tool-held.yaml` (scenario `mcp-ungranted-tool-held-on-this-box`), which compose mounts over the image's file: the same first step, an id under `ungranted.invalid` held with -32004 naming `when_no_grant`, and a second step from a drill identity carrying `{{secret:typryx_key}}` for `search_notes`. The broker asks wardryx before it resolves secrets, so grant-drills lets that call through and the vault refuses the handle for a tool outside its rule (-32008, tokenfuse invariant 23): nothing is forwarded, no server is needed, and a broker that held every call answers -32004 there, a Finding. A box with `TOOL_HOLD=0` fails it on the first step, which is the hold being off on a launcher whose default is on. Every copy of this file is the tree's: a tree install copies it, and a piped install has it in the verified release tree (invariant 84). CI's `typed-risk` install leg runs the drills three ways against the installed box: as shipped, where the raw-secret drill and this box's tool-hold drill must pass and the PII drill pass or read as not configured; with a key the broker does not hold, where every drill must fail; and mockryx's original set with a stand-in server as the broker's default upstream for that run alone, where mockryx's own tool-hold drill must pass. The `.env` line of the broker's keys keeps the form it had, bare as `add_env_default` writes it, and the installer's check and CI read the broker's first key in either form. *(gate: `scripts/drills-reach-the-broker.sh`: the service (profile, pin and its floor, user, network, key mount, broker, no gateway key, the broker drills), the image checked before its pull, the static list and the call order, and the lifted `# drills-broker-key:` block run on scratch `.env` files with chown recorded (fresh, second run byte for byte, lost file, lost entry, a bare line kept bare, four refusals, nothing printed), and this box's tool-hold drill against the original's first step, its two identities, the vault's refusal and the broker's default scopes; `scripts/agent-tokens-are-wired.sh` section H names the key on the broker's list; twenty teeth cases `drills-broker: ...`; `features/the-fire-drills-reach-the-broker.feature`; CI's typed-risk install leg runs the drills.)*

75. **The MCP broker's tool-call check fails closed, and every static key the broker admits is also a gateway key of the same id and secret.** `@decided 2026-11-11` (paraphrased): the broker's check of each tool call is closed when it gets no answer, so a tool call nothing judged is refused, not passed. `@claude 2026-11-11`, what the code says and the shape. Before every `tools/call` the broker asks the gateway's `POST /v1/fuse/check-tool-call` (tokenfuse `mcpbroker.rs`, `taint_gate`). A caller with a static key is asked with that caller's OWN key, `x-fuse-key` (tokenfuse invariant 118), a caller with an agent token with the broker's own `broker` key plus the token. The gateway answers only a key it holds, and under `TOKENFUSE_AGENT_TOKENS=require` only one its static list names; any other key is a 401, which the broker reads as no answer. What it then does is `TOKENFUSE_MCP_TAINT_FAILMODE`: only the word `closed` closes, unset reads open, and then the call is forwarded with nothing judging it and the only trace is a `dependency_failed` event. A call with no `x-fuse-run-id` is refused too under `closed` ("the taint gate needs x-fuse-run-id"). This launcher set the variable nowhere, and the installer's own key at the broker, `stack-single`, was not a gateway key, so its calls passed only because the check was open (stack-k8s closed the same gap in its invariants 54 and 85). So `compose.yaml` sets `TOKENFUSE_MCP_TAINT_FAILMODE: closed` on the broker as a literal, with no operator switch, and `install.sh` makes every id the broker's static list names (`broker_static_ids`: `stack-single`, `drills-broker`, the ids the last run named, the operator's `STATIC_KEY_IDS`, each only when the broker holds it) a gateway key as well, with the broker's secret (`TOKENFUSE_MCP_KEYS`): held in `GATEWAY_CLIENT_KEYS`, bound in the identity map, and named on `TOKENFUSE_AGENT_TOKENS_STATIC_KEYS`. On a box whose keys the installer mints, `mint_prepare` writes the entries and the map on every run, the same bytes each time: `stack-single` in unit `install-check`, bound to exactly `agent://local.invalid/install-check`, and `drills-broker` in unit `drills`, bound to `agent://mockryx.local/*`, the narrowest binding each caller needs (the check route itself reads the agent id for the event only, so the binding is what the strict map and the image check demand, and it keeps either key from speaking as an operator's agent). A broker key the installer did not mint, with no gateway key of the same secret, stops a minted box before anything is installed, naming the id. On a box given its own keys file the installer never edits the file or the map (invariant 48): `agent_tokens_resolve` refuses before anything is installed when the map does not bind an id or the file has no line for it, `broker_callers_apply` compares each line's secret with the broker's and refuses a different one (neither side is rewritten under whoever holds it), and `ADD_BROKER_KEY=1`, the explicit permission invariant 48 already has, also appends the missing lines with the broker's secrets, in the file's mode, never printed. `drills_broker_key_apply` no longer reads the gateway's own `drills-broker` entry as another key (it would have refused every re-run). The installer's own ask through the broker, CI's calls and `docs/evidence/agent-token-audience/measure.sh` carry `x-fuse-run-id`; mockryx's broker drills send `mockryx-mcp-...` run ids. `status` reads the mode off the running broker and prints a FAIL naming each id the broker admits that the gateway does not hold, holds with another secret, or does not list. This amends invariant 74's sentence that the broker has no identity map here (the gateway's map now binds the drills' key at the broker and the installer's check key), and invariants 47 and 53 (the gateway's static list now also names the broker's callers). `@claude 2026-12-10`: with agent tokens off as well. From tokenfuse v1.30.0 the broker holds every static key it admits to the gateway's map and refuses one the map does not bind (`key_has_no_unit_binding`), and a call under a bound key that names no agent (`agent_id_missing`, `tools/list` included), so the minted map binds `stack-single` and `drills-broker` on every box, the same refusals and `ADD_BROKER_KEY=1` hold for a box with its own files whatever the agent-token switch says, and the installer's own `tools/list` names `agent://local.invalid/install-check`. **Breaking for an operator who added static keys to the broker by hand, or who gave their own keys file:** the first run after the upgrade stops, naming each id, until the file and the map carry the callers' lines (or `ADD_BROKER_KEY=1`), and every `tools/call` must name its run. A box the installer minted for takes one run: the gateway and the broker are recreated (the broker for its new setting, the gateway for its keys, map and static list), nothing else. *(gate: `scripts/broker-callers-are-gateway-keys.sh`: the broker's failmode is exactly the literal `closed` in compose.yaml; the lifted mint, agent-tokens and drills blocks run on a scratch minted box, where every id on the broker's static list is a gateway key with the broker's secret, named on the gateway's list, and bound in the map to its caller alone; a second run writes the same `.env` and the same map; a broker key nobody minted is refused naming the id; the order in install.sh; and status reading the callers, refusing OK on no broker service, no block or an empty list; `scripts/broker-key-is-the-keys-file-line.sh` cases H1 to H5 for a box with its own file; `scripts/agent-tokens-are-wired.sh` section H for the lists; fourteen teeth cases `broker-callers: ...` and three `broker-key-line: ...` in `scripts/gates-have-teeth.sh`; `features/the-brokers-tool-call-check-fails-closed.feature`; CI's typed-risk install leg: the installer's check key is judged by the gateway and answered, no dependency_failed event about the taint gate, then with the gateway stopped the same call is refused `blocked: the taint gate`, and passes again once it is back. Not covered: a tool call carrying an agent token measured against a stopped gateway (the token path asks with the broker's own key and is held by the same switch, CI shows the static path), a keys file or a map an operator edits after the install (status reads the lines this box carries, not the operator's file), hand-added broker keys on a minted box (refused, not bound), and stack-k8s's broker manifest, which already has its own invariants.)*

76. **The installer downloads the stack-k8s tree only when it builds from source, and outside that branch it unpacks and runs nothing it fetched without a check of a hash or a signature.** `@decided 2026-11-11` (paraphrased): the installer stops fetching a tree it does not need. `@claude 2026-11-11`, what the code said. `install.sh` ran `curl -fsSL "$REPO_TARBALL" | tar -xz` on every run, as root, into `$SRC_DIR/stack-k8s`: the tarball of stack-k8s's main branch, with no pin and no check of what came. Every image the stack runs is pulled by digest and cosign-verified (invariant 44), and the tree is read only by the `BUILD_FROM_SOURCE` path (`docker build -f stack-k8s/images/...`), so on the ordinary path the download bought nothing and a moving branch of another repository was unpacked as root for it. Now the fetch is the first step of the `BUILD_FROM_SOURCE` branch, so a build that finds the layout changed still dies before it compiles anything, and nothing outside the branch reads `$SRC_DIR/stack-k8s` (read in the code on this day: `build-context-complete.sh` fetches its own copy and only reads the `-f stack-k8s/images/...` lines of install.sh; no CI leg builds from source). `REPO_RAW`, the raw URL of stack-k8s's main branch, had no reader and is gone. The `curl | bash` channel is the owner's decision; invariant 84 is what it fetches since 2026-11-23. A box that ran an earlier installer keeps its old `$STACK_DIR/src/stack-k8s`: nothing here deletes it, and a later `BUILD_FROM_SOURCE=1` run replaces it as before. *(gate: `scripts/no-unverified-download-outside-build.sh`: outside the `BUILD_FROM_SOURCE` blocks no curl or wget is piped into an archiver or an interpreter or written to a file, and no git clone, pull or fetch runs, bar named exceptions that must each match something (cosign, whose file is checked with `sha256sum -c` against its pin before it is moved into place; and, since invariant 84, the release tree behind its signature and main's tree under `INSTALL_FROM_MAIN=1`, both inside the `# tree-bootstrap:` block), no statement names the stack-k8s tree, and `REPO_RAW` is not back; it refuses OK on no build block or an exception that matches nothing; twelve teeth cases `no-download-outside-build: ...` in `scripts/gates-have-teeth.sh`; `features/the-installer-fetches-no-tree-it-does-not-need.feature`. Not covered: the `BUILD_FROM_SOURCE` path itself, which no CI leg runs and whose downloads (the tarball, git clones) are unpinned and unchecked as they always were; a docker pull is not judged here and is held by invariant 44; a stale `src/stack-k8s` left by an earlier run.)*

77. **A container of another project shares a network with nothing of this stack but a proxy that holds no key: it reaches the doors through guest-door on an agent's routes, is called back through guest-callback from core alone, and status names it only where guests.txt, guest-callbacks.txt and those networks agree.** `@decided 2026-11-12` (paraphrased): containers of another project on the box (on forge, the lab's gateway and its IdP bridge) stop sitting on `core` beside the planes, reach only the services they need, and stop showing as failures in status for good. `@decided 2026-11-12`, later the same day (paraphrased): no door that holds keys or asks the policy plane shares a network with such a container, so a container that takes a name cannot be handed a call meant for the stack; they reach the doors through a proxy that holds no key, and are called back through another. `@claude 2026-11-12`, why the first shape (vouchryx, the gateway and the MCP broker on a `guests` network beside the guests, 1.9.0) was not enough: Docker answers a name from every network a container is on, looking network by network in the asking container's order (Docker 26.1.5's `libnetwork/sandbox.go`: priority, a network with a route out first, then internal ones by name), so a door beside a guest could be handed, by a guest that took a name, a call meant for the stack wherever that name does not already answer on a network sorting before `guests`: the typed risk proxy, which lives on `risk-signal` alone and answers every tool call's policy question for the broker when the risk signal is on; a provider's host; and any plane while its container is being recreated. status caught such a name, but only after it was taken. The shape now. `guests` is internal and holds `guest-door` alone, which answers there to the names `vouchryx`, `tokenfuse-gateway` and `tokenfuse-mcp-broker`, so a guest's own configuration is the one it had, and forwards a guest's call by port to that door alone, on the routes a guest uses: vouchryx `/v1/token`, `/v1/revocations`, `/v1/revoke`, `/v1/revoke/lift`, `/.well-known/jwks.json`, `/.well-known/oauth-authorization-server` (every route it serves today: the revocation list is what a door reads, and a revocation or its lift wants a key vouchryx scopes; a route it adds stays closed until it is named); the gateway `/v1/messages`, `/v1/chat/completions`; the broker `/mcp`; and each door's `/healthz`. Every other route, an administrative one of a door among them (the gateway's `/v1/runs`, `/v1/keys`, `/v1/price-book`), guest-door answers 404 itself; a request that came back to it (a door's name resolves to guest-door's own guests address only while that door is recreated) is answered 508 before anything is forwarded, by a header it sets on the way up. `callbacks` is internal and holds `guest-callback` alone: a service of the stack calling a guest back (the broker calling a lab's relay as a tool upstream) dials guest-callback on `core`, which forwards to the guest on `callbacks`. The operator writes `guest-callbacks.txt` beside compose.yaml, one `<container> <name>:<port>` a line, a container `guests.txt` names, a name of one lower-case DNS label, a port from 1024 to 65535, no name or port twice; the installer never writes it, reads it at the top of a run and stops before anything starts on a line that is not one call back, and after `up` writes `guest-door/callback/Caddyfile` from it and core's subnets: one site per line, forwarding to that name and port for a caller on core's subnets and answering every other caller 403, so a guest on `callbacks` cannot reach another guest through it in the stack's name; it restarts guest-callback only when that file changes. Both proxies run the image `caddy` runs (stack-caddy, already signature-checked), as `65534:65534` on a read-only root with `cap_drop: ALL` and `NET_BIND_SERVICE` kept in the bounding set only because the binary carries it as a file capability (`hardening-exceptions.json`), with no environment, no published port, no admin endpoint and no volume but their own configuration, read only; a guest's credential passes through guest-door untouched. vouchryx, the gateway and the broker are on `guests` no more. `./install.sh status` reads `guests.txt` (one container name per line, `#` comments and blank lines allowed; the operator writes it, the installer never writes, copies over or removes it) and `guest-callbacks.txt`. A stranger on `<project>_guests` whose name is in `guests.txt` is a `note`, `a guest on agent-stack_guests, named in guests.txt`; one on `<project>_callbacks` that `guest-callbacks.txt` names is a `note`, `a guest on agent-stack_callbacks, called back as named in guest-callbacks.txt`; a stranger in neither file is the `unknown container` FAIL it always was; a named guest anywhere else is a FAIL that says where the files let it be (`guests.txt lets it onto agent-stack_guests and nowhere else`, or `..., guest-callbacks.txt onto agent-stack_callbacks, and nowhere else`), because the rule is in the code. A named guest that answers on its network to a name of the stack's own (a service, an alias the file gives one, guest-door's three among them, a container of the project, or a dotted host a URL in the resolved file calls; a single-label host in a URL is left out, because a guest is called back by a name of its own; Docker's `Aliases` and `DNSNames` of that network and the guest's container name, read once per guest, one network and name a line, compared without case and without a final dot, as DNS compares them) is a FAIL, `a guest on <network> that answers to <name>, a name of this stack's own`, and one on `callbacks` that answers to another guest's call-back name is a FAIL, `... answers to <name>, the call-back name guest-callbacks.txt gives <container>`; a name it has on another network is not held against it, and a name that is no DNS name is a FAIL of its own. guest-callback's configuration on the box is compared with what `guest-callbacks.txt` and core's subnets make it, and a file nobody installed, or a core recreated with another subnet, is a FAIL that names `./install.sh`; a missing one is a FAIL too. Only a person with Docker on the box can give a container a name or an alias, and that person is root, so the checks on names are against a guest's compose file that took a name by mistake; the networks are the barrier. A file that is there and cannot be read, or a line that is not what it should be, lets nobody in: the run says it could not measure, and every guest it would have let in is a stranger. A name with no container is a `note`. Every install's checks and every `status` also probe what a guest sees: no door is attached to `agent-stack_guests`, guest-door forwards the gateway's `/healthz` (200) and answers its `/v1/runs` itself (404, where the gateway would say 401 or 403). This amends invariant 38 (a seventh internal network) and invariant 67 (what a stranger is). *(gate: `scripts/network-membership.sh`: the table gives guest-door `core` and `guests` and guest-callback `core` and `callbacks`, the doors neither, each network's members are exactly its proxy, both are internal, guest-door's aliases on `guests` are exactly the three, neither proxy has an environment or a mount but its own configuration read only, and install.yml probes both networks; `scripts/guest-door-routes.sh`: guest-door/Caddyfile's global options, its three sites, each one's route list, upstream, loop guard first and its own 404 last, no key or environment in it, and install.sh's `guest-callbacks` block run over two good files and twelve bad ones, each forward for a caller on core; `scripts/status-reads-what-runs.sh`: the sixteen fixture cases of the guests network and twelve of the callbacks network (a guest called back, one with no line, one on core, one that takes another's call-back name, the same in other case with a final dot, one that answers to `wardryx` there, a line naming no guest, a port below 1024, guest-callback's configuration as written, an edit nobody installed, a core with another subnet, no configuration on the box); teeth `network-membership: wardryx joins the guests network`, `... vouchryx joins the guests network again`, `... guests is not internal`, `... the broker joins the callbacks network`, `... callbacks is not internal`, `... guest-door loses the broker's name`, `... guest-door is given an environment`, `... guest-callback mounts the events volume`, `... install.yml loses the guests probe`, `... install.yml loses the callbacks probe`, every `guest-door-routes: ...` case, and the `status-reads-what-runs: ...` guest and call-back cases in `scripts/gates-have-teeth.sh`; `features/a-guest-reaches-the-doors-and-nothing-else.feature`; CI's install job: the guests network holds guest-door alone and the callbacks network guest-callback alone, a container on `agent-stack_guests` reaches the gateway, vouchryx and the broker through guest-door, gets guest-door's 404 for the gateway's `/v1/runs`, and reaches no plane, no database, example.com or 1.1.1.1, after positive controls, and an alias a guest takes there resolves for no door; on the default leg a real guest called back answers a call from core through guest-callback and refuses one from `callbacks` 403, and `status` reads it, a real guest, a real unnamed container, a named guest with the alias `wardryx`, and the guest joined to core.)*

78. **A person deciding a held tool call sees its arguments, sealed by wardryx to a key only the console holds: the preview key is made once by the pinned console, mode 0400 for the console's uid, never printed, and wardryx holds only its public half.** `@decided 2026-11-12` (paraphrased): the approval card shows the call's arguments taken from the enforcement point and never from model text, sealed so only the console reads them; a decision made without seeing them is allowed and recorded as unseen. `@claude 2026-11-12`, the shape. wardryx 2.7.0 and later seal each held call's preview with HPKE to `WARDRYX_PREVIEW_RECIPIENT` (their invariant 51); the console opens it with `GENARYX_PREVIEW_KEY_FILE` (genaryx invariant 48). install.sh makes the pair in `preview_key_apply`, before the stack starts, with the pinned console image (`genaryx-web preview-key`, X-Wing: ML-KEM-768 with X25519), because openssl does not make that key; the key lands at `preview/preview.key`, 10001:10001 0400, in a directory root:10001 0710, and the recipient at `preview-public/recipient` 0644. What the container leaves is taken only as one plain file with one link, copied by root into a file of its own, checked as one line, then `chown -h`; a link in place of either kept file is refused. A re-run keeps both and does not run the console again; a half pair stops the install; a pinned console that cannot make the key stops it; a console the operator named that cannot turns the preview off, says so and drops the recipient. Only the console mounts `./preview`, read only. Named limits: with the recipient set, a console older than genaryx #158 cannot decide a sealed hold at all (wardryx refuses its version 1 statement), so the console moves before the recipient is set; the key is not rotated, because a preview sealed to an old key could not be opened; the recipient is public and sits in `.env`. *(gate: `scripts/preview-key-is-wired.sh`, eighteen cases in `gates-have-teeth.sh`; `features/the-console-reads-a-held-calls-arguments.feature`)*

79. **The installer's ask through the MCP broker reads a call held for a person as held: it asks the same call again, at most four times in all, five seconds apart, and reads every other answer on the first try.** `@claude 2026-11-15`, from a forge run (it records no decision of the owner). With the typed risk signal on, the broker asks `typryx-wardryx-proxy` for a risk class on every tool call, and the seeded rule (invariant 57) holds a call that arrives with no signal. forge's proxy asks a hosted model (`backend=openai-logprobs`, `ask_timeout=5s`), and on the first call after a quiet night it missed its deadline: the 1.12.0 install at 06:14 London on 2026-11-15 logged `reason=unanswered:timeout` at the proxy and `wardryx held tool call` at the broker, so `typed plane: an ask through the broker is answered` printed FAIL on a box that was healthy, and the same install on the same tree passed every check ten minutes later. The same hold had happened on the 1.10.0 install on 2026-11-13 and left a pending `install-check` hold that only wardryx's hold lifetime closed. The secure answer is wardryx's and is not touched: a call with no signal is held. What changes is the check: an answer that says `requires approval` is asked again, the same call in the same run, so it meets the same pending hold rather than adding one, and goes through once the signal answers; four tries in all, five seconds apart, so a classifier that stays down still fails the run within fifteen seconds. Any other answer, a refusal, an error typryx returned or no answer at all, is read on the first try. Named limits: a box whose classifier is slower than its deadline on every call still fails this check, as it should; a run that fails it leaves one pending hold for wardryx's lifetime to close. *(gate: `scripts/broker-ask-retries-a-held-call.sh`, which lifts the `# mcp-ask:` block and runs it against a stub `http_request` playing an answer, held twice then answered, held for ever, and an error that is not a hold, and requires the agent and run headers; red on the function before this change, which asked once; five cases `broker-ask-retries: ...` in `scripts/gates-have-teeth.sh`; `features/the-installer-reads-a-held-ask-as-held.feature`.)*

80. **The gateway's spend reaches the FinOps console: focus-export runs on every box over both doors, one folder per door, and the console reads both, read only.** `@decided 2026-11-23` (paraphrased): CostCrew gets real data from TokenFuse first. `@claude 2026-11-23`, what the code said and the shape, which also closes stack-single#61. focus-export sat behind the operator's `routines` profile, which install.sh never starts, and read `traces/gateway` alone, so no box exported anything and the OpenAI door's calls never reached FOCUS at all; the console mounted the bus and its own data and set no `-focus-dir`, so beside two gateways that had served real agents its AI pages showed the generated estate it starts with (costcrew's invariant 104 records the same on forge, 2026-10-14). components.json listed focus-export and verdryx-drift under `schedules_routines` while neither ran on any box. Now focus-export has no profile. Every `FOCUS_EXPORT_INTERVAL` (900 seconds unless `.env` says otherwise; it exports first and then waits) it runs `tokenfuse focus-export` over `traces/gateway` into `focus/gateway/focus-gateway.csv` and over `traces/gateway-openai` into `focus/gateway-openai/focus-gateway-openai.csv`. Each file is the whole trace (focus-export with no `--from` exports every call), written to `.focus-<door>.partial`, a name the console does not read, and renamed over the old file, so the folder holds one file per door and a reader never sees half of one; a window that exports nothing keeps the last good file and prints the tool's own words. A door that has never exported is left empty: from costcrew v0.11.0 (costcrew#183, pinned since 1.14.0) an empty folder reads as nothing to import and the generated estate is replaced only by an import that brings spend. Until 1.14.0 costcrew v0.10.2 refused an empty folder and with it the whole import, so focus-export wrote the other door's header alone into an idle door's folder; that workaround is gone, and the gate requires v0.11.0 or later. A `FOCUS_EXPORT_INTERVAL` that is not a whole number reads as 900, below 60 as 60. The console mounts the `focus` volume read only at `/var/lib/stack/focus` and starts with `-focus-dir /var/lib/stack/focus/gateway -focus-dir-openai /var/lib/stack/focus/gateway-openai -focus-replace-generated` (costcrew v0.11.0 and later; it reads the folders at start and every 15 minutes, and the first import that finds a real call replaces the generated estate; a call that sits in two files is kept once, costcrew's superseded calls). init-volumes makes both folders, `10001:10001 0755`, under a `/vol/focus` of `0775`: the console runs as 10003, outside the bus group with no `group_add` (invariant 24), so it reads them through the "other" bits, and focus-export's files are 0644 under its umask. verdryx-drift stays behind `routines` and is a `manual_jobs` entry, because a drift check needs a baseline a person chose and with none it only says it skipped; `manifest-is-true.sh` now refuses a routine in `schedules_routines` behind a profile not in `PROFILES_INSTALLED`. install.sh checks on every run, status included, that focus-export runs with a folder per door. CI's openai-door leg makes one admitted call through the door (0.06 USD at gpt-4o-mini's list price, from the stub's usage), restarts focus-export, requires a not-blocked row for the agent with a billed cost above zero in the door's export, starts the console and reads the agent from the console's AI page. Named limits: the console is still an add-on a person starts (invariant 24), so on a box where nobody starts it the export is written and read by nobody; the export carries every call the trace still holds, so its size follows the gateway's trace retention; the console's -focus-every is its own default, 15 minutes, so a call reaches the AI pages within about 30 minutes of being made. *(gate: `scripts/costcrew-reads-the-gateway-spend.sh`: the resolved configuration for focus-export's profile, mounts and doors, the console's mount, flags and image floor, and init-volumes' folders, owner and modes; focus-export's own script lifted and run against a stub `tokenfuse` for one file per door written whole, the last good file kept on an empty window (by content), both doors asked, a never-exported door left empty, and no file when neither door exported; the console at v0.11.0 or later; install.sh's check; refuses OK on no focus-export, costcrew, init-volumes, script or Docker; `scripts/manifest-is-true.sh` for `schedules_routines`; teeth `costcrew-reads-spend: ...` and `manifest-is-true: a scheduled routine sits behind an operator profile` in `scripts/gates-have-teeth.sh`; `features/the-gateway-spend-reaches-the-finops-console.feature`; CI's openai-door install leg.)*
81. **A run that finds no `.env` never writes a fresh one over a stack whose volumes are already on the box, unless the operator says so.** `@claude 2026-11-23`, from stack-single#62 (it records no decision of the owner beyond the wave that put the issue on the list). `.env` holds every secret this box has, and `agent-stack_pgdata` knows only the Postgres password it was created with. Measured 2026-09-17 on the appliance run: with `.env` moved aside, a re-run wrote a new one with a new `POLICY_DB_PASSWORD`, wardryx restart-looped on `open postgres`, and both doors failed closed until somebody noticed. Now `env_guard_check` (between `# env-guard:` markers) runs right after the distro check and the rollback floor, before any package, copy or write: with no `.env` (an empty file counts as none) it asks Docker for this project's volumes, by the compose project label and by a name that begins `agent-stack_` (Docker's name filter matches anywhere, so another project's `foo-agent-stack_x` is kept out), and refuses when there are any, naming them and the file to restore, and saying nothing was changed. A box with no Docker yet goes on (it holds no volumes); a Docker that does not answer is refused, because it cannot say. `FRESH_ENV=1`, from the environment only, goes on and says what it skipped; the database then keeps its old password, which the README says. A `.env` with content is never questioned and Docker is not asked. The README's "Back up .env" says what to keep off the box and what a re-run without it does. @measured on a Debian 13 VM (Docker 26.1.5) holding a stack installed from this wave's tree, 2026-11-23: with `/opt/agent-stack/.env` moved aside, `./install.sh` stopped with exit 1, naming `agent-stack_pgdata` among the volumes and the file to restore, and created no `.env`. Named limits: the installer does not make the backup for you, and a copy on the same disk would not survive the disk; `FRESH_ENV=1` over a live pgdata still needs the database's password reset by hand. *(gate: `scripts/env-is-not-regenerated-over-a-stack.sh`: the lifted block against a stub `docker` for labelled volumes, volumes found by name alone, Docker down, an empty `.env`, no volumes, no Docker, a `.env` with content (Docker not asked), and `FRESH_ENV=1` with volumes and with Docker down; nothing created in STACK_DIR on a refusal; the call before the first apt-get, the tree copy and the first write of `.env`; the README section; refuses OK on no block, no function or no call; teeth `env-guard: ...` in `scripts/gates-have-teeth.sh`; `features/a-lost-env-is-not-regenerated-over-a-stack.feature`.)*
82. **The console's revoke button is wired, with a key of its own that only the console holds.** `@claude 2026-11-23`, from the wave's list (it records no decision of the owner): vouchryx serves `POST /v1/revoke` with a bearer key, and the console's `delegation_revoke` command (admin only, passkey-gated, genaryx `crates/api/src/delegation`) posts there when `GENARYX_VOUCHRYX_URL` and `GENARYX_VOUCHRYX_REVOKE_KEY_FILE` are set; it refuses to start with one set and not the other. This launcher set neither, so revoking meant a curl from a container with the operator's key, where stack-k8s and stack-up wire the button. Now `install.sh` mints `CONSOLE_REVOKE_KEY` (`gen 40`, `add_env_default`, never rewritten), compose resolves vouchryx's `VOUCHRYX_REVOKE_KEYS` to the operator's key and the console's, two bare keys, so the console's can be replaced without touching the operator's (delete its `.env` line and re-run; vouchryx is recreated by `up` and the console restarted, because it reads the key once at start), and the console names `http://vouchryx:4310` and `/run/console-revoke/revoke.key`. `console_revoke_key_prepare` (between `# console-revoke-key:` markers, before the stack starts) writes `.env`'s value to `./console-revoke/revoke.key` with `printf '%s'` under umask 077, renames it into place (a link planted at the name is replaced, never followed), owner 10001 (`chown -h`), mode 0400, in a directory `0:10001 0710`; a key already equal to `.env` is kept, a changed one replaced; never printed. Only the console mounts `./console-revoke`, read only. Every install, where vouchryx and the console run, sends vouchryx an empty revocation with the console's key, which it refuses 400 for naming nobody after accepting the key (nothing is revoked, and vouchryx logs the refusal on its own log, not on the bus), and the same with a key it does not hold, which must be 401; status only checks the console can read its file. Named limits: on a box where vouchryx does not run (`WITH_AGENT_TOKENS=0` and no delegation) the button answers that vouchryx is unreachable; the key is bare, so it can revoke by `jti` and by subject, as the operator's can (a scoped key cannot revoke by `jti`, which the console's command offers). *(gate: `scripts/console-revoke-is-wired.sh`: the resolved console and vouchryx (address, key file, read-only mount, no other service mounting it, the two keys and the operator's alone when the console's is empty, a shared network), the lifted block run in scratch with chown recorded (exact bytes, 0400, uid 10001, the directory 0:10001 0710 under umask 077, kept, replaced, an empty value refused, a planted link not followed, nothing printed), the mint, the call before the first `up` and the two install checks; teeth `console-revoke: ...` in `scripts/gates-have-teeth.sh`; `features/the-console-can-revoke-a-delegation.feature`.)*
83. **Every install asks the running box, producer by producer, that it can write its own stream and nothing else on the bus.** `@claude 2026-11-23`, from the wave's list, which asked for per-producer streams on this box as stack-k8s closed them on 2026-11-11 (its invariant 89). The layout was already here (invariant 41: each stream owned by its writer, 0640, the bus directory root's 0751), held in `compose.yaml` by a gate, and the README still said any writer could append to any other plane's file. What nothing did was ask a live box. `bus_writers_probe` (between `# bus-writers:` markers) runs, as an install check, one throwaway busybox per row of `BUS_WRITERS` (uid, gid, extra groups and stream, the same as compose.yaml gives each writer), with no network, against the live events volume: every stream is named to it from the table, never a glob, because a uid outside the bus group can enter the 0751 directory and not list it; its own stream must take `: >>` (no byte written), and every other stream must refuse an append, a rename and a hard link, and the directory must refuse a new file; a rename that went through is put back at once and the probe stops there, a link is removed. A producer's missing stream fails. The FinOps console's stream is not in the table: the add-on's one-shot creates it, and install.sh does not know the add-on (invariant 24). Every attempt runs in a subshell: in busybox sh a failed redirection on `:`, a special builtin, ends the whole shell, so the first draft stopped at the first refusal and failed a healthy bus. @measured the probe lifted from this branch and run as root in a Debian 13 VM (Docker 26.1.5) against the events volume of a stack installed from this wave's tree, 2026-11-23: a healthy bus `rc=0`; with `wardryx.ndjson` made 0660, every producer in the bus group reported `appended to wardryx.ndjson`; with the directory made 0775, the first producer reported `renamed tokenfuse.ndjson` and stopped, and the bus afterwards held every stream under its own name. Not in status: it is an install check, like the chain verifier's three. Named limits: it asks with the uids and groups the table names, so a service whose user line changes without the table is caught by the gate, not by the box; a plane writing false lines into its own stream is not something a layout can stop. *(gate: `scripts/bus-writers-are-probed.sh`: the table against every stream a root one-shot creates and every service that writes the bus read-write; the lifted probe against a stub `docker` that runs its own script over a scratch bus with modes standing in for the uids, for a healthy bus, another stream left writable, the directory left open (and the rename put back), an own stream closed, and a box with no costcrew stream; the install check; the README; refuses OK on no table, no function, no stream or no Docker; teeth `bus-writers: ...` in `scripts/gates-have-teeth.sh`; `features/every-producer-is-asked-on-the-box.feature`; CI's install legs run the check on a real box.)*
84. **A piped install runs the latest release's tree, and only once that tree's cosign bundle checks against this repository's release workflow on that tag; `main` only by name.** `@decided 2026-11-23` (paraphrased): `curl | bash` installs the latest release tag, the fetched tree is checked against a cosign-signed bundle, and `main` only with an explicit flag. `@claude 2026-11-23`, the shape, reviewed by a second model before it was written. A piped install used to fetch `install.sh`, then `compose.yaml`, the seccomp and AppArmor profiles, guest-door's Caddyfile and a drill scenario, one by one, from `raw.githubusercontent.com/.../main`, with no check. Now `.github/workflows/release.yml` has two jobs: `tree`, which also runs on a pull request that edits the file (estate-gates C17), packs the tree and checks install.sh and compose.yaml sit at its top; and `publish`, guarded to a tag (`startsWith(github.ref, 'refs/tags/')`), which on a pushed `v*` tag checks the tag is `STACK_VERSION` and has release notes, packs `git archive` of the tag as `stack-single.tar.gz` (prefix `stack-single/`, `gzip -n`), signs it keyless with `cosign sign-blob --bundle` (the installer's own pinned cosign, checked against its SHA-256), verifies it the way the installer will, and uploads the tarball, its bundle, its SHA-256 and the bootstrap `install.sh` to the release, creating a DRAFT if there is none, so a person still publishes and `releases/latest` never lacks the signed tree. In `install.sh` the `# tree-bootstrap:` block, after the cosign block and before anything is installed or written, runs only when no tree is beside the script (`BASH_SOURCE`, never the current directory) and no verified tree was handed over: it makes a temporary directory, takes the tag from `STACK_TAG` or from the redirect of `releases/latest` (no API call), refuses anything but `vX.Y.Z`, refuses a latest older than the script's own `STACK_VERSION` (whoever serves the releases also says which is the latest, so a mirror could name an older signed one; a release named by `STACK_TAG` is the operator's choice, judged by the floor), fetches the tarball and its bundle, installs the pinned cosign into the temporary directory, runs `cosign verify-blob` with the exact identity `https://github.com/TAIPANBOX/stack-single/.github/workflows/release.yml@refs/tags/<tag>` and GitHub's issuer (not the images' TAIPANBOX-wide regexp), and only then lists the tarball (refusing an absolute path, a `..` or more than one top directory), unpacks it, refuses a tree whose `STACK_VERSION` is not the tag's, and runs that tree's `install.sh` as a child with `STACK_TREE_VERIFIED=<tag>` and stdin closed, after reading and dropping the rest of its own piped script (its questions use /dev/tty, and curl must not end on a closed pipe), then removes the temporary directory, tree and cosign alike, whatever the tree did, and ends with the tree's status. Every failure before that removes the directory too and stops with nothing changed. `INSTALL_FROM_MAIN=1`, from the environment only, fetches main's archive instead, says it is UNSIGNED, and hands over as `main-unsigned`; it is never a fallback, and together with `STACK_TAG` it is refused. `STACK_RELEASE_BASE` moves where bytes come from, never whose signature they need; `REPO_SINGLE_RAW` is gone. Whether a tree is beside the script is read from `SELF`, `BASH_SOURCE[0]` taken at the top level (inside a function bash 5.2 says `main` for a script on stdin), and only a path or the name bash was handed counts. Section 1 refuses with no tree beside it, and the journal records the verified tag (`commit=<tag>` or `main-unsigned`) only for a tree inside the bootstrap's own temporary directory (`tree_tmp_valid`: exactly `stack-single-tree.` and eight letters or digits under `$TMPDIR`, no link), so a variable set by hand names nothing. A clone runs as before. The README's install line is the latest release's `install.sh`. @measured `bash < install.sh` of this branch as root on a Debian 13 VM, against this tree served from the VM as release v1.12.0 (`STACK_RELEASE_BASE=http://127.0.0.1:8998/...`), 2026-11-23: with no bundle, exit 1 "carries no signature bundle ... Nothing was changed"; with a bundle that is not one, the pinned cosign v3.1.3 fetched and run, exit 1 "does not carry a signature from this repository's release workflow on v1.12.0 ... cosign said: Error: bundle does not contain cert for verification"; in both, no STACK_DIR and no temporary tree left. Named limits: the bootstrap script itself is trusted on TLS alone, as any `curl | bash` is; anyone who can push a `v*` tag can cause a valid signature, so the tag ruleset is the boundary; an older signed tag is held back only by invariant 68's floor, and a same-index downgrade passes, as before; the positive path (a real signed release installed by a pipe) needs a tag pushed after this change, and until then a piped install of the latest release (v1.12.0, which carries no assets) is refused; a pull request cannot sign as release.yml, so CI proves the refusals and the gate proves the order with stubs. *(gate: `scripts/piped-tree-is-verified.sh`: the lifted block against a stub `curl` and cosign and fixture releases (the latest signed, a bad signature, no bundle, another version, a `..` member, a bad tag, `STACK_TAG`, `INSTALL_FROM_MAIN=1`, both together, a tree beside the script, a verified tree handed over), the exact identity and issuer, release.yml's trigger, signing and assets, no raw `main` fetch in install.sh, section 1's refusal and the README line; `scripts/no-unverified-download-outside-build.sh` exceptions 2 and 3; `scripts/rollback-floor.sh` for section 1 with no tree and a verified tree; teeth `piped-tree: ...` and three `no-download-outside-build: ...` in `scripts/gates-have-teeth.sh`; `features/a-piped-install-takes-a-signed-release.feature`; CI's `piped` job pipes install.sh against this tree served with no bundle and with a bad one and requires both refused, nothing created.)*
85. **Every service carries a memory limit of its own.** `@claude 2026-11-23`, from the wave's list: one service of thirty-one had a `mem_limit` (the browser, 2g), so a plane that leaked, or a query over a trace that grew, could take the whole box's memory, and the kernel's OOM killer then stops whatever it picks, the policy database or the tunnel among them. Now every service has a `mem_limit` in its own block, beside its `pids_limit`, and the `x-baseline` anchor carries none, so a number is chosen per service and never inherited (the 2026-11-07 decision of no default memory limit holds: there is still none in the anchor). A limit is a ceiling against a runaway, not a size. @measured `docker stats --no-stream`, the default install plus `WITH_TYPED=1` from this tree on a Debian 13 VM (Docker 26.1.5, Compose 2.26.1) 2026-11-23, idle and during 1,800 refused calls to the gateway 60 at a time: every plane between 0.5 and 30 MiB (policy-db 29.4, wg 19.5, caddy 16.7, the guests' proxies 14 to 15, the Go and Rust planes 6 to 9). The numbers: 64m for the two root one-shots; 128m for guest-door and guest-callback; 256m for keyryx, vouchryx, typryx's proxy, wg, caddy and the drill; 512m for wardryx, scopyx, typryx, the MCP broker, the control plane and the crew's runner; 1g for policy-db, both gateways, focus-export, costcrew, idryx and idryx-detect (they load the whole bus, which is not rotated), verdryx-slo (28 days of both doors' traces; killed, it writes no line, which reads as none, invariant 66), verdryx-drift, record-seal, and since 1.14.1 the keyryx witness, agent-conform and heraldyx, the other readers of the whole bus; 2g for the console and the browser. @measured on forge 2026-11-25 upgrading 1.12.0 to 1.14.0: `agent-stack-keyryx-witness-1` `Restarting (137)`, killed by the kernel at 256m seventeen times and more while it re-hashed a bus that has never been rotated, so the first install ended with a failed check; the idle VM measurement had not shown it. The console, focus-export, the gateways and the readers of the whole bus or trace do work an idle measure does not show, so they get room for the work, not for the idle. At a ceiling the kernel stops that one container and compose starts it again. Named limits: no run has driven a backtest or a focus-export over a large trace against these ceilings; a box that needs more raises the one number in compose.yaml. *(gate: `scripts/every-service-has-a-memory-limit.sh`: on the resolved configuration with every profile on, every service has a limit written in its own block, none in an anchor, each between 64 MiB and 4 GiB, a long-running one at least 128 MiB, and the heavy ones (console, focus-export, both gateways, policy-db, the browser, idryx and idryx-detect, verdryx-slo and verdryx-drift, record-seal, the keyryx witness, agent-conform, heraldyx) at least 1 GiB, each with its reason; refuses OK on no service or no Docker; teeth `mem-limit: ...` in `scripts/gates-have-teeth.sh`; `features/every-service-has-a-memory-limit.feature`.)*

86. **Keyryx custody announces every key change on a stream of its own on the bus, and nothing in this launcher hands it a network admin key.** `@decided 2026-11-23` (paraphrased): rotating and revoking Keyryx keys is a command line over custody's unix socket, root only, with no network admin key, and the console shows the state read only. `@claude 2026-11-25`, the shape. keyryx 0.2.0 (pinned here, custody and witness on one pin) serves `rotate` and `revoke` only on `KEYRYX_DATA/admin.sock`, to root and custody's own uid (SO_PEERCRED), refuses to start with any value in `KEYRYX_ADMIN_KEYS`, and refuses to start without `KEYRYX_EVENTS`, the file it announces each change into (`key_rotated` info, `key_revoked` high). compose.yaml sets `KEYRYX_EVENTS: /var/lib/stack/events/keyryx-custody.ndjson` and mounts the `events` volume read-write into custody for it; init-volumes pre-creates the file `20101:10001 0640`, because the bus directory is root's (invariant 41) and custody opens the stream O_NOFOLLOW and writes only a regular file with one link that it owns. heraldyx 0.10.0 reads the stem `keyryx-custody` as source `keyryx` (its `internal/stream/stream.go`) from the bus directory it already reads, so a revocation is mailed at the default severity and a rotation goes in the digest; `BUS_WRITERS` (invariant 83) asks the box that custody can append to its own stream and to no other. `docker compose exec keyryx keyryx admin rotate <name>` runs as custody's uid, which the socket serves; the README says so and names the two pinned names (`keyryx.delegation-root`, `trailryx-root`) a rotation makes the operator re-pin. `KEYRYX_STATEMENTS_DIR` (keyryx 0.2.0, public copies of statements for heraldyx's checkpoint gate) is not set, and heraldyx's checkpoint gate stays off: no producer on this box writes signed checkpoints yet, so the gate would have nothing to check. Named limits: trailryx 1.9.0, the record plane pinned here, does not seal custody's two event types, so they are mailed and not in the record, and the console shows custody's state (its Keys tab), not the events; a person who can run a command in custody's container can rotate, as keyryx's README says; the witness keeps its 1g ceiling (invariant 85) until a run on a large bus shows keyryx 0.2.0's bounded reads let it come down. *(gate: `scripts/keyryx-custody-announces-on-the-bus.sh`: on the resolved configuration, one custody service at keyryx 0.2.0 or later with the witness on the same pin, its `KEYRYX_EVENTS` the stem `keyryx-custody` in the bus directory, mounted read-write from `events`, outside `KEYRYX_DATA`; init-volumes making it for custody's uid, group 10001, 0640; heraldyx at 0.10.0 or later reading the bus; `KEYRYX_ADMIN_KEYS` in no service and assigned on no live line of compose.yaml or install.sh; the README naming both admin commands; refuses OK on no custody service, no init-volumes or no Docker; `scripts/bus-names-match-their-source.sh` row `keyryx-custody -> keyryx` with heraldyx 0.10.0 or later; `scripts/no-plane-writes-another-planes-stream.sh` and `scripts/bus-writers-are-probed.sh` for the stream's owner; teeth `keyryx-custody: ...` and `bus-names: the heraldyx pin goes back before custody's stream` in `scripts/gates-have-teeth.sh`; `features/keyryx-custody-announces-on-the-bus.feature`.)*

87. **The console runs genaryx's own release image, and its three read-only Assure tabs read what heraldyx, Keyryx custody and the record seal keep on this box, at the paths those planes use, and can change none of it.** `@decided 2026-11-23` (paraphrased): genaryx gets its own tags and releases like the other planes. `@claude 2026-11-25`, the shape. The console, `verdryx-slo` and `verdryx-drift` run `ghcr.io/taipanbox/genaryx:v0.1.0` by digest, signed by genaryx's own `release.yml` (the same runtime contract as `genaryx-console`: uid 10001, port 7420, `/srv/ui`, `/var/lib/stack`), so the signer (invariant 44) no longer accepts stack-k8s's `console-image.yml`. `BUILD_FROM_SOURCE` builds genaryx's root `Dockerfile` with its four tools as named build contexts (`stack/genaryx:dev`), and install.sh finds the console's image by naming the service (`config --images console`), not by grepping a repository name. genaryx v0.1.0 adds three tabs, each "not configured" without its setting, so a wrong path is a quiet empty tab: Notifications reads heraldyx's dispatch journal, `GENARYX_HERALDYX_SENT=/var/lib/stack/heraldyx/sent.ndjson`, beside heraldyx's state file on `heraldyxstate`, mounted read only at heraldyx's own path (the journal is 0640 in group 10001, the console's group); Keys reads custody's `GET /v1/state` and `GET /v1/keys` at `GENARYX_KEYRYX_URL=http://keyryx:4340` over `core`, routes that need no credential and that every service on `core` already reaches, and leaves `GENARYX_KEYRYX_WITNESS_URL` unset because the witness has no network (invariant 43); Record reads the seal's data directory, `GENARYX_TRAILRYX_DATA_DIR=/var/lib/stack/records`, from `records` read only, with `TRAILRYX_WITNESS_ATTESTATIONS=/run/keyryx/attestations` from `keyryxattest` read only for the pack its Verify makes. No tab has a control. `BUILD_FROM_SOURCE` moves the exact line `CONSOLE_IMAGE=stack/genaryx-console:dev` an earlier release wrote to `stack/genaryx:dev`, because `add_env_default` never rewrites a line and the box would go on running its old local console; an empty console image from compose stops the install rather than turning approver statements or previews off. Named limits: the Keys tab shows no witness head on this box; a `sent.ndjson` an older heraldyx wrote keeps its mode, so the Notifications tab can read it as unreadable until heraldyx starts a new one; a local build pulls genaryx's engine images by digest without a signature check; a `CONSOLE_IMAGE` naming the old `genaryx-console` image is refused at the signature check; Record shows nothing on a box run with `WITH_RECORD=0`; the console's engines inside the image (wardryx v2.8.0, tokenfuse v1.25.0, trailryx v1.6.0) are genaryx's pins, and the proofs (invariant 56) replay with those, which may trail the planes this box runs until genaryx cuts a release with the stack's pins. *(gate: `scripts/console-reads-the-assure-tabs.sh`: on the resolved configuration, the console at `ghcr.io/taipanbox/genaryx` v0.1.0 or later and every service running the console's image on the same reference; the journal path derived from heraldyx's `HERALDYX_STATE` and heraldyx's volume mounted at heraldyx's target; the Keys URL derived from custody's service and `KEYRYX_ADDR` with a shared network; no witness URL while the witness has no network; the data directory derived from the seal's own `data=` and the seal's volume, and the attestations at the seal's path; none of those volumes writable in the console; refuses OK on no console, heraldyx, custody or seal, or no Docker; teeth `console-assure: ...` in `scripts/gates-have-teeth.sh`; `features/the-console-reads-the-assure-tabs.feature`; `scripts/images-are-verified.sh` for the signer.)*

88. **This site's vouchryx issuer is its own, and it is the issuer every door trusts.** `@decided 2026-12-09` (paraphrased): every site of the estate has a vouchryx issuer of its own, and the issuer the doors trust is that one, checked at start. `@claude 2026-12-09`, the shape. compose.yaml was `VOUCHRYX_ISSUER: http://vouchryx:4310`, a literal, and install.sh wrote the gateway's `TOKENFUSE_DELEGATION_ISSUER` and wardryx's `WARDRYX_AGENT_TOKEN_ISSUER` as the same literal in two more places, so a site could not move its issuer and two sites issued under one name. Now `VOUCHRYX_ISSUER` is an `.env` line, written on every run (`vx_issuer_apply`, between `# vouchryx-issuer:` markers), and compose reads it as `${VOUCHRYX_ISSUER:-http://vouchryx:4310}`; the default stays, because the issuer is also the base of every DPoP `htu` and on one box `http://vouchryx:4310` is the name its clients reach it at. Both door lines are written from `$VX_ISSUER` alone, never a URL, and `vx_doors_issuer_check` runs after the delegation block and before the first `up`, reading `.env` as compose will: a door issuer that is not exactly this site's stops the run, naming the door and never printing its line, and so does a name held on two lines (compose takes the last). A door line an earlier run left follows a new issuer even when this run writes no door, so the check cannot lock a box. One spelling per site: a lower-case host of whole labels, no trailing dot, a port with no leading zero. `VOUCHRYX_PEER_AUDIENCE` is the outbound half of federation: the peer site's issuer, added to `VOUCHRYX_ALLOWED_AUDIENCES`, so an agent here can ask for a token addressed to the peer; it needs agent tokens on and an issuer of this site's own, not the default and not the peer's, it may not be the default itself, and `none` forgets it. A second-model review before merge found the last five of these. The inbound half (`|peer` in `VOUCHRYX_WORKLOAD_ISSUERS` and the peer's agents in the registry) was the cluster launcher's alone until invariant 91, which brings it here through a registry file; the read-only helpers moved to a `# vouchryx-read:` block before `stack_checks` with it. A refused issuer is never printed. *(gate: `scripts/vouchryx-issuer-is-the-doors.sh`: the resolved configuration with no line, with this site's line and with door lines in `.env`; the door lines written only from `"$VX_ISSUER"`; the call order; the lifted block run in scratch boxes (default, own, re-run, move, ten malformed issuers, peer cases, the startup check; the receiving side is invariant 91); `scripts/agent-tokens-are-wired.sh` section K for the doors on a box with its own issuer; fifteen teeth cases `vouchryx-issuer: ...` in `scripts/gates-have-teeth.sh`; `features/the-vouchryx-issuer-is-the-doors.feature`.)*

89. **Typed answers from Jev come with the hold: a tool call Jev did not answer waits for a person.** `@decided 2026-12-09` (paraphrased): with `TYPED_MODE=jev`, wardryx's `when_absent: hold` applies, so if typryx did not answer, the action waits. `@claude 2026-12-09`, the shape. `typed_resolve` turns `TYPED_RISK_SIGNAL` on when the run asks for jev and says nothing about the signal; the seeded rule (invariant 57) then holds a call that arrives with no signal. Only jev: the stub classifies nothing and an own model is on the box. `TYPED_RISK_SIGNAL=0` beside it, or kept in `.env` by an earlier run, is the operator's off and is never overridden; a bare re-run keeps what the box has. The Jev key stays a file (invariant 18). *(gate: `scripts/typed-risk-signal.sh` case 6: jev without the flag turns the signal on, a bare re-run keeps it, `TYPED_RISK_SIGNAL=0` turns it off and a bare re-run keeps it off, `TYPED_MODE=jev TYPED_RISK_SIGNAL=0` stays off, the stub stays off; teeth `typed-risk-signal: jev no longer turns the hold on` and `... jev overrides the operator's off`; `features/the-typed-risk-signal.feature`.)*

90. **The OpenAI door forwards to Amazon Bedrock only when asked, holding a Bedrock key of its own and writing a trace of its own.** `@decided 2026-12-09` (paraphrased): a door to Bedrock in eu-central-1, its key from the launcher's existing secrets mechanism, off by default, its spend in a FOCUS folder `gateway-bedrock`. `@claude 2026-12-09`, the shape. Bedrock serves the OpenAI chat-completions wire at `https://bedrock-runtime.<region>.amazonaws.com/openai/v1/chat/completions` with a Bedrock API key as the bearer (AWS's Bedrock user guide, read 2026-12-09), which the OpenAI door (invariant 32) already speaks, so `BEDROCK_DOOR=1` is a mode of that door and not a third gateway, which would have cascaded through every gate that counts gateways. `bedrock_resolve`, between `# bedrock-door:` markers and before `door_resolve`, refuses before anything is installed a value of `BEDROCK_DOOR` other than 0 or 1, a region that is not an AWS region name (default `eu-central-1`), a missing or unusable `BEDROCK_KEY_FILE` with no key kept, `OPENAI_DOOR_UPSTREAM`, `OPENAI_KEY_FILE` or `OPENAI_DOOR=0` beside it, a Bedrock setting with the mode off, a Bedrock host given as an OpenAI upstream (in any case, FIPS included), and a saved `OPENAI_DOOR_PROVIDER` other than openai or bedrock (compose names a directory from it); no refusal prints what it was given. On, it hands `door_resolve` the region's route, writing a line only where `.env` does not already say it, so a bare re-run rewrites nothing. `bedrock_apply` writes `OPENAI_DOOR_PROVIDER='bedrock'` and `BEDROCK_REGION`; compose then gives the door `TOKENFUSE_DATA_DIR` `traces/gateway-${OPENAI_DOOR_PROVIDER:-openai}` and mounts `./upstream/${OPENAI_DOOR_PROVIDER:-openai}` at `/run/upstream`, so a provider's key is never in the door while it forwards to another. `upstream_apply` writes the key to `upstream/bedrock/key` (0400, uid 20011) and tells the door to read a key file only when the provider it forwards to has one. `BEDROCK_DOOR=0` turns the door off (unless the run names an upstream to move to) and forgets Bedrock's route, so a later `OPENAI_DOOR=1` cannot send an OpenAI key to AWS; the key stays on the box. init-volumes makes `traces/gateway-bedrock` for 20011 and `focus/gateway-bedrock`; `focus-export` and `verdryx-slo` loop over three doors; the FinOps console gets `COSTCREW_FOCUS_DIR_BEDROCK`, the environment twin of costcrew's `-focus-dir-bedrock` (costcrew main, not in v0.11.0, the pin), because a console that does not know a flag stops and one that does not know a variable ignores it. The stream stays `tokenfuse-openai.ndjson`. Named limits: tokenfuse's price book has no Bedrock row yet, so a call is charged at the fallback price, the top of its range; AWS documents the route for `openai.gpt-oss-20b` and `openai.gpt-oss-120b`, and the door forwards whatever model the caller names; the costcrew connector for AWS's CUR 2.0 has no launch flag and is set up on its own page, so nothing here names it. *(gate: `scripts/bedrock-door.sh`: the resolved door with no provider, openai and bedrock, no other service mounting `./upstream/bedrock`, init-volumes and verdryx-slo; the lifted block with the upstream-key and openai-door blocks run in scratch boxes (on, re-run byte for byte, another region, seventeen refusals with the saved provider, off, off with an upstream, back to OpenAI with only a Bedrock key on the box); the call order; `scripts/costcrew-reads-the-gateway-spend.sh` for the third folder, the console's variable and no `-focus-dir-bedrock` flag; `scripts/no-provider-key-outside-the-gateway.sh` and `scripts/openai-door.sh` read the door's provider-named lines; fourteen teeth cases `bedrock-door: ...` and two `costcrew-reads-spend: ...` in `scripts/gates-have-teeth.sh`; `features/the-bedrock-door.feature`.)*

91. **A peer site's agents come in only bound to that peer: its vouchryx is a `|peer` workload issuer for this site's issuer, its agents are enrolled from a file beside this site's own agent, in a unit of their own with a budget, vouchryx's own image reads every file before it is put in place, and the image the running vouchryx runs is asked whether it takes the live files.** `@decided 2026-12-10` (paraphrased): this launcher can be the receiving site too, with the cluster launcher's semantics, so agent runs go both ways between the home lab and a cloud site and a single small cloud machine can be the hub. `@claude 2026-12-10`, the shape, taken from stack-k8s's invariant 99 and its `lib/vouchryx-federation.sh`, and narrowed where a second-model review found this launcher's shell rules wider than vouchryx's own grammar. Settings, from the environment: `VOUCHRYX_PEER_ISSUER` with `VOUCHRYX_PEER_JWKS_FILE`, together and with an issuer of this site's own (not the default, not the peer's), `VOUCHRYX_PEER_AGENTS`, comma-separated `<local id>=<peer subject>` pairs, and `VOUCHRYX_PEER_BUDGET_USD`; `VOUCHRYX_PEER_ISSUER=none` takes the peer away and `VOUCHRYX_PEER_AGENTS=none` empties the list. `vx_peer_resolve` (in `vx_issuer_resolve`, before anything is installed) refuses: a setting given without the issuer, `none` beside a key set, agents or a budget, a peer issuer that is not a lower-case host with a plain path (no trailing slash, `%`, `+`, bracketed address, `|`, `,`, `#`, quote, space or newline: vouchryx url.Parses the issuer of every workload binding and refuses the whole registry over one it cannot parse, and the cluster launcher has the same rule), the default or this site's issuer as the peer, agent tokens off, a peer also in `VOUCHRYX_TRUSTED_ISSUERS`, `VOUCHRYX_PEER_AUDIENCE=none` beside a peer (a contradiction, not silently overridden), a key set that is not a readable regular text file of at most 64 KiB holding one JSON object with a `keys` list of at least one key, each with a `kty` and a `kid` (vouchryx's parseKeySet refuses the set over one key without either), no private or symmetric member and no `\u` escape (which could spell one), agents with an upper-case letter in a local id, a subject or this site's trust domain (vouchryx enrols no such id, its `agentEntry`, and refuses the whole registry over one line), a pair that is not one, a local id outside `agent://peer.<trust domain>/<name>`, a subject that is not an agent id, either side named twice, and peer agents with no budget for unit `peer`: on a box whose identity map the installer mints, `VOUCHRYX_PEER_BUDGET_USD` (a positive figure with at most two decimals, kept in `.env`; the minted map then declares `{"id": "peer", "budget_usd_month": ...}`), on a box whose map is the operator's, unit `peer` with a `budget_usd_month` above 0 in that map (tokenfuse treats a unit with no budget as attribution only, so a peer's agents would spend here with no unit limit). A refusal names the rule and the entry's place, never the value. The agents are kept until they are changed: the same peer named with a new key set and no agents keeps the kept list, another peer over a kept list is refused. A peer's issuer is also an audience agents here may ask for, and `VOUCHRYX_PEER_AUDIENCE` naming another site than the peer is refused: one peer per site. `vx_peer_apply`, right after `agent_tokens_apply`, stages this site's enrolled line and one line per peer agent, `<local id>|peer|local|workload:<peer>#<subject>`, as `delegation/agents.next` and the key set as `delegation/peer.jwks.next`, root-owned 0444 (vouchryx reads neither name), and changes nothing else. In section 3e, once the images are pulled, `vx_peer_parse_check` starts the vouchryx image compose resolves in a throwaway container (no network, no capability, read-only root, vouchryx's uid, a throwaway signing key) over the staged files and requires it to start enrolling exactly the staged agents with one workload issuer; anything else stops the run with vouchryx's own reason, digests taken out, and the staged files removed, because the shell rules are a copy of vouchryx's grammar and a copy drifts. Only then does `vx_peer_commit` change `.env` and the files together: it writes `VOUCHRYX_PEER_JWKS_SHA256` (the key set copy's digest) first, then `VOUCHRYX_PEER_ISSUER`, `VOUCHRYX_PEER_AGENTS`, `VOUCHRYX_PEER_BUDGET_USD`, `VOUCHRYX_WORKLOAD_ISSUERS='<peer>|<own>|/etc/vouchryx/peer.jwks.json|peer'` and `VOUCHRYX_AGENTS_FILE=/etc/vouchryx/agents`, forgets `VOUCHRYX_AGENTS` (vouchryx refuses both), and renames both files into place last, so a refusal leaves `.env` as the last run left it, and any state a failure in between leaves is refused rather than read as a new peer's issuer over an old peer's keys: a kept key set copy whose digest is not the recorded one is refused by the next run and by `status` (an automated review after the first fix found that order). `vx_peer_check` then reads them back. The order matters on a box already running with a peer: vouchryx reads the agents file again every 30 seconds without a restart, and given a file it refuses it keeps the registry it holds, so a removed agent went on getting tokens while every check was green (reproduced by the review on a real vouchryx v0.10.0). After `up`, the install sends vouchryx a hang-up once it answers HTTP on the stack network, any status (`vx_hup`, install only; vouchryx sets its handler before it listens), and `vx_registry_ok` asks vouchryx itself, never its log (`@claude 2026-12-10`: a log rotated away or emptied made the earlier `vx_reload_ok` read a healthy box as a fault): the running container's own environment names exactly the agents file and workload issuer line `.env` holds, and `vx_registry_read` starts the image that container runs (`docker inspect` `.Image`) once over the live `./delegation`, read only, with those values, a throwaway signing key, no network and `VOUCHRYX_ADDR=127.0.0.1:65536`, a port it cannot listen on, so it reads its files, says what it enrolled and exits (`--rm`); it must enrol exactly the agents file's lines and one workload issuer. vouchryx v0.10.0 serves no route that names its registry, so this is the closest reading of its state there is, and it reads what the image WOULD take, not what the running process holds: a file the same image takes there it takes in the running process at the hang-up or its next tick, and a file it refuses there it refuses there too, keeping the old registry. `vx_peer_parse_check` reads the staged files through the same helper. `@claude 2026-12-10` (vouchryx v0.11.0, issue #222): an agents file of no agents is vouchryx's valid fail-closed state, so it starts, says `the agents file ... enrols no agent, so the client_credentials grant refuses every agent` and prints no `grant is open` line; `vx_registry_says` reads that sentence when the file holds no agent, and the read is bounded by `timeout 60` where the box has it. From v0.11.0 removing an agent from the file revokes its tokens, and the first start writes `<VOUCHRYX_REVOCATIONS_PATH>.enrolled` and revokes nobody: a peer agent removed by a run is refused at the doors from then on. A box with no peer passes. compose.yaml hands vouchryx both variables as `${...:-}` and reads both files through the `./delegation` mount it already had, read only and into vouchryx alone. A re-run that names nothing rewrites the same bytes; with no peer every peer line and file goes and `VOUCHRYX_AGENTS` stays as `agent_tokens_apply` writes it, and a kept peer line is printed in the note only when it passes the peer rule. @measured `docker compose --profile '*' config` of origin/main's compose.yaml against this one, same stand-in `.env` with no peer, 2026-12-10: the only difference is `VOUCHRYX_AGENTS_FILE: ""` and `VOUCHRYX_WORKLOAD_ISSUERS: ""` on vouchryx, which vouchryx v0.10.0 reads as unset; the new keys recreate vouchryx once on the upgrade, which spends one certified key under invariant 72's bound. `vx_peer_check`, in a `# vouchryx-read:` block defined before `stack_checks` because `status` runs before the rest of install.sh is read, runs before the first `up` and in `status` through `vx_check`, which prints its reason under the FAIL: every peer line held once, the workload line exactly the peer's for this issuer, the agents file named and `VOUCHRYX_AGENTS` gone, the key set copy a plain file passing the same rules whose digest is the recorded one, the agents file a plain file no group or other can write whose first line is this site's operator agent and whose other lines are exactly the kept pairs, and no workload line or agents file on a box with no peer. Where this launcher differs from the cluster launcher, on purpose: the org of the peer's agents is `local` (this launcher enrols its own agent in `local`, the cluster launcher in `stack`), and a changed file reaches the running vouchryx by its reload and the hang-up rather than by a restart of vouchryx and the doors. Named limits: a peer's revocations are not read here (vouchryx README, Limits); the key set file follows the peer's rotation only when the operator gives it again; with peer agents, `RECORD_TRUST_DOMAIN` has to be in `.env`, because a later run reads the peer namespace from it. *(gate: `scripts/vouchryx-issuer-is-the-doors.sh` section D: the resolved configuration with no peer and with the peer's lines, the `./delegation` mount read only into vouchryx alone; the call order (staged files read by vouchryx's image after section 3c, put in place, checked, all before the first `up`) and the three checks in `stack_checks`; the minted map's unit `peer`; both blocks lifted and run in scratch boxes (a peer with two agents, the re-run byte for byte, no agents, a rotated key set keeping the agents, `VOUCHRYX_PEER_AGENTS=none`, another peer over a kept list, the audience naming the same peer, `VOUCHRYX_PEER_AUDIENCE=none` beside a peer, `none`, a box with no peer, a lost key set copy, a swapped one, sixteen malformed peer issuers, thirteen bad key sets, seventeen bad agent lists each refused for its own rule and never printed, an upper-case trust domain, the budget missing, malformed or given for no agents, five operator maps, a hand-edited kept peer line under `none`), the check at start and in status (its reason printed) on fourteen tampered boxes, the registry check against a stub docker on eleven boxes (it never reads a log), and vouchryx's pinned image over the staged files of a good run and three it refuses, with `.env` left without the peer (Docker, which CI has; without it the gate says it measured nothing); fifty-two teeth cases `vouchryx-peer: ...` in `scripts/gates-have-teeth.sh`; `features/a-peer-sites-agents-come-in-bound-to-it.feature`; CI's `install (peer)` job installs a peer on a fresh runner, refuses an upper-case local id with `.env` and the files unchanged, changes the agents list and requires the running vouchryx to take it with the removed agent gone, re-runs and reads `status`.)*

92. **A gateway key the installer mints speaks for one agent: the agents' key is the operator agent's own, each other agent named in `AGENT_NAMES` gets a key of its own, `"shared": true` is said only by the processes that speak for many and each names its agents, the MCP broker holds static keys to the gateway's map, and an installed box moves over on its next run.** `@decided 2026-12-10` (paraphrased): the installer mints one key per agent, following the gateway's rule that a map entry able to speak as more than one agent is refused unless it says it is shared; shared stays only where one process really speaks for many, narrowed to the agents it serves; the installer refuses a map the pinned gateway would refuse; an installed box gets new keys on its next run and a way back, and is told it has to hand each agent its new key. `@claude 2026-12-10`, the shape. tokenfuse's invariant 159 (tokenfuse#582, after v1.29.0) refuses at start, exit 2, an entry whose `agents` is a pattern ending in `*`, more than one agent or no list, unless it says `"shared": true`, and from it the MCP broker reads `TOKENFUSE_IDENTITY_MAP` and refuses a static key that names an agent its entry does not (403 `identity_mismatch`). v1.29.0, pinned here, ignores an unknown field, so the maps below load on both, and the pin is not moved by this change. `mint_key_entry` writes every minted entry and adds `"shared": true` exactly when it names more than one agent or a pattern. The minted map: `felyx` to Felyx's id; `agents` to exactly `agent://<td>/agents/operator`, the agent vouchryx enrols (invariant 40); `drills` to each id mockryx's gateway drills speak as (`MINT_DRILL_AGENTS`), shared; `drills-broker` at the broker to each id its drills speak as (`MINT_DRILLS_BROKER_AGENTS`), shared; `broker` to the operator agent alone, never a peer site's agent, because the gateway's tool-call check reads no map and a peer agent's token carries unit `peer`, which the gateway refuses 403 `unit_contradicts_map` once any key names that agent in another unit (invariant 91); `costcrew` to `agent://<td>/costcrew/*`, shared, because the crew's runner speaks for every analyst a person hires and the roster is not known at install; `stack-single` to the installer's own check id. `AGENT_NAMES=a,b` (lower case, a digit or letter first, at most 63 characters, at most 64 names, not `operator`, kept in `.env` as `GATEWAY_AGENT_NAMES`, `none` to clear) mints `agent-<name>` bound to exactly `agent://<td>/agents/<name>` in unit `agents`, its secret in `.env` (`GATEWAY_AGENT_KEYS`) and in `agent-keys/<name>` (0600, the directory 0700); a name dropped from the list has its file removed and its key refused from that run on; a refused value is never printed; `AGENT_NAMES` on a box given its own keys file is refused, because the installer mints nothing there. Under agent tokens a named agent's key is static, so it is admitted only when `STATIC_KEY_IDS` names it (invariant 47). An installed box whose `.env` has a `GATEWAY_AGENT_KEY` and no `GATEWAY_KEYS_PER_AGENT=1` gets that key minted again, once, because everyone it was handed to under `agents/*` could otherwise speak as the operator's agent; the run says so, `agent-key` holds the new key, Felyx's and the drills' keys are kept, and `mint_apply` writes `GATEWAY_KEYS_PER_AGENT=1` only after the gateway image took the map (section 3e), so a failed run mints again harmlessly. The way back is the older tree: it binds the same `GATEWAY_AGENT_KEY` to `agents/*` again and drops the named agents' keys. When the pinned image refuses a map, the refusal adds, when the image's words name invariant 159, how to fix it (one key per agent, or shared where one process speaks for many) and still says nothing was changed. `identity_many_warn` reads each door's staged map, after the image check and before it is put in place, with python3 in the console image on no network, and names each key that the next tokenfuse would refuse; it only warns, because v1.29.0 runs that map. compose.yaml hands the broker `TOKENFUSE_IDENTITY_MAP: ${GATEWAY_IDENTITY_MAP:-}`, `TOKENFUSE_IDENTITY_STRICT: enforce` and `./identity` read only (it never holds the gateway's keys, `scripts/identity-files-are-checked.sh`), and a new map restarts the broker beside the gateway. Named limits: the crew's key can still speak as any analyst under `costcrew/`; a box given its own keys file keeps whatever its map says until the next tokenfuse refuses it, and the warning is all it gets until then; under v1.29.0 the broker reads no map, so the broker half takes force with the pin move. *(gate: `scripts/a-key-speaks-for-one-agent.sh`: the minted map on a fresh box, with agent tokens, a crew ceiling and a peer, every entry judged against invariant 159 and against the exact agents it must name, no key naming a peer site's agent, the drills' ids literal and under their own domains; the upgrade from a box minted before, minted again once, the marker, the other keys kept, a second run changing nothing; `AGENT_NAMES` (files, modes, a re-run, a dropped name, `none`, six refusals never echoed, an operator's keys file) and the static list; a gateway refusal naming invariant 159 against a stub docker; the broker's map, mount and restart, no guidance binding `agents/*`, the order of `identity_many_warn`; with Docker, the pinned gateway reading the minted map, the drills' lists against the scenarios in the pinned mockryx image, and the warning in the console image; refuses OK on no block, no function or no Docker; `scripts/metered-doors-require-keys.sh`, `scripts/broker-callers-are-gateway-keys.sh`, `scripts/costcrew-runner-spends-through-the-gateway.sh` and `scripts/broker-key-is-the-keys-file-line.sh` for the entries they already judged; teeth `a-key-speaks: ...` in `scripts/gates-have-teeth.sh`; `features/a-key-speaks-for-one-agent.feature`; CI's install legs call the gateway as the operator agent with its key and are refused 403 as another agent.)*

93. **Every key the gateways admit is rated, every unit the installer mints carries a monthly budget, and the run id stays the caller's.** `@decided 2026-12-10` (paraphrased): the launcher bounds what one key can spend as the cluster launcher does: a rate on every key with defaults of 2 calls a second, a bucket of 10 and 8 in flight, a monthly budget on every minted unit, and a plain statement that the run id is the caller's. `@claude 2026-12-10`, the shape. tokenfuse reads `TOKENFUSE_KEY_RPS`, `TOKENFUSE_KEY_BURST` and `TOKENFUSE_KEY_CONCURRENCY` (its `ratelimit.rs`, in v1.29.0 and v1.30.0) and answers a call over either with 429 and `Retry-After` before anything is reserved; a value it cannot read stops it before it listens. Both gateways set them from `${KEY_RPS:-2}`, `${KEY_BURST:-10}` and `${KEY_CONCURRENCY:-8}`. The `# key-limits:` block checks a value given on the run or kept in `.env` before anything is installed (a rate above 0 and at most 1000000 with three decimals, a bucket of 1 to 1000000, a whole number in flight from 1 to 1000000), never prints a refused value, and keeps a value given in `.env`. Every unit of the minted map carries `budget_usd_month`: `UNIT_BUDGETS`, `unit=usd,...` over `console`, `agents`, `drills`, `broker`, `install-check` and `costcrew`, each once, above 0, else `KEY_LIMITS_DEFAULT_BUDGETS` (50, 100, 10, 25, 5, 50); unit `peer` keeps `VOUCHRYX_PEER_BUDGET_USD` (invariant 91) and is refused there by name. This amends invariant 35, whose minted map carried no budget. tokenfuse neither assigns a run id nor binds one, so a caller that names a new run on every call gets a new run ceiling (invariant 20) each time: what bounds it is its key's rate and its unit's month, which the README says. A map of the operator's own carries the budgets written in it. *(gate: `scripts/keys-and-units-are-bounded.sh`: every gateway in compose.yaml (the image with no subcommand) with the three variables and their defaults; the lifted block run in scratch boxes for good values kept in `.env`, seventeen refusals never echoed and with `.env` untouched, two bad lines kept in `.env`, and unit `peer` pointed at its own setting; the identity-mint block run for the defaults and for `UNIT_BUDGETS`; the README's words; refuses OK on no gateway, no block or no unit; `scripts/metered-doors-require-keys.sh` requires a budget above 0 on every minted unit; eleven teeth cases `keys-and-units: ...` in `scripts/gates-have-teeth.sh`; `features/a-key-and-a-unit-are-bounded.feature`; CI's install legs with agent tokens on send twenty calls at once on one key and require a 429.)*

94. **A peer site's signed revocation list reaches vouchryx through a keyless carrier, vouchryx 1.0's operator journal sits on its private volume, and the doors read the list every 3 seconds.** `@decided 2026-12-19` (paraphrased): the launcher pins vouchryx 1.0 with the doors' new minors and carries what 1.0 needs: the peer-revocations line, the audit path and, for a peer, a carrier. `@claude 2026-12-19`, the shape. vouchryx 1.0 refuses to start with a `|peer` workload issuer that has no `VOUCHRYX_PEER_REVOCATIONS` line (`<issuer>|<file>` or `<issuer>|unread`) and reads a peer's signed list (`GET /v1/revocations.jws`) only from a file; its signing process keeps no route out, so a carrier does the fetching. compose.yaml hands vouchryx `VOUCHRYX_PEER_REVOCATIONS: ${VOUCHRYX_PEER_REVOCATIONS:-}` (empty on a box with no peer) and `VOUCHRYX_AUDIT_PATH: /var/lib/vouchryx/audit.ndjson`, on `vouchryxdata` beside the revocation store and never on the bus, so the journal outlives the container and no plane can read it as a stream. `vouchryx-peer-sync` runs vouchryx's own image (`peer-sync --from=<address> --to=/var/lib/vouchryx-peer/revocations.jws --every=3s`) as `20003:10001` in profile `peer-sync`, on `edge` alone, with no environment, no key and no port, writing the one volume `peerrev` that vouchryx mounts read only; init-volumes makes the volume on every box, `20003:10001 0755`. `VOUCHRYX_PEER_REVOCATIONS_URL` (from the environment, kept in `.env`, `none` to forget) is the address of the peer's signed list: http or https, a lower-case host, a plain path ending `/v1/revocations.jws`, nothing a shell or a command line could misread, and never kept across a change of peer. A peer with an address is written `<peer>|/var/lib/vouchryx-peer/revocations.jws` and starts the carrier; a peer with none is written `<peer>|unread`, which keeps the exchange as it was, the installer says so, and the carrier does not run. `peer-sync` is in `PROFILES_INSTALLED`, so a run that drops the peer or the address stops and removes the carrier. `vx_peer_check` (install and `status`) reads the line back and refuses a box with a line and no peer, or the wrong line. The doors read vouchryx's list every 3 seconds: the installer writes `TOKENFUSE_DELEGATION_REVOCATIONS_INTERVAL_MS` as 3000 (it was 12000), and wardryx's own interval defaults to 3 seconds and is not named here. vouchryx is one instance on one private volume, which its 1.0 lock now enforces; a second vouchryx on the same volume refuses to start. *(gate: `scripts/peer-revocations-are-carried.sh`: on the resolved configuration, the carrier's profile, image, uid, network, environment, volume and command against the file vouchryx reads, vouchryx not on edge and mounting the list read only, no other service mounting it, the journal on the private volume; the address rule lifted from install.sh and run on none, kept, given, `none`, a new peer over a kept address and ten refused addresses never echoed; the lines install.sh writes, the profile lists and the check; refuses OK on no carrier, no vouchryx, no function or no Docker; `scripts/agent-tokens-are-wired.sh` for the 3000; twelve teeth cases `peer-revocations: ...` in `scripts/gates-have-teeth.sh`; `features/the-peers-revocations-are-carried.feature`; `scripts/network-membership.sh` for the carrier's one network.)*

95. **The wardryx a run starts reads `policy.yaml` before any container is replaced, and a file it refuses stops the run with wardryx's own words.** `@claude 2026-12-22`. wardryx reads the file once, at start, and the doors fail closed without it, so a line it refuses was a box that refuses every agent call, found by one failed check after the old container was gone; wardryx 2.10.0 made that likelier by refusing a `deny_tool` of blanks it used to load. `policy_file_check` runs once, after the last managed block is written, before the first container starts and before a peer file, an identity map or a minted key is put in place: the image compose resolves for wardryx runs `check` on the box's file, read only, with no network, as the user and group compose gives wardryx. A refusal prints all of what wardryx said with the operator's own path, puts `policy.yaml` back, byte for byte, to what it was before this run's blocks (a block left changed reads as nothing to do on the next run, and wardryx is not restarted for it) and stops; the running wardryx keeps the policy it started with. The tool hold's own question asks again without the hold when it is refused, so an operator's line is not blamed on the hold, and a file that loads without this run's blocks is not blamed on the operator. Docker's own failure (exit 125 and up) is not an answer: the run says it does not know and goes on; only the hold's own question, asked when its block is about to be written, still stops on it. Not covered: `keyryx/policy.json` and the console's revoke key are written before the pull, so a run stopped here leaves them changed, and a stop anywhere later loses this run's restarts as it always did; both end with `docker compose restart` by hand. Not seen: a file edited after the install, which `docker compose restart wardryx` reads, a policy in the store, and any start-up fault `wardryx check` does not read (the database, a key). *(gate: `scripts/policy-is-read-before-the-swap.sh`: the order in install.sh, the answers on a stub docker, and the pinned image on the starter file and four files it refuses; refuses OK on no function, no pin, no starter or no Docker; sixteen teeth cases `policy-is-read-before-the-swap: ...`; `features/the-policy-file-is-read-before-the-swap.feature`; the default leg of the install workflow breaks the file under a live stack and reads that every container of the stack and the installed identity files are the same.)*

96. **Every function `status` calls is defined before `status` runs.** `@claude 2026-12-22`. install.sh is read from top to bottom, and `./install.sh status` runs and exits in the middle of it, so a function defined lower down does not exist for it, although the install finds it. `broker_callers_status` (invariant 75) called `identity_env_get` and `client_key_secret`, both defined far below: on a box running 1.19.1 and then 1.20.0 status printed `identity_env_get: command not found`, read the empty answer as "agent tokens are not required", skipped the check of the broker's keys and ended `every check passed`. The install's own run of the same check was sound. Both functions now sit in one `# env-read:` block above `stack_checks`; the gates that lift the identity or agent-tokens block and run what reads `.env` lift it with them. `agent-allow`, `agent-deny` and `agent-list` leave at the next line, so the same holds for them. `check` throws a check's stderr away, so the same fault inside one would show no message, which is why the gate does not read status's output for it. *(gate: `scripts/status-calls-only-what-is-defined.sh`: the real `install.sh status` runs over two scratch boxes with agent tokens required and stubs for docker and curl, and bash's exported `command_not_found_handle` records every name it could not find; a sound box must print the callers' `ok` line, a box with three wrong broker keys must name each id, no secret, and count three failed checks more than the sound one; then the functions bash holds where status starts (`declare -f`) are followed from `status_main` and `tool_hold_main`, and none may name a function defined later, however its definition is spelled, which covers the branches a stub box does not take. Thirteen teeth cases `status-calls-only-what-is-defined: ...`; `features/status-checks-the-installed-stack.feature`. Not covered: a variable set only later, a name built at run time, a run of the `agent-*` commands (their functions are read, not run), and a function nested in `stack_checks` and called above its own definition on a branch the stub box does not take.)*

97. **The teeth run is split into CI shards that together run every case exactly once, and the required check waits for all of them.** `@decided 2026-12-25`: split the longest check into parallel parts. One job took 65 minutes for 1420 cases (`@measured` the `gates` run on main of 2026-12-24); six jobs take about a sixth of that each. A case's position mod 6 picks its shard, so adding a case needs no bookkeeping. A case lost in the split changes no exit code, and a red shard the required check does not wait for stops no merge. *(gate: `scripts/teeth-shards-cover-every-case.sh`: it lists the whole run and each shard with `TEETH_LIST=1`, which runs no case and touches no file, compares them by name, reads the shard count from the workflow, and requires the job named `gates` to wait for the shards, run always, and need their success. Seven teeth cases `teeth-shards-cover-every-case: ...`; `features/the-teeth-run-is-sharded.feature`. Not covered: that GitHub's branch protection still requires the check named `gates`.)*

## Decisions that have no gate yet

This list is debt, and it is here to stay visible rather than to be tidy.

**Held by this file alone: invariants 2 and 3.** Invariant 4 is half held.

Invariant 2 is the one that matters and the one that has actually broken. It
needs a disposable VM and a two-run script, which costs money, so it stays a
discipline until someone funds the box.

**It was broken, and my first account of HOW was wrong. Both are worth keeping.**

`scripts/shell-lint.sh` was made able to fail, shellcheck raised SC2015 on

```sh
[ -d genaryx ] && mv genaryx genaryx-a360 2>/dev/null || true
```

and I reported that a re-run moves the fresh clone inside the old directory as
`genaryx-a360/genaryx` and builds the stale top level. **That does not happen.**
I proved the `mv` semantics in a scratch directory and never checked whether
`install.sh` reaches that state. It does not: the clone is guarded by
`[ -d "$SRC_DIR/genaryx-a360" ]`, so on a re-run nothing is cloned and `genaryx`
never exists. Proving a mechanism is not proving reachability.

**The real defect was next to it, and simulating the actual branches found it.**
That same guard could not tell "the operator dropped their own source here" from
"we put it here on the last run". After run one it always took the first
reading, so the console was never refreshed again while the other seven
repositories were pulled every time. `stack-single` updated everything except
its own console, silently. Three simulated runs built run one's source every
time.

Fixed by cloning straight into `genaryx-a360` and deciding on `.git`, exactly as
the loop above already does per repository. The `mv` is gone, so the nesting
hazard goes with it. Verified across three cases: repeated runs now refresh,
operator-supplied source that is not a checkout is left alone, and an upgrade
from the old layout is picked up as a checkout because the old flow left
`genaryx-a360/.git` in place.

Invariant 5's gate was written the day the thing it checks broke a live
install, so unlike the others it is a repair with a ratchet on top rather than
a ratchet alone. Its own first draft is the lesson worth keeping: checking
every `COPY` source reported eleven failures on a tree that builds perfectly,
because build ARGs, glob patterns and sibling repositories are not paths it can
resolve. It now judges `images/` only. A check that cries wolf is switched off,
and then the real thing it would have caught goes through.

Invariant 6's gate is a ratchet, not a repair. Both properties it checks were
already true when it was written.

## Standing rule

An approved architecture decision is **not finished** until it is two things: a
numbered invariant in this file, and a gate in a script if it can be checked
structurally. Until then it is a document, and documents do not stop code.

## Money

Anything that provisions a machine to test this installer spends real money.
Tell the user the expected cost before starting, and confirm the teardown
afterwards. Creating infrastructure is the user's decision every time.

## Conventions

- **No long dashes** anywhere: not in scripts, docs, commit messages, or PR
  bodies. Use a comma, a colon, parentheses, or a short hyphen.
- Do not delete or revoke keys, tokens, or certificates on your own initiative.
