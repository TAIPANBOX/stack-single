# @decided 2026-12-09 (paraphrased): a door to Amazon Bedrock in eu-central-1, its key from
# the launcher's existing secrets mechanism, off by default, its spend in a FOCUS folder of
# its own. CLAUDE.md invariant 90. Scenarios are bound by name to cases in
# scripts/gates-have-teeth.sh.
Feature: the OpenAI door forwards to Amazon Bedrock only when asked, with a key and a trace of its own

  Scenario: the door's trace and key follow the provider
    Given the door forwards to Bedrock
    When compose resolves the door
    Then it writes traces/gateway-bedrock and mounts ./upstream/bedrock, and neither of the OpenAI ones
    # -> gates-have-teeth.sh "bedrock-door: the door's trace stays in the OpenAI directory"
    # -> gates-have-teeth.sh "bedrock-door: the door mounts the OpenAI key whatever it forwards to"

  Scenario: a fresh box has the Bedrock trace ready, and the budget hold reads it
    Given a box that never ran the Bedrock door
    When init-volumes and verdryx-slo run
    Then the Bedrock trace directory exists for the door's uid and verdryx-slo reads it
    # -> gates-have-teeth.sh "bedrock-door: init-volumes makes no Bedrock trace directory"
    # -> gates-have-teeth.sh "bedrock-door: verdryx-slo does not read the Bedrock trace"

  Scenario: the key goes where only the Bedrock door reads it
    Given BEDROCK_DOOR=1 and BEDROCK_KEY_FILE
    When the installer writes the key
    Then it lands in upstream/bedrock/key, and an OpenAI door is never told to read it
    # -> gates-have-teeth.sh "bedrock-door: the Bedrock key goes to the OpenAI directory"
    # -> gates-have-teeth.sh "bedrock-door: an OpenAI door reads the Bedrock key"

  Scenario: what the installer is given is checked and never printed
    Given a region, an upstream or a saved provider that is not what the mode takes
    When the installer resolves the door
    Then it refuses before touching the box, and prints nothing it was given
    # -> gates-have-teeth.sh "bedrock-door: any region is taken"
    # -> gates-have-teeth.sh "bedrock-door: a refused region is printed"
    # -> gates-have-teeth.sh "bedrock-door: an OpenAI upstream beside BEDROCK_DOOR=1 is taken"
    # -> gates-have-teeth.sh "bedrock-door: a saved provider is not checked"
    # -> gates-have-teeth.sh "bedrock-door: a Bedrock host in capitals passes as an OpenAI upstream"
    # -> gates-have-teeth.sh "bedrock-door: the Bedrock mode is resolved after the door"

  Scenario: turning Bedrock off forgets its route
    Given a box whose door forwards to Bedrock
    When the run says BEDROCK_DOOR=0
    Then the door is off and Bedrock's route is gone from .env, so a later OPENAI_DOOR=1 cannot send an OpenAI key to AWS
    # -> gates-have-teeth.sh "bedrock-door: off keeps Bedrock's route as the door's upstream"

  Scenario: Bedrock spend reaches the FinOps console as Bedrock's
    Given focus-export and the console
    When the Bedrock door has served calls
    Then focus-export writes the gateway-bedrock folder and the console is pointed at it
    # -> gates-have-teeth.sh "costcrew-reads-spend: focus-export does not read the Bedrock door"
    # -> gates-have-teeth.sh "costcrew-reads-spend: the console reads the OpenAI folder as Bedrock's"
