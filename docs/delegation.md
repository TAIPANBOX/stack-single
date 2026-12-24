# Delegation

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## Delegation: a proved chain instead of a claimed one

Off unless you ask for it, like the egress plane above.

```bash
WITH_DELEGATION=1 ./install.sh
```

Without this, an agent's `on_behalf_of` is a claim the caller wrote: nothing
on this box checks it, and a policy that asks for a proven chain
(`deny_if_chain_unproven`) refuses only callers honest enough to say they did
not prove it. `vouchryx`, the delegation plane, exchanges a subject token, an
actor token and a DPoP proof for a short-lived JWT the gateway can verify,
and answers `GET /v1/revocations` so a delegation can be ended before it
expires, not only recorded.

**What turning this on buys, and what it does not.** The gateway starts
verifying the `cnf.jkt`-bound chain a token actually proves, instead of
trusting whatever `x-fuse-on-behalf-of` a caller sent. It does not mint
tokens for you, and it does not pick your identity provider: vouchryx
exchanges a subject and actor token it was handed, it does not issue the
first one.

**Enabling it needs a real trusted issuer.** `install.sh` refuses before
anything starts, naming what is missing, unless one of these is true:

- `VOUCHRYX_TRUSTED_ISSUERS` names the upstream identity provider your
  agents actually get their subject and actor tokens from, one
  `iss|aud|jwks-path` per line, the `jwks-path` a file readable inside
  `./delegation` once the run finishes. There is no safe value to invent
  here, so nothing does.

  An issuer line may end in `|unbound`. vouchryx refuses a subject token that carries
  no `cnf.jkt` (no key binding) unless its issuer's line says so. Add the suffix only for
  an identity provider whose tokens are unbound on purpose. The demo issuer's line ends in
  it, because the demo IdP's tokens are not bound to a key. A `.env` that an earlier
  release wrote with the demo line is migrated to the suffixed form on rerun, and no other
  line is touched.
- or `WITH_DELEGATION_DEMO_ISSUER=1`, a clearly-labelled, self-signed issuer
  this installer mints for you to try the wiring with. **This is never a
  production posture**: nothing verifies that a self-signed demo issuer is
  who it says it is, because nothing can, by construction.

**The signing key and the revocation key are generated once**, into
`./delegation` (the directory 0700 and the keys 0600, owned by the uid
vouchryx runs as, so no other container can enter it; the gateway reads only
the public JWKS, from `./delegation-public`), and reused on
every later run, exactly like every other credential `.env` holds. Neither
is ever printed. Revocations persist on their own volume, not the shared
`events` bus, so clearing the bus never quietly un-revokes a delegation, and
a plain `docker compose down` never loses one either.

**vouchryx is never published to the host**, the same posture as the money
and policy planes: the gateway reaches it, and polls
`GET /v1/revocations`, over the compose network only. `POST /v1/revoke`
needs `VOUCHRYX_REVOKE_KEYS` from `.env` as a bearer key and is reached the
same way, from a container on this compose network, not the host. The
console's own revoke button uses a key of its own: `install.sh` mints
`CONSOLE_REVOKE_KEY` into `.env`, compose adds it to vouchryx's
`VOUCHRYX_REVOKE_KEYS` beside the operator's key, and the console reads it from
`/opt/agent-stack/console-revoke/revoke.key` (its own uid, 0400, mounted read
only into the console alone) with `GENARYX_VOUCHRYX_URL=http://vouchryx:4310`.
Revoking from the console is an admin action behind a passkey. To replace the
console's key without touching yours, delete the `CONSOLE_REVOKE_KEY` line from
`.env` and run the installer again: it mints a new one, vouchryx is recreated with
it and the console restarted, and the old key stops working. Each install checks that vouchryx takes the
console's key (an empty request is refused for naming nobody, so nothing is
revoked) and refuses a key it does not hold.

**What this does not cover.** It verifies a chain a caller presents; it does
not decide what a proven chain is allowed to do; that is `wardryx`'s policy,
unchanged by this. It does not run the hand-off (delegate-of-a-delegate)
path or Cross App Access; both exist in vouchryx and neither is wired here.


**A restart spends a key, and the bound holds.** vouchryx keeps its working key in memory, so each start asks custody to certify a new one. Custody keeps at most four certified keys of that name live, each for up to 72 hours and ten minutes. From keyryx v0.1.4, pinned since 1.7.1, a new key at that bound retires vouchryx's oldest once the next key has been signing for the name's overlap, ten minutes here, so no token the old key signed is still alive. A retired key leaves the key set at once, reads `retired` in custody's `GET /v1/keys`, and is not revoked. Starts closer together than that are refused at first, as before: vouchryx has no key until the pause has passed and its next request, every five minutes, so the installer's `vouchryx holds a certified key` can fail on a burst of restarts, and a token request gets `no_certified_signing_key` meanwhile. Callers on a static key are not touched. On 1.7.0 and earlier the fifth start inside 72 hours and ten minutes got no key until the oldest aged out. What restarts it besides its own recreate depends on your Compose: only `init-volumes` and `keyryx` sit above vouchryx, and on a Compose below 2.35 a change to either one restarts vouchryx too, because Compose takes everything below a recreated service with it in that `up`. On 2.35 and later it does not, because nothing in `compose.yaml` asks for `restart: true`. `docker compose version` tells you which box you have.

### This site's issuer, and a peer site

vouchryx puts its issuer on every token it mints and checks every DPoP proof's `htu`
against it, and the gateway, the MCP broker and wardryx trust exactly that issuer
(CLAUDE.md invariant 88). On one box the default, `http://vouchryx:4310`, is the name
its own clients reach it at, and it is what every site starts with. A site that works
with another site needs an issuer of its own:

```bash
VOUCHRYX_ISSUER=https://vouchryx.forge.example ./install.sh
VOUCHRYX_ISSUER=https://vouchryx.forge.example \
  VOUCHRYX_PEER_AUDIENCE=https://vouchryx.cloud.example ./install.sh
```

- `VOUCHRYX_ISSUER` goes into `.env`, and the installer writes the gateway's and
  wardryx's issuer from it on every run; it is never typed twice. Before anything
  starts, each install compares the doors' issuer in `.env` with vouchryx's and stops on
  a difference, naming the door.
- The issuer is also the address every client signs its proof for
  (`<issuer>/v1/token`), so name one your clients reach vouchryx at. A moved issuer is
  said at the end of the run: tokens minted under the old one are refused by the doors
  from their next start.
- `VOUCHRYX_PEER_AUDIENCE` is the peer site's issuer exactly. It lets an agent here ask
  this site's vouchryx for a token addressed to the peer (its peer exchange); the peer
  takes it only when it lists this site's issuer as a `|peer` issuer and binds the agent
  to it. It needs agent tokens on and an issuer of this site's own, not the default and
  not the peer's; otherwise the installer refuses before touching the box.
  `VOUCHRYX_PEER_AUDIENCE=none` forgets it.

**Taking a peer site's agents** (CLAUDE.md invariant 91). The same settings and rules as
the cluster launcher (stack-k8s), so either launcher can be either end, and one small
cloud machine can be the hub two sites both name:

```bash
VOUCHRYX_ISSUER=https://vouchryx.cloud.example \
  VOUCHRYX_PEER_ISSUER=https://vouchryx.forge.example \
  VOUCHRYX_PEER_JWKS_FILE=/root/forge.jwks.json \
  VOUCHRYX_PEER_AGENTS='agent://peer.cloud.example/forge-bot=agent://forge.example/agents/operator' \
  VOUCHRYX_PEER_BUDGET_USD=25 \
  ./install.sh
```

- `VOUCHRYX_PEER_ISSUER` is the peer site's own `VOUCHRYX_ISSUER`, and
  `VOUCHRYX_PEER_JWKS_FILE` the public key set it signs with (its
  `/.well-known/jwks.json`). They come together, with an issuer of this site's own. The
  peer's issuer is a lower-case host with a plain path and no trailing slash, `%` or `+`.
  Every key in the set carries a `kty` and a `kid`, and no private member. The installer
  copies the key set to `delegation/peer.jwks.json` and writes vouchryx's workload line
  `<peer>|<this issuer>|/etc/vouchryx/peer.jwks.json|peer` (vouchryx invariant 34: a
  peer's agent token is taken only bound to its key, short-lived and once). The peer's
  issuer also becomes an audience agents here may ask for, so the two sites name each
  other; `VOUCHRYX_PEER_AUDIENCE=none` beside a peer is refused.
- `VOUCHRYX_PEER_AGENTS` is a comma-separated list of `<local id>=<peer subject>`, all in
  lower case (vouchryx enrols no agent id with an upper-case letter). The subject is the
  `sub` of the peer's agent token (a forge agent's is `agent://<forge trust domain>/agents/<name>`);
  the local id is the agent's name here, `agent://peer.<this trust domain>/<name>`, in
  unit `peer`, org `local` (the cluster launcher's org is `stack`), apart from this site's
  own agents. Only an agent named here is taken; vouchryx binds it to the peer's issuer
  and its subject, never to a key enrolled here. With peer agents, keep
  `RECORD_TRUST_DOMAIN` in `.env`: a later run reads the namespace from it.
- The peer's agents spend through this site's gateway in unit `peer`, and a unit with no
  budget is attribution only, so peer agents need a monthly budget for it:
  `VOUCHRYX_PEER_BUDGET_USD` on a box whose identity map the installer mints, or unit
  `peer` with a `budget_usd_month` in your own map (`IDENTITY_MAP_FILE`).
- The registry then lives in a file, `delegation/agents` (root, 0444, read only in
  vouchryx through `VOUCHRYX_AGENTS_FILE`): this site's own agent first, one peer agent
  per line after it. A refusal names the setting and the rule, never the value.
- Before the files replace the ones the running vouchryx reads, vouchryx's own pinned
  image reads them in a throwaway container with no network, and the run stops with its
  reason if it would not start on them. After `up` the install makes vouchryx read its
  files again, and the install and `./install.sh status` ask vouchryx itself whether it
  takes them: the running container must name the files `.env` names, and the image it
  runs, started once over the live files with no network, must enrol exactly the agents
  file's lines. A file it refuses, or another count of agents, fails the check. vouchryx
  keeps the registry it holds when a file it reads again is refused, so this is what
  tells a removed agent is really gone. No log is read, so a rotated or emptied log
  changes nothing.
- `.env` and the peer's files change together, and only once vouchryx's image took the
  staged files; `.env` records the key set copy's digest (`VOUCHRYX_PEER_JWKS_SHA256`), so
  a copy that is not the one written with the peer is refused, never read as its keys.
- Every setting is kept in `.env` (the key set in `delegation/`) until it is changed. A
  key set rotated with the same peer named and no agents keeps the kept agents;
  `VOUCHRYX_PEER_AGENTS=none` empties the list, and another peer needs its own list.
  `VOUCHRYX_PEER_ISSUER=none` takes the peer, its agents, its budget and both files away.
- `./install.sh status` reads the workload line, the registry file and the key set back,
  says why under a FAIL, and stops on anything vouchryx would refuse or this installer
  did not write (a line binding another issuer, a file others can write, a peer that is
  also a trusted issuer).
- **The peer's revocations** (vouchryx 1.0, CLAUDE.md invariant 94). vouchryx 1.0 refuses a
  peer workload issuer with no `VOUCHRYX_PEER_REVOCATIONS` line, so the installer always
  writes one. With `VOUCHRYX_PEER_REVOCATIONS_URL=https://<peer>/v1/revocations.jws` (the
  peer's signed list, which a peer on vouchryx 1.0 serves) it writes
  `<peer>|/var/lib/vouchryx-peer/revocations.jws` and starts `vouchryx-peer-sync`, a keyless
  carrier in profile `peer-sync`: it fetches the list every 3 seconds and writes it by rename
  into a volume vouchryx reads read only. The carrier is the one part of the delegation plane
  on the network with a route out, holds no key and verifies nothing; vouchryx checks the
  signature with the peer's key set, the issuer and the signed moment, refuses the peer's
  exchanges when the list is older than a minute or was never read (never this site's own
  agents), and revokes here the local agent a revoked peer subject is bound to. With no address
  the line is `<peer>|unread` and the peer's revocations are not read, as before: give the
  address once both sites run vouchryx 1.0. The address is kept in `.env`;
  `VOUCHRYX_PEER_REVOCATIONS_URL=none` takes the carrier away. When the peer rotates its key,
  give the peer and the new key set again.
- vouchryx 1.0 also keeps an append-only journal of every revoke, ban, lift and removal at
  `/var/lib/vouchryx/audit.ndjson` (`VOUCHRYX_AUDIT_PATH`), on its private volume beside the
  revocation store and not on the bus, so clearing the bus never touches it.
  The doors read the revocation list every 3 seconds (tokenfuse and wardryx), so a revoked
  token is refused within about that time plus vouchryx's own list refresh.
