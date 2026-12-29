# Checking an installed box

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## Checking an installed box again: `./install.sh status`

Running the installer changes a box. To check the box without changing it, run
`status`. It runs the same checks the install runs at its end, against the stack
that is already up, and prints one line per check:

```bash
cd /opt/agent-stack     # any copy of install.sh works; STACK_DIR names the stack
STACK_DIR=/opt/agent-stack ./install.sh status
```

It installs nothing, pulls no image, starts, stops or restarts no container,
issues no device and sends no mail. The checks that would write to the event bus,
or send a call the stack records (a refused metered call, a typed question), are
printed as `skip` and run only by the install. Run it as root: `.env` holds the
box's keys, mode 0600, and `status` reads it.

| Exit | Means |
|---|---|
| 0 | every check passed, and what runs is what the pins name |
| 1 | a check failed, or the drift check found a difference |
| 2 | it could not measure: no `.env`, no Docker answering, no pins, no stack, nothing to compare |

A 2 is never a pass and never a finding: nothing was read, so nothing was said about
the box. If a check failed as well, the run ends 1.

### The drift check

The last thing `status` runs, and the last thing an install runs, is a drift check.
For every container of the stack it compares what Docker runs with the pin in
`compose.yaml`, one line each:

```
   drift check: what runs, as the Docker on this box reports it, against the pins in /opt/agent-stack/compose.yaml
   note  compose.override.yaml                  on this box, and what it sets counts as the pin here
   ok    wardryx                   running      sha256:2d3c0c9c0798  pin sha256:2d3c0c9c0798  compose
   FAIL  console                   running      sha256:5d8392de11aa  pin sha256:f018407dba47  compose  (not the image the pin names)
   ok    init-volumes              exited 0     sha256:73aaf090f3d8  pin sha256:73aaf090f3d8  compose
   skip  scopyx                                 not started, profile egress is off
   note  tokenfuse-gateway         running      stack.invalid/tokenfuse:dev  built on this box, nothing to compare  .env override
   FAIL  wardryx-old               running      unknown container on agent-stack_core
   drift check: 21 on their pin, 2 failed, 7 skipped, 2 noted
   this is a drift check: it compares what Docker on this box says with what compose.yaml on this box says, and a person with root on this box can change either side.
```

It reads the image Docker holds for the container, not the name the container was
given, so a container left behind by an upgrade shows up whatever its name says.
Both of Docker's image stores give the same verdict for the same bytes.

- **An image set in `.env`.** A `*_IMAGE` line replaces the pin for that service, and
  nothing else in this repository reads it. The line says `note`, `.env override`, and
  what `compose.yaml` pins. With no digest in it, and an image from a registry, it says
  `FAIL no digest pinned`: a tag can move. `compose.override.yaml` counts the same way.
- **An image built on the box** (`BUILD_FROM_SOURCE=1`) has no registry digest to compare
  with, and the line says so. A service pinned by digest whose image has no registry
  digest is not that case: it fails, because it cannot be the pin.
- **A one-shot** (`init-volumes`, `costcrew-init`) is expected to have ended 0. Ending
  otherwise fails.
- **A service whose profile is off** is skipped and named. A stopped service of a profile
  you start yourself (`egress`, `egress-browser`, `finops`, `routines`, `manual`, `crew`) is
  skipped too. A service the stack keeps running that has stopped or keeps restarting
  fails, and the line gives its state.
- **A container compose does not know** fails: one with this project's label and no
  service in the file, or one with no label at all that is attached to one of the stack's
  networks. A throwaway that has left a moment later is not counted.
- **A guest of another project** (see the next section) is a `note` when `guests.txt`
  names it and it sits on `agent-stack_guests`, or when `guest-callbacks.txt` names it and it
  sits on `agent-stack_callbacks`. The same container on any other network of the stack
  fails, whatever the files say. A name with no container is a `note`. A file that cannot be
  read, or a line that is not what it should be, lets nobody in: the run says it could not
  measure, and every guest it would have let in fails. A guest that answers on its network
  to the name of a service of the stack (a container named `wardryx`, an alias `policy-db`),
  or to a provider's host the stack calls, fails too, and so does one that answers on
  `agent-stack_callbacks` to another guest's call-back name. guest-callback's routes are
  compared with what `guest-callbacks.txt` and core's subnets make them: an edit nobody
  installed fails until `./install.sh` runs.
