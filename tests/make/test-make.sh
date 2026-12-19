#!/bin/sh
# Host test of what GNU make itself does with what a person types or inherits (make test-make). The image has no make, so this runs on the host; it runs no
# playbook and calls nothing outside: the target run-image only prints the two values that make run would give to scripts/make-run.sh.
#   - the image gate (round 9, N3): EE_IMAGE and LSN_SOCLE_EE_IMAGE_OVERRIDE from the command line only; EE_PUBLISHED never from outside;
#   - plain text (round 8, SF-4): a command substitution typed in a variable, or inherited in one of the names make run reads, is never run.
# usage: sh tests/make/test-make.sh      (from the root of the repository)
set -u
cd "$(dirname "$0")/../.." || exit 2
command -v make >/dev/null 2>&1 || { echo "test-make: make is not found" >&2; exit 2; }
PINNED=$(sed -n 's/^ *image: *//p' ansible-navigator.yml | head -n 1)
[ -n "$PINNED" ] || { echo "test-make: no pinned image in ansible-navigator.yml" >&2; exit 2; }
D=$(mktemp -d "${TMPDIR:-/tmp}/lsn-socle-test-make.XXXXXX") || exit 2
trap 'rm -rf "$D"' EXIT
FAILED=0
CASES=0

# one case: a name, what make printed (stdout and stderr), and the lines it must hold
check() {
  name=$1; out=$2; shift 2
  CASES=$((CASES + 1))
  for want in "$@"; do
    printf '%s\n' "$out" | grep -qxF -- "$want" || { echo "FAIL $name: no line '$want' in:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); return; }
  done
  echo "ok   $name"
}
image() { env -i PATH="$PATH" HOME="$D" "$@" make -s --no-print-directory run-image 2>&1 | sed 's/^Makefile:[0-9]*: //'; }

check "the default is the pinned image" "$(image)" "RUN_EE_IMAGE=$PINNED" "RUN_EE_IMAGE_OVERRIDE="
check "the command line gives another image and the word" \
  "$(env -i PATH="$PATH" HOME="$D" make -s --no-print-directory run-image EE_IMAGE=localhost/lsn-socle-ee:dev LSN_SOCLE_EE_IMAGE_OVERRIDE=yes 2>&1)" \
  "RUN_EE_IMAGE=localhost/lsn-socle-ee:dev" "RUN_EE_IMAGE_OVERRIDE=yes"
check "EE_PUBLISHED and the word from the environment are ignored" \
  "$(image EE_PUBLISHED=attacker.example.invalid/ee:1 LSN_SOCLE_EE_IMAGE_OVERRIDE=yes)" \
  "RUN_EE_IMAGE=$PINNED" "RUN_EE_IMAGE_OVERRIDE=" "LSN_SOCLE_EE_IMAGE_OVERRIDE of the environment is ignored: give it on the command line"
check "EE_IMAGE from the environment is ignored" \
  "$(image EE_IMAGE=attacker.example.invalid/ee:1)" \
  "RUN_EE_IMAGE=$PINNED" "EE_IMAGE of the environment is ignored: give it on the command line, with LSN_SOCLE_EE_IMAGE_OVERRIDE=yes"
check "EE_PUBLISHED and the recorded origins from the command line change nothing" \
  "$(env -i PATH="$PATH" HOME="$D" make -s --no-print-directory run-image EE_PUBLISHED=attacker.example.invalid/ee:1 ORIGIN_EE_IMAGE=command ORIGIN_EE_IMAGE_OVERRIDE=command 2>&1)" \
  "RUN_EE_IMAGE=$PINNED" "RUN_EE_IMAGE_OVERRIDE="

# a command substitution typed on the command line, in any name, or inherited in a name that make run reads, is text: the marker is never created
for v in PLAYBOOK ENV STEP SHA EXTRA KUBECONFIG_FILE EE_IMAGE EE_PUBLISHED EE_LOCAL ENGINE NAVIGATOR NAVIGATOR_LOG PYTHON XDG_CACHE_HOME AWS_PROFILE \
         OUTPUT_ROOT CACHE_ROOT SECRETS_DIR AWS_DIR AWS_SSO_CACHE LSN_SOCLE_EE_IMAGE_OVERRIDE RUN_EE_IMAGE TOFU SANITY_OPTS BUILDER EE_REVISION EE_CREATED \
         FOO_ANYTHING ORIGIN_EE_IMAGE; do
  m="$D/marker-cmd-$v"
  env -i PATH="$PATH" HOME="$D" make -s --no-print-directory run-image "$v=\$(shell touch $m)" >/dev/null 2>&1
  CASES=$((CASES + 1))
  if [ -e "$m" ]; then echo "FAIL a command substitution typed in $v ran"; FAILED=$((FAILED + 1)); fi
done
for v in PLAYBOOK ENV STEP SHA EXTRA KUBECONFIG_FILE EE_IMAGE EE_LOCAL ENGINE NAVIGATOR NAVIGATOR_LOG PYTHON XDG_CACHE_HOME AWS_PROFILE \
         OUTPUT_ROOT CACHE_ROOT SECRETS_DIR AWS_DIR AWS_SSO_CACHE LSN_SOCLE_EE_IMAGE_OVERRIDE RUN_EE_IMAGE EE_PUBLISHED; do
  m="$D/marker-env-$v"
  env -i PATH="$PATH" HOME="$D" "$v=\$(shell touch $m)" make -s --no-print-directory run-image >/dev/null 2>&1
  CASES=$((CASES + 1))
  if [ -e "$m" ]; then echo "FAIL a command substitution inherited in $v ran"; FAILED=$((FAILED + 1)); fi
done
[ "$FAILED" -eq 0 ] && echo "ok   no typed or inherited command substitution ran"

echo "test-make: $CASES cases, $FAILED failed"
[ "$FAILED" -eq 0 ]
