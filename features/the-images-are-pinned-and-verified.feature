# CLAUDE.md invariant 44. @decided 2026-10-18 (paraphrased): every image the
# launcher runs is pinned by digest, and every image this project publishes is
# checked against its keyless signature before the stack starts. Third-party
# images are pinned, not signature-checked.
Feature: Images are pinned by digest, and ours are verified before anything starts

  Scenario: Every image compose runs is pinned by digest
    Given compose.yaml names an image for every service
    When the digest gate reads each image reference
    Then every reference carries a sha256 digest after its tag
    # -> gates-have-teeth.sh "images-are-digest-pinned: a published image loses its digest"

  Scenario: A digest shorter than a full sha256 is refused
    Given a reference whose digest has fewer than 64 hex characters
    When the digest gate reads it
    Then the gate reports it as not pinned
    # -> gates-have-teeth.sh "images-are-digest-pinned: a digest is cut short"

  Scenario: The image a stock box starts for a third party is pinned too
    Given the third-party images busybox and postgres
    When the digest gate reads compose.yaml
    Then each of them carries a digest after its tag
    # -> gates-have-teeth.sh "images-are-digest-pinned: the third-party postgres loses its digest"

  Scenario: An image the installer names itself is pinned to the same digest as compose
    Given install.sh names the vouchryx image for its demo key
    When the digest gate compares it with compose.yaml
    Then the two references carry the same digest
    # -> gates-have-teeth.sh "images-are-digest-pinned: the installer names a digest compose does not run"

  Scenario: The helper image the installer runs itself is the one compose runs
    Given install.sh runs a busybox of its own, some of the time with a credential on its stdin
    When the digest gate reads every docker run in install.sh, the scripts, the workflows and the docs
    Then none of them names an image by tag, and the one pin equals compose.yaml's
    # -> gates-have-teeth.sh "images-are-digest-pinned: the installer runs its helper by tag"
    # -> gates-have-teeth.sh "images-are-digest-pinned: the helper image is not the one compose runs"
    # -> gates-have-teeth.sh "images-are-digest-pinned: CI runs the helper by tag"

  Scenario: The digest gate measures nothing when compose names no image
    Given a compose.yaml with no image line
    When the digest gate runs
    Then it refuses to report OK
    # -> gates-have-teeth.sh "images-are-digest-pinned: no image line left to judge"

  Scenario: Every TAIPANBOX image is checked with cosign before it is pulled
    Given a compose file that runs TAIPANBOX images
    When the installer resolves the images to pull
    Then cosign verifies each TAIPANBOX image before docker pull names it
    # -> gates-have-teeth.sh "images-are-verified: the pull comes before the check"

  Scenario: A TAIPANBOX image that does not verify stops the install before anything starts
    Given cosign refuses the signature of one TAIPANBOX image
    When the installer runs the check
    Then it stops before that image is pulled and before docker compose up
    # -> gates-have-teeth.sh "images-are-verified: a refused signature does not stop the install"

  Scenario: An image is accepted only on the signature of its own repository
    Given a gateway image signed by the release workflow of another TAIPANBOX repository
    When the installer checks it
    Then the install stops before that image is pulled
    # -> gates-have-teeth.sh "images-are-verified: one signer for the whole account again"
    # -> gates-have-teeth.sh "images-are-verified: the signer accepts any identity"
    # -> gates-have-teeth.sh "images-are-verified: a row names another image's repository"
    # -> gates-have-teeth.sh "images-are-verified: the signer refuses the release workflow"

  Scenario: An image with no known signer is refused
    Given an image whose name is in no row of the table of signers
    When the installer checks it
    Then the install stops and says that no signer is known for it
    # -> gates-have-teeth.sh "images-are-verified: an image with no row is waved through"
    # -> gates-have-teeth.sh "images-are-verified: compose runs an image with no row"
    # -> gates-have-teeth.sh "images-are-verified: a name is matched by its beginning"
    # -> gates-have-teeth.sh "images-are-verified: the name is read from the tag"
    # -> gates-have-teeth.sh "images-are-verified: the environment replaces the table"

  Scenario: An image of ours without a whole digest is refused
    Given a line in .env that names one of our images by its tag alone
    When the installer checks it
    Then the install stops and asks for the digest
    # -> gates-have-teeth.sh "images-are-verified: a reference with no digest is accepted"

  Scenario: The images of the profiles this run does not start are checked too
    Given a profile a person starts later by hand
    When the installer runs without it
    Then its images are checked and none of them is pulled
    # -> gates-have-teeth.sh "images-are-verified: the optional profiles are not checked"
    # -> gates-have-teeth.sh "images-are-verified: the operator's profiles are left out of the optional check"

  Scenario: The image that mints the delegation keys is checked before it runs
    Given a first run with delegation on, before the images are pulled
    When the signature of the vouchryx image is refused
    Then no key is minted
    # -> gates-have-teeth.sh "images-are-verified: the key generator runs an unchecked image"
    # -> gates-have-teeth.sh "delegation-key-reused-on-rerun: a refused signature still mints a key"

  Scenario: An image from another registry is never pulled by the installer
    Given a line in .env that names an image from another registry
    When that image is not on the box
    Then the install stops before the stack starts
    # -> gates-have-teeth.sh "images-are-verified: another registry's image is waved through"
    # -> gates-have-teeth.sh "images-are-verified: any busybox passes as the pinned one"
    # -> gates-have-teeth.sh "images-are-verified: a build from source takes any image name"
    # -> gates-have-teeth.sh "images-are-verified: a made-up local name passes for a build"

  Scenario: The name of an image built on the box is never pulled from a registry
    Given a build from source that did not build the browser
    When a person starts the browser's profile later
    Then docker has no registry to ask for that name and pulls nothing
    # -> gates-have-teeth.sh "images-are-verified: a local build keeps its Docker Hub name in .env"
    # -> gates-have-teeth.sh "images-are-verified: an image name goes into .env beside the settling"

  Scenario: A box that goes back to published images runs the published pin
    Given a line in .env that names a build which is not on the box
    When the installer runs without BUILD_FROM_SOURCE
    Then the line leaves .env and the published image is checked and used
    # -> gates-have-teeth.sh "images-are-verified: a missing local build keeps its line in .env"
    # -> gates-have-teeth.sh "images-are-verified: the local names are never settled"
    # -> gates-have-teeth.sh "images-are-verified: a line the installer never wrote is rewritten"

  Scenario: An older local name is refused however the line in .env is written
    Given a line compose reads as stack/wardryx:dev, with a comment, spaces, quotes, export or docker.io before it
    When the installer runs, with BUILD_FROM_SOURCE or without
    Then it stops, says to remove the line, and never advises a docker pull
    # -> gates-have-teeth.sh "images-are-verified: an older local name compose resolved is waved through"
    # -> gates-have-teeth.sh "images-are-verified: Docker Hub's host before an older local name hides it"

  Scenario: A build from source holds what it did not build to the same signatures
    Given BUILD_FROM_SOURCE=1 and a published image signed by a sibling repository
    When the installer reaches that image, or a build that starts from it, or a key it would mint
    Then it stops before the image runs
    # -> gates-have-teeth.sh "images-are-verified: a build from source checks no published image"
    # -> gates-have-teeth.sh "images-are-verified: a build starts from an image nobody checked"
    # -> gates-have-teeth.sh "delegation-key-reused-on-rerun: a build from source mints with an unchecked image"

  Scenario: An image is taken as built here only on the installer's own record
    Given an image under an older local name, which docker may have fetched from Docker Hub
    When the installer finds no record of building it
    Then it is given no other name and the published image is used
    # -> gates-have-teeth.sh "images-are-verified: an image with no record is renamed as built here"
    # -> gates-have-teeth.sh "images-are-verified: a local name is accepted without its record"
    # -> gates-have-teeth.sh "images-are-verified: a tag is taken as evidence of a build"
    # -> gates-have-teeth.sh "images-are-verified: the recorded id is not compared"
    # -> gates-have-teeth.sh "images-are-verified: a build leaves no record"
    # -> gates-have-teeth.sh "images-are-verified: the record is readable by everyone"

  Scenario: A signer from another workflow file is refused
    Given a keyless signature made by a ci.yml workflow of a TAIPANBOX repository on a version tag
    When the installer checks the signer
    Then the signature is refused
    # -> gates-have-teeth.sh "images-are-verified: the signer accepts a signer from another workflow file"

  Scenario: A signer on a branch is refused
    Given a keyless signature made by a release workflow on a branch
    When the installer checks the signer
    Then the signature is refused
    # -> gates-have-teeth.sh "images-are-verified: the signer accepts a branch ref"

  Scenario: The verify call cannot skip the transparency log or the certificate checks
    Given the cosign verify call the installer makes
    When the verify gate reads it
    Then it carries no flag that skips the transparency log, the SCT or the identity
    # -> gates-have-teeth.sh "images-are-verified: the verify call skips the transparency log"

  Scenario: A refusal names the host it could not reach, and says whether a signature is missing
    Given cosign cannot be downloaded, or cannot reach its trust root or the registry, or an image has no signature
    When the installer stops
    Then the message names the host, or says the image has no signature
    # -> gates-have-teeth.sh "images-are-verified: a refused fetch of cosign names no host"
    # -> gates-have-teeth.sh "images-are-verified: an unreachable Sigstore trust root is not named"
    # -> gates-have-teeth.sh "images-are-verified: a missing signature is reported as having some"

  Scenario: The cosign binary is never run unless its SHA-256 matches the pin
    Given a cosign download whose bytes differ from the pinned SHA-256
    When the installer fetches it
    Then the installer refuses it and never installs it
    # -> gates-have-teeth.sh "images-are-verified: a cosign binary with the wrong bytes is installed"

  Scenario: A third-party image is never sent to cosign
    Given an image from Docker Hub in the list of images to pull
    When the installer checks signatures
    Then cosign is not asked about it
    # -> gates-have-teeth.sh "images-are-verified: a third-party image goes to cosign"

  Scenario: The verify gate measures nothing when the installer has no check
    Given an install.sh with no image-verify block
    When the verify gate runs
    Then it refuses to report OK
    # -> gates-have-teeth.sh "images-are-verified: no image-verify block left to judge"
