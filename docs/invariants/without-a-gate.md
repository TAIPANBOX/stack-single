# Decisions that have no gate yet

Moved from `CLAUDE.md` on 2026-12-28, word for word. A new debt note goes here.

This list is debt, and it is here to stay visible rather than to be tidy.

**Held by this file alone: invariants 2 and 3.** Invariant 4 is half held.

Invariant 2 is the one that matters and the one that has actually broken. It
needs a disposable VM and a two-run script, which costs money, so it stays a
discipline until someone funds the box.

**It was broken, and my first account of HOW was wrong. Both are worth keeping.**

`scripts/shell-lint.sh` was made able to fail, shellcheck raised SC2015 on

```sh
[ -d genaryx ] && mv genaryx genaryx-a360 2>/dev/null || true
```

and I reported that a re-run moves the fresh clone inside the old directory as
`genaryx-a360/genaryx` and builds the stale top level. **That does not happen.**
I proved the `mv` semantics in a scratch directory and never checked whether
`install.sh` reaches that state. It does not: the clone is guarded by
`[ -d "$SRC_DIR/genaryx-a360" ]`, so on a re-run nothing is cloned and `genaryx`
never exists. Proving a mechanism is not proving reachability.

**The real defect was next to it, and simulating the actual branches found it.**
That same guard could not tell "the operator dropped their own source here" from
"we put it here on the last run". After run one it always took the first
reading, so the console was never refreshed again while the other seven
repositories were pulled every time. `stack-single` updated everything except
its own console, silently. Three simulated runs built run one's source every
time.

Fixed by cloning straight into `genaryx-a360` and deciding on `.git`, exactly as
the loop above already does per repository. The `mv` is gone, so the nesting
hazard goes with it. Verified across three cases: repeated runs now refresh,
operator-supplied source that is not a checkout is left alone, and an upgrade
from the old layout is picked up as a checkout because the old flow left
`genaryx-a360/.git` in place.

Invariant 5's gate was written the day the thing it checks broke a live
install, so unlike the others it is a repair with a ratchet on top rather than
a ratchet alone. Its own first draft is the lesson worth keeping: checking
every `COPY` source reported eleven failures on a tree that builds perfectly,
because build ARGs, glob patterns and sibling repositories are not paths it can
resolve. It now judges `images/` only. A check that cries wolf is switched off,
and then the real thing it would have caught goes through.

Invariant 6's gate is a ratchet, not a repair. Both properties it checks were
already true when it was written.
