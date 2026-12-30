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
    Then all three doors are started again
    # -> gates-have-teeth.sh "pii-config: a changed file restarts nothing"

  Scenario: a file no door could use is refused while the box is as it was
    Given a file that is missing, too large, no JSON, or names a country tokenfuse has no pack for
    When install.sh runs
    Then it stops before a door is changed, says why, and prints nothing the file holds
    # -> gates-have-teeth.sh "pii-config: a file that is no JSON object is taken"
    # -> gates-have-teeth.sh "pii-config: the file is checked after the first package install"
    # -> gates-have-teeth.sh "pii-config: the gateway image is not asked"
    # -> gates-have-teeth.sh "pii-config: the refusal prints the file"
    # -> gates-have-teeth.sh "pii-config: an image that does not know the setting is taken"
