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

fail() { echo "make run: $*" >&2; exit 2; }
# valid <name> <extended regular expression>: the value of the variable <name> must match it entirely.
valid() {
  eval "v=\${$1-}"
  case $v in *'
'*) fail "$1 is empty or has a character that is not allowed" ;; esac # grep judges line by line: a second line would pass (lsn-security, round 7, S-4)
  printf '%s\n' "$v" | grep -Eq "^($2)\$" || fail "$1 is empty or has a character that is not allowed"
}
# validif <name> <regular expression>: the same, for a variable that may be empty or unset (then it is not passed on).
validif() { eval "[ -z \"\${$1:-}\" ]" || valid "$1" "$2"; }

PYTHON=${PYTHON:-python3}
NAVIGATOR=${NAVIGATOR:-ansible-navigator}
: "${HOME:?HOME is not set}"
valid HOME '/[A-Za-z0-9._/-]{1,200}'

# PATH: absolute directories only (an empty or relative entry means the current directory), on one line. The tools of this script and of the navigator are found there.
valid PATH '[^[:cntrl:]]{1,4000}'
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
validif AWS_PROFILE '[A-Za-z0-9._@-]{1,100}'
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
if [ "$EE_IMAGE" != "$PINNED" ]; then
  [ "${RUN_EE_IMAGE_OVERRIDE:-}" = yes ] || fail "EE_IMAGE is $EE_IMAGE, not the image pinned by digest in ansible-navigator.yml: another image is another collection, without the guard of this one. Confirm with LSN_SOCLE_EE_IMAGE_OVERRIDE=yes (for the image built from your tree: make run ... EE_IMAGE=localhost/lsn-socle-ee:dev LSN_SOCLE_EE_IMAGE_OVERRIDE=yes)."
  echo "warning: the run uses $EE_IMAGE, not the pinned image: the digest pin is not in force." >&2
fi
for name in OUTPUT_ROOT CACHE_ROOT AWS_DIR AWS_SSO_CACHE SECRETS_DIR; do
  eval "[ -n \"\${$name-}\" ]" || fail "$name is not set"
  valid "$name" '/[A-Za-z0-9._/-]{1,300}'
done
EEV_SECRETS=
[ -d "$SECRETS_DIR" ] && EEV_SECRETS=$SECRETS_DIR

# First line of ADR-0004: on the host, where the Git repositories are visible; the roles check again.
sh roles/tofu/files/refuse-git-path.sh "$OUTPUT_ROOT"
[ -f "$AWS_DIR/config" ] || {
  echo "No AWS config for the lab at $AWS_DIR/config. The execution environment sees only that directory, never the whole ~/.aws." >&2
  echo "Create it with the profile of the lab only: see docs/user-guide/first-run-aws-ipi.md, 'The AWS profile of the lab'." >&2
  exit 2
}
mkdir -p "$OUTPUT_ROOT" "$CACHE_ROOT"
chmod 700 "$CACHE_ROOT" 2>/dev/null || true

# A directory that is mounted into the container is never the home directory or one above it, and never holds .ssh or .gnupg (round 8, SF-3: CACHE_ROOT=$HOME
# would mount the whole home read-write, SECRETS_DIR=$HOME/.ssh the keys). Checked on the text and on the real path.
HOME_REAL=$(cd "$HOME" && pwd -P)
safe_mount() {
  eval "d=\$$1"
  case "$d/" in */.ssh/*|*/.gnupg/*) fail "$1 is or is inside .ssh or .gnupg: it would be mounted into the container" ;; esac
  [ -d "$d" ] || return 0
  r=$(cd "$d" && pwd -P) || fail "$1 cannot be entered"
  case "$r/" in */.ssh/*|*/.gnupg/*) fail "$1 is or is inside .ssh or .gnupg: it would be mounted into the container" ;; esac
  case "$HOME_REAL/" in "${r%/}/"*) fail "$1 is your home directory or a directory above it: it would be mounted whole into the container" ;; esac
}
for name in OUTPUT_ROOT CACHE_ROOT AWS_DIR AWS_SSO_CACHE SECRETS_DIR; do safe_mount "$name"; done

# The only file of extra variables: created by mktemp (0700 directory, unpredictable name) under the cache root, mounted read-only, removed on exit.
RUN_DIR=$(mktemp -d "$CACHE_ROOT/run.XXXXXXXXXX")
trap 'rm -rf "$RUN_DIR"' EXIT
trap 'exit 130' INT TERM HUP
# The checker runs with an empty environment plus the variables it reads, HOME and PATH (round 8, SF-1: PYTHONUSERBASE beats -E, a usercustomize.py or a .pth
# of a planted user base would run before anything of the checker). -E: no PYTHON* variable; -P (3.11 and later): the directory of the script is not on the import
# path (the script also removes it itself).
PYFLAGS=-E
env -i "HOME=$HOME" "PATH=$PATH" "$PYTHON" -E -P -c 0 2>/dev/null && PYFLAGS="-E -P"
env -i "HOME=$HOME" "PATH=$PATH" "RUN_ENV=${RUN_ENV:-}" "RUN_STEP=$STEP" "RUN_SHA=${RUN_SHA:-}" "RUN_EXTRA=${RUN_EXTRA:-}" "RUN_KUBECONFIG_FILE=${RUN_KUBECONFIG_FILE:-}" \
  "$PYTHON" $PYFLAGS scripts/normalise-run.py --out "$RUN_DIR/vars.json" > "$RUN_DIR/flags"
VARS_JSON="$RUN_DIR/vars.json"
# What the checker prints is a protocol, read strictly (round 8, MF-1): a line is exactly `FLAG --check`, `FLAG --diff` or `KUBECONFIG <absolute path>`, at most one
# KUBECONFIG, and anything else stops the run (a line break in a path would otherwise add a flag).
FLAGS=; KUBECONFIG_ABS=
while IFS= read -r line; do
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
  acct=$(AWS_CONFIG_FILE="$AWS_DIR/config" AWS_SHARED_CREDENTIALS_FILE="$AWS_DIR/credentials" aws sts get-caller-identity --query Account --output text 2>/dev/null) || {
    echo "AWS profile '$AWS_PROFILE' has no valid credentials in $AWS_DIR." >&2
    echo "For an SSO profile, run first: AWS_CONFIG_FILE=$AWS_DIR/config aws sso login --profile $AWS_PROFILE" >&2
    exit 2
  }
  echo "AWS profile $AWS_PROFILE, account $acct"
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
