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
if grep -qF 'cache="$HOME/.local/share/lsn-socle-tools/bin"' ee/pin.sh && ! grep -v '^ *#' ee/pin.sh | grep -qF -e '.cache/lsn-socle' -e '.local/share/lsn-socle/'; then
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
# and a podman that answers whether it runs rootless (lsn-security, round 11, S1): the word in podman-says (true when there is none; fail exits 1, none
# prints nothing), and false whenever a variable of the caller reaches it (the engine is asked under env -i)
# shellcheck disable=SC2016  # the body of the stub, expanded when it runs
printf '#!/bin/sh\ncase $1 in info) [ -z "${PLANTED:-}" ] || { echo false; exit 0; }; a=true; [ ! -f "%s/podman-says" ] || read -r a < "%s/podman-says"; case $a in fail) exit 1 ;; none) exit 0 ;; esac; echo "$a" ;; esac\nexit 0\n' "$D" "$D" > "$D/bin/podman"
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
if command -v python3 >/dev/null 2>&1 && python3 -I -c 'import yaml' 2>/dev/null && [ -r /proc/self/cmdline ]; then
  out=$(run -- EE_IMAGE=localhost/lsn-socle-ee:dev LSN_SOCLE_EE_IMAGE_OVERRIDE=yes)
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ] && grep -qxF localhost/lsn-socle-ee:dev "$D/nav-argv"; then echo "ok   make run: the two words typed run the other image"
  else echo "FAIL make run: the two words typed did not run the other image:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  out=$(run -- )
  CASES=$((CASES + 1))
  if [ -f "$D/nav-argv" ] && grep -qxF "$PINNED" "$D/nav-argv"; then echo "ok   make run: the pinned image by default"
  else echo "FAIL make run: the pinned image did not run:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  # PATH holds no directory of lsn-socle, by its written path or by its real path through a link (lsn-security, round 10, L-c)
  ln -s "$H/.cache/lsn-socle" "$D/cache-link"
  for p in "$H/.cache/lsn-socle/bin" "$D/cache-link/bin" "$H/.local/state/lsn-socle"; do
    rm -f "$D/nav-argv"; out=$(run "PATH=$p:$D/bin:$PATH" --)
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && printf '%s\n' "$out" | grep -qF "PATH holds $p, a directory of lsn-socle"; then echo "ok   make run: refuses PATH with $p"
    else echo "FAIL make run: PATH with $p was not refused:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  done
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
  prog_case "a python3 in the cache" "PYTHON is $H/.cache/lsn-socle/py, in a directory of lsn-socle" "PYTHON=$H/.cache/lsn-socle/py" --
  ln -s "$H/.cache/lsn-socle/aws" "$D/bin/aws"
  prog_case "an AWS CLI that resolves into the cache" "the AWS CLI is $D/bin/aws, in a directory of lsn-socle" AWS_PROFILE=lab --
  rm -f "$D/bin/aws"
  # never as root: make run refuses an id of 0 before anything (the runner mounts /etc/ssh/ read-write when the host has its known hosts)
  mkdir -m 700 "$D/rootbin"; printf '#!/bin/sh\necho 0\n' > "$D/rootbin/id"; chmod 755 "$D/rootbin/id"
  rm -f "$D/nav-argv"; out=$(run "PATH=$D/rootbin:$D/bin:$PATH" --)
  CASES=$((CASES + 1))
  if [ ! -f "$D/nav-argv" ] && printf '%s\n' "$out" | grep -qF "do not run as root"; then echo "ok   make run: refuses to run as root"
  else echo "FAIL make run: ran as root:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  # the engine itself must say that it runs rootless, exactly true (lsn-security, round 11, S1): false, nothing, an error are a no
  for says in false none fail True; do
    echo "$says" > "$D/podman-says"; rm -f "$D/nav-argv"; out=$(run --)
    CASES=$((CASES + 1))
    if [ ! -f "$D/nav-argv" ] && printf '%s\n' "$out" | grep -qF "does not say that it runs rootless"; then echo "ok   make run: refuses an engine that answers $says"
    else echo "FAIL make run: an engine that answers $says was not refused:"; printf '%s\n' "$out" | sed 's/^/    /'; FAILED=$((FAILED + 1)); fi
  done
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
uid_case "a namespace that root made with 1000 0 1 is refused" 1000 '1000 0 1\n' "$ROOT_NO"
uid_case "an empty map is refused" 1000 '' "the user id 1000 is not in $D/uid_map: run it as your own user, with rootless podman"
uid_case "a line that is not three numbers is refused" 0 '0 x 1\n' "the user id 0 is not in $D/uid_map: run it as your own user, with rootless podman"
uid_case "an id that is not a number is refused" abc '0 0 4294967295\n' "the user id cannot be read"
uid_case "a map that cannot be read is refused" 1000 - "the user id 1000 is not in $D/uid_map: run it as your own user, with rootless podman"

# run_filtered returns the status of its command, under set -e as in make-run.sh, and a status that cannot be kept is a failure, never a success (MD3b):
# the function of scripts/run-rules.sh, called directly, with a status file in a directory that does not exist.
F=$D/runfiltered.sh
{ echo 'set -eu'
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
pin_run() { env -i PATH="$1" HOME="$2" sh ee/pin.sh --dry-run v1 2>&1; }
pin_kept "$PB/home"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(pin_run "$PB/bin:/usr/bin:/bin" "$PB/home") && rc=0 || rc=$?
if [ "$rc" -ne 0 ] && [ ! -f "$PB/cosign-ran" ] && printf '%s\n' "$out" | grep -qF 'does not match the SHA-256'; then echo "ok   ee/pin.sh refuses a kept cosign that is not the pinned one, and runs nothing"
else echo "FAIL ee/pin.sh ran or accepted a kept cosign that is not the pinned one (rc $rc): $out"; FAILED=$((FAILED + 1)); fi
# with a sha256sum that says yes, what runs is the private copy, made in the tools directory, never the kept file nor a directory of TMPDIR
mkdir -m 700 "$PB/yes"; printf '#!/bin/sh\nexit 0\n' > "$PB/yes/sha256sum"; chmod 755 "$PB/yes/sha256sum"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(TMPDIR="$PB" pin_run "$PB/yes:$PB/bin:/usr/bin:/bin" "$PB/home") && rc=0 || rc=$?
ran=$(head -n 1 "$PB/cosign-ran" 2>/dev/null)
case $ran in
  "$PB/home/.local/share/lsn-socle-tools/bin/run."*/cosign) echo "ok   ee/pin.sh runs its private copy of the kept cosign, in the tools directory" ;;
  *) echo "FAIL ee/pin.sh ran '$ran' (rc $rc): $out"; FAILED=$((FAILED + 1)) ;;
esac
CASES=$((CASES + 1))
if [ -z "$(find "$PB/home/.local/share/lsn-socle-tools/bin" -name 'run.*')" ]; then echo "ok   ee/pin.sh removes its private copy"
else echo "FAIL ee/pin.sh left its private copy"; FAILED=$((FAILED + 1)); fi
# the tools directory a link: refused before anything runs
# shellcheck disable=SC2174  # the parents are made in the private directory of the test
mkdir -p -m 700 "$PB/home2/.local/share" "$PB/elsewhere"; ln -s "$PB/elsewhere" "$PB/home2/.local/share/lsn-socle-tools"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(pin_run "$PB/bin:/usr/bin:/bin" "$PB/home2") && rc=0 || rc=$?
if [ "$rc" -ne 0 ] && [ ! -f "$PB/cosign-ran" ] && printf '%s\n' "$out" | grep -qF 'the tools directory: '"$PB/home2/.local/share/lsn-socle-tools is not a directory"; then echo "ok   ee/pin.sh refuses a tools directory that is a link"
else echo "FAIL ee/pin.sh took a tools directory that is a link (rc $rc): $out"; FAILED=$((FAILED + 1)); fi
# a cosign on PATH that resolves into a directory of lsn-socle: refused before it runs, even for its version
# shellcheck disable=SC2174  # the parents are made in the private directory of the test
mkdir -p -m 700 "$PB/home3/.cache/lsn-socle" "$PB/lnk"
printf '#!/bin/sh\necho planted >> "%s/cosign-ran"\necho "GitVersion: v3.9.9"\n' "$PB" > "$PB/home3/.cache/lsn-socle/cosign"; chmod 755 "$PB/home3/.cache/lsn-socle/cosign"
ln -s "$PB/home3/.cache/lsn-socle/cosign" "$PB/lnk/cosign"
CASES=$((CASES + 1)); rm -f "$PB/cosign-ran"
out=$(pin_run "$PB/lnk:$PB/bin:/usr/bin:/bin" "$PB/home3") && rc=0 || rc=$?
if [ "$rc" -ne 0 ] && [ ! -f "$PB/cosign-ran" ] && printf '%s\n' "$out" | grep -qF 'in a directory of lsn-socle'; then echo "ok   ee/pin.sh refuses a cosign of PATH that resolves into a directory of lsn-socle"
else echo "FAIL ee/pin.sh ran a cosign of lsn-socle (rc $rc): $out"; FAILED=$((FAILED + 1)); fi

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
  printf '#!/bin/sh\ncase $1 in run) printf "%%s\\n" "$@" > "%s/run"; prev=; for a in "$@"; do [ "$prev" = --env-file ] && cp "$a" "%s/env"; prev=$a; done; wc -c > "%s/stdin"; printf "\\033]52;c;eA==\\007planted-osc\\n" ;; info) a=true; [ ! -f "%s/podman-says" ] || read -r a < "%s/podman-says"; echo "$a" ;; esac\nexit 0\n' "$E" "$E" "$E" "$E" "$E" > "$E/bin/podman"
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
  # never as root (the runner mounts /etc/ssh/ read-write): an id of 0 is refused by navigator.sh before anything
  mkdir -m 700 "$E/rootbin"; printf '#!/bin/sh\necho 0\n' > "$E/rootbin/id"; chmod 755 "$E/rootbin/id"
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
  # its stdin and prints an OSC 52 sequence (write the clipboard) with a marker; the marker comes through, the ESC and the BEL do not
  printf 'typed secret\n' > "$E/typed"
  # io_ok <label> <output>: stdin of the engine was empty, the marker came through, no ESC nor BEL
  io_ok() {
    CASES=$((CASES + 1))
    if [ "$(cat "$E/stdin" 2>/dev/null)" = 0 ] && printf '%s' "$2" | grep -qF planted-osc && ! printf '%s' "$2" | LC_ALL=C grep -q "$(printf '[\033\007]')"; then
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
  # a stat that fails is a no, with its own message (MA19 survived on 34adae4: the owner check refused too, with another message)
  mkdir -m 700 "$E/statbin"
  # shellcheck disable=SC2174  # the parents are made in the private directory of the test
  mkdir -p -m 700 "$E/hst/.local/state/lsn-socle"
  printf '#!/bin/sh\ncase "$*" in *"%s/.local/state/lsn-socle"*) exit 1 ;; esac\nexec /usr/bin/stat "$@"\n' "$E/hst" > "$E/statbin/stat"; chmod 755 "$E/statbin/stat"
  nav_refused "a state directory that stat cannot read" "the state directory: $E/hst/.local/state/lsn-socle cannot be read" "$E/t2" HOME="$E/hst" PATH="$E/statbin:$E/bin:/usr/bin:/bin"
  for img in 'x;y' '-x' 'a b'; do
    CASES=$((CASES + 1)); rm -f "$E/run"
    if (cd "$E/t2" && shellenv NAV_IMAGE="$img" /bin/sh "$TREE/scripts/navigator.sh" test tests/a.yml >/dev/null 2>&1) || [ -f "$E/run" ]; then
      echo "FAIL navigator.sh took the image '$img'"; FAILED=$((FAILED + 1))
    else echo "ok   navigator.sh refuses the image '$img'"; fi
  done
  nav_refused "a navigator in a directory of lsn-socle" "NAVIGATOR is $H/.cache/lsn-socle/nav, in a directory of lsn-socle" "$E/t2" NAVIGATOR="$H/.cache/lsn-socle/nav"
  nav_refused "a run as root" "do not run as root" "$E/t2" PATH="$E/rootbin:$E/bin:/usr/bin:/bin"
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
