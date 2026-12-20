#!/bin/sh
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
umask 077  # what this script creates is private (round 10, B-5: under umask 002 the output root was made 0775, then refused for good)

fail() { echo "make run: $*" >&2; exit 2; }
# valid <name> <extended regular expression>: the value of the variable <name> must match it entirely.
valid() {
  eval "v=\${$1-}"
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

# PATH: absolute directories only (an empty or relative entry means the current directory), on one line. The tools of this script and of the navigator are found there.
# Judged by its length and by a count of the bytes that are not printable ASCII, not by a pattern: a bounded repetition of 4000 took minutes in some grep builds
# (round 9, N4).
[ -n "$PATH" ] && [ "${#PATH}" -le 4000 ] || fail "PATH is empty or longer than 4000 characters"
[ "$(printf '%s' "$PATH" | LC_ALL=C tr -d ' -~' | wc -c)" -eq 0 ] || fail "PATH has a character that is not allowed"
set -f
CLEAN_PATH=; old_ifs=$IFS; IFS=:
for dir in $PATH; do
  case $dir in /*) CLEAN_PATH=${CLEAN_PATH:+$CLEAN_PATH:}$dir ;; esac
done
IFS=$old_ifs; set +f
[ -n "$CLEAN_PATH" ] || fail "PATH holds no absolute directory"
PATH=$CLEAN_PATH; export PATH

# The variables that the navigator is given (below) are validated here, in every mode, or they are not passed: it writes each one as a line of the file of environment
# variables of podman, so a line break in a value would add a variable (lsn-security, round 8, MF-2). The profile and the regions are also what the AWS CLI reads.
validif AWS_PROFILE '[A-Za-z0-9._@][A-Za-z0-9._@-]{0,99}'
validif AWS_REGION '[a-z0-9-]{1,30}'
validif AWS_DEFAULT_REGION '[a-z0-9-]{1,30}'
validif LANG '[A-Za-z0-9._@-]{1,40}'
validif LC_ALL '[A-Za-z0-9._@-]{1,40}'
validif LC_CTYPE '[A-Za-z0-9._@-]{1,40}'
validif TERM '[A-Za-z0-9._+-]{1,40}'

# Ansible reads ./ansible.cfg of the working directory, which the navigator mounts: a file there changes the plugin and role paths of the run (round 7, nit).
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
  menv=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null) || return 1
  ! printf '%s\n' "$menv" | grep -qE '^(MAKEFLAGS|GNUMAKEFLAGS|MAKEFILES)=' || return 1
  # whole arguments (round 10, N2): an argument that holds a line break would be read as two, so there must be as many lines as arguments; and an argument
  # counts only when it is an assignment and the argument before it is not an option (its value: -o, --eval, -sW and the like; a flag without a value
  # before an assignment makes it not count, which only refuses)
  args=$(tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null) || return 1
  [ "$(tr -cd '\0' < "/proc/$pid/cmdline" | wc -c)" -eq "$(printf '%s\n' "$args" | wc -l)" ] || return 1
  assignments=$(printf '%s\n' "$args" | {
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
  typed_on_make "EE_IMAGE=$EE_IMAGE" "LSN_SOCLE_EE_IMAGE_OVERRIDE=yes" ||
    fail "another image than the pinned one runs only when EE_IMAGE=$EE_IMAGE and LSN_SOCLE_EE_IMAGE_OVERRIDE=yes are typed on the command line of make run (not MAKEFLAGS, GNUMAKEFLAGS or MAKEFILES)"
  echo "warning: the run uses $EE_IMAGE, not the pinned image: the digest pin is not in force." >&2
fi
for name in OUTPUT_ROOT CACHE_ROOT AWS_DIR AWS_SSO_CACHE SECRETS_DIR; do
  eval "[ -n \"\${$name-}\" ]" || fail "$name is not set"
  valid "$name" '/[A-Za-z0-9._/-]{1,300}'
  plain_path "$name"
done

# First line of ADR-0004: on the host, where the Git repositories are visible; the roles check again.
env -i "PATH=$PATH" "HOME=$HOME" sh roles/tofu/files/refuse-git-path.sh "$OUTPUT_ROOT" || fail "OUTPUT_ROOT is inside a Git work tree"
[ -f "$AWS_DIR/config" ] || {
  echo "No AWS config for the lab at $AWS_DIR/config. The execution environment sees only that directory, never the whole ~/.aws." >&2
  echo "Create it with the profile of the lab only: see docs/user-guide/first-run-aws-ipi.md, 'The AWS profile of the lab'." >&2
  exit 2
}
# HOME is read by the checker and by everything the navigator locates (round 9, N2: a HOME of someone else, or one that others can write, holds the user site of
# Python and the cache where the judged file is written). It must be a directory of yours that only you can write; the checker runs with -s (no user site).
[ -d "$HOME" ] && [ ! -L "$HOME" ] || fail "HOME is not a directory"
[ "$(stat -c %u "$HOME")" = "$(id -u)" ] || fail "HOME is not yours: its owner is another user"
case "$(stat -c %A "$HOME")" in ?????w????|????????w?) fail "HOME can be written by the group or by everyone" ;; esac
HOME_REAL=$(realpath --canonicalize-existing -- "$HOME") || fail "HOME cannot be resolved"
TREE_REAL=$(realpath --canonicalize-existing -- "$(pwd)") || fail "the working tree cannot be resolved"
# the home of the account too, beside $HOME (round 10, B-3: with HOME set to another directory, the real home was not judged)
ACCOUNT_REAL=
account_home=$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6) || account_home=
if [ -n "$account_home" ] && [ -d "$account_home" ]; then ACCOUNT_REAL=$(realpath --canonicalize-existing -- "$account_home") || ACCOUNT_REAL=; fi
# home_rule <name> <real path> <home>: under a home, an ALLOW-list (round 10, B-1: a deny-list missed ~/.local/lib/python3.X/site-packages, ~/.config/git,
# ~/.cargo/bin and more, each a way to run code on the host): a path without a hidden component and not ~/bin, or a dedicated directory of lsn-socle
home_rule() {
  [ -n "$3" ] || return 0
  case "$3/" in "${2%/}/"*) fail "$1 is your home directory or a directory above it: it would be mounted whole into the container" ;; esac
  case "$2/" in "$3"/*) ;; *) return 0 ;; esac
  case "$2/" in
    "$3"/.local/share/lsn-socle/*|"$3"/.local/share/lsn-socle-*/*|"$3"/.cache/lsn-socle/*|"$3"/.cache/lsn-socle-*/*|"$3"/.config/lsn/?*/*|\
    "$3"/.aws/sso/cache/*) return 0 ;;
    "$3"/bin/*) fail "$1 is ~/bin, which the host runs programs from" ;;
  esac
  case "${2#"$3"}/" in
    */.*) fail "$1 is under a hidden directory of your home: there only the dedicated directories of lsn-socle are mounted (~/.local/share/lsn-socle, ~/.cache/lsn-socle, ~/.config/lsn/<directory>, ~/.aws/sso/cache)" ;;
  esac
}
# git_rule <name> <real path>: not in, around or below a Git repository, found by the shape of its files (a .git, or HEAD with objects/ and refs/: a bare
# repository), whatever GIT_* says (round 10, M1, B-2: clones two levels down, a directory of bare repositories, GIT_DIR=/nonexistent)
git_rule() {
  case "$2/" in */.git/*|*.git/*) fail "$1 is inside a Git directory" ;; esac
  p=$2
  while [ ! -d "$p" ]; do p=$(dirname "$p"); done
  while :; do
    if [ -d "$p/.git" ] || [ -f "$p/.git" ] || [ -L "$p/.git" ] || { [ -f "$p/HEAD" ] && [ -d "$p/objects" ] && [ -d "$p/refs" ]; }; then
      fail "$1 is in a Git repository ($p): its hooks would be mounted into the container"
    fi
    [ "$p" = / ] && break
    p=$(dirname "$p")
  done
  env -i "PATH=$PATH" "HOME=$HOME" sh roles/tofu/files/refuse-git-path.sh "$2" >/dev/null 2>&1 || fail "$1 is inside a Git work tree"
  [ -d "$2" ] || return 0
  # down four levels (~/src/<host>/<org>/<repository>); an error of the search or more than 1000 names found is a no
  found=$(find "$2" -maxdepth 4 \( -name .git -o -name HEAD \) -print 2>&1) || fail "$1 cannot be searched for Git repositories"
  [ "$(printf '%s\n' "$found" | wc -l)" -le 1000 ] || fail "$1 holds too many names to be searched for Git repositories"
  printf '%s\n' "$found" | while IFS= read -r hit; do
    case $hit in
      '') ;;
      */.git) exit 1 ;;
      */HEAD) h=$(dirname "$hit"); if [ -d "$h/objects" ] && [ -d "$h/refs" ]; then exit 1; fi ;;
    esac
  done || fail "$1 holds a Git repository: its hooks would be mounted into the container"
}
# A directory that is mounted into the container (round 8, SF-3 to round 10): checked on the text and on the real path of the directory, or of its nearest
# existing parent when it is not there yet; before anything is created or changed, and again after. The real path judged is the one that is mounted.
safe_mount() {
  eval "d=\$$1"
  case "$d/" in */.ssh/*|*/.gnupg/*) fail "$1 is or is inside .ssh or .gnupg: it would be mounted into the container" ;; esac
  a=$d
  while [ ! -d "$a" ]; do a=$(dirname "$a"); done
  r=$(realpath --canonicalize-existing -- "$a") || fail "$1 cannot be resolved"
  [ "$a" = "$d" ] || r=${r%/}/${d#"${a%/}"/}
  case "$r/" in */.ssh/*|*/.gnupg/*) fail "$1 is or is inside .ssh or .gnupg: it would be mounted into the container" ;; esac
  case "$r/" in "$TREE_REAL"/*) fail "$1 is the working tree or inside it: the tree would be mounted into the container" ;; esac
  case "$TREE_REAL/" in "${r%/}/"*) fail "$1 is a directory above the working tree: the tree would be mounted into the container" ;; esac
  git_rule "$1" "$r"
  home_rule "$1" "$r" "$HOME_REAL"
  home_rule "$1" "$r" "$ACCOUNT_REAL"
  if [ -d "$r" ]; then  # a directory that exists is yours alone (round 10, B5: a 0777 AWS_DIR holds the profile that the run trusts)
    [ "$(stat -c %u "$r")" = "$(id -u)" ] || fail "$1 is not yours: its owner is another user"
    case "$(stat -c %A "$r")" in ?????w????|????????w?) fail "$1 can be written by the group or by everyone" ;; esac
  fi
  case "$r" in
    /|/etc|/etc/*|/usr|/usr/*|/bin|/bin/*|/sbin|/sbin/*|/lib|/lib/*|/lib64|/lib64/*|/boot|/boot/*|/dev|/dev/*|/proc|/proc/*|/sys|/sys/*|/run|/run/*|\
    /var|/var/lib|/var/lib/*|/var/run|/var/run/*|/var/log|/var/log/*|/var/cache|/var/cache/*|/var/spool|/var/spool/*|/var/mail|/var/mail/*|\
    /opt|/opt/*|/srv|/srv/*|/mnt|/mnt/*|/media|/media/*|/home|/root|/tmp|/var/tmp|/nix|/nix/*)
      fail "$1 is a directory of the system ($r): it would be mounted into the container" ;;
  esac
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

# The only file of extra variables: created by mktemp (0700 directory, unpredictable name) under the cache root, mounted read-only, removed on exit.
RUN_DIR=$(mktemp -d "$CACHE_ROOT/run.XXXXXXXXXX")
trap 'rm -rf "$RUN_DIR"' EXIT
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
if env -i "HOME=$HOME" "PATH=$PATH" "PYTHONUSERBASE=$NO_USER_BASE" "$PYTHON" -I -c 'import yaml' 2>/dev/null; then
  PYFLAGS="-E -s"
else
  PYFLAGS="-E"
  user_site=$(env -i "HOME=$HOME" "PATH=$PATH" "PYTHONUSERBASE=$NO_USER_BASE" "$PYTHON" -E -c 'import site; print(site.getusersitepackages())' 2>/dev/null) ||
    fail "$PYTHON does not start"
  case "$user_site" in "$NO_USER_BASE"/*) ;; *) fail "the user site of $PYTHON cannot be kept out of HOME: install PyYAML for the system or give PYTHON=<a virtual environment>" ;; esac
fi
env -i "HOME=$HOME" "PATH=$PATH" "PYTHONUSERBASE=$NO_USER_BASE" "$PYTHON" $PYFLAGS -P -c 0 2>/dev/null && PYFLAGS="$PYFLAGS -P"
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
  acct=$(env -i "HOME=$HOME" "PATH=$PATH" LC_ALL=C "AWS_CONFIG_FILE=$AWS_DIR/config" "AWS_SHARED_CREDENTIALS_FILE=$AWS_DIR/credentials" \
    aws --profile "$AWS_PROFILE" sts get-caller-identity --query Account --output text 2>/dev/null) || {
    echo "AWS profile '$AWS_PROFILE' has no valid credentials in $AWS_DIR." >&2
    echo "For an SSO profile, run first: AWS_CONFIG_FILE=$AWS_DIR/config aws sso login --profile $AWS_PROFILE" >&2
    exit 2
  }
  case $acct in *'
'*) fail "the AWS profile $AWS_PROFILE answered no account" ;; esac  # judged as one line (round 10, B7)
  printf '%s\n' "$acct" | LC_ALL=C grep -Eq '^[0-9]{12}$' || fail "the AWS profile $AWS_PROFILE answered no account"
  echo "AWS profile $AWS_PROFILE: credentials valid"
fi

set -- "$NAVIGATOR" run --eei "$EE_IMAGE" --lf "$CACHE_ROOT/ansible-navigator.log" "startx.lasuite_socle.$PLAYBOOK"
set -- "$@" --eev "$VARS_JSON:$VARS_JSON:ro" --eev "$OUTPUT_ROOT:$OUTPUT_ROOT:rw" --eev "$CACHE_ROOT:$CACHE_ROOT:rw"
[ -z "$EEV_SECRETS" ] || set -- "$@" --eev "$EEV_SECRETS:$EEV_SECRETS:ro"
if [ -f "$AWS_DIR/config" ]; then
  set -- "$@" --eev "$AWS_DIR:$AWS_DIR:ro" --senv "AWS_CONFIG_FILE=$AWS_DIR/config" --senv "AWS_SHARED_CREDENTIALS_FILE=$AWS_DIR/credentials"
fi
[ ! -d "$AWS_SSO_CACHE" ] || set -- "$@" --eev "$AWS_SSO_CACHE:/root/.aws/sso/cache:ro"
[ -z "$KUBECONFIG_ABS" ] || set -- "$@" --eev "$KUBECONFIG_ABS:$KUBECONFIG_ABS:ro"
set -- "$@" --senv "LSN_SOCLE_HOME=$HOME" --senv "LSN_SOCLE_OUTPUT_ROOT=$OUTPUT_ROOT" -e "@$VARS_JSON"
for flag in $FLAGS; do set -- "$@" "$flag"; done

# The navigator runs with an EMPTY environment plus a short list (lsn-security, round 7, MF-A). It forwards every ANSIBLE_* and ANSIBLE_NAVIGATOR_* variable of the
# person's shell into the container: ANSIBLE_COLLECTIONS_PATH or ANSIBLE_ROLES_PATH would replace the collection (and with it the guard), ANSIBLE_NAVIGATOR_CONTAINER_OPTIONS
# could add --privileged. Its settings come from this tree only, by ANSIBLE_NAVIGATOR_CONFIG. HOME is an empty directory of the run: the runner mounts ~/.ssh of HOME into
# the container when it exists (S-6), and the navigator reads settings files of HOME. What podman and python locate from HOME is derived from the checked home here,
# never taken from the caller (round 8, SF-1 and SF-2: a planted XDG_CONFIG_HOME holds a containers.conf that adds volumes and variables or names another engine).
# The ~/.config/containers/containers.conf of the person is still read by podman: it is theirs (residual, docs/environment-file.md).
mkdir -m 700 "$RUN_DIR/home"
for name in LANG LC_ALL LC_CTYPE TERM AWS_PROFILE AWS_REGION AWS_DEFAULT_REGION; do
  eval "value=\${$name:-}"
  if [ -n "$value" ]; then set -- "$name=$value" "$@"; fi
done
set -- "PATH=$PATH" "XDG_CONFIG_HOME=$HOME/.config" "XDG_DATA_HOME=$HOME/.local/share" "PYTHONUSERBASE=$HOME/.local" "$@"
RUNTIME_DIR=/run/user/$(id -u)
if [ -d "$RUNTIME_DIR" ]; then set -- "XDG_RUNTIME_DIR=$RUNTIME_DIR" "$@"; fi
if [ -S "$RUNTIME_DIR/bus" ]; then set -- "DBUS_SESSION_BUS_ADDRESS=unix:path=$RUNTIME_DIR/bus" "$@"; fi
set -- env -i "HOME=$RUN_DIR/home" "ANSIBLE_NAVIGATOR_CONFIG=$(pwd)/ansible-navigator.yml" "$@"
"$@"
