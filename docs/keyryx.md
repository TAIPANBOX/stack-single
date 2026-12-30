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

- **wardryx** (image pin `v2.11.0`) signs approval tokens through keyryx, over its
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
- **The pin of keyryx's delegation root moves with the root.** `./install.sh keys rotate
  keyryx.delegation-root` rotates both halves and moves the pin (see "Rotating and revoking a
  Keyryx key" below). An install never refreshes a pin: a root changed any other way stops
  vouchryx at its next start, and the start message names `VOUCHRYX_KEYRYX_ROOT_PIN`.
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
- **the witness's findings are mailed** by heraldyx (pin `v0.11.0`; v0.8.0 is the first release
  that renders the keyryx source), at `ALERT_MIN_SEVERITY`, `high` by default; the
  medium ones go in the digest. heraldyx reads them through a read-only mount.
- **the console shows them** as incidents: the console reads `GENARYX_EVENTS_EXTRA`,
  which compose.yaml sets. Its Keys tab shows what custody holds, read only.

### Rotating and revoking a Keyryx key

```sh
sudo ./install.sh keys list
sudo ./install.sh keys rotate trailryx-root --why 'the yearly change'
sudo ./install.sh keys revoke <kid> --why 'a copy of the volume was lost'
sudo ./install.sh keys resume
```

`keys list` shows every key custody holds, with its kid, its state and since when; whether each pin
in `.env` is what it should be, `agree` or `differ` (the key that signs; for the witness every key custody still
publishes for the root, because that is what it compares); custody's last announcements; and a change
that is not finished. It changes nothing.

`keys rotate` takes `wardryx-approval`, `trailryx-root` or `keyryx.delegation-root`. It asks custody for
a new key, waits until that key signs (custody publishes it 2 minutes before), moves the pins, recreates
or restarts the planes that hold the key, checks each, and waits until the witness's signed head covers
custody's announcement. It takes 2 to 5 minutes, and a revocation 1 to 3. The old key stays published, so what it signed is still checked.
vouchryx's own keys are not rotated by hand: it asks for a new one every 36 hours.

`keys revoke` takes a kid from the list, of a key that signs, waits or is retired. The key leaves every set
at once and what it signed is refused. If it was the one that signs, custody has another at once and the pins
move to it. wardryx and the tokenfuse doors restart where they hold the set, which costs their callers a
few seconds. The root has two halves, ES384 and ML-DSA-65 (`mldsa65:...`), and either
is revoked by its kid (keyryx 0.2.4). To replace the other one too, rotate the root. Both commands take a reason, which goes in the journal.

| What a change costs while it runs | |
|---|---|
| `wardryx-approval` | wardryx restarts: agent calls are refused for a few seconds |
| `trailryx-root` | nothing: a root sealed in those seconds waits and is signed on the next pass |
| `keyryx.delegation-root`, a key of `vouchryx` | vouchryx issues no new token for about 2 minutes; tokens already issued keep working, except those the revoked key signed |

**If it stops half way**, run `sudo ./install.sh keys resume`. It reads what custody, `.env` and the
containers say now and does what is left. A lost connection, a reboot, a full disk and a plane that does not
come back all end there. An install and `status` name a change that is open. Until then another rotation is refused and a revocation is not. While a change is
running, a second one and an install are refused; a revocation that is refused for this says how to take the key
away at custody at once. The journal is `.keys-history` in the stack's directory. A line there that cannot be
read stops the commands and is named with its number: correct it or take it out by hand.

**If custody never announces a rotation** (it answered 503, say, because its disk was full), the command asks again
while the new key waits. When that does not help, the box still moves to the new key, and the change is closed as
`unannounced` with an error: there is no event for the witness to cover. Rotate again once custody is well.

**If wardryx does not load `policy.yaml`**, a rotation of `wardryx-approval` is refused before it starts. A revocation goes on:
wardryx is left running, because it would not come back, and reads its keys again every minute. The command
waits for that read and then says that the key is no longer accepted, or, when the reads fail, that it still is
and how to stop wardryx.

**If custody serves a key of the root nobody here made**, the command names it and moves no pin. It compares what
custody serves with the witness's pin before a change, and with what the change explains after it. Take the key away with
`./install.sh keys revoke <kid>`, then resume. The first change of the root has no pin to compare with: it
shows the set and pins it on trust, so read that list. If you changed the root yourself with keyryx's own command, take the line
`KEYRYX_WITNESS_DELEGATION_ROOT_PIN` out of `.env`, and the next change starts from a first pin again.

**If Docker does not answer**, nothing is taken as done. The command waits, then stops with the change open.

**New roots.** When a root key or a copy of `keyryx/` got out, changing the keys is not enough, because the root opens
all of them. `./install.sh keys rekey --why '...'` starts custody and the witness from new roots
([after-a-compromise.md](after-a-compromise.md)).

**By hand.** keyryx (pin `v0.2.4`) rotates and revokes only on its admin socket, inside custody's data
directory, for root and custody's own uid. There is no network admin key: keyryx refuses to
start if `KEYRYX_ADMIN_KEYS` holds anything, and this launcher never sets it (CLAUDE.md
invariant 86). The commands above use the same socket, and so can you:

```sh
cd /opt/agent-stack
sudo docker compose exec keyryx keyryx admin rotate wardryx-approval
sudo docker compose exec keyryx keyryx admin revoke <kid>
```

This changes the key and nothing else on the box. Afterwards `keys revoke` with the same kid does
the rest of a revocation; `keys rotate` finishes a rotation whose new key does not sign yet, and starts another
one after that. The root is the exception: its set is approved first, as said above. After either, `keys list` shows which pins differ.

Each change is announced on the bus, in custody's own stream `keyryx-custody.ndjson`:
`key_rotated` (info) and `key_revoked` (high). heraldyx reads it, so a revocation is mailed
at the default `ALERT_MIN_SEVERITY` of `high` and a rotation goes in the digest. The record
plane (trailryx 1.10.0) does not seal custody's two event types, so they are mailed and not in the
record; the console shows custody's state in its Keys tab, not the events themselves.
- **a box installed before this release** keeps its old `alerts.ndjson` on the
  witness's state volume. Nothing reads it, and nothing deletes it.

Migration, for a box that already runs: the streams change owner and mode the first
time `install.sh` runs, and the planes change uid when their containers are
recreated. Run `./install.sh` (not only `docker compose up`), or `docker compose up`
stops at the missing root key file and names it. The `WARDRYX_APPROVAL_SECRET` and the
old `signing.pem` are left in place and unused. Nothing is deleted.
