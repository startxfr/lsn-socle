# Releasing the collection

How a version of `startx.lasuite_socle` is cut ([ADR-0008](adr/ADR-0008-collection-releases.md)). The
release never rebuilds anything: the tag goes on a commit whose `ansible-navigator.yml` pins the image
built from the release-prep commit, and the release workflow re-tags and signs that image.

| Who | Does |
|---|---|
| lsn-socle | the release-prep commit and the pin commit (`lsn-push.sh socle --local`) |
| lsn-main | the review, the pushes, `lsn-promote.sh socle`, the signed tag |
| the user | the go for each minor and for the first release; the real run of a minor; `make changelog` |

## 1. Release-prep commit (on `devel`)

1. Check the gates of the release (ADR-0008): for a minor, the real run of the release candidate is
   written in [compatibility.md](compatibility.md).
2. Set `version:` in `galaxy.yml` (for example `0.2.0-rc.1`, then `0.2.0`).
3. **The user** runs `make changelog` in the clone, on `devel` with the version of step 2 set: it adds the
   section `## [<version>]` on top of `CHANGELOG.md`, from the Conventional Commits since the last final tag
   (git-cliff, downloaded once to `~/.local/share/lsn-socle-tools/bin`, outside every directory that `make run` mounts, and checked before every use against a SHA-512 pinned in `release.mk`).
   Run it from a clone that never ran `make run` or `make test-*` with a version before the sixth pass of round 10 of lsn-security (those runs
   mounted the tree read-write into the container): a fresh clone is the safe choice.
   Agents do not run it. lsn-socle then writes the opening note of the section by hand: what a person must
   know, what to change in the environment file. For `v0.1.0`, the hand-written list of `## Unreleased`
   becomes that note, and the generated section replaces the `## Unreleased` heading.
4. Commit: `chore(release): v<version>` with `galaxy.yml`, `CHANGELOG.md` and `compatibility.md`.
   lsn-main reviews and pushes; CI publishes the image `lsn-socle-ee:devel-<sha12>` of this commit.

## 2. Pin commit

**No release is possible until a signed image is pinned.** The pin of 2026-12-12 (`dcff8d8`) is unsigned and the
workflow `Release` refuses it. The step before the next tag is a new pin, with `make ee-pin`, of an image that the
first `ee.yml` run after the signing change has signed.

1. When CI is green on the release-prep commit (the `Execution environment` run has two jobs, the second signs the
   image): `make ee-pin` (it runs `cosign verify` with the identity of `ee.yml` on `devel`; with no cosign 3 or later on the
   workstation it downloads v3.1.6 once into `~/.local/share/lsn-socle-tools/bin` (not mounted by `make run`), checked against a SHA-256 at every use, no system install),
   review the diff.
2. `make release-check`: `ok: v<version> can be tagged; the pinned image holds exactly this collection`.
   It builds the collection from the tree inside the pinned image and compares every file checksum with
   the collection installed in it; `differs:` lines name what is not the same.
3. Commit: `chore(ee): pin the published image devel-<sha12>`. lsn-main reviews and pushes.

## 3. Promote and tag (lsn-main)

1. CI green on the pin commit; `lsn-promote.sh socle`.
2. The signed tag on that commit: `git tag -s v<version> -m "v<version>"`, then push the tag.
3. The workflow `Release` runs `make release-check` again, copies the pinned image to
   `quay.io/startx_lsn/lsn-socle-ee:v<version>` (same digest), signs and attests it, and creates the
   GitHub Release with the notes and `startx-lasuite_socle-<version>.tar.gz`. A `-rc.N` tag gives a pre-release.

## 4. After

- Check the release page and the signature:
  `cosign verify --certificate-identity https://github.com/startxfr/lsn-socle/.github/workflows/release.yml@refs/tags/v<version> --certificate-oidc-issuer https://token.actions.githubusercontent.com quay.io/startx_lsn/lsn-socle-ee:v<version>`.
- The next commit on `devel` may move `galaxy.yml` to the next version, or wait for the next release-prep.
- Nothing goes to Ansible Galaxy before `v1.0.0` and a decision of the user (ADR-0008).
