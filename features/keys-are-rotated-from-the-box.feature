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
    # -> gates-have-teeth.sh "keys-verb: a set that still holds the revoked key counts as clean"

  Scenario: a key is taken away while policy.yaml is broken
    Given wardryx would not start again with the policy.yaml on the box
    When the owner revokes a key it accepts
    Then wardryx is left running, and the key is called refused only after wardryx has read its keys again
    # -> gates-have-teeth.sh "keys-verb: wardryx is restarted on a policy.yaml it refuses"
    # -> gates-have-teeth.sh "keys-verb: a read that failed is taken for a read"

  Scenario: the witness knows the root
    Given the witness compares its pin with every key custody serves for the root
    When the root is rotated or one of its keys is revoked
    Then the pin is that whole set, retired keys included
    # -> gates-have-teeth.sh "keys-verb: the witness is pinned to the pair that signs"

  Scenario: somebody put a key of their own in custody
    Given custody serves a key of the root that no change of this box made, or no longer serves one it approved
    When the root is rotated or one of its keys is revoked
    Then that key is named and no pin moves, and it can be taken away with the same command
    # -> gates-have-teeth.sh "keys-verb: a planted key is there before the change"
    # -> gates-have-teeth.sh "keys-verb: a planted key comes during the change"
    # -> gates-have-teeth.sh "keys-verb: resume approves what custody serves by then"
    # -> gates-have-teeth.sh "keys-verb: a second change makes a first pin beside an open one"
    # -> gates-have-teeth.sh "keys-verb: the first pin is not called one"

  Scenario: a key of the root waits to be taken away while another one is
    Given a revocation was cut off before custody was asked
    When another key of the root is revoked, and the owner resumes
    Then the key that waits is in no approved set and in no pin, and both are gone at the end
    # -> gates-have-teeth.sh "keys-verb: an open revocation explains a key that is still served"
    # -> gates-have-teeth.sh "keys-verb: a key that waits to go is approved with the rest"
    # -> gates-have-teeth.sh "keys-verb: resume finishes one revocation before it asks for the other"

  Scenario: Docker does not answer
    Given Docker does not say whether a plane runs
    When a key that plane can hold is taken away
    Then the command waits, and then stops with the change open
    # -> gates-have-teeth.sh "keys-verb: a Docker that does not answer means it does not run"
    # -> gates-have-teeth.sh "keys-verb: a check of policy.yaml that did not run is a pass"
    # -> gates-have-teeth.sh "keys-verb: an empty answer holds no revoked key"

  Scenario: custody says no over a change it made
    Given custody made a new key, and did not write its announcement or did not rotate the other half
    When the change goes on
    Then custody is asked again until it owes nothing, and a change it never announces is closed as that
    # -> gates-have-teeth.sh "keys-verb: one 409 over a half that has not moved ends it"
    # -> gates-have-teeth.sh "keys-verb: a key that signs is asked for again"
    # -> gates-have-teeth.sh "keys-verb: an announcement that never comes blocks the next rotation"
    # -> gates-have-teeth.sh "keys-verb: a revocation custody has begun is not asked for again"

  Scenario: the change is on the record
    Given custody announces the change and the witness signs a head over the stream
    When the head does not cover the announcement yet
    Then the change is not called done
    # -> gates-have-teeth.sh "keys-verb: a change ends without the witness"
    # -> gates-have-teeth.sh "keys-verb: a witness entry nobody signed yet counts"
    # -> gates-have-teeth.sh "keys-verb: a revocation ends without the witness"

  Scenario: the change stops half way
    Given the run was cut off after any one of its steps
    When the owner runs `./install.sh keys resume`
    Then it does what is left, and custody makes no key twice
    # -> gates-have-teeth.sh "keys-verb: custody is asked before the journal knows"
    # -> gates-have-teeth.sh "keys-verb: half a root is taken for the whole"
    # -> gates-have-teeth.sh "keys-verb: a journal line that cannot be read is skipped"

  Scenario: something on the box is not well
    Given a plane that does not start or does not do its work, a full disk, or a compose override
    When a key is changed
    Then the change stops with what is wrong and stays open, and what was running keeps running
    # -> gates-have-teeth.sh "keys-verb: a plane that keeps restarting counts as running"
    # -> gates-have-teeth.sh "keys-verb: a pin an override replaces counts as in place"
    # -> gates-have-teeth.sh "keys-verb: a full disk at the last line is not noticed"
    # -> gates-have-teeth.sh "keys-verb: what wardryx read is not looked at"
    # -> gates-have-teeth.sh "keys-verb: a set without the key that signs counts as published"
    # -> gates-have-teeth.sh "keys-verb: a seal that signs nothing counts as signed"

  Scenario: two runs at once
    Given a key change is running
    When another one, or an install, is started
    Then it is refused and changes nothing
    # -> gates-have-teeth.sh "keys-verb: two key changes run at once"
    # -> gates-have-teeth.sh "keys-verb: an install runs beside a key change"
    # -> gates-have-teeth.sh "keys-verb: the lock goes through a link"

  Scenario: an install through a pipe over a box
    Given the piped script hands over to the install.sh of the tree it verified
    When that one takes the lock
    Then nobody holds it, and the install goes on
    # -> gates-have-teeth.sh "keys-verb: a piped install locks out its own child"

  Scenario: an install over a box with a key change that is open
    Given the tree it copies can hold the journal, the keys and the policy of another box
    When the install runs, or the owner asks for the status
    Then the journal is this box's own and the open change is named
    # -> gates-have-teeth.sh "keys-verb: a copied tree brings the files of another box"
    # -> gates-have-teeth.sh "keys-verb: a file of the tree is not copied"
    # -> gates-have-teeth.sh "keys-verb: a file an operator left in the checkout is dropped in silence"
    # -> gates-have-teeth.sh "keys-verb: status does not name an open change"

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

  Scenario: the ML-DSA-65 half of the root is revoked by its kid
    Given custody runs keyryx 0.2.4, whose command line takes a kid that begins with mldsa65:
    When a person revokes that half, or rekeys the box after a compromise
    Then custody is asked for it by its kid, and the pins move as they do for the other half
    # -> gates-have-teeth.sh "keys-verb: an ML-DSA half is refused again"
    # -> gates-have-teeth.sh "secrets-verb: rekey passes over the ML-DSA halves"

  Scenario: a custody older than keyryx 0.2.4 refuses the ML-DSA-65 half
    Given KEYRYX_IMAGE names a custody whose command line takes no colon
    When a person revokes that half
    Then the change is closed as refused, nothing moves, and the message names how to get on
    # -> gates-have-teeth.sh "keys-verb: an older custody's refusal names no way out"
    # -> gates-have-teeth.sh "keys-verb: keyryx is pinned back to v0.2.3"
    # -> gates-have-teeth.sh "secrets-verb: an older custody's ML-DSA refusals are not named"

  Scenario: a closed shell umask closes nothing a container reads
    Given the shell that runs the installer has umask 077
    When the box is re-keyed
    Then every file and directory has the mode and owner it has under umask 022
    # -> gates-have-teeth.sh "secrets-verb: a first install takes its modes from the caller's shell"
    # -> gates-have-teeth.sh "secrets-verb: a re-key under umask 077 closes custody's socket directories"
