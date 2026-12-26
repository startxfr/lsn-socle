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
# removed on every way out, a read-only directory too (a rootless image store that a mutant made the real podman write there, MT10, had 0555
# layers): EXIT, and INT or TERM (the harness stops a case with timeout) through exit (lsn-main, 2026-12-25)
cleanup() { chmod -R u+w "$D" 2>/dev/null; rm -rf "$D"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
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

# ee-check proves the AWS mounts through ee-aws-profile, which runs scripts/navigator.sh with a fake AWS directory that the script makes itself: never
# AWS_DIR or AWS_SSO_CACHE (round 10, sixth pass, M2), and not through scripts/make-run.sh (make -n: printed, nothing run)
T=$D/aws-tmp
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -n --no-print-directory ee-aws-profile AWS_DIR="$T" AWS_SSO_CACHE="$T/cache" 2>&1)
check_has "ee-aws-profile runs scripts/navigator.sh aws-profile" "$out" "sh scripts/navigator.sh aws-profile"
CASES=$((CASES + 1))
if printf '%s\n' "$out" | grep -qF -e make-run.sh -e "$T"; then echo "FAIL ee-aws-profile goes through make-run.sh or takes AWS_DIR"; FAILED=$((FAILED + 1))
else echo "ok   ee-aws-profile neither goes through make-run.sh nor takes AWS_DIR"; fi
# the tools of a release outside every directory that make run mounts, and the archive of git-cliff checked on a private copy before each use
# (round 10, fifth pass A-F1, sixth pass L4)
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -n --no-print-directory changelog 2>&1)
check_has "make changelog keeps its tools in ~/.local/share/lsn-socle-tools" "$out" "$D/.local/share/lsn-socle-tools/bin/"
check_has "make changelog checks the SHA-512 of a copy in a private directory" "$out" "mktemp -d"
CASES=$((CASES + 1))
if printf '%s\n' "$out" | grep -qF -e "$D/.local/share/lsn-socle/" -e "$D/.cache/lsn-socle/"; then echo "FAIL make changelog uses a directory that make run mounts"; FAILED=$((FAILED + 1))
else echo "ok   make changelog uses no directory that make run mounts"; fi
CASES=$((CASES + 1))
# shellcheck disable=SC2016  # the text of pin.sh, with its $HOME, is searched literally
if grep -qF 'cache="$HOME_REAL/.local/share/lsn-socle-tools/bin"' ee/pin.sh && ! grep -v '^ *#' ee/pin.sh | grep -qF -e '.cache/lsn-socle' -e '.local/share/lsn-socle/'; then
  echo "ok   ee/pin.sh keeps cosign in ~/.local/share/lsn-socle-tools"
else echo "FAIL ee/pin.sh keeps cosign elsewhere than ~/.local/share/lsn-socle-tools"; FAILED=$((FAILED + 1)); fi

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
# every variable of the environment, not only the names of make run (lsn-security, round 11, S2: TOOLS_BIN of the environment ran at parse time, even under -n)
for v in PLAYBOOK ENV STEP SHA EXTRA KUBECONFIG_FILE EE_IMAGE EE_LOCAL ENGINE NAVIGATOR NAVIGATOR_LOG PYTHON XDG_CACHE_HOME AWS_PROFILE \
         OUTPUT_ROOT CACHE_ROOT SECRETS_DIR AWS_DIR AWS_SSO_CACHE LSN_SOCLE_EE_IMAGE_OVERRIDE RUN_EE_IMAGE EE_PUBLISHED HOME \
         TOOLS_BIN TOFU SANITY_OPTS BUILDER EE_REVISION EE_CREATED FOO_ANYTHING; do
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
# and under make -n, the case of the review (round 11, S2)
m="$D/marker-env-n-TOOLS_BIN"
env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" "TOOLS_BIN=\$(shell touch $m)" make -n -s --no-print-directory help >/dev/null 2>&1
CASES=$((CASES + 1))
if [ -e "$m" ]; then echo "FAIL a command substitution inherited in TOOLS_BIN ran under make -n"; FAILED=$((FAILED + 1)); else echo "ok   make -n runs no command substitution inherited in TOOLS_BIN"; fi
# TOOLS_BIN names a target and goes into recipes: a plain absolute path, or make stops
for v in 'rel/bin' '/a b' "/a'b" '/a;b'; do
  out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" TOOLS_BIN="$v" make -s --no-print-directory run-image 2>&1)
  check_has "make refuses TOOLS_BIN=$v" "$out" "TOOLS_BIN must be a plain absolute path"
done
# the environment never beats an assignment of the Makefile (lsn-security, round 11 on 31ef0b7, MUST-1: with override, an exported BUILD_DIR was what
# make clean removed, VERSION replaced the one of galaxy.yml, and a PLAIN_CHARS that adds characters, plain_rest= or _plain= turned the check of TOOLS_BIN off;
# an emptied PLAIN_CHARS only makes the check refuse more, so the case widens it: round 11 on 4e51ca6, S8, MT46)
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" BUILD_DIR="$D/other-build" make -n -s --no-print-directory clean 2>&1)
CASES=$((CASES + 1))
if printf '%s\n' "$out" | grep -qxF 'rm -rf build .ansible' && ! printf '%s\n' "$out" | grep -qF "$D/other-build"; then
  echo "ok   make clean removes build/, never a BUILD_DIR of the environment"
else echo "FAIL make clean took BUILD_DIR from the environment:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
gv=$(sed -n 's/^version: *//p' galaxy.yml)
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" VERSION=9.9.9-from-env make -n -s --no-print-directory changelog 2>&1)
CASES=$((CASES + 1))
if [ -n "$gv" ] && printf '%s\n' "$out" | grep -qF "\\[$gv\\]" && ! printf '%s\n' "$out" | grep -qF 9.9.9-from-env; then
  echo "ok   make changelog takes the version of galaxy.yml, never VERSION of the environment"
else echo "FAIL make changelog took VERSION from the environment:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
for how in env cmd; do
  if [ "$how" = env ]; then
    out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" TOOLS_BIN='/a;b' PLAIN_CHARS= plain_rest= _plain= make -s --no-print-directory run-image 2>&1)
  else out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image TOOLS_BIN='/a;b' PLAIN_CHARS= plain_rest= _plain= 2>&1); fi
  check_has "make refuses TOOLS_BIN=/a;b with the helpers of its check emptied from the $how" "$out" "TOOLS_BIN must be a plain absolute path"
  if [ "$how" = env ]; then
    out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" TOOLS_BIN='/a;b' 'PLAIN_CHARS=; / a b' make -s --no-print-directory run-image 2>&1)
  else out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image TOOLS_BIN='/a;b' 'PLAIN_CHARS=; / a b' 2>&1); fi
  check_has "make refuses TOOLS_BIN=/a;b with PLAIN_CHARS widened from the $how" "$out" "TOOLS_BIN must be a plain absolute path"
done
# make runs only from the root of the tree: from another directory, with -f, it would run the scripts/ of that directory (round 11 on 4e51ca6, nit)
mkdir -p "$D/elsewhere/scripts"; printf 'echo ok\n' > "$D/elsewhere/scripts/path-check.sh"
out=$(cd "$D/elsewhere" && env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory -f "$OLDPWD/Makefile" help 2>&1)
check_has "make stops when it is run from another directory" "$out" "run make from the root of lsn-socle, where its Makefile is"
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory -C "$(pwd)" -f Makefile run-image 2>&1)
check "make -C <tree> -f Makefile runs" "$out" "RUN_EE_IMAGE=$PINNED"
# a tree whose path holds a ':' is named as such by the PATH check (nit: the refusal named a part of the path of an empty entry)
mkdir -p "$D/co:lon"
cp -R Makefile release.mk scripts ansible-navigator.yml galaxy.yml "$D/co:lon/"
out=$(cd "$D/co:lon" && env -i PATH="$PATH:" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image 2>&1)
check_has "make names a working directory with a ':'" "$out" "holds a ':': PATH cannot be judged from it, move the tree"
# make -e does not replace a name the Makefile sets with override (nit): the test targets keep their navigator
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" NAVIGATOR_TEST='echo replaced' make -e -n -s --no-print-directory test-check 2>&1)
CASES=$((CASES + 1))
if printf '%s\n' "$out" | grep -qF 'scripts/navigator.sh test' && ! printf '%s\n' "$out" | grep -qF 'echo replaced'; then
  echo "ok   make -e keeps NAVIGATOR_TEST of the Makefile"
else echo "FAIL make -e replaced NAVIGATOR_TEST:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
# only a name of A-Za-z0-9_ is evaluated (lsn-security, round 11 on 4e51ca6, S2): a `clean:BUILD_DIR` of the environment is not a variable of the target
# clean, a command substitution in a name does not run, and a function that bash exports (BASH_FUNC_<name>%%) neither runs nor stops make
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" "clean:BUILD_DIR=$D/other-build" make -n -s --no-print-directory clean 2>&1)
CASES=$((CASES + 1))
if printf '%s\n' "$out" | grep -qxF 'rm -rf build .ansible' && ! printf '%s\n' "$out" | grep -qF "$D/other-build"; then
  echo "ok   a clean:BUILD_DIR of the environment is not a variable of the target clean"
else echo "FAIL a clean:BUILD_DIR of the environment reached make clean:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
m="$D/marker-env-name"
env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" "a\$(shell touch $m)=1" make -s --no-print-directory run-image >/dev/null 2>&1
CASES=$((CASES + 1))
if [ -e "$m" ]; then echo "FAIL a command substitution in a name of the environment ran"; FAILED=$((FAILED + 1)); else echo "ok   a command substitution in a name of the environment does not run"; fi
m="$D/marker-bash-func"
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" "BASH_FUNC_lsn%%=() { echo \$(shell touch $m); }" make -s --no-print-directory run-image 2>&1)
CASES=$((CASES + 1))
if [ ! -e "$m" ] && printf '%s\n' "$out" | grep -qxF "RUN_EE_IMAGE=$PINNED"; then echo "ok   a function exported by bash neither runs nor stops make"
else echo "FAIL a function exported by bash ran or stopped make:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
# the skip is safe only while nothing reads such a name (lsn-security, round 12 conditions): no line of the Makefile or of release.mk outside comments
# refers to a variable whose name holds another character than A-Za-z0-9_, but for .VARIABLES and .SHELLSTATUS of make itself
# shellcheck disable=SC2016  # a pattern of make references, searched literally
odd=$(grep -hv '^[[:space:]]*#' Makefile release.mk | grep -oE '\$[({][^ ,:(){}$]*[^A-Za-z0-9_ ,:(){}$][^ ,:(){}$]*[)}]' | grep -vxF -e '$(.VARIABLES)' -e '$(.SHELLSTATUS)' | sort -u)
CASES=$((CASES + 1))
if [ -z "$odd" ]; then echo "ok   the Makefile reads no variable whose name holds another character"
else echo "FAIL the Makefile reads variables whose names hold another character:"; printf '%s\n' "$odd" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
# positive controls: make and make -e pass with the usual variables of a login and with names of other characters (FOO-BAR, a function of bash)
for e in '' -e; do
  out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" LANG=C.UTF-8 TERM=xterm-256color LOGNAME=someone USER=someone FOO-BAR=1 \
        "BASH_FUNC_lsn%%=() { echo hi; }" make $e -s --no-print-directory run-image 2>&1)
  check "make ${e:-without -e} passes with the usual environment and names of other characters" "$out" "RUN_EE_IMAGE=$PINNED"
done
# Not tested, a residual of make itself (docs/environment-file.md): a command substitution in a NAME typed on the command line is expanded by make when
# it reads its arguments, before the first line of any Makefile (on make 4.3 it runs when SHELL is set, also with a Makefile of one empty rule, and
# fails with "-c: No such file or directory" without SHELL). The person types their own command.
# a typed name with another character, and a typed PATH or SHELL, on the command line or through MAKEFLAGS, are refused (S1 and a nit): make runs its
# $(shell ...) calls, scripts/path-check.sh among them, with the PATH it started with
for a in 'a.b=1' 'a%b=1' 'a-b=1'; do
  out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image "$a" 2>&1)
  check_has "make refuses a typed name ${a%%=*}" "$out" "a name given on the command line holds a character other than A-Za-z0-9_"
done
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image "PATH=$PATH" 2>&1)
check_has "make refuses PATH on its command line" "$out" "PATH cannot be given on the command line of this Makefile"
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" MAKEFLAGS="PATH=$PATH" make -s --no-print-directory run-image 2>&1)
check_has "make refuses PATH through MAKEFLAGS" "$out" "PATH cannot be given on the command line of this Makefile"
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image SHELL=/bin/sh 2>&1)
check_has "make refuses SHELL on its command line" "$out" "SHELL cannot be given on the command line of this Makefile"
# the three lines of the environment, exactly (round 11 on 9e35fd2, MF3: the second loop matched the word `environment` alone and hid a first loop that
# left HOME out; here in test-make too, so that a mutant moved to another group is still killed), and the last check working: a copy of the Makefile
# whose first loop leaves HOME out stops before anything is expanded
# shellcheck disable=SC2016  # the text of the Makefile, searched literally
for line in \
  '$(foreach v,$(filter-out MAKE% .% $(NAME_HELPERS),$(.VARIABLES)),$(if $(filter-out environment,$(origin $(v))),,$(if $(call name_rest,$(v)),,$(eval $(v) := $$(value $(v))))))' \
  '$(foreach v,$(filter-out MAKE% .% $(NAME_HELPERS),$(.VARIABLES)),$(if $(and $(filter environment,$(firstword $(origin $(v)))),$(filter override,$(word 2,$(origin $(v))))),$(if $(call name_rest,$(v)),,$(eval override $(v) := $$(value $(v))))))' \
  '$(foreach v,$(filter-out MAKE% .% $(NAME_HELPERS),$(.VARIABLES)),$(if $(filter environment,$(firstword $(origin $(v)))),$(if $(call name_rest,$(v)),,$(error $(v) of the environment was not made plain))))'; do
  CASES=$((CASES + 1))
  if [ "$(grep -cxF -- "$line" Makefile)" = 1 ]; then echo "ok   the Makefile holds once: ${line#*\$(.VARIABLES)),}"
  else echo "FAIL the Makefile does not hold exactly once: $line"; FAILED=$((FAILED + 1)); fi
done
mkdir -p "$D/mf3"
cp -R Makefile release.mk scripts ansible-navigator.yml galaxy.yml "$D/mf3/"
# shellcheck disable=SC2016  # the text of the first loop, searched literally
n=$(grep -nF '$(eval $(v) := $$(value $(v))))))' "$D/mf3/Makefile" | cut -d: -f1)
sed -i "${n:-0}s/(NAME_HELPERS),/(NAME_HELPERS) HOME,/" "$D/mf3/Makefile"
m="$D/marker-mf3"
out=$(cd "$D/mf3" && env -i PATH="$PATH" SHELL=/bin/sh HOME="\$(shell touch $m)" make -s --no-print-directory run-image 2>&1)
CASES=$((CASES + 1))
if [ -n "$n" ] && [ ! -e "$m" ] && printf '%s\n' "$out" | grep -qF 'HOME of the environment was not made plain'; then
  echo "ok   the last check stops make when the first loop leaves a variable of the environment out"
else echo "FAIL the last check did not stop make (line ${n:-none}):"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
# and under make -e, a copy whose second loop takes nothing: the variables keep the origin `environment override`, which the last check sees too
# (the first it meets may be another one than HOME, MFLAGS for one)
mkdir -p "$D/mf1"
cp -R Makefile release.mk scripts ansible-navigator.yml galaxy.yml "$D/mf1/"
# shellcheck disable=SC2016  # the text of the second loop, searched literally
n=$(grep -nF '$(if $(and $(filter environment,$(firstword $(origin $(v)))),$(filter override,$(word 2,$(origin $(v))))),' "$D/mf1/Makefile" | cut -d: -f1)
sed -i "${n:-0}s/\$(if \$(and \$(filter environment,\$(firstword \$(origin \$(v)))),\$(filter override,\$(word 2,\$(origin \$(v))))),/\$(if \$(filter nothing,\$(origin \$(v))),/" \
  "$D/mf1/Makefile"
m="$D/marker-mf1"
out=$(cd "$D/mf1" && env -i PATH="$PATH" SHELL=/bin/sh HOME="\$(shell touch $m)" make -e -s --no-print-directory run-image 2>&1)
CASES=$((CASES + 1))
# shellcheck disable=SC2016  # the text of the copy, searched literally
if [ -n "$n" ] && grep -qF '$(if $(filter nothing,$(origin $(v))),' "$D/mf1/Makefile" && [ ! -e "$m" ] \
   && printf '%s\n' "$out" | grep -qF ' of the environment was not made plain'; then
  echo "ok   the last check stops make -e when the second loop leaves a variable of the environment out"
else echo "FAIL the last check did not stop make -e (line ${n:-none}):"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
# a space, a tab or a line break at either end of TOOLS_BIN (SHOULD-5: $(strip) and $(words) did not see them; from the environment: make itself strips
# a leading blank of a value typed on its command line, TOOLS_BIN=' /a' arrives as /a, round 11 on 4e51ca6, S10), and a TOOLS_BIN in a directory of
# lsn-socle, by its path or through a link (nit): git-cliff is downloaded there and then run on the host
tools_refused() {
  out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" TOOLS_BIN="$2" make -s --no-print-directory run-image 2>&1)
  check_has "make refuses TOOLS_BIN $1" "$out" "${3:-TOOLS_BIN must be a plain absolute path}"
}
nl='
'
tools_refused "with a space at its start" ' /a/b'
tools_refused "with a space at its end" '/a/b '
tools_refused "with a line break at its start" "$nl/a/b"
tools_refused "with a line break at its end" "/a/b$nl"
tools_refused "with a tab at its end" "$(printf '/a/b\t')"
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image 'TOOLS_BIN=/a/b ' 2>&1)
check_has "make refuses TOOLS_BIN with a space at its end on the command line" "$out" "TOOLS_BIN must be a plain absolute path"
tools_refused "in a directory of lsn-socle" "$D/home/.cache/lsn-socle/tools" "TOOLS_BIN is $D/home/.cache/lsn-socle/tools, in a directory of lsn-socle"
# the same directory written with ./, // or x/..: only the walk of chain_hits sees it (path-check.sh tools has no second check on the real path;
# lsn-security on e4f16b9, MLK1)
for t in "$D/home/.cache/./lsn-socle/tools" "$D/home/.cache//lsn-socle/tools" "$D/home/.cache/x/../lsn-socle/tools"; do
  tools_refused "written $t" "$t" "TOOLS_BIN is $t, in a directory of lsn-socle"
done
ln -s "$D/home/.cache/lsn-socle" "$D/tools-link"
tools_refused "through a link into a directory of lsn-socle" "$D/tools-link/bin" "TOOLS_BIN is $D/tools-link/bin, in a directory of lsn-socle"
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" TOOLS_CHECK=ok TOOLS_BIN="$D/tools-link/bin" make -s --no-print-directory run-image 2>&1)
check_has "make: TOOLS_CHECK=ok of the environment does not replace the check of TOOLS_BIN" "$out" "TOOLS_BIN is $D/tools-link/bin, in a directory of lsn-socle"
out=$(env -i PATH="$PATH" SHELL=/bin/sh HOME="$D" make -s --no-print-directory run-image TOOLS_CHECK=ok TOOLS_BIN="$D/tools-link/bin" 2>&1)
check_has "make: TOOLS_CHECK=ok of the command line does not replace the check of TOOLS_BIN" "$out" "TOOLS_BIN is $D/tools-link/bin, in a directory of lsn-socle"

# End to end: make run with a stub navigator. Another image runs only when both words are typed on the command line of make (round 10, C1).
# the dedicated directories of the run under the home of the test (round 10, A-F2: make run mounts no other directory)
H=$D/home
(umask 077; mkdir -p "$H/.local/share/lsn-socle" "$H/.cache/lsn-socle" "$H/.config/lsn/aws")
printf '[default]\nregion = eu-north-1\n' > "$H/.config/lsn/aws/config"
printf 'socle_cluster_name: lsnsocle-test\nsocle_gitops: {suiteplatform: {name: dev}}\n' > "$D/env.yml"
# shellcheck disable=SC2016  # the body of the stub, expanded when it runs
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/nav-argv"\nprintf "%%s" "$PATH" > "%s/nav-path"\n' "$D" "$D" > "$D/nav.sh"
chmod 755 "$D/nav.sh"
# the stub is also the first ansible-navigator on PATH: a run that would drop NAVIGATOR still never reaches a real navigator
mkdir -m 700 "$D/bin"; cp "$D/nav.sh" "$D/bin/ansible-navigator"
# and a podman that answers whether it runs rootless (lsn-security, round 11, S1): the word in podman-says (true when there is none; fail exits 1, none
# prints nothing), and false whenever a variable of the caller reaches it (the engine is asked under env -i)
# shellcheck disable=SC2016  # the body of the stub, expanded when it runs
printf '#!/bin/sh\ncase $1 in info) printf "%%s" "$PATH" > "%s/podman-path"; [ -z "${PLANTED:-}" ] || { echo false; exit 0; }; a=true; [ ! -f "%s/podman-says" ] || read -r a < "%s/podman-says"; case $a in fail) exit 1 ;; none) exit 0 ;; sleep) exec sleep 100 ;; esac; echo "$a" ;; esac\nexit 0\n' "$D" "$D" "$D" > "$D/bin/podman"
chmod 755 "$D/bin/podman"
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
# run_direct <environment assignments...>: scripts/make-run.sh without make, with what the Makefile exports for the default run (the pinned image), so that the
# checks of the script are seen even where the Makefile refuses first (PATH: round 11, M1)
run_direct() {
  rm -f "$D/nav-argv"
  (IFS='
'; envs=$*
  # shellcheck disable=SC2086  # the assignments, one per line, split on purpose
  # RUN_NS=1: in a new user namespace that maps no uid (unshare -U; make itself cannot start a program there, so only without make)
  ${RUN_NS:+unshare} ${RUN_NS:+-U} env -i PATH="$D/bin:$PATH" HOME="$D/home" RUN_PLAYBOOK=gitops RUN_ENV="$D/env.yml" RUN_STEP=render RUN_EE_IMAGE="$PINNED" NAVIGATOR="$D/nav.sh" \
     AWS_DIR="$H/.config/lsn/aws" OUTPUT_ROOT="$H/.local/share/lsn-socle" CACHE_ROOT="$H/.cache/lsn-socle" AWS_SSO_CACHE="$H/.aws/sso/cache" \
     SECRETS_DIR="$H/.config/lsn/secrets" $envs /bin/sh scripts/make-run.sh 2>&1)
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
  # the engine is asked with the PATH that the navigator gets, the judged PATH of the caller, where podman finds conmon, crun and pasta (S1; C2)
  CASES=$((CASES + 1))
  np=$(cat "$D/nav-path" 2>/dev/null); pp=$(cat "$D/podman-path" 2>/dev/null)
  case $np in "$D/bin:"*) np_ok=1 ;; *) np_ok= ;; esac
  if [ -n "$np_ok" ] && [ "$pp" = "$np" ]; then echo "ok   make run: the engine and the navigator get the same PATH, the one of the caller"
  else echo "FAIL make run: the engine got PATH '$pp', the navigator '$np'"; FAILED=$((FAILED + 1)); fi
  # the checker that PYTHON runs gets the fixed PATH, never the one of the caller (C2)
  PYABS=$(command -v python3)
  # shellcheck disable=SC2016  # the body of the stub, expanded when it runs
  printf '#!/bin/sh\nprintf "%%s\\n" "$PATH" >> "%s/py-path"\nexec "%s" "$@"\n' "$D" "$PYABS" > "$D/pyrec.sh"; chmod 755 "$D/pyrec.sh"
  rm -f "$D/py-path"; out=$(run "PYTHON=$D/pyrec.sh" --)
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ] && [ -s "$D/py-path" ] && ! grep -qvxF /usr/bin:/bin "$D/py-path"; then echo "ok   make run: the checker gets PATH=/usr/bin:/bin"
  else echo "FAIL make run: the checker got another PATH, or no run:"; cat "$D/py-path" 2>/dev/null | sed 's/^/    /'; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  # PATH holds no directory of lsn-socle, by its written path or by its real path through a link (lsn-security, round 10, L-c)
  ln -s "$H/.cache/lsn-socle" "$D/cache-link"
  # make itself refuses first (the Makefile, by scripts/path-check.sh, before any program of that PATH runs), and make-run.sh refuses by itself (M1).
  # A linked entry whose target holds a realpath that lies (it answers /usr/bin) is refused by both: the real path comes from /usr/bin/realpath (C2).
  # The entries exist: a missing one holds no program, and make-run.sh judges it by its real path all the same.
  mkdir -p "$H/.cache/lsn-socle/bin" "$H/.cache/lsn-socle/lie"; ln -s "$H/.cache/lsn-socle/lie" "$D/mybin"
  # shellcheck disable=SC2016  # the body of the stub, expanded when it runs
  printf '#!/bin/sh\necho realpath >> "%s/tool-ran"\necho /usr/bin\n' "$D" > "$H/.cache/lsn-socle/lie/realpath"; chmod 755 "$H/.cache/lsn-socle/lie/realpath"
  for p in "$H/.cache/lsn-socle/bin" "$D/cache-link/bin" "$H/.local/state/lsn-socle" "$D/mybin"; do
    rm -f "$D/nav-argv" "$D/tool-ran"; out=$(run "PATH=$p:$D/bin:$PATH" --)
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && [ ! -f "$D/tool-ran" ] && printf '%s\n' "$out" | grep -qF "*** PATH holds $p, a directory of lsn-socle"; then echo "ok   make: refuses PATH with $p"
    else echo "FAIL make: PATH with $p was not refused by the Makefile:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
    rm -f "$D/tool-ran"; out=$(run_direct "PATH=$p:$D/bin:$PATH")
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && [ ! -f "$D/tool-ran" ] && printf '%s\n' "$out" | grep -qF "make run: PATH holds $p, a directory of lsn-socle"; then echo "ok   make-run.sh: refuses PATH with $p"
    else echo "FAIL make-run.sh: PATH with $p was not refused, or a tool of it ran:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  done
  rm -f "$D/tool-ran"
  # every hop of a link chain (lsn-security, round 11 on 31ef0b7, MUST-2): a link inside a directory of lsn-socle belongs to the container, which can point
  # it elsewhere once the end was judged. A link to a link into the cache; an entry whose end is a plain directory now, through a link of the cache (the
  # swap); an entry with a space in its name, which the Makefile split on before (SHOULD-1): refused by the Makefile and by make-run.sh
  mkdir -p "$H/.cache/lsn-socle/hop" "$D/benign" "$D/sp"
  ln -s "$D/cache-link/hop" "$D/hop2"
  ln -s "$D/benign" "$H/.cache/lsn-socle/hop/flip"; ln -s "$H/.cache/lsn-socle/hop/flip" "$D/swap"
  ln -s "$H/.cache/lsn-socle/hop" "$D/sp/my bin"
  for p in "$D/hop2" "$D/swap" "$D/sp/my bin"; do
    rm -f "$D/nav-argv"; out=$(run "PATH=$p:$D/bin:$PATH" --)
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && printf '%s\n' "$out" | grep -qF "*** PATH holds $p, a directory of lsn-socle"; then echo "ok   make: refuses PATH with $p (a link on its way)"
    else echo "FAIL make: PATH with $p was not refused by the Makefile:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
    out=$(run_direct "PATH=$p:$D/bin:$PATH")
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && printf '%s\n' "$out" | grep -qF "make run: PATH holds $p, a directory of lsn-socle"; then echo "ok   make-run.sh: refuses PATH with $p (a link on its way)"
    else echo "FAIL make-run.sh: PATH with $p was not refused:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  done
  # the answer of the check cannot be given from outside: PATH_CHECK=ok of the environment or of the command line
  for how in env cmd; do
    rm -f "$D/nav-argv"
    if [ "$how" = env ]; then out=$(run "PATH_CHECK=ok" "PATH=$D/swap:$D/bin:$PATH" --); else out=$(run "PATH=$D/swap:$D/bin:$PATH" -- PATH_CHECK=ok); fi
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && printf '%s\n' "$out" | grep -qF "*** PATH holds $D/swap, a directory of lsn-socle"; then echo "ok   make: PATH_CHECK=ok of the $how does not replace the check"
    else echo "FAIL make: PATH_CHECK=ok of the $how replaced the check:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  done
  # a link to a plain directory is still accepted
  ln -s "$D/benign" "$D/ok-link"
  rm -f "$D/nav-argv"; out=$(run "PATH=$D/ok-link:$D/bin:$PATH" --)
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ]; then echo "ok   make run: a PATH entry linked to a plain directory is accepted"
  else echo "FAIL make run: a PATH entry linked to a plain directory was refused:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  # a loop of links is a no (more than 40 links), and a .. after a plain directory comes back to the swap link, which is judged
  ln -s "$D/loop-b" "$D/loop-a"; ln -s "$D/loop-a" "$D/loop-b"
  out=$(run_direct "PATH=$D/loop-a:$D/bin:$PATH")
  check_has "make-run.sh: refuses PATH with a loop of links" "$out" "make run: PATH holds $D/loop-a, a directory of lsn-socle"
  out=$(run_direct "PATH=$D/benign/../swap:$D/bin:$PATH")
  check_has "make-run.sh: refuses PATH with $D/benign/../swap" "$out" "make run: PATH holds $D/benign/../swap, a directory of lsn-socle"
  # the name of the interpreter of a #! line ends at a space or a tab only, as the kernel reads it: a \v does not end it (nit)
  printf '#!/usr/bin/env\013%s/.cache/lsn-socle/bin/x\n' "$H" > "$D/nav-vt.sh"; chmod 755 "$D/nav-vt.sh"
  out=$(run_direct "NAVIGATOR=$D/nav-vt.sh")
  check_has "make-run.sh: judges the whole interpreter of a #! line with a \\v" "$out" "make run: NAVIGATOR runs /usr/bin/env"
  # no entry under /proc (/proc/self/cwd is judged at the tree and used from the directory of the run), no ~ or % (nit)
  out=$(run_direct "PATH=/proc/self/cwd:$D/bin:$PATH")
  check_has "make-run.sh: refuses PATH with /proc/self/cwd, as under /proc" "$out" "make run: PATH holds /proc/self/cwd, under /proc: take it out of PATH"
  for p in "$D/a~b" "$D/a%b"; do
    out=$(run_direct "PATH=$p:$D/bin:$PATH")
    check_has "make-run.sh: refuses PATH with $p" "$out" "make run: PATH holds $p"
  done
  # a directory of lsn-socle written with ./, // or x/.. as an entry of PATH (lsn-security on e4f16b9: the behaviour, held by both checks)
  for p in "$H/.cache/./lsn-socle/bin" "$H/.cache//lsn-socle/bin" "$H/.cache/x/../lsn-socle/bin"; do
    out=$(run_direct "PATH=$p:$D/bin:$PATH")
    check_has "make-run.sh: refuses PATH with $p" "$out" "make run: PATH holds $p, a directory of lsn-socle"
  done
  # a program reached through a linked directory: a python of a virtual environment reads pyvenv.cfg and site-packages from the directory it was started
  # from, so the directories on its way count, not only the real path of the file (MUST-2, case a); the link goes through another link, so no text of
  # it names the cache
  mkdir -p "$H/.cache/lsn-socle/venv/bin"; ln -s "$(command -v python3)" "$H/.cache/lsn-socle/venv/bin/python"; ln -s "$D/cache-link/venv" "$D/venv-link"
  out=$(run_direct "PYTHON=$D/venv-link/bin/python")
  check_has "make-run.sh: refuses a PYTHON reached through a linked directory of lsn-socle" "$out" "make run: PYTHON is $D/venv-link/bin/python, in a directory of lsn-socle"
  # the interpreter of a #! line through the swap link
  printf '#!%s/swap/sh\n' "$D" > "$D/nav-swap.sh"; chmod 755 "$D/nav-swap.sh"
  out=$(run_direct "NAVIGATOR=$D/nav-swap.sh")
  check_has "make-run.sh: refuses a navigator whose interpreter goes through a link of lsn-socle" "$out" "make run: NAVIGATOR runs $D/swap/sh, in a directory of lsn-socle"
  # ENV through a link of the cache: the container would choose which of your files is read (MUST-2, case c)
  mkdir -m 700 "$D/mine"; cp "$D/env.yml" "$D/mine/lab.yml"
  ln -s "$D/mine" "$H/.cache/lsn-socle/hop/envs"; ln -s "$D/cache-link/hop/envs" "$D/envs-link"
  out=$(run_direct "RUN_ENV=$D/envs-link/lab.yml")
  check_has "make-run.sh: refuses an ENV reached through a link of lsn-socle" "$out" "make run: ENV is $D/envs-link/lab.yml, in a directory of lsn-socle"
  # round 11 on 4e51ca6. S3: /proc however it is spelled; S4: a linked ~/.cache still shows .cache/lsn-socle; S5: a directory that cannot be searched,
  # a prefix of 4096 bytes or more
  ln -s /proc/self/cwd "$D/proc-link"
  mkdir -p "$D/lh" "$D/realcache/lsn-socle/bin"; ln -s "$D/realcache" "$D/lh/.cache"
  mkdir -p "$D/nosearch/sub"; chmod 600 "$D/nosearch"
  for p in //proc/self/cwd /usr/../proc/self/cwd "$D/proc-link" "$D/lh/.cache/lsn-socle/bin" "$D/nosearch/sub"; do
    out=$(run_direct "PATH=$p:$D/bin:$PATH")
    check_has "make-run.sh: refuses PATH with $p" "$out" "make run: PATH holds $p"
  done
  chmod 700 "$D/nosearch"
  # two relative links in a row, the second into the cache: each target is taken from the directory of its link (round 11 on 4e51ca6, S9)
  ln -s rel2 "$D/rel1"; ln -s cache-link/hop "$D/rel2"
  out=$(run_direct "PATH=$D/rel1:$D/bin:$PATH")
  check_has "make-run.sh: refuses PATH with two relative links into the cache" "$out" "make run: PATH holds $D/rel1, a directory of lsn-socle"
  # a prefix of 4096 bytes or more is a yes (PATH itself stops at 4000 characters, so chain_hits is asked directly)
  long=$D; while [ "${#long}" -lt 4100 ]; do long=$long/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; done
  CASES=$((CASES + 1))
  # shellcheck disable=SC2016  # the script of sh -c, expanded by that shell
  if env -i PATH=/usr/bin:/bin /bin/sh -c '. ./scripts/run-rules.sh; chain_hits "$1"' sh "$long"; then echo "ok   chain_hits: a path of 4096 bytes or more is a yes"
  else echo "FAIL chain_hits: a path of 4096 bytes or more is a no"; FAILED=$((FAILED + 1)); fi
  CASES=$((CASES + 1))
  # shellcheck disable=SC2016  # the script of sh -c, expanded by that shell
  if env -i PATH=/usr/bin:/bin /bin/sh -c '. ./scripts/run-rules.sh; chain_hits "$1"' sh "$D/benign"; then echo "FAIL chain_hits: a plain directory is a yes"; FAILED=$((FAILED + 1))
  else echo "ok   chain_hits: a plain directory is a no"; fi
  # S6: a python of a virtual environment whose pyvenv.cfg names a home in the cache, or whose lib/ is a link into it
  mkdir -p "$D/venv2/bin" "$D/venv3/bin" "$H/.cache/lsn-socle/lib"
  ln -s "$(command -v python3)" "$D/venv2/bin/python"; printf 'home = %s/.cache/lsn-socle/bin\n' "$H" > "$D/venv2/pyvenv.cfg"
  ln -s "$(command -v python3)" "$D/venv3/bin/python"; printf 'home = /usr/bin\n' > "$D/venv3/pyvenv.cfg"; ln -s "$H/.cache/lsn-socle/lib" "$D/venv3/lib"
  out=$(run_direct "PYTHON=$D/venv2/bin/python")
  check_has "make-run.sh: refuses a PYTHON whose pyvenv.cfg names a home in a directory of lsn-socle" "$out" "make run: PYTHON is in a virtual environment whose home is"
  out=$(run_direct "PYTHON=$D/venv3/bin/python")
  check_has "make-run.sh: refuses a PYTHON whose lib/ is a link into a directory of lsn-socle" "$out" "make run: PYTHON is in a virtual environment that reads"
  # S7: an interpreter that is itself a script is followed; env only with a plain name
  printf '#!%s/.cache/lsn-socle/bin/sh2\n' "$H" > "$D/interp-a"; chmod 755 "$D/interp-a"
  printf '#!%s/interp-a\n' "$D" > "$D/nav-nest.sh"; chmod 755 "$D/nav-nest.sh"
  out=$(run_direct "NAVIGATOR=$D/nav-nest.sh")
  check_has "make-run.sh: follows an interpreter that is a script" "$out" "make run: NAVIGATOR runs $H/.cache/lsn-socle/bin/sh2, in a directory of lsn-socle"
  printf '#!/usr/bin/env -S sh -e\n' > "$D/nav-envs.sh"; printf '#!/usr/bin/env /bin/sh\n' > "$D/nav-enva.sh"; chmod 755 "$D/nav-envs.sh" "$D/nav-enva.sh"
  for f in nav-envs.sh nav-enva.sh; do
    out=$(run_direct "NAVIGATOR=$D/$f")
    check_has "make-run.sh: refuses $f (env with an option or a path)" "$out" "runs env with an option or a path"
  done
  # S11: KUBECONFIG_FILE in a directory of lsn-socle, written or through a link
  : > "$H/.cache/lsn-socle/kc"; ln -s "$D/cache-link" "$D/kc-link"
  : > "$D/benign/kc"
  for k in "$H/.cache/lsn-socle/kc" "$D/kc-link/kc" "$D/swap/kc"; do
    out=$(run_direct "RUN_KUBECONFIG_FILE=$k")
    check_has "make-run.sh: refuses KUBECONFIG_FILE=$k" "$out" "make run: KUBECONFIG_FILE is $k, in a directory of lsn-socle"
  done
  # shellcheck disable=SC2088  # the text ~/ that make-run.sh expands from HOME
  out=$(run_direct "RUN_KUBECONFIG_FILE=~/.cache/lsn-socle/kc")
  check_has "make-run.sh: refuses KUBECONFIG_FILE=~/.cache/lsn-socle/kc" "$out" "make run: KUBECONFIG_FILE is ~/.cache/lsn-socle/kc, in a directory of lsn-socle"
  # and one whose text names no directory of lsn-socle: only ~/ taken from HOME reaches the link of the home into the cache (f35: MLN22 survived the
  # case above, whose text matches from / too)
  ln -s "$H/.cache/lsn-socle" "$H/kc-home-link"
  # shellcheck disable=SC2088  # the text ~/ that make-run.sh expands from HOME
  out=$(run_direct "RUN_KUBECONFIG_FILE=~/kc-home-link/kc")
  check_has "make-run.sh: refuses KUBECONFIG_FILE=~/kc-home-link/kc" "$out" "make run: KUBECONFIG_FILE is ~/kc-home-link/kc, in a directory of lsn-socle"
  # S12: scripts/no-other-cluster.sh judges its PATH by the same rules (dry run: it prints the calls, runs none)
  out=$(env -i PATH="$H/.cache/lsn-socle/bin:/usr/bin:/bin" HOME="$D" sh scripts/no-other-cluster.sh --dry-run 2>&1)
  check_has "no-other-cluster.sh: refuses a PATH with a directory of lsn-socle" "$out" "no-other-cluster: PATH holds $H/.cache/lsn-socle/bin, a directory of lsn-socle"
  out=$(env -i PATH="/usr/bin:/bin" HOME="$D" sh scripts/no-other-cluster.sh --dry-run 2>&1)
  check_has "no-other-cluster.sh: a plain PATH passes to the dry run" "$out" "aws --profile <profile> --region eu-north-1 --output json"
  # the tools of make-run.sh come from /usr/bin:/bin only (lsn-security, round 11, C2): a stub of each, in a directory of lsn-socle (refused by path_rules,
  # which ran after id, awk, stat and realpath of that PATH before) and in a plain directory of PATH (taken), never runs; each one records its name
  mkdir -p "$H/.cache/lsn-socle/bin"; mkdir -m 700 "$D/tools"
  for tool in id awk realpath stat sed grep tr wc head cut cat dirname mktemp find timeout env sh git; do
    for dir in "$H/.cache/lsn-socle/bin" "$D/tools"; do
      printf '#!/bin/sh\necho "%s" >> "%s/tool-ran"\nexec /usr/bin/%s "$@"\n' "$tool" "$D" "$tool" > "$dir/$tool"; chmod 755 "$dir/$tool"
    done
  done
  rm -f "$D/nav-argv" "$D/tool-ran"; out=$(run_direct "PATH=$H/.cache/lsn-socle/bin:$D/bin:$PATH")
  CASES=$((CASES + 1))
  if [ ! -f "$D/nav-argv" ] && [ ! -f "$D/tool-ran" ] && printf '%s\n' "$out" | grep -qF "make run: PATH holds $H/.cache/lsn-socle/bin, a directory of lsn-socle"; then
    echo "ok   make run: no tool of a directory of lsn-socle on PATH runs before the refusal"
  else echo "FAIL make run: a tool of $H/.cache/lsn-socle/bin ran, or no refusal: $(cat "$D/tool-ran" 2>/dev/null | tr '\n' ' ')"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  rm -f "$D/nav-argv" "$D/tool-ran"; out=$(run_direct "PATH=$D/tools:$D/bin:$PATH")
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ] && [ ! -f "$D/tool-ran" ]; then echo "ok   make run: no tool of the PATH of the caller runs"
  else echo "FAIL make run: a tool of the PATH of the caller ran, or no run: $(cat "$D/tool-ran" 2>/dev/null | tr '\n' ' ')"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  rm -f "$D/tool-ran"
  # the check of Git work trees does not read the GIT_* of the shell: a GIT_DIR of another repository does not make a clean place refused (MM9 survived
  # the whole run-path driver on 34adae4: the shape walk sees every repository, so the empty environment only keeps a GIT_DIR of yours out of the verdict)
  git init -q "$D/other-repo"
  rm -f "$D/nav-argv"; out=$(run "GIT_DIR=$D/other-repo/.git" -- )
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ]; then echo "ok   make run: a GIT_DIR of the shell does not change the check of the work trees"
  else echo "FAIL make run: a GIT_DIR of the shell made the run refused:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  # an executable file in the output root is named by a warning; the providers of tofu under .terraform/ are not (lsn-main, 2026-12-21)
  mkdir -p "$H/.local/share/lsn-socle/clusters/c/tofu/.terraform/providers"
  printf '#!/bin/sh\n' > "$H/.local/share/lsn-socle/clusters/c/tofu/.terraform/providers/provider"; chmod 755 "$H/.local/share/lsn-socle/clusters/c/tofu/.terraform/providers/provider"
  rm -f "$D/nav-argv"; out=$(run -- )
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ] && ! printf '%s\n' "$out" | grep -qF "never run them on the host"; then echo "ok   make run: no warning for the providers of tofu under .terraform/"
  else echo "FAIL make run: a warning for the providers of tofu, or no run:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  mkdir -p "$H/.local/share/lsn-socle/notes"; printf '#!/bin/sh\n' > "$H/.local/share/lsn-socle/notes/helper.sh"; chmod 700 "$H/.local/share/lsn-socle/notes/helper.sh"
  out=$(run -- )
  check_has "make run: a warning names an executable file of the output root" "$out" "$H/.local/share/lsn-socle/notes/helper.sh"
  rm -f "$H/.local/share/lsn-socle/notes/helper.sh"
  # the names were written by containers: printed through filter_out, a control character as ? (L-d, C1)
  esc_name=$H/.local/share/lsn-socle/notes/$(printf 'a\033]52;c;eA==\007b\302\233c')
  printf '#!/bin/sh\n' > "$esc_name"; chmod 700 "$esc_name"
  out=$(run -- )
  CASES=$((CASES + 1))
  if printf '%s\n' "$out" | grep -qF "notes/a?]52;c;eA==?b?c" && ! printf '%s' "$out" | LC_ALL=C grep -q "$(printf '[\033\007]\|\302\233')"; then
    echo "ok   make run: the warning of the output root prints a control character of a name as ?"
  else echo "FAIL make run: the warning of the output root printed a control character:"; printf '%s\n' "$out" | od -c | sed 's/^/    /' | head -20; FAILED=$((FAILED + 1)); fi
  rm -f "$esc_name"
  # no program of a directory of lsn-socle runs on the host: the navigator, its interpreter, python3, the AWS CLI (lsn-security, round 10, B-1)
  mkdir -p "$H/.local/share/lsn-socle/x"
  for f in "$H/.local/share/lsn-socle/x/nav" "$H/.cache/lsn-socle/py" "$H/.cache/lsn-socle/sh" "$H/.cache/lsn-socle/aws"; do
    printf '#!/bin/sh\necho planted >> "%s/planted-ran"\nexit 0\n' "$D" > "$f"; chmod 755 "$f"
  done
  printf '#!%s\n' "$H/.cache/lsn-socle/sh" > "$D/nav-interp.sh"; chmod 755 "$D/nav-interp.sh"
  # prog_case <label> <expected message> <environment assignment or empty> -- <make arguments...>
  prog_case() {
    label=$1; want=$2; shift 2
    rm -f "$D/nav-argv" "$D/planted-ran"; out=$(run "$@")
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && [ ! -f "$D/planted-ran" ] && printf '%s\n' "$out" | grep -qF "$want"; then echo "ok   make run: refuses $label"
    else echo "FAIL make run: $label was not refused before it ran:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  }
  prog_case "a navigator under the output root" "NAVIGATOR is $H/.local/share/lsn-socle/x/nav, in a directory of lsn-socle" -- NAVIGATOR="$H/.local/share/lsn-socle/x/nav"
  prog_case "a navigator whose interpreter is in the cache" "NAVIGATOR runs $H/.cache/lsn-socle/sh, in a directory of lsn-socle" -- NAVIGATOR="$D/nav-interp.sh"
  printf '#!sh\nexit 0\n' > "$D/nav-relative.sh"; chmod 755 "$D/nav-relative.sh"
  prog_case "a navigator whose interpreter is not an absolute path" "NAVIGATOR has an interpreter that is not an absolute path (sh)" -- NAVIGATOR="$D/nav-relative.sh"
  printf '#!/bin/sh\nexit 0\n' > "$D/nav-unreadable.sh"; chmod 311 "$D/nav-unreadable.sh"
  prog_case "a navigator that cannot be read" "NAVIGATOR cannot be read ($D/nav-unreadable.sh)" -- NAVIGATOR="$D/nav-unreadable.sh"
  prog_case "a python3 in the cache" "PYTHON is $H/.cache/lsn-socle/py, in a directory of lsn-socle" "PYTHON=$H/.cache/lsn-socle/py" --
  ln -s "$H/.cache/lsn-socle/aws" "$D/bin/aws"
  prog_case "an AWS CLI that resolves into the cache" "the AWS CLI is $D/bin/aws, in a directory of lsn-socle" AWS_PROFILE=lab --
  rm -f "$D/bin/aws"
  # never as root (the runner mounts /etc/ssh/ read-write when the host has its known hosts). The uid comes from /usr/bin/id, never from the PATH of the
  # caller (C2): an id of 0 planted there is not run, and the run goes on. Root itself is refused by uid_rules (the uid_rules cases below); end to end, a
  # uid that the map does not hold (unshare -U, where user namespaces exist) is refused before anything, which a make-run.sh without uid_rules does not do.
  mkdir -m 700 "$D/rootbin"; printf '#!/bin/sh\necho planted >> "%s/planted-ran"\necho 0\n' "$D" > "$D/rootbin/id"; chmod 755 "$D/rootbin/id"
  rm -f "$D/nav-argv" "$D/planted-ran"; out=$(run "PATH=$D/rootbin:$D/bin:$PATH" --)
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ] && [ ! -f "$D/planted-ran" ]; then echo "ok   make run: an id on the PATH of the caller is never run"
  else echo "FAIL make run: the id of the PATH of the caller ran, or no run:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  if unshare -U true 2>/dev/null; then
    rm -f "$D/nav-argv"; out=$(RUN_NS=1 run_direct)
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && printf '%s\n' "$out" | grep -qF "make run: the user id 65534 is not in /proc/self/uid_map"; then echo "ok   make run: refuses a uid that is not mapped (unshare -U)"
    else echo "FAIL make run: a uid that is not mapped was not refused:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  else echo "skip make run: a uid that is not mapped: no user namespaces here (unshare -U)"; fi
  # the engine itself must say that it runs rootless, exactly true (lsn-security, round 11, S1): false, nothing, an error are a no
  for says in false none fail True; do
    echo "$says" > "$D/podman-says"; rm -f "$D/nav-argv"; out=$(run --)
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && printf '%s\n' "$out" | grep -qF "does not say that it runs rootless"; then echo "ok   make run: refuses an engine that answers $says"
    else echo "FAIL make run: an engine that answers $says was not refused:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  done
  # an engine that does not answer is a no after 60 seconds, not a run that hangs (round 11, nit): the stub sleeps 100 seconds, so a probe without its
  # bound takes 100 seconds or more, and fails the case
  echo sleep > "$D/podman-says"; rm -f "$D/nav-argv"
  start=$(date +%s); out=$(run_direct); took=$(( $(date +%s) - start ))
  CASES=$((CASES + 1))
  if [ ! -f "$D/nav-argv" ] && [ "$took" -lt 100 ] && printf '%s\n' "$out" | grep -qF "does not say that it runs rootless"; then echo "ok   make run: refuses an engine that does not answer within 60 seconds"
  else echo "FAIL make run: an engine that does not answer (${took}s):"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  rm -f "$D/podman-says"
  # it is asked under an empty environment: a variable of the caller does not reach it
  rm -f "$D/nav-argv"; out=$(run PLANTED=1 --)
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ]; then echo "ok   make run: the engine is asked under an empty environment"
  else echo "FAIL make run: a variable of the caller reached the engine:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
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
  # the refusal names the variable to unset (round 10, B-4; sixth pass: found with grep -E, not a GNU-only sed)
  check_has "make run: the refusal names MAKEFLAGS of the environment" "$out" "MAKEFLAGS is in the environment of make: unset it to run another image"
  # the same for the two other names (lsn-security, round 10, B-5, M3: a mutant that dropped them survived)
  : > "$D/empty.mk"
  attack "the two words typed beside a GNUMAKEFLAGS of the environment" "GNUMAKEFLAGS=-s" -- EE_IMAGE=attacker.example.invalid/ee:1 LSN_SOCLE_EE_IMAGE_OVERRIDE=yes
  attack "the two words typed beside a MAKEFILES of the environment" "MAKEFILES=$D/empty.mk" -- EE_IMAGE=attacker.example.invalid/ee:1 LSN_SOCLE_EE_IMAGE_OVERRIDE=yes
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
  # the check of the environment of make has no I/O (lsn-security, round 11, M3): a here-document of a big environment that bash cannot write (ulimit -f 0,
  # SIGXFSZ ignored; a full /tmp does the same) read nothing and left the gate open. typed_on_make of make-run.sh, run by bash under such a make.
  if command -v bash >/dev/null 2>&1; then
    F=$D/typed.sh
    { echo 'fail() { echo "$*" >&2; exit 2; }'
      sed -n '/^typed_on_make() {$/,/^}$/p' scripts/make-run.sh
      # shellcheck disable=SC2016  # written into the extracted script, expanded there
      echo 'GATE_WHY=; if typed_on_make "EE_IMAGE=x" "LSN_SOCLE_EE_IMAGE_OVERRIDE=yes"; then echo "gate open"; else echo "refused: $GATE_WHY"; fi'; } > "$F"
    printf 'x:\n\t@trap "" XFSZ; ulimit -f 0; bash %s\n' "$F" > "$D/typed.mk"
    big=$(head -c 70000 /dev/zero | tr '\0' a)
    # MAKEFLAGS first: the start of the environment counts as the start of a line (MT22 survived with PATH first)
    out=$(env -i MAKEFLAGS=k PATH=/usr/bin:/bin BIG="$big" make -s --no-print-directory -f "$D/typed.mk" x EE_IMAGE=x LSN_SOCLE_EE_IMAGE_OVERRIDE=yes 2>&1)
    check "typed_on_make: a big environment that bash cannot write to a file still holds MAKEFLAGS" "$out" \
      "refused: MAKEFLAGS is in the environment of make: unset it to run another image"
  else echo "skip typed_on_make under bash: no bash here"; fi
  # and the text of that check: no here-document in typed_on_make, no pipeline on the environment of make
  body=$(sed -n '/^typed_on_make() {$/,/^}$/p' scripts/make-run.sh)
  CASES=$((CASES + 1))
  if ! printf '%s\n' "$body" | grep -qF '<<' && ! printf '%s\n' "$body" | grep -F 'menv' | grep -qE '(^|[^|])[|]([^|]|$)'; then echo "ok   typed_on_make: no here-document, no pipeline on the environment of make"
  else echo "FAIL typed_on_make holds a here-document or a pipeline on the environment of make"; FAILED=$((FAILED + 1)); fi
elif [ -n "${CI:-}" ]; then
  CASES=$((CASES + 1)); FAILED=$((FAILED + 1))
  echo "FAIL make run end to end did not run in CI: python3 with PyYAML, or /proc, is missing"
else
  echo "skip make run end to end: python3 with PyYAML of the system, or /proc, is missing here"
fi

# uid_rules maps the current uid, whatever it is, through the uid map (lsn-security, round 11, LOW on f078741): the function of scripts/run-rules.sh,
# with a map written for the test in place of /proc/self/uid_map and a stub id. The maps are those of this host, of a rootless container, and of a
# namespace that root made; the live ones are seen by the make run and navigator.sh cases.
F=$D/uidrules.sh
{ echo 'fail() { echo "$*" >&2; exit 2; }'
  # shellcheck disable=SC2016  # written into the extracted script, expanded there
  echo 'id() { echo "$U"; }'
  sed -n '/^uid_rules() {$/,/^}$/p' scripts/run-rules.sh | sed "s|/proc/self/uid_map|$D/uid_map|"
  # shellcheck disable=SC2016  # written into the extracted script, expanded there
  echo 'uid_rules; echo "accepted $host"'; } > "$F"
# uid_case <label> <uid> <map, printf format; - for no map at all> <the line the run must print>
uid_case() {
  rm -f "$D/uid_map"
  # shellcheck disable=SC2059  # the map is a format of the test
  [ "$3" = - ] || printf "$3" > "$D/uid_map"
  CASES=$((CASES + 1))
  out=$(U=$2 sh "$F" 2>&1) || true
  if printf '%s\n' "$out" | grep -qxF -- "$4"; then echo "ok   uid_rules: $1"
  else echo "FAIL uid_rules: $1: '$4' expected, got: $out"; FAILED=$((FAILED + 1)); fi
}
ROOT_NO="do not run as root: run it as your own user, with rootless podman"
uid_case "a user of this host passes" 1000 '         0          0 4294967295\n' "accepted 1000"
uid_case "root of this host is refused" 0 '         0          0 4294967295\n' "$ROOT_NO"
uid_case "the root of a rootless container is the user" 0 '0 1000 1\n1 100000 65536\n' "accepted 1000"
uid_case "a uid of the second line maps with its offset" 1 '0 1000 1\n1 100000 65536\n' "accepted 100000"
uid_case "a uid inside a range maps with its offset" 7 '5 0 10\n' "accepted 2"
uid_case "a uid outside every range is refused" 70000 '0 1000 1\n1 100000 65536\n' "the user id 70000 is not in $D/uid_map: run it as your own user, with rootless podman"
uid_case "a namespace that root made with 1000 0 1 is refused, with the message of keep-id" 1000 '1000 0 1\n' \
  "do not run as root: the user id 1000 maps to root of the user namespace above (a toolbox or a distrobox with keep-id, or a namespace that root made): run it on the host, as your own user"
uid_case "an empty map is refused" 1000 '' "the user id 1000 is not in $D/uid_map: run it as your own user, with rootless podman"
uid_case "a line that is not three numbers is refused" 0 '0 x 1\n' "the user id 0 is not in $D/uid_map: run it as your own user, with rootless podman"
uid_case "an id that is not a number is refused" abc '0 0 4294967295\n' "the user id cannot be read"
uid_case "a map that cannot be read is refused" 1000 - "the user id 1000 is not in $D/uid_map: run it as your own user, with rootless podman"

# run_filtered returns the status of its command, under set -e as in make-run.sh, and a status that cannot be kept is a failure, never a success (MD3b):
# the function of scripts/run-rules.sh, called directly, with a status file in a directory that does not exist.
F=$D/runfiltered.sh
{ echo 'set -eu'
  grep '^filter_out() {' scripts/run-rules.sh
  sed -n '/^run_filtered() {$/,/^}$/p' scripts/run-rules.sh
  # shellcheck disable=SC2016  # written into the extracted script, expanded there
  echo 'rc=0; run_filtered "$1" sh -c "exit $2" || rc=$?; echo "status $rc"'; } > "$F"
# rf_case <label> <status file> <exit of the command> <the line the run must print>
rf_case() {
  CASES=$((CASES + 1))
  out=$(sh "$F" "$2" "$3" 2>/dev/null) || true
  if [ "$out" = "$4" ]; then echo "ok   run_filtered: $1"
  else echo "FAIL run_filtered: $1: '$4' expected, got: $out"; FAILED=$((FAILED + 1)); fi
}
rf_case "the status of a command that fails is kept" "$D/rf-status" 7 "status 7"
rf_case "the status of a command that succeeds is kept" "$D/rf-status" 0 "status 0"
rf_case "a status that cannot be kept is a failure" "$D/no-such-dir/rf-status" 0 "status 1"

# filter_out replaces every control character with ?, never deletes one (deleting ESC in c2 1b 9b joined c2 9b, a C1 CSI), the C1 controls of UTF-8
# (c2 80 to c2 9f) last; the tab, the letters, the euro sign and the quotes of UTF-8 stay (lsn-security, round 11, C1). In octal: dash has no \x.
F=$D/filter.sh
{ grep '^filter_out() {' scripts/run-rules.sh; echo 'filter_out'; } > "$F"
# fo_case <label> <input, a printf format> <the bytes out, in hex>
fo_case() {
  CASES=$((CASES + 1))
  # shellcheck disable=SC2059  # the input is a format of the test
  got=$(printf "$2" | sh "$F" | od -An -tx1 | tr -s ' \n' '  ' | sed 's/^ //; s/ $//')
  if [ "$got" = "$3" ]; then echo "ok   filter_out: $1"
  else echo "FAIL filter_out: $1: '$3' expected, got '$got'"; FAILED=$((FAILED + 1)); fi
}
fo_case "ESC between the halves of a C1 CSI does not join them" '\141\302\033\233\142' "61 c2 3f 9b 62"
fo_case "a C1 pair inside a C1 pair does not leave one" '\170\302\302\233\233\171' "78 c2 3f 9b 79"
fo_case "a C1 CSI" '\302\233' "3f"
fo_case "a C1 OSC and its text" '\302\235\122\073' "3f 52 3b"
fo_case "a C1 DCS" '\302\220' "3f"
fo_case "NUL, SOH, ESC and CR; the tab stays" '\000\001\033\015\011\101' "3f 3f 3f 3f 09 41"
fo_case "DEL" '\177\101' "3f 41"
fo_case "the letters, the euro sign and the quotes of UTF-8 stay" '\303\251\342\202\254\342\200\234\342\200\235' "c3 a9 e2 82 ac e2 80 9c e2 80 9d"
fo_case "the lines stay" 'a\nb\n' "61 0a 62 0a"
fo_case "a c2 that ends a line, which the next stream could complete into a C1" 'a\302\nb\n' "61 3f 0a 62 0a"
fo_case "a c2 that ends the stream" 'a\302' "61 3f"

# own_dir: a stat that fails is a no, with its own message (MA19 survived on 34adae4: the owner check refused too, with another message). The function of
# scripts/run-rules.sh, called directly with a stat that fails: the tools of the scripts come from /usr/bin:/bin, so a stub on PATH never runs (C2).
F=$D/owndir.sh
{ echo 'fail() { echo "$*" >&2; exit 2; }'; echo 'id() { /usr/bin/id "$@"; }'; echo 'stat() { return 1; }'
  sed -n '/^own_dir() {$/,/^}$/p' scripts/run-rules.sh
  # shellcheck disable=SC2016  # written into the extracted script, expanded there
  echo 'own_dir "the state directory" "$1"; echo accepted'; } > "$F"
mkdir -m 700 "$D/ownd"
out=$(sh "$F" "$D/ownd" 2>&1) || true
check "own_dir: a stat that fails is a no, with its own message" "$out" "the state directory: $D/ownd cannot be read"

# git_rule: a search for repositories that does not end is stopped after 60 seconds and refuses (MA18). The functions of make-run.sh, called directly, with
# the find of the search replaced by a stub that sleeps, written into the extracted text (a find on PATH never runs: C2). Under an outer bound of 150
# seconds: a search without its own bound fails the case, it does not hang the run.
mkdir -m 700 "$D/hang" "$D/searched"
printf '#!/bin/sh\nexec sleep 100\n' > "$D/hang/find"; chmod 755 "$D/hang/find"
F=$D/gitrule.sh
{ echo 'fail() { echo "$*" >&2; exit 2; }'
  sed -n '/^git_dir() {$/,/^}$/p' scripts/make-run.sh
  sed -n '/^git_rule() {$/,/^}$/p' scripts/make-run.sh | sed "s|find \"\$2\" -maxdepth|$D/hang/find \"\$2\" -maxdepth|"
  # shellcheck disable=SC2016  # written into the extracted script, expanded there
  echo 'git_rule CACHE_ROOT "$1"; echo accepted'; } > "$F"
CASES=$((CASES + 1))
start=$(date +%s); out=$(timeout 150 sh "$F" "$D/searched" 2>&1) && rc=0 || rc=$?; took=$(( $(date +%s) - start ))
if [ "$rc" -eq 2 ] && [ "$took" -lt 100 ] && printf '%s\n' "$out" | grep -qxF "CACHE_ROOT cannot be searched for Git repositories"; then
  echo "ok   git_rule: a search that does not end is stopped after 60 seconds, and refuses"
else echo "FAIL git_rule: a search that does not end (rc $rc, ${took}s): $out"; FAILED=$((FAILED + 1)); fi

# The scripts start the same way (lsn-security, round 11, C2, B1): the PATH of the caller kept, the fixed PATH, then the rules, and uid_rules is the first
# command after them; and valid() judges in the C locale (MN8: no glibc at hand lets [A-Za-z] take another letter, so this text is what holds it).
for f in scripts/make-run.sh scripts/navigator.sh; do
  CASES=$((CASES + 1))
  order=$(grep -nxE 'CALLER_PATH=\$\{PATH-\}|PATH=/usr/bin:/bin; export PATH|\. \./scripts/run-rules\.sh|uid_rules( .*)?' "$f" | cut -d: -f1 | tr '\n' ' ')
  # shellcheck disable=SC2086  # the line numbers, split on purpose
  set -- $order
  after=$(sed -n "$(( ${3:-0} + 1 ))p" "$f")
  if [ $# -eq 4 ] && [ "$1" -lt "$2" ] && [ "$2" -lt "$3" ] && [ "$4" -eq $(( $3 + 1 )) ] && [ "$(sed -n "$(( $2 ))p" "$f")" = 'PATH=/usr/bin:/bin; export PATH' ] \
    && [ "$(sed -n 1,"$1"p "$f" | grep -cvE '^(#|set -eu$|$)')" -eq 1 ]; then echo "ok   $f: the PATH of the caller kept, the fixed PATH, the rules, then uid_rules"
  else echo "FAIL $f: the start is not CALLER_PATH, the fixed PATH, the rules, uid_rules (lines $order; after the rules: $after)"; FAILED=$((FAILED + 1)); fi
done
CASES=$((CASES + 1))
# shellcheck disable=SC2016  # lines of make-run.sh and run-rules.sh, matched as text
if grep -qF 'printf '"'"'%s\n'"'"' "$v" | LC_ALL=C grep -Eq "^($2)\$" || fail "$1 is empty or has a character that is not allowed"' scripts/make-run.sh \
  && grep -qF 'printf '"'"'%s\n'"'"' "$v" | LC_ALL=C grep -Eq "^($re)\$" || fail "$n is empty or has a character that is not allowed"' scripts/run-rules.sh; then
  echo "ok   valid() of make-run.sh and locale_rules judge in the C locale"
else echo "FAIL valid() of make-run.sh or locale_rules does not run grep under LC_ALL=C"; FAILED=$((FAILED + 1)); fi
# no file of TMPDIR where a container could swap it (lsn-security, round 11, S1): ee/pin.sh makes the new pin beside ansible-navigator.yml, and the changelog
# run of release.mk takes its private directory under /tmp, never TMPDIR
CASES=$((CASES + 1))
# shellcheck disable=SC2016  # lines of ee/pin.sh and release.mk, matched as text
if grep -qxF 'tmp=$(mktemp "$file.XXXXXX")' ee/pin.sh && grep -qxF 'mv -fT -- "$tmp" "$file"' ee/pin.sh && ! grep -qE 'mktemp( -d)?\)' ee/pin.sh \
  && grep -qF 'd=$$(env -u TMPDIR mktemp -d)' release.mk && ! grep -qF 'd=$$(mktemp -d)' release.mk; then echo "ok   ee/pin.sh and the changelog run make no file under TMPDIR"
else echo "FAIL ee/pin.sh or the changelog run makes a file under TMPDIR"; FAILED=$((FAILED + 1)); fi
# every allow-list of match or search in the roles ends with \Z, not $, which also takes a last line break (lsn-security, round 11, S3); the named
# exceptions: a deny list (a line break there only adds a refusal), and searches of the lines of a file and of DNS records, where none can arrive
CASES=$((CASES + 1))
# its status counts (lsn-security, round 11 on 31ef0b7, SHOULD-4: a crash printed nothing and passed)
dollar=$(python3 -I tests/make/allowlist_anchors.py) && al_rc=0 || al_rc=$?
if [ "$al_rc" -eq 0 ] && [ -z "$dollar" ]; then echo "ok   every allow-list of match or search in the roles ends with \\Z"
else echo "FAIL allow-lists of match or search that end with \$ (status $al_rc): $dollar"; FAILED=$((FAILED + 1)); fi
# PATH is set to RUN_PATH in a subshell only (SHOULD-6: set in the shell of the script, a signal in that window ran the EXIT trap from RUN_PATH)
CASES=$((CASES + 1))
# shellcheck disable=SC2016  # lines of run-rules.sh, matched as text
if grep -qF 'PROGRAM=$(PATH=$RUN_PATH; command -v "$2") || PROGRAM=' scripts/run-rules.sh && grep -qF 'op=$(PATH=$RUN_PATH; command -v "$1") || op=' scripts/run-rules.sh \
  && ! grep -qE '(^|[;[:space:]])PATH=[$]RUN_PATH;' scripts/run-rules.sh; then echo "ok   run-rules.sh sets PATH to RUN_PATH in a subshell only"
else echo "FAIL run-rules.sh sets PATH to RUN_PATH in its own shell"; FAILED=$((FAILED + 1)); fi

# The walk of dedicated() fails closed (lsn-main on be1d6c4): with the exact check taken out, a path outside the home whose parents do not exist (so no
# parent is judged on the way) is refused by the check after the walk. No make path reaches it while the exact check holds: the function is called directly.
F=$D/dedicated.sh
{ echo 'fail() { echo "$*" >&2; exit 2; }'
  sed -n '/^own_dir() {$/,/^}$/p' scripts/run-rules.sh
  sed -n '/^dedicated() {$/,/^}$/p' scripts/make-run.sh | grep -vF 'must be its dedicated directory'
  # shellcheck disable=SC2016  # written into the extracted script, expanded there
  echo 'HOME_REAL=$1; dedicated OUTPUT_ROOT "$2"; echo accepted'; } > "$F"
CASES=$((CASES + 1))
out=$(sh "$F" "$H" /lsn-socle-test-not-there/a/b 2>&1) && rc=0 || rc=$?
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -qF 'OUTPUT_ROOT is not under your home' && grep -q '^dedicated() {$' "$F"; then
  echo "ok   dedicated(): a walk that does not end at the home is refused"
else echo "FAIL dedicated(): a path outside the home went through the walk (rc $rc): $out"; FAILED=$((FAILED + 1)); fi
CASES=$((CASES + 1))
out=$(sh "$F" "$H" "$H/.local/share/lsn-socle" 2>&1) && rc=0 || rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = accepted ]; then echo "ok   dedicated(): its own place under the home is accepted"
else echo "FAIL dedicated(): its own place was refused (rc $rc): $out"; FAILED=$((FAILED + 1)); fi

# The pin of git-cliff cannot be replaced from the environment or the command line (lsn-security, L-j)
for how in env cmd; do
  CASES=$((CASES + 1))
  if [ "$how" = env ]; then db=$(env GIT_CLIFF_VERSION=9.9.9 GIT_CLIFF_SHA512=00 make -s --no-print-directory -pn help 2>/dev/null)
  else db=$(make -s --no-print-directory -pn help GIT_CLIFF_VERSION=9.9.9 GIT_CLIFF_SHA512=00 2>/dev/null); fi
  v=$(printf '%s\n' "$db" | sed -n 's/^\(override \)\{0,1\}GIT_CLIFF_VERSION := //p' | head -n 1)
  h=$(printf '%s\n' "$db" | sed -n 's/^\(override \)\{0,1\}GIT_CLIFF_SHA512 := //p' | head -n 1)
  if [ "$v" = 2.14.2 ] && [ "${#h}" -eq 128 ]; then echo "ok   the pin of git-cliff holds against a value of the $how"
  else echo "FAIL the pin of git-cliff was replaced from the $how: version '$v'"; FAILED=$((FAILED + 1)); fi
done

# ee/pin.sh, offline (lsn-security, round 10, B-1, B-5, B-8): a stub skopeo gives a digest, a cosign 2 on PATH sends it to the kept cosign of the
# tools directory. The kept file is checked on a private copy in that directory, and the copy is what runs; a link, or a cosign of lsn-socle, is refused.
PB=$D/pin; mkdir -m 700 "$PB" "$PB/bin" "$PB/home" "$PB/home2" "$PB/home3"
# shellcheck disable=SC2016  # the body of the stub, expanded when it runs
printf '#!/bin/sh\ncase $1 in inspect) echo sha256:%064d ;; *) exit 1 ;; esac\n' 0 > "$PB/bin/skopeo"
printf '#!/bin/sh\necho "GitVersion: v2.0.0"\n' > "$PB/bin/cosign"
chmod 755 "$PB/bin/skopeo" "$PB/bin/cosign"
pin_kept() {  # pin_kept <home>: a stub as the kept cosign v3.1.6 of that home, which records the path it ran from
  # shellcheck disable=SC2174  # the parents are made in the private directory of the test
  mkdir -p -m 700 "$1/.local/share/lsn-socle-tools/bin"
  # shellcheck disable=SC2016  # the body of the stub, expanded when it runs
  printf '#!/bin/sh\nprintf "%%s\\n" "$0" >> "%s/cosign-ran"\nexit 0\n' "$PB" > "$1/.local/share/lsn-socle-tools/bin/cosign-v3.1.6"
  chmod 755 "$1/.local/share/lsn-socle-tools/bin/cosign-v3.1.6"
}
# curl comes from /usr/bin now (C2): a proxy that answers nothing makes any download fail at once; no case reaches it (a kept file, a cosign 3 on
# PATH, or a refusal before)
# /bin/sh by its path, as the Makefile calls it: the PATH of a case may hold no sh (round 11, C2)
pin_run() { env -i PATH="$1" HOME="$2" https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 /bin/sh ee/pin.sh --dry-run v1 2>&1; }
pin_kept "$PB/home"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(pin_run "$PB/bin:/usr/bin:/bin" "$PB/home") && rc=0 || rc=$?
if [ "$rc" -ne 0 ] && [ ! -f "$PB/cosign-ran" ] && printf '%s\n' "$out" | grep -qF "$PB/home/.local/share/lsn-socle-tools/bin/cosign-v3.1.6 does not match the SHA-256"; then echo "ok   ee/pin.sh refuses a kept cosign that is not the pinned one, and runs nothing"
else echo "FAIL ee/pin.sh ran or accepted a kept cosign that is not the pinned one (rc $rc): $out"; FAILED=$((FAILED + 1)); fi
# a sha256sum on PATH that says yes never runs: the tools of ee/pin.sh come from /usr/bin:/bin (C2), so the kept cosign is still refused
mkdir -m 700 "$PB/yes"; printf '#!/bin/sh\necho planted >> "%s/sha-ran"\nexit 0\n' "$PB" > "$PB/yes/sha256sum"; chmod 755 "$PB/yes/sha256sum"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran" "$PB/sha-ran"
out=$(pin_run "$PB/yes:$PB/bin:/usr/bin:/bin" "$PB/home") && rc=0 || rc=$?
if [ "$rc" -ne 0 ] && [ ! -f "$PB/cosign-ran" ] && [ ! -f "$PB/sha-ran" ] && printf '%s\n' "$out" | grep -qF 'does not match the SHA-256'; then
  echo "ok   ee/pin.sh never runs a sha256sum of PATH"
else echo "FAIL ee/pin.sh ran a sha256sum of PATH, or took the kept cosign (rc $rc): $out"; FAILED=$((FAILED + 1)); fi
# what runs is the private copy, made in the tools directory, never the kept file nor a directory of TMPDIR: a copy of the script whose pin is the
# SHA-256 of the stub
sum=$(sha256sum "$PB/home/.local/share/lsn-socle-tools/bin/cosign-v3.1.6" | cut -d' ' -f1)
sed "s/^cosign_sha256=.*/cosign_sha256=$sum/" ee/pin.sh > "$PB/pin-copy.sh"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(TMPDIR="$PB" env -i PATH="$PB/bin:/usr/bin:/bin" HOME="$PB/home" /bin/sh "$PB/pin-copy.sh" --dry-run v1 2>&1) && rc=0 || rc=$?
ran=$(head -n 1 "$PB/cosign-ran" 2>/dev/null)
case $ran in
  "$PB/home/.local/share/lsn-socle-tools/bin/run."*/cosign) echo "ok   ee/pin.sh runs its private copy of the kept cosign, in the tools directory" ;;
  *) echo "FAIL ee/pin.sh ran '$ran' (rc $rc): $out"; FAILED=$((FAILED + 1)) ;;
esac
CASES=$((CASES + 1))
if [ -z "$(find "$PB/home/.local/share/lsn-socle-tools/bin" -name 'run.*')" ]; then echo "ok   ee/pin.sh removes its private copy"
else echo "FAIL ee/pin.sh left its private copy"; FAILED=$((FAILED + 1)); fi
# a cosign 3 of PATH is the one that runs, found on the PATH of the caller (on_run_path), never on the fixed PATH of the tools
mkdir -m 700 "$PB/c3"
# shellcheck disable=SC2016  # the body of the stub, expanded when it runs
printf '#!/bin/sh\ncase $1 in version) echo "GitVersion: v3.9.9" ;; *) printf "%%s\\n" "$0" >> "%s/cosign-ran" ;; esac\nexit 0\n' "$PB" > "$PB/c3/cosign"; chmod 755 "$PB/c3/cosign"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(pin_run "$PB/c3:$PB/bin:/usr/bin:/bin" "$PB/home") && rc=0 || rc=$?
if [ "$rc" -eq 0 ] && [ "$(head -n 1 "$PB/cosign-ran" 2>/dev/null)" = "$PB/c3/cosign" ]; then echo "ok   ee/pin.sh runs the cosign 3 of the PATH of the caller"
else echo "FAIL ee/pin.sh did not run the cosign 3 of PATH (rc $rc): $out"; FAILED=$((FAILED + 1)); fi
# the tools directory a link: refused before anything runs
# shellcheck disable=SC2174  # the parents are made in the private directory of the test
mkdir -p -m 700 "$PB/home2/.local/share" "$PB/elsewhere"; ln -s "$PB/elsewhere" "$PB/home2/.local/share/lsn-socle-tools"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(pin_run "$PB/bin:/usr/bin:/bin" "$PB/home2") && rc=0 || rc=$?
if [ "$rc" -ne 0 ] && [ ! -f "$PB/cosign-ran" ] && [ ! -e "$PB/elsewhere/bin" ] && printf '%s\n' "$out" | grep -qF 'the tools directory: '"$PB/home2/.local/share/lsn-socle-tools is not a directory"; then
  echo "ok   ee/pin.sh refuses a tools directory that is a link, and makes nothing through it"
else echo "FAIL ee/pin.sh took a tools directory that is a link (rc $rc): $out"; FAILED=$((FAILED + 1)); fi
# a cosign on PATH that resolves into a directory of lsn-socle: refused before it runs, even for its version
# shellcheck disable=SC2174  # the parents are made in the private directory of the test
mkdir -p -m 700 "$PB/home3/.cache/lsn-socle" "$PB/lnk"
printf '#!/bin/sh\necho planted >> "%s/cosign-ran"\necho "GitVersion: v3.9.9"\n' "$PB" > "$PB/home3/.cache/lsn-socle/cosign"; chmod 755 "$PB/home3/.cache/lsn-socle/cosign"
ln -s "$PB/home3/.cache/lsn-socle/cosign" "$PB/lnk/cosign"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(pin_run "$PB/lnk:$PB/bin:/usr/bin:/bin" "$PB/home3") && rc=0 || rc=$?
if [ "$rc" -ne 0 ] && [ ! -f "$PB/cosign-ran" ] && printf '%s\n' "$out" | grep -qF "cosign is $PB/lnk/cosign, in a directory of lsn-socle"; then echo "ok   ee/pin.sh refuses a cosign of PATH that resolves into a directory of lsn-socle"
else echo "FAIL ee/pin.sh ran a cosign of lsn-socle (rc $rc): $out"; FAILED=$((FAILED + 1)); fi

# ee/pin.sh judges the home, PATH and skopeo by the rules of make run (scripts/run-rules.sh): refused before anything runs
mkdir -m 770 "$PB/home-g"
# shellcheck disable=SC2174  # the parents are made in the private directory of the test
mkdir -p -m 700 "$PB/home3/.cache/lsn-socle/sk" "$PB/sklnk"
# shellcheck disable=SC2016  # the body of the stub, expanded when it runs
printf '#!/bin/sh\necho planted >> "%s/cosign-ran"\n' "$PB" > "$PB/home3/.cache/lsn-socle/sk/skopeo"; chmod 755 "$PB/home3/.cache/lsn-socle/sk/skopeo"
ln -s "$PB/home3/.cache/lsn-socle/sk/skopeo" "$PB/sklnk/skopeo"
# pin_refused <label> <expected text> <PATH> <home>
pin_refused() {
  CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
  out=$(pin_run "$3" "$4") && rc=0 || rc=$?
  if [ "$rc" -ne 0 ] && [ ! -f "$PB/cosign-ran" ] && printf '%s\n' "$out" | grep -qF -- "$2"; then echo "ok   ee/pin.sh refuses $1"
  else echo "FAIL ee/pin.sh did not refuse $1 (rc $rc): $out"; FAILED=$((FAILED + 1)); fi
}
pin_refused "a home that the group can write" "HOME can be written by the group or by everyone" "$PB/bin:/usr/bin:/bin" "$PB/home-g"
pin_refused "a PATH with a directory of lsn-socle" "PATH holds $PB/home3/.cache/lsn-socle/sk, a directory of lsn-socle" "$PB/home3/.cache/lsn-socle/sk:$PB/bin:/usr/bin:/bin" "$PB/home"
# skopeo only, on the PATH of the caller: the cosign of /usr/bin is not looked at, so the kept cosign is the one judged (MT13 survived: on_run_path on the
# fixed PATH found the cosign of this host and gave the same answer)
mkdir -m 700 "$PB/skonly" "$PB/badsk"; cp "$PB/bin/skopeo" "$PB/skonly/skopeo"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(pin_run "$PB/skonly" "$PB/home") && rc=0 || rc=$?
if [ "$rc" -ne 0 ] && [ ! -f "$PB/cosign-ran" ] && printf '%s\n' "$out" | grep -qF "$PB/home/.local/share/lsn-socle-tools/bin/cosign-v3.1.6 does not match the SHA-256"; then
  echo "ok   ee/pin.sh looks for cosign on the PATH of the caller only"
else echo "FAIL ee/pin.sh looked for cosign elsewhere than on the PATH of the caller (rc $rc): $out"; FAILED=$((FAILED + 1)); fi
# no skopeo on the PATH of the caller: refused, even with the skopeo of /usr/bin on this host
pin_refused "a PATH without skopeo" "skopeo is needed" "$PB/home" "$PB/home"
# relative entries only: RUN_PATH is empty, and bash's command -v with PATH= takes ./skopeo (lsn-security, round 11 on 31ef0b7, SHOULD-3)
pin_refused "a PATH of relative entries only" "PATH holds no absolute directory" "bin:." "$PB/home"
# a digest of another shape than sha256: and 64 lowercase hexadecimal digits (MT33)
for dg in sha256:ABC sha256:0000 "sha256:$(printf '%063dg' 0)" "sha256:$(printf '%065d' 0)"; do
  # shellcheck disable=SC2016  # the body of the stub, expanded when it runs
  printf '#!/bin/sh\ncase $1 in inspect) echo %s ;; *) exit 1 ;; esac\n' "$dg" > "$PB/badsk/skopeo"; chmod 755 "$PB/badsk/skopeo"
  pin_refused "the digest $dg" "no digest for" "$PB/badsk:$PB/bin:/usr/bin:/bin" "$PB/home"
done
pin_refused "a skopeo of PATH that resolves into a directory of lsn-socle" "skopeo is $PB/sklnk/skopeo, in a directory of lsn-socle" "$PB/sklnk:$PB/bin:/usr/bin:/bin" "$PB/home"

# navigator.sh refuses to run when /lsn-socle-tree exists on the host, whatever it is: a directory, a fifo, a dangling link (lsn-security, round 10,
# B-7). The host has no such path, so the line of the script runs here with another path in its place; a missing path passes.
F=$D/treein.sh
# shellcheck disable=SC2016  # written into the extracted script, expanded there
{ echo 'fail() { echo "$*" >&2; exit 2; }'; echo 'TREE_IN=$1'
  grep -F '[ ! -e "$TREE_IN" ] && [ ! -L "$TREE_IN" ] || fail' scripts/navigator.sh; echo 'echo accepted'; } > "$F"
mkfifo "$D/fifo"; ln -s "$D/none" "$D/dangling"
for p in "$D" "$D/fifo" "$D/dangling" "$D/not-there"; do
  CASES=$((CASES + 1))
  out=$(sh "$F" "$p" 2>/dev/null) || true
  want=refused; [ "$p" = "$D/not-there" ] && want=accepted
  got=refused; [ "$out" = accepted ] && got=accepted
  if [ "$got" = "$want" ] && [ "$(grep -c 'TREE_IN" \] || fail' "$F")" -eq 1 ]; then echo "ok   navigator.sh: the path of the tree in the container, $want when it is ${p#"$D"/}"
  else echo "FAIL navigator.sh: the path of the tree in the container was $got when it is ${p#"$D"/}"; FAILED=$((FAILED + 1)); fi
done

# The containment of the runs depends on two settings of ansible-navigator.yml (lsn-security, round 10, C1): mode stdout, and no playbook artifact.
# Read as YAML; a missing python3 or PyYAML is a failure, not a skip.
CASES=$((CASES + 1))
if python3 -I -c 'import sys, yaml
n = yaml.safe_load(open("ansible-navigator.yml"))["ansible-navigator"]
sys.exit(0 if n.get("mode") == "stdout" and (n.get("playbook-artifact") or {}).get("enable") is False else 1)' 2>/dev/null; then
  echo "ok   ansible-navigator.yml sets mode stdout and no playbook artifact"
else echo "FAIL ansible-navigator.yml does not set mode stdout and playbook-artifact.enable false (or python3 with PyYAML is missing)"; FAILED=$((FAILED + 1)); fi

# The engine argument vector (round 10, sixth pass, H1, M2): the real navigator, with a stub podman that records what it is given. make run mounts the five
# dedicated places (the ones that exist), the file of extra variables read-only and an empty directory of the run; test-* the tree read-only at
# /lsn-socle-tree; ee-aws-profile the fake AWS directory; each one also the runner's own directory (/tmp/ansible-navigator_*) and nothing else: not the
# tree read-write, not the directory of a playbook, not ~/.ssh, not the directory of SSH_AUTH_SOCK. The variables given to the container are a fixed list.
NAV_REAL=$(command -v ansible-navigator 2>/dev/null || true)
case $NAV_REAL in "$D"/*) NAV_REAL= ;; esac
if [ -n "$NAV_REAL" ] && command -v python3 >/dev/null 2>&1 && python3 -I -c 'import yaml' 2>/dev/null && [ -r /proc/self/cmdline ]; then
  E=$D/engine; mkdir -m 700 "$E" "$E/bin"
  # the navigator of this host, with its own user site (the run gives it a private HOME); and a podman that only records
  # shellcheck disable=SC2016  # the body of the stub, expanded when it runs
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/navargv"\nexec env PYTHONUSERBASE="%s/.local" "%s" "$@"\n' "$E" "$HOME" "$NAV_REAL" > "$E/nav"
  # shellcheck disable=SC2016  # the body of the stub, expanded when it runs
  printf '#!/bin/sh\ncase $1 in run) printf "%%s\\n" "$@" > "%s/run"; prev=; for a in "$@"; do [ "$prev" = --env-file ] && cp "$a" "%s/env"; prev=$a; done; wc -c > "%s/stdin"; printf "\\033]52;c;eA==\\007planted-osc\\015\\010\\016\\302\\233\\302\\235x\\302\\220\\n" ;; info) a=true; [ ! -f "%s/podman-says" ] || read -r a < "%s/podman-says"; echo "$a" ;; esac\nexit 0\n' "$E" "$E" "$E" "$E" "$E" > "$E/bin/podman"
  chmod 755 "$E/nav" "$E/bin/podman"
  # what a person's shell may hold: an agent socket, a .ssh of the home, a variable of theirs
  mkdir -m 700 "$H/.ssh" "$E/agent"; : > "$E/agent/sock"
  # engine_ok <label> <allowed -v patterns, one per line>: every -v of the recorded run matches one; no .ssh, no agent, no other variable
  # ansible-runner also mounts /etc/ssh/ at the same path when the host has /etc/ssh/ssh_known_hosts (CI ubuntu runners do): allowed then, and only then
  KNOWN_HOSTS=/etc/ssh/ssh_known_hosts
  engine_ok() {
    label=$1; allowed=$2
    if [ -e "$KNOWN_HOSTS" ]; then allowed="$allowed
/etc/ssh/:/etc/ssh/"; fi
    CASES=$((CASES + 1))
    [ -f "$E/run" ] || { echo "FAIL $label: the engine was not run"; FAILED=$((FAILED + 1)); return; }
    # shellcheck disable=SC2254  # the allowed mounts are glob patterns, matched as globs on purpose
    bad=$(awk 'p { print } { p = ($0 == "-v") }' "$E/run" | while IFS= read -r v; do
      ok=; while IFS= read -r pat; do [ -n "$pat" ] || continue; case $v in $pat) ok=1 ;; esac; done <<EOF
$allowed
EOF
      [ -n "$ok" ] || printf '%s\n' "$v"
    done)
    # the other spellings of a mount are refused outright: only the token after -v is matched above (lsn-security, round 11, N2)
    bad=$bad$(grep -xE -e '--volume(=.*)?' -e '--mount(=.*)?' -e '-v=.*' "$E/run")
    names=$(sed -n 's/=.*//p' "$E/env" 2>/dev/null | grep -vxE 'ANSIBLE_UNSAFE_WRITES|AWX_ISOLATED_DATA_DIR|ANSIBLE_CACHE_PLUGIN_CONNECTION|ANSIBLE_NAVIGATOR_CONFIG|ANSIBLE_CALLBACK_PLUGINS|ANSIBLE_STDOUT_CALLBACK|ANSIBLE_RETRY_FILES_ENABLED|ANSIBLE_HOST_KEY_CHECKING|ANSIBLE_CACHE_PLUGIN|AWS_CONFIG_FILE|AWS_SHARED_CREDENTIALS_FILE|LSN_SOCLE_HOME|LSN_SOCLE_OUTPUT_ROOT|AWS_PROFILE|AWS_REGION|AWS_DEFAULT_REGION')
    if [ -n "$bad" ] || [ -n "$names" ] || grep -qF -e .ssh -e "$E/agent" -e SSH_AUTH_SOCK -e LSN_SOCLE_TEST_SECRET "$E/run" "$E/env"; then
      echo "FAIL $label: a mount or a variable that is not allowed:"; printf '%s\n' "$bad" "$names" | sed 's/^/    /'; FAILED=$((FAILED + 1))
    else echo "ok   $label"; fi
  }
  # each run of the real navigator is bounded: a navigator that hangs (MY1, MW2 went UNKNOWN on the timeout of the harness) is a failed case
  shellenv() { timeout 180 env -i PATH="$E/bin:$PATH" SHELL=/bin/sh HOME="$H" SSH_AUTH_SOCK="$E/agent/sock" LSN_SOCLE_TEST_SECRET=x NAVIGATOR="$E/nav" "$@"; }
  # both sides of the /etc/ssh/ rule, on a recorded argument vector: accepted with a known hosts file, refused without it, and nothing else of /etc
  printf '%s\n' run -v /etc/ssh/:/etc/ssh/ > "$E/run"; : > "$E/env"; : > "$E/kh"
  for side in present absent other; do
    CASES=$((CASES + 1))
    case $side in
      present) out=$(KNOWN_HOSTS=$E/kh; engine_ok probe "") ;;
      absent) out=$(KNOWN_HOSTS=$E/no-kh; engine_ok probe "") ;;
      other) printf '%s\n' run -v /etc/:/etc/ > "$E/run"; out=$(KNOWN_HOSTS=$E/kh; engine_ok probe "") ;;
    esac
    case $side:$out in
      present:"ok   probe"|absent:"FAIL probe"*|other:"FAIL probe"*) echo "ok   the mount of /etc/ssh/ by the runner: $side" ;;
      *) echo "FAIL the mount of /etc/ssh/ by the runner: $side gave: $out"; FAILED=$((FAILED + 1)) ;;
    esac
  done
  # a mount spelled --volume, --volume=, --mount or -v= is refused even when its path would be allowed (N2)
  for tok in '--volume /etc/ssh/:/etc/ssh/' '--volume=/etc/ssh/:/etc/ssh/' '--mount type=bind,src=/etc/ssh/,dst=/etc/ssh/' '-v=/etc/ssh/:/etc/ssh/'; do
    # shellcheck disable=SC2086  # the token and its value, split on purpose
    printf '%s\n' run $tok > "$E/run"
    CASES=$((CASES + 1))
    out=$(KNOWN_HOSTS=$E/kh; engine_ok probe "/etc/ssh/*")
    case $out in "FAIL probe"*) echo "ok   the engine check refuses the mount spelled $tok" ;;
      *) echo "FAIL the engine check took the mount spelled $tok: $out"; FAILED=$((FAILED + 1)) ;;
    esac
  done
  rm -f "$E/run" "$E/env"
  # never as root (the runner mounts /etc/ssh/ read-write): the uid of navigator.sh comes from /usr/bin/id, an id of 0 planted on PATH never runs (C2)
  mkdir -m 700 "$E/rootbin"; printf '#!/bin/sh\necho planted >> "%s/planted-ran"\necho 0\n' "$E" > "$E/rootbin/id"; chmod 755 "$E/rootbin/id"
  TREE=$(pwd -P)
  RUNTMP='/tmp/ansible-navigator_*/'
  rm -f "$E/run" "$E/env"
  shellenv make -s --no-print-directory run PLAYBOOK=gitops ENV="$D/env.yml" STEP=render >/dev/null 2>&1
  engine_ok "make run: the engine mounts the dedicated places, the extra variables and an empty directory only" "$H/.local/share/lsn-socle:$H/.local/share/lsn-socle:rw
$H/.cache/lsn-socle:$H/.cache/lsn-socle:rw
$H/.config/lsn/aws:$H/.config/lsn/aws:ro
$H/.local/state/lsn-socle/run.*/vars.json:$H/.local/state/lsn-socle/run.*/vars.json:ro
$H/.local/state/lsn-socle/run.*/cwd/:$H/.local/state/lsn-socle/run.*/cwd/
$RUNTMP:/runner/:Z
${RUNTMP}artifacts/:/runner/artifacts/:Z"
  CASES=$((CASES + 1))
  if [ -f "$E/run" ] && grep -qxF startx.lasuite_socle.gitops "$E/run"; then echo "ok   make run: the playbook is a name of the collection, not a path"
  else echo "FAIL make run: the playbook is not given by its name"; FAILED=$((FAILED + 1)); fi
  for target in test-check test-gitops test-openshift-install; do
    rm -f "$E/run" "$E/env"
    shellenv make -s --no-print-directory "$target" >/dev/null 2>&1
    engine_ok "make $target: the engine mounts the tree read-only at /lsn-socle-tree and an empty directory only" "$TREE:/lsn-socle-tree:ro
$H/.local/state/lsn-socle/nav.*/cwd/:$H/.local/state/lsn-socle/nav.*/cwd/
$RUNTMP:/runner/:Z
${RUNTMP}artifacts/:/runner/artifacts/:Z"
  done
  CASES=$((CASES + 1))
  if [ -f "$E/run" ] && grep -q '^/lsn-socle-tree/tests/.*\.yml$' "$E/run" && ! grep -qF "$TREE/tests" "$E/run"; then
    echo "ok   make test-*: the playbook is a path inside the container, so the runner mounts no directory of the tree"
  else echo "FAIL make test-*: the playbook is a path of the host"; FAILED=$((FAILED + 1)); fi
  rm -f "$E/run" "$E/env"
  shellenv make -s --no-print-directory ee-aws-profile >/dev/null 2>&1
  engine_ok "make ee-aws-profile: the engine mounts the fake AWS directory and an empty directory only" "$H/.local/state/lsn-socle/nav.*/aws:$H/.local/state/lsn-socle/nav.*/aws:ro
$H/.local/state/lsn-socle/nav.*/aws/cache:/root/.aws/sso/cache:ro
$H/.local/state/lsn-socle/nav.*/cwd/:$H/.local/state/lsn-socle/nav.*/cwd/
$RUNTMP:/runner/:Z
${RUNTMP}artifacts/:/runner/artifacts/:Z"
  # what the container prints reaches the terminal filtered, and it reads nothing of what is typed (lsn-security, round 10, L-d): the stub podman reads
  # its stdin and prints an OSC 52 sequence (write the clipboard) with a marker, then CR, BS, SO and the C1 CSI, OSC and DCS of UTF-8 (round 11, C1);
  # the marker comes through, none of the controls does
  printf 'typed secret\n' > "$E/typed"
  # io_ok <label> <output>: stdin of the engine was empty, the marker came through, no ESC, BEL, CR, BS, SO nor a C1 pair of UTF-8 (c2 80 to c2 9f)
  io_ok() {
    CASES=$((CASES + 1))
    if [ "$(cat "$E/stdin" 2>/dev/null)" = 0 ] && printf '%s' "$2" | grep -qF planted-osc \
      && ! printf '%s' "$2" | LC_ALL=C grep -qE "$(printf '[\033\007\015\010\016]|\302[\200-\237]')"; then
      echo "ok   $1: no stdin for the container, its output filtered"
    else echo "FAIL $1: stdin $(cat "$E/stdin" 2>/dev/null), or a control character reached the terminal"; FAILED=$((FAILED + 1)); fi
  }
  rm -f "$E/run" "$E/stdin"; out=$(shellenv make -s --no-print-directory run PLAYBOOK=gitops ENV="$D/env.yml" STEP=render < "$E/typed" 2>&1)
  io_ok "make run" "$out"
  rm -f "$E/run" "$E/stdin"; out=$(shellenv make -s --no-print-directory test-check < "$E/typed" 2>&1)
  io_ok "make test-check" "$out"
  rm -f "$E/run" "$E/stdin"; out=$(shellenv NAV_IMAGE=localhost/x:1 sh scripts/navigator.sh versions < "$E/typed" 2>&1)
  io_ok "navigator.sh versions (ee-check)" "$out"
  CASES=$((CASES + 1))
  if [ -f "$E/run" ] && grep -qxF -- --network=none "$E/run" && grep -qxF localhost/x:1 "$E/run" && ! grep -qxF -- -v "$E/run"; then
    echo "ok   navigator.sh versions: the image without network and without any mount"
  else echo "FAIL navigator.sh versions: another engine argument vector"; FAILED=$((FAILED + 1)); fi
  # the mode and the playbook artifacts come from ansible-navigator.yml only: no option of the command line overrides them (lsn-main on 89a3c1a)
  for target in run test-check ee-aws-profile; do
    CASES=$((CASES + 1)); rm -f "$E/navargv"
    if [ "$target" = run ]; then shellenv make -s --no-print-directory run PLAYBOOK=gitops ENV="$D/env.yml" STEP=render >/dev/null 2>&1
    else shellenv make -s --no-print-directory "$target" >/dev/null 2>&1; fi
    if [ -f "$E/navargv" ] && ! grep -qE -- '^(-m|--mode|--pae|--playbook-artifact-enable)(=|$)' "$E/navargv"; then
      echo "ok   make $target: no option of the navigator sets the mode or the playbook artifacts"
    else echo "FAIL make $target: the navigator was not run, or got an option that sets the mode or the playbook artifacts"; FAILED=$((FAILED + 1)); fi
  done
  # the status of the navigator is kept through the filter
  printf '#!/bin/sh\nexit 7\n' > "$E/navfail"; chmod 755 "$E/navfail"
  CASES=$((CASES + 1)); rc=0
  shellenv NAVIGATOR="$E/navfail" NAV_IMAGE=localhost/x:1 sh scripts/navigator.sh test tests/check/test.yml >/dev/null 2>&1 || rc=$?
  if [ "$rc" -eq 7 ]; then echo "ok   navigator.sh returns the status of the navigator through the filter"
  else echo "FAIL navigator.sh returned $rc for a navigator that failed with 7"; FAILED=$((FAILED + 1)); fi
  # and make run fails with it (MD3 survived: no case had a navigator that failed under make run)
  CASES=$((CASES + 1)); rc=0
  out=$(shellenv NAVIGATOR="$E/navfail" make -s --no-print-directory run PLAYBOOK=gitops ENV="$D/env.yml" STEP=render 2>&1) || rc=$?
  if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -qE 'Error 7$'; then echo "ok   make run fails with the status of the navigator through the filter"
  else echo "FAIL make run returned $rc for a navigator that failed with 7: $(printf '%s' "$out" | tail -2)"; FAILED=$((FAILED + 1)); fi
  # the images come from the environment: never pasted into a recipe line, and judged by navigator.sh (lsn-security, round 10, L-i)
  for target in test-check ee-check ee-aws-profile; do
    CASES=$((CASES + 1))
    out=$(make -n --no-print-directory "$target" EE_LOCAL='x;touch pwned' EE_IMAGE='x;touch pwned' 2>&1)
    if printf '%s' "$out" | grep -qF 'touch pwned'; then echo "FAIL make $target pastes the image into its recipe"; FAILED=$((FAILED + 1))
    else echo "ok   make $target names the image by a variable of the environment only"; fi
  done
  CASES=$((CASES + 1)); rm -f "$E/run"
  if shellenv make -s --no-print-directory test-check EE_LOCAL='x;y' >/dev/null 2>&1 || [ -f "$E/run" ]; then echo "FAIL make test-check ran the image 'x;y'"; FAILED=$((FAILED + 1))
  else echo "ok   make test-check refuses the image 'x;y' before the engine"; fi
  # navigator.sh takes only a playbook of tests/, and leaves nothing behind
  for bad in "$TREE/tests/check/test.yml" playbooks/gitops.yml tests/../playbooks/gitops.yml; do
    CASES=$((CASES + 1))
    if shellenv NAV_IMAGE=localhost/x:1 sh scripts/navigator.sh test "$bad" >/dev/null 2>&1; then echo "FAIL navigator.sh took the playbook $bad"; FAILED=$((FAILED + 1))
    else echo "ok   navigator.sh refuses the playbook $bad"; fi
  done
  # navigator.sh judges the tree, the home and PATH as make-run.sh does (round 10, sixth pass, lsn-main N1-N3): refused before the engine runs
  # nav_refused <label> <expected message> <directory to run from> [env assignments...]
  nav_refused() {
    label=$1; want=$2; from=$3; shift 3
    CASES=$((CASES + 1)); rm -f "$E/run"
    msg=$(cd "$from" && shellenv NAV_IMAGE=localhost/x:1 "$@" /bin/sh "$TREE/scripts/navigator.sh" test tests/a.yml 2>&1 >/dev/null) && rc=0 || rc=$?
    if [ "$rc" -ne 0 ] && [ ! -f "$E/run" ] && printf '%s' "$msg" | grep -qF -- "$want"; then echo "ok   navigator.sh refuses $label"
    else echo "FAIL navigator.sh did not refuse $label (rc $rc): $msg"; FAILED=$((FAILED + 1)); fi
  }
  for t in "$E/t:x" "$E/t,x" "$E/t2"; do mkdir -p "$t/tests" "$t/home"; cp ansible-navigator.yml "$t/"; ln -s "$TREE/scripts" "$t/scripts"; : > "$t/tests/a.yml"; done
  mkdir -m 700 "$E/h,x"
  nav_refused "a tree with a ':' in its path" "the working tree has a character that is not allowed" "$E/t:x"
  nav_refused "a tree with a ',' in its path" "the working tree has a character that is not allowed" "$E/t,x"
  nav_refused "a home with a ',' in its path" "HOME has a character that is not allowed" "$E/t2" HOME="$E/h,x"
  nav_refused "a home inside the tree" "HOME is the working tree or inside it" "$E/t2" HOME="$E/t2/home"
  # HOME, the variables of the terminal and PATH by the rules of make run (scripts/run-rules.sh; lsn-security, round 10, L-a to L-c)
  mkdir -m 770 "$E/hg"
  # shellcheck disable=SC2174  # the parents are made in the private directory of the test
  mkdir -p -m 700 "$H/.cache/lsn-socle/h"; ln -s "$H" "$E/hl"; ln -s "$H/.cache/lsn-socle" "$E/cl"
  nav_refused "a home that the group can write" "HOME can be written by the group or by everyone" "$E/t2" HOME="$E/hg"
  nav_refused "a home inside a directory of lsn-socle" "HOME is inside a directory of lsn-socle" "$E/t2" HOME="$H/.cache/lsn-socle/h"
  nav_refused "a home that is a link" "HOME is not a directory" "$E/t2" HOME="$E/hl"
  nav_refused "a LANG with a character that is not allowed" "LANG is empty or has a character that is not allowed" "$E/t2" "LANG=C;x"
  nav_refused "a TERM with a line break" "TERM is empty or has a character that is not allowed" "$E/t2" "TERM=$(printf 'xterm\nX=1')"
  nav_refused "a PATH with a directory of lsn-socle" "PATH holds $H/.cache/lsn-socle/bin, a directory of lsn-socle" "$E/t2" PATH="$H/.cache/lsn-socle/bin:$E/bin:/usr/bin:/bin"
  nav_refused "a PATH with a link to a directory of lsn-socle" "PATH holds $E/cl, a directory of lsn-socle" "$E/t2" PATH="$E/cl:$E/bin:/usr/bin:/bin"
  printf '#!/bin/sh\nexit 0\n' > "$H/.cache/lsn-socle/nav"; chmod 755 "$H/.cache/lsn-socle/nav"
  # the state directory: a link is refused before anything is made or changed (its target keeps its mode), nothing is made under a group-writable
  # parent, the log may not be a link, and the image is a plain reference (lsn-security, round 10, B-3, B-5)
  # shellcheck disable=SC2174  # the parents are made in the private directory of the test
  mkdir -p -m 700 "$E/hs/.local/state" "$E/hs-target"; chmod 755 "$E/hs-target"; ln -s "$E/hs-target" "$E/hs/.local/state/lsn-socle"
  nav_refused "a state directory that is a link" "the state directory: $E/hs/.local/state/lsn-socle is not a directory" "$E/t2" HOME="$E/hs"
  CASES=$((CASES + 1))
  if [ "$(stat -c %a "$E/hs-target")" = 755 ]; then echo "ok   navigator.sh changes nothing through a state directory that is a link"
  else echo "FAIL navigator.sh changed the mode of the target of a state directory that is a link"; FAILED=$((FAILED + 1)); fi
  mkdir -m 700 "$E/hg2"; mkdir -m 775 "$E/hg2/.local"
  nav_refused "a state directory under a parent that the group can write" "the state directory: $E/hg2/.local can be written by the group" "$E/t2" HOME="$E/hg2"
  CASES=$((CASES + 1))
  if [ ! -e "$E/hg2/.local/state" ]; then echo "ok   navigator.sh makes nothing under a parent that the group can write"
  else echo "FAIL navigator.sh made the state directory under a parent that the group can write"; FAILED=$((FAILED + 1)); fi
  # shellcheck disable=SC2174  # the parents are made in the private directory of the test
  mkdir -p -m 700 "$E/hlog/.local/state/lsn-socle"; ln -s "$E/elsewhere-log" "$E/hlog/.local/state/lsn-socle/ansible-navigator.log"
  nav_refused "a log that is a link" "ansible-navigator.log is a link" "$E/t2" HOME="$E/hlog"
  # the tools of navigator.sh come from /usr/bin:/bin only (C2): stubs of them on the PATH of the caller never run, up to a refusal that comes after
  # uid_rules, home_rules and the state directory (a group-writable home here)
  mkdir -m 700 "$E/tools"
  for tool in id awk realpath stat sed grep tr wc head dirname mktemp env sh; do
    printf '#!/bin/sh\necho "%s" >> "%s/tool-ran"\nexec /usr/bin/%s "$@"\n' "$tool" "$E" "$tool" > "$E/tools/$tool"; chmod 755 "$E/tools/$tool"
  done
  rm -f "$E/tool-ran"
  nav_refused "a home that the group can write, with tools on PATH" "HOME can be written by the group or by everyone" "$E/t2" HOME="$E/hg" PATH="$E/tools:$E/bin:/usr/bin:/bin"
  CASES=$((CASES + 1))
  if [ ! -f "$E/tool-ran" ]; then echo "ok   navigator.sh runs no tool of the PATH of the caller"
  else echo "FAIL navigator.sh ran tools of the PATH of the caller: $(tr '\n' ' ' < "$E/tool-ran")"; FAILED=$((FAILED + 1)); fi
  for img in 'x;y' '-x' 'a b'; do
    CASES=$((CASES + 1)); rm -f "$E/run"
    if (cd "$E/t2" && shellenv NAV_IMAGE="$img" /bin/sh "$TREE/scripts/navigator.sh" test tests/a.yml >/dev/null 2>&1) || [ -f "$E/run" ]; then
      echo "FAIL navigator.sh took the image '$img'"; FAILED=$((FAILED + 1))
    else echo "ok   navigator.sh refuses the image '$img'"; fi
  done
  nav_refused "a navigator in a directory of lsn-socle" "NAVIGATOR is $H/.cache/lsn-socle/nav, in a directory of lsn-socle" "$E/t2" NAVIGATOR="$H/.cache/lsn-socle/nav"
  rm -f "$E/planted-ran"
  nav_refused "a home that the group can write, with an id of 0 on PATH" "HOME can be written by the group or by everyone" "$E/t2" HOME="$E/hg" PATH="$E/rootbin:$E/bin:/usr/bin:/bin"
  CASES=$((CASES + 1))
  if [ ! -f "$E/planted-ran" ]; then echo "ok   navigator.sh never runs an id of the PATH of the caller"
  else echo "FAIL navigator.sh ran the id of the PATH of the caller"; FAILED=$((FAILED + 1)); fi
  if unshare -U true 2>/dev/null; then
    CASES=$((CASES + 1)); rm -f "$E/run"
    msg=$(cd "$E/t2" && timeout 180 unshare -U env -i PATH="$E/bin:$PATH" SHELL=/bin/sh HOME="$H" NAVIGATOR="$E/nav" NAV_IMAGE=localhost/x:1 \
      /bin/sh "$TREE/scripts/navigator.sh" test tests/a.yml 2>&1 >/dev/null) && rc=0 || rc=$?
    if [ "$rc" -ne 0 ] && [ ! -f "$E/run" ] && printf '%s' "$msg" | grep -qF "navigator.sh: the user id 65534 is not in /proc/self/uid_map"; then
      echo "ok   navigator.sh refuses a uid that is not mapped (unshare -U)"
    else echo "FAIL navigator.sh did not refuse a uid that is not mapped (rc $rc): $msg"; FAILED=$((FAILED + 1)); fi
  else echo "skip navigator.sh: a uid that is not mapped: no user namespaces here (unshare -U)"; fi
  # the engine must say that it runs rootless (lsn-security, round 11, S1)
  echo false > "$E/podman-says"
  nav_refused "an engine that does not run rootless" "does not say that it runs rootless" "$E/t2"
  rm -f "$E/podman-says"
  CASES=$((CASES + 1))
  if [ ! -e "$E/t2/home/.local" ]; then echo "ok   navigator.sh makes nothing under a home that it refuses"
  else echo "FAIL navigator.sh made the state directory under a home inside the tree"; FAILED=$((FAILED + 1)); fi
  long=$(printf '/%04000d' 0)
  nav_refused "a PATH longer than 4000 characters" "PATH is empty or longer than 4000 characters" "$E/t2" PATH="$E/bin:/usr/bin:/bin:$long"
  nav_refused "a PATH with a tab" "PATH has a character that is not allowed" "$E/t2" PATH="$E/bin:$(printf '/a\tb'):/usr/bin:/bin"
  # no absolute directory: the tools of the check are not found either, so the refusal comes one line earlier; refused all the same
  nav_refused "a PATH without an absolute directory" "navigator.sh: PATH " "$E/t2" PATH="bin:."
  # the navigator gets the absolute entries only: a navigator that records its PATH
  # shellcheck disable=SC2016  # the body of the stub navigator, expanded when it runs
  printf '#!/bin/sh\nprintf "%%s" "$PATH" > "%s/path"\n' "$E" > "$E/navp"; chmod 755 "$E/navp"
  CASES=$((CASES + 1)); rm -f "$E/path"
  (cd "$E/t2" && shellenv PATH="bin::$E/bin:.:/usr/bin:/bin" NAVIGATOR="$E/navp" NAV_IMAGE=localhost/x:1 /bin/sh "$TREE/scripts/navigator.sh" test tests/a.yml >/dev/null 2>&1) || true
  if [ -f "$E/path" ] && [ "$(cat "$E/path")" = "$E/bin:/usr/bin:/bin" ]; then echo "ok   navigator.sh gives the navigator only the absolute entries of PATH"
  else echo "FAIL navigator.sh gave the navigator PATH=$(cat "$E/path" 2>/dev/null)"; FAILED=$((FAILED + 1)); fi
  CASES=$((CASES + 1))
  if [ -z "$(find "$H/.local/state/lsn-socle" -mindepth 1 -maxdepth 1 -name 'run.*' -o -mindepth 1 -maxdepth 1 -name 'nav.*')" ]; then echo "ok   no directory of a run is left"
  else echo "FAIL a directory of a run is left in the state directory"; FAILED=$((FAILED + 1)); fi
  rm -rf "$H/.ssh"
elif [ -n "${CI:-}" ]; then  # CI installs the navigator (requirements-dev.txt): there the check must run (lsn-security, round 10, C2)
  CASES=$((CASES + 1)); FAILED=$((FAILED + 1))
  echo "FAIL the engine argument vector was not checked in CI: ansible-navigator, python3 with PyYAML, or /proc is missing"
else
  echo "skip the engine argument vector: no ansible-navigator, python3 with PyYAML of the system, or /proc here"
fi

echo "test-make: $CASES cases, $FAILED failed"
[ "$FAILED" -eq 0 ]
