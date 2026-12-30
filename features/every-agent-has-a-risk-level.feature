# @decided 2026-12-29 (paraphrased, CLAUDE.md invariant 107): each agent has one risk level, computed in idryx, that says what
# it stands on and what was not looked at.
# Each scenario is bound by name to a case in scripts/gates-have-teeth.sh.
Feature: Every agent has one risk level

  A person opens Identity and sees which agent to look at first, and why. A level never hides what nobody looked at.

  Scenario: A level leaves idryx
    Given an agent the gateways' streams name
    When idryx has read them
    Then the bus holds the level idryx answers with, under the name the sweep gives that agent
    # -> gates-have-teeth.sh "risk-levels: the levels stay in idryx"
    # -> gates-have-teeth.sh "risk-levels: idryx serve and the sweep name agents under two domains"
    # -> gates-have-teeth.sh "risk-levels: the walk does not compare the bus with idryx"
    # -> gates-have-teeth.sh "risk-levels: the install workflow stops looking"

  Scenario: What this box does not look at is said
    Given a box that feeds idryx the gateways' journals and nothing else
    Then the level counts that plane, the five others are declared out by name, and the operator is told which
    # -> gates-have-teeth.sh "risk-levels: a plane nobody feeds is counted"
    # -> gates-have-teeth.sh "risk-levels: the planes are left to idryx"
    # -> gates-have-teeth.sh "risk-levels: the gateway's own journal is declared quiet"
    # -> gates-have-teeth.sh "risk-levels: the operator is not told about skills"

  Scenario: One writer, and a restart repeats nothing
    Given idryx serve writes the levels and the sweep writes the findings
    When idryx is restarted
    Then each file still has its one writer and no unchanged level is written again
    # -> gates-have-teeth.sh "risk-levels: idryx serve is given the sweep's journal"
    # -> gates-have-teeth.sh "risk-levels: idryx serve stops re-reading"
    # -> gates-have-teeth.sh "risk-levels: the walk does not see a repeated level"

  Scenario: The person hears of a rise
    Given an agent whose level rises to high
    Then the notifier on this box has the words for it
    # -> gates-have-teeth.sh "risk-levels: the heraldyx pin goes back before the words for a level"
    # -> gates-have-teeth.sh "bus-names: the heraldyx pin goes back before the risk levels"

  Scenario: The record holds the level an agent had
    Given the record seal reads the bus once a day
    Then a level is sealed like any other line of an agent
    # -> gates-have-teeth.sh "risk-levels: the record plane goes back before the type"
    # -> gates-have-teeth.sh "risk-levels: the record seal names its files one by one"

  Scenario: A held call leads to the page where it is approved
    Given a tool call held for a person, and a client that can show its user an address
    Then the address opens in this box's console, on the name its passkeys sign for
    # -> gates-have-teeth.sh "risk-levels: an approval's address has a path"
    # -> gates-have-teeth.sh "risk-levels: an approval's address is the alerts' link"
