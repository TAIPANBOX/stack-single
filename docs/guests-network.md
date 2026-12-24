# The guests network

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

### Letting a container of another project in: the guests network

Something else on the box may need the stack: a lab's gateway that hands its agents
tokens and model calls, a bridge that bans a person their identity provider has disabled.
Such a container does not join `agent-stack_core`, where the planes, the policy database
and custody sit. It joins `agent-stack_guests`, which holds one thing of the stack:
guest-door, a proxy with no key that answers there to the names `vouchryx`,
`tokenfuse-gateway` and `tokenfuse-mcp-broker` and forwards a guest's routes to each (from
vouchryx a token, a key set, the revocation list, a revocation or its lift under a scoped
key; model calls; tool calls). Any other route, an administrative one of the gateway among
them, gets guest-door's own 404. No door shares the network with
a guest, so a guest that takes a name is never asked for anything by a door. The network
has no route out.

In the guest's own compose file:

```yaml
services:
  gate:
    networks: [guests]
networks:
  guests:
    external: true
    name: agent-stack_guests
```

Then name the container in `guests.txt` beside `compose.yaml`, one name per line, so
`status` can tell it from a stranger:

```
# /opt/agent-stack/guests.txt
lab-gate-labgate-1
lab-idp-bridge
```

The installer never writes, copies over or removes `guests.txt`. A name in it lets that
container onto the guests network and nowhere else: the rule is in `status`, not in the file.
Give a guest service a name of its own: one that is also the name of a stack service fails
`status`.

When the stack has to call a guest back (the MCP broker calling a lab's relay as a tool
upstream), the guest also joins `agent-stack_callbacks`, and a line in `guest-callbacks.txt`
beside `compose.yaml` names it, the name it answers to there and the port:

```
# /opt/agent-stack/guest-callbacks.txt
lab-gate-labgate-1 labgate:8791
```

`./install.sh` then writes guest-callback's routes: it listens on that port on `core` and
forwards to `labgate:8791`, for a caller on `core` and no other, so the broker's upstream is
`http://guest-callback:8791/...` and a guest cannot reach another guest through it. The
container has to be in `guests.txt` too, the port is 1024 or above, and a line that is not
one call back stops the install before anything starts. Run `./install.sh` again after
changing the file; until then `status` fails guest-callback.

It only reads: `docker ps`, `inspect`, `image inspect`, `network ls`, `network inspect` and
`docker compose config`. It reaches no registry and runs no `cosign`.

This is a drift check and it says what it is. It finds a box that has moved away from its
pins by accident. Its word is Docker's on this box and the pins are a file on this box,
so a person with root can change either side. The bytes on disk are not re-hashed, and
what it reports is true of the moment it ran.

`status` also prints one line from the install journal: the last good install, its index,
and the last override (see the next section).

It prints one line about the tool hold too: whether the floor is on and how many grants
there are, from `policy.yaml`, the store and what wardryx loaded at its last start (see "An
agent's tool call waits for a person until something grants the tool").
