# Key custody and the witness

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## Key custody and the witness (Keyryx)

Two containers run one binary, `keyryx`, as two processes that do not share a uid,
a volume or a root key:

- **`keyryx`** (custody) holds the private keys that sign things the box must be able
  to prove later. Today that is the key that signs wardryx's approval tokens, which
  is what a human approval is checked against. It is never on a request path: it is
  called when an approval is granted, not for every call an agent makes.
- **`keyryx-witness`** reads the event record and countersigns what it saw. It mounts
  the bus read only and never writes it. Its findings go to `keyryx.ndjson` on a volume
  of their own, `keyryxalerts`, which heraldyx and the console mount read only. The
  directory is root's and only the file is the witness's, so the witness can append to
  its findings but cannot put another file beside them. Its log
  and keys stay on `keyryxwitness`, which nothing else mounts. It has no network, so
  nothing can call it and it can call nothing.

The two root keys are files that `install.sh` writes once, 32 random bytes each, mode
0400, owned by the one process that reads them: `keyryx/root.key` for custody and
`keyryx/witness-root.key` for the witness. The installer never rewrites one and never
deletes one, because a replaced root key orphans every private key wrapped under it.
Neither key is in `.env`. Back up the `keyryx` directory with the rest of the box.

Each producer of the record now runs under its own uid, so one plane cannot rewrite
another plane's stream. Every stream in the shared event volume is owned by the one
plane that writes it and is mode 0640: the gateway, the control plane, the MCP broker,
the OpenAI door, wardryx, typryx, vouchryx, the console (which journals every command
it runs, a person's grant of a held call among them, and refuses one it cannot journal),
and the chain verifier (which reads the streams through the bus group and writes only
its own). The bus directory belongs to root and nothing but the setup script creates a
file in it. A checkpoint file per
producer is created alongside, empty until a producer signs one.

What is wired now, and what is not:

- **wardryx** (image pin `v2.10.1`) signs approval tokens through keyryx, over its
  own socket. A v2 token, signed with the shared secret, is accepted only until
  `WARDRYX_APPROVAL_V2_UNTIL`. That variable is unset here, so a v2 token is refused from
  the switch. On a box with no token in flight that is correct.
- **vouchryx** signs its delegation tokens with a working key that keyryx certifies.
  The switch is `VOUCHRYX_SIGNER`, `keyryx` by default (CLAUDE.md invariant 58). Writing
  `VOUCHRYX_SIGNER=file` in `.env` keeps the file key, and the next run removes the keyryx
  lines. The installer writes the three keyryx lines and takes the root pin, the kids of
  keyryx's delegation root, from keyryx on this box before vouchryx first starts. It keeps
  the pin in `.env` as `VOUCHRYX_KEYRYX_ROOT_PIN` and never refreshes it: a rotated root
  stops vouchryx at its start, and the variable's name is in the log. Trusting this box's
  keyryx at that first start is the first-use trust keyryx's witness also takes. Pinning
  the root from a copy the operator fetched is the stricter way, and it is not built here.
  The pin is read from keyryx's key set for its delegation root, `/v1/jwks/keyryx.delegation-root`,
  over the compose network's `core` network. No host port publishes keyryx. The consumer socket is
  vouchryx's own way in for signing, and the pin read does not use it.
- **Re-pinning keyryx's delegation root, on purpose.** The pin is kept, never refreshed. A changed
  root stops vouchryx at its next start, and the start message names `VOUCHRYX_KEYRYX_ROOT_PIN`.
  A root is rotated on the box with keyryx's own command line (see "Rotating and revoking a Keyryx
  key" below), and nothing re-pins it for you. To move the pin to a root that keyryx now serves, after
  you have confirmed that root out of band (the pin is the trust root, and the run trusts the keyryx
  that answers it):
  1. `cd /opt/agent-stack`, then delete the pin line: `sudo sed -i '/^VOUCHRYX_KEYRYX_ROOT_PIN=/d' .env`
  2. `sudo ./install.sh` as before. The run takes the pin from the keyryx that is serving now,
     checks its shape, writes it back, and recreates vouchryx with it. A run that finds a pin
     already there leaves it alone.
- **the tokenfuse gateway and the MCP broker** poll vouchryx's key set
  (`TOKENFUSE_DELEGATION_JWKS_URL`). vouchryx's working key under keyryx is renewed at half
  its 72 hours, and a door that read a file once would refuse every token signed after the
  first renewal. `VOUCHRYX_SIGNER=file` goes back to the file, and tokenfuse takes one or the
  other, never both.
- **Restarting vouchryx costs two minutes of new tokens.** Its working key lives in memory, so a
  restart asks keyryx for a new one while the old one is still valid, and keyryx starts the new
  key `KEYRYX_PUBLISH_AHEAD` later, so every verifier holds it first. Compose sets 2 minutes: the
  default of 15 is for verifiers far away. Tokens already issued keep working; a new one is
  refused with 503 `no_certified_signing_key` until then, and the installer's checks wait for it.
- **trailryx's seal** signs each sealed root through keyryx, with a credential keyryx holds
  only as a digest. See "The record plane" below.
- **checkpoints** are not written yet: no producer signs one. The witness checks each
  stream against the bytes it saw before, and it reads the checkpoints once a producer
  has written some. heraldyx 0.10.0 can check checkpoints against the key statements
  custody publishes, and that gate stays off here for the same reason: there is nothing
  for it to check yet.
- **the witness's findings are mailed** by heraldyx (pin `v0.10.1`; v0.8.0 is the first release
  that renders the keyryx source), at `ALERT_MIN_SEVERITY`, `high` by default; the
  medium ones go in the digest. heraldyx reads them through a read-only mount.
- **the console shows them** as incidents: the console reads `GENARYX_EVENTS_EXTRA`,
  which compose.yaml sets. Its Keys tab shows what custody holds, read only.

### Rotating and revoking a Keyryx key

keyryx (pin `v0.2.3`) rotates and revokes only on its admin socket, inside custody's data
directory, for root and custody's own uid. There is no network admin key: keyryx refuses to
start if `KEYRYX_ADMIN_KEYS` holds anything, and this launcher never sets it (CLAUDE.md
invariant 86). On the box:

```sh
cd /opt/agent-stack
sudo docker compose exec keyryx keyryx admin rotate wardryx-approval
sudo docker compose exec keyryx keyryx admin revoke <kid>
```

`docker compose exec` runs as custody's own uid, which the socket serves. A refusal prints
only its status; the reason is in `docker compose logs keyryx`. Key names and kids are in the
console's Keys tab, or in `GET /v1/keys` from a container on the `core` network.

Each change is announced on the bus, in custody's own stream `keyryx-custody.ndjson`:
`key_rotated` (info) and `key_revoked` (high). heraldyx reads it, so a revocation is mailed
at the default `ALERT_MIN_SEVERITY` of `high` and a rotation goes in the digest. Two names
are pinned by this box and need a re-pin after a rotation: `keyryx.delegation-root`
(vouchryx's `VOUCHRYX_KEYRYX_ROOT_PIN`, the steps above) and `trailryx-root` (the record
seal's `TRAILRYX_KEYRYX_KID`, see "The record plane"). Rotate either only when you mean to
re-pin it. The record plane (trailryx 1.8.0) does not seal custody's two event types, so
they are mailed and not in the record; the console shows custody's state in its Keys tab, not
the events themselves.
- **a box installed before this release** keeps its old `alerts.ndjson` on the
  witness's state volume. Nothing reads it, and nothing deletes it.

Migration, for a box that already runs: the streams change owner and mode the first
time `install.sh` runs, and the planes change uid when their containers are
recreated. Run `./install.sh` (not only `docker compose up`), or `docker compose up`
stops at the missing root key file and names it. The `WARDRYX_APPROVAL_SECRET` and the
old `signing.pem` are left in place and unused. Nothing is deleted.
