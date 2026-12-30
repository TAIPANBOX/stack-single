# CostCrew, the optional FinOps console

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## The FinOps console (CostCrew), optional

Off, and nothing here turns it on for you. `install.sh` does not know it exists:
no flag, no profile, no line. A box that never enables it runs exactly what it
ran without it, and `scripts/finops-is-opt-in.sh` holds that. To turn it on,
once, on a box that is already installed:

```bash
cd /opt/agent-stack
docker compose --profile finops up -d costcrew
```

That pulls one image, `ghcr.io/taipanbox/costcrew:v0.15.0`, and starts it beside
a small one-shot that prepares its volume. It is the FinOps console: cloud and
AI spend, a crew of agents that triages it, and a person who reviews what the
crew wrote.

**Before it starts, it wants a name.** The console writes an Agent Passport for
each of its agents, and a passport needs an owner, so it refuses to start
without one and says so in its log. The owner is `COSTCREW_OWNER` in `.env`,
and if that is not set, the address your alerts go to (`ALERT_TO`). Set one
before the command above, or the container will restart and complain. Its
agents also mint their ids under `RECORD_TRUST_DOMAIN`, the same value the
record plane takes (see "The record" above), so that the seal accepts what the
console reports instead of counting it foreign.

**Reaching it.** The console is on `127.0.0.1:8321` of the box and nowhere else.
It is not behind the tunnel and not behind Caddy, which serves one site, the
main console. Reach it the way you reach that one before a tunnel exists:

```bash
ssh -L 8321:127.0.0.1:8321 root@<your box>
open http://localhost:8321
```

Give yourself a password first, from the box, before you open it:

```bash
docker compose --profile finops exec costcrew /usr/local/bin/costcrew \
  -data /var/lib/costcrew -set-password ops:<a real password>
```

The password is visible in your shell history and in the process list for as
long as that command runs. The first start also fills the console with a
generated estate so there is something to look at; it is not a bill of yours,
and the first export that holds a real call replaces it (below).
It answers `/healthz` with 200 and no redirect; from the compose network that
is `docker run --rm --network agent-stack_core busybox:1.36@sha256:73aaf090f3d85aa34ee199857f03fa3a95c8ede2ffd4cc2cdb5b94e566b11662 wget -q -O - http://costcrew:8321/healthz`.

**What it does here.** Its events go to the shared bus as `costcrew.ndjson`, so
the notifier can mail about them and the chain verifier checks them. It runs as
a user of its own that can write that one file on the bus and nothing else
there, with a read-only root filesystem, a 128 MB temporary directory in
memory at `/tmp` (SQLite needs one to compact its database), and no
capabilities.

**The money it reads.** The console is given the gateway's spend, not only the
generated estate: `focus-export` writes each door's calls as a FOCUS CSV, one folder
per door in the `focus` volume (`focus/gateway`, `focus/gateway-openai`), every 15
minutes (`FOCUS_EXPORT_INTERVAL` in `.env`, in seconds), and the console mounts that
volume read only and reads both folders at start and every 15 minutes after
(`-focus-dir`, `-focus-dir-openai`). A door that has served nothing yet stays empty,
which the console reads as nothing to import. The first read that brings real
spend replaces the generated estate (`-focus-replace-generated`): the demo board,
its tasks, sprints, anomalies and forecasts go with it, so a box that has served agents shows their spend by agent on
the AI pages, and one that has not still shows the demo data. The console runs as a user outside the bus group, so it reads the
folders through their "other" bits (0755, files 0644); it can change nothing in
them.

**Cost per outcome needs a success label.** The console divides what every run with an outcome cost by the runs that succeeded. Nothing this launcher starts sets one (the crew's runner sends no `x-fuse-outcome`), so on real spend the figure is refused, with the reason, until your own agents send `x-fuse-outcome: case_resolved`, or you list the labels they do send under **Outcomes that count as a successful run** on the TokenFuse FOCUS export connector.

**What it does not do.** The console cannot spend: no gateway is wired to it, and
it makes no model call of its own. The crew's model calls belong to the runner,
described next. The notifier does not read its passports, so an alert about one of
its agents names the agent and not the person who answers for it.

**The crew's runner, and its ceiling (CLAUDE.md invariant 60).** The runner is
`costcrew-run`, a one-shot in profile `crew`. Nothing starts it: not the install, not
`up`, and not the console. A person starts it, once per run:

```sh
cd /opt/agent-stack
docker compose --profile finops --profile crew run --rm costcrew-run
```

Its runs are recorded in the costcrew store the console reads, not on the bus: the bus
stream `costcrew.ndjson` has one writer, the console, and a second would fork its chain. It
runs only the work the console's cadence has marked due. With the cadence switch
off (the console's `/cadence` page) it exits 2 and touches nothing, so turn cadence on
there first. To run the crew on a timer, put that command in this box's own cron, after
you have turned cadence on. Its model calls go through `tokenfuse-gateway` with the
crew's own client key, `GATEWAY_COSTCREW_KEY` in `.env`, which install.sh mints and
binds to `agent://<your trust domain>/costcrew/*`. The runner holds no provider key and
has no route out except through the gateway.

**The ceiling.** `COSTCREW_CEILING` in `.env` is the most one run may spend, in US
dollars: a decimal with at most two places, such as `25.00`. It is validated before
anything is installed, and an unset value is `0`, which spends nothing. The runner
also refuses above the console's own cadence ceiling, and the smaller of the two
applies. To allow spending: set `COSTCREW_CEILING`, run `./install.sh` again so the
client key is minted and the gateway reads it, set the cadence ceiling at `/cadence`,
then turn cadence on there. Each step is yours. A box given its own client keys file
carries the crew's key there as a `<secret>:costcrew` line, and the installer puts that id on
the gateway's static list.

**Moving to a newer console.** The pin is `ghcr.io/taipanbox/costcrew:v0.15.0`.
On a box that already ran an earlier pin, the same `up -d costcrew` picks it
up. From v0.15.0 each measure says meets, misses or no verdict, with the reason, wherever it shows: "below" reads "misses" and "no numeric target" reads "no verdict", with the figures as they were. v0.14.0 adds a page for each run with its cost by component: the model's share comes from the gateway's export, and the cloud share once a cloud bill connector has `agent_tag` and `component_map` set and its files are imported again. It also reads a FOCUS 1.5 file, which `focus-export` here does not write, so nothing changes in what the box hands it. From v0.13.0 cost per outcome counts successful runs instead of tagged calls, so it reads differently on the same data, and the store gains a few columns at start. From v0.8.0 every analyst's id is `agent://<host>/costcrew/<name>`. This launcher
binds no analyst id to a gateway key, an identity map or a policy, so nothing here
needs rebinding. From v0.9.0 the stack events file is mode 0640, readable by its
group, which the launcher's own layout already gives it. From v0.5.0, the release adds two nullable columns to `drivers` at start (rows
written before it read NULL, and no data is rewritten) and a new decision class,
`driver.announced`, which only the owner's answer applies. From v0.4.0, little changes
for this launcher: the console adds a few
columns to its database at start and rewrites no data, no console flag was
added or removed, and the crew runner (not started here) gained
`-local-parallel`. If you import TokenFuse exports into it, import the gateway
folder once after the upgrade: a store that already holds two exports of the
same trace counts those calls twice until its next import, which keeps each
call once. Several pages now say what is so (what a model is sent, whether a
refused plan request was paid for, which business unit a customer unit is
charged under); the console's release notes list them.

Coming from v0.3.0, four more things change, from v0.4.0. Everybody signs in again once, because sessions
are now stored hashed and the old ones are ended at the first start. The
console's database (with its `-wal` and `-shm`) and its journal become 0600;
the volume's directory keeps the 0750 the one-shot gave it, and
`costcrew.ndjson` on the bus stays 0644 so the chain verifier can still read
it. A request body over 1 MiB is refused with 413. The image now carries five
binaries (`costcrew-usage` is new); none of the new flags is required and none
is passed here. If you later wire it to a gateway, give every analyst an owner
first: behind a gateway, an analyst with no owner is refused before the call.
The first start after the upgrade also compacts the database so the old
session tokens leave the file, which needs that temporary directory. With a
`compose.yaml` older than the one that added it, the console instead logs one
warning that the database could not be vacuumed: the old session rows are gone
from the table, but their bytes may remain in the file's free space.

Turn it off with `docker compose --profile finops stop costcrew`. Its data stays
in the `costcrewdata` volume until you remove that volume yourself.
