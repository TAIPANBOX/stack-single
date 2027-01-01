# @decided 2027-01-01 (paraphrased): a file no scanner reads is refused by default, and whoever installs the stack can choose
# otherwise. CLAUDE.md invariant 108.
# Scenarios are bound to cases in scripts/gates-have-teeth.sh by name; scripts/features-are-bound.sh holds the binding.
Feature: an operator chooses what happens to files nobody reads

  Scenario: nobody chose
    Given nobody set TOKENFUSE_DLP_UNREAD for install.sh
    Then every gateway runs tokenfuse's default, .env has no line for it, and the run says that files are refused
    # -> gates-have-teeth.sh "dlp-unread: a gateway lets files go on by default"
    # -> gates-have-teeth.sh "dlp-unread: the run says that files go on where they are refused"

  Scenario: one word reaches every gateway
    Given an operator runs install.sh with TOKENFUSE_DLP_UNREAD=note
    Then the gateway and the second door let such files go on
    # -> gates-have-teeth.sh "dlp-unread: the second door is forgotten"
    # -> gates-have-teeth.sh "dlp-unread: the word is never written"

  Scenario: a mistyped word stops the installer
    Given an operator runs install.sh with TOKENFUSE_DLP_UNREAD=notes
    Then the installer names the variable and its three words, and nothing is installed
    # -> gates-have-teeth.sh "dlp-unread: a mistyped word is taken"
    # -> gates-have-teeth.sh "dlp-unread: the word is judged after the first package"

  Scenario: an upgrade keeps the choice
    Given a box whose .env lets files go on
    When install.sh runs again and says nothing about it
    Then files still go on
    # -> gates-have-teeth.sh "dlp-unread: a run that says nothing takes the word away"

  Scenario: a gateway image of the operator's own that is older
    Given TOKENFUSE_IMAGE names a tokenfuse from before 1.43.0, which passes over the word
    When install.sh runs with refuse
    Then it stops before it changes the gateway, and with any other word it says that every file goes on
    # -> gates-have-teeth.sh "dlp-unread: an image from before the setting is taken with refuse"
    # -> gates-have-teeth.sh "dlp-unread: the gateway image is not asked"
    # -> gates-have-teeth.sh "dlp-unread: a first install does not ask the gateway image"

  Scenario: a word written into .env by hand
    Given a word in .env that tokenfuse does not start on
    When install.sh runs
    Then it stops before it changes anything, and a good word given to the run replaces the bad one
    # -> gates-have-teeth.sh "dlp-unread: a bad word left in .env is taken"
    # -> gates-have-teeth.sh "dlp-unread: a line with export in front is passed over"
    # -> gates-have-teeth.sh "dlp-unread: a second line is written beside the first"
