# @decided 2026-12-29 (paraphrased, CLAUDE.md invariant 105): the path of a held call is documented and shown on a real box.
# Each scenario is bound by name to a case in scripts/gates-have-teeth.sh.
Feature: A held tool call is approved once, by a person who saw it

  An agent asks for a tool nothing grants it. A person reads what it asks, says yes, and the agent simply asks again.
  That yes covers this call, one time.

  Scenario: The agent repeats the call and it passes once
    Given a tool call held for a person
    When the person opens its arguments and approves it, and the agent sends the same call again
    Then the call passes, with nothing copied to the agent
    And the next repeat is held under an approval of its own
    # -> gates-have-teeth.sh "a-held-call-passes-once: the walk stops looking at the second repeat"
    # -> gates-have-teeth.sh "a-held-call-passes-once: the walk never repeats the approved call"

  Scenario: One yes does not open another call
    Given an approval waiting for its call
    When the agent calls the same tool with other arguments
    Then that call is held
    # -> gates-have-teeth.sh "a-held-call-passes-once: the walk does not try other arguments"

  Scenario: Nobody approves what they were not shown
    Given a box installed new
    Then an admin key alone approves nothing
    And a person who did not open the arguments approves nothing
    And a call whose arguments are too long to be shown is approved by nobody
    # -> gates-have-teeth.sh "a-held-call-passes-once: the walk does not try a bare key"
    # -> gates-have-teeth.sh "a-held-call-passes-once: the walk does not try an unread call"
    # -> gates-have-teeth.sh "a-held-call-passes-once: the walk does not try a call too long to show"

  Scenario: The path is walked on the box people get, and told as it is
    Given a pull request
    Then the install workflow walks the path on the box it installed
    And the documentation tells the same path
    # -> gates-have-teeth.sh "a-held-call-passes-once: the workflow stops walking the path"
    # -> gates-have-teeth.sh "a-held-call-passes-once: the document forgets that the pass is one"
