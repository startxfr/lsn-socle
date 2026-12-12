#!/bin/sh
# Runs inside the pinned execution environment (make release-check, the release workflow; ADR-0008):
# checks that the collection installed in the image is exactly the one of the tree mounted at /src,
# by building the tree and comparing the checksums of the two FILES.json. Nothing is published.
set -eu

case "${1:-}" in
  -h|--help|"")
    echo "usage: $0 <version>   (inside the execution environment, the tree mounted at /src)"
    [ -n "${1:-}" ]; exit $? ;;
esac
version=$1
installed=/usr/share/ansible/collections/ansible_collections/startx/lasuite_socle
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

ansible-galaxy collection build --output-path "$work" /src >/dev/null 2>&1
tarball="$work/startx-lasuite_socle-$version.tar.gz"
[ -f "$tarball" ] || { echo "the tree builds another version than $version (galaxy.yml)" >&2; exit 1; }

got=$(jq -r .collection_info.version "$installed/MANIFEST.json")
[ "$got" = "$version" ] || { echo "the pinned image holds startx.lasuite_socle $got, not $version" >&2; exit 1; }

sums='[.files[] | select(.ftype == "file")] | map({(.name): .chksum_sha256}) | add'
tar -xzOf "$tarball" FILES.json | jq -S "$sums" > "$work/want.json"
jq -S "$sums" "$installed/FILES.json" > "$work/got.json"

differs=$(jq -rn --slurpfile w "$work/want.json" --slurpfile g "$work/got.json" \
  '$w[0] as $a | $g[0] as $b | ([$a, $b] | map(keys) | add | unique)[] | select($a[.] != $b[.])')
if [ -n "$differs" ]; then
  echo "the pinned image holds another collection than this tree: make ee-pin after the release-prep commit" >&2
  echo "$differs" | sed 's/^/  differs: /' >&2
  exit 1
fi
echo "ok: v$version can be tagged; the pinned image holds exactly this collection"
