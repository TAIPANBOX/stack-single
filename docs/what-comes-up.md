# What comes up

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## What comes up

Ten containers and a one-shot `init-volumes` that exits, wired exactly as the
Kubernetes deployment wires them, because service names resolve the same way in
both. They sit on five Docker networks, not one; see "Networks" below for who is
on which, and why an agent's container has no route to the internet:

| Service | Port | Published to a host port |
|---|---|---|
| `tokenfuse-gateway` | 4100 | **yes**, `GATEWAY_BIND` decides where: loopback by default. Every call needs a client key (see "Client keys and the identity map") |
| `tokenfuse-cloud` | 8080 | no |
| `wardryx` | 8090 | no |
| `idryx` | 8081 | no |
| `policy-db` (postgres) | 5432 | no |
| `console` | 7420 | loopback only |
| `caddy` | 443 | no, it is reached over the tunnel, on the name in `CONSOLE_DOMAIN` |
| `wg` | 51820/udp | **yes**, and it is the one port here that has to be |
| `heraldyx` | none | it has none. It reads the event volume read-only and dials your mail server, so nothing ever calls it |
| `agent-conform` | none | it has none. It re-checks the hash chain of every event stream every five minutes and writes one file of its own on the bus. See "The chain verifier" below |
| `scopyx` | none | **opt-in, off unless you ask for it.** Inside the compose network only, and an agent reaches it through the MCP broker. See below |
| `typryx` | none | **opt-in, off unless you ask for it.** Inside the compose network only. See below |
| `tokenfuse-mcp-broker` | 4200 | **opt-in, off unless you ask for it** (typed answers, or an egress profile). `GATEWAY_BIND` decides where, same as the gateway. See below |
| `tokenfuse-gateway-openai` | 4110 | **opt-in, off unless you ask for it** (`OPENAI_DOOR=1`). A second gateway for agents that speak the OpenAI wire; `GATEWAY_BIND` decides where, same as the gateway. See "A second door on the OpenAI wire" below |
| `typryx-wardryx-proxy` | none | **opt-in twice, off unless you ask for it** (typed answers on, and `TYPED_RISK_SIGNAL=1`). Reachable only from the broker and wardryx. See "A risk signal on tool calls" below |
| `vouchryx` | none | **opt-in, off unless you ask for it.** Inside the compose network only. See "Delegation" below |
| `keyryx` | 4340 (compose network only) | none. Key custody: it holds the keys that sign approvals and seal roots. See "Key custody and the witness" below |
| `keyryx-witness` | none | none. It has no network at all. It reads the event record and checks it. See "Key custody and the witness" below |
| `costcrew` | 8321 | **opt-in, off unless you ask for it** (profile `finops`; `install.sh` never starts it). Loopback only. See "The FinOps console" below |
| `costcrew-run` | none | **opt-in, started by hand** (profile `crew`, run once per run). Its model calls go through the gateway. See "The crew's runner" below |

### Networks

Before this release every container shared one Docker network and every one of
them had a route to the internet, so an agent that could reach a model provider
directly never needed the gateway. Now there are these networks:

| Network | Internal | Who is on it |
|---|---|---|
| `edge` | no | the one route out: heraldyx (mail), the gateways (provider calls), scopyx and the browser (the web), wg and caddy. typryx and its risk-signal proxy join it only when `TYPED_MODE` is `jev` or `own-model`, because only then do they call a provider |
| `agents` | yes | where an agent's container joins (`agent-stack_agents`). Its only peers are the two gateways, the MCP broker and the FinOps crew's runner costcrew-run. Neither console is here since 1.26.0, because a person signs in over `front`; neither scopyx nor the browser is, because the web is read through the broker |
| `core` | yes | the planes, which reach each other and the doors. No agent container is on it |
| `risk-signal` | yes | the typed risk signal's proxy, the MCP broker and wardryx, and nothing else |
| `browser-policy` | yes | the browser's one path to a decision: scopyx-browser and wardryx, which decides every fetch the browser makes, and nothing else |
| `browser-broker` | yes | the MCP broker's one path to the browser: scopyx-browser and the broker, and nothing else (scopyx without a browser is reached over `core`) |
| `front` | no, with NAT off | the published ports: caddy, console, costcrew and the MCP broker. Nothing outbound is translated, so a container here cannot use the host as a route out |

An agent's container on `agents` reaches the gateways and the broker.
It cannot resolve a name on the internet, cannot connect to an address on it,
and cannot reach a plane or a console by name. `install.yml` checks those four things on a
fresh runner, on every install leg, after a positive control on `edge` so a
runner with no internet cannot pass them by accident.

What this means for you:

- An agent container you run yourself joins `agent-stack_agents`:
  `docker run --network agent-stack_agents ...`. Its model calls go through the
  gateway, with its client key, like any other metered call. A container left on
  the old default network has lost its route to the internet, which is the point.
- The browser container (scopyx-browser) is on `edge`, because it fetches the
  web. Its containment is the proxy scopyx owns, not the network: a compromised
  browser can open a connection over `edge` itself. Closing that needs the
  browser to reach the web only through scopyx on an internal network, which is a
  design change and is not done here.
- The browser asks wardryx before every fetch. It reaches wardryx through
  `browser-policy`, a network of its own whose only other member is wardryx, so
  the browser is not on `core`. The path is measured at the network level (a
  container on it reaches wardryx and not the gateway or the internet), and CI's
  `browser` job makes a real fetch through the `egress-browser` profile, decided
  by the wardryx the installer started.
- The host firewall is untouched. An agent that runs as a process on the host,
  rather than in a container, is outside all of this.

Docker watches the services the installer checks on their health paths:
`tokenfuse-gateway`, `tokenfuse-gateway-openai` (when the door is on),
`tokenfuse-cloud` and `console`. `docker compose ps` shows each as `healthy` or
`unhealthy`, and the installer's checks are no longer the only look at them. A
healthcheck only reports: compose still restarts a service by its own rule, and
nothing here restarts one because of a failed check. `wardryx`, `idryx`,
`typryx` and `vouchryx` have no healthcheck, because their images are distroless:
they have no shell and no curl or wget to ask with, and this installer does not
add a tool to an image it does not build. `./install.sh status` is the check that
covers them.

The gateway's own observability and kill routes (`/v1/runs`, `/v1/keys` and
three more) take a per-install admin key: `GATEWAY_ADMIN` in `.env`, minted
by `install.sh` and presented by the console as `TOKENFUSE_GATEWAY_ADMIN_KEY`.
A request with no key, or the wrong one, is refused. Widening `GATEWAY_BIND`
no longer widens those routes to anyone without the key: it decides who can
reach the port, the key decides who those five routes answer once reached.

Clearing a run's taint label is a sixth door with a key of its own. The
gateway's `POST /v1/fuse/declassify` (the release valve for its agent firewall:
a person reviews a run and the label comes off it) is not behind the admin key.
It takes `x-fuse-declassify-key`, and `install.sh` mints that key into `.env` as
`GATEWAY_DECLASSIFY_KEY`, handed to the gateway as `TOKENFUSE_DECLASSIFY_KEY`.
Without a key configured, the gateway lets anything that reaches the port clear
a run, so this is set by default and only whoever can read `.env` holds it.
Nothing in this stack calls the endpoint. To clear a run, read the key from
`.env` and send it in that header; a call with no key or the wrong one is
refused. An install from before this release gets the key on its next run of
the installer, which adds it without touching any credential already there.

### The most one run can be allowed to spend

A run's budget used to be whatever the agent said: it sends
`x-fuse-budget-usd`, and its next call could widen it again. The gateway
(tokenfuse 1.5.0) now clamps a budget that came from that header, from a policy
default or from its own built-in default to one figure, on every call, and
tells the caller when it did by adding `x-fuse-budget-clamped: <figure>` to the
answer. The figure is **5.00 USD** unless you say otherwise, which is
tokenfuse's own default run budget, so an ordinary run is untouched and only an
agent that declares more is lowered. A budget you set in the Cloud is your own
word and is never clamped, and a caller may always ask for less.

```bash
RUN_BUDGET_CEILING_USD=25 ./install.sh      # a positive number of dollars, at most six decimals
```

On an installed box, set `RUN_BUDGET_CEILING_USD` in `/opt/agent-stack/.env` and
`docker compose up -d`. The installer refuses a value the gateway would refuse
to start on (zero, a sign, an exponent, a seventh decimal), before it touches
the box, and also one already left in `.env`. It bounds one run, not an agent:
an agent that opens a new run id gets a new run's worth, which only unit caps
or a budget tied to an identity close. `install.sh` checks the gateway's own
start-up line to see the clamp is armed, so a gateway older than 1.5.0 turns
that check red instead of reading as bounded.

### The agent firewall runs in enforce

The gateway's agent firewall judges what a run may do after it has read
untrusted input: it has read a web page, an email or a file, and the model then
asks for a command, a write or a send to the network. On this box it runs in
**enforce**, the default on every install. When a run has read untrusted input
and the model asks for one of those actions, the gateway withholds the answer:
the caller gets HTTP 403 with `taint_blocked`. The model call itself has already
happened, so it is still recorded and billed. A run that holds a secret and asks
to send data out is refused the same way.

Enforce judges the buffered answer. A streamed answer is not judged by this
firewall in this release, so a tool use inside a stream is not withheld.

To run it in **shadow** (it records what it would refuse and refuses nothing) or
**off** instead, set the switch and run the installer, which checks the value
before it touches the box:

```bash
TOKENFUSE_FIREWALL=shadow ./install.sh      # or off; enforce is the default
```

On an installed box, set `TOKENFUSE_FIREWALL` in `/opt/agent-stack/.env` and run
`docker compose up -d tokenfuse-gateway`. The installer refuses any other value
and one already left in `.env`. tokenfuse also exits at start on a misspelling
(exit 2), so a typo cannot quietly run shadow.

### Personal data in prompts (shadow by default)

On every box the gateway looks for personal data in prompts and tool arguments, and
the MCP broker does the same when typed answers are on: email addresses, payment card
numbers that pass a Luhn check, and international phone numbers. The default is **shadow**, which records what it finds
and lets the call through unchanged. The gateway adds an `x-fuse-dlp` header to its
answer with the kinds found and a count, never the values. The broker logs a warning
and, on a tool response, marks `_tokenfuse.dlp_pii`. Neither writes an event to the
shared bus.

One switch moves both scanners:

```bash
TOKENFUSE_DLP_PII=mask ./install.sh      # or off, block; shadow is the default
```

`mask` replaces each finding with a `[REDACTED:kind]` marker before the call is
forwarded. `block` refuses a call that carries a finding, including a false positive.
Read what either does to your agents' traffic before you turn it on.

On an installed box, set `TOKENFUSE_DLP_PII` in `/opt/agent-stack/.env` and run
`docker compose up -d tokenfuse-gateway`. The installer refuses any value outside
`off`, `shadow`, `mask` and `block`, and so does tokenfuse, which exits at start on a
value it cannot read rather than switching detection off.

Personal numbers of thirteen countries are off until you name a file of them, once for every gateway and the MCP broker: `TOKENFUSE_PII_CONFIG=/path/pii.json ./install.sh`. The file is TokenFuse's ([what it may hold](https://github.com/TAIPANBOX/tokenfuse/blob/v1.43.0/docs/13-security-hardening.md)); it is kept in `/opt/agent-stack/pii/` on later runs, a changed one makes the doors anew, and `TOKENFUSE_PII_CONFIG=off` ends it.

### Files no scanner reads (refused by default, pictures go on)

Secrets in a prompt stop the call on every box. No scanner reads the inside of a PDF, an office document, an archive, a
sound or a film, so since TokenFuse 1.43.0 every gateway refuses such a file with `403 dlp_blocked`, sent whole or as an
address or a file id. A picture goes on, and the `x-fuse-dlp` header of the answer says that it was not scanned. One
variable changes it for every gateway:

```bash
TOKENFUSE_DLP_UNREAD=note ./install.sh      # or pictures (the default), refuse
```

| Word | Pictures | PDFs, office documents, archives, sound, film |
|---|---|---|
| `pictures`, the default | go on, with a note | refused |
| `note` | go on, with a note | go on, with a note |
| `refuse` | refused | refused |

The installer refuses any other word before it installs anything, and writes the one you give into `/opt/agent-stack/.env`,
where later runs and upgrades keep it. To go back to the default, give `pictures`. A file that was refused stays in the
conversation and stops its later turns too: take it out of the history, send its text, or choose `note`.

### Which models an agent may use (you write it, nothing is seeded)

A policy can name the models its agents may use. wardryx 1.5.0 reads `allow_models`:
a model call whose `model` matches none of the entries is denied, and a model
call whose model is empty is refused. An entry is a model id or a glob (`*` any run
of characters, `?` one character), matched exactly, so `Claude-Sonnet-5` is not
`claude-sonnet-5`. When several matched policies set a list, each of them has to
name the model. Tool calls are not judged by it. This launcher seeds no such list,
so until you write one every model passes, as it did before. tokenfuse sends the
model with each decide request, so the list reaches the model calls the gateway
makes. Not measured here against a live provider.

```yaml
- name: support-fleet
  target: "agent://<your trust domain>/support/*"
  allow_models:
    - "claude-sonnet-*"
    - claude-haiku-5
```

Add it to `/opt/agent-stack/policy.yaml` beside the rule above and run
`docker compose restart wardryx`. A decision under a list is never cached, so each
model call reaches wardryx.

**A line wardryx does not accept stops `./install.sh`, not the box.** Before it replaces any
container, the installer has the wardryx it is about to start read `policy.yaml`. If that wardryx
refuses the file, the run prints what it said and stops: the running wardryx goes on with the policy
it started with, and `policy.yaml` stays as you left it. A line of your own is read at the next
`docker compose restart wardryx`, which has no such check. To ask first, from `/opt/agent-stack`:

```bash
docker run --rm --network none --user 20001:10001 --group-add 20001 -v "$PWD/policy.yaml:/etc/wardryx/policy.yaml:ro" "$(docker inspect -f '{{.Config.Image}}' agent-stack-wardryx-1)" check /etc /etc/wardryx/policy.yaml
```

### Client keys and the identity map (on by default)

The gateway answers no caller without a client key, and a key may speak only as
the agent ids the identity map binds it to. Without them the gateway admitted
anyone who could reach it and took the agent id a caller wrote, so one agent
could speak as another and take its policy and its budget. Compose refuses to
start the gateway without keys, and the map runs strict (`TOKENFUSE_IDENTITY_STRICT:
enforce`).

**Given no files, the installer mints a key for each caller** (Felyx, the operator's agent, the fire drills, the MCP broker, CostCrew's runner, and each agent `AGENT_NAMES` names) and a map binding each. The two an operator meets first:

| Key id | Unit | May speak as | Its secret |
|---|---|---|---|
| `felyx` | `console` | `agent://<trust domain>/genaryx/felyx`, exactly | `GENARYX_COPILOT_FUSE_KEY` in `.env`; the console sends it for Felyx |
| `agents` | `agents` | `agent://<trust domain>/agents/operator`, exactly | `GATEWAY_AGENT_KEY` in `.env`, and the file `/opt/agent-stack/agent-key` (0600) |

The trust domain is `RECORD_TRUST_DOMAIN` from `.env`, `local` when it is unset.
The end of the run names the file and the ids and never prints a key. Your agent
then sends, on every call:

| Header | Value |
|---|---|
| `x-fuse-key` | the secret in `/opt/agent-stack/agent-key` |
| `x-fuse-agent-id` | `agent://local/agents/operator` |
| `x-fuse-run-id` | its run, as before |

A call with no key, or one the gateway does not hold, is refused 401; the key
speaking as any other id (another agent's, Felyx's) is refused 403
`identity_mismatch`. **A key speaks for one agent.** Each other agent gets its own:

```bash
AGENT_NAMES=support-bot,recon ./install.sh
```

mints `agent-support-bot` and `agent-recon`, each bound to exactly
`agent://<trust domain>/agents/<name>` in unit `agents`, with its secret in
`/opt/agent-stack/agent-keys/<name>` (0600, the directory 0700). The list is kept in `.env`
(`GATEWAY_AGENT_NAMES`), so a re-run that names nothing keeps every key; a run that drops
a name removes that agent's file and its key is refused from then on; `AGENT_NAMES=none`
removes them all. A name is lower case letters, digits and `-`, and not `operator`. With
agent tokens on, the default, these keys are static, so the gateway admits one only when
`STATIC_KEY_IDS` names it (`STATIC_KEY_IDS=agent-recon`), and it has to name it on every run:
the choice is not kept, so a run that does not name it stops admitting that agent (401
`agent_token_required`), and the end of the run says which keys are admitted and which are
not. Such a key opens the gateway only; the MCP broker holds its own keys, so an agent
reaches the broker with an agent token. An agent that can sign a proof should use its own
token instead.

The fire drills and CostCrew's runner each speak for several agents, so
their entries say `"shared": true` and name each agent they serve (the crew's runner names
`agent://<trust domain>/costcrew/*`, because the analysts a person hires are not known at
install). From tokenfuse's invariant 159 on, the gateway refuses to start on an entry that
can speak as more than one agent (a pattern ending in `*`, several agents, or no list) and
does not say so, and the MCP broker holds each static key to the agents the gateway's map
binds it to.

**Moving an installed box over.** A box minted by an earlier release has an agents' key
bound to every id under `agents/`. Its next run of the installer mints that key again,
once, says so, and binds the new one to the operator agent alone: hand the new
`/opt/agent-stack/agent-key` to the operator's agent, and give each other agent its own key
with `AGENT_NAMES`. Felyx's and the drills' keys stay as they were. The way back is the
older release's installer, which binds the new key to `agents/*` again and drops the named
agents' keys (their files stay in `agent-keys/` until you delete them), and the line
`GATEWAY_KEYS_PER_AGENT=1` it leaves in `.env` means a later upgrade does not mint the agents'
key again: empty `GATEWAY_AGENT_KEY` then if the old key went to more than one agent. A re-run keeps every minted
key byte for byte and rebuilds the same map; to rotate one, empty its line in
`.env` and run the installer again, which mints a new one. An installed box from
before this release gets its keys on its next run of the installer, and its agents
are refused 401 until they send one; `docker compose up` on its old `.env` stops
at the missing `GATEWAY_CLIENT_KEYS` rather than starting a gateway that answers
anyone.

**A rate on every key, a budget on every unit.** One key per agent says who spends; these
bound how much. Both gateways admit each key at `KEY_RPS` calls a second (default 2), with a
bucket of `KEY_BURST` (default 10) and `KEY_CONCURRENCY` calls in flight (default 8); a call
over either is answered 429 with `Retry-After` before anything is spent. Every unit the
installer mints carries a monthly budget in US dollars, `UNIT_BUDGETS` (defaults
`console=50,agents=100,drills=10,broker=25,install-check=5,costcrew=50`; a peer site's agents
keep `VOUCHRYX_PEER_BUDGET_USD`), and a call past its unit's month is refused 402. Set any of
them on a run, for example `KEY_RPS=5 UNIT_BUDGETS=agents=250 ./install.sh`; a value tokenfuse
would refuse (0, a word, a unit that is not minted, one named twice) stops the run before
anything is installed, without printing it, and a value given is kept in `.env` for the next
run. The run id stays the caller's: tokenfuse neither assigns nor binds one, so an agent that
names a new run on every call gets a new run ceiling each time, and what bounds it is its key's
rate and its unit's month. A map of your own carries the budgets you write in it.

**To give your agents units and budgets of your own**, bring two files, prepared by you or by an onboarding agent (the console's
Onboard tab prints both pieces). On a box whose keys were minted, give both files
together: the minted map binds the minted keys only.

- a **keys file**: one `secret:key_id` per line. The secret is what one agent
  presents; the key id is the name the gateway records its spend under. Blank
  lines and `#` comments are ignored.
- an **identity map**: tokenfuse's JSON map ([docs/20](https://github.com/TAIPANBOX/tokenfuse/blob/main/docs/20-identity-map.md))
  of units (a team or business unit, with an optional monthly budget), which key
  belongs to which unit, and which agent ids each key may speak as.

```text
# keys.txt
gx_3f0c9a...:payments-bot
gx_9b21d4...:research-bot
```

```json
{
  "units": [
    {"id": "treasury", "owner": "user://bank.example/olena", "budget_usd_month": 2000},
    {"id": "research", "budget_usd_month": 300}
  ],
  "keys": [
    {"key_id": "payments-bot", "unit": "treasury", "agents": ["agent://bank.example/treasury/payments-bot"]},
    {"key_id": "research-bot", "unit": "research", "agents": ["agent://bank.example/research/notes-bot"]}
  ]
}
```

```bash
CLIENT_KEYS_FILE=/path/keys.txt IDENTITY_MAP_FILE=/path/identity.json ./install.sh
```

Give each agent its own line and entry. A key one process holds for several agents says so,
`{"key_id": "relay", "unit": "research", "shared": true, "agents": ["agent://bank.example/research/a", "agent://bank.example/research/b"]}`:
the installer checks your map with the pinned gateway image before anything restarts, and names in a
warning each entry the next tokenfuse will refuse.

With agent tokens on, the default, the two files need two more entries each: the MCP broker needs a key
of its own, and the agent the installer enrols at vouchryx is attributed to unit `agents`. In this example
`bank.example` is the box's `RECORD_TRUST_DOMAIN`:

```text
# keys.txt, two more lines
gx_51e7aa...:broker
gx_8c03f2...:agents
```

```json
{"id": "agents"}, {"id": "broker"}

{"key_id": "agents", "unit": "agents", "agents": ["agent://bank.example/agents/operator"]},
{"key_id": "broker", "unit": "broker", "agents": ["agent://bank.example/agents/operator"]}
```

The first line goes into `units`, the other two into `keys`. `ADD_BROKER_KEY=1` mints and appends the
broker's line for you. The installer keeps both keys off the static allow-list, so neither admits a call on
its own. Without these entries the installer refuses before it writes anything and says which one is
missing. `WITH_AGENT_TOKENS=0` keeps static keys only, which is the weaker way out.

The MCP broker also admits two static keys of its own, and its tool-call check is closed (see "Reaching it
through tokenfuse's MCP broker"), so the gateway must hold both too, with the broker's secret: `stack-single`
(the installer's own check, which speaks as `agent://local.invalid/install-check`) and `drills-broker` (the
fire drills under `agent://mockryx.local/`, shared). A box given its own files adds two more lines and two more map
entries; the secrets are the ones the broker holds, in `TOKENFUSE_MCP_KEYS` in `.env`:

```text
# keys.txt, two more lines, with the secrets from TOKENFUSE_MCP_KEYS in .env
<the broker's secret for stack-single>:stack-single
<the broker's secret for drills-broker>:drills-broker
```

```json
{"id": "install-check"}, {"id": "drills"}

{"key_id": "stack-single", "unit": "install-check", "agents": ["agent://local.invalid/install-check"]},
{"key_id": "drills-broker", "unit": "drills", "shared": true, "agents": ["agent://mockryx.local/rehearsal/notetaker", "agent://mockryx.local/rehearsal/support-bot", "agent://mockryx.local/rehearsal/tool-hold", "agent://ungranted.invalid/rehearsal/no-grant"]}
```

`ADD_BROKER_KEY=1` appends both lines with the broker's secrets, keeping the file's mode, and the installer
checks the map first, so it never appends to a file it would then refuse. The installer never edits your map
or rewrites a line of yours: a line with another secret than the broker's stops the run, and so does a map
that does not bind the id. Any other static key you added to the broker by hand needs the same two entries,
or take it out of `TOKENFUSE_MCP_KEYS`.

What an agent then sends, besides its provider key, on every call:

| Header | Value |
|---|---|
| `x-fuse-key` | its own secret from the keys file |
| `x-fuse-agent-id` | an id the map binds to that key, such as `agent://bank.example/treasury/recon-batch` |
| `x-fuse-run-id` | its run, as before |

A call with no key, or a key the gateway does not hold, is refused 401. A key
speaking as an agent its binding does not name, or naming none, is refused 403
`identity_mismatch` before anything reaches a provider. Its spend lands in the
key's unit, and with `TOKENFUSE_MODE` enforce (this box's setting) a unit over
its monthly budget is refused 402.

The installer checks both files before anything restarts, in two steps. Before
it installs a package, the shell grammar: each file is readable and not empty,
each key line is `secret:key_id` with a secret of 24 to 256 characters from
`A-Z a-z 0-9 . _ ~ + / = @ : -` and a key id from `A-Z a-z 0-9 . _ -`, no secret
appears twice, and the map is a JSON object. Then, once the images are on the
box, the gateway image itself reads the pair in a throwaway container with no
network, so its own parser decides: a unit the map does not declare, a bad
pattern, a map that configures nothing (an empty file or `{}`), a map key id no
secret carries, and a key the map does not bind (every call with it would be
refused 403) are each refused, and nothing is written. A refusal names the line,
never the secret.

The keys are kept in `.env` (0600) as `GATEWAY_CLIENT_KEYS` and are never
printed. The map is kept at `/opt/agent-stack/identity/identity.json` and
mounted read only into the gateway. A re-run that names neither file keeps both
and checks them again; naming one replaces it, and a new map restarts the
gateway, which reads the map only at start. The map can be turned off by removing
`GATEWAY_IDENTITY_MAP` from `.env` and running `docker compose up -d
tokenfuse-gateway`; the keys cannot, the gateway requires them.

The keys file can hold only the keys, with no map: callers are then
authenticated and their spend attributed by key id, with no agent binding. A map
with no keys file is refused: the gateway requires keys, and a map's bindings
would name keys the box does not have.

Felyx, the console's copilot, calls this gateway like any agent, so it needs a
key of its own. On a box given no files it has the minted `felyx` key. With your
own files, give it a line in the keys file and a binding, as below; with
`GENARYX_COPILOT_FUSE_KEY` empty, Felyx sends no `x-fuse-key` and its calls are
refused 401. The installer says which of these your box has at the end of the
run. Felyx authenticates with this key and never with your provider key.

A console that carries genaryx invariant 24 can present a key of its own:
`compose.yaml` already hands it `GENARYX_COPILOT_FUSE_KEY_REF`, which points at
`GENARYX_COPILOT_FUSE_KEY` in `.env`, and such a console sends that key as
`x-fuse-key`. The console pinned here (genaryx v0.4.0) carries it; an older one ignores
the setting. Measured 2026-10-13 with two throwaway v1.1.44 consoles against a
gateway holding client keys: with the key set, a question to Felyx was answered;
with it empty, the gateway answered 401. To give Felyx a key:

1. Give Felyx its own line in the keys file, such as `gx_7d42e1...:felyx`.
2. If you use an identity map, bind that key id in `keys[]` with `agents`
   naming Felyx's agent id, `agent://<RECORD_TRUST_DOMAIN>/genaryx/felyx`
   (`agent://local/genaryx/felyx` when `RECORD_TRUST_DOMAIN` is unset), and the
   unit its spend should land in. The installer refuses a key the map does not
   bind.
3. Run the installer with both files again, as above.
4. Put the same secret in `.env`, single-quoted, as
   `GENARYX_COPILOT_FUSE_KEY='gx_7d42e1...'`, and run
   `docker compose up -d console`.

Left empty, the default, Felyx sends no key, as before, and with client keys on
its calls are refused 401.

### The provider key: the gateway holds it, never an agent

The gateway holds your model provider's key, so an agent never needs it. Give the
key to the installer as a file, not as a value:

```bash
ANTHROPIC_KEY_FILE=/path/to/anthropic.key ./install.sh
```

The installer copies it to `./upstream/anthropic/key` (mode 0400, owned by the
gateway's user) and mounts that directory read only into the gateway alone. A
re-run keeps the file. `OPENAI_KEY_FILE` does the same for the OpenAI door, into
`./upstream/openai/key`. Agents present their gateway key. A call that carries a
provider key of its own is refused 401 `provider_credential_refused`.

With no key file the gateway forwards a caller's own key, as it did before, and
the closing report says so. A key the gateway holds pays for every agent's
calls, so it is never taken from elsewhere without your word: a box that has only
`GENARYX_COPILOT_KEY` in `.env` (the key Felyx held before 1.2.0) stops before
anything is changed and names the two ways on, `ANTHROPIC_KEY_FILE=<file>` or
`GATEWAY_HOLDS_COPILOT_KEY=1`, which moves that `.env` value into the gateway's key
file. The `.env` line stays, unused, so remove it once you are sure.

Upgrading: Felyx now authenticates with its own gateway key, not the provider
key. A box given its own keys file needs `GENARYX_COPILOT_FUSE_KEY` in `.env`,
with the same secret on a line of the keys file, or Felyx is refused 401.

### Agent tokens: an agent's own credential (the default, with a named list of static keys)

By default the gateway and the MCP broker require an agent token. A static client key is
admitted only when its key id is named on an allow-list the installer writes, and wardryx checks
an agent's token itself rather than taking the gateway's word for who the agent is. This is what
the installer does with no setting at all:

```bash
./install.sh            # agent tokens on, the default
WITH_AGENT_TOKENS=0 ./install.sh   # the weaker way out: static keys only, as before
```

The installer prints the allow-list in its closing report, under "static keys still admitted;
move these agents to tokens". On a fresh box that list is the console's own key (`felyx`) and the
broker's taint-relay key (`broker`), because neither can sign a proof. On a re-run it keeps
exactly the list the last run wrote, and it names `felyx` and the broker again whenever the box holds them, so nothing that worked yesterday stops, and it never adds a key
the installer minted for the agents or the fire drills. An upgrade does take them off a list a 1.3.1 re-run
had widened, on both doors, unless `STATIC_KEY_IDS` names them: `STATIC_KEY_IDS=agents ./install.sh` keeps
agents. The closing report says which ids the run removed. The choice is not sticky: a run without
`STATIC_KEY_IDS=agents` removes the agents' key again. Name it on every run while the agents move to
tokens, or the agents are refused until they do. To keep another client,
name its key id in `STATIC_KEY_IDS` (comma-separated, for a client that cannot sign a proof), and
the installer refuses a name that is not one of the box's keys. Moving an agent to a token is the
way to take it off the list.

#### Upgrading a box with static-key agents (1.3.0)

- A box that ran 1.3.1 more than once had the agents' and the fire drills' keys on its static lists. This run removes
  them from both lists, unless `STATIC_KEY_IDS` names them. The choice is not sticky: name it on every run
  (`STATIC_KEY_IDS=agents ./install.sh`) while the agents move to tokens, or a run without it removes
  the agents' key again.
  A call with a removed static key is refused `401` `agent_token_required` until the agent uses a token.
- An agent that calls with a static key it does not hold on the list is refused `401`
  `agent_token_required` after the first run of this release. The same key on a re-run keeps
  working, because the re-run keeps every key id the box already had.
- A box given its own `CLIENT_KEYS_FILE` must add a `<secret>:broker` line (the secret, a colon, then
  the word broker), bound in its identity map. Or set `ADD_BROKER_KEY=1`, and the installer mints the
  secret and appends that line, keeping the file's mode. Or run with `WITH_AGENT_TOKENS=0`. Without one
  of those, the installer refuses before it installs anything.
- A box given its own `CLIENT_KEYS_FILE` also needs `stack-single` and `drills-broker` lines, and map entries
  for them, because the broker's tool-call check is closed and asks the gateway with the caller's own key
  (the lines and the entries are in "Client keys and the identity map", above). `ADD_BROKER_KEY=1` appends
  the lines. The installer stops before it installs anything, naming the id, when one is missing.
  A caller that sends no `x-fuse-run-id` to the broker is refused: the broker's check needs the run.
- A re-run need not name the keys file again, because the keys an earlier run took from it are kept in
  `.env`. With agent tokens on, though, the broker's line has to come from that file, so a box that once
  gave `CLIENT_KEYS_FILE` and re-runs without it is refused: name the file and the map again
  (`CLIENT_KEYS_FILE=... IDENTITY_MAP_FILE=... ./install.sh`, with `ADD_BROKER_KEY=1` if the file has no
  broker line yet), or run with `WITH_AGENT_TOKENS=0`.
- A box given its own identity map must also bind the enrolled agent in unit `agents`, the unit vouchryx
  enrols it in: a unit with id `agents`, a `keys[]` entry with key id `agents`, unit `agents` and agents
  `agent://<RECORD_TRUST_DOMAIN>/agents/operator`, and a matching `<secret>:agents` line in the keys file. The
  installer keeps that key off the static allow-list, so it admits nothing on its own; it is there so the
  map attributes the agent's token to the unit the token names. Without it the gateway refuses the
  agent's own token (`403 unit_contradicts_map`), so the installer refuses the map before it writes
  anything.
- To move an agent to a token, it must be the one agent this box enrols at present
  (`agent://<RECORD_TRUST_DOMAIN>/agents/operator`, its secret in `$STACK_DIR/agent-token.key`). vouchryx
  reads its registry from one variable, so more agents need a change to vouchryx. Until then, name a key
  that must stay in `STATIC_KEY_IDS`, and the rest of the agents keep their key on the list.
- Rolling back to the previous release: set `WITH_AGENT_TOKENS=0` and run the installer again. That
  writes `off`, clears the lists, and leaves every file in place.
- The record plane (on by default; `WITH_RECORD=0` turns it off) reads agent-event v1.0 from trailryx 1.4.0. Under 1.0 it refused
  typryx's four event types, and whether 1.4.0 seals them is not measured for this release.

The installer starts vouchryx (the delegation plane), enrols the agent
`agent://<RECORD_TRUST_DOMAIN>/agents/operator`, and writes its enrolment secret to
`$STACK_DIR/agent-token.key` (mode 0600). The secret is never printed and never
written to `.env`; only its SHA-256 digest is. The agent exchanges the secret at
vouchryx for a five-minute token bound to a DPoP key of its own, and sends
`Authorization: DPoP <token>` with a proof. The gateway and the MCP broker verify the
token offline, for their own audience, against a revocation list that fails closed.
The gateway and the MCP broker share one audience, `https://stack-single.<RECORD_TRUST_DOMAIN>`.
It is an identifier, not an address: nothing serves it, and it need not, because it is the
value the token is minted for. A consequence to know: the broker's protected-resource document
names an https URL that no server answers, so an MCP client that discovers the broker from that
document cannot reach it. The agent in this stack gets its token from vouchryx directly, so
nothing here depends on that discovery.

To get its token, the agent asks for that audience in its token request, with
`resource=https://stack-single.<RECORD_TRUST_DOMAIN>` (RFC 8707; `audience=` works too). A
request that names none is refused `audience_not_allowed`: vouchryx would otherwise fall back to
its own issuer, which this box's allow-list does not name. The DPoP proof the agent sends to the
gateway or the broker carries `ath`, the hash of the token (RFC 9449). The measured run is in
`docs/evidence/agent-token-audience/RUN.md`.

Stopping the agent is one call to vouchryx with `ban`, using `VOUCHRYX_REVOKE_KEYS`
from `.env`. Every door polls the list, so the stop reaches each of them within one
poll.

Limits, as shipped: one enrolled agent per box, the OpenAI door keeps static keys
only, and a box that gave its own keys file must add a `<secret>:broker` line itself (or set
`ADD_BROKER_KEY=1`), or run with `WITH_AGENT_TOKENS=0`. `WITH_AGENT_TOKENS=0` turns the doors off again and keeps the files.

### A second door on the OpenAI wire (opt-in, off by default)

The gateway on 4100 speaks Anthropic's wire, `POST /v1/messages`. An agent whose
SDK speaks OpenAI's, `POST /v1/chat/completions` (an OpenAI SDK, an Ollama or vLLM
client, a small agent on a router), needs a gateway in front of an upstream that
speaks that wire: tokenfuse serves one wire per process and translates nothing
between the two. `OPENAI_DOOR=1` runs that second gateway,
`tokenfuse-gateway-openai`, on port 4110:

```bash
OPENAI_DOOR=1 \
OPENAI_DOOR_UPSTREAM=https://api.openai.com/v1/chat/completions \
OPENAI_DOOR_CLIENT_KEYS_FILE=/path/door-keys.txt \
OPENAI_DOOR_IDENTITY_MAP_FILE=/path/door-identity.json \
./install.sh
```

- `OPENAI_DOOR_UPSTREAM` is the full endpoint the door forwards to, ending in
  `/chat/completions` (`https://openrouter.ai/api/v1/chat/completions`,
  `http://<host>:11434/v1/chat/completions` for an Ollama), not a base URL: http or
  https, a host and an optional port, no credentials, no query, no fragment.
- The keys file and the identity map have the formats of "Client keys and the
  identity map" above, and they are the door's own, not the gateway's. The
  installer refuses `OPENAI_DOOR=1` without an upstream, a keys file or a map,
  before it installs anything: the door hands each caller's provider key to the
  upstream, so it never opens to callers it cannot name.
- Give the door units of its own. A unit's monthly counter lives in one gateway
  process, so a unit in both maps would get its cap once on each door. The
  installer compares the two maps (python3 in a throwaway container of the
  console's image, with no network) and refuses two that declare the same unit id.

The door is the gateway's own image a second time, with every hardened setting
the gateway has: the cache off, its declassify key, the run-budget ceiling, the
agent firewall in enforce, PII in shadow, the policy plane in enforce and failing
closed, the same admin key. It is published on `${GATEWAY_BIND}:4110`, so loopback
until you widen the bind, and never wider than the gateway. It writes its own
stream, `tokenfuse-openai.ndjson` (heraldyx v0.5.0 and idryx v1.2.0 read it as
tokenfuse, so its agents reach the notifier and the identity graph), keeps its own
data directory, and reads its map from `./identity-openai`.

What an agent sends to the door, with its base URL set to
`http://<this box>:4110/v1`:

| Header | Value |
|---|---|
| `Authorization` | its own provider key, `Bearer ...`; the door passes it to the upstream |
| `x-fuse-key` | its secret from the door's keys file |
| `x-fuse-agent-id` | an id the door's map binds to that key |
| `x-fuse-run-id` | its run |

**Who pays.** The door keeps no provider key. Each call reaches the upstream with
the caller's own `Authorization`, so a metered upstream bills whoever's key the
caller sends. The run-budget ceiling and the unit caps limit what a key spends
through the door; they do not change whose account pays.

A re-run that names nothing keeps the door on, with its upstream, keys and map. A
new map restarts the door. `OPENAI_DOOR=0 ./install.sh` removes its container and
keeps its lines in `.env` for a later `OPENAI_DOOR=1`; to forget them, delete the
`OPENAI_DOOR_` lines. At the end of every run, a box with the door on is asked
what the gateway is asked: it answers on 4110 on your bind and nowhere wider,
serves the OpenAI wire, exports its events, clamps a run budget, holds its keys
and map, and refuses a call with no key and with an unknown key (401).

What the door does not do, so you can decide before you turn it on:

- **Its spend is exported on its own.** `focus-export` reads each door's traces
  into a folder of that door's, `focus/gateway-openai` beside `focus/gateway`, and
  the FinOps console reads both, so a door call is never counted twice.
- **The console shows the gateway's runs, not the door's.** It reaches one
  gateway's admin routes, the 4100 one. A run through 4110 is visible in the
  Cloud and on the bus, not in the console's runs view.
- **Counters are per gateway process.** A unit is counted by the door whose map
  declares it, which is why the two maps may not share one. A run id used on both
  doors gets a run budget on each: two budgets, not one.
- **No delegation and no closure on the door.** A hand-off proof's DPoP `htu` is
  checked against the gateway's 4100 origin, and the console closes retained
  reservations through the gateway only.
- **One box only.** stack-k8s and stack-up have no such door yet.

### The OpenAI door toward Amazon Bedrock (opt-in, off by default)

Bedrock serves the OpenAI chat-completions wire at
`https://bedrock-runtime.<region>.amazonaws.com/openai/v1/chat/completions`, with a
Bedrock API key as the bearer. `BEDROCK_DOOR=1` points the OpenAI door there, with the
key held by the door:

```bash
BEDROCK_DOOR=1 \
BEDROCK_KEY_FILE=/root/bedrock.key \
OPENAI_DOOR_CLIENT_KEYS_FILE=/path/door-keys.txt \
OPENAI_DOOR_IDENTITY_MAP_FILE=/path/door-identity.json \
./install.sh
```

- The region is `eu-central-1` unless `BEDROCK_REGION` names another; the installer
  writes the route from it, so you never type the endpoint.
- `BEDROCK_KEY_FILE` is the path of a file holding the Bedrock API key, never the key.
  The installer copies it to `upstream/bedrock/key` (mode 0400, the door's uid) and never
  prints it. An agent sends its door key and agent id, and no provider key.
- While the door forwards to Bedrock, `OPENAI_DOOR_PROVIDER=bedrock` in `.env` moves its
  trace to `traces/gateway-bedrock` and mounts `./upstream/bedrock` instead of
  `./upstream/openai`: a provider's key is never in the door while it forwards to
  another. `focus-export` writes that trace to `focus/gateway-bedrock`, and the FinOps
  console is pointed at the folder through `COSTCREW_FOCUS_DIR_BEDROCK`, read by a
  console release that carries the Bedrock folder.
- The keys file and the map are the door's own, as above. The door forwards the model
  name the caller sends; AWS lists `openai.gpt-oss-20b` and `openai.gpt-oss-120b` for
  this route. A model the gateway's price book has no row for is charged at its
  fallback price, the top of its range, until a row is added.
- `OPENAI_DOOR_UPSTREAM`, `OPENAI_KEY_FILE` or `OPENAI_DOOR=0` beside `BEDROCK_DOOR=1`
  is refused, and so is a Bedrock host given as an OpenAI upstream. A re-run that says
  nothing keeps the door on Bedrock. `BEDROCK_DOOR=0` turns the door off and forgets
  Bedrock's route; the key stays in `upstream/bedrock/key` for a later
  `BEDROCK_DOOR=1`. To move the door to another upstream instead, give
  `BEDROCK_DOOR=0 OPENAI_DOOR=1 OPENAI_DOOR_UPSTREAM=<endpoint>`.

AWS bills the account that owns the Bedrock key, for every agent's calls through the
door. The run-budget ceiling and the unit caps limit what passes through it.

### The chain verifier

Every writer on the shared events bus chains its lines (`prev_hash`) so a
rewritten line shows. Until `agent-conform watch-dir` nothing on a box ever
looked: on the 2026-09-17 appliance run one byte flipped on a sealed line of the
bus was seen by nothing. The `agent-conform` service now re-verifies every
stream every five minutes, and for a break it has not announced it appends one
`chain_broken` event (high) to its own stream, `agent-conform.ndjson`, which the
notifier already reads. A stream with no chain at all is reported once as low
(`chain_unchained`), never as a break.

It runs as its own account, outside the group every plane writes the bus in, so
it can read every stream and write exactly one file, the one the installer made
for it; it cannot append to another plane's stream or create a file there. Its
memory of what it already announced is on a volume of its own, so clearing the
bus does not re-send old alerts. If it cannot do its job (an unreadable bus) it
exits and compose restarts it, which is how a verifier that is not verifying
shows.

What it does not do: it cannot tell a forged but well-chained line from a real
one, it does not see truncation from the end of a file, and what the notifier
mails for a `chain_broken` today is neutral (the agent, "an event this build
has no description for", the kind `prev_hash_mismatch`): it does not name the
stream or the line, which are in `agent-conform.ndjson` and in the verifier's
own log (`docker compose logs agent-conform`).

"Not published" is not a firewall rule that might be misread: those services
have no host port at all, so nothing outside this machine can address them.

### The one service that does not start

`scopyx`, the web-egress enforcement point, is behind a compose profile:

```bash
docker compose --profile egress up -d scopyx
```

`WITH_EGRESS=1 ./install.sh` pulls the scopyx image during the install and grants the
operator agent its web tools (see "An agent's tool call waits for a person"); starting it is
still the command above. The same command starts the MCP broker, which is in both egress
profiles as well as the typed one.

#### How an agent reads the web: through the broker

An agent does not call scopyx. It calls tokenfuse's MCP broker, which holds scopyx's key, and
that is what lets the broker label the run from the fetch it saw (tokenfuse 1.21.0, invariant
143) instead of from a tool name the agent reported. A run that has read the web carries the
`web` label, and the firewall judges what it does next with it.

`install.sh` writes one scopyx key per agent: this box enrols one, `agent://<trust domain>/agents/operator`,
so its key is `scopyx_key_operator` in the broker's vault (`TOKENFUSE_MCP_SECRETS` in `.env`), usable
only by that agent and only for `browse` and `fetch_url` (`TOKENFUSE_MCP_SECRET_SCOPES`), and the same
key is in scopyx's list as `<key>=<agent>` (`SCOPYX_KEYS`). The agent never holds the key, only the
handle. A re-run keeps the key.

A call, from a container on `agent-stack_agents` (the broker is `http://tokenfuse-mcp-broker:4200/mcp`
there, and on `GATEWAY_BIND` port 4200 from the host):

```
POST /mcp
Authorization: DPoP <the agent's token>        (and the DPoP proof, as for any call to the broker)
X-Fuse-Mcp-Upstream: scopyx
X-Fuse-Agent-Id: agent://<trust domain>/agents/operator
x-fuse-run-id: <the run this fetch belongs to>

{"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {
  "name": "fetch_url",
  "arguments": {"url": "https://example.com"},
  "_meta": {"scopyx/key": "{{secret:scopyx_key_operator}}"}
}}
```

- `X-Fuse-Mcp-Upstream: scopyx` picks the upstream. Always send it for the web: since 1.25.0 a call that names none goes to the typed plane (`typryx`), and before that it went to scopyx.
- `x-fuse-run-id` is required for scopyx: taint belongs to a run, and the broker refuses a call to a
  classified upstream that names none, before anything is forwarded. Use the id of the run whose
  model calls go through the gateway, so the label lands on the run that is judged.
- `params._meta["scopyx/key"]` holds the handle; the broker replaces it with the key on the last hop and
  scopyx removes it at its door.
- An answer whose label the gateway did not take is withheld.
- A page over 1 MiB (`SCOPYX_MAX_BYTES`) arrives cut and marked as cut, and a screenshot over it is refused with its size.
  The broker works on 8 calls at once: one more gets `-32011`, was not sent, and can be repeated after a second.

**Needs agent tokens.** The broker reports the fetch to the gateway with its own client key, which
exists only while agent tokens are on, the default. `WITH_EGRESS` or `WITH_BROWSER` with
`WITH_AGENT_TOKENS=0` is refused before anything is installed.

**Upgrading a box that ran scopyx before.** scopyx and the browser are no longer on `agents`, so an agent
that called `http://scopyx:4300` directly can no longer reach it, on purpose. The next `./install.sh` run
adds the key and starts the broker beside the running scopyx; an agent changes its address to the broker's
and sends the call above.

Everything else here governs what your agents do to your own planes. This one
governs what they do to the **outside**, which means that once it runs, agents
on this box can reach the public web on 80 and 443 through it. That is the
widest grant this stack has, and an installer that switched it on without asking
would have made the one decision an operator most needs to have made themselves.

`install.sh` has already put a credential and a per-hour cap in `.env`, so
turning it on is the flag above and nothing else. Every fetch through it is
decided by `wardryx` before anything leaves, every redirect hop is decided
again, and both the fetch and any refusal are written to a chained journal on
its **own** volume, never the shared event log.

Without the credential it refuses to start rather than running open, and that is
deliberate: a wide bind with no credential is an unauthenticated fetch proxy,
and anything that reached it could fetch under your egress allowance and with
your name on the record.

#### If your agents need pages that assemble themselves

The default fetcher runs no JavaScript, so a page built in the browser arrives
as the shell that builds it. There is a second profile with a real browser:

```bash
WITH_BROWSER=1 ./install.sh        # pulls the chromium image, once
docker compose --profile egress-browser up -d scopyx-browser
```

**Use one profile or the other, never both.** They answer to the same name on
the compose network, and running both would give the gateway two services
called `scopyx` and no way to say which one it reached.

It costs about **1 GB** of disk against **15 MB**, which is why it is a
separate profile rather than a variable. The transfer is 267 MB against 3.5 MB,
because this box pulls both. Everything else is identical: the same policy
plane, the same journal on the same volume, the same cap.

It is also the only backend that decides the other requests a page makes, and
there are more of them than the phrase suggests: measured on a real node on
2026-08-10, a Wikipedia article made 40, `bbc.com/news` 113, a GitHub
repository page 144 and `nytimes.com` 343, every one of them decided.
The browser is launched with no route to the network except a proxy scopyx
owns, and that proxy refuses any destination your policy did not allow.

**About the sandbox**, because it will come up. Chromium's renderer sandbox
needs kernel features a container does not give it by default, and it refuses
to start rather than quietly running without one. This profile keeps Chrome's
sandbox and the container's syscall filter, both: `seccomp/chromium-v1.json` is
Docker's default profile plus the three calls the sandbox makes, and each was
measured by taking it out.

| Added to Docker's default | Chrome uses it to | Taken out, the browser says |
|---|---|---|
| `chroot` | move into an empty directory | `Check failed: sys_chroot` |
| `clone`, with a user, pid and net namespace and no other | start its zygote | `No usable sandbox` (no `clone` rule, or the pid or net flag out: the browser closes) |
| `unshare`, of a user namespace and nothing else | move a process to a new user namespace | `No usable sandbox` |

A mount, cgroup, uts or ipc namespace stays refused, and so do `mount`, `setns`
and everything else the default refuses a container with no capabilities. With
Chrome's sandbox off, an exploit in a hostile page runs as the container's user
and can open sockets directly, and that is egress that never passes the proxy
and never reaches the record, which is why this file keeps it. If your policy is
the other way round, add `SCOPYX_CHROMIUM_NO_SANDBOX: "1"` to this service in
your `compose.override.yaml`.

A box with something other than the supported hosts, where the installer reports
that no AppArmor line gives the sandbox a user namespace, has that same choice,
or the sysctl that withholds the namespace.

The profile's name carries a version because Compose hashes the line that names
the file and never the file: `chromium-v2.json` is how a change reaches a
running browser, and `scripts/containers-carry-the-baseline.sh` fails on a change
under the old name.
The console is on loopback because it arrives over your own tunnel:

```bash
ssh -L 17420:127.0.0.1:7420 root@<your box>
open http://localhost:17420
```
