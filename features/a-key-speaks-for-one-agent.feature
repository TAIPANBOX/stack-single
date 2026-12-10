# @decided 2026-12-10 (paraphrased): the installer mints one gateway key per agent, following the
# gateway's rule that a key which can speak as more than one agent is refused unless its map entry says
# it is shared; shared is kept for the processes that really speak for many (the fire drills and the
# crew's runner), each narrowed to the agents it serves; the installer refuses a map the
# pinned gateway refuses; and an installed box moves over on its next run. CLAUDE.md invariant 92.
# Scenarios are bound by name to cases in scripts/gates-have-teeth.sh.
Feature: a gateway key speaks for one agent

  Scenario: the agents' key is the operator agent's own
    Given a box whose keys the installer mints
    When the installer writes the identity map
    Then the agents' key is bound to exactly the operator's agent, and no entry for one agent says shared
    # -> gates-have-teeth.sh "a-key-speaks: the agents' key speaks for every agent under agents/ again"
    # -> gates-have-teeth.sh "a-key-speaks: every entry says shared, the one-agent keys too"
    # -> gates-have-teeth.sh "metered-doors-require-keys: the agents' key may speak as Felyx"

  Scenario: a key that speaks for many says so, and names each agent
    Given the fire drills and the crew's runner each speak for more than one agent
    When the installer writes their entries
    Then each says shared, and the drills' entry names each drill agent by its own id, under the drills' own domains
    # -> gates-have-teeth.sh "a-key-speaks: an entry for many agents loses shared"
    # -> gates-have-teeth.sh "a-key-speaks: the drills' key speaks for any agent under mockryx.local"
    # -> gates-have-teeth.sh "a-key-speaks: the drills' key may speak as an agent of this box"
    # -> gates-have-teeth.sh "costcrew-runner-spends-through-the-gateway: the crew's key is bound to every agent"

  Scenario: no key names a peer site's agent
    Given a box with agent tokens and a peer site's agents enrolled in their own unit
    When the installer writes the identity map
    Then the broker's key names the operator's agent alone, and no key names a peer site's agent, whose token the gateway would then refuse for its unit
    # -> gates-have-teeth.sh "a-key-speaks: the broker's key names a peer site's agent"

  Scenario: each other agent gets a key of its own
    Given an operator names more agents with AGENT_NAMES
    When the installer runs
    Then each named agent gets a key bound to its own id, in a file only root reads, a dropped name's key is removed, and a refused name is never printed
    # -> gates-have-teeth.sh "a-key-speaks: a named agent's key file is readable by others"
    # -> gates-have-teeth.sh "a-key-speaks: a dropped agent's key file stays"
    # -> gates-have-teeth.sh "a-key-speaks: a refused AGENT_NAMES is printed"
    # -> gates-have-teeth.sh "a-key-speaks: a named agent's key joins the static list unasked"

  Scenario: an installed box moves over once
    Given a box whose agents' key spoke for every agent under agents/
    When the installer runs again
    Then that key is minted again, once, the box is marked so, and Felyx's and the drills' keys are kept
    # -> gates-have-teeth.sh "a-key-speaks: an upgrade keeps the agents' key every agent held"
    # -> gates-have-teeth.sh "a-key-speaks: the box is never marked as minted per agent"

  Scenario: a map the gateway refuses stops the run with nothing changed
    Given an identity map with a key that speaks for many agents and does not say shared
    When the pinned gateway image refuses it
    Then the run stops, says nothing was changed, and tells the operator to give each agent its own key or to say shared
    # -> gates-have-teeth.sh "a-key-speaks: the refusal of a key for many agents loses its hint"
    # -> gates-have-teeth.sh "a-key-speaks: the installer tells an operator to bind a key to every agent"

  Scenario: a map the next gateway will refuse is named now
    Given an operator's own map that the pinned gateway still takes and the next one refuses
    When the installer checks it
    Then it names each such key in a warning and goes on
    # -> gates-have-teeth.sh "a-key-speaks: an operator's map the next gateway refuses goes unmentioned"
    # -> gates-have-teeth.sh "a-key-speaks: the forward check names a shared key too"
    # -> gates-have-teeth.sh "a-key-speaks: the comment above the drills' ids is reworded (must pass)"

  Scenario: the MCP broker holds its static keys to their agents
    Given the MCP broker admits static keys
    When the stack runs
    Then the broker reads the gateway's identity map read only, and a new map restarts it
    # -> gates-have-teeth.sh "a-key-speaks: the MCP broker is not handed the gateway's map"
    # -> gates-have-teeth.sh "a-key-speaks: the MCP broker does not mount the map"
    # -> gates-have-teeth.sh "a-key-speaks: a new map leaves the MCP broker on the old one"

  Scenario: refusals that keep a named agent's key honest
    Given AGENT_NAMES or what an earlier run kept holds none inside a list, a line break, more than 64 names, one secret twice, a link or a directory in place of agent-keys, or the domain of the refused drill
    When the installer runs
    Then it stops before anything is installed and never prints the value
    # -> gates-have-teeth.sh "a-key-speaks: none is taken inside a list of names"
    # -> gates-have-teeth.sh "a-key-speaks: a line break in AGENT_NAMES is taken"
    # -> gates-have-teeth.sh "a-key-speaks: more than 64 agents are taken"
    # -> gates-have-teeth.sh "a-key-speaks: two named agents may hold one secret"
    # -> gates-have-teeth.sh "a-key-speaks: agent-keys as a link is followed"
    # -> gates-have-teeth.sh "a-key-speaks: a directory where a key file goes is taken"
    # -> gates-have-teeth.sh "a-key-speaks: the trust domain may be ungranted.invalid"

  Scenario: the closing report and status say what a named key can do
    Given agent tokens on, with named agents
    When the installer ends or status runs
    Then each key is marked admitted or not admitted by STATIC_KEY_IDS, the report says a gateway key does not open the broker, and status reads the key files
    # -> gates-have-teeth.sh "a-key-speaks: the closing report does not say a key is not admitted"
    # -> gates-have-teeth.sh "a-key-speaks: status checks no named agent key file"
    # -> gates-have-teeth.sh "a-key-speaks: agent_named_keys_ok passes any file"
    # -> gates-have-teeth.sh "a-key-speaks: the README's drills-broker entry is a pattern again"
