#!/bin/sh
# Fails when the given path, or its nearest existing parent, is inside a Git work tree (ADR-0004).
# Usage: refuse-git-path.sh <path>
set -eu
case "${1:-}" in -h|--help|"") echo "usage: $0 <path>: exit 1 if <path> is inside a Git work tree"; exit 0 ;; esac
d=$1
while [ ! -d "$d" ]; do d=$(dirname "$d"); done
# Fail closed when git cannot answer (a worktree whose git directory is not mounted, a safe.directory refusal): a parent that holds a .git
# entry, directory or file, is a work tree too.
p=$(cd "$d" && pwd -P)
while :; do
  if [ -e "$p/.git" ]; then
    echo "refused: $1 is inside the Git work tree $p (a parent that holds a .git counts, a home directory kept in git too: use another output directory)" >&2
    exit 1
  fi
  [ "$p" = / ] && break
  p=$(dirname "$p")
done
if git -C "$d" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "refused: $1 is inside the Git work tree $(git -C "$d" rev-parse --show-toplevel)" >&2
  exit 1
fi
echo "ok: $1 is outside every Git work tree"
