# @claude 2026-10-04, from the estate audit's launcher spec (wave 1), whose J2
# design records as decided that a typed risk signal may hold a tool call for a
# person and never deny it: this launcher offers it off by default, only with
# typed answers on and one more word from the operator, and points only the MCP
# broker at it. Scenarios are bound by name to cases in scripts/gates-have-teeth.sh.
Feature: a typed risk signal can hold a tool call, and only when the operator asked

  wardryx 1.2.0 reads a signal about a pending tool call and can hold it for a
  person. typryx 0.4.0 ships the proxy that adds the signal. The proxy cannot be
  given a credential by the one caller it has, so the network it sits on is its
  protection, and nothing here writes the policy that reads the signal.

  Scenario: nobody asked
    Given typed answers are on and TYPED_RISK_SIGNAL is not set
    When the installer resolves what to run
    Then no proxy is started and no TYPED_RISK_ line is written, in the stub and own-model modes
    # -> gates-have-teeth.sh "typed-risk-signal: the signal is on when nobody asked"

  Scenario: Jev's answers come with the hold
    Given typed answers go to Jev and TYPED_RISK_SIGNAL is not set
    When the installer resolves what to run
    Then the risk signal is on, so a tool call Jev did not answer waits for a person
    # -> gates-have-teeth.sh "typed-risk-signal: jev no longer turns the hold on"

  Scenario: the operator turns the hold off on a Jev box
    Given typed answers go to Jev
    When the run says TYPED_RISK_SIGNAL=0
    Then the signal is off, and a later run that says nothing keeps it off
    # -> gates-have-teeth.sh "typed-risk-signal: jev overrides the operator's off"

  Scenario: the flag with typed answers off
    Given there is no typryx to ask
    When TYPED_RISK_SIGNAL=1 is given with typed answers off
    Then the installer refuses before touching the box, naming WITH_TYPED=1 and TYPED_MODE
    # -> gates-have-teeth.sh "typed-risk-signal: the flag is accepted with typed answers off"

  Scenario: a value that is not a switch
    Given the flag is 1 or 0
    When it is anything else
    Then the installer refuses instead of believing it
    # -> gates-have-teeth.sh "typed-risk-signal: a value that is not a switch is believed"

  Scenario: the operator turns it off, or changes mode
    Given the signal is the operator's own choice, independent of the mode
    When TYPED_RISK_SIGNAL=0 is given, or the mode changes
    Then exactly its three .env lines go on 0 and stay on a mode change
    # -> gates-have-teeth.sh "typed-risk-signal: TYPED_RISK_SIGNAL=0 does not turn it off"
    # -> gates-have-teeth.sh "typed-risk-signal: switching mode drops the signal"

  Scenario: only the MCP broker is pointed at the proxy
    Given the LLM gateway keeps asking wardryx directly, for its 250 ms deadline
    When the broker is pointed past the proxy, or the gateway or another service is pointed at it
    Then typed-risk-signal.sh fails
    # -> gates-have-teeth.sh "typed-risk-signal: the broker is pointed past the proxy"
    # -> gates-have-teeth.sh "typed-risk-signal: the LLM gateway is pointed at the proxy"
    # -> gates-have-teeth.sh "typed-risk-signal: another service is pointed at the proxy"

  Scenario: the proxy leaves its own network
    Given the proxy runs without a credential and the network is what holds it
    When it joins the default network, publishes a port, is given a key, or a fourth service joins its network
    Then typed-risk-signal.sh fails, because every container on the box could spend the ask budget
    # -> gates-have-teeth.sh "typed-risk-signal: the proxy joins the default network"
    # -> gates-have-teeth.sh "typed-risk-signal: the proxy publishes a port"
    # -> gates-have-teeth.sh "typed-risk-signal: the proxy is given a key"
    # -> gates-have-teeth.sh "typed-risk-signal: a fourth service joins the proxy's network"

  Scenario: the broker's policy client is loose
    Given the broker fails closed and waits longer than the proxy's longest ask
    When it fails open, or its deadline is shorter than the proxy's ask
    Then typed-risk-signal.sh fails
    # -> gates-have-teeth.sh "typed-risk-signal: the broker fails open"
    # -> gates-have-teeth.sh "typed-risk-signal: the broker's decide deadline is shorter than the proxy's ask"

  Scenario: a policy that holds is shipped
    Given nothing holds a call until the operator writes the rule
    When the installer seeds a hold_if_signal policy, or the README stops showing one
    Then typed-risk-signal.sh fails
    # -> gates-have-teeth.sh "typed-risk-signal: a hold_if_signal policy is seeded"
    # -> gates-have-teeth.sh "typed-risk-signal: the README loses its example policy"

  Scenario: the README's example holds a call whose signal never came
    Given a missing signal is the gap a tool call can pass through, and the README's example closes it
    When the example drops when_absent: hold
    Then typed-risk-signal.sh fails, because the example no longer holds what the signal did not answer
    # -> gates-have-teeth.sh "typed-risk-signal: the README drops when_absent from its example"

  Scenario: the pins that give the signal an effect move back
    Given the signal needs typryx 0.4.0, wardryx 1.2.0 and tokenfuse 1.5.0, and the example's when_absent needs wardryx 1.4.0
    When any of them is pinned older
    Then typed-risk-signal.sh fails, because an older pin adds no signal and says nothing
    # -> gates-have-teeth.sh "typed-risk-signal: typryx is pinned before the proxy existed"
    # -> gates-have-teeth.sh "typed-risk-signal: wardryx is pinned before it read signals"
    # -> gates-have-teeth.sh "typed-risk-signal: wardryx is pinned before when_absent"
    # -> gates-have-teeth.sh "typed-risk-signal: tokenfuse is pinned before it sent the tool call"

  Scenario: the profile is started without the operator asking
    Given install.sh passes the proxy's profile only when typed answers are on and the signal is
    When it passes it unconditionally
    Then typed-risk-signal.sh fails
    # -> gates-have-teeth.sh "typed-risk-signal: install.sh starts the proxy profile unconditionally"

  Scenario: nothing left to judge
    Given the proxy is found in the resolved configuration and the flag in the typed block
    When the proxy service, or the flag, is gone
    Then typed-risk-signal.sh says it measured nothing, never OK
    # -> gates-have-teeth.sh "typed-risk-signal: no proxy service left to judge"
    # -> gates-have-teeth.sh "typed-risk-signal: the typed-mode block never reads the flag"

  Scenario: a longer deadline is not this gate's business
    Given the gate judges the wiring, not the numbers above their floors
    When the broker's deadline is raised, or the proxy's default ask deadline moves
    Then typed-risk-signal.sh still passes
    # -> gates-have-teeth.sh "typed-risk-signal: the broker's deadline is raised"
    # -> gates-have-teeth.sh "typed-risk-signal: the proxy's ask deadline default moves"

  Scenario: the seeded hold is written only when the signal is on
    Given the typed risk signal is off
    When install.sh writes policy.yaml
    Then no typed-risk-hold rule is in it, and the starter rules are unchanged
    # -> gates-have-teeth.sh "typed-risk-signal: the seeded hold is written with the flag off"
    # -> gates-have-teeth.sh "typed-risk-signal: the managed hold survives the flag going off"

  Scenario: the seeded rule holds a call with no signal, and the three high-risk classes at 0.8, and no other
    Given the typed risk signal is on
    When a tool call arrives with no action.risk_class signal, or marked destructive, external_send or financial at 0.8 or more
    Then it is held for a person, and a call the classifier marks read_only or reversible_change is not
    # -> gates-have-teeth.sh "typed-risk-signal: the seeded hold does not hold on absence"
    # -> gates-have-teeth.sh "typed-risk-signal: the seeded hold holds a class that carries no risk"
    # -> gates-have-teeth.sh "typed-risk-signal: the seeded hold drops a high-risk class"
    # -> gates-have-teeth.sh "typed-risk-signal: the seeded hold's threshold is lowered"
    # -> gates-have-teeth.sh "typed-risk-signal: the seeded hold narrows its target"
    # -> gates-have-teeth.sh "typed-risk-signal: the hardened example passes an id with no scheme"

  Scenario: the block that carries the seeded hold is not lost
    Given install.sh has the managed block between its markers
    When the markers go or the block is removed
    Then typed-risk-signal.sh says it measured nothing, never OK
    # -> gates-have-teeth.sh "typed-risk-signal: the policy block is gone"

  Scenario: the proxy exports its counters on its own network only
    Given the typed risk signal is on
    When the proxy starts
    Then it serves its decision and no-signal counters on port 4331 of the risk-signal network, the installer reads them there, and no port is published or reachable from the planes' network
    # -> gates-have-teeth.sh "typed-risk-signal: the proxy stops exporting its counters"
    # -> gates-have-teeth.sh "typed-risk-signal: the installer stops reading the proxy counters"
