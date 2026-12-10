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
    # -> gates-have-teeth.sh "vouchryx-peer: none prints a kept peer line nobody checked"

  Scenario: the installer writes only what vouchryx's own grammar takes
    Given a local id or a peer subject with an upper-case letter, a trust domain that is not lower case, a key with no kid, an escaped member, or a peer issuer with a percent sign or a trailing slash
    When the installer runs
    Then it refuses before anything is installed, because vouchryx would refuse the whole registry or key set
    # -> gates-have-teeth.sh "vouchryx-peer: an upper-case local id is enrolled"
    # -> gates-have-teeth.sh "vouchryx-peer: peer agents are enrolled under an upper-case trust domain"
    # -> gates-have-teeth.sh "vouchryx-peer: an upper-case peer subject is bound"
    # -> gates-have-teeth.sh "vouchryx-peer: a key with no kid is copied in"
    # -> gates-have-teeth.sh "vouchryx-peer: a key set with an escaped member is copied in"
    # -> gates-have-teeth.sh "vouchryx-peer: a peer issuer with a percent or a trailing slash is taken"

  Scenario: vouchryx's own image reads the files before they are put in place
    Given the files a run stages for the peer
    When vouchryx's pinned image, in a throwaway container with no network, does not start enrolling exactly those agents and the peer
    Then the run stops before the files replace the ones the running vouchryx reads, and prints the reason with no digest in it
    # -> gates-have-teeth.sh "vouchryx-peer: vouchryx's own image never reads the staged files"
    # -> gates-have-teeth.sh "vouchryx-peer: the staged files are put in place before vouchryx reads them"
    # -> gates-have-teeth.sh "vouchryx-peer: vouchryx's refusal of a staged file is read as a pass"
    # -> gates-have-teeth.sh "vouchryx-peer: vouchryx's refusal is printed with the digest in it"
    # -> gates-have-teeth.sh "vouchryx-peer: a peer with no vouchryx image skips vouchryx's own read"

  Scenario: the running vouchryx is asked whether it took the files
    Given a vouchryx that refused a file it read again and kept the agents it held
    When the install or status asks whether vouchryx takes its files
    Then the check fails unless the container runs with the files .env names and vouchryx's own image, the one the container runs, enrols exactly the agents file's lines from them, and status prints the reason under the FAIL
    # -> gates-have-teeth.sh "vouchryx-peer: the registry check counts no agents"
    # -> gates-have-teeth.sh "vouchryx-peer: the registry check believes any agents file the container runs with"
    # -> gates-have-teeth.sh "vouchryx-peer: the registry check reads the files with another image"
    # -> gates-have-teeth.sh "vouchryx-peer: the install never makes vouchryx read its files again"
    # -> gates-have-teeth.sh "vouchryx-peer: status never asks whether vouchryx took its files"
    # -> gates-have-teeth.sh "vouchryx-peer: status prints no reason under the peer FAIL"

  Scenario: the answer does not depend on vouchryx's log
    Given a vouchryx whose log was rotated away, emptied or never kept
    When the install or status asks whether vouchryx takes its files
    Then no log is read: vouchryx's own image reads the live files once, with no network, on a port it cannot listen on, and exits
    # -> gates-have-teeth.sh "vouchryx-peer: the registry check reads vouchryx's log again"
    # -> gates-have-teeth.sh "vouchryx-peer: vouchryx's own read is given a network"
    # -> gates-have-teeth.sh "vouchryx-peer: vouchryx's own read listens where it could stay up"

  Scenario: rotating the peer's key set keeps its agents
    Given a site with a peer and its agents kept
    When the operator gives the same peer and a new key set and names no agents
    Then the kept agents stay, the empty list takes VOUCHRYX_PEER_AGENTS=none, and another peer over a kept list is refused
    # -> gates-have-teeth.sh "vouchryx-peer: a key set rotated with no agents named drops the kept agents"
    # -> gates-have-teeth.sh "vouchryx-peer: another peer over a kept list keeps the old peer's subjects"

  Scenario: a site that takes a peer names it as an audience
    Given a peer named or kept
    When the operator also sets VOUCHRYX_PEER_AUDIENCE=none
    Then the installer refuses the contradiction instead of ignoring it
    # -> gates-have-teeth.sh "vouchryx-peer: VOUCHRYX_PEER_AUDIENCE=none beside a peer is ignored"

  Scenario: a peer's agents spend under a budget of their own
    Given peer agents named
    When the box's identity map is the installer's, or the operator's
    Then unit peer has a monthly budget, from VOUCHRYX_PEER_BUDGET_USD or the operator's map, or the run is refused
    # -> gates-have-teeth.sh "vouchryx-peer: peer agents with no unit budget are accepted"
    # -> gates-have-teeth.sh "vouchryx-peer: a peer budget that is no positive figure is accepted"
    # -> gates-have-teeth.sh "vouchryx-peer: an operator map with no unit peer budget is accepted"
    # -> gates-have-teeth.sh "vouchryx-peer: a budget of another unit counts as the peer's"
    # -> gates-have-teeth.sh "vouchryx-peer: the minted map gives unit peer no budget"

  Scenario: .env and the peer's files change together, and a copy of another site's keys is never taken
    Given a run that stages a peer's files, or a key set copy on the box that is not the one recorded with the peer
    When vouchryx refuses what was staged, or a later run or status reads the box
    Then .env keeps what the last run left, and a copy whose digest is not VOUCHRYX_PEER_JWKS_SHA256 is refused
    # -> gates-have-teeth.sh "vouchryx-peer: a kept key set copy that is not the recorded one is taken"
    # -> gates-have-teeth.sh "vouchryx-peer: the check takes a key set copy that is not the recorded one"
    # -> gates-have-teeth.sh "vouchryx-peer: .env takes the peer before vouchryx read its files"

  Scenario: a peer site with no agents is a valid state of vouchryx, not a failed reload
    Given an agents file of no agents, which vouchryx v0.11.0 reads as a grant that refuses every agent
    When the installer or status asks vouchryx what it took
    Then it reads vouchryx's own words for that state, bounded in time, and does not call it a failed reload
    # -> gates-have-teeth.sh "vouchryx-peer: an agents file of no agents reads as a failed reload"
    # -> gates-have-teeth.sh "vouchryx-peer: the registry read has no time bound"
    # -> gates-have-teeth.sh "vouchryx-peer: the parse check counts agents itself again"
