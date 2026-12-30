# @decided 2026-10-19 (paraphrased, the 1.4.0 wave, CLAUDE.md invariant 49): every volume a non-root service
# mounts read-write belongs to its uid, every file in it, after every up. @decided 2026-12-29 (paraphrased): root
# walks a volume only when something in it has another owner, and by folder. Each scenario is bound by name to a case
# in scripts/gates-have-teeth.sh.
Feature: an upgraded box's files are given back to the uid that writes them

  On forge, the gateway's retained-reservation journal was still owned by uid 10001 after the upgrade, and
  the gateway (uid 20010) stopped. A top-level chown does not reach a file an earlier release wrote.

  Scenario: the gateway's traces are re-owned with every file in them
    Given the gateway writes its traces volume read-write as uid 20010
    When init-volumes runs on an upgraded box
    Then volumes-are-reowned.sh fails if the traces volume is re-owned by its top alone
    # -> gates-have-teeth.sh "volumes-are-reowned: the gateway's traces are re-owned without -R, so its old journal stays uid 10001"

  Scenario: typryx's ledger volume is re-owned
    Given typryx writes its ledger volume read-write as uid 20005
    When init-volumes runs on an upgraded box
    Then volumes-are-reowned.sh fails if the ledger volume is not re-owned at all
    # -> gates-have-teeth.sh "volumes-are-reowned: typryx's ledger volume is never re-owned"

  Scenario: a chown the one-shot is refused stops it, instead of ending "volumes ready"
    Given init-volumes and costcrew-init run as root with only the capabilities their exceptions give back
    When any one chown of theirs is refused
    Then the one-shot stops with a non-zero status, so compose holds back every service that waits on it
    # -> gates-have-teeth.sh "volumes-are-reowned: init-volumes goes on past a failed chown"
    # -> gates-have-teeth.sh "volumes-are-reowned: costcrew-init goes on past a failed chown"
    # -> gates-have-teeth.sh "volumes-are-reowned: a chown and its chmod on two lines still stop the body (must pass)"

  # @claude 2026-11-12: the console's user is pinned in compose.yaml, which brings its volumes under this rule.
  Scenario: the console's state and its road to the tunnel belong to the user it runs as
    Given the console runs as the pinned 10001:10001 and writes its state volume and the wg socket's volume
    When init-volumes does not re-own the state volume, or the wg container gives its socket to another group
    Then bus-has-a-writer.sh fails and names the volume the console could not write or reach
    # -> gates-have-teeth.sh "bus-has-a-writer: the console's state volume is not re-owned"
    # -> gates-have-teeth.sh "bus-has-a-writer: the wg socket's group is not the console's"

  Scenario: a link left where a folder goes opens nothing
    Given a service that owns a volume puts a link to another volume where a folder of its own goes
    When init-volumes runs on the next up
    Then the link is removed, the folder is made again, and the directory the link named keeps its mode
    # -> gates-have-teeth.sh "volumes-are-reowned: a planted folder link is left for the chown"
    # -> gates-have-teeth.sh "volumes-are-reowned: a door's folder is opened by its path again"
    # -> gates-have-teeth.sh "volumes-are-reowned: a link on the bus is not removed"
    # -> gates-have-teeth.sh "volumes-are-reowned: a link among the checkpoints is not removed"
    # -> gates-have-teeth.sh "volumes-are-reowned: a recursive chown may follow a link"

  Scenario: a link put back while the one-shot runs stops it
    Given the link comes back after it was removed
    When init-volumes sets the folder's mode
    Then it finds itself in another directory than the one it named, and ends with a non-zero status
    # -> gates-have-teeth.sh "volumes-are-reowned: the folder entered is not compared with its name"

  Scenario: an ordinary re-install walks nothing
    Given every file of every volume belongs to its service
    When init-volumes runs again
    Then it reads who owns what and gives nothing away
    # -> gates-have-teeth.sh "volumes-are-reowned: an ordinary re-install walks every volume"
    # -> gates-have-teeth.sh "volumes-are-reowned: the gateway is given the other doors' folders"
    # -> gates-have-teeth.sh "volumes-are-reowned: a name made of two of the names left alone is left alone too"

  Scenario: one old file under a right top is still found
    Given a box from a release that gave its service the top of the volume alone
    Then the file inside is given to the service
    # -> gates-have-teeth.sh "volumes-are-reowned: only the top of a volume decides whether it is walked"
    # -> gates-have-teeth.sh "volumes-are-reowned: hidden names are left to the old owner"

  Scenario: a run cut in the middle of the walk is finished by the next
    Given the one-shot was killed at any of its chowns
    When it runs again
    Then every file belongs to its service
    # -> gates-have-teeth.sh "volumes-are-reowned: the top of a volume is given away before what is in it, and it alone is looked at"

  Scenario: a folder swapped for a link during the walk gives away nothing of another volume
    Given the service that owns a volume runs while its uid changes
    When it puts a link to another volume where root is about to step
    Then the one-shot stops and names the folder, and the other volume keeps its owners
    # -> gates-have-teeth.sh "volumes-are-reowned: a folder is entered and nobody asks where it is"
    # -> gates-have-teeth.sh "volumes-are-reowned: a volume is walked by path again"
    # -> gates-have-teeth.sh "volumes-are-reowned: a name in the walk is given away through a link"
    # -> gates-have-teeth.sh "volumes-are-reowned: the add-on's one-shot has another own"

  Scenario: a folder the running service removes does not stop an upgrade
    When a folder goes away while the walk is on its way to it
    Then the walk goes on
    # -> gates-have-teeth.sh "volumes-are-reowned: a folder that went away stops the one-shot"

  Scenario: a deep tree and a full folder fit in the limits the one-shot has
    Given a volume with a tree 60 folders deep, and one with 200000 files, whose uid changed
    When init-volumes runs under its own pids_limit and mem_limit
    Then every file belongs to its service and the one-shot ends 0
    # -> gates-have-teeth.sh "volumes-are-reowned: a deep tree runs the one-shot out of processes"

  Scenario: a folder carried away while root is in it leads nowhere
    When the service moves a folder that root is walking to another place in its volume
    Then the one-shot stops, because the way back up is not the folder it came from
    # -> gates-have-teeth.sh "volumes-are-reowned: the way back up is not asked where it leads"

  Scenario: a file the old service makes behind the walk is found
    Given the service still runs with its old uid
    When it makes a file in a folder the walk has left
    Then the volume is looked at again and walked again, up to three times
    # -> gates-have-teeth.sh "volumes-are-reowned: a file made behind the walk keeps its old owner"
    # -> gates-have-teeth.sh "volumes-are-reowned: the walk gives up a volume without saying so when a chown is refused"

  Scenario: a second name for a file gives it to nobody
    Given two services share a volume and one links a file of the other under a name of its own
    When init-volumes runs
    Then in the policy archive that name goes and the stream stays its producer's
    And anywhere else the one-shot stops and says which name it is, also when the name was made behind its first look
    # -> gates-have-teeth.sh "volumes-are-reowned: a second name in the archive gives a stream away"
    # -> gates-have-teeth.sh "volumes-are-reowned: a second name in the traces volume gives the gateway's journal away"
    # -> gates-have-teeth.sh "volumes-are-reowned: the archive is closed only when a look found something"

  Scenario: the names in a folder are judged with nobody else's hand in it
    Given a folder other users of the volume can write
    When root judges and gives the names in it
    Then the folder is root's and closed for that moment, and has its owner and its mode after it
    # -> gates-have-teeth.sh "volumes-are-reowned: the names in a folder are judged while others can write it"
    # -> gates-have-teeth.sh "volumes-are-reowned: a folder loses its mode in the walk"

  Scenario: an old version in the policy archive is made readable with nobody else's hand in the folder
    Given a version an earlier wardryx wrote 0600
    When init-volumes sets its mode
    Then the folder is root's for that moment and wardryx's again after it
    And its group, which wardryx runs in, cannot write it either
    # -> gates-have-teeth.sh "volumes-are-reowned: the archive's modes are set in a folder wardryx can write"
    # -> gates-have-teeth.sh "volumes-are-reowned: the archive's folder is taken and its group can still write it"
