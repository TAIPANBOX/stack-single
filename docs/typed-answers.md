# Typed answers

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## Typed answers: was the task actually met

Off unless you ask for it, like the egress plane above.

```bash
WITH_TYPED=1 ./install.sh
```

pulls the typed-answer plane and tokenfuse's MCP broker in front of it, and
brings both up: this is the one opt-in profile this launcher starts on its
own rather than leaving for a second manual command. Without the flag, bring
either or both up by hand:

```bash
docker compose --profile typed up -d typryx
docker compose --profile typed up -d typryx tokenfuse-mcp-broker
```

`typryx` answers a typed question (a choice, a score, a yes or no) from one
of three templates baked into its image, with a probability for every
option, and scores those probabilities against truths recorded later. `install.sh` has already put a credential in `.env`, so turning it
on is the flag above and nothing else; without the credential it refuses to
start, the same stance scopyx takes.

**`WITH_TYPED=1` on its own gives the `stub` backend**: free, deterministic,
no outbound call, exactly as before `TYPED_MODE` existed. The image also
carries `openai-logprobs`, which asks any OpenAI-compatible model server for
its token probabilities, and `jev`, a hosted service. Choosing one of those is
a decision about where your data goes, so it has its own section below:
[Typed answers: choose where your data goes](#typed-answers-choose-where-your-data-goes).

`@decided 2026-09-26`: the journal joins the shared `events` volume now that
typryx's four event types (`typed_answer`, `typed_unanswered`,
`typed_refused`, `calibration_drift`) are registered in agent-passport's
SPEC 6.2. heraldyx reads the whole event directory, so it can alert on them;
Under trailryx 1.0 `record-seal` refused these four as `unknown_schema`. Since
trailryx 1.4.0 reads the agent-event v1.0 schema, whether the record plane
(`WITH_RECORD=1`) seals them is not measured for this release. The ledger
(typryx's own answer/outcome store, not an agent-event stream) stays on its own
volume.

### Reaching it through tokenfuse's MCP broker

`tokenfuse-mcp-broker` runs the same pinned tokenfuse image as the gateway,
one subcommand, `mcp-broker`, unchanged: typryx joins it entirely by
configuration, never by a code change in either repository. It publishes on
`${GATEWAY_BIND:-127.0.0.1}:4200`, the identical expression the gateway's own
port uses, so it is closed by default the same way and widens with the same
one variable.

An agent reaches typryx at `http://<this box>:4200/mcp`, with the header
`X-Fuse-Mcp-Upstream: typryx` naming which plane the broker forwards to, its
own client key (`TOKENFUSE_MCP_KEYS` in `.env`) as `x-fuse-key`, and its agent id
as `x-fuse-agent-id`. A `tools/call` carries the typed-plane credential the
broker injects, not a key the caller ever sees:

```json
{"_meta": {"typryx/key": "{{secret:typryx_key}}"}}
```

The broker does not run tokenfuse's defaults here. A raw secret in tool
arguments is refused (`-32002`) rather than forwarded, and a tool listing the
broker's scanner flags is refused rather than passed with a log line. It asks
wardryx about every `tools/call`, so `policy.yaml` judges tool calls as it judges
model calls: a call with no `x-fuse-agent-id` is refused (it cannot be judged),
a tool your policy denies is refused (`-32004`), and with wardryx unreachable the
call is refused (fail closed, like the gateway). A `{{secret:NAME}}` handle is not
a raw secret and resolves as before. Pinning tool definitions
(`TOKENFUSE_MCP_LOCK`) needs a lock file you approved and is not set. Measured
2026-10-17 on a scratch project from this compose file (tokenfuse v1.14.0, typryx
v0.4.1, wardryx v1.5.0): typryx's tools listed under the blocking scan, an `ask`
with an agent id answered, without one refused 400, a raw AWS example key id
refused, a denied tool refused, and every call refused while wardryx was stopped.

**The broker's tool-call check is closed, too.** Before every `tools/call` the broker asks the gateway's
`/v1/fuse/check-tool-call` whether the run may use the tool. A call the gateway cannot answer is refused,
`blocked: the taint gate ...`, instead of being forwarded with nothing judging it, and so is a call that
names no run: send `x-fuse-run-id` on every `tools/call`, as you do at the gateway. A caller with a static
key is asked with its own key, and the gateway answers only a key it holds, so every static key the broker
admits (`stack-single`, the installer's own check key; `drills-broker`, the fire drills'; any id you name in
`STATIC_KEY_IDS`) is also a gateway key of the same id and secret, bound to the one agent it speaks as, and
named on the gateway's static list. The installer writes all of that for the keys it mints, on every run,
and a re-run changes nothing. `./install.sh status` shows the mode and goes red, naming the id, when a key
the broker admits is not a key the gateway holds. The setting is a literal in `compose.yaml`
(`TOKENFUSE_MCP_TAINT_FAILMODE: closed`); there is no switch for it.

`install.sh` prints the URL and the header names at the end of a run with
`WITH_TYPED=1`; it never prints a key's value.

**Measured end to end** (typryx v0.2.0, tokenfuse
v1.1.1; this launcher pins typryx v0.7.2 now), live on Docker Desktop on 2026-09-26: an `ask` whose typryx key
travelled only as `{{secret:typryx_key}}` through the broker was answered,
typryx wrote its `typed_answer` to the shared bus under the key's agent with
the caller's `run_id`, the broker wrote its own `tool_call`, a wrong key was
refused `401`, and neither key appeared in either container's log. The same
call against typryx v0.1.0 is refused `401`: reading the key from `_meta` is
typryx#6, first released in v0.2.0. `install.sh`'s own check `an ask through
the broker is answered` repeats this on every install.

### A risk signal on tool calls (opt-in, off by default)

`@claude` 2026-10-04, from the estate audit's launcher spec: wardryx 1.2.0 can
hold a tool call for a person when a typed fact about it says so (a signal may
hold a call and never deny it), and typryx 0.4.0 can supply the fact. With typed
answers on, one more word turns it on:

```bash
WITH_TYPED=1 TYPED_RISK_SIGNAL=1 ./install.sh            # the stub backend: shows the wiring, classifies nothing
TYPED_MODE=own-model TYPED_MODEL_URL=http://host.docker.internal:11434/v1 \
  TYPED_MODEL_NAME=qwen2.5:7b TYPED_RISK_SIGNAL=1 ./install.sh
```

With `TYPED_MODE=jev` the signal is on unless you say otherwise: a box whose typed
answers come from a hosted service also holds, for a person, a tool call that service
did not answer (CLAUDE.md invariant 89). Each tool call through the broker is then one
metered ask at TypeSafe, capped per hour by typryx. `TYPED_MODE=jev TYPED_RISK_SIGNAL=0`
keeps it off, and a later run that says nothing keeps your off.

`TYPED_RISK_SIGNAL=0` turns it off again; with typed answers off the flag is
refused, naming what to set, before anything is installed. What it starts:
`typryx wardryx-proxy`, in front of wardryx, for the MCP broker alone. The
broker asks wardryx about every `tools/call` before it injects a secret; the
proxy asks typryx `action.risk_class` about that call (from the tool, its
arguments and its target, nothing else) and adds the answer to the request as a
signal. The LLM gateway keeps asking wardryx directly: a model call has no
pending tool call to classify, and typryx's latency does not belong in front of
a path with a 250 ms deadline.

**One rule is seeded, with the flag on.** The installer writes
`typed-risk-hold-when-absent` into `/opt/agent-stack/policy.yaml`, between two marker
lines (CLAUDE.md invariant 57). It holds a tool call that arrives with no
`action.risk_class` signal, and one the classifier marks `destructive`,
`external_send` or `financial` at 0.8 or more, for every agent id, one with no
`agent://` included. stack-up seeds the same rule for `agent://*`. A `read_only`
or `reversible_change` answer holds nothing. With the flag off the installer removes that rule and nothing else. To hold other classes, or these
classes at another threshold, add a rule of your own to
`/opt/agent-stack/policy.yaml` (your own trust domain in `target`) and run
`docker compose restart wardryx`:

```yaml
- name: hold-reversible-changes
  target: "agent://<your trust domain>/*"
  hold_if_signal:
    name: action.risk_class
    values: [reversible_change]
    min_probability: 0.9
    when_absent: hold
```

A signal can add a hold and nothing else: wardryx refuses a rule that would deny
on one, and no answer in time, an unanswered or a refusal sends the call on
untouched. A held call returns an approval id and is released by the person who
approves it in the console.

`when_absent: hold` (wardryx 1.4.0 or later) closes the gap a missing answer
leaves. Without it, a tool call that arrives with no `action.risk_class` signal
passes, and the broker sends a call over 12 KiB without its arguments, so padding
a call past that cap was enough to get it through unread. With it, such a call is
held for a person, and the reason says the signal was missing. The installer
writes this rule itself when the flag is on, so the example above is for holding
by value. The price is that
every tool call the proxy does not answer (down, slow, or its budget spent) waits
for a person. Leave `WARDRYX_APPROVAL_SINGLE_USE` unset: a padded call carries no
arguments, so every padded call to one tool and target has the same digest, and
under single-use one approval lets exactly one through.

What turning it on changes, so nobody is surprised:

- **The broker asks through the proxy.** It is a policy enforcement point on
  every box (above), asking wardryx directly; with the signal on it asks through
  the proxy instead, so with the proxy unreachable the call is refused (fail
  closed, like the gateway).
- **A paid backend is asked once per tool call**, whatever your policy reads.
  typryx caps its own calls per hour (1000 by default); a spent cap just stops
  signals being added. With `jev` that is metered at TypeSafe.
- **Each ask waits at most 3 seconds** (`TYPED_RISK_ASK_TIMEOUT_MS` in `.env`,
  1 to 5000). typryx's own default of 150 ms is shorter than a hosted model
  answers (about 230 ms measured for Jev) and far shorter than a model on a CPU
  (about 2100 ms), so at that default a real backend would almost never be heard.
  A late answer is dropped, so a slow model means no signal, not a slow call.
- **The proxy is open on purpose, and a network is what closes it.** The broker
  cannot send it a credential, so it runs without one, on a Docker network
  (`risk-signal`) that holds only the proxy, the broker and wardryx, with no
  published port. It must never be put on any other network except `edge` for a
  provider (jev or own-model): every container on a shared network could then
  spend your ask budget. `scripts/typed-risk-signal.sh` holds that, and
  `install.sh` checks it from both sides (reachable from its own network, not from
  the planes' network, not on the host).
- **The stub backend's answer is a fixed pick, not a classification.** It proves
  the wiring end to end, and holds a call only if you write a rule for the value
  it picks.

Measured, live, on Docker Desktop 2026-10-04 through this repository's own
`compose.yaml` and the `.env` this installer writes, stub backend: a tool call
through the broker carried an `action.risk_class` signal from typryx into
wardryx and into the decision event on the bus; with a `hold_if_signal` rule
for the value the stub picks, the same call was held with an approval id. Not
measured: a real backend, the signal under load, or `install.sh` itself on
Debian (CI runs it, with the stub, on every change).

## Typed answers: choose where your data goes

`@decided 2026-09-30`: typed answers come from exactly one of three places,
and you pick which. The installer never picks for you, and a question's data
only ever goes where the mode you chose says.

| `TYPED_MODE` | Where the answer comes from | What leaves this box | What you must give it |
|---|---|---|---|
| `jev` | TypeSafe's hosted Jev API | The fields each question's template names, and the question's instructions, go to `api.typesafe.ai`. Nothing else in the state does. Metered by TypeSafe. | `TYPED_JEV_KEY_FILE`: the **path** of a file holding your Jev key |
| `own-model` | A model server you run, Ollama or vLLM | Nothing leaves your own hardware. Questions go to the server you name and to no other address. | `TYPED_MODEL_URL` (an OpenAI-compatible base URL ending in `/v1`) and `TYPED_MODEL_NAME`; optionally `TYPED_MODEL_KEY_FILE` |
| `off` | Nobody | Nothing. typryx is not installed and the stack is what it was without it. **This is the default.** | Nothing |

`WITH_TYPED=1` with no `TYPED_MODE` keeps what it has always done: typryx on
its stub backend, which makes no outbound call. That is the one path that does
not ask you to choose, and it exists so nobody's existing install changes. The
installer writes `TYPED_MODE='stub'` into `.env` when it runs this way, so a
later run keeps the stub without `WITH_TYPED=1` again.

```bash
# your own model, here an Ollama on this box (nothing leaves the machine)
TYPED_MODE=own-model TYPED_MODEL_URL=http://host.docker.internal:11434/v1 \
  TYPED_MODEL_NAME=qwen2.5:7b ./install.sh

# Jev, with the key in a file you keep yourself
TYPED_MODE=jev TYPED_JEV_KEY_FILE=/root/jev.key ./install.sh

# explicitly none
TYPED_MODE=off ./install.sh
```

Run on a terminal with none of these set, the installer asks the same question
(`jev / own-model / off`, one line on what leaves the box for each) and records
the answer, so the next run does not ask again. With no terminal it asks
nothing: the environment is the only way to choose. An existing box keeps its
mode on a re-run, the stub included: a plain `./install.sh` with nothing set
changes nothing. To change the mode, run the installer again with the new
`TYPED_MODE` (and its variables), which replaces the old mode's settings rather
than adding to them.

To turn the stub off, run `TYPED_MODE=off ./install.sh`. That is the only way:
a later run without a mode keeps `off` as well.

A box installed before this change may show `TYPED_MODE='off'` in `.env` while
its stub runs, because the earlier installer did not record the stub. Run
`WITH_TYPED=1 ./install.sh` once on this release to record it. Until then, a
plain re-run takes the typed plane away, as it did before.

**It refuses before it touches anything.** `jev` with no key file, a missing or
empty one, or a key pasted where the path goes; `own-model` with no URL, a URL
that does not end in `/v1`, or no model name: each stops the installer with a
message naming what is missing, before a package is installed or a file is
written. A refusal never echoes what you typed, so a key given in the wrong
place is not printed.

**A key is only ever a file.** The installer copies your key file into
`./typed` (mode 0400, owned by the user typryx runs as), and compose mounts that
directory read only at `/run/typed`. `.env` and `docker compose config` name the
path inside the container and never carry the key: it is not an environment
value, it is not printed, and it is not logged. To rotate a key, run the
installer again with the new file.

`own-model` also sets typryx's per-question time limit to 30 seconds
(`TYPED_MODEL_TIMEOUT_MS` to change it). typryx's own default is 2 seconds, and a
7B model on a CPU answers in about that long, so left at the default most
answers would time out. On Linux the installer also makes `host.docker.internal`
resolve inside the typryx container, so the URL above reaches a server on this
same box.

A current OpenAI model behind `TYPED_MODEL_URL` takes three more lines in `.env`,
because it refuses the request a local server takes:

```sh
TYPRYX_OPENAI_TOP_LOGPROBS=5
TYPRYX_OPENAI_MAX_COMPLETION_TOKENS=16
TYPRYX_OPENAI_REASONING_EFFORT=none
```

They are yours and survive a change of mode, so take them out when the URL moves
back to a local server. Left empty, the request stays what it always was.

`jev` is left unpriced here: this launcher wires no prices anywhere else, so
typryx's cost reporting for Jev stays at zero until you set
`TYPRYX_JEV_PRICE_PER_MTOK_INPUT` in `.env` yourself (and add it to the
`typryx` service's environment in `compose.yaml`; it is not passed through
today). The installer's own end-of-run check skips the ask through the broker in
`jev` mode, because that ask would go to TypeSafe, and spend, on every run.

### What the choice costs in accuracy

`@measured` 2026-09-30, one frozen 434-question test (typryx-evalset), each
mode asked the same questions:

| | Accuracy | Calibration error (ECE) | Median answer time |
|---|---|---|---|
| `jev` | 87.1% | 0.042 | 229 ms |
| `own-model`, qwen2.5:7b through `openai-logprobs`, on an 8-vCPU CPU machine | 70.0% | 0.273 | 2130 ms |

For scale, a constant default answer with no typryx at all scored 25.1% on the
same test. `off` is today's behaviour: no typryx, nothing asked, nothing
measured. The own-model row is one small model on a CPU, an example and not a
ceiling: a larger model, a GPU, or a model fitted to your own questions moves
it, and nothing here measured those.

### Your own model, on your own data

`@decided 2026-09-30`: this stack does not fine-tune or ship models for you. A
customer can fine-tune and calibrate a model of their own on their own data,
and typryx gives them what they need for it: every answer, and the truth
recorded for it later, goes into typryx's ledger, and `typryx calibration`
reports, per template and per model, how far its stated confidence is from how
often it was right. See [typryx's README](https://github.com/TAIPANBOX/typryx#calibration).
Jev's answers are not training data: TypeSafe's terms forbid using Jev output
to train another model, so what you fine-tune on is the truths your own people
post, never what Jev said.

**The opt-in training log.** `@decided 2026-09-30`: typryx can keep a local
training log, off by default. typryx v0.3.0 is the first release that has it and
this launcher pins typryx v0.7.2, so it is there. Switch it on with `TYPED_TRAINING=1` next to any typed mode
(`WITH_TYPED=1`, `TYPED_MODE=jev` or `TYPED_MODE=own-model`):

```bash
TYPED_MODE=own-model TYPED_MODEL_URL=http://host.docker.internal:11434/v1 \
  TYPED_MODEL_NAME=qwen2.5:7b TYPED_TRAINING=1 ./install.sh
```

The installer writes `TYPRYX_TRAINING_DIR=/var/lib/typryx/training` into `.env`:
a private directory (mode 0700, its file 0600) inside the `typryxdata` volume,
the same volume as typryx's ledger. The ledger is on in this launcher already,
and it is where the human truths live, which the export needs. Without
`TYPED_TRAINING=1` nothing names that variable, nothing is written, and `.env`
is exactly what it was. A re-run with nothing set keeps the log on, a change of
mode keeps it, and `TYPED_TRAINING=0` turns it off (the log already on disk
stays until you delete it). It needs typryx installed: `TYPED_TRAINING=1` with
typed answers off is refused before anything is touched.

Each answered, templated question appends one line holding the state that
actually went to the model (the fields the template names, never the rest) and
the answer's identity. It holds neither the model's answer nor its
probabilities. Post the truth a person decided for an answer to `/v1/outcome`,
then export the pairs:

```bash
(umask 077; docker compose --profile typed exec -T typryx typryx export --training > train.jsonl)
```

Every row is `{"template","template_version","type","state","label"}`, and
`label` is the human truth as posted. The counts of what was skipped (no truth
yet, a changed template, a duplicate) go to stderr. The data stays on this box:
the log lives in a Docker volume and the export is a file you write on the host.
The export carries human truths only, never a model's answer, because TypeSafe's
terms forbid using Jev output to train another model; what you fine-tune on is
what your own people judged. Fine-tuning, serving the tuned model behind
`TYPED_MODEL_URL`, and comparing it with `typryx calibration` are yours and
happen outside this stack. The log has no rotation or retention: it grows until
you remove it, and it holds your questions, so treat the volume as data you own.
