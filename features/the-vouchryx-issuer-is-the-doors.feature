# @decided 2026-12-09 (paraphrased): every site of the estate has a vouchryx issuer of its
# own, and the doors trust exactly that issuer, so tokens one site minted are not taken by
# another by accident and a peer site can tell whose tokens it is reading. CLAUDE.md
# invariant 88. Scenarios are bound by name to cases in scripts/gates-have-teeth.sh.
Feature: this site's vouchryx issuer is its own, and it is the issuer every door trusts

  Scenario: the doors are written from the site's issuer
    Given an operator sets VOUCHRYX_ISSUER for this site
    When the installer writes the gateway's and wardryx's issuer
    Then both are written from that one value, never from a literal URL
    # -> gates-have-teeth.sh "vouchryx-issuer: the gateway's issuer is written as a literal again"
    # -> gates-have-teeth.sh "vouchryx-issuer: wardryx's issuer is written as a literal again"

  Scenario: vouchryx issues as the .env line
    Given VOUCHRYX_ISSUER is in .env
    When compose resolves vouchryx
    Then vouchryx issues as that line, not a URL baked into compose.yaml
    # -> gates-have-teeth.sh "vouchryx-issuer: compose bakes the issuer in again"

  Scenario: a door that trusts another issuer stops the start
    Given .env names a door issuer that is not this site's
    When the installer reaches the step before the stack starts
    Then it refuses, naming the door, and nothing is started
    # -> gates-have-teeth.sh "vouchryx-issuer: the startup check no longer compares a door"
    # -> gates-have-teeth.sh "vouchryx-issuer: the startup check is never called"

  Scenario: a peer needs an issuer of this site's own
    Given VOUCHRYX_PEER_AUDIENCE names a peer site
    When this site's issuer is still the one every site starts with, or is the peer's own
    Then the installer refuses before touching the box
    # -> gates-have-teeth.sh "vouchryx-issuer: a peer beside the default issuer is accepted"
    # -> gates-have-teeth.sh "vouchryx-issuer: a peer that is this site's own issuer is accepted"

  Scenario: an agent here can ask for a token addressed to the peer
    Given a peer is named
    When the installer writes vouchryx's allowed audiences
    Then the peer's issuer is among them beside this site's own audience
    # -> gates-have-teeth.sh "vouchryx-issuer: the allowed audiences lose the peer"

  Scenario: a refused issuer is not printed
    Given a malformed VOUCHRYX_ISSUER
    When the installer refuses it
    Then the value is not echoed back
    # -> gates-have-teeth.sh "vouchryx-issuer: a refused issuer is echoed back"

  Scenario: one spelling of one issuer, one line of each name
    Given an issuer spelled in capitals, with a padded port or a trailing dot, two lines of one name in .env, or a door line that differs by a slash
    When the installer resolves or checks the issuer
    Then it refuses, because each of these would let two sites or two lines pass as one
    # -> gates-have-teeth.sh "vouchryx-issuer: an issuer in capitals passes as another site's"
    # -> gates-have-teeth.sh "vouchryx-issuer: two lines of one name pass the check"
    # -> gates-have-teeth.sh "vouchryx-issuer: the door check forgives a trailing slash"
    # -> gates-have-teeth.sh "vouchryx-issuer: a peer that is the shared default issuer is accepted"

  Scenario: a new issuer over doors an earlier run wrote
    Given door lines an earlier run wrote under the old issuer, and agent tokens off
    When the run names a new issuer
    Then the door lines follow it, so the startup check does not stop every later run
    # -> gates-have-teeth.sh "vouchryx-issuer: door lines an earlier run wrote stay on the old issuer"
