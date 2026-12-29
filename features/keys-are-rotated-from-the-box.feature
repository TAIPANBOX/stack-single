# @decided 2026-12-29 (paraphrased): a key change is one command on the box that also moves the box's pins, asks
# every verifier and leaves a journal line and an event the witness has covered. CLAUDE.md invariant 99.
# Scenarios are bound to cases in scripts/gates-have-teeth.sh by name, and
# scripts/features-are-bound.sh holds the binding both ways.
Feature: A key is rotated or revoked from the box with one command

  The owner of a box changes a key custody holds, and nothing on the box is left with a key nobody accepts:
  not at the end, and not when the change stops half way.

  Scenario: a key is rotated
    Given custody signs the record's roots with one key and still publishes a retired one
    When the owner runs `./install.sh keys rotate trailryx-root --why 'the yearly change'`
    Then the box pins the key that signs now, and only once it signs
    # -> gates-have-teeth.sh "keys-verb: the pin is the first key of the set, which is a retired one"
    # -> gates-have-teeth.sh "keys-verb: the pin moves before the new key signs"
    # -> gates-have-teeth.sh "keys-verb: the old pin stays beside the new one"

  Scenario: a key is taken away
    Given a verifier keeps the key set it read, for as long as custody is out of its reach
    When the owner revokes a key
    Then every plane that holds the set starts again and no set on the box holds the key
    # -> gates-have-teeth.sh "keys-verb: a revocation leaves the verifier running"
    # -> gates-have-teeth.sh "keys-verb: a revocation forgets the doors"

  Scenario: the change is on the record
    Given custody announces the change and the witness signs a head over the stream
    When the head does not cover the announcement yet
    Then the change is not called done
    # -> gates-have-teeth.sh "keys-verb: a change ends without the witness"
    # -> gates-have-teeth.sh "keys-verb: a witness entry nobody signed yet counts"

  Scenario: the change stops half way
    Given the run was cut off after any one of its steps
    When the owner runs `./install.sh keys resume`
    Then it does what is left, and asks custody for nothing twice
    # -> gates-have-teeth.sh "keys-verb: custody is asked before the journal knows"
    # -> gates-have-teeth.sh "keys-verb: a rotation that waits is asked for again"
    # -> gates-have-teeth.sh "keys-verb: half a root is taken for the whole"
    # -> gates-have-teeth.sh "keys-verb: a journal line that cannot be read is skipped"

  Scenario: something on the box is not well
    Given a plane that does not start, a policy.yaml wardryx refuses, a full disk, or a compose override
    When a key is changed
    Then the change stops with what is wrong and stays open, and what was running keeps running
    # -> gates-have-teeth.sh "keys-verb: a plane that keeps restarting counts as running"
    # -> gates-have-teeth.sh "keys-verb: a pin an override replaces counts as in place"
    # -> gates-have-teeth.sh "keys-verb: wardryx is restarted on a policy.yaml it refuses"
    # -> gates-have-teeth.sh "keys-verb: a full disk at the last line is not noticed"

  Scenario: two runs at once
    Given a key change is running
    When another one, or an install, is started
    Then it is refused and changes nothing
    # -> gates-have-teeth.sh "keys-verb: two key changes run at once"
    # -> gates-have-teeth.sh "keys-verb: an install runs beside a key change"

  Scenario: what was typed is wrong
    Given a name nobody has, a kid with a slash in it, or no reason
    When the command is run
    Then nothing is changed, and what was typed is not repeated
    # -> gates-have-teeth.sh "keys-verb: a name nobody has is asked about"
    # -> gates-have-teeth.sh "keys-verb: a change needs no reason"

  Scenario: nothing secret is shown
    Given a container's environment holds the box's secrets
    When the command checks the pin a plane runs with
    Then docker answers yes or nothing, and no secret leaves it
    # -> gates-have-teeth.sh "keys-verb: a container's whole environment leaves docker"

  Scenario: there is nothing to judge, or nothing wrong
    Given the gate runs the real command against a model of the box
    When the command is not there, or there is no stack to run it on, it says it measured nothing; when a comment changes, it passes
    Then neither verdict is given on nothing
    # -> gates-have-teeth.sh "keys-verb: there is no keys command"
    # -> gates-have-teeth.sh "keys-verb: there is no compose.yaml (measured nothing)"
    # -> gates-have-teeth.sh "keys-verb: the witness is never handed its pin"
    # -> gates-have-teeth.sh "keys-verb: a reworded comment is not a fault"
