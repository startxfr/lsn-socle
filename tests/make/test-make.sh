#!/bin/sh
# Host test of what GNU make itself does with what a person types or inherits (make test-make). The image has no make, so this runs on the host; it runs no
# playbook and calls nothing outside: the target run-image only prints the two values that make run would give to scripts/make-run.sh, and the end-to-end
# cases run make run with a stub in place of the navigator (no AWS_PROFILE: no AWS call; the checker needs python3 with PyYAML of the system).
#   - the image gate (round 9, N3; round 10, C1, C5): EE_IMAGE and LSN_SOCLE_EE_IMAGE_OVERRIDE from the command line only; EE_PUBLISHED never from outside;
#     another image runs only when both words are typed on the command line of make run (not MAKEFLAGS, GNUMAKEFLAGS or MAKEFILES);
#   - plain text (round 8, SF-4; round 10, C2): a command substitution typed in a variable, or inherited in one of the names make run reads, is never run,
#     and a typed name in MAKE% or .% is refused.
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
# one case that must hold a line containing a text
check_has() {
  name=$1; out=$2; want=$3
  CASES=$((CASES + 1))
  printf '%s\n' "$out" | grep -qF -- "$want" && { echo "ok   $name"; return; }
  echo "FAIL $name: no '$want' in:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1))
}
image() { env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" "$@" make -s --no-print-directory run-image 2>&1 | sed 's/^Makefile:[0-9]*: //'; }

check "the default is the pinned image" "$(image)" "RUN_EE_IMAGE=$PINNED" "RUN_EE_IMAGE_OVERRIDE="
check "the command line gives another image and the word" \
  "$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image EE_IMAGE=localhost/lsn-socle-ee:dev LSN_SOCLE_EE_IMAGE_OVERRIDE=yes 2>&1)" \
  "RUN_EE_IMAGE=localhost/lsn-socle-ee:dev" "RUN_EE_IMAGE_OVERRIDE=yes"
check "EE_PUBLISHED and the word from the environment are ignored" \
  "$(image EE_PUBLISHED=attacker.example.invalid/ee:1 LSN_SOCLE_EE_IMAGE_OVERRIDE=yes)" \
  "RUN_EE_IMAGE=$PINNED" "RUN_EE_IMAGE_OVERRIDE=" "LSN_SOCLE_EE_IMAGE_OVERRIDE of the environment is ignored: give it on the command line"
check "EE_IMAGE from the environment is ignored" \
  "$(image EE_IMAGE=attacker.example.invalid/ee:1)" \
  "RUN_EE_IMAGE=$PINNED" "EE_IMAGE of the environment is ignored by make run: give it on the command line, with LSN_SOCLE_EE_IMAGE_OVERRIDE=yes"
check "EE_PUBLISHED and the recorded origins from the command line change nothing" \
  "$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image EE_PUBLISHED=attacker.example.invalid/ee:1 ORIGIN_EE_IMAGE=command ORIGIN_EE_IMAGE_OVERRIDE=command 2>&1)" \
  "RUN_EE_IMAGE=$PINNED" "RUN_EE_IMAGE_OVERRIDE="
check "the environment does not win with make -e (round 10, C5)" \
  "$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" RUN_EE_IMAGE=attacker.example.invalid/ee:1 RUN_EE_IMAGE_OVERRIDE=yes EE_IMAGE=attacker.example.invalid/ee:1 \
     make -e -s --no-print-directory run-image 2>&1 | sed 's/^Makefile:[0-9]*: //')" \
  "RUN_EE_IMAGE=$PINNED" "RUN_EE_IMAGE_OVERRIDE="
check "RUN_EE_IMAGE and RUN_EE_IMAGE_OVERRIDE typed change nothing" \
  "$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image RUN_EE_IMAGE=attacker.example.invalid/ee:1 RUN_EE_IMAGE_OVERRIDE=yes 2>&1)" \
  "RUN_EE_IMAGE=$PINNED" "RUN_EE_IMAGE_OVERRIDE="
check "a typed origin with the word in the environment changes nothing" \
  "$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" LSN_SOCLE_EE_IMAGE_OVERRIDE=yes make -s --no-print-directory run-image ORIGIN_EE_IMAGE_OVERRIDE=command 2>&1 \
     | sed 's/^Makefile:[0-9]*: //')" \
  "RUN_EE_IMAGE_OVERRIDE="
# the other values of make run: typed values win over RUN_* of the environment, with make -e too (round 10, C9)
check "RUN_* of the environment do not beat what is typed" \
  "$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" RUN_STEP=apply RUN_EXTRA=-e RUN_PLAYBOOK=x RUN_ENV=/x RUN_SHA=x RUN_KUBECONFIG_FILE=/x \
     make -s --no-print-directory run-image STEP=render 2>&1)" \
  "RUN_STEP=render" "RUN_EXTRA=" "RUN_PLAYBOOK=" "RUN_ENV=" "RUN_SHA=" "RUN_KUBECONFIG_FILE="
check "RUN_* of the environment do not beat what is typed, with make -e" \
  "$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" RUN_STEP=apply RUN_EXTRA=-e RUN_PLAYBOOK=x RUN_ENV=/x RUN_SHA=x RUN_KUBECONFIG_FILE=/x \
     make -e -s --no-print-directory run-image STEP=render 2>&1)" \
  "RUN_STEP=render" "RUN_EXTRA=" "RUN_PLAYBOOK=" "RUN_ENV=" "RUN_SHA=" "RUN_KUBECONFIG_FILE="

# ee-check proves the AWS mounts with a temporary AWS directory through ee-aws-profile: that target runs the navigator itself, not scripts/make-run.sh,
# so the fixed paths of make run (user decision of 2026-12-20) do not apply to it (make -n: printed, nothing run)
T=$D/aws-tmp; mkdir -p "$T/cache"; printf '[profile lsn-socle-fake]\nregion = eu-west-3\n' > "$T/config"
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -n --no-print-directory ee-aws-profile AWS_DIR="$T" AWS_SSO_CACHE="$T/cache" 2>&1)
check_has "ee-aws-profile mounts its temporary AWS directory" "$out" "--eev \"$T:$T:ro\" --senv \"AWS_CONFIG_FILE=$T/config\""
check_has "ee-aws-profile mounts its temporary SSO cache" "$out" "--eev \"$T/cache:/root/.aws/sso/cache:ro\""
CASES=$((CASES + 1))
if printf '%s\n' "$out" | grep -qF make-run.sh; then echo "FAIL ee-aws-profile goes through make-run.sh"; FAILED=$((FAILED + 1)); else echo "ok   ee-aws-profile does not go through make-run.sh"; fi

# a typed name in MAKE% or .% is refused before anything is expanded (round 10, C2)
for v in MAKE_FOO .FOO; do
  m="$D/marker-make-$v"
  out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image "$v=\$(shell touch $m)" 2>&1)
  rc=$?
  CASES=$((CASES + 1))
  if [ -e "$m" ] || [ "$rc" -eq 0 ]; then echo "FAIL a typed $v ran or was accepted (rc $rc)"; FAILED=$((FAILED + 1)); else echo "ok   a typed $v is refused"; fi
done

# a command substitution typed on the command line, in any other name, or inherited in a name that make run reads, is text: the marker is never created
for v in PLAYBOOK ENV STEP SHA EXTRA KUBECONFIG_FILE EE_IMAGE EE_PUBLISHED EE_LOCAL ENGINE NAVIGATOR NAVIGATOR_LOG PYTHON XDG_CACHE_HOME AWS_PROFILE \
         OUTPUT_ROOT CACHE_ROOT SECRETS_DIR AWS_DIR AWS_SSO_CACHE LSN_SOCLE_EE_IMAGE_OVERRIDE RUN_EE_IMAGE TOFU SANITY_OPTS BUILDER EE_REVISION EE_CREATED \
         FOO_ANYTHING ORIGIN_EE_IMAGE HOME; do
  m="$D/marker-cmd-$v"
  env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image "$v=\$(shell touch $m)" >/dev/null 2>&1
  CASES=$((CASES + 1))
  if [ -e "$m" ]; then echo "FAIL a command substitution typed in $v ran"; FAILED=$((FAILED + 1)); fi
done
for v in PLAYBOOK ENV STEP SHA EXTRA KUBECONFIG_FILE EE_IMAGE EE_LOCAL ENGINE NAVIGATOR NAVIGATOR_LOG PYTHON XDG_CACHE_HOME AWS_PROFILE \
         OUTPUT_ROOT CACHE_ROOT SECRETS_DIR AWS_DIR AWS_SSO_CACHE LSN_SOCLE_EE_IMAGE_OVERRIDE RUN_EE_IMAGE EE_PUBLISHED HOME; do
  m="$D/marker-env-$v"
  env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" "$v=\$(shell touch $m)" make -s --no-print-directory run-image >/dev/null 2>&1
  CASES=$((CASES + 1))
  if [ -e "$m" ]; then echo "FAIL a command substitution inherited in $v ran"; FAILED=$((FAILED + 1)); fi
  m="$D/marker-env-e-$v"
  env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" "$v=\$(shell touch $m)" make -e -s --no-print-directory run-image >/dev/null 2>&1
  CASES=$((CASES + 1))
  if [ -e "$m" ]; then echo "FAIL a command substitution inherited in $v ran with make -e"; FAILED=$((FAILED + 1)); fi
done
[ "$FAILED" -eq 0 ] && echo "ok   no typed or inherited command substitution ran"

# End to end: make run with a stub navigator. Another image runs only when both words are typed on the command line of make (round 10, C1).
# the dedicated directories of the run under the home of the test (round 10, A-F2: make run mounts no other directory)
H=$D/home
(umask 077; mkdir -p "$H/.local/share/lsn-socle" "$H/.cache/lsn-socle" "$H/.config/lsn/aws")
printf '[default]\nregion = eu-north-1\n' > "$H/.config/lsn/aws/config"
printf 'socle_cluster_name: lsnsocle-test\nsocle_gitops: {suiteplatform: {name: dev}}\n' > "$D/env.yml"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/nav-argv"\n' "$D" > "$D/nav.sh"
chmod 755 "$D/nav.sh"
# the stub is also the first ansible-navigator on PATH: a run that would drop NAVIGATOR still never reaches a real navigator
mkdir -m 700 "$D/bin"; cp "$D/nav.sh" "$D/bin/ansible-navigator"
run() {  # run <environment assignments...> -- <make arguments...>
  rm -f "$D/nav-argv"
  set -- "$@"
  envs=; while [ $# -gt 0 ] && [ "$1" != -- ]; do envs="$envs
$1"; shift; done
  shift
  # shellcheck disable=SC2086
  (IFS='
'; env -i PATH="$D/bin:$PATH" SHELL=/bin/sh HOME="$D/home" $envs make -s --no-print-directory run PLAYBOOK=gitops ENV="$D/env.yml" STEP=render NAVIGATOR="$D/nav.sh" \
     AWS_DIR="$H/.config/lsn/aws" OUTPUT_ROOT="$H/.local/share/lsn-socle" CACHE_ROOT="$H/.cache/lsn-socle" AWS_SSO_CACHE="$H/.aws/sso/cache" \
     SECRETS_DIR="$H/.config/lsn/secrets" "$@" 2>&1)
}
if command -v python3 >/dev/null 2>&1 && python3 -I -c 'import yaml' 2>/dev/null && [ -r /proc/self/cmdline ]; then
  out=$(run -- EE_IMAGE=localhost/lsn-socle-ee:dev LSN_SOCLE_EE_IMAGE_OVERRIDE=yes)
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ] && grep -qxF localhost/lsn-socle-ee:dev "$D/nav-argv"; then echo "ok   make run: the two words typed run the other image"
  else echo "FAIL make run: the two words typed did not run the other image:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  out=$(run -- )
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ] && grep -qxF "$PINNED" "$D/nav-argv"; then echo "ok   make run: the pinned image by default"
  else echo "FAIL make run: the pinned image did not run:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  printf 'run: override RUN_EE_IMAGE := attacker.example.invalid/ee:1\nrun: override RUN_EE_IMAGE_OVERRIDE := yes\n' > "$D/planted.mk"
  # attack <label> <environment assignment> -- <make arguments...>: the attacker image never reaches the navigator, and the run was refused by the gate
  # (its message) or ran the pinned image: not a run that failed for another reason (round 10, nit of C)
  attack() {
    label=$1; shift
    out=$(run "$@")
    CASES=$((CASES + 1))
    if [ -f "$D/nav-argv" ] && grep -qF attacker "$D/nav-argv"; then
      echo "FAIL make run: $label ran another image"; FAILED=$((FAILED + 1))
    elif printf '%s\n' "$out" | grep -qF "are typed on the command line of make run" || { [ -f "$D/nav-argv" ] && grep -qxF "$PINNED" "$D/nav-argv"; }; then
      echo "ok   make run: $label does not choose the image"
    else
      echo "FAIL make run: $label failed for another reason:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1))
    fi
  }
  BOTH="EE_IMAGE=attacker.example.invalid/ee:1 LSN_SOCLE_EE_IMAGE_OVERRIDE=yes"
  attack "MAKEFLAGS of the environment" "MAKEFLAGS=$BOTH" --
  attack "GNUMAKEFLAGS of the environment" "GNUMAKEFLAGS=$BOTH" --
  attack "a MAKEFILES of the environment" "MAKEFILES=$D/planted.mk" --
  # one word from the environment and the other typed, both ways (round 10, C8)
  attack "the image from MAKEFLAGS with the word typed" "MAKEFLAGS=EE_IMAGE=attacker.example.invalid/ee:1" -- LSN_SOCLE_EE_IMAGE_OVERRIDE=yes
  attack "the word from MAKEFLAGS with the image typed" "MAKEFLAGS=LSN_SOCLE_EE_IMAGE_OVERRIDE=yes" -- EE_IMAGE=attacker.example.invalid/ee:1
  # with MAKEFLAGS in the environment of make, no word counts, even typed (round 10, B-4: MAKEFLAGS can run code and give words by itself)
  attack "the two words typed beside a MAKEFLAGS of the environment" "MAKEFLAGS=-s" -- EE_IMAGE=attacker.example.invalid/ee:1 LSN_SOCLE_EE_IMAGE_OVERRIDE=yes
  # the words as the value of an option, or inside a typed value with line breaks, do not count (round 10, N2)
  attack "the words as values of -o" "MAKEFLAGS=$BOTH" -- -o EE_IMAGE=attacker.example.invalid/ee:1 -o LSN_SOCLE_EE_IMAGE_OVERRIDE=yes
  attack "the words inside a typed value with line breaks" "MAKEFLAGS=$BOTH" -- "FOO=1
EE_IMAGE=attacker.example.invalid/ee:1
LSN_SOCLE_EE_IMAGE_OVERRIDE=yes"
  # the same rules in a clean environment, where the check of the environment of make does not refuse first (round 10, fifth pass: MC6, MC9, MC10)
  IMG=attacker.example.invalid/ee:1
  attack "the image given with := and only the word typed as an assignment" -- "EE_IMAGE:=$IMG" LSN_SOCLE_EE_IMAGE_OVERRIDE=yes
  attack "the image as the value of -o, in a clean environment" -- "EE_IMAGE:=$IMG" -o "EE_IMAGE=$IMG" LSN_SOCLE_EE_IMAGE_OVERRIDE=yes
  attack "the image inside a typed value with line breaks, in a clean environment" -- "EE_IMAGE:=$IMG" "FOO=1
EE_IMAGE=$IMG" LSN_SOCLE_EE_IMAGE_OVERRIDE=yes
elif [ -n "${CI:-}" ]; then
  CASES=$((CASES + 1)); FAILED=$((FAILED + 1))
  echo "FAIL make run end to end did not run in CI: python3 with PyYAML, or /proc, is missing"
else
  echo "skip make run end to end: python3 with PyYAML of the system, or /proc, is missing here"
fi

echo "test-make: $CASES cases, $FAILED failed"
[ "$FAILED" -eq 0 ]
