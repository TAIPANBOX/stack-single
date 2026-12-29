# CLAUDE.md invariant 101. @claude 2026-12-29: install.sh runs as root, sources .env as shell and asks an outside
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

  Scenario: a box with no way out still installs
    Given neither the service nor the host names an address
    When the installer looks for one
    Then it goes on with loopback and tells the operator to set WG_ENDPOINT_HOST
    # -> gates-have-teeth.sh "env-sources-cleanly: a machine with no address stops the install"

  Scenario: a .env that would run something is refused before it is sourced
    Given a line of .env the shell would run part of, written by anyone, in any release
    When the installer reads the file
    Then it stops, names the line and the variable, prints no value and rewrites nothing
    # -> gates-have-teeth.sh "env-sources-cleanly: the stop on a .env that is not values only removed"
    # -> gates-have-teeth.sh "env-sources-cleanly: a substitution in double quotes passes"
    # -> gates-have-teeth.sh "env-sources-cleanly: backticks in double quotes pass"
    # -> gates-have-teeth.sh "env-sources-cleanly: an expression inside braces passes"
    # -> gates-have-teeth.sh "env-sources-cleanly: a line that is no assignment passes"
    # -> gates-have-teeth.sh "env-sources-cleanly: a second word after a value passes"
    # -> gates-have-teeth.sh "env-sources-cleanly: the judge prints the line it refuses"

  Scenario: status judges the same file and changes nothing
    Given a .env the shell would run part of
    When a person runs status
    Then status says it could not measure, and nothing of the file ran
    # -> gates-have-teeth.sh "env-sources-cleanly: status reads .env unjudged"

  Scenario: an installed box upgrades with no step by hand
    Given a .env an earlier release wrote with a bare value in it, and a comment the operator put after a value
    When the installer runs again
    Then the bare value is quoted and named, and the comment stays a comment
    # -> gates-have-teeth.sh "env-sources-cleanly: the repair stops quoting"
    # -> gates-have-teeth.sh "env-sources-cleanly: the repair takes a comment into the value"
    # -> gates-have-teeth.sh "env-sources-cleanly: the repair does not say what it quoted"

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

  Scenario: the first device's key is written where nobody else could be waiting
    Given another user of the machine made a link at a name in /tmp
    When the installer issues the first device
    Then nothing is written through the link, and nothing is left behind
    # -> gates-have-teeth.sh "root-temp-files: the first device's key goes to a name in /tmp again"
    # -> gates-have-teeth.sh "root-temp-files: a name beside a file mktemp made"
    # -> gates-have-teeth.sh "root-temp-files: the first device's step leaves its directory"
