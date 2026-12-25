#!/bin/sh
# shellcheck disable=SC2031  # scripts/run-rules.sh sets PATH to RUN_PATH inside $(...) only (round 11 on 31ef0b7, SHOULD-6): here PATH stays /usr/bin:/bin
# The body of `make run`. A person runs it: it is the only step of the Makefile that calls a cloud (ADR-0004).
#
# Everything the person gives (PLAYBOOK, ENV, STEP, SHA, EXTRA, KUBECONFIG_FILE, EE_IMAGE) reaches this script as an ENVIRONMENT VARIABLE RUN_* that make exports
# from $(value ...), the raw text, never as text pasted into a command line, and never expanded by make: no quote, no $(...) of a make variable is part of what the
# shell runs (lsn-security, round 6, MF14). The directories and the names of the tools are configuration of the person, checked here for their characters.
# Each one is judged here, the run-specific ones by scripts/normalise-run.py, which writes the only file of extra variables that Ansible gets (MF12): there is
# no other -e, and the environment file itself is not given to Ansible nor mounted. The argument vector is built here, from validated words, with set --.
#
# usage: make run PLAYBOOK=<playbook> ENV=<file> STEP=<step> [SHA=<plan sha256>] [EXTRA='--check -e socle_k=v'] [KUBECONFIG_FILE=<path>]
# (the script itself reads RUN_PLAYBOOK, RUN_ENV, RUN_STEP, RUN_SHA, RUN_EXTRA, RUN_KUBECONFIG_FILE, RUN_EE_IMAGE and RUN_EE_IMAGE_OVERRIDE)
set -eu
# The tools of this script come from the system only, PATH=/usr/bin:/bin (lsn-security, round 11, C2: id, awk, grep, stat and realpath ran from the PATH
# of the caller before path_rules judged it). The PATH of the caller is kept in CALLER_PATH, judged below, and used only, as RUN_PATH, to find the navigator,
# podman, the AWS CLI and PYTHON, and as the PATH that podman (it finds conmon, crun and pasta there), the navigator and the AWS CLI get; the checker that
# PYTHON runs and refuse-git-path.sh get the fixed PATH. Residuals: make itself, and the sh of the recipes, are found on your PATH before anything here
# runs, so never put a directory of lsn-socle in it; the environment of your shell is trusted (docs/environment-file.md).
CALLER_PATH=${PATH-}
PATH=/usr/bin:/bin; export PATH
umask 077  # what this script creates is private (round 10, B-5: under umask 002 the output root was made 0775, then refused for good)

fail() { echo "make run: $*" >&2; exit 2; }
# the rules shared with scripts/navigator.sh: HOME, the variables of the terminal, PATH (lsn-security, round 10, L-a to L-c)
[ -f ./scripts/run-rules.sh ] || fail "run it from the root of the repository"
. ./scripts/run-rules.sh
uid_rules  # never as root (scripts/run-rules.sh): the first check, before anything is read or made
# valid <name> <extended regular expression>: the value of the variable <name> must match it entirely.
valid() {
  eval "v=\${$1-}"
  # shellcheck disable=SC2154  # v is assigned by the eval above
  case $v in *'
'*) fail "$1 is empty or has a character that is not allowed" ;; esac # grep judges line by line: a second line would pass (lsn-security, round 7, S-4)
  # in the C locale: [A-Za-z] holds no other letter (round 9, N4: a UTF-8 locale let a non-ASCII letter through), and the match does not depend on the caller
  printf '%s\n' "$v" | LC_ALL=C grep -Eq "^($2)\$" || fail "$1 is empty or has a character that is not allowed"
}
# validif <name> <regular expression>: the same, for a variable that may be empty or unset (then it is not passed on).
validif() { eval "[ -z \"\${$1:-}\" ]" || valid "$1" "$2"; }

PYTHON=${PYTHON:-python3}
NAVIGATOR=${NAVIGATOR:-ansible-navigator}
: "${HOME:?HOME is not set}"
valid HOME '/[A-Za-z0-9._/-]{1,200}'
# plain_path <name>: an absolute path written plainly: no //, no . or .. segment, no / at the end (round 10, B1-B3: //etc matched no pattern, <dir>/link/.. was
# judged beside the link and used beyond it, ../ through a directory not there yet slipped past the first check)
plain_path() {
  eval "p=\${$1-}"
  case $p in *//*|*/./*|*/../*|*/.|*/..|*/) fail "$1 must be a plain absolute path: no //, no . or .. segment, no / at the end" ;; esac
}
plain_path HOME

# The PATH of the caller: absolute directories only (an empty or relative entry means the current directory), on one line. The navigator, podman, the AWS CLI
# and PYTHON are found there (RUN_PATH), never the tools of this script. Judged by its length and by a count of the bytes that are not printable ASCII, not by a
# pattern: a bounded repetition of 4000 took minutes in some grep builds (round 9, N4).
[ -n "$CALLER_PATH" ] && [ "${#CALLER_PATH}" -le 4000 ] || fail "PATH is empty or longer than 4000 characters"
[ "$(printf '%s' "$CALLER_PATH" | LC_ALL=C tr -d ' -~' | wc -c)" -eq 0 ] || fail "PATH has a character that is not allowed"
set -f
CLEAN_PATH=; old_ifs=$IFS; IFS=:
for dir in $CALLER_PATH; do
  case $dir in /*) CLEAN_PATH=${CLEAN_PATH:+$CLEAN_PATH:}$dir ;; esac
done
IFS=$old_ifs; set +f
[ -n "$CLEAN_PATH" ] || fail "PATH holds no absolute directory"
RUN_PATH=$CLEAN_PATH

# The variables that the navigator is given (below) are validated here, in every mode, or they are not passed: it writes each one as a line of the file of environment
# variables of podman, so a line break in a value would add a variable (lsn-security, round 8, MF-2). The profile and the regions are also what the AWS CLI reads.
validif AWS_PROFILE '[A-Za-z0-9._@][A-Za-z0-9._@-]{0,99}'
validif AWS_REGION '[a-z0-9-]{1,30}'
validif AWS_DEFAULT_REGION '[a-z0-9-]{1,30}'
locale_rules

# Ansible reads ./ansible.cfg of the working directory: a file there changes the plugin and role paths of the run (round 7, nit). The navigator now runs from an
# empty directory of the run (round 10, H1), so this only keeps a tree that would mislead whoever runs ansible from it by hand.
[ ! -f ansible.cfg ] && [ ! -L ansible.cfg ] || fail "there is an ansible.cfg in $(pwd): move it away, the run reads the settings of the collection only"

PLAYBOOK=${RUN_PLAYBOOK:-}; STEP=${RUN_STEP:-}
[ -n "$PLAYBOOK" ] && [ -n "${RUN_ENV:-}" ] && [ -n "$STEP" ] || fail "usage: make run PLAYBOOK=<playbook> ENV=<environment file> STEP=<step> [SHA=<plan sha256>] [EXTRA='-e k=v'] (see docs/environment-file.md)"
valid PLAYBOOK '[a-z][a-z0-9_]{0,30}'
[ -f "playbooks/$PLAYBOOK.yml" ] || fail "no playbook $PLAYBOOK in playbooks/"
valid NAVIGATOR '[A-Za-z0-9._/-]{1,200}'
valid PYTHON '[A-Za-z0-9._/-]{1,200}'
EE_IMAGE=${RUN_EE_IMAGE:-}
[ -n "$EE_IMAGE" ] || fail "no execution environment image (EE_IMAGE)"
valid EE_IMAGE '[A-Za-z0-9][A-Za-z0-9._/:@-]{0,299}'
# The image is pinned by digest in ansible-navigator.yml, and the guard of the collection is in it: another image is another collection (lsn-security, round 8, SF-3).
# It runs only when the person says so, with the image printed.
PINNED=$(sed -n 's/^ *image: *//p' ansible-navigator.yml | head -n 1)
# typed_on_make <word>...: every word is an argument, as typed, of the nearest make above this script. MAKEFLAGS, GNUMAKEFLAGS and MAKEFILES of the
# environment give make variables of origin "command line" that the Makefile cannot tell from typed ones (round 10, C1): the words are read where only the
# person puts them. Linux /proc; when it cannot be read, or no make is found within six parents, the answer is no.
typed_on_make() {
  pid=$PPID; n=0; comm=
  while [ "$n" -lt 6 ]; do
    comm=$(cat "/proc/$pid/comm" 2>/dev/null) || return 1
    case $comm in make|gmake) break ;; esac
    pid=$(sed 's/^.*) //' "/proc/$pid/stat" 2>/dev/null | cut -d' ' -f2) || return 1
    case $pid in ''|*[!0-9]*|0|1) return 1 ;; esac
    n=$((n + 1))
  done
  case $comm in make|gmake) ;; *) return 1 ;; esac
  # the source first (round 10, B-4): MAKEFLAGS, GNUMAKEFLAGS or MAKEFILES in the environment of that make can give it words and code; then none counts.
  # An environment that cannot be read is a no.
  menv=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null) || { GATE_WHY="the environment of make cannot be read"; return 1; }
  # a case on the whole text, no other program and no I/O: a sed BRE with \| is GNU only (sixth pass), a pipeline took the status of its last command, so
  # an error of grep left GATE_WHY empty and the gate open (lsn-security, round 10, B-6), and a here-document that could not be written (a big environment
  # under ulimit -f or a full /tmp) read nothing and left the gate open too (round 11, M3). A line break inside a value can only add a refusal.
  GATE_WHY=
  for n in MAKEFLAGS GNUMAKEFLAGS MAKEFILES; do
    case "
$menv" in *"
$n="*) GATE_WHY=$n; break ;; esac
  done
  if [ -n "$GATE_WHY" ]; then GATE_WHY="$GATE_WHY is in the environment of make: unset it to run another image"; return 1; fi
  # whole arguments (round 10, N2): an argument that holds a line break would be read as two, so there must be as many lines as arguments; and an argument
  # counts only when it is an assignment and the argument before it is not an option (its value: -o, --eval, -sW and the like; a flag without a value
  # before an assignment makes it not count, which only refuses)
  # The text keeps its last line break (a command substitution drops them all, and trailing empty arguments then balanced the count: round 11, nit): every
  # argument ends with a line break, so the lines are counted with printf '%s'; a read that fails leaves no dot, which is a no.
  args=$(tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null && echo .) || return 1
  case $args in *.) args=${args%.} ;; *) return 1 ;; esac
  [ "$(tr -cd '\0' < "/proc/$pid/cmdline" | wc -c)" -eq "$(printf '%s' "$args" | wc -l)" ] || return 1
  assignments=$(printf '%s' "$args" | {
    IFS= read -r _argv0; before=
    while IFS= read -r arg; do
      case $before in -*) ;; *) case $arg in -*) ;; *=*) printf '%s\n' "$arg" ;; esac ;; esac
      before=$arg
    done
  })
  for word in "$@"; do printf '%s\n' "$assignments" | grep -qxF -- "$word" || return 1; done
}
if [ "$EE_IMAGE" != "$PINNED" ]; then
  [ "${RUN_EE_IMAGE_OVERRIDE:-}" = yes ] || fail "EE_IMAGE is $EE_IMAGE, not the image pinned by digest in ansible-navigator.yml: another image is another collection, without the guard of this one. Confirm with LSN_SOCLE_EE_IMAGE_OVERRIDE=yes (for the image built from your tree: make run ... EE_IMAGE=localhost/lsn-socle-ee:dev LSN_SOCLE_EE_IMAGE_OVERRIDE=yes)."
  GATE_WHY=
  typed_on_make "EE_IMAGE=$EE_IMAGE" "LSN_SOCLE_EE_IMAGE_OVERRIDE=yes" ||
    fail "another image than the pinned one runs only when EE_IMAGE=$EE_IMAGE and LSN_SOCLE_EE_IMAGE_OVERRIDE=yes are typed on the command line of make run (not MAKEFLAGS, GNUMAKEFLAGS or MAKEFILES)${GATE_WHY:+: $GATE_WHY}"
  echo "warning: the run uses $EE_IMAGE, not the pinned image: the digest pin is not in force." >&2
fi
for name in OUTPUT_ROOT CACHE_ROOT AWS_DIR AWS_SSO_CACHE SECRETS_DIR; do
  eval "[ -n \"\${$name-}\" ]" || fail "$name is not set"
  valid "$name" '/[A-Za-z0-9._/-]{1,300}'
  plain_path "$name"
done

# First line of ADR-0004: on the host, where the Git repositories are visible; the roles check again.
env -i "PATH=$PATH" "HOME=$HOME" /bin/sh roles/tofu/files/refuse-git-path.sh "$OUTPUT_ROOT" || fail "OUTPUT_ROOT is inside a Git work tree"
[ -f "$AWS_DIR/config" ] || {
  echo "No AWS config for the lab at $AWS_DIR/config. The execution environment sees only that directory, never the whole ~/.aws." >&2
  echo "Create it with the profile of the lab only: see docs/user-guide/first-run-aws-ipi.md, 'The AWS profile of the lab'." >&2
  exit 2
}
# HOME is read by the checker and by everything the navigator locates (round 9, N2: a HOME of someone else, or one that others can write, holds the user site of
# Python and the cache where the judged file is written). It must be a directory of yours that only you can write; the checker runs with -s (no user site).
# The rules are in scripts/run-rules.sh (also a HOME inside a directory that a run mounts, sixth pass, F5), and PATH holds no directory of lsn-socle (L-c).
home_rules
path_rules
TREE_REAL=$(realpath --canonicalize-existing -- "$(pwd)") || fail "the working tree cannot be resolved"
# The environment file is not in a directory of lsn-socle, by any hop of its path (chain_hits: the written path, each link on its way) nor by its real
# path (real_hits) (lsn-security, round 11, S6; on 31ef0b7, MUST-2; on 4e51ca6, S3 and S10): a container of a run could rewrite it for the next run. Made absolute as the checker does (~ and ~/ from HOME, a relative path from here), which judges its characters.
# shellcheck disable=SC2088  # the text ~ and ~/ that the checker expands, matched as text
case $RUN_ENV in
  '~') env_abs=$HOME ;;
  '~/'*) env_abs=$HOME/${RUN_ENV#\~/} ;;
  /*) env_abs=$RUN_ENV ;;
  *) env_abs=$TREE_REAL/$RUN_ENV ;;
esac
# Every hop is judged (chain_hits, round 11 on 31ef0b7, MUST-2): through a link inside such a directory, the container chose which of your files was read.
if chain_hits "$env_abs" || real_hits "$env_abs"; then
  fail "ENV is $RUN_ENV, in a directory of lsn-socle that the containers of the runs can write (or reached through a link into one): keep the" \
    "environment file elsewhere"
fi
# The same for KUBECONFIG_FILE (round 11 on 4e51ca6, S11): it is mounted and read as the admin credentials of the cluster. A cluster that aws_ipi
# installed needs no KUBECONFIG_FILE (the role takes the kubeconfig of its output directory itself).
if [ -n "${RUN_KUBECONFIG_FILE:-}" ]; then
  # shellcheck disable=SC2088  # the text ~ and ~/ that the checker expands, matched as text
  case $RUN_KUBECONFIG_FILE in
    '~') kc_abs=$HOME ;;
    '~/'*) kc_abs=$HOME/${RUN_KUBECONFIG_FILE#\~/} ;;
    /*) kc_abs=$RUN_KUBECONFIG_FILE ;;
    *) kc_abs=$TREE_REAL/$RUN_KUBECONFIG_FILE ;;
  esac
  if chain_hits "$kc_abs" || real_hits "$kc_abs"; then
    fail "KUBECONFIG_FILE is $RUN_KUBECONFIG_FILE, in a directory of lsn-socle that the containers of the runs can write (or reached through a link" \
      "into one): keep the kubeconfig elsewhere; a cluster that aws_ipi installed needs no KUBECONFIG_FILE"
  fi
fi
# own_dir <label> <path>: in scripts/run-rules.sh
# dedicated <name> <real path>: the only place of each directory of the run, exactly (round 10, A-F2: a deny-list under the home let through ~/go/bin, a
# virtual environment holding the navigator, and other directories of programs; sixth pass, F2: a subdirectory chosen under a read-write root could be swapped
# for a link by the container of a run in progress, after the check). The five places are disjoint: none is equal to, or inside, another.
# The directories between the place and the home are yours and only yours (F6: ~/.local at 0775 let the group replace ~/.local/share).
dedicated() {
  case $1 in
    OUTPUT_ROOT) want=$HOME_REAL/.local/share/lsn-socle ;;
    CACHE_ROOT) want=$HOME_REAL/.cache/lsn-socle ;;
    AWS_DIR) want=$HOME_REAL/.config/lsn/aws ;;
    SECRETS_DIR) want=$HOME_REAL/.config/lsn/secrets ;;
    AWS_SSO_CACHE) want=$HOME_REAL/.aws/sso/cache ;;
    *) fail "$1 has no dedicated directory" ;;
  esac
  [ "$2" = "$want" ] || fail "$1 must be its dedicated directory $want (the run mounts no other directory of yours)"
  q=$(dirname "$2")
  # the walk also stops at / (dirname / is /), and a walk that did not end at the home is refused: a path outside the home, which the line above
  # refuses already, fails closed here too (lsn-main on be1d6c4)
  while [ "$q" != "$HOME_REAL" ] && [ "$q" != / ]; do
    if [ -d "$q" ]; then own_dir "$1" "$q"; fi
    q=$(dirname "$q")
  done
  [ "$q" = "$HOME_REAL" ] || fail "$1 is not under your home ($HOME_REAL)"
}
# git_dir <directory>: it has the shape of a Git directory: HEAD (a file or a link) with objects/ and refs/, or with a commondir file (the Git directory of a
# linked work tree, whose objects are elsewhere: sixth pass, MM9)
git_dir() {
  { [ -f "$1/HEAD" ] || [ -L "$1/HEAD" ]; } && { { [ -d "$1/objects" ] && [ -d "$1/refs" ]; } || [ -f "$1/commondir" ]; }
}
# git_rule <name> <real path>: not in, around or below a Git repository, found by the shape of its files (a .git, or a Git directory: a bare repository),
# whatever GIT_* says (round 10, M1, B-2, A-F6): your home or a directory of lsn-socle kept in Git
git_rule() {
  p=$2
  while [ ! -d "$p" ]; do p=$(dirname "$p"); done
  while :; do
    if [ -d "$p/.git" ] || [ -f "$p/.git" ] || [ -L "$p/.git" ] || git_dir "$p"; then
      fail "$1 is in a Git repository ($p): its hooks would be mounted into the container"
    fi
    [ "$p" = / ] && break
    p=$(dirname "$p")
  done
  env -i "PATH=$PATH" "HOME=$HOME" /bin/sh roles/tofu/files/refuse-git-path.sh "$2" >/dev/null 2>&1 || fail "$1 is inside a Git work tree"
  [ -d "$2" ] || return 0
  # down four levels; an error of the search, more than 60 seconds, or more than 1000 names found is a no
  found=$(timeout -k 5 60 find "$2" -maxdepth 4 \( -name .git -o -name HEAD \) -print 2>&1) || fail "$1 cannot be searched for Git repositories"
  [ "$(printf '%s\n' "$found" | wc -l)" -le 1000 ] || fail "$1 holds too many names to be searched for Git repositories"
  printf '%s\n' "$found" | while IFS= read -r hit; do
    case $hit in
      '') ;;
      */.git) exit 1 ;;
      */HEAD) if git_dir "$(dirname "$hit")"; then exit 1; fi ;;
    esac
  done || fail "$1 holds a Git repository: its hooks would be mounted into the container"
}
# A directory that is mounted into the container (round 8, SF-3 to round 10): judged on its real path, or that of its nearest existing parent when it is
# not there yet; the cheap checks first; before anything is created or changed, and again after. The real path judged is the one that is mounted.
safe_mount() {
  eval "d=\$$1"
  # shellcheck disable=SC2154  # d is assigned by the eval above
  case "$d/" in */.ssh/*|*/.gnupg/*|*/.git/*|*.git/*) fail "$1 is or is inside .ssh, .gnupg or a Git directory: it would be mounted into the container" ;; esac
  a=$d
  while [ ! -d "$a" ]; do a=$(dirname "$a"); done
  r=$(realpath --canonicalize-existing -- "$a") || fail "$1 cannot be resolved"
  [ "$a" = "$d" ] || r=${r%/}/${d#"${a%/}"/}
  # the real path as a value, before anything is created (round 10, A-F5: a ':' in the target of a link went into --eev, after a directory was made)
  case $r in /*) ;; *) fail "$1 does not resolve to an absolute path" ;; esac
  case $r in *[!A-Za-z0-9._/-]*) fail "$1 resolves to a path with a character that is not allowed" ;; esac
  case "$r/" in */.ssh/*|*/.gnupg/*|*/.git/*|*.git/*) fail "$1 is or is inside .ssh, .gnupg or a Git directory: it would be mounted into the container" ;; esac
  dedicated "$1" "$r"
  case "$r/" in "$TREE_REAL"/*) fail "$1 is the working tree or inside it: the tree would be mounted into the container" ;; esac
  case "$TREE_REAL/" in "${r%/}/"*) fail "$1 is a directory above the working tree: the tree would be mounted into the container" ;; esac
  if [ -d "$r" ]; then  # a directory that exists is yours alone (round 10, B5: a 0777 AWS_DIR holds the profile that the run trusts)
    [ "$(stat -c %u "$r")" = "$(id -u)" ] || fail "$1 is not yours: its owner is another user"
    case "$(stat -c %A "$r")" in ?????w????|????????w?) fail "$1 can be written by the group or by everyone" ;; esac
  fi
  git_rule "$1" "$r"
  eval "REAL_$1=\$r"
}
for name in OUTPUT_ROOT CACHE_ROOT AWS_DIR AWS_SSO_CACHE SECRETS_DIR; do safe_mount "$name"; done
mkdir -p "$OUTPUT_ROOT" "$CACHE_ROOT"
chmod 700 "$CACHE_ROOT" || fail "CACHE_ROOT cannot be made private (chmod 700): it is not yours"
[ "$(stat -c %u "$CACHE_ROOT")" = "$(id -u)" ] || fail "CACHE_ROOT is not yours"
for name in OUTPUT_ROOT CACHE_ROOT AWS_DIR AWS_SSO_CACHE SECRETS_DIR; do safe_mount "$name"; done
# what is mounted is the real path that was judged, checked again as a value (round 10, S2, C-1: SECRETS_DIR was still mounted by its written path, and a
# ':' or ',' in the target of a link would go raw into --eev)
for name in OUTPUT_ROOT CACHE_ROOT AWS_DIR AWS_SSO_CACHE SECRETS_DIR; do
  eval "d=\$$name; r=\$REAL_$name"
  if [ -d "$d" ]; then eval "$name=\$r"; valid "$name" '/[A-Za-z0-9._/-]{1,300}'; fi
done
EEV_SECRETS=
[ -d "$SECRETS_DIR" ] && EEV_SECRETS=$SECRETS_DIR
# The containers of the runs write in the output root: a program kept there (a bin/, a virtual environment, any executable file) is what a container may
# have rewritten (lsn-main, 2026-12-21: helper scripts were kept there). The providers that tofu keeps under .terraform/ run in the containers only.
# Bounded to 60 seconds like the search for repositories; three names at most.
progs=$( { timeout -k 5 60 find "$OUTPUT_ROOT" -path '*/.terraform' -prune -o \( -type d \( -name bin -o -name venv -o -name .venv \) -o -type f -perm /111 \) -print \
  2>/dev/null || true; } | head -n 3)
# the names were made by containers: printed through filter_out, the filter of run_filtered (L-d, C1)
[ -z "$progs" ] || printf 'warning: the output root holds programs that the containers of the runs could rewrite, never run them on the host:\n%s\n' "$progs" \
  | filter_out >&2

# The directory of the run: the file of extra variables (mounted read-only, the only thing of it that is), the answer of the checker, the empty user base, the
# HOME of the navigator and its empty working directory. Created by mktemp (0700, unpredictable name) under ~/.local/state/lsn-socle, which no run mounts
# (round 10, sixth pass, F2: under the cache root, the container of a run in progress could plant home/.ssh, replace the file of extra variables or the
# answer of the checker, or drop a .pth into the user base of the next run); removed on exit. The log of the navigator is there too (A-F8, M1).
STATE_DIR=$HOME_REAL/.local/state/lsn-socle
own_walk "the state directory" "$STATE_DIR"  # before anything is made or changed (B-3)
mkdir -p "$STATE_DIR"
own_walk "the state directory" "$STATE_DIR"
chmod 700 "$STATE_DIR"
RUN_DIR=$(mktemp -d "$STATE_DIR/run.XXXXXXXXXX")
# removed only when it is what mktemp made under the state directory (never an empty or another path)
trap 'case $RUN_DIR in "$STATE_DIR"/run.?*) rm -rf -- "$RUN_DIR" ;; esac' EXIT
trap 'exit 130' INT TERM HUP
# The checker runs with an empty environment plus the variables it reads, HOME and PATH (round 8, SF-1: PYTHONUSERBASE beats -E, a usercustomize.py or a .pth
# of a planted user base would run before anything of the checker). -E: no PYTHON* variable; -P (3.11 and later): the directory of the script is not on the
# import path (the script also removes it itself). The user site is never the one of HOME (round 9, N2: HOME alone was enough to run code): -s when PyYAML
# is still found with it; otherwise (the Python of Fedora and RHEL also drops /usr/local/lib/python3.X/site-packages under -s, where pip puts PyYAML in the
# image) the user base is an empty directory of the run, and the run stops unless Python says that its user site is there.
NO_USER_BASE="$RUN_DIR/no-user-base"
mkdir -m 700 "$NO_USER_BASE"
# every start of Python here, the probes too, has the empty user base: none reads the user site of HOME
# -I for this probe (round 10, B4: with -c the current directory comes first on the import path, and a yaml.py there ran); -I is -E -s and more
resolve_program PYTHON "$PYTHON" "$TREE_REAL"  # the checker runs on the host: not from a directory of lsn-socle (B-1)
PYTHON=$PROGRAM
if env -i "HOME=$HOME" "PATH=$PATH" "PYTHONUSERBASE=$NO_USER_BASE" "$PYTHON" -I -c 'import yaml' 2>/dev/null; then
  PYFLAGS="-E -s"
else
  PYFLAGS="-E"
  user_site=$(env -i "HOME=$HOME" "PATH=$PATH" "PYTHONUSERBASE=$NO_USER_BASE" "$PYTHON" -E -c 'import site; print(site.getusersitepackages())' 2>/dev/null) ||
    fail "$PYTHON does not start"
  case "$user_site" in "$NO_USER_BASE"/*) ;; *) fail "the user site of $PYTHON cannot be kept out of HOME: install PyYAML for the system or give PYTHON=<a virtual environment>" ;; esac
fi
# shellcheck disable=SC2086  # PYFLAGS is a list of flags of python, split on purpose
env -i "HOME=$HOME" "PATH=$PATH" "PYTHONUSERBASE=$NO_USER_BASE" "$PYTHON" $PYFLAGS -P -c 0 2>/dev/null && PYFLAGS="$PYFLAGS -P"
# shellcheck disable=SC2086  # PYFLAGS is a list of flags of python, split on purpose
env -i "HOME=$HOME" "PATH=$PATH" "RUN_ENV=${RUN_ENV:-}" "RUN_STEP=$STEP" "RUN_SHA=${RUN_SHA:-}" "RUN_EXTRA=${RUN_EXTRA:-}" "RUN_KUBECONFIG_FILE=${RUN_KUBECONFIG_FILE:-}" \
  "PYTHONUSERBASE=$NO_USER_BASE" "$PYTHON" $PYFLAGS scripts/normalise-run.py --out "$RUN_DIR/vars.json" > "$RUN_DIR/flags"
VARS_JSON="$RUN_DIR/vars.json"
# the navigator starts only with the file the checker wrote: present, a plain file, not empty (round 9, S3)
[ -f "$VARS_JSON" ] && [ ! -L "$VARS_JSON" ] && [ -s "$VARS_JSON" ] || fail "the checker wrote no file of extra variables"
# What the checker prints is a protocol, read strictly (round 8, MF-1): a line is exactly `FLAG --check`, `FLAG --diff` or `KUBECONFIG <absolute path>`, at most one
# KUBECONFIG, and anything else stops the run (a line break in a path would otherwise add a flag).
FLAGS=; KUBECONFIG_ABS=
while IFS= read -r line || [ -n "$line" ]; do  # a last line without a line break is read too (round 10, B6)
  case $line in
    'FLAG --check'|'FLAG --diff') FLAGS="$FLAGS ${line#FLAG }" ;;
    'KUBECONFIG /'*)
      [ -z "$KUBECONFIG_ABS" ] || fail "the checker named two kubeconfig files"
      KUBECONFIG_ABS=${line#KUBECONFIG } ;;
    *) fail "the checker answered something that is not a flag or a kubeconfig path" ;;
  esac
done < "$RUN_DIR/flags"
if [ -n "$KUBECONFIG_ABS" ]; then
  valid KUBECONFIG_ABS '/[A-Za-z0-9._/~-]{1,300}'
  case "$KUBECONFIG_ABS/" in */.ssh/*|*/.gnupg/*) fail "the kubeconfig is inside .ssh or .gnupg" ;; esac
fi

# Fail early on missing or expired AWS credentials (an SSO token cannot be refreshed through a read-only mount). A read-only call, on the host, skipped in
# check mode. Without AWS_PROFILE the default credentials would be used silently: say it, so the person sees which account runs.
CHECK_MODE=
case " $FLAGS " in *" --check "*) CHECK_MODE=1 ;; esac
if [ -z "${AWS_PROFILE:-}" ]; then
  echo "warning: AWS_PROFILE is not set: an AWS call of this step uses the [default] profile of $AWS_DIR/config." >&2
elif [ -z "$CHECK_MODE" ]; then
  # the profile of the lab only, as in the container: an empty environment, the files of AWS_DIR, --profile (round 10: the call inherited the whole shell, and
  # credentials or an endpoint of the shell would be another account than the profile says); the account is checked, never printed
  for name in AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_ENDPOINT_URL AWS_ENDPOINT_URL_STS AWS_CA_BUNDLE; do
    eval "[ -z \"\${$name:-}\" ]" || fail "$name is set in the shell: unset it, the run reads the profile $AWS_PROFILE of $AWS_DIR only"
  done
  resolve_program "the AWS CLI" aws "$TREE_REAL"  # it runs on the host with the profile of the lab: not from a directory of lsn-socle (B-1)
  acct=$(env -i "HOME=$HOME" "PATH=$RUN_PATH" LC_ALL=C "AWS_CONFIG_FILE=$AWS_DIR/config" "AWS_SHARED_CREDENTIALS_FILE=$AWS_DIR/credentials" \
    "$PROGRAM" --profile "$AWS_PROFILE" sts get-caller-identity --query Account --output text 2>/dev/null) || {
    echo "AWS profile '$AWS_PROFILE' has no valid credentials in $AWS_DIR." >&2
    echo "For an SSO profile, run first: AWS_CONFIG_FILE=$AWS_DIR/config aws sso login --profile $AWS_PROFILE" >&2
    exit 2
  }
  case $acct in *'
'*) fail "the AWS profile $AWS_PROFILE answered no account" ;; esac  # judged as one line (round 10, B7)
  printf '%s\n' "$acct" | LC_ALL=C grep -Eq '^[0-9]{12}$' || fail "the AWS profile $AWS_PROFILE answered no account"
  echo "AWS profile $AWS_PROFILE: credentials valid"
fi

# the log of the navigator outside every mounted directory (round 10, A-F8: in the cache root, a link planted from the container would make the navigator
# on the host append to any file of yours); the state directory was checked above, and the log itself is not a link
LOG_DIR=$STATE_DIR
[ ! -L "$LOG_DIR/ansible-navigator.log" ] || fail "$LOG_DIR/ansible-navigator.log is a link"
# the navigator by an absolute path, found before it runs from the empty directory of the run (H1)
resolve_program NAVIGATOR "$NAVIGATOR" "$TREE_REAL"  # not from a directory of lsn-socle (B-1)
NAVIGATOR=$PROGRAM
set -- "$NAVIGATOR" run --eei "$EE_IMAGE" --lf "$LOG_DIR/ansible-navigator.log" "startx.lasuite_socle.$PLAYBOOK"
set -- "$@" --eev "$VARS_JSON:$VARS_JSON:ro" --eev "$OUTPUT_ROOT:$OUTPUT_ROOT:rw" --eev "$CACHE_ROOT:$CACHE_ROOT:rw"
[ -z "$EEV_SECRETS" ] || set -- "$@" --eev "$EEV_SECRETS:$EEV_SECRETS:ro"
if [ -f "$AWS_DIR/config" ]; then
  set -- "$@" --eev "$AWS_DIR:$AWS_DIR:ro" --senv "AWS_CONFIG_FILE=$AWS_DIR/config" --senv "AWS_SHARED_CREDENTIALS_FILE=$AWS_DIR/credentials"
fi
[ ! -d "$AWS_SSO_CACHE" ] || set -- "$@" --eev "$AWS_SSO_CACHE:/root/.aws/sso/cache:ro"
[ -z "$KUBECONFIG_ABS" ] || set -- "$@" --eev "$KUBECONFIG_ABS:$KUBECONFIG_ABS:ro"
set -- "$@" --senv "LSN_SOCLE_HOME=$HOME" --senv "LSN_SOCLE_OUTPUT_ROOT=$OUTPUT_ROOT" -e "@$VARS_JSON"
for flag in $FLAGS; do set -- "$@" "$flag"; done

# The navigator runs from an EMPTY directory of the run (round 10, sixth pass, H1): ansible_runner mounts the current directory READ-WRITE into the container,
# so run from the tree it gave the container release.mk, ee/pin.sh, the Makefile, .git and the .terraform of the host to rewrite. Its settings, the playbook
# (a name of the collection, not a path: the runner mounts the directory of a playbook path) and every file it is given are absolute paths.
# The navigator runs with an EMPTY environment plus a short list (lsn-security, round 7, MF-A). It forwards every ANSIBLE_* and ANSIBLE_NAVIGATOR_* variable of the
# person's shell into the container: ANSIBLE_COLLECTIONS_PATH or ANSIBLE_ROLES_PATH would replace the collection (and with it the guard), ANSIBLE_NAVIGATOR_CONTAINER_OPTIONS
# could add --privileged. Its settings come from this tree only, by ANSIBLE_NAVIGATOR_CONFIG. HOME is an empty directory of the run: the runner mounts ~/.ssh of HOME into
# the container when it exists (S-6), and the navigator reads settings files of HOME. What podman and python locate from HOME is derived from the checked home here,
# never taken from the caller (round 8, SF-1 and SF-2: a planted XDG_CONFIG_HOME holds a containers.conf that adds volumes and variables or names another engine).
# The ~/.config/containers/containers.conf of the person is still read by podman: it is theirs (residual, docs/environment-file.md).
mkdir -m 700 "$RUN_DIR/home" "$RUN_DIR/cwd"
# the engine that the navigator starts (container-engine: podman, in ansible-navigator.yml), found on the PATH it gets and judged (B-1), runs rootless (S1)
resolve_program podman podman "$TREE_REAL"
engine_rules "$PROGRAM" "$RUN_DIR/home" "$HOME"
for name in LANG LC_ALL LC_CTYPE TERM AWS_PROFILE AWS_REGION AWS_DEFAULT_REGION; do
  eval "value=\${$name:-}"
  if [ -n "$value" ]; then set -- "$name=$value" "$@"; fi
done
set -- "PATH=$RUN_PATH" "XDG_CONFIG_HOME=$HOME/.config" "XDG_DATA_HOME=$HOME/.local/share" "PYTHONUSERBASE=$HOME/.local" "$@"
RUNTIME_DIR=/run/user/$(id -u)
if [ -d "$RUNTIME_DIR" ]; then set -- "XDG_RUNTIME_DIR=$RUNTIME_DIR" "$@"; fi
if [ -S "$RUNTIME_DIR/bus" ]; then set -- "DBUS_SESSION_BUS_ADDRESS=unix:path=$RUNTIME_DIR/bus" "$@"; fi
set -- env -i "HOME=$RUN_DIR/home" "ANSIBLE_NAVIGATOR_CONFIG=$TREE_REAL/ansible-navigator.yml" "$@"
cd "$RUN_DIR/cwd"
run_filtered "$RUN_DIR/status" "$@"  # stdin from /dev/null, the output filtered, the status kept (L-d)
