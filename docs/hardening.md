# Container hardening and traps

Part of the [README](../README.md) documentation. A section named here in quotes may be in another file of the [documentation table](../README.md#documentation).

## Every container starts with the least it needs

Every service in `compose.yaml` runs with the same baseline, unless a named line says why not:

- `read_only: true`: nothing writes to the image. A service writes to its volumes, and to a
  sized `tmpfs` where it needs a temp directory.
- `cap_drop: [ALL]`: no Linux capability, and any that is added back is named.
- `no-new-privileges:true`: nothing it runs can gain one through setuid or a file capability.
- `pids_limit`: a number per service, well above what it was measured to use, there to stop
  a fork bomb and not to hold a service under a ceiling.
- `mem_limit`: a memory ceiling per service, written in its own block. The planes idle at a
  few MiB; the console, the FOCUS export and the gateways, which run a query engine over a
  whole trace or hold every request in flight, get 1 to 2 GiB. A ceiling stops the one
  container that runs away and compose starts it again, instead of the kernel stopping
  whatever it picks on a box out of memory. Raise a number in `compose.yaml` if a box
  needs more.
- `ulimits: core: 0`: no core dump with a key in it.
- a user that is not root.

There is no default memory limit. One number for every service is an out-of-memory kill
waiting on a request path, so only the browser, whose size comes from the pages it is
handed, has one (2 GiB, with 512 MiB of `/dev/shm` and `init: true`, the values stack-k8s
measured). Its `init: true` is not optional: a zombie counts against `pids_limit`, and its
PID 1 reaps nothing.

`read_only` covers the image and not what an image declares as a `VOLUME`: Docker gives each
of those an anonymous volume, which stays writable and survives a recreate. The tokenfuse
images have one at `/data`, and wardryx, idryx, heraldyx and the error-budget routine one at
`/var/lib/stack`.

### Reading a named exception

What a service does not take is a line in `hardening-exceptions.json`, and
`scripts/containers-carry-the-baseline.sh` fails on any service that has neither the baseline
nor that line:

```json
{"service": "wg", "key": "cap_add", "value": ["NET_ADMIN", "CHOWN", "FSETID"],
 "why": "the interface; chgrp and socat's group=; chmod 2770 keeps setgid only with FSETID, and loses it with no error",
 "until": "permanent"}
```

- `key` is what it does not take: `read_only`, `cap_drop`, `no_new_privileges`, `pids`, `core`,
  `user`, `cap_add`, `seccomp`, or `baseline` for all of the first five.
- `value` is exactly what it has instead. A `cap_add` in `compose.yaml` wider than the line, or
  narrower, fails the gate.
- `until` is `permanent`, or the name of what closes it.
- An exception that excuses nothing fails too, so whoever fixes a service takes its line out.

`init-volumes`, `keyryx` and `vouchryx` took the baseline last, in 1.7.1. Changing one of them on a
Compose below 2.35 starts vouchryx again, and before keyryx v0.1.4 a start at custody's bound of
four live keys got no key (see "A restart spends a key, and the bound holds"). 1.7.1 pins v0.1.4,
which retires vouchryx's oldest key at the bound instead, and the gate fails if keyryx is ever pinned
below it. `init-volumes` stays root, because re-owning every
volume is its whole job, and takes back three capabilities, each measured by taking it out:
`CHOWN`, `DAC_OVERRIDE` to enter keyryx's 0700 directory, and `FOWNER` to chmod what other uids own.
Each of its chowns is a command of its own, so a refused one stops it instead of ending
`volumes ready`: `sh -e` does not stop on a command before `&&`.

The file is not the whole story, so the drift check in `status` holds each running container
to what `compose.yaml` gives it, leaving `compose.override.yaml` out of that reading: an override
that turns `read_only` off shows as a `FAIL` line.

An upgrade to the release that brings this recreates each service that took the baseline,
once, and a second run recreates nothing. On a Compose below 2.35 that takes what sits below
each of them too. Going to 1.7.0 none of that reached `keyryx` or `vouchryx`; going to 1.7.1
`init-volumes`, `keyryx`, `keyryx-witness` and `vouchryx` are recreated once, and vouchryx asks
custody for a new key. Your own
`compose.override.yaml` can hold a mount or a port this baseline does not know about: a
service that writes outside its volumes now gets `Read-only file system`.

AppArmor decides whether `scopyx-browser` can start Chrome's sandbox, and Docker's own profile,
`docker-default`, has no `userns` rule: on Debian 13 the kernel refuses the user namespace Chrome
starts in (`credentials.cc`, `Permission denied`, `userns_create` denied in the kernel log), and
until 1.7.1 the installer fell back to `apparmor=unconfined` there, which drops every denial the
profile has. So the stack ships a profile of its own, `apparmor/scopyx-browser`: `docker-default`,
rule by rule, plus `userns,` and nothing else. It still denies writes under `/proc/sys`,
`/proc/sysrq-trigger`, `mount`, and the parts of `/sys` the kernel keeps for itself, and a gate
holds the file to exactly that.

`install.sh` measures the line on every run. Where AppArmor is on and `apparmor_parser` is there,
it loads the profile (`apparmor_parser -r`) and keeps the file in `/etc/apparmor.d`, so the host
loads it again at boot, before Docker restarts the container. Then a throwaway with the browser's
own user, filter and capabilities takes the steps Chrome takes (a new user namespace, a map, a
chroot) under `scopyx-browser`, then `docker-default`, then `unconfined`, and the first that works
becomes `SCOPYX_BROWSER_APPARMOR`. The run says which. A host with no AppArmor, no parser, or a
parser that does not know the `userns` rule loads nothing and asks the last two, as
before. A second run loads nothing again, and `./install.sh status` says which profile the running
browser is under and goes red when it is `unconfined` on a host that could have given it ours. There
is nothing for you to do. A profile of your own goes in `compose.override.yaml`, and the installer
leaves that file alone.

## Traps, already fixed here

The Kubernetes sibling of this repo,
[`stack-k8s`](https://github.com/TAIPANBOX/stack-k8s), keeps a `GOTCHAS.md`
with every trap both deployments hit. These are the ones a first install would
have walked straight into, closed here rather than left for you:

- `install.sh` writes `.env` and then sources it, so every value in it is
  shell. From v1.1.9 to v1.1.12 one default carried an unquoted `|`, the shell
  ran the words after it as commands, and every install stopped at that line.
  The value is quoted now, and a `.env` one of those releases wrote is repaired
  before it is sourced, so a box that installed one can simply re-run.
- Both planes take a bearer-key spec of the form `key:org[:role]`, and an entry
  without the `:org` half parses to **zero** valid keys. The plane then starts
  cleanly, stays reachable, and authenticates nobody. Every health check passes
  while the money plane is deaf.
- The client side of each plane takes the bare key, not the spec, and the
  gateway's key on the policy plane is a `pep` on purpose: `/v1/decide` and
  `/v1/filter-tools` need no more, and an enforcement point that can rewrite the
  policy it enforces is not one. wardryx 2.0.0 refuses a `viewer` on those routes.
  A box installed before this release has the gateway's entry rewritten from
  `viewer` to `pep` by the next run of `install.sh`, and nothing else in `.env`.
- Kubernetes has `fsGroup` for volume ownership and Compose has nothing. A
  fresh named volume is `root:root`, so the policy plane cannot write its own
  event file and the gateway drops every trace behind a single WARN. A one-shot
  init service does what `fsGroup` would.
- The identity plane loads the gateway's event log at startup and treats an
  absent file as fatal, which on a box that has served no traffic it always is.
- The money plane binds loopback by default, which inside a container means
  unreachable; the distro's `docker.io` package ships without buildx; and the
  Go builder image is older than some of the repos it compiles.
