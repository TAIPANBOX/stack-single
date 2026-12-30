# @decided 2026-12-29 (paraphrased, CLAUDE.md invariants 103 and 104): the identity sweep runs once a day on every box and
# its findings reach the bus; the quality drift check runs on a box that names a baseline.
# Each scenario is bound by name to a case in scripts/gates-have-teeth.sh.
Feature: The governance routines run without anybody starting them

  An install that nobody tuned says which of its agents reaches an admin, has no owner or was never attested, and
  says it again when that changes. Quality drift is checked once a person has chosen what to compare with.

  Scenario: The sweep runs by itself, every day, after a reboot too
    Given a box installed with nothing said about routines
    Then idryx-detect is up, its first pass is made at once and the next one a day later
    # -> gates-have-teeth.sh "routines-run-by-default: the sweep goes back behind a profile"
    # -> gates-have-teeth.sh "routines-run-by-default: the sweep runs once and stops"
    # -> gates-have-teeth.sh "routines-run-by-default: the sweep is not started again after a reboot"
    # -> gates-have-teeth.sh "routines-run-by-default: the idryx pin goes back before --every"

  Scenario: The sweep judges the agents of both doors
    Given an agent that calls only the OpenAI door
    When the sweep runs
    Then that agent is judged as one of the gateway's agents is
    # -> gates-have-teeth.sh "routines-run-by-default: the sweep does not read the OpenAI door"

  Scenario: A finding reaches the person, under the box's own domain
    Given the sweep finds an agent with too much reach
    Then the finding is on the bus in the sweep's own stream, where heraldyx reads it
    And it names the agent under the domain the box was given
    # -> gates-have-teeth.sh "routines-run-by-default: the findings stay in the log"
    # -> gates-have-teeth.sh "routines-run-by-default: the findings carry a fixed trust domain"
    # -> gates-have-teeth.sh "routines-run-by-default: a capital letter in the trust domain reaches idryx"

  Scenario: Only the sweep can write what the sweep found
    Given the identity plane's server and its sweep, two processes of one image
    Then each has a uid and a file of its own
    And the file made ahead for the server's risk levels has no writer yet
    # -> gates-have-teeth.sh "no-plane-writes: idryx serve and the sweep run as one uid"
    # -> gates-have-teeth.sh "no-plane-writes: a file made ahead of its writer is given to another uid"
    # -> gates-have-teeth.sh "no-plane-writes: a reserved file gets a writer and stays reserved"
    # -> gates-have-teeth.sh "bus-names: the reserved risk file gets a writer before a reader knows it"
    # -> gates-have-teeth.sh "bus-writers: the file made ahead of its writer drops out of the table"

  Scenario: The drift check runs where a baseline is named
    Given ROUTINE_VERDRYX_BASELINE names a baseline
    When install.sh runs
    Then verdryx-drift is started, and a plain re-run keeps it
    And a run with the variable empty takes it away
    # -> gates-have-teeth.sh "routines-run-by-default: the drift check starts with no baseline"
    # -> gates-have-teeth.sh "routines-run-by-default: a saved baseline is forgotten on a plain re-run"
    # -> gates-have-teeth.sh "routines-run-by-default: an empty baseline does not take the saved one away"
    # -> gates-have-teeth.sh "routines-run-by-default: the drift profile is never started"
