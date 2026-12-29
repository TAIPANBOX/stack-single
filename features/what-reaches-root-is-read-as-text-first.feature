# CLAUDE.md invariant 101. @claude 2026-12-29: install.sh runs as root, reads .env and asks an outside
# service for the box's address. Each scenario is bound by name to a case in scripts/gates-have-teeth.sh.
Feature: what reaches the installer from outside is text until it has been read

  Scenario: an answer that is not an address is dropped
    Given the service asked for the box's public address answers with an address and something more
    When the installer writes .env
    Then it writes the first address this host lists, and says the answer was dropped
    # -> gates-have-teeth.sh "env-sources-cleanly: the service's answer is taken as it came"
    # -> gates-have-teeth.sh "env-sources-cleanly: an address may be followed by more"
    # -> gates-have-teeth.sh "env-sources-cleanly: an IPv6 address of any length passes"
    # -> gates-have-teeth.sh "env-sources-cleanly: this host's own list is taken as it came"
    # -> gates-have-teeth.sh "env-sources-cleanly: a private address from outside is taken"

  Scenario: a box with no way out still installs
    Given neither the service nor the host names an address
    When the installer looks for one
    Then it goes on with loopback and tells the operator to set WG_ENDPOINT_HOST
    And it issues no device, and the next run that finds an address writes it in place of the loopback
    # -> gates-have-teeth.sh "env-sources-cleanly: a machine with no address stops the install"
    # -> gates-have-teeth.sh "env-sources-cleanly: a placeholder endpoint is not marked"
    # -> gates-have-teeth.sh "env-sources-cleanly: an endpoint the operator set is rewritten"
    # -> gates-have-teeth.sh "env-sources-cleanly: the operator's own endpoint is called a placeholder"
    # -> gates-have-teeth.sh "root-temp-files: a device is issued with loopback as its endpoint"

  Scenario: a .env that would run something is refused, and none of it runs
    Given a line of .env the shell would run part of, written by anyone, in any release
    When the installer reads the file
    Then it stops before it has changed anything, names the line and the variable, and prints no value
    # -> gates-have-teeth.sh "env-sources-cleanly: the preflight does not judge .env"
    # -> gates-have-teeth.sh "env-sources-cleanly: a line joined to the next by a backslash passes"
    # -> gates-have-teeth.sh "env-sources-cleanly: the operator's file is sourced and not the one written from it"
    # -> gates-have-teeth.sh "env-sources-cleanly: the settings are sourced in the caller's locale"
    # -> gates-have-teeth.sh "env-sources-cleanly: a refusal names a piece of a password"
    # -> gates-have-teeth.sh "env-sources-cleanly: the stop on a .env that is not values only removed"
    # -> gates-have-teeth.sh "env-sources-cleanly: a substitution in double quotes passes"
    # -> gates-have-teeth.sh "env-sources-cleanly: backticks in double quotes pass"
    # -> gates-have-teeth.sh "env-sources-cleanly: the closing brace of a variable is not looked for"
    # -> gates-have-teeth.sh "env-sources-cleanly: a line that is no assignment passes"
    # -> gates-have-teeth.sh "env-sources-cleanly: a second word after a value passes"
    # -> gates-have-teeth.sh "env-sources-cleanly: the judge prints the line it refuses"

  Scenario: status judges the same file and changes nothing
    Given a .env the shell would run part of
    When a person runs status
    Then status says it could not measure, and nothing of the file ran
    # -> gates-have-teeth.sh "env-sources-cleanly: status goes on with a .env that was refused"

  Scenario: an installed box upgrades with no step by hand
    Given a .env an earlier release wrote with a bare value in it, and a comment the operator put after a value
    When the installer runs again
    Then each setting has the value the shell gave it, the comment stays a comment, and the file is not changed
    # -> gates-have-teeth.sh "env-sources-cleanly: a quote inside a value is written out as it is"
    # -> gates-have-teeth.sh "env-sources-cleanly: a comment after a value is refused"
    # -> gates-have-teeth.sh "env-sources-cleanly: the bare value an earlier release wrote is refused"
    # -> gates-have-teeth.sh "env-sources-cleanly: the lines of a value are run together"

  Scenario: a line of .env sets a setting and nothing of the installer's own
    Given a line that names a variable of the installer or of the shell
    When the installer reads the file
    Then that name keeps the value it had, and compose still reads the line
    # -> gates-have-teeth.sh "env-sources-cleanly: a line sets a name that is no setting"
    # -> gates-have-teeth.sh "env-sources-cleanly: the installer's own image may be set in .env"
    # -> gates-have-teeth.sh "env-sources-cleanly: a setting compose reads is not in the list"

  Scenario: the file that is read is the box's own
    Given a link in place of .env, or a file that belongs to another user or that others can write
    When the installer reads it
    Then it stops and says why
    # -> gates-have-teeth.sh "env-sources-cleanly: a link is followed"
    # -> gates-have-teeth.sh "env-sources-cleanly: another user's file is read"
    # -> gates-have-teeth.sh "env-sources-cleanly: a file others can write is read"
    # -> gates-have-teeth.sh "env-sources-cleanly: the name is not compared with the open file"
    # -> gates-have-teeth.sh "env-sources-cleanly: a file that cannot be read is refused with no reason"

  Scenario: a .env saved by another editor is read as compose reads it
    Given a .env with CR LF line ends, or a byte order mark on a line of its own or before a comment
    When the installer reads the file
    Then each setting has the value compose reads
    # -> gates-have-teeth.sh "env-sources-cleanly: the CR of a line end stays in the value"
    # -> gates-have-teeth.sh "env-sources-cleanly: a byte order mark is not taken off"
    # -> gates-have-teeth.sh "env-sources-cleanly: a setting behind a byte order mark is read past"
    # -> gates-have-teeth.sh "env-sources-cleanly: a check reads a line of .env with its CR"

  Scenario: an address in a device's config is an address or a name
    Given a WG_ENDPOINT_HOST the operator set to a host name or an IPv6 address
    When the installer runs
    Then it is taken as it is, and anything that is neither is refused
    # -> gates-have-teeth.sh "env-sources-cleanly: a device's endpoint is not judged"
    # -> gates-have-teeth.sh "env-sources-cleanly: a name with a line break is a host name"

  Scenario: a value is never part of a command
    Given a value in .env that holds a quote
    When a check runs, or a helper writes it to .env
    Then the check names the variable, and the helper refuses what it cannot quote
    # -> gates-have-teeth.sh "env-sources-cleanly: a check carries a key's value"
    # -> gates-have-teeth.sh "env-sources-cleanly: a writer takes a value that closes its quote"
    # -> gates-have-teeth.sh "env-sources-cleanly: typed_set_env takes a quote"
    # -> gates-have-teeth.sh "env-sources-cleanly: a quoted default may hold a quote"
    # -> gates-have-teeth.sh "env-sources-cleanly: the answers are not judged when they are given"
    # -> gates-have-teeth.sh "env-sources-cleanly: the environment's mail settings are not judged first"

  Scenario: the first device's key is written where nobody else could be waiting
    Given another user of the machine made a link at a name in /tmp
    When the installer issues the first device
    Then nothing is written through the link, and nothing is left behind
    # -> gates-have-teeth.sh "root-temp-files: the first device's key goes to a name in /tmp again"
    # -> gates-have-teeth.sh "root-temp-files: a name beside a file mktemp made"
    # -> gates-have-teeth.sh "root-temp-files: the first device's step leaves its directory"
    # -> gates-have-teeth.sh "root-temp-files: a run cut short leaves the device's key"
