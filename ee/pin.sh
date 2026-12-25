#!/bin/sh
# Proposes the digest of a published tag of the execution environment as the pin of
# ansible-navigator.yml (ADR-0006). Reads Quay anonymously (read-only), verifies the cosign signature and the SBOM
# attestation of that digest (identity: the workflow ee.yml on devel), edits the file, prints the diff.
# It never commits: a person reviews the diff and commits it.
set -eu
# The tools of this script (sed, awk, curl, sha256sum, git and the tools of scripts/run-rules.sh) come from the system only, PATH=/usr/bin:/bin
# (lsn-security, round 11, C2). The PATH of the caller, its absolute entries only, is RUN_PATH: skopeo and cosign are found there, judged by path_rules.
CALLER_PATH=${PATH-}
PATH=/usr/bin:/bin; export PATH
umask 077  # what this script makes is private (round 11, nit)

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
# HOME and PATH by the rules of make run, and no program of a directory of lsn-socle runs here (lsn-security, round 10, B-1: cosign was found on PATH)
fail() { echo "ee/pin.sh: $*" >&2; exit 1; }
RUN_PATH=; old_ifs=$IFS; IFS=:; set -f
for dir in $CALLER_PATH; do case $dir in /*) RUN_PATH=${RUN_PATH:+$RUN_PATH:}$dir ;; esac; done
IFS=$old_ifs; set +f
. ./scripts/run-rules.sh
home_rules
path_rules
on_run_path skopeo || { echo "skopeo is needed" >&2; exit 1; }
resolve_program skopeo skopeo "$PWD"
skopeo=$PROGRAM

digest=$("$skopeo" inspect --no-tags "docker://$repo:$tag" --format '{{.Digest}}')
# exactly sha256: and 64 lowercase hexadecimal digits: the digest goes into the pin and into the reference that cosign checks (round 11, nit)
# The digits are listed one by one: a range [0-9a-f] follows the collation of the locale in some bash builds (round 11 on 31ef0b7, nit).
case "$digest" in
  sha256:*[!0123456789abcdef]*) echo "no digest for $repo:$tag" >&2; exit 1 ;;
  sha256:*) [ "${#digest}" -eq 71 ] || { echo "no digest for $repo:$tag" >&2; exit 1; } ;;
  *) echo "no digest for $repo:$tag" >&2; exit 1 ;;
esac

# Name the devel-<sha12> tag of that digest, so the comment says which commit the image comes from.
source=$tag
if [ "$tag" = devel ]; then
  for t in $("$skopeo" list-tags "docker://$repo" | sed -n 's/^ *"\(devel-[0-9a-f]\{12\}\)",\{0,1\}$/\1/p'); do
    if [ "$("$skopeo" inspect --no-tags "docker://$repo:$t" --format '{{.Digest}}')" = "$digest" ]; then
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
# cosign 3 or later is needed (the signing job of ee.yml uses v3.1.6). The cosign of the workstation is used when it is 3 or
# later; otherwise v3.1.6 is downloaded once into the user cache (no system install), checked against the SHA-256 that
# ee.yml also holds, and checked again at every run.
cosign_version=v3.1.6
cosign_sha256=318a99ade4156a0c4113aa983b46c0a0830fa7896a096c63121ee47b610a94c6
cosign_major() { "$1" version 2>&1 | sed -n 's/^GitVersion: *v\{0,1\}\([0-9]\{1,\}\)\..*/\1/p'; }
cosign=""
tmp=""
part=""
run=""
trap 'rm -f "$tmp" "$part"; [ -z "$run" ] || rm -rf "$run"' EXIT
if on_run_path cosign; then
  resolve_program cosign cosign "$PWD"  # judged before it runs at all (B-1)
  major=$(cosign_major "$PROGRAM")
  case "$major" in ''|*[!0-9]*) major=0 ;; esac
  [ "$major" -ge 3 ] && cosign=$PROGRAM
fi
if [ -z "$cosign" ]; then
  # outside every directory that make run mounts into the container (round 10, A-F1: ~/.cache/lsn-socle is mounted read-write)
  cache="$HOME_REAL/.local/share/lsn-socle-tools/bin"  # the checked home (home_rules): own_walk stops there
  kept="$cache/cosign-$cosign_version"
  # the directory of the tools is yours alone, not a link (round 10, sixth pass, L1)
  # with its parents up to the home, before anything is made, and again after (scripts/run-rules.sh, own_walk; B-3: a link in the middle was followed)
  own_walk "the tools directory" "$cache"
  # shellcheck disable=SC2174  # only the tools directory itself must be 0700; it is checked (owner, not a link) right after
  mkdir -p -m 700 "$cache"
  own_walk "the tools directory" "$cache"
  chmod 700 "$cache"
  if [ ! -f "$kept" ]; then
    [ "$(uname -s)/$(uname -m)" = Linux/x86_64 ] \
      || { echo "no cosign 3 on PATH; the download covers Linux x86_64 only: install cosign 3 yourself" >&2; exit 1; }
    command -v curl >/dev/null 2>&1 || { echo "cosign 3 or later is needed, and curl to fetch it is missing" >&2; exit 1; }
    command -v sha256sum >/dev/null 2>&1 || { echo "sha256sum is needed to check the cosign download, and it is missing" >&2; exit 1; }
    echo "cosign 3 or later not found: downloading cosign $cosign_version into $cache (no system install)"
    part=$(mktemp "$cache/cosign.XXXXXX")
    curl -sSfL -o "$part" "https://github.com/sigstore/cosign/releases/download/$cosign_version/cosign-linux-amd64" \
      || { echo "download of cosign $cosign_version failed" >&2; exit 1; }
    echo "$cosign_sha256  $part" | sha256sum -c - >/dev/null 2>&1 \
      || { echo "refused: the download of cosign $cosign_version does not match the SHA-256 $cosign_sha256; nothing kept" >&2; exit 1; }
    chmod 0755 "$part"
    mv "$part" "$kept"
  fi
  # Checked at every run, on a private copy that is the one run (round 10, sixth pass, L1: checking the kept file then running it left a window between
  # the two): a file of the cache that changed is refused.
  command -v sha256sum >/dev/null 2>&1 || { echo "sha256sum is needed to check $kept, and it is missing" >&2; exit 1; }
  run=$(mktemp -d "$cache/run.XXXXXX")  # in the checked cache, never under TMPDIR (B-8: a TMPDIR in a mounted root reopened the window)
  cp "$kept" "$run/cosign"
  echo "$cosign_sha256  $run/cosign" | sha256sum -c - >/dev/null 2>&1 \
    || { echo "refused: $kept does not match the SHA-256 $cosign_sha256 (remove it to download again)" >&2; exit 1; }
  chmod 0700 "$run/cosign"
  cosign="$run/cosign"
fi
"$cosign" verify --certificate-identity "$identity" --certificate-oidc-issuer "$issuer" "$new" >/dev/null \
  || { echo "refused: no signature of $new by $identity" >&2; exit 1; }
"$cosign" verify-attestation --type spdxjson --certificate-identity "$identity" --certificate-oidc-issuer "$issuer" "$new" >/dev/null \
  || { echo "refused: no SPDX SBOM attestation of $new by $identity" >&2; exit 1; }
echo "verified: signature and SBOM attestation by $identity"

[ "$dry" -eq 1 ] && exit 0

day=$(date -u +%F)
# the new file is made beside the old one, never under TMPDIR, and moved over it: a file of TMPDIR that a container could swap before the copy would have been
# the pin of the next make run (lsn-security, round 11, S1)
tmp=$(mktemp "$file.XXXXXX")
awk -v new="$new" -v src="$source" -v day="$day" '
  /^ *# The published image, pinned by digest/ { sub(/: .*/, ": " src ", pinned on " day "."); print; next }
  /^ *image: / { sub(/image: .*/, "image: " new); print; next }
  { print }
' "$file" > "$tmp"
chmod 644 "$tmp"
mv -fT -- "$tmp" "$file"
git --no-pager diff -- "$file"
echo "Review the diff, then commit it with lsn-push; this script never commits."
