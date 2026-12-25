#!/bin/sh
# Called by the Makefile, by absolute path (/bin/sh scripts/path-check.sh <what> [<path>]), before the first program that make runs, from the root of the
# tree. It prints `ok`, or the reason of a refusal on one line; the Makefile stops on anything but exactly `ok`, so a helper that cannot run is a no.
#   path-check.sh path         every entry of the PATH of the caller (split on ':' only, so a space in an entry is part of it), an empty or relative one
#                              taken from here as make takes it, passes path_rules: never a directory of lsn-socle, by its written path, by a link on its
#                              way or by its real path, never under /proc, no ~ or % (lsn-security, round 11 on 31ef0b7, MUST-2 and SHOULD-1: the check
#                              of the Makefile split on spaces and judged the real path of the end only).
#   path-check.sh tools <dir>  TOOLS_BIN, where git-cliff is downloaded and then run: not in a directory of lsn-socle, by any hop (round 11, nit).
# Its tools come from the system only, PATH=/usr/bin:/bin, as in scripts/make-run.sh (C2).
CALLER_PATH=${PATH-}
PATH=/usr/bin:/bin
export PATH
fail() { printf '%s\n' "$*"; exit 0; }
[ -f ./scripts/run-rules.sh ] || fail "scripts/path-check.sh: run it from the root of lsn-socle"
# shellcheck source=scripts/run-rules.sh
. ./scripts/run-rules.sh
case ${1-} in
  path)
    here=$(pwd -P) || fail "scripts/path-check.sh: the working directory cannot be resolved"
    # a : in it would split an empty or relative entry made from it (nit: the refusal then named a part of a path)
    case $here in *:*) fail "the working directory $here holds a ':': PATH cannot be judged from it, move the tree" ;; esac
    [ -n "$CALLER_PATH" ] || fail "PATH is empty"
    RUN_PATH=; old_ifs=$IFS; IFS=:; set -f
    # a trailing ':' is an empty entry too, which the splitting of the shell drops: the current directory, judged as here
    last=
    case $CALLER_PATH in *:) last=. ;; esac
    for dir in $CALLER_PATH $last; do
      case $dir in /*) ;; '') dir=$here ;; *) dir=$here/$dir ;; esac
      RUN_PATH=${RUN_PATH:+$RUN_PATH:}$dir
    done
    IFS=$old_ifs; set +f
    path_rules ;;
  tools)
    case ${2-} in /*) ;; *) fail "TOOLS_BIN must be an absolute path" ;; esac
    if chain_hits "$2"; then fail "TOOLS_BIN is $2, in a directory of lsn-socle that the containers of the runs can write (or reached through a link into one)"; fi ;;
  *) fail "scripts/path-check.sh: path or tools" ;;
esac
echo ok
