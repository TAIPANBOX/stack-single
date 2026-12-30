# @decided 2026-11-07 (paraphrased): a tool call of an agent nothing grants is held for a person on a
# default box, model calls pass, only an explicit grant lifts the hold, and an existing box stops the
# upgrade with a list and changes nothing.
# Each scenario is bound by name to a case in scripts/gates-have-teeth.sh.
Feature: A tool call nothing grants waits for a person

  On a box where nobody chose anything, an agent's tool call waits for a person until
  something grants that agent that tool. Its model calls go on as before. An owner gives
  an agent a tool from the box in one command, and a box that already runs agents is told
  what would stop before anything on it changes.

  Scenario: A tool call of an agent nothing grants is held for a person
    Given a box installed with nothing said about tool calls
    When an agent nothing grants calls a tool
    Then wardryx holds the call for a person
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the floor is written as a word wardryx refuses"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the block is never written"

  Scenario: A model call of the same agent passes
    Given the same agent
    When it calls a model
    Then the call passes
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a seed grants every agent"

  Scenario: An agent id with no scheme is held and cannot be granted
    Given an agent whose id has no agent:// scheme
    When it calls a tool
    Then the call is held
    And agent-allow refuses to name it
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the floor narrows to agent ids with a scheme"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: agent-allow takes a target with no trust domain"

  Scenario: A rule that only restricts an agent does not end the hold
    Given the starter rules on the fire-drill identities, and a seed that grants them
    When a seed loses its grant
    Then their tool calls wait for a person, restrictions or not
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the drills lose their seed"

  Scenario: A drill's name is not a grant by itself
    Given grant-drills lets the fire-drill identities call every tool
    When a call names one of them with no identity behind the name, or in an agent token
    Then it is denied, and the drills themselves, which come with a static key, are answered
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the drills' grant takes any identity source"

  Scenario: The stack's own checks keep working
    Given a box with the typed plane
    When the installer asks its own question through the broker's static key
    Then the call passes, and that id can call nothing else
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the install-check seed is gone"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the install-check seed asks for an agent token"

  Scenario: An operator's web tools are granted under egress and nowhere else
    Given a box that reads the web
    When the operator agent fetches a page and scopyx asks about the same fetch
    Then both pass
    And a static key that names the operator is refused
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the web grant denies scopyx's question"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the web grant lets a static key borrow the name"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the web grant is on every box"

  Scenario: Felyx and CostCrew get nothing
    Given two services that make model calls only
    Then neither has a grant
    # -> gates-have-teeth.sh "tool-hold-is-seeded: felyx gets a grant it does not need"

  Scenario: TOOL_HOLD=0 removes the block and the operator's lines stay
    Given a box with the hold on and lines of the operator's own
    When it runs with TOOL_HOLD=0
    Then the block and every grant it wrote are gone
    And the operator's lines are byte for byte what they were
    # -> gates-have-teeth.sh "tool-hold-is-seeded: TOOL_HOLD=0 leaves the block"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a broken marker costs the operator lines"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a comment outside the markers is not a fault"

  Scenario: A second run changes nothing
    Given a box with all three managed blocks
    When the installer runs again
    Then policy.yaml is byte for byte what it was and wardryx is not restarted
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the block moves on every run"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a changed block does not restart wardryx"

  Scenario: A box with an ungranted caller stops the upgrade and changes nothing
    Given a box whose history holds a tool call of an agent outside the seeds
    When this release is run on it
    Then the run stops with the agent, the tool, the count and when last
    And it says how to grant and how to set TOOL_HOLD=0
    And no file changes and the journal has no line of it
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the replay check is gone"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the question comes after the journal's first line"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a stopped run keeps the image it pulled"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the question leaves the seeds out"

  Scenario: A history that could not be asked is not a clean one
    Given a box whose decisions could not be replayed
    When this release is run on it
    Then the run stops and says how much could not be asked
    # -> gates-have-teeth.sh "tool-hold-is-seeded: unexamined decisions read as nothing to hold"

  Scenario: A line left in a file does not answer for a person
    Given TOOL_HOLD=1 in .env and a list that would stop the run
    Then the run stops all the same
    # -> gates-have-teeth.sh "tool-hold-is-seeded: .env answers for a person"

  Scenario: Text a caller wrote is never printed to paste
    Given a recorded agent id that a shell would run
    Then the table shows it and no command names it
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a hostile id is printed to paste"

  Scenario: A grant made while the box was on the old release is in the question
    Given a grant in wardryx's store
    When the installer asks again
    Then that agent is off the list
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the store is left out of the question"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: an empty store breaks the question"

  Scenario: An operator gives an agent a tool from the box and the hold ends with no restart
    Given an agent whose tool call is held
    When the owner runs agent-allow with a reason
    Then the next call passes, wardryx did not restart, and policy_updated is on the record
    And the admin key was on no command line
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the admin key goes on a command line"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: agent-allow goes on with no reason"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a second grant replaces the first"

  Scenario: The widest grant says so
    When the owner runs agent-allow with all
    Then the command prints a warning
    # -> gates-have-teeth.sh "tool-hold-is-seeded: all gives no warning"

  Scenario: status says whether the floor is on and how many grants there are
    When status runs
    Then one line says it, read from the file, the store and what wardryx loaded
    # -> gates-have-teeth.sh "tool-hold-is-seeded: status prints no line"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: nothing reads what wardryx loaded"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: what wardryx loaded is read off the bus again"

  Scenario: A new box grants a held call only to a person who opened its arguments
    Given a box with no policy.yaml and a console that can show a call
    When the installer writes the starter policy
    Then the floor says require_preview: true and the pinned wardryx loads it
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a new box's floor does not ask for the preview"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the preview key is made after the policy file"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a first run cut short forgets that the box is new"

  Scenario: A new box with previews off does not ask for one
    Given a box with no policy.yaml and a console that cannot make a preview key
    Then the field is left out and one line says so
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a new box with previews off asks for one all the same"

  Scenario: A policy file that is already there is not changed for it
    Given a box from an earlier release
    Then its policy.yaml stays byte for byte and one line says what to add
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a policy file that was there is rewritten to ask for the preview"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a box from an earlier release is not told what to add"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a run that changed the file says it did not"

  Scenario: A demand a person wrote is never dropped in silence
    Given a floor that asks for the preview in any form YAML has
    When the installer runs again, or the hold is turned off and on
    Then the floor still asks
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a demand in a form the installer does not know is dropped"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the hold turned off and on forgets that it asked"

  Scenario: A person who takes the demand off is told once and not asked again
    Given a floor that asks for the preview, and a person who writes false or takes the line out
    When the installer runs again, and again
    Then the first run says that the block no longer asks and the next ones say nothing
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a person who took the preview off is asked on every run"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a demand that is gone goes by without a word"

  Scenario: The block is written whole or not at all
    When the installer fails half way through the block
    Then policy.yaml stays as it was and the run stops
    # -> gates-have-teeth.sh "tool-hold-is-seeded: half a block is written"

  Scenario: A rule of the operator's that lets an agent by is named
    Given a rule on agent://*, which an id with no scheme passes by
    Then one line names it and the file is not changed
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a rule that lets an id with no scheme by is not named"

  Scenario: The pin is one pin
    Given the image install.sh asks with and the image compose.yaml runs
    Then they are one digest, of 2.6.0 or later
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the question runs another image"
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the pin goes below 2.6.0"

  Scenario: A wardryx that cannot load the block leaves the file alone
    Given a box whose wardryx refuses when_no_grant
    Then policy.yaml is left as it was and the run says what wardryx said
    # -> gates-have-teeth.sh "tool-hold-is-seeded: a wardryx that refuses the file gets it anyway"

  Scenario: CI's identity is the workflow's business
    Given the identity CI asks with
    Then its grant is a file of its own and no box seeds it
    # -> gates-have-teeth.sh "tool-hold-is-seeded: the installer seeds CI's identity"

  Scenario: The gate refuses to report on nothing
    Given the block is gone from install.sh
    Then the gate says it measured nothing
    # -> gates-have-teeth.sh "tool-hold-is-seeded: no block measured nothing"
