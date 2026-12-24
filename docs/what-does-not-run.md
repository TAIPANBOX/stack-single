# What this box does not run

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## What this box does not run

Two things a look at `compose.yaml` alone will not tell you, both about
absence rather than presence. An operator choosing between the three
deployment shapes (`stack-up`, this one, `stack-k8s`) should be able to see
both before installing, not after.

**Some governance routines run on a schedule, and some do not.** `stack-up`'s
`routines.sh` installs six OS-native timers for the stack's own recurring
governance work by default: a FinOps export, a crypto-inventory trend, a
quality-drift check, an identity-anomaly sweep, an on-box chain verification and
the record seal. It also has an opt-in fire drill. `stack-k8s` runs the crypto
trend, the quality drift and the identity sweep as CronJobs and the FinOps export
as a sidecar of its gateway. Every install here starts four of them as looping
services: the FinOps export (`focus-export`, over both gateway doors, every 15
minutes, [read by the FinOps console](costcrew.md#the-finops-console-costcrew-optional)),
the chain verifier, the record seal and the error budget
([below](holds-and-record.md#an-agent-whose-error-budget-is-spent-waits-for-a-person)). The
quality-drift check is defined as a looping service too (`verdryx-drift`), behind
a `routines` profile that no install enables: it needs a baseline you choose
(`ROUTINE_VERDRYX_BASELINE` in `.env`), and with none it only says it skipped. Start
it with `docker compose --profile routines up -d verdryx-drift`, or run one by hand
inside the console container when you want it:

```bash
docker compose exec console verdryx drift --baseline <id>   # or qryx, ...
```

The identity sweep is defined here as a service you START rather than one that
loops, because a loop is impossible for it and not merely unwanted. It runs on the
idryx image, which is distroless: there is no shell for a
`sleep` loop, the binary is `/usr/local/bin/service` rather than `idryx`, and
`detect` has no `--interval`. So it takes the shape stack-k8s already uses for
the one job that must never start because a manifest was applied, and a person
runs it:

```bash
docker compose run --rm idryx-detect
```

It sits behind a `manual` profile that no install enables, which
`scripts/manifest-is-true.sh` checks in both halves: the profile has to be there,
and `install.sh` must never pass it. Put that line in your own cron if you want
it hourly, or add your own cron entry on the host calling `docker compose exec`. This
was not a documented choice before now; it is simply what the installer and
the compose file do, and it is worth knowing before you pick this shape over
the other two.

**The fire drills for the MCP broker** take the same shape. mockryx's broker drills
send this box's own broker three hostile tool calls: a raw secret in the arguments,
personal data in the arguments, and a call to a tool nothing grants, which the
tool hold must keep for a person. A person runs them:

```bash
docker compose run --rm mockryx-drill
```

The drill presents a key of the broker's own, never the gateway's: `drills-broker`
in the broker's key list and on its static list, the same secret in
`drills/broker.key` (uid 65532, mode 0400). `install.sh` mints it on every box,
keeps it on a re-run and never prints it, and checks the drill's image signature
before it pulls it. The broker runs only with `WITH_TYPED`, `WITH_EGRESS` or
`WITH_BROWSER`, so on a box without it the drill stops with exit 2. Read the result
by its table: `passed` means the guardrail held, `skipped_not_configured` means it
is off on this box (personal data is recorded in shadow by default), and a
Finding names what got through. mockryx's own tool-hold drill asks its second call
for an answer from an MCP server, and this box has none that answers it, so the box
runs its own copy, `drill-scenarios/mcp-ungranted-tool-held.yaml`, mounted over the
image's: its second call, from a drill identity, gets past the hold and is refused
by the broker's vault (-32008), because the secret handle it carries is scoped to
other tools, so nothing reaches a server and a held drill identity still shows as a
Finding. CI runs both, the box's copy as shipped and mockryx's original with a
stand-in server, and requires every drill to hold. The first call leaves one pending
approval on wardryx, for an agent id under `ungranted.invalid` that no grant can
name; nobody needs to answer it, and later runs reuse it.

**The memory plane, `engram`, is not a separate service here**, the same way
`verdryx` and `qryx` are not, and `mockryx` is not for the console: `compose.yaml`
names no `engram`, `verdryx` or `qryx` container, and the console runs its own
copy of `mockryx`, because none of them is meant to be a service the console
calls (the `mockryx-drill` above is a separate job a person runs). `stack-k8s`'s own README explains why (its "Fact 2"): the console
reaches each of them by EXECUTING it, or, for `engram-mcp` specifically, by
speaking MCP over stdio to a child process, and "a sidecar container cannot
be another container's stdin." So all four have to live inside the console's
own image or not run at all.

They do live there. `install.sh` clones `verdryx` and `engram` as sources
(the same `for r in ... verdryx engram` loop that clones every other plane,
above) and builds the console from the identical
`stack-k8s/images/console.Dockerfile` that bakes both into `stack-k8s`'s
console image, the same `pip install` step and all. Based on reading that
build, not on having run it: the underlying binaries appear to be present
here exactly the way they are in `stack-k8s`'s console, which is a different
claim from "the memory plane works here", and both stacks share the same
further gate regardless of deployment shape: `genaryx`'s own discovery code
(`memory/env.rs`) refuses to show a Memory panel until its store already has
a file with real data in it, so a console that has never actually run an
Engram session reports "no memory plane" on `stack-up`, here, and on
`stack-k8s` alike, until an operator does something once. If there is a
concrete reason this box's memory plane cannot work that a closer look would
find, it is not in `install.sh`, `compose.yaml`, or the Dockerfile it builds
from.
