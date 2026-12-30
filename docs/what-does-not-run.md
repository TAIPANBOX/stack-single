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
as a sidecar of its gateway. Every install here starts five of them as looping
services: the FinOps export (`focus-export`, over both gateway doors, every 15
minutes, [read by the FinOps console](costcrew.md#the-finops-console-costcrew-optional)),
the identity sweep (`idryx-detect`, once a day, below), the chain verifier, the
record seal and the error budget
([below](holds-and-record.md#an-agent-whose-error-budget-is-spent-waits-for-a-person)).
The crypto-inventory trend runs on no schedule here: it scans a source tree, and
there is none in these containers. Run it by hand inside the console container:

```bash
docker compose exec console qryx --help
```

### The identity sweep, once a day

`idryx-detect` reads both gateway doors' streams, judges every agent in them (who it
reaches through the identities it acts for, whether anybody owns it, whether it was
ever attested), and does that again every 24 hours. The first pass is made as the
container starts. Read it with:

```bash
docker compose logs idryx-detect
```

Each finding also goes to `idryx.ndjson` on the bus, under your box's own trust domain
(`RECORD_TRUST_DOMAIN`), and heraldyx takes it from there: a severe one to your mail,
the rest into the digest. A finding is written once and again when it changes. The
sweep remembers what it wrote while its container lives, so an upgrade or a reboot
says each standing finding once more, and the first pass on a box with a long history
may bring many together. idryx takes no capital letter in a trust domain, so for
`Acme.Example` the installer hands it `acme.example`.

`idryx.ndjson` carries no hash chain, so the chain verifier says so once, as
`chain_unchained` (low).

### The risk level of an agent

`idryx serve` gives every agent one level, `critical`, `high`, `elevated`, `unknown` or
`baseline`, with the findings it stands on. The console draws it under Identity. When a
level or its reasons change, `idryx serve` also writes `agent_risk` to
`idryx-risk.ndjson` on the bus: heraldyx mails a rise to `high` or `critical`, and
counts the rest in the daily summary. Each level is written once more a day.

A level can only stand on what idryx reads. It has six planes of evidence, and this box
feeds one of them:

| Plane | Fed here | What it takes |
|---|---|---|
| `spend_firewall` | yes, by the journals of both gateway doors | nothing |
| `registry` | no | `--load agents:<file>` or `--load passport:<file>` |
| `permissions` | no | an export of cloud roles, such as `--load aws_iam:<file>` |
| `egress` | no | flow records, `--load egress:<file>` |
| `mcp` | no | an inventory of MCP servers, `--load mcp:<file>` |
| `skills` | no | the reports of `tokenfuse skill-scan`, `--load skills:<file>` |

The five are declared out of the count (`IDRYX_RISK_PLANES`), or every agent here would
be `unknown`. So **`baseline` on this box means that the gateways' records hold nothing
against the agent**. It says nothing of its cloud roles or its skills, and the console
and each record on the bus list the planes declared out beside the level.

To feed a plane, mount its file, add its `--load` to the ones in compose.yaml and its
name to the planes, in `compose.override.yaml`. A list there replaces the whole command,
so repeat every line of it:

```yaml
services:
  idryx:
    environment:
      IDRYX_RISK_PLANES: spend_firewall,skills
    volumes:
      - ./skills:/skills:ro
    command:
      - serve
      - --addr
      - 0.0.0.0:8081
      - --load
      - tokenfuse:/var/lib/stack/events/tokenfuse.ndjson
      - --load
      - tokenfuse:/var/lib/stack/events/tokenfuse-openai.ndjson
      - --load
      - skills:/skills
```

An agent no skills report names is then `unknown` until one does. `tokenfuse-openai.ndjson`
is declared quiet (`IDRYX_RISK_QUIET`), because it is empty on a box without the OpenAI
door. If neither door had a record for 48 hours, an agent with nothing against it turns
`unknown` until one comes. Leave `--db` and `--refresh 0` out: idryx does not start with either beside the
risk journal.

### The quality drift check, once you name a baseline

`verdryx-drift` compares the quality of your agents' answers with a verdryx baseline
every hour (`ROUTINE_INTERVAL` in `.env`, seconds). Which baseline is a decision of yours, so it
starts when you name one and the name stays in `.env`:

```bash
ROUTINE_VERDRYX_BASELINE=<id> ./install.sh   # start it, or move it to another baseline
ROUTINE_VERDRYX_BASELINE= ./install.sh       # stop it and remove its container
```

For one look and no routine, `docker compose exec console verdryx drift --baseline <id>`.

### The fire drills, by hand

mockryx's broker drills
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
