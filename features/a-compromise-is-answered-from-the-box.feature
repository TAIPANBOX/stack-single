# @decided 2026-12-29 (paraphrased): every secret the installer makes has a rotation class, and after a compromise the
# old keys are moved aside and never deleted. CLAUDE.md invariant 100.
# Scenarios are bound to cases in scripts/gates-have-teeth.sh by name, and
# scripts/features-are-bound.sh holds the binding both ways.
Feature: A secret somebody else had is changed from the box, at every end

  The owner of a box changes what was lost with one command, sees the old value refused, and keeps the old keys to
  check the old record with.

  Scenario: every secret has an answer
    Given the installer makes a secret
    When the owner asks how to change it
    Then the box changes it, or says what to do and where
    # -> gates-have-teeth.sh "minted-secret: the installer makes a secret nobody gave a class"
    # -> gates-have-teeth.sh "minted-secret: a row is taken out of the table"
    # -> gates-have-teeth.sh "minted-secret: an outside secret has no word on what to do"
    # -> gates-have-teeth.sh "minted-secret: compose hands a credential nobody gave a class"
    # -> gates-have-teeth.sh "minted-secret: a service mounts keys nobody gave a class"
    # -> gates-have-teeth.sh "secrets-verb: an entry the operator added is not named"
    # -> gates-have-teeth.sh "secrets-verb: there is no secrets command"

  Scenario: both ends change
    Given a backup of .env was read by somebody else
    When the owner runs `./install.sh secrets rotate --class internal --why 'a backup was read'`
    Then no line of .env, no key file and no plane holds an old value
    # -> gates-have-teeth.sh "secrets-verb: one end is changed and the other is not"
    # -> gates-have-teeth.sh "secrets-verb: a value is changed inside a longer word"
    # -> gates-have-teeth.sh "secrets-verb: the database keeps its old password"
    # -> gates-have-teeth.sh "secrets-verb: a plane that runs with an old value is not looked for"
    # -> gates-have-teeth.sh "secrets-verb: a plane that reads a key file is not started again"
    # -> gates-have-teeth.sh "secrets-verb: the operator's own keys are changed on the box alone"

  Scenario: a stopped plane does not bring the old value back
    Given a plane is stopped, and its container was made with the old value
    When the rotation ends
    Then the container holds the new value and is still stopped
    # -> gates-have-teeth.sh "secrets-verb: a stopped plane keeps the old value"
    # -> gates-have-teeth.sh "secrets-verb: a stopped plane that cannot be made again is passed over"
    # -> gates-have-teeth.sh "secrets-verb: a stopped plane is started"

  Scenario: the old value is refused, and that is seen
    Given every plane was started with the new values
    When a plane still takes the old one, or does not answer
    Then the rotation does not end
    # -> gates-have-teeth.sh "secrets-verb: the old value is not shown to its plane"
    # -> gates-have-teeth.sh "secrets-verb: no answer counts as a refusal"
    # -> gates-have-teeth.sh "secrets-verb: a plane Docker does not show is a clean one"

  Scenario: a rotation that stopped is finished
    Given a rotation stopped half way
    When the owner runs an install, or `./install.sh secrets resume`
    Then the install refuses to start, and the resume ends with the values the rotation had made
    # -> gates-have-teeth.sh "secrets-verb: an install goes on over an open rotation"
    # -> gates-have-teeth.sh "secrets-verb: resume makes a third value"

  Scenario: custody starts again from new roots
    Given a copy of the key directory is in somebody else's hands
    When the owner runs `./install.sh keys rekey` and types the word
    Then the old keys and their state are beside the new ones, and nothing on the box takes an old key
    # -> gates-have-teeth.sh "secrets-verb: a rekey goes on without the word"
    # -> gates-have-teeth.sh "secrets-verb: a rekey deletes the old keys"
    # -> gates-have-teeth.sh "secrets-verb: a rekey leaves the old pins"
    # -> gates-have-teeth.sh "secrets-verb: the old public keys are not kept"
    # -> gates-have-teeth.sh "secrets-verb: a rekey does not wait for the witness"
    # -> gates-have-teeth.sh "minted-secret: the retired keys can be committed"

  Scenario: what is lost is said first, and the way back while there is one
    Given calls wait for a person, and their arguments are sealed to a key that is about to change
    When the owner starts the change
    Then the calls are counted and named before it begins, and a way back is offered only while it exists
    # -> gates-have-teeth.sh "secrets-verb: the held calls are not named"
    # -> gates-have-teeth.sh "secrets-verb: held calls wardryx did not list are none"
    # -> gates-have-teeth.sh "secrets-verb: a way back is offered after the volumes are emptied"
    # -> gates-have-teeth.sh "secrets-verb: what was typed is repeated"

  Scenario: a key a container makes for itself is listed as well
    Given a volume keeps a private key that no line of .env names
    When the operator lists the secrets
    Then its row says where it is and what to do
    # -> gates-have-teeth.sh "minted-secret: a volume nobody said holds no key"
    # -> gates-have-teeth.sh "minted-secret: a webhook is handed to a service"
    # -> gates-have-teeth.sh "minted-secret: a key is made with wg genkey"

  Scenario: an install can put right a plane that keeps a rotation open
    Given the new values are all in .env and one plane does not take them
    When the operator installs with a written reason
    Then the install goes on, and never over a rekey
    # -> gates-have-teeth.sh "secrets-verb: an install goes on over an open rekey"

  Scenario: the operator is told what a change costs and what it leaves
    When a rotation or a rekey runs
    Then it says before it starts what stops, and at the end who still holds an old key
    # -> gates-have-teeth.sh "secrets-verb: a rekey says that nothing was changed"
    # -> gates-have-teeth.sh "secrets-verb: a one-off with an old value is passed over"
    # -> gates-have-teeth.sh "secrets-verb: a peer is not told"
    # -> gates-have-teeth.sh "secrets-verb: what stops is not said at the terminal"

  Scenario: a rekey that was killed early is put back by hand
    When the operator lists the secrets
    Then the list prints the commands that put everything back
    # -> gates-have-teeth.sh "secrets-verb: a killed rekey does not say how to go back"

  Scenario: a rotation that could not be judged does not start
    Given two names hold one value, or a plane is given a value the checks do not know
    Then the change is refused, or the gate is red
    # -> gates-have-teeth.sh "secrets-verb: two names hold one value"
    # -> gates-have-teeth.sh "secrets-verb: the model does not know who holds a value"

  Scenario: a plane that is slow to stop does not end a rekey
    Given Docker lists a plane for a moment after its stop, or an early plane is up again when a later one stops
    When the rekey stops what signs
    Then it stops and looks again for 30 seconds, and moves the keys only when none of them runs
    # -> gates-have-teeth.sh "secrets-verb: a plane Docker still lists for a moment ends the rekey"
    # -> gates-have-teeth.sh "secrets-verb: a plane that never stops is passed over"
    # -> gates-have-teeth.sh "secrets-verb: a plane that is up again is not looked for"
