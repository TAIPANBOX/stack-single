# @decided 2026-12-30 (paraphrased): the personal numbers of thirteen countries are off until an operator turns them on,
# by one setting, and every gateway and the MCP broker read the same file. CLAUDE.md invariant 28.
# Scenarios are bound to cases in scripts/gates-have-teeth.sh by name; scripts/features-are-bound.sh holds the binding.
Feature: an operator turns on the personal numbers of a country

  Scenario: a box that was given no file scans as it did
    Given nobody set TOKENFUSE_PII_CONFIG for install.sh
    Then every door's setting is empty, and the installer writes nothing for it
    # -> gates-have-teeth.sh "pii-config: compose names a file nobody gave"

  Scenario: one file reaches every door
    Given an operator gives install.sh a file of countries
    Then both gateways and the MCP broker read that one file, and none of them can change it
    # -> gates-have-teeth.sh "pii-config: the broker is not told of the file"
    # -> gates-have-teeth.sh "pii-config: the OpenAI door has no mount of it"
    # -> gates-have-teeth.sh "pii-config: a door can write to the file"
    # -> gates-have-teeth.sh "pii-config: a door reads the path of the host"

  Scenario: the file stays until the operator takes it away
    Given a box whose doors read a file of countries
    When install.sh runs again without the setting
    Then the file is kept, and TOKENFUSE_PII_CONFIG=off takes it away
    # -> gates-have-teeth.sh "pii-config: a re-run loses the file"
    # -> gates-have-teeth.sh "pii-config: off leaves the file"

  Scenario: a changed file is read
    Given a door reads its file once, at start
    When install.sh is given a file that says something else
    Then the name of the file changes with it, so compose makes the doors that run anew
    # -> gates-have-teeth.sh "pii-config: a changed file changes nothing the doors have"

  Scenario: a run is cut short after the new file is in place
    Given install.sh stopped before it reached the doors
    When install.sh runs again, with the file or without it
    Then .env still names the new file, the doors do not, and compose makes them anew
    And until then the file the doors run on is still there
    # -> gates-have-teeth.sh "pii-config: a changed file changes nothing the doors have"
    # -> gates-have-teeth.sh "pii-config: the old file goes before the doors are made anew"
    # -> gates-have-teeth.sh "pii-config: the old files are removed before the doors are made anew"
    # -> gates-have-teeth.sh "pii-config: a run takes the file the doors run on"
    # -> gates-have-teeth.sh "pii-config: .env names the file before it is there"

  Scenario: the operator keeps the source beside the copy
    Given the file given to install.sh is /opt/agent-stack/pii/pii.json
    When install.sh runs
    Then only copies it made itself are removed there
    # -> gates-have-teeth.sh "pii-config: the operator's own file in pii/ goes too"

  Scenario: the file holds values the operator allows
    Given a host with accounts beside root
    When install.sh keeps the copy
    Then root and the group the doors run in can read it, and no other account
    # -> gates-have-teeth.sh "pii-config: every account of the host can read the file"
    # -> gates-have-teeth.sh "pii-config: the doors' group is not given the file"
    # -> gates-have-teeth.sh "pii-config: a door runs in another group"
    # -> gates-have-teeth.sh "pii-config: the check of the image cannot read the file"

  Scenario: the mode is off
    Given TOKENFUSE_DLP_PII is off
    When install.sh is given a file of countries
    Then the run says that nothing is looked for
    # -> gates-have-teeth.sh "pii-config: the run says on where the PII mode is off"

  Scenario: the operator's file changes while install.sh runs
    Given install.sh has read the file and judged it
    When the file changes before it is put in place
    Then what is installed is the copy that was judged
    # -> gates-have-teeth.sh "pii-config: the file is read again after it was judged"

  Scenario: a file no door could use is refused while the box is as it was
    Given a file that is missing, too large, no JSON, or names a country tokenfuse has no pack for
    When install.sh runs
    Then it stops before a door is changed, says why, and prints nothing the file holds
    # -> gates-have-teeth.sh "pii-config: a file that is no JSON object is taken"
    # -> gates-have-teeth.sh "pii-config: the file is checked after the first package install"
    # -> gates-have-teeth.sh "pii-config: the gateway image is not asked"
    # -> gates-have-teeth.sh "pii-config: a box with no client key skips the image"
    # -> gates-have-teeth.sh "pii-config: the refusal prints the file"
    # -> gates-have-teeth.sh "pii-config: an image that does not know the setting is taken"
