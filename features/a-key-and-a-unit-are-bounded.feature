# @decided 2026-12-10 (paraphrased): the launcher puts a rate on every key and a monthly budget on every unit it
# mints, as the cluster launcher does, with defaults of 2 calls a second, a bucket of 10 and 8 in flight, and says
# that the run id stays the caller's. CLAUDE.md invariant 93.
# Scenarios are bound by name to cases in scripts/gates-have-teeth.sh.
Feature: a key and a unit are bounded

  Scenario: every gateway rates each key
    Given the gateway and the OpenAI door
    When the stack runs
    Then each admits a key at 2 calls a second, a bucket of 10 and 8 calls in flight unless the operator says otherwise
    # -> gates-have-teeth.sh "keys-and-units: the gateway loses its per-key rate"
    # -> gates-have-teeth.sh "keys-and-units: the OpenAI door's calls in flight are unbounded"
    # -> gates-have-teeth.sh "keys-and-units: the default rate becomes 200 a second"

  Scenario: a limit the gateway would refuse stops the run, unprinted
    Given a rate of 0, a word, or a unit budget the minted map cannot carry
    When the installer runs
    Then it stops before anything is installed, names the setting, and does not print its value
    # -> gates-have-teeth.sh "keys-and-units: a rate of 0 is taken"
    # -> gates-have-teeth.sh "keys-and-units: a refused rate is printed"
    # -> gates-have-teeth.sh "keys-and-units: UNIT_BUDGETS may name unit peer"
    # -> gates-have-teeth.sh "keys-and-units: a unit budget of 0 is taken"
    # -> gates-have-teeth.sh "keys-and-units: mint_resolve does not check UNIT_BUDGETS"

  Scenario: a limit given is kept for the next run
    Given KEY_RPS, KEY_BURST, KEY_CONCURRENCY or UNIT_BUDGETS on a run
    When the installer writes .env
    Then the value is there for the next run
    # -> gates-have-teeth.sh "keys-and-units: a limit given is not kept for the next run"
    # -> gates-have-teeth.sh "keys-and-units: the .env copy is made outside a private directory"

  Scenario: every minted unit carries a monthly budget
    Given a box whose keys the installer mints
    When the installer writes the identity map
    Then every unit carries a budget, the defaults unless UNIT_BUDGETS moves one
    # -> gates-have-teeth.sh "keys-and-units: the agents' unit is minted with no budget"
    # -> gates-have-teeth.sh "keys-and-units: UNIT_BUDGETS is ignored by the mint"

  Scenario: the run id stays the caller's, and the README says what bounds it
    Given a caller that names a new run on every call
    When an operator reads the README
    Then it says the run id stays the caller's and that the key's rate and the unit's month bound it
    # -> gates-have-teeth.sh "keys-and-units: the README forgets who chooses the run id"
