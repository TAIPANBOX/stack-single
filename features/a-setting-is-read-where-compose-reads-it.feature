# CLAUDE.md invariant 109.
# Scenarios are bound to cases in scripts/gates-have-teeth.sh by name; scripts/features-are-bound.sh holds the binding.
Feature: a setting is read where compose reads it

  Scenario: two lines of one setting
    Given a .env with TOKENFUSE_FIREWALL=shadow and, further down, TOKENFUSE_FIREWALL=enforce
    When install.sh runs
    Then it judges the last line, which is the one the containers run on
    # -> gates-have-teeth.sh "env-reader: the first line of a name wins"
    # -> gates-have-teeth.sh "env-reader: one reader of its own"

  Scenario: a line written for a shell
    Given a .env with export KEY_RPS="5", blanks in front of it, or the line ends of another system
    Then install.sh reads 5, as compose does, and adds no default beside the line
    # -> gates-have-teeth.sh "env-reader: a line with export is passed over"
    # -> gates-have-teeth.sh "env-reader: a plain value keeps the CR of its line"
    # -> gates-have-teeth.sh "env-reader: a default is added beside export"

  Scenario: a .env saved without its last line break
    When install.sh adds a default of a new release
    Then the default is a line of its own
    # -> gates-have-teeth.sh "env-reader: a default runs on from a last line with no line break"

  Scenario: a run that is given a new value
    Given a .env with several lines of the setting, in any form
    When install.sh writes the value
    Then one line of it is left, and every other line is as it was
    # -> gates-have-teeth.sh "env-reader: a write leaves the old lines"

  Scenario: an upgrade changes the role of one key
    Then the line stays where it stood, and so does every other
    # -> gates-have-teeth.sh "wardryx-gateway-key: the migrated line moves to the end of .env"

  Scenario: a .env that cannot be read
    Then the run stops, and the file is as it was
    # -> gates-have-teeth.sh "env-reader: a .env that cannot be read is written over"

  Scenario: the disk is full while .env is written
    Then the old file stands whole, and no copy of it is left
    # -> gates-have-teeth.sh "env-reader: a write stands in .env before it is whole"

  Scenario: a password that ends in a backslash
    Then it is refused in words, because compose would refuse the whole .env for it
    # -> gates-have-teeth.sh "env-reader: a value that ends in a backslash is written"

  Scenario: a file that compose and the shell read differently
    Given a .env with "a\nb" between double quotes, or NAME = value with blanks
    Then every command stops and names the line, agent-list too
    # -> gates-have-teeth.sh "env-sources-cleanly: a backslash and a letter in double quotes is let through"
    # -> gates-have-teeth.sh "tool-hold: agent-list goes on with a .env compose reads another way"

  Scenario: a key list with no key in it
    Then the broker is not given it as a secret
    # -> gates-have-teeth.sh "env-reader: a TYPRYX_KEYS with no = is taken for a key"

  Scenario: the next setting
    Given somebody adds a setting to install.sh and looks it up with grep
    Then env-has-one-reader.sh fails and names the line
    # -> gates-have-teeth.sh "env-reader: a new line looks a name up by itself"
    # -> gates-have-teeth.sh "env-reader: the path of .env goes through a variable"
    # -> gates-have-teeth.sh "env-reader: a line is appended to .env by itself"
    # -> gates-have-teeth.sh "env-reader: a loop reads .env"
    # -> gates-have-teeth.sh "env-reader: an allowed function looks a name up too"
