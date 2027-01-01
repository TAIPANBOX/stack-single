# The console

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## Reaching the console: this box issues your device its own tunnel

The console is on loopback, so it is reached over a tunnel rather than exposed.
This box runs the WireGuard side itself: sign in, open Remote, and it mints
your laptop or phone a peer config as a QR. Scan, connect, and the console
answers over HTTPS on the name it was configured with, inside that tunnel and
nowhere else - see the next section, because that name is not optional if you
want passkeys to work at all.

Issuing a device and revoking one both require a passkey, the same ceremony a
kill, a budget change or an approval decision does: a peer config is a road
into the control plane, so a stolen console session must not be able to mint
one quietly. Your first device is issued by `install.sh` itself, not the
browser: a passkey cannot be enrolled before a tunnel exists, so the browser
has nothing to issue the first device from. Every device after that goes
through the console once you have one.

The sequence for your first session:

1. import the `.conf` file `install.sh` printed the path to into your WireGuard
   client, and connect. The file holds the device's private key, so a QR of it is
   printed only when the installer runs on a terminal (or with `SHOW_QR=1`)
2. open `https://<your CONSOLE_DOMAIN>`, trusting this box's own CA first if
   you did not set `CLOUDFLARE_API_TOKEN` (see the next section)
3. sign in with the password in the file the closing report names (`sudo cat` it,
   then delete the file once you have saved the password)
4. enrol a passkey under Session > Passkeys

Only after step 4 do kill, budget, approval and device commands work.

SSH is still how you read the console before the tunnel exists, not how you
act on it: a passkey cannot be enrolled over an SSH forward, because WebAuthn
checks the origin, and that forward is `http://localhost`, never your console
domain.

```bash
ssh -L 17420:127.0.0.1:7420 root@<your box>
```

**Alerts do not need any of this.** The notifier dials outward to your mail
server; the tunnel exists to let you IN. A box with no tunnel and no device
still writes to you when one of your agents crosses a line. What the tunnel
decides is only whether the one link in that mail can be opened.

So the link is settable, in `.env`:

```
ALERT_CONSOLE_URL=''                        # use CONSOLE_DOMAIN, i.e. the tunnel
ALERT_CONSOLE_URL='http://localhost:17420'  # you reach the console over ssh -L
```

Leave it empty with no tunnel either, and the mail says it carries no link
rather than carrying a dead name.

Two details worth knowing rather than discovering:

- `51820/udp` is published, and it is the one port here that has to be. Unlike
  an HTTP plane, WireGuard answers nothing at all without a valid key: no
  banner, no handshake, nothing for a scanner to find.
- The tunnel runs in its own `wg` container because it needs `NET_ADMIN` and a
  tun device. The console holds neither: it manages peers through a
  group-readable UAPI socket on a shared volume. That split is checked by the
  installer from the console's side, because a tunnel that is up while the
  console cannot reach its socket looks perfectly healthy from outside.

### The notifier's daily pulse and quiet hours (set in `.env`)

Mail to your server is sent over TLS. `SMTP_TLS` in `.env` chooses how (heraldyx 0.8.0):
unset is STARTTLS, which is what a server on port 587 or 25 offers, and implicit TLS on port 465
selects itself. `starttls` and `implicit` name the two modes explicitly. `plain` is refused for
any host that is not loopback (`127.0.0.0/8`, `::1` or `localhost`), so a relay on the box
itself is the only place it can go. A server that offers no STARTTLS is refused rather than
sent to in the clear. The installer asks for the mode after the server address, and a value it
does not read is refused before anything is installed.

Once a recipient is set (`ALERT_TO`), the notifier sends one mail a day saying it is alive, with
the numbers it saw. If that mail stops arriving, the notifier or its mail path is down. Three
settings in `.env` change how it behaves. Without them you get the defaults shown:

```
HERALDYX_PULSE_HOURS=24       # how often the pulse goes out; 0 turns it off
HERALDYX_QUIET=22:00-07:00    # quiet hours as HH:MM-HH:MM; empty is off
HERALDYX_TZ=Europe/London     # the IANA zone the quiet hours are read in
```

During quiet hours, alerts below critical are held and reported in one mail when the hours end.
A critical is always sent at once. If `HERALDYX_TZ` is empty, the hours are read in the
notifier's own zone, so set it to be sure. A value the notifier cannot read turns quiet hours off
and says why in its log.

## Giving the console a real name, so passkeys work

The tunnel is enough to reach the console, and not enough to secure it. A
passkey ceremony cannot run at `https://10.9.0.1` no matter how it is
configured: WebAuthn requires a secure context AND refuses a bare IP as the
party it binds credentials to. So the console needs a name and a certificate,
even though nothing outside your tunnel can reach it.

Out of the box you get a working TLS console on a private name with Caddy's own
CA. That is fine for one operator who does not mind trusting that CA on each
device, and wrong for anything else, because such a CA can issue a certificate
for ANY name to a device that trusts it.

A real name costs two values in `.env` and nothing else:

```bash
CONSOLE_DOMAIN=something-unguessable.box.example.com
CLOUDFLARE_API_TOKEN=<a token scoped to Zone:DNS:Edit on that one zone>
```

Then `docker compose up -d caddy console`. Caddy switches from its internal CA
to Let's Encrypt on its own, and the console's WebAuthn identity follows the
same name, so the relying party, the origin and the address you type are one
value instead of three kept in agreement by hand.

Four things worth knowing before you do it:

- **The A record points at `10.9.0.1`**, the tunnel address, and must be **DNS
  only** (grey cloud). A proxied record cannot reach a private address. Public
  DNS pointing at a private IP is normal and is how every "reach my private
  thing by name" product works.
- **DNS-01, not HTTP-01.** The box publishes nothing on 80/443 and should not,
  so there is nothing for an HTTP challenge to answer. DNS-01 proves ownership
  with a TXT record, which works for a machine the internet cannot reach.
- **Pick an unguessable name.** The record is public, so anyone can learn that
  the name exists. `console.example.com` is an invitation to scan;
  `e02-k7m2.box.example.com` is a string with no value to anyone.
- **A passkey is bound to the name.** Changing the domain later invalidates
  every passkey enrolled at the old one; they must be enrolled again. Nothing
  is lost, but do not discover it during an incident.

Remove the token later and Caddy quietly falls back to its internal CA, which
breaks passkeys again. If you set it, leave it.

## Closing a retained reservation (opt-in, off by default)

When a call reaches the model provider and the answer never comes back, the
gateway cannot know whether the provider billed it. It keeps that money
reserved, on purpose, until a person closes it with evidence: the usage the
provider reported, or its confirmation that nothing was billed. The console
asks for a passkey, then mints a short-lived token the gateway checks. Both
sides use one secret.

```sh
WITH_CLOSURE=1 ./install.sh
```

This writes the secret once into `.env` as `CLOSURE_SECRET`, and the same bytes
into `./closure/secret`, readable only by the console. Nothing prints it, and a
re-run keeps it. To turn closing off again, remove `CLOSURE_SECRET` and
`CLOSURE_SECRET_FILE` from `.env` and run `docker compose up -d`.

It needs tokenfuse v1.9.0 or later and console v1.1.34 or later. The images pinned here are tokenfuse v1.43.0 and
the console from genaryx v0.4.0; an older image ignores the setting.

## Approvals and the console's approver key

An approval is decided by a person in the console, after a passkey assertion. From
wardryx 2.4.0 the decision can also carry a statement, signed by the console with
its approver key, and wardryx checks it against the console's public key set. The
installer mints that key once: `approver/approver.pem`, PKCS#8 P-256, mode 0600,
owned by the console's uid, mounted into the console alone. Its directory is root's
with the console's group, mode 0710, whatever the umask of the shell that ran the
installer: the console passes through it to the key, and no other account can enter or
list it. The key is kept across
re-runs and never printed. Losing it means minting a new one and publishing a new
key set.

The installer writes the key set from the pinned console image
(`genaryx-web approver-jwks`) and turns the check on. An approval then needs a statement, so
a console without an enrolled passkey cannot sign one, and its approvals are refused with
`approver_statement_required`. A pinned image that cannot print the key set stops the install:
off would decide every hold on a bearer key, with no person named. Only a `CONSOLE_IMAGE` you
named yourself can turn the check off, and the run says so. `WARDRYX_ALLOW_KEY_APPROVALS` is
never set by this installer. Set by hand, it would let a bare key approve.

### What the person deciding is shown

From wardryx 2.7.0 the person deciding a held tool call sees its arguments, built by wardryx
from the bytes the approval is bound to, with secrets and personal data hidden by fixed rules.
wardryx seals that preview to the console's preview key, keeps only the ciphertext until the hold
is decided or 24 hours pass, and records whether the person opened it. A person may deny without
opening it; a grant without it is refused where the hold's rule carries `require_preview: true`,
which a box installed with 1.25.0 or later has (CLAUDE.md invariant 102), and recorded as unseen where the policy does not ask for the preview.

The installer makes the preview key once with the pinned console image (`genaryx-web
preview-key`, ML-KEM-768 with X25519), before the stack starts: `preview/preview.key`, mode 0400,
owned by the console's uid, in a directory root's with the console's group, mode 0710, mounted
into the console alone and never printed. Its public half is kept at `preview-public/recipient`
and set as `WARDRYX_PREVIEW_RECIPIENT`. A re-run keeps both. If only one of the two is there, the
installer stops rather than make a pair that cannot open what was sealed. A pinned image that
cannot make the key stops the install; a `CONSOLE_IMAGE` you named that cannot turns the preview
off, a kept pair or not, and the run says so; while the tool hold asks for the preview it stops the
install instead, because nobody could grant a held call. The key is not rotated by the installer: a preview sealed to an old key
can no longer be opened, so rotating means removing both files while no hold is waiting.

## The console

All of it is Apache-2.0 and public, the console included: Genaryx went open on
2026-07-27 and there is no longer a closed piece here. The installer clones
[`genaryx`](https://github.com/TAIPANBOX/genaryx) like anything else, and needs
no token.

The console runs genaryx's own release image, `ghcr.io/taipanbox/genaryx:v0.4.0`
(pinned by digest), signed by genaryx's release workflow and checked before it is pulled, like
every image here. `BUILD_FROM_SOURCE=1` builds it from genaryx's own `Dockerfile` instead,
which pulls the engine images it copies (wardryx, tokenfuse, trailryx-node) by digest, each checked
against its own repository's signature before the build. A `CONSOLE_IMAGE` in `.env` that
names the older `genaryx-console` image is refused, because no signer is
known for that name.

`CONSOLE_TOKEN` and the `src/genaryx-a360` drop-in still work and are still
useful, but for a different reason now: they let you install a build of your
own rather than reach GitHub at all.

Three tabs under Assure show what the planes on this box keep, read only, with no control
(CLAUDE.md invariant 87):

- **Notifications**: what heraldyx sent, to whom and whether a mail server took it, read from
  heraldyx's own journal (`sent.ndjson`), mounted read only.
- **Keys**: what Keyryx custody holds, each key name with its active and next key, and its
  alarms, read from custody over the internal `core` network. Rotating or revoking is custody's
  own command line on the box (see "Rotating and revoking a Keyryx key"). The witness's head is
  not shown: the witness has no network here.
- **Record**: what the record seal has sealed and whether the current root is signed, read from
  the seal's data directory, mounted read only. Verify packs the record and runs
  `trailryx-verify` on it. A box run with `WITH_RECORD=0` has nothing here.

Felyx, the console's copilot, asks its model through this box's own gateway,
under `agent://<RECORD_TRUST_DOMAIN>/genaryx/felyx`, so its questions are
metered and policy-checked like any agent's calls. It authenticates with its own
gateway key, `GENARYX_COPILOT_FUSE_KEY`, which the installer mints when you give no
keys file (see "Client keys and the identity map"). Your provider key goes to the
gateway, as a file, and never to the console (see "The provider key: the gateway
holds it, never an agent"). With no keys file given and no gateway key for Felyx,
Felyx says it is not configured and the rest of the console works as before.

The console proves a change before anything applies it. A candidate policy is replayed with
`wardryx replay` over the decisions this box already took, against wardryx's policy archive,
and a candidate budget is backtested with `tokenfuse backtest` over the calls the gateway
recorded. The console is told where both are (`WARDRYX_POLICY_ARCHIVE`, `TOKENFUSE_DATA_DIR`):
the archive is a directory of the event volume the console already mounts, and the gateway's
traces are mounted read only. The console runs in the group wardryx writes its archive in, the
archive directory is 0750 and every version in it 0640, and each start makes the versions an
earlier wardryx wrote readable the same way, so the console can read the archive and cannot change
it. A console image older than these proofs ignores both settings. The proofs run on the Anthropic
gateway's traces; the OpenAI door's are not read.
