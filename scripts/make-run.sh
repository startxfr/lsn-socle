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
# (the script itself reads RUN_PLAYBOOK, RUN_ENV, RUN_STEP, RUN_SHA, RUN_EXTRA, RUN_KUBECONFIG_FILE and RUN_EE_IMAGE)
set -eu

fail() { echo "make run: $*" >&2; exit 2; }
# valid <name> <extended regular expression>: the value of the variable <name> must match it entirely.
valid() {
  eval "v=\${$1-}"
  case $v in *'
'*) fail "$1 is empty or has a character that is not allowed" ;; esac # grep judges line by line: a second line would pass (lsn-security, round 7, S-4)
  printf '%s\n' "$v" | grep -Eq "^($2)\$" || fail "$1 is empty or has a character that is not allowed"
}

PYTHON=${PYTHON:-python3}
NAVIGATOR=${NAVIGATOR:-ansible-navigator}
: "${HOME:?HOME is not set}"
valid HOME '/[A-Za-z0-9._/-]{1,200}'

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
valid EE_IMAGE '[A-Za-z0-9._/:@-]{1,300}'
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

# The only file of extra variables: created by mktemp (0700 directory, unpredictable name) under the cache root, mounted read-only, removed on exit.
RUN_DIR=$(mktemp -d "$CACHE_ROOT/run.XXXXXXXXXX")
trap 'rm -rf "$RUN_DIR"' EXIT
trap 'exit 130' INT TERM HUP
# -E: no PYTHON* variable of the shell; -P (3.11 and later): the directory of the script is not on the import path (the script also removes it itself).
PYFLAGS=-E
"$PYTHON" -E -P -c 0 2>/dev/null && PYFLAGS="-E -P"
"$PYTHON" $PYFLAGS scripts/normalise-run.py --out "$RUN_DIR/vars.json" > "$RUN_DIR/flags"
VARS_JSON="$RUN_DIR/vars.json"
FLAGS=$(grep '^FLAG ' "$RUN_DIR/flags" | cut -d' ' -f2- || true)
KUBECONFIG_ABS=$(grep '^KUBECONFIG ' "$RUN_DIR/flags" | cut -d' ' -f2- || true)

# Fail early on missing or expired AWS credentials (an SSO token cannot be refreshed through a read-only mount). A read-only call, on the host, skipped in
# check mode. Without AWS_PROFILE the default credentials would be used silently: say it, so the person sees which account runs.
CHECK_MODE=
case " $FLAGS " in *" --check "*) CHECK_MODE=1 ;; esac
if [ -z "${AWS_PROFILE:-}" ]; then
  echo "warning: AWS_PROFILE is not set: an AWS call of this step uses the [default] profile of $AWS_DIR/config." >&2
elif [ -z "$CHECK_MODE" ]; then
  valid AWS_PROFILE '[A-Za-z0-9._@-]{1,100}'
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
# the container when it exists (S-6), and the navigator reads settings files of HOME; podman finds its images and registry login through XDG_*, set to the real ones.
: "${XDG_DATA_HOME:=$HOME/.local/share}" "${XDG_CONFIG_HOME:=$HOME/.config}" "${PYTHONUSERBASE:=$HOME/.local}" # python finds its user site (pip install --user) from HOME
mkdir -m 700 "$RUN_DIR/home"
for name in PATH LANG LC_ALL LC_CTYPE TERM XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS XDG_DATA_HOME XDG_CONFIG_HOME PYTHONUSERBASE AWS_PROFILE AWS_REGION AWS_DEFAULT_REGION; do
  eval "isset=\${$name+x}"
  if [ -n "$isset" ]; then eval "value=\$$name"; set -- "$name=$value" "$@"; fi
done
set -- env -i "HOME=$RUN_DIR/home" "ANSIBLE_NAVIGATOR_CONFIG=$(pwd)/ansible-navigator.yml" "$@"
"$@"
