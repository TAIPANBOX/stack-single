# After a compromise

Part of the [README](../README.md) documentation. What to do when somebody else had a secret of this box, or the
box itself. Read the first section before you type anything.

## Which of the two happened

**Somebody had root on the box, or you cannot say they did not.** Then the box is lost, and no command on it helps:
what you would run there, `install.sh` and Docker included, may be theirs. Take the box off the network and keep its
disk. Install on a new machine from a signed release. Bring over `policy.yaml` after you have read it, and no secret, no
`keyryx/` and no `.env`. Then do the list under "Outside the box" below, for every secret the old box had. The record
stays evidence: its volume, `agent-stack_records`, and the public keys in `keyryx/` of the old disk are what an
auditor checks it with.

**A secret got out and the box did not.** A copy of `.env`, a backup, a laptop with a key on it, a line in a log.
Then the commands below change what was lost, in place.

| What got out | Command |
|---|---|
| one secret you can name | `./install.sh secrets rotate NAME --why '...'` |
| `.env`, or a backup that held it | `./install.sh secrets rotate --class internal --why '...'`, then "Outside the box" |
| a key custody signs with | `./install.sh keys revoke <kid> --why '...'` ([keyryx.md](keyryx.md)) |
| `keyryx/root.key`, `keyryx/witness-root.key`, the `keyryx/` directory, or a backup of it | `./install.sh keys rekey --why '...'`, then "Outside the box" |

`./install.sh secrets list` shows every secret, its class and whether its ends agree. It prints no value.

## Rotating the internal secrets

Each plane that is made again loses its `docker logs`, and after a theft they are evidence. Keep them first:

```bash
cd /opt/agent-stack
sudo docker compose logs --no-color >logs-before.txt
sudo ./install.sh secrets list
sudo ./install.sh secrets rotate --class internal --why 'a backup of .env was read'
```

A secret is internal when every place that holds it is on this box. The command makes the new values first, puts all of
them into `.env` and the key files, starts each plane that held an old one again, and then shows each plane the old
value, which it must refuse, and the new one, which it must take. It ends only when both are so. Agent calls are
refused while the gateway and wardryx start again, for about a minute. A plane that is stopped is made again too and
stays stopped. What `docker compose run` left behind with an old value is named, with the command that removes it.

Calls that wait for a person at that moment keep waiting, but their arguments can no longer be shown, because they were
sealed to the old preview key. The command counts and names them before it changes anything.

Your copy of `.env` off the box is out of date after this. Make a new one.

**When it stops half way**, it says so, and so do `status` and `secrets list`. Put right what it names and run
`sudo ./install.sh secrets resume`. An install refuses to run until then. When a rotation cannot end because a plane
needs what an install brings, a fixed image say, give the reason and finish it after:

```bash
sudo SECRETS_UNFINISHED_OK='wardryx needs the fixed image' ./install.sh
sudo ./install.sh secrets resume
```

That is only for a rotation whose new values are all in `.env`. An unfinished rekey is never installed over.

## New roots for custody and the witness

Keep the logs first, as above: every plane that is made again loses its own.

```bash
sudo ./install.sh keys rekey --why 'the key directory was in a backup that was read'
```

It prints what it will do and waits until you type `rekey`. A script gives the word as `REKEY_WORD=rekey`. Then:

1. The public keys custody serves are saved, and each key is revoked in the stream the witness watches.
2. What signs is stopped. Every agent call is refused from here to step 5, for some minutes.
3. `keyryx/` and the state of custody and its witness go to `keyryx.retired-<time>/`, root's, mode 0700. Nothing is
   deleted.
4. New roots are made, custody starts on them, and the three pins in `.env` move.
5. Every plane starts again, every internal secret is rotated as above, and no key set may still hold an old key.
6. The secrets outside the box are listed.

If it stops before the volumes are emptied in step 4, the message ends with the commands that put everything back, and
`secrets list` prints them after a run that was killed. After that it only goes forward, with `sudo ./install.sh secrets resume`.

Approvals people gave before the change are refused after it, because the old custody signed them.

**What the retired directory is for.** The record sealed before the change was signed by the old key, and it is
checked against `before/trailryx-root.jwks.json`. The old witness's log is in `volumes/keyryxwitness`, and its public
keys are in `before/witness-keys.json`. If custody did not answer, its key files are absent there; each signed root names
its own public key in its `public_key=` line.

```bash
cd /opt/agent-stack/keyryx.retired-<time>
sudo docker run --rm --network none --user 0:0 -v "$PWD/volumes/keyryxwitness:/w:ro" \
  -v "$PWD/before/witness-keys.json:/k.json:ro" \
  "$(sudo docker inspect -f '{{.Config.Image}}' agent-stack-keyryx-witness-1)" verify log --dir /w --keys /k.json
```

A signature made with a stolen key after the theft looks like any other. What tells them apart is the time: the
witness's log says what was in the record, and in which order. Move the directory off the box and keep it as long as you
keep the record.

## Outside the box

For these somebody else holds the other end, so the command cannot change them. `secrets list` and the end of a rekey
print the same list, with only what your box has.

| Secret | What to do |
|---|---|
| a model provider's key | make a new one at the provider, delete the old one there, and give the new file to `install.sh` |
| `GATEWAY_AGENT_KEY`, keys of named agents | delete the line from `.env`, run `install.sh`, give each agent its new key |
| the agent enrolment secret | move `agent-token.key` away, run `install.sh`, give the agent the new one |
| the console's password and passkeys | set the password again (below), enrol each passkey again |
| the WireGuard config of each device | revoke the device in the console and issue it again |
| the tunnel's own key (`TUNNEL_SERVER_KEY`) | move its volume aside (below), then issue every device again |
| the console's TLS keys and the ACME account key (`TLS_KEYS`) | revoke the certificate at the authority, then move Caddy's volume aside (below) |
| the FinOps console's session secret (`FINOPS_SESSION_KEY`) | with that console stopped, move `.session-secret` out of the volume `agent-stack_costcrewdata`; it makes a new one when it starts, and everybody signs in again |
| the mail server's password, a tunnel's token, a fetching service's key | change it there, write it into `.env`, run `install.sh` |
| the second door's client keys (`OPENAI_DOOR_CLIENT_KEYS`) | change every line of its keys file and run `install.sh` with it |
| an entry you added yourself to a list in `.env` | the command names it by its label: change it there and where it is used |
| your own client keys file | change the lines in the file and run `install.sh` with it |
| a peer site that pins your key set | send it the new one the same day: until then it takes tokens under the old root |

**The tunnel's key and the TLS keys** are made by two containers and kept in their volumes, so they are lost with a backup
of the volumes and not with a copy of `.env`. These commands move a volume's content aside, compare the copy, and only then
empty it. The container makes new keys when it starts:

```bash
cd /opt/agent-stack
```

```bash
v=wgstate s=wg    # for the TLS keys: v=caddydata s=caddy
aside="secrets.retired-$v-$(date -u +%Y%m%dT%H%M%SZ)"
img="$(sudo docker inspect -f '{{.Config.Image}}' "agent-stack-$s-1")"
sudo docker compose stop "$s"
sudo install -d -m 0700 "$aside"
sudo docker run --rm --network none --user 0:0 --entrypoint sh -v "agent-stack_$v:/v" -v "$PWD/$aside:/r" "$img" -ec '
  mkdir /r/old
  cp -a /v/. /r/old/
  sync
  cd /v; find . -type f -exec sha256sum {} + | sort >/tmp/was
  cd /r/old; find . -type f -exec sha256sum {} + | sort >/tmp/is
  test -s /tmp/was
  cmp /tmp/was /tmp/is
  find /v -mindepth 1 -delete' && sudo docker compose start "$s"
```

If the comparison fails, nothing is emptied and the container stays stopped: `sudo docker compose start` brings it back
as it was. After the tunnel's, every device config is dead, so do it from the box or over another road in. After Caddy's,
a box without a public certificate has a new authority of its own: take the old one off each device and trust the new one.

A new password for the console is read from a file, so it is on no command line:

```bash
cd /opt/agent-stack
sudo docker compose exec -T console /usr/local/bin/genaryx-web set-password --username <name> <new-password.txt
```
