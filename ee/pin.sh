#!/bin/sh
# Proposes the digest of a published tag of the execution environment as the pin of
# ansible-navigator.yml (ADR-0006). Reads Quay anonymously (read-only), verifies the cosign signature and the SBOM
# attestation of that digest (identity: the workflow ee.yml on devel), edits the file, prints the diff.
# It never commits: a person reviews the diff and commits it.
set -eu

usage() {
  echo "usage: $0 [--dry-run] [tag]"
  echo "  tag        published tag to pin (default: devel; its devel-<sha12> tag is named in the comment)"
  echo "  --dry-run  print the current and the proposed pin, change nothing"
}

dry=0
tag=devel
for a in "$@"; do
  case "$a" in
    -h|--help) usage; exit 0 ;;
    --dry-run) dry=1 ;;
    -*) usage >&2; exit 2 ;;
    *) tag=$a ;;
  esac
done

repo=quay.io/startx_lsn/lsn-socle-ee
file=ansible-navigator.yml
[ -f "$file" ] || { echo "run it from the root of lsn-socle ($file not found)" >&2; exit 2; }
command -v skopeo >/dev/null 2>&1 || { echo "skopeo is needed" >&2; exit 1; }

digest=$(skopeo inspect --no-tags "docker://$repo:$tag" --format '{{.Digest}}')
case "$digest" in
  sha256:*) ;;
  *) echo "no digest for $repo:$tag" >&2; exit 1 ;;
esac

# Name the devel-<sha12> tag of that digest, so the comment says which commit the image comes from.
source=$tag
if [ "$tag" = devel ]; then
  for t in $(skopeo list-tags "docker://$repo" | sed -n 's/^ *"\(devel-[0-9a-f]\{12\}\)",\{0,1\}$/\1/p'); do
    if [ "$(skopeo inspect --no-tags "docker://$repo:$t" --format '{{.Digest}}')" = "$digest" ]; then
      source=$t
      break
    fi
  done
fi

current=$(sed -n 's/^ *image: *//p' "$file")
new="$repo@$digest"
if [ "$current" = "$new" ]; then
  echo "already pinned to $new ($source)"
  exit 0
fi
echo "current: $current"
echo "new:     $new ($source)"

# A pin is made only of an image that the workflow ee.yml signed on devel (cosign keyless, by digest) with an SPDX SBOM.
# The identity is the workflow file at refs/heads/devel: a signature by another workflow or branch is refused.
identity="https://github.com/startxfr/lsn-socle/.github/workflows/ee.yml@refs/heads/devel"
issuer="https://token.actions.githubusercontent.com"
command -v cosign >/dev/null 2>&1 || { echo "cosign 3 or later is needed: a pin is made only of an image signed by ee.yml" >&2; exit 1; }
major=$(cosign version 2>&1 | sed -n 's/^GitVersion: *v\{0,1\}\([0-9]\{1,\}\)\..*/\1/p')
case "$major" in
  ''|*[!0-9]*) echo "cannot read the version of cosign" >&2; exit 1 ;;
esac
[ "$major" -ge 3 ] || { echo "cosign $major found, 3 or later is needed (the signing job of ee.yml uses 3.x)" >&2; exit 1; }
cosign verify --certificate-identity "$identity" --certificate-oidc-issuer "$issuer" "$new" >/dev/null \
  || { echo "refused: no signature of $new by $identity" >&2; exit 1; }
cosign verify-attestation --type spdxjson --certificate-identity "$identity" --certificate-oidc-issuer "$issuer" "$new" >/dev/null \
  || { echo "refused: no SPDX SBOM attestation of $new by $identity" >&2; exit 1; }
echo "verified: signature and SBOM attestation by $identity"

[ "$dry" -eq 1 ] && exit 0

day=$(date -u +%F)
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
awk -v new="$new" -v src="$source" -v day="$day" '
  /^ *# The published image, pinned by digest/ { sub(/: .*/, ": " src ", pinned on " day "."); print; next }
  /^ *image: / { sub(/image: .*/, "image: " new); print; next }
  { print }
' "$file" > "$tmp"
cat "$tmp" > "$file"
git --no-pager diff -- "$file"
echo "Review the diff, then commit it with lsn-push; this script never commits."
