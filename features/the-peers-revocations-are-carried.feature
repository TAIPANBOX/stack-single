# @claude 2026-12-19: a peer site's signed revocation list reaches vouchryx 1.0 through a keyless carrier, CLAUDE.md
# invariant 94. Scenarios are bound to cases in scripts/gates-have-teeth.sh by name, and
# scripts/features-are-bound.sh holds the binding both ways.
Feature: a peer's revocations are carried to vouchryx

  vouchryx 1.0 refuses a peer site with no revocations line and reads a peer's signed list only from a file.
  The process that signs tokens keeps no route out, so a carrier of its own fetches the list.

  Scenario: the carrier is the only part with a route out and it holds no key
    Given the carrier runs vouchryx's own image as a uid of its own
    When it is on any network but edge, or is given an environment
    Then the gate fails, because the signing process or a secret would be exposed to the open internet
    # -> gates-have-teeth.sh "peer-revocations: the carrier joins the core network"
    # -> gates-have-teeth.sh "peer-revocations: the carrier is given an environment"
    # -> gates-have-teeth.sh "peer-revocations: vouchryx joins edge"

  Scenario: vouchryx reads the list and cannot change it
    Given the carrier writes one file on a volume only it writes
    When vouchryx mounts that volume read-write, or reads another file than the carrier writes
    Then the gate fails
    # -> gates-have-teeth.sh "peer-revocations: vouchryx mounts the list read-write"
    # -> gates-have-teeth.sh "peer-revocations: the carrier writes a file vouchryx does not read"

  Scenario: an operator's revoke is on the record
    Given vouchryx writes a journal of every revoke, ban, lift and removal
    When the journal is not set, or sits on the shared bus
    Then the gate fails, because the record would not outlive the container or would be readable as a stream
    # -> gates-have-teeth.sh "peer-revocations: vouchryx loses its audit journal"
    # -> gates-have-teeth.sh "peer-revocations: the audit journal moves onto the bus"

  Scenario: a peer is always written with a line, and the carrier runs only for a named address
    Given a site with a peer
    When no list address is named, then the line says `unread`; when one is named it is checked as a plain https address
    Then vouchryx 1.0 starts, and nothing a shell could misread reaches the carrier's command line
    # -> gates-have-teeth.sh "peer-revocations: a peer with no address is written with no line"
    # -> gates-have-teeth.sh "peer-revocations: the address rule takes a query string"
    # -> gates-have-teeth.sh "peer-revocations: the carrier leaves the installer-managed profiles"
    # -> gates-have-teeth.sh "peer-revocations: the subcommand block is gone (measured nothing)"
    # -> gates-have-teeth.sh "peer-revocations: a comment above the address rule is reworded (must pass)"
