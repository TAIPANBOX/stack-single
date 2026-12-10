# @decided 2026-12-10 (paraphrased): this launcher can be the receiving site of a federation too, as
# the cluster launcher already is, so agents can run in both directions between the home lab and a
# cloud site, and one small cloud machine can be the hub. The settings and rules are the cluster
# launcher's. CLAUDE.md invariant 91. Scenarios are bound by name to cases in
# scripts/gates-have-teeth.sh.
Feature: a peer site's agents come in only bound to that peer

  Scenario: a peer is trusted as a peer, for this site's issuer
    Given an operator names a peer site's issuer and its public key set
    When the installer writes vouchryx's workload issuers
    Then the line is the peer's issuer, this site's issuer, the mounted key set and the peer marker
    # -> gates-have-teeth.sh "vouchryx-peer: the workload line loses its |peer marker"
    # -> gates-have-teeth.sh "vouchryx-peer: the workload line names the peer as its own audience"

  Scenario: a peer's agents get a unit of their own
    Given the operator names the peer's agents as pairs of a local id and the peer token's subject
    When the installer writes the agent registry
    Then each peer agent is in unit peer, bound to the peer's issuer and its subject, apart from this site's own agent
    # -> gates-have-teeth.sh "vouchryx-peer: a peer's agent is enrolled in this site's own unit"
    # -> gates-have-teeth.sh "vouchryx-peer: a local id outside the peer namespace is enrolled"
    # -> gates-have-teeth.sh "vouchryx-peer: one peer subject is bound twice"

  Scenario: the registry is a file nobody but root can change
    Given a site with a peer
    When the installer writes the registry
    Then it is a file read only in vouchryx, mode 0444, and the one-line setting is gone
    # -> gates-have-teeth.sh "vouchryx-peer: the agents file is left writable by others"
    # -> gates-have-teeth.sh "vouchryx-peer: VOUCHRYX_AGENTS stays beside the agents file"
    # -> gates-have-teeth.sh "vouchryx-peer: compose loses the agents file"
    # -> gates-have-teeth.sh "vouchryx-peer: compose mounts ./delegation writable"
    # -> gates-have-teeth.sh "vouchryx-peer: the peer is written before this site's agent is enrolled"

  Scenario: a key set that is not a public one is refused
    Given a peer key set that holds a private member, or holds no key
    When the installer runs
    Then it refuses before anything is installed, and prints nothing of the file
    # -> gates-have-teeth.sh "vouchryx-peer: a key set with a private member is copied in"
    # -> gates-have-teeth.sh "vouchryx-peer: an empty key set is trusted"

  Scenario: settings vouchryx would refuse stop the run first
    Given a peer that is also a trusted issuer, agent tokens off, or an audience naming another site
    When the installer runs
    Then it refuses before anything is installed, naming the rule and never the value
    # -> gates-have-teeth.sh "vouchryx-peer: a peer that is also a trusted issuer is accepted"
    # -> gates-have-teeth.sh "vouchryx-peer: a peer with agent tokens off is accepted"
    # -> gates-have-teeth.sh "vouchryx-peer: an audience naming another site than the peer is accepted"
    # -> gates-have-teeth.sh "vouchryx-peer: a refused agents list is printed back"

  Scenario: what is on the box is checked at start and in status
    Given .env and the files an earlier run left, changed by hand
    When the installer reaches the step before the stack starts, or status runs
    Then a registry line, a workload line or a key set vouchryx would not take is reported, and nothing starts
    # -> gates-have-teeth.sh "vouchryx-peer: the check no longer reads the peer's lines in the agents file"
    # -> gates-have-teeth.sh "vouchryx-peer: the check at start is never asked about the peer"
    # -> gates-have-teeth.sh "vouchryx-peer: status says nothing of the peer"

  Scenario: every setting is kept until it is changed, and a box with no peer reads as before
    Given a site with a peer, or with none
    When the installer runs again naming nothing, or with VOUCHRYX_PEER_ISSUER=none
    Then the kept peer is written byte for byte, none takes every peer line and file away, and a box with no peer has nothing of it
    # -> gates-have-teeth.sh "vouchryx-peer: a re-run drops the kept agents"
    # -> gates-have-teeth.sh "vouchryx-peer: none leaves the agents file behind"
    # -> gates-have-teeth.sh "vouchryx-peer: compose bakes a workload issuer in"
