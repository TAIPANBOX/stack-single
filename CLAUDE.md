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
./scripts/root-temp-files-are-private.sh
./scripts/delegation-key-reused-on-rerun.sh
./scripts/typed-data-mode.sh
./scripts/typed-risk-signal.sh
./scripts/tool-hold-is-seeded.sh
./scripts/a-held-call-passes-once.sh
./scripts/broker-fits-its-memory.sh
./scripts/risk-levels-are-written.sh
./scripts/policy-is-read-before-the-swap.sh
./scripts/finops-is-opt-in.sh
./scripts/closure-off-by-default.sh
./scripts/no-owner-quotes.sh
./scripts/firewall-is-enforce.sh
./scripts/pii-is-shadow.sh
./scripts/pii-config-reaches-every-door.sh
./scripts/dlp-unread-is-the-operators.sh
./scripts/env-has-one-reader.sh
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
./scripts/routines-run-by-default.sh
./scripts/every-service-has-a-memory-limit.sh
./scripts/piped-tree-is-verified.sh
./scripts/downloads-are-retried.sh # invariants 44 and 84
./scripts/keyryx-custody-announces-on-the-bus.sh
./scripts/console-reads-the-assure-tabs.sh
./scripts/vouchryx-issuer-is-the-doors.sh
./scripts/bedrock-door.sh
./scripts/a-key-speaks-for-one-agent.sh
./scripts/keys-and-units-are-bounded.sh
./scripts/peer-revocations-are-carried.sh
./scripts/keys-verb-is-safe.sh
./scripts/every-minted-secret-has-a-rotation-class.sh
./scripts/secrets-verb-is-safe.sh
./scripts/invariants-are-indexed.sh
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

## Invariants

**The text of invariant N is `docs/invariants/N.md`.** Below are only the titles. A title is not the rule: before changing
anything, open every invariant the change can touch. Find them by the file, setting or function you are about to change,
then by area below:

```sh
grep -lF 'compose.yaml' docs/invariants/*.md
```

A new rule gets its own file, a line below and a gate wherever it can be checked, in the same session (how:
`docs/invariants/README.md`). Long text does not come back into this file: `scripts/invariants-are-indexed.sh` holds its
size. Invariants 2 and 3 are held by no script; 4 is half held. The open list is `docs/invariants/without-a-gate.md`.

### Closed by default, networks and guests

- 1 The stack comes up closed.
- 11 The operator's bind is honoured end to end.
- 14 The typed plane's bus writer and its network door are each closed the same way an existing door already is, not by a second mechanism to keep in sync.
- 15 The delegation plane is off by default, and enabling it needs a real trusted issuer, never an invented one.
- 22 The typed risk signal is off unless asked, and the network holds its proxy.
- 26 Closing a retained reservation is off by default, and when it is on the gateway and the console hold the same secret.
- 38 An agent has no route out of the box except through the doors, and no plane is on an agent's network.
- 77 A container of another project shares a network with nothing of this stack but a proxy that holds no key: it reaches the doors through guest-door on an agent's routes, is called back through guest-callback from core alone, and status names it only where guests.txt, guest-callbacks.txt and those networks agree.

### The installer: re-runs, migrations and downloads

- 2 The second run is the real test: works twice, from empty, untouched.
- 4 Never assume GNU beyond what the preflight has already guaranteed.
- 5 Every file an image copies is a file this installer fetched.
- 6 Fail before doing half the job.
- 12 The package step never takes Docker away, and never asks apt for what the box already has.
- 17 The installer is run for real on every change, first install and re-run.
- 31 A secret is minted from a bounded read, so minting one ends on its own whatever SIGPIPE is set to.
- 45 The installer's own migrations are exact, and the mail TLS mode is refused before anything installs.
- 46 No credential reaches a process's argument list in what the installer runs.
- 49 Every read-write volume of a non-root service belongs to its uid, every file in it, after every up; root walks one only when something in it has another owner, and by folder, never by path.
- 50 Every compose profile is installer-managed or operator-started, and the installer treats each kind by its own rule.
- 104 The quality drift check runs on a box that names a baseline, and on no other.
- 68 A tree below the box's rollback index is refused before anything changes, the floor moves only after a run with no failed check, and this is a guard against mistakes.
- 76 The installer downloads the stack-k8s tree only when it builds from source, and outside that branch it unpacks and runs nothing it fetched without a check of a hash or a signature.
- 109 `install.sh` has one reader and one writer of `.env` by a setting's name, and the reader gives the value compose gives.
- 81 A run that finds no `.env` never writes a fresh one over a stack whose volumes are already on the box, unless the operator says so.
- 84 A piped install runs the latest release's tree, and only once that tree's cosign bundle checks against this repository's release workflow on that tag; `main` only by name.
- 101 What reaches the installer from outside is read as text and root never runs it, and root writes to no temporary name another user could have made first.

### `status`, health and the baseline

- 33 `status` reads the installed stack and changes nothing.
- 34 Docker watches every service that exposes a health path, and no distroless one.
- 67 `status` says what Docker runs against the pins, one line per container, and it is a drift check: every run says what it cannot tell.
- 69 Every container carries the baseline, or a named line says why not, and the three a certified key hangs on stay as they were until G3.11 closes.
- 71 The browser keeps both sandboxes, on either supported host, with nothing for the owner to do.
- 72 The three a certified key hangs on carry the baseline, under a custody that retires the owner's oldest key at the bound.
- 73 The browser runs under an AppArmor profile of our own, and the installer no longer chooses `unconfined` where it can load it.
- 85 Every service carries a memory limit of its own.
- 96 Every function `status` calls is defined before `status` runs.

### Gateway: budget, cache, firewall, PII and spend

- 13 The gateway's semantic cache is off, explicitly.
- 16 Felyx, the console's copilot, reaches its model through this box's own gateway, by default.
- 20 A run's budget has an operator's ceiling, on every gateway.
- 27 The gateway's agent firewall runs in enforce on every box, and one installer variable is the only way back.
- 28 Personal data in prompts and tool arguments is recorded in shadow by default, on every box, and one installer variable is the only way to move it.
- 108 A file no scanner reads is refused by tokenfuse's default, one installer variable changes that on every gateway, and the operator's word outlives an upgrade.
- 32 The OpenAI door is opt-in, a gateway like the first in every hardened setting, on keys and a map of its own, on the operator's bind, and never on a box that did not ask for it.
- 39 The provider key is held by the gateway, read from a file, and no agent-facing service carries it.
- 60 CostCrew's runner is the only part of the add-on that spends, and it spends only through this box's gateway, with the crew's own client key, under a ceiling an operator chose.
- 80 The gateway's spend reaches the FinOps console: focus-export runs on every box over both doors, one folder per door, and the console reads both, read only.
- 90 The OpenAI door forwards to Amazon Bedrock only when asked, holding a Bedrock key of its own and writing a trace of its own.
- 93 Every key the gateways admit is rated, every unit the installer mints carries a monthly budget, and the run id stays the caller's.

### Keys, identity map and agent tokens

- 19 The gateway's declassify key is minted per install, and only the operator holds it.
- 29 Client keys and the identity map come in as files, the gateway image reads them before anything restarts, and a re-run keeps them.
- 35 The gateway never answers an unnamed caller: it requires client keys on every box, its identity map is strict, and a box given no keys file gets keys the installer mints, each bound to its own agent ids.
- 37 The gateway's policy-plane key is a `pep`, on a new box and on a box re-run.
- 40 An agent can present its own short-lived token, and the doors that accept it verify it where it is judged, for their own audience, against a revocation list that fails closed. Required by default since invariant 47; off only with WITH_AGENT_TOKENS=0.
- 47 Agent tokens are the default credential: the doors require them, a static key is admitted only by a named list, and wardryx verifies the token itself.
- 48 A box given its own client keys file carries the MCP broker's key in that file, as a `<secret>:broker` line.
- 53 A re-run keeps exactly the static allow-list the last run wrote, and never adds a key the installer minted for the agents or the fire drills.
- 64 Each tokenfuse door accepts a proof for its own addresses and no other door's, and wardryx, which checks either door's proof, takes the union.
- 74 The fire drills reach this box's MCP broker with a key of the broker's own, and a person runs them.
- 75 The MCP broker's tool-call check fails closed, and every static key the broker admits is also a gateway key of the same id and secret.
- 88 This site's vouchryx issuer is its own, and it is the issuer every door trusts.
- 91 A peer site's agents come in only bound to that peer: its vouchryx is a `|peer` workload issuer for this site's issuer, its agents are enrolled from a file beside this site's own agent, in a unit of their own with a budget, vouchryx's own image reads every file before it is put in place, and the image the running vouchryx runs is asked whether it takes the live files.
- 92 A gateway key the installer mints speaks for one agent: the agents' key is the operator agent's own, each other agent named in `AGENT_NAMES` gets a key of its own, `"shared": true` is said only by the processes that speak for many and each names its agents, the MCP broker holds static keys to the gateway's map, and an installed box moves over on its next run.
- 94 A peer site's signed revocation list reaches vouchryx through a keyless carrier, vouchryx 1.0's operator journal sits on its private volume, and the doors read the list every 3 seconds.

### MCP broker, holds and approvals

- 36 The MCP broker blocks raw secrets and flagged tool listings, and asks the policy plane about every tool call, failing closed.
- 55 A read of the web by an agent passes the MCP broker in front of scopyx, which labels the run from the act, and no agent holds the key that opens scopyx.
- 57 With the typed risk signal on, a tool call that arrives with no signal is held for a person, and so is one the classifier marks high-risk.
- 61 The console signs each approval's statement with a key only it holds, and wardryx checks it: the approver key is minted once as PKCS#8 P-256 and never printed, and a bare key cannot approve once statements are on.
- 66 An agent whose error budget is spent is held for a person, on a box where nobody chose anything, and a hold does not keep itself alive.
- 70 A tool call of an agent nothing grants waits for a person on a box where nobody chose anything, model calls pass, only an explicit grant lifts the hold, and a box with a history stops the upgrade with the list and changes nothing.
- 78 A person deciding a held tool call sees its arguments, sealed by wardryx to a key only the console holds: the preview key is made once by the pinned console, mode 0400 for the console's uid, never printed, and wardryx holds only its public half.
- 79 The installer's ask through the MCP broker reads a call held for a person as held: it asks the same call again, at most four times in all, five seconds apart, and reads every other answer on the first try.
- 89 Typed answers from Jev come with the hold: a tool call Jev did not answer waits for a person.
- 102 On a new box the tool hold's floor asks for the argument preview, so a held call with arguments is granted only by a person who opened them; a policy file that is already there is never changed for it, and is told what to add.
- 105 A held tool call is approved by a person who saw its arguments and then passes once, and CI walks that path on the box it installs.
- 106 The MCP broker's calls at once, times the most one of them can hold, fit its memory limit.
- 95 The wardryx a run starts reads `policy.yaml` before any container is replaced, and a file it refuses stops the run with wardryx's own words.

### Keyryx, the record and the seal

- 42 Keyryx signs for a consumer only over that consumer's own socket, and a socket directory is entered only by that consumer's group.
- 43 The Keyryx root keys are files, never environment values or `.env` lines, and the witness is a process apart from custody.
- 51 The record plane is a core control: on by default, from the pinned trailryx-node image, and `WITH_RECORD=0` is the explicit way off.
- 54 The Keyryx witness's findings reach the console and the notifier, which read them read only, and the witness never writes the bus it witnesses.
- 58 vouchryx signs with a key keyryx certifies, against a delegation root this box pins, and the file key is an operator's explicit choice.
- 62 The record seal signs its sealed roots through this box's keyryx, with a credential the custody holds only as a digest, and the keyryx witness attests to the records the seal reads.
- 63 The record seal pins the one ES384 kid of custody's trailryx-root key set, taken once at install, and refuses to pin a set that does not hold exactly one.
- 86 Keyryx custody announces every key change on a stream of its own on the bus, and nothing in this launcher hands it a network admin key.
- 99 A key custody holds is changed with one command, which moves this box's pins, asks every verifier and ends only under the witness's signed head; stopped anywhere, it is finished by `keys resume`.
- 100 Every secret the installer makes has a rotation class; a rotation changes both ends at once and ends only when each plane refuses the old value; custody can start again from new roots with the old ones moved aside.

### The events bus and its writers

- 9 The record reads the bus and writes somewhere else.
- 10 The bus has a writer, and every volume a non-root service writes has an owner.
- 21 The on-box chain verifier reads every stream and writes exactly one file.
- 23 Every stream file on the bus is one heraldyx and idryx accept for its writer's source.
- 41 No plane can write another plane's stream, and nobody but the setup script can create a file on the bus.
- 103 The identity sweep runs once a day on every box, and its findings go to a stream of its own on the bus.
- 107 `idryx serve` gives every agent one risk level from the evidence this box feeds it and alone writes it to the bus, and a held call's address is the console's own.
- 52 The bus directory is traversable by others and writable by nobody but the setup script, so the FinOps console reaches its own stream.
- 83 Every install asks the running box, producer by producer, that it can write its own stream and nothing else on the bus.

### Console, copilot, typed answers and FinOps

- 18 Typed answers come from the place the operator chose, and nothing is chosen for them.
- 24 The FinOps console is an optional add-on: the core stays the core, as shipped it cannot spend, and it can write exactly one file on the bus.
- 56 The console reaches what its policy and budget proofs run on, and can only read it.
- 59 The console's first sign-in password is never printed, logged or put on an argument list.
- 82 The console's revoke button is wired, with a key of its own that only the console holds.
- 87 The console runs genaryx's own release image, and its three read-only Assure tabs read what heraldyx, Keyryx custody and the record seal keep on this box, at the paths those planes use, and can change none of it.

### Images, claims, checks and CI

- 3 A verification check must be able to fail.
- 8 A check must be able to tell "did not fail" from "did not run", and every gate here has been made to fail on purpose to prove it can.
- 25 A public repository carries no quote of the owner.
- 30 A check reports the box, not which of two processes finished first.
- 44 Every image the launcher runs is pinned by digest, and every image this project publishes is signature-checked before it is pulled.
- 65 A check says what the text holds, not which of a writer and its reader finished first.
- 97 The teeth run is split into CI shards that together run every case exactly once, and the required check waits for all of them.
- 98 `CLAUDE.md` carries every invariant by number and title, and the text lives in one file per invariant.


## Standing rule

An approved architecture decision is **not finished** until it is two things: a
numbered invariant in `docs/invariants/`, listed above, and a gate in a script if it can be checked
structurally. Until then it is a document, and documents do not stop code.

## Money

Anything that provisions a machine to test this installer spends real money.
Tell the user the expected cost before starting, and confirm the teardown
afterwards. Creating infrastructure is the user's decision every time.

## Conventions

- **No long dashes** anywhere: not in scripts, docs, commit messages, or PR
  bodies. Use a comma, a colon, parentheses, or a short hyphen.
- Do not delete or revoke keys, tokens, or certificates on your own initiative.
