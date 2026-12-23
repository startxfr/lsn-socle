#!/bin/sh
# Runs ansible-navigator for the targets of the Makefile other than `make run` (which scripts/make-run.sh runs the same way):
#   NAV_IMAGE=<image> sh scripts/navigator.sh test tests/<role>/<playbook>.yml   the test-* targets
#   NAV_IMAGE=<image> sh scripts/navigator.sh aws-profile                        ee-check: a fake AWS profile is seen inside the image as make run mounts one
#   NAV_IMAGE=<image> sh scripts/navigator.sh versions                           ee-check: the versions of the tools inside the image (podman, no network)
# The image comes from the environment (the Makefile exports it raw), never from a recipe line that the shell would expand first (lsn-security, round
# 10, L-i). stdin is /dev/null and the output is filtered (scripts/run-rules.sh, run_filtered; L-d).
# Run it from the root of the repository. It calls no cloud API.
#
# What the container gets (lsn-security, round 10, sixth pass):
#   - H1: ansible_runner mounts the current directory READ-WRITE into the container, and the directory of a playbook given by a host path. The navigator runs
#     from an empty private directory, and the tree is mounted READ-ONLY at /lsn-socle-tree, a path that the host does not have, so the runner mounts no
#     directory of the tree: what the container writes never reaches release.mk, ee/pin.sh, the Makefile, .git or .terraform.
#   - M1: the log of the navigator in ~/.local/state/lsn-socle, outside every mount (a link planted in a mounted directory would make it append anywhere).
#   - M2: an empty environment plus a short list, and a private empty HOME: the runner mounts ~/.ssh of HOME and the directory of SSH_AUTH_SOCK when they
#     exist, and the navigator reads its settings from HOME and from ANSIBLE_* variables. Its settings come from this tree, by an absolute path.
#   - ee-check mounts only a fake AWS directory made here; the tests mount the tree read-only, so whatever it holds (untracked or ignored files,
#     .git/config) is readable by their image, which has network access (lsn-security, L-f). The image of these targets is free
#     (EE_LOCAL for the tests, EE_IMAGE for ee-check); the image gate of make run guards what make run mounts.
set -eu
# The tools of this script come from the system only, PATH=/usr/bin:/bin (lsn-security, round 11, C2: id, awk, grep, stat and realpath ran from the PATH
# of the caller before path_rules judged it). The PATH of the caller is kept in CALLER_PATH, judged below, and used only, as RUN_PATH, to find the navigator
# and podman, and as the PATH that they get (podman finds conmon, crun and pasta there). Residuals: make itself, and the sh of the recipes, are found on
# your PATH before anything here runs, so never put a directory of lsn-socle in it; the environment of your shell is trusted (docs/environment-file.md).
CALLER_PATH=${PATH-}
PATH=/usr/bin:/bin; export PATH
umask 077
fail() { echo "navigator.sh: $*" >&2; exit 2; }
[ $# -ge 1 ] || fail "usage: NAV_IMAGE=<image> sh scripts/navigator.sh test tests/<role>/<playbook>.yml | aws-profile | versions"
MODE=$1; shift
IMAGE=${NAV_IMAGE:-}
case $IMAGE in ''|-*|*[!A-Za-z0-9._/:@-]*) fail "the image is not a plain image reference" ;; esac
# the PATH of the caller: the rule of make-run.sh (round 10, sixth pass, lsn-main N3): printable ASCII, at most 4000 characters, absolute directories only
# (an empty or relative entry means the current directory); kept as RUN_PATH, never the PATH of the tools of this script (C2)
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
TREE=$(pwd -P)
# the tree and the home go into --eev and --lf: a ':' or a ',' would add a mount or an option (round 10, sixth pass, lsn-main N1; make-run.sh, A-F5)
case $TREE in /*) ;; *) fail "the working tree does not resolve to an absolute path" ;; esac
case $TREE in *[!A-Za-z0-9._/-]*) fail "the working tree has a character that is not allowed in its path ($TREE)" ;; esac
[ -f "$TREE/ansible-navigator.yml" ] || fail "run it from the root of the repository"
TREE_IN=/lsn-socle-tree
# the runner mounts a playbook path that exists on the host: the path of the tree inside the container must not exist here
[ ! -e "$TREE_IN" ] && [ ! -L "$TREE_IN" ] || fail "$TREE_IN exists on this host: the tree could not be mounted read-only only"
# HOME, the variables of the terminal and PATH: the rules of make run, from the same file (lsn-security, round 10, L-a to L-c)
[ -f ./scripts/run-rules.sh ] || fail "run it from the root of the repository"
. ./scripts/run-rules.sh
uid_rules  # never as root (scripts/run-rules.sh)
home_rules
locale_rules
path_rules
# not from a directory of lsn-socle (B-1); versions runs podman only, not the navigator (round 11, nit)
if [ "$MODE" != versions ]; then
  resolve_program NAVIGATOR "${NAVIGATOR:-ansible-navigator}" "$TREE"
  NAVIGATOR=$PROGRAM
fi
# a HOME in the tree would put the state directory, the log and the directory of the run into the mounted tree (lsn-main N2; make-run.sh refuses it by
# the output root, which would be inside the tree); checked before anything is made under HOME
case "$HOME_REAL/" in "$TREE"/*) fail "HOME is the working tree or inside it ($HOME_REAL): give your own home" ;; esac
STATE=$HOME_REAL/.local/state/lsn-socle
# the state directory and its parents up to HOME: directories, not links, yours, not writable by others, judged before anything is made or changed,
# and again after (scripts/run-rules.sh, own_walk; B-3)
own_walk "the state directory" "$STATE"
mkdir -p "$STATE"
own_walk "the state directory" "$STATE"
chmod 700 "$STATE"
[ ! -L "$STATE/ansible-navigator.log" ] || fail "$STATE/ansible-navigator.log is a link"
RUN=$(mktemp -d "$STATE/nav.XXXXXXXXXX")
trap 'case $RUN in "$STATE"/nav.?*) rm -rf -- "$RUN" ;; esac' EXIT
trap 'exit 130' INT TERM HUP
mkdir -m 700 "$RUN/home" "$RUN/cwd"
LOG=$STATE/ansible-navigator.log

case $MODE in
  test)
    [ $# -eq 1 ] || fail "test takes one playbook"
    case $1 in tests/*.yml) ;; *) fail "the playbook must be a .yml file of tests/" ;; esac
    case $1 in *..*|*[!A-Za-z0-9._/-]*) fail "the playbook must be a plain path under tests/" ;; esac
    [ -f "$TREE/$1" ] || fail "$1 is not a file"
    set -- run "$TREE_IN/$1" --eei "$IMAGE" --lf "$LOG" --eev "$TREE:$TREE_IN:ro"
    ;;
  aws-profile)
    [ $# -eq 0 ] || fail "aws-profile takes no argument"
    A=$RUN/aws
    mkdir -m 700 "$A" "$A/cache"
    printf '[profile lsn-socle-fake]\nregion = eu-west-3\n' > "$A/config"
    set -- exec --eei "$IMAGE" --lf "$LOG" --eev "$A:$A:ro" --senv "AWS_CONFIG_FILE=$A/config" --senv "AWS_SHARED_CREDENTIALS_FILE=$A/credentials" \
      --eev "$A/cache:/root/.aws/sso/cache:ro" -- \
      'aws configure list --profile lsn-socle-fake | grep -q "eu-west-3" && test -d /root/.aws/sso/cache && test ! -e /root/.aws/credentials && test ! -e /root/.aws/config'
    ;;
  versions)
    [ $# -eq 0 ] || fail "versions takes no argument"
    ;;
  *) fail "unknown mode $MODE" ;;
esac

# the environment of make-run.sh: what podman and the navigator need, derived from the checked home, never from the caller
if [ "$MODE" = versions ]; then
  # podman itself, not the navigator: no mount (so nothing to relabel: no label option, round 11, nit), no network (ADR-0006)
  resolve_program podman podman "$TREE"
  set -- "$PROGRAM" run --rm --network=none "$IMAGE" sh -c 'ansible --version | head -3; \
ansible-galaxy collection list 2>/dev/null | grep -E "startx|kubernetes"; tofu version | head -1; oc version --client | head -1; \
openshift-install version | head -1; helm version --short; aws --version; python3.14 --version'
else
  set -- "$NAVIGATOR" "$@"
fi
for name in LANG LC_ALL LC_CTYPE TERM; do
  eval "value=\${$name:-}"
  if [ -n "$value" ]; then set -- "$name=$value" "$@"; fi
done
set -- "PATH=$RUN_PATH" "XDG_CONFIG_HOME=$HOME_REAL/.config" "XDG_DATA_HOME=$HOME_REAL/.local/share" "PYTHONUSERBASE=$HOME_REAL/.local" "$@"
RUNTIME_DIR=/run/user/$(id -u)
if [ -d "$RUNTIME_DIR" ]; then set -- "XDG_RUNTIME_DIR=$RUNTIME_DIR" "$@"; fi
if [ -S "$RUNTIME_DIR/bus" ]; then set -- "DBUS_SESSION_BUS_ADDRESS=unix:path=$RUNTIME_DIR/bus" "$@"; fi
# the engine, for the navigator or for versions, runs rootless (S1): found on the PATH it gets and judged (B-1)
resolve_program podman podman "$TREE"
engine_rules "$PROGRAM" "$RUN/home" "$HOME_REAL"
cd "$RUN/cwd"
rc=0
run_filtered "$RUN/status" env -i "HOME=$RUN/home" "ANSIBLE_NAVIGATOR_CONFIG=$TREE/ansible-navigator.yml" "$@" || rc=$?
exit "$rc"
