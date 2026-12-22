Feature: The policy file is read before the swap
  wardryx reads policy.yaml once, at start, and the doors refuse every call without it. A line the new
  wardryx does not accept must be found while the old one still answers (CLAUDE.md invariant 95).

  Scenario: A file the new wardryx refuses stops the run
    Given a running box and a policy.yaml with a line the wardryx this run starts does not accept
    When the operator runs install.sh
    Then the run stops before any container is replaced
    And it prints everything wardryx said, with the path of the operator's own file
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: nothing asks"
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: the question comes after the swap"
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: a restart comes before the question"
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: a refusal is a note"
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: a refusal keeps the first line alone"

  Scenario: The file read is the file wardryx starts with
    Given the installer keeps blocks of its own in policy.yaml
    Then the question is asked after the last of them is written, as the user wardryx runs as
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: the question comes before the last block"
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: the file is read as another user"
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: a comment that names the function is not a fault"

  Scenario: A stopped run gives the file back
    Given a run that changed one of its own blocks
    When wardryx refuses the file
    Then policy.yaml is byte for byte what it was, so the next run restarts wardryx for the change
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: a stopped run keeps its block"
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: the file comes back without its last newlines"
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: the hold's stop keeps another block"

  Scenario: A stopped run installs nothing the next one would miss
    Given a run that also brings a new identity map
    When wardryx refuses the policy file
    Then the map is not in place yet, so the next run installs it and restarts the gateway
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: a map is installed before the question"

  Scenario: A block of the installer is not the operator's fault
    Given a wardryx image too old for a block this run writes
    Then the stop says the file loads without it, and does not ask for a correction
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: the installer's block is blamed on the operator"

  Scenario: The tool hold is not blamed for the operator's line
    Given a box whose file does not carry the tool hold yet, and a line of the operator's wardryx refuses
    Then the stop names that line and does not advise turning the hold off
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: the operator's line is blamed on the hold"

  Scenario: A question Docker could not put is not an answer
    Given Docker cannot run the image
    Then the run goes on and says it does not know
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: docker's own failure stops a run"

  Scenario: The gate refuses to report on nothing
    Given the question is gone from install.sh
    Then the gate says it measured nothing
    # -> gates-have-teeth.sh "policy-is-read-before-the-swap: no question measured nothing"
