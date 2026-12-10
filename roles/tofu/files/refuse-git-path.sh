#!/bin/sh
# Fails when the given path, or its nearest existing parent, is inside a Git work tree (ADR-0004).
# Usage: refuse-git-path.sh <path>
set -eu
case "${1:-}" in -h|--help|"") echo "usage: $0 <path>: exit 1 if <path> is inside a Git work tree"; exit 0 ;; esac
d=$1
while [ ! -d "$d" ]; do d=$(dirname "$d"); done
if git -C "$d" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "refused: $1 is inside the Git work tree $(git -C "$d" rev-parse --show-toplevel)" >&2
  exit 1
fi
echo "ok: $1 is outside every Git work tree"
