# Holds and the record

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## An agent whose error budget is spent waits for a person

On by default. Every six hours a routine (`verdryx-slo`) measures each agent's error budget over the last 28 days of traffic on both doors. When a budget is spent, wardryx puts that agent's calls to a person, and the console shows them like any other hold. A granted approval lets that one call through.

| Variable | Default | What it does |
| --- | --- | --- |
| `SLO_SIGNAL` | `1` | `0` removes the routine, wardryx's reading of the file and the rule, together |
| `SLO_HOLD_TARGET` | `agent://*` | The agents the rule holds. The default is every agent id, one with no `agent://` included, and the rule's target is then `*`. Or one glob, or a comma-separated list of up to 16 (`agent://acme.example/slo/*,agent://acme.example/lab/hermes-*`), one rule each. `none` measures and records the budget on every decision and holds nobody |
| `ROUTINE_SLO_INTERVAL` | `21600` | Seconds between two measurements |
| `ROUTINE_SLO_WINDOW` | `28d` | The window a budget is measured over: hours, days or weeks |
| `WARDRYX_SIGNAL_EVENTS_MAX_AGE` | `48h` | How long an event keeps holding after its time. Keep it at least twice the interval |

`SLO_SIGNAL` and `SLO_HOLD_TARGET` are saved in `.env` and survive a re-run. The rule is one block in `policy.yaml` between two marker lines that the installer alone writes, and every other line stays yours. Any hold of your own on the `slo_burn` signal goes outside the markers.

A list writes one rule per glob, `slo-burn-hold`, `slo-burn-hold-2` and so on, each with the same signal and the same values, because a wardryx rule takes one target. An entry follows the single-glob rule (`agent://` and letters, digits and `. _ ~ : / * -`), and the run is refused before anything is installed, with `policy.yaml` and `.env` unchanged, for an empty entry, a space, a repeated glob, `none` beside a glob, `agent://*` beside another glob (it already covers every agent), or more than 16 entries. A single glob, `none` and an existing `.env` behave as before, and a re-run with the same list changes nothing. A list in another order is another policy: it is rewritten once and wardryx restarts. The names `slo-burn-hold`, `slo-burn-hold-2`, ... belong to the installer, so give a rule of your own outside the markers another name. A shorter list takes the extra rules away on the next run.

**What spends a budget.** A run that something had to stop, and a run that cost more than three times the fleet's median. So an agent you attack on purpose spends its budget, and so does one that does far heavier work than the rest of the fleet. A rehearsal identity is an agent too. Narrow the rule with `SLO_HOLD_TARGET`, or use `none` while you learn what your fleet looks like. A hold itself spends nothing: an agent on hold can earn its budget back while it keeps working.

**How it ends.** The routine writes a line while a budget is spent. wardryx lets the agent go once the newest line is older than `WARDRYX_SIGNAL_EVENTS_MAX_AGE`, so a recovered agent stays on hold for up to that long. A bad spell stops counting once the window has passed it.

**What you can see.** `curl` wardryx's `/readyz` for `"signal_events": "ok"`, `"unreadable"` or `"broken"`. Every decision records the signal, whether or not it held anything, and heraldyx alerts on each `slo_burn` line. The routine shows as restarting in `docker compose ps` when it cannot measure, because a routine that cannot measure must not look like a fleet with nothing to report.

**What guards the file.** It is `verdryx.ndjson` on the bus, owned by a uid nothing else runs as, in a directory no plane can write. Its hash chain says a line was not edited, and does not say who wrote it, so that ownership is the guard. A file that cannot be believed holds nobody, on purpose: this signal can only add a hold, and every other control stands without it. The file grows by a line per spent indicator per run, and wardryx stops believing it at 32 MiB; move it aside before then, and the next run starts a new chain.

## An agent's tool call waits for a person until something grants the tool

On by default on a new box. When an agent calls a tool through the MCP broker and nothing grants it that tool, wardryx holds the call for a person: the agent gets a refusal (`-32004`, `requires approval`, with the policy's reason) and the console shows the hold. Model calls pass as they did, and so do scopyx's questions about where a fetch may go. A rule that only restricts an agent, a `deny_tool` or a `max_steps`, does not end the hold: a restriction is not a permission.

**Give an agent a tool, in one command, on the box:**

```bash
./install.sh agent-allow agent://acme.example/agents/billing lookup_invoice,send_reminder --why 'the monthly reminders'
./install.sh agent-allow agent://acme.example/agents/billing all --why 'a rehearsal'     # every tool, with a warning
./install.sh agent-deny  agent://acme.example/agents/billing send_reminder --why 'reminders stopped'
./install.sh agent-list
```

Run it as root, like `status`: it reads the admin key from `.env` and sends it on standard input, never on a command line. `agent-allow` writes through `PUT /v1/policies`, so it is in force at once with no restart, it is on the record as `policy_updated`, and it survives a restart. The agent must name a trust domain, `agent://<domain>/...`, and a `*` may follow the domain. `--why` is required and goes in the policy's name beside the date. `agent-deny` takes the tool back, and the next call waits for a person again. `agent-list` shows whether the hold is on, every grant and where it lives, and, with the hold off, what the hold would stop.

A grant asks for an agent token, so a holder of a static key cannot borrow a granted name: the broker reports the static key, and the call is refused. An agent that really calls with a static key takes `--static-key`, and then its id is the caller's word. On a box with `WITH_AGENT_TOKENS=0` a grant asks for nothing, and the command says so. A grant also lists `none`, the source scopyx sends when it asks about the same agent's fetch.

**On a new box a held call is granted only by a person who opened its arguments.** The rule that holds carries `require_preview: true`: the console shows the arguments, and wardryx refuses a grant from anybody who did not open them (`403 preview_required`). It covers every held tool call of the box. A call with no arguments is granted as before. One whose arguments cannot be shown, over 12 KiB for one, can be refused, or its tool given with `agent-allow`. On a box with a console that cannot show arguments the line is left out, and the run says so. A `policy.yaml` that was there before is not changed for it: the run prints what to add, under `- name: tool-hold`:

```yaml
  target: "*"
  require_preview: true
```

then `docker compose restart wardryx`. To go without it, leave the line out. A `require_preview: false` in the managed block is the same thing: the next run takes the line out, says so once, and does not ask again. In the managed block the installer keeps the demand in whatever form it was written and says so when it had to guess (CLAUDE.md invariant 102). An installer before 1.25.0 writes the block without the line: after a rollback the next run of 1.25.0 or later says once that the demand is gone and what to add. A `CONSOLE_IMAGE` that cannot show arguments stops the run while the block asks for them, because nobody could grant such a call.

**What a new box comes with.** One block in `policy.yaml` between two marker lines the installer alone writes. Every other line of the file stays yours.

| Rule | What it is for |
| --- | --- |
| `tool-hold` | The floor: `target: "*"`, `when_no_grant: hold`. It lives in the file, and `PUT` refuses it, so a key cannot take it away |
| `grant-drills` | Every tool for `agent://mockryx.local/*`, the fire drills, under a static key: that name in an agent token, or with no identity behind it, is denied. Their own deny rules still apply |
| `grant-install-check` | `ask` for `agent://local.invalid/install-check`, the installer's own check, under the broker's static key |
| `grant-operator-web` | `fetch_url` and `browse` for `agent://<trust domain>/agents/operator`. Written when the run names `WITH_EGRESS` or `WITH_BROWSER`, or a scopyx of this box runs; a box that starts egress by hand after the install gets it on its next run, or with `agent-allow` |

Felyx and CostCrew get nothing: both make model calls only.

**An existing box stops the upgrade and changes nothing.** Before anything on the box changes, the installer asks `wardryx replay -policy <what this run would write> -format json` about the box's own recorded decisions, grants written through `agent-allow` included. If a call of an agent outside the seeds would be held, the run stops: it prints the agent, the tool, how many calls and when last, and the commands to run. No file changes, the journal gets no line, so the rollback floor cannot move, and the image it pulled to ask is removed again. The same goes for a history that could not be asked. A box that already carries the block is not asked again.

A wardryx older than 2.6.0 cannot store a grant, so the box moves first, with the hold off:

```bash
TOOL_HOLD=0 ./install.sh                # this release, no hold
./install.sh agent-allow <agent> <tools> --why 'what it is for'
./install.sh agent-list                 # asks again: what would still wait
TOOL_HOLD=1 ./install.sh                # turns it on, and shows anything still on the list
```

| Variable | Default | What it does |
| --- | --- | --- |
| `TOOL_HOLD` | `1` | `0` removes the block and its grants, and is kept in `.env`. `1` in the environment turns the hold on over whatever the question found: a line in `.env` never does that |
| `TOOL_HOLD_PREVIEW` | not set | Written by the installer, not by you: `1`, the block asks for the argument preview; `0`, it was taken out, and no run asks for it again. The block in `policy.yaml` is what decides |

**Going back.** `TOOL_HOLD=0 ./install.sh` first, and only then an older tree or image. A wardryx older than 2.6.0 refuses `when_no_grant` and `grant_tool` at load, and with the doors failing closed that refuses every call. The block goes with `TOOL_HOLD=0`; a `grant_tool` you wrote yourself outside the markers has to go by hand. Grants written through `agent-allow` can stay in the store: 2.5.1 reads past the key. The rollback index does not move for this: the wrong order stops loudly and refuses, and an older tree is safe once the block is out.

### One held call, from the hold to its answer

1. **The call is held.** The agent gets an error (`-32004`) that names the approval and says what to do: once a person
   approves, send the same call, with the same arguments, again. A client that reads the error's `data` finds
   `kind: approval_required`, the `approval_id`, `retry: same_call` and how many seconds to wait. An MCP client of
   revision 2026-07-28 that can show its user an address gets one in place of the error:
   `https://<CONSOLE_DOMAIN>/approvals/<id>`, which opens the hold in the console after sign-in and decides nothing by
   itself. It opens where the console does, so on a device that has a tunnel to this box.
2. **A person decides in the console.** Each hold is listed with its tool and target. The person opens the arguments,
   which only the console can read, and approves or denies with a passkey. On a box installed at 1.25.0 or later a call
   with arguments can be approved only after they were opened, and one whose arguments are over 12 KiB cannot be shown
   and so cannot be approved: deny it, or give the agent the tool. An admin key alone approves nothing.
3. **The repeat passes once.** Nothing has to be copied to the agent. The approval lives 10 minutes at most.
4. **Anything else is held again.** A second repeat, other arguments, or a call worse than the one the person saw
   (another rule, a new signal, a higher cost, a weaker identity) is a hold of its own.

For a call that will come again, give the agent the tool with `agent-allow` instead.

While nobody has answered, a repeat of the same held call returns the approval already waiting, at most 8 approvals wait
for one call, and at most 20 per agent (`WARDRYX_PENDING_PER_AGENT`), so an agent repeating a call does not flood the
queue. The grant also has an `approval_token`, which still works when sent as `x-fuse-approval-token`; an agent that
repeats its call does not need it.

To make a grant pass only when its token is presented, give wardryx `WARDRYX_GRANT_DELIVERY: token` in the `environment` of its service in a `compose.override.yaml`; `.env` does not pass it.

**What it does not see.** A tool an agent reaches around the broker. On a box with no typed plane and no egress there is no broker, so no tool call reaches wardryx at all. An id with no `agent://` scheme is held and cannot be granted, so a person answers its calls one at a time.

## The record: what this box did, sealed

On by default, from the pinned trailryx-node image, with no build (CLAUDE.md invariant 51). The
installer starts it with the rest of the stack. `WITH_RECORD=0` turns it off, and an install that
had it running stops and removes it.
**Signed through keyryx (CLAUDE.md invariants 62 and 63).** The seal signs each sealed root
through this box's keyryx. Its credential, `keyryx/record-seal.key`, is minted once, read
only by the seal, and kept across re-runs; keyryx holds only its digest. The keyryx
witness reads the records and attests to each root, on a volume of their own,
`keyryxattest`. The seal mounts that volume read only and nothing else of the witness's, so
the witness's data and its key stay out of its reach. At install the seal pins the kid of keyryx's
`trailryx-root` key set, which must hold exactly one ES384 key, and keeps the pin on every
later run.

**Rotating the record root.** `./install.sh keys rotate trailryx-root --why '...'` changes the key,
moves the pin and recreates the seal ([docs/keyryx.md](keyryx.md), "Rotating and revoking a Keyryx
key"). A re-run does not refresh the pin. A box with no pin whose set holds two ES384 keys stops the
install with its reason, on purpose: `keys rotate` writes the pin of the one that signs.

```bash
./install.sh                    # the record plane is on
WITH_RECORD=0 ./install.sh      # off: record-seal is stopped and removed
```

It reads every `*.ndjson` on the shared event bus, appends what is new to a
hash-chained store of sealed segments, packs the whole ledger and verifies the
pack before it sleeps. Daily by default, `RECORD_SEAL_INTERVAL` in seconds to
change that.

**One value you have to set, and nothing here can guess it.** Unlike the local
sandbox, this deployment governs whatever fleet you point at it, so it does not
know the domain your agents mint their ids under:

```bash
RECORD_TRUST_DOMAIN=your-domain.example    # in .env
```

Leave it and the seal refuses rather than pretending. `--trust-domain` takes
one value and every id outside it is refused, so a wrong domain would seal
nothing and report a clean run. It tells you instead, naming how many ids it
saw and which prefix it was looking for. A partial match is fine and does not
refuse: a box governing more than one domain is a normal thing to be.

The store lives on its own volume, not on the bus. That is deliberate and it is
gated: a record kept where its own inputs live is evidence you can delete while
clearing space on the thing it is evidence about.
