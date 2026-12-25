# The teeth run is the longest check, so CI splits it into shards that run in parallel
# (CLAUDE.md invariant 97). Each scenario is bound to a case in
# scripts/gates-have-teeth.sh; scripts/features-are-bound.sh holds the binding.
Feature: the teeth run is split across shards that together run every case once

  Scenario: the split loses cases
    Given the teeth run is listed whole and then shard by shard
    When the shard filter counts one shard more than the workflow runs
    Then the gate fails and says the shards do not cover the whole list
    # -> gates-have-teeth.sh "teeth-shards-cover-every-case: the shard filter uses one shard too many"

  Scenario: the split runs a case twice
    Given the teeth run is listed shard by shard
    When a shard no longer leaves out the cases of the others
    Then the gate fails and names a case that runs in more than one shard
    # -> gates-have-teeth.sh "teeth-shards-cover-every-case: the shard filter is gone, so every shard runs everything"

  Scenario: a listing that names nothing
    Given the cases are listed without being run
    When the listing prints no case name
    Then the gate fails rather than passing on an empty list
    # -> gates-have-teeth.sh "teeth-shards-cover-every-case: the listing prints nothing"

  Scenario: the workflow runs too few shards
    Given the teeth job names six shards
    When the matrix runs only the first five of them
    Then the gate fails and names the matrix
    # -> gates-have-teeth.sh "teeth-shards-cover-every-case: the CI matrix leaves the last shard out"

  Scenario: a red shard stops a merge
    Given the required check is the job named gates
    When it no longer waits for the shards, or no longer needs them to succeed
    Then the gate fails
    # -> gates-have-teeth.sh "teeth-shards-cover-every-case: the required check stops waiting for the shards"
    # -> gates-have-teeth.sh "teeth-shards-cover-every-case: a red shard leaves the required check green"
