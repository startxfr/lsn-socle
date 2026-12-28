# Changelog

All notable changes to the collection `startx.lasuite_socle`. The format follows
[Keep a Changelog](https://keepachangelog.com) and the versions [SemVer](https://semver.org);
it is written by hand until git-cliff is configured, with the first release.

## Unreleased

- `check` (day2, lsn-security F8): **the Keycloak operator that OLM installed and what its pods run**, not the pin. The CSVs of `rhbk-operator`
  (on OKD `keycloak-operator`; copies excluded) must be `Succeeded` and at least `rhbk-operator.v26.6.10-opr.1` (on OKD
  `keycloak-operator.v26.8.3`), in each namespace that has one, and every container of each Keycloak pod there must run an image digest that a
  good CSV of its namespace lists. Only names, phases and digests are kept, under `no_log`. 21 judgement cases and the projection on fake
  objects in `make test-check`; replayed read-only on the lab (PASS, 2 pods; FAIL with a minimum of 26.6.11); 27 hand mutants killed.
- ADR-0010: the Red Hat Keycloak operator must start at `rhbk-operator.v26.6.10-opr.1` at least (user decision of 2026-12-21: a Critical update,
  CVE-2026-127227). `cluster-argocd` 21.3.502, the default of the role, still starts it at `v26.6.9-opr.2`: the default moves when the
  helm-repository publishes the chart with the new pin. The community Keycloak of the OKD path: 26.8.3 at least, 26.8.4 by digest to test
  before it becomes the pin. From 2026-12-28 the default root, chart `suite` 21.3.509, starts it at `v26.6.10-opr.1` (`cluster-rhbk` 21.3.418,
  channel `stable-v26.6`).
- `check`: the shape of a Keycloak CSV name ends with `\Z`, not `$` (a minimum with a last line break passed the input check); one case in
  `make test-check`.

- **The La Suite root moves to chart `suite`** (helm-repository, 2026-12-28; plan reviewed by lsn-main). The role `gitops` installs the root from
  `suite` 21.3.509 and the two passes from `cluster-argocd` 21.3.513 (`values-gitops.yaml`, renamed from `values-lasuite-gitops.yaml`).
  - The root `Application` carries `root.vars` (ten variables, all required: an empty one is refused by name before the render) instead of
    `application.vars`. The role and `verify_charts.py` refuse a root chart other than `suite`, so the tombstone of `cluster-argocd` never becomes a root.
  - `values-gitops.yaml` no longer holds the health checks of the `Suite` and the `SuitePlatform`: `verify_charts.py` reads them from
    `examples/argocd-health.yaml` of the verified `suite` archive (no other download) and pass 2 adds them, once each, or the step stops.
    `socle_gitops.argocd_values` can still override them (for example through `argocd.spec`): v0.12 list.
  - The final wait reads the `SuitePlatform` (`Available`, not `Degraded`) and every `Suite` of the Suite namespace (`Available` and `AppsReady`, not
    `Degraded`) itself, ignoring conditions of an older generation, instead of trusting the health that Argo CD computes. `suiteplatform.name` is
    required.
  - `apply` never replaces a live root of another chart: the move of an existing root is done by hand, with the automated sync off, a server dry run, a
    diff and a sync by hand (`docs/environment-file.md`, "Moving a root to chart suite").
  - The AppProject `lasuite` of `suite` has exact destinations: the exception for the pattern `lasuite-*` (round 7, accepted for v0.11) is removed.
  - The root comes from the index `/21`, but its 15 children read `stable`, five of them at the version of `suite`: that version and the child
    versions it renders must stay in `stable` (`argocd_pins` of the helm-repository, or a newer default), or the children fail closed.
  - Tests: `tests/gitops/suite.yml` (minutes, run by `make test-gitops` after `test.yml`) and the mutation suite `gsuite` with MSU1 to MSU17, MI7 and
    MH7 re-anchored; `tests/gitops/chart.yml` renders the root from the verified `suite` archive.

- Round 13: **`scripts/no-other-cluster.sh` spares a kept cluster made by the installer of OpenShift 4.16 or later.** The installer creates its
  instances, VPC, NAT gateway, Elastic IP and API load balancers through Cluster API, which tags them
  `sigs.k8s.io/cluster-api-provider-aws/cluster/<infrastructure id>`; the check read that suffix as a cluster name, so `--keep-cluster <name>` never
  matched it and the lab cluster was refused even when kept (it failed closed). The suffix is now an id, judged like `kubernetes.io/cluster/<id>`:
  the key written in lowercase and `<name>-<5 characters>`. Precheck cases with made-up ids: a kept 4.16+ set passes; another id counts; the name
  alone, a longer id, a shorter id and a key with capitals count. MP34, MP35 and MP50 re-anchored; MLC1 brings the old reading back.

- Round 13, B5: **`scripts/no-other-cluster.sh` runs `env` from `/usr/bin` or `/bin`, never from `PATH`.** `env` runs the check and its exit status
  is the verdict: an `env` planted in a directory of `PATH` that passes the rules printed a PASS of its own and exited 0. A precheck case plants one
  first on `PATH` and asserts it never runs (the stub `aws` of the tests reads its environment with `/usr/bin/env` for the same reason); two static
  pins and two mutants (MLE1, MLE2; MLE2 keeps the pinned lines and is caught by the planted `env` only).

- Round 13, C4 (lsn-security's ruling on MP20): `scripts/no-other-cluster.sh` is tested with `aws` answers of a wrong shape, each with a canary value
  that must not come out. Tags that are a string, or a list of strings, are refused (rc 2); an instance with no `Tags` key has no tags, as `tags_of`
  says, and passes. A state code of a load balancer that is not a string is the one shape that reaches the last guard: rc 2, its own message, no
  traceback. MP20 is now killed.

- Round 12, the should-fix items of lsn-security's OK on 4e51ca6 (S1 to S12), its MF3 ruling on 9e35fd2 and the nits, in one commit:
  - **The environment loops compare the origins whole, and a last check fails closed** (MF3). The second loop matched the word `environment` alone,
    which hid a first loop that left a variable out. The first loop takes the origin `environment`, the second `environment override` (lsn-security's
    forms), and a last check stops make when a variable of the environment with a plain name still has either origin. That check is stricter than the
    proposed one, which let a miss of the second loop under `make -e` through (accepted in design by lsn-security).
  - **Names** (S2): only a name of `A-Za-z0-9_` is evaluated; `clean:BUILD_DIR` of the environment no longer becomes a variable of the target clean, and
    a `$(...)` in a name of the environment no longer runs. Such names of the environment are left as they came (make passes them to the recipes
    untouched, the Makefile reads none, and a test holds that); typed on the command line they are refused. A `$(...)` in a NAME typed on the command
    line is expanded by make itself while it reads its arguments, when `SHELL` is set: a residual of make, stated in `docs/environment-file.md`.
  - **`PATH` and `SHELL` cannot be typed** on the command line or through `MAKEFLAGS` (S1 and a nit): make runs its `$(shell ...)` calls, the `PATH`
    check among them, with the `PATH` it started with.
  - **The walk of a path** (`chain_hits`): anything under `/proc` however it is spelled (S3), the written path judged whole and at each link (S4: a
    linked `~/.cache`), a prefix of 4096 bytes or more or a directory that cannot be searched is a refusal (S5); a second check on the real path
    (`real_hits`) for `PATH`, programs, interpreters, `ENV` and `KUBECONFIG_FILE`.
  - **Programs**: a `python` of a virtual environment is refused when its `pyvenv.cfg`, `lib/`, `lib64/` or the `home` of `pyvenv.cfg` is in a
    directory of lsn-socle (S6); an interpreter that is itself a script is followed, four levels at most, and `env` is taken only with a plain name
    (S7). `KUBECONFIG_FILE` is judged like `ENV` (S11). `scripts/no-other-cluster.sh` judges its `PATH`, `aws` and `python3` by the same rules (S12).
  - **Nits**: the answers of `scripts/path-check.sh` are compared whole, with its exit status; make runs only from the root of the tree; make -e no
    longer replaces `NAVIGATOR_TEST`, `GIT_CLIFF_KEPT`, `GIT_CLIFF_ARCHIVE` or `COLLECTION_TARBALL`; a working directory with a `:` is named. The texts
    that said an emptied `PLAIN_CHARS` turned the check off are corrected: a widened one did, and MT46 is now killed by that case (S8).
  - **Tests and mutants**: test-make 363 cases (TOOLS_BIN and PATH written with `./`, `//` or `x/..`; the `/proc` refusal pinned on its own message;
    positive controls for make and make -e; copies of the Makefile whose loops miss a variable stop make;
    no reference to a variable with another character in its name); the static run-path asserts follow the new lines and refuse a % pattern on an
    origin but `command%`, and findstring (a tripwire with known gaps); the read-only check of `scripts/no-other-cluster.sh` lets the file name
    `run-rules.sh` through and nothing else that looks like a verb; 348 mutants: 18 re-anchored, MPC1 now judges the last entry only, 24 new (MLN1 to
    MLN24; MLN21 and MLN23 drop the second check, real_hits, and are equivalent in effect: chain_hits walks every link physically). In the make group,
    a mutant that the last check of the environment stops in `make run-image` counts as KILLED.

- `examples/environment.yml.example`: the commented `chart_repo_url` shows the default, the repository of the line 21 (`/21`), not `stable`, which
  keeps only the two latest versions of each chart.

- The static test of the two loops refuses a loop on the origins by the pattern `environment%` in any spelling (spaces, `%environment%`), by a regular
  expression, and counts the two uses of `$(filter environment%,` by the image gate, so a third one shows (lsn-main and lsn-security on 9e35fd2).

- Round 11, the review of lsn-security on 31ef0b7 (not OK, two MUSTs), in one commit:
  - **The environment no longer beats the Makefile** (MUST-1). The loop of S2 made every variable of the environment `override`, like `make -e`: an
    exported `BUILD_DIR` was what `make clean` removed, `VERSION` replaced the version of `galaxy.yml`, and a `PLAIN_CHARS` that adds characters, `plain_rest=` or `_plain=`
    turned the check of `TOOLS_BIN` off (then `TOOLS_BIN='/x";id;"'` ran). A variable of the environment is now an ordinary plain variable: `:=` of
    the Makefile wins, `?=` keeps it; only `make -e` keeps `override`. The helpers of the checks and their answers are `override`.
  - **Every hop of a link is judged** (MUST-2), by `chain_hits` in `scripts/run-rules.sh`: a link inside a directory of lsn-socle belongs to the
    container, which could point it elsewhere once the end was judged. `PATH` entries, programs and the directories on their way (a `python` of a
    virtual environment reached through a linked directory read the `.pth` the container wrote), the interpreter of a `#!` line, `ENV` and `TOOLS_BIN`.
    The Makefile judges `PATH` with the same rules through `scripts/path-check.sh` (run by `/bin/sh`), which splits on `:` only (SHOULD-1: an entry
    with a space escaped the real-path half).
  - SHOULDs: a byte c2 that ends a line becomes `?` (SHOULD-2: two filtered streams joined a C1); an empty `RUN_PATH` is refused (SHOULD-3: `ee/pin.sh`
    took `./skopeo`); the status of the allow-list checker counts (SHOULD-4); `TOOLS_BIN` with a space, a tab or a line break at either end is refused
    (SHOULD-5); `PATH` is set to `RUN_PATH` in a subshell only (SHOULD-6).
  - Nits: no `PATH` entry under `/proc` and none with `~` or `%`; the interpreter of a `#!` line ends at a space or a tab only; the digits of a digest
    listed one by one; `mv -fT`; `timeout -k`; `TOOLS_BIN` not in a directory of lsn-socle; stale lines of the Makefile and the docs; the recipe of
    `test-make` runs `/bin/sh`.
  - Tests and mutants: test-make 315 cases; 23 mutants re-anchored, 26 new (MLK1-MLK4, MLP1, MX8, MX9, MT36b, MT42-MT56, MPC1-MPC3); MF1, MF3 and MT36
    move to the make group.
  - The make group of the mutants runs test-make in a new user and network namespace (`unshare --map-current-user --net`), checked before the
    first mutant, or not at all: MT10 sent the real navigator to the real podman of the host, which pulled the pinned image into the home of the test,
    and MT8 ran the real podman, skopeo and aws. That namespace cuts the network only: the Unix sockets reached by a path (the D-Bus of the user, the
    podman pause process) and the files of the host stay reachable, and the stubs cannot stand in place of the real tools without a mount namespace, so
    MT8 and MT10 are left out by name (lsn-main, 2026-12-25); a design where the real tools cannot be reached is in the backlog of v0.12. test-make
    removes its directory on EXIT, INT and TERM, read-only layers included.
  - The static test of the two loops refuses `$(filter environment%,$(origin`, not every `$(filter environment%,`: the image gate reads
    `ORIGIN_EE_IMAGE*` with that pattern on purpose, and the wider form failed test-gitops.

- Round 11, the review of lsn-security on 0d8efd8 (not OK), all in one head:
  - **The tools of the scripts come from `/usr/bin:/bin` only** (M1). `make-run.sh`, `navigator.sh` and `ee/pin.sh` keep the `PATH` of the caller apart,
    judge it with `/usr/bin/realpath`, and use it only to find the navigator, podman, the AWS CLI, `PYTHON`, skopeo and cosign. A `realpath` planted in a
    linked entry made `path_rules` accept a directory of lsn-socle before. The Makefile refuses such a `PATH` itself, by its text and its real path, before
    the first program it runs; it calls `/bin/sh` and `/usr/bin/sed` by their paths. Podman, the navigator and the AWS CLI still get the judged `PATH`.
  - **The output of the containers replaces every control character with `?`** (M2), the C1 controls of UTF-8 too, and never deletes one: deleting ESC in
    `c2 1b 9b` made a C1 CSI. The warning of the output root uses the same filter.
  - **The gate of another image has no I/O for the environment of make** (M3): a here-document that bash could not write (a big environment under
    `ulimit -f`, a full `/tmp`) left the gate open.
  - Every variable of the environment is plain text for make (S2: `TOOLS_BIN='$(shell …)'` ran at parse time, even under `make -n`), and `TOOLS_BIN` must be
    a plain absolute path. No file of `TMPDIR` in `ee/pin.sh` and in the changelog run (S1). `\Z` on the four allow-lists that ended with `$`, and a check
    that no other one does (S3). The tests see that nothing is made through a link before the walk (S4). The role tofu runs only its three roots, written
    exactly (S5). `make run` refuses an environment file in a directory of lsn-socle (S6). New residual lines (S7).
  - Nits: the engine is asked under a bound of 60 seconds; `program_rules` refuses a program that cannot be read and a relative interpreter; `navigator.sh
    versions` resolves no navigator and has no label option; a clear message for a toolbox or distrobox with keep-id; `ee/pin.sh` takes a digest of the
    exact shape, runs under `umask 077` and walks from the checked home; the count of the arguments of make keeps its last line break.
  - Tests and mutants: 33 MT mutants (MT1 to MT41, with gaps), MA14b, MZ3b; MA18 and MN8 move to the make group (MA18m, MN8m), where their cases now are.

- Round 11, the mutants of the run-path group (on 34accb9): **the cases of a refused `EE_IMAGE` now name the refusal of the
  shape**. They only looked for the word `EE_IMAGE`, which the refusal of an image that is not the pinned one also holds, so a shape
  check that let an image start with a dash (`--privileged`) still passed them: MK19 survived. Tests only; `make-run.sh` is unchanged.
- Round 11, the mutants of the make group (on 3f6c4b9): **`make run` kept the status of a navigator that failed**, as it says, only for a
  success. Under `set -e` the left side of the pipe of `run_filtered` ended at the failed command before it wrote the status, so `make run`
  returned 1 with an error about the missing status file (still a failure, never a success). The status is now taken with `||`, and the
  variables of `run_filtered` have names of their own (`navigator.sh` got its status through a shared `rc`: MD3 survived). New case: `make run`
  fails with the status of a navigator that failed with 7; mutants MD3b and MD3c. `test-make` bounds each run of the real navigator (180 s):
  MY1 and MW2 made it hang, and the harness could only say UNKNOWN.
- Round 11 of the lsn-security review (S1, N1, N2, and the uid map). **The engine is asked, not only the caller**: `make run`, `make test-*` and
  `ee-check` run only when `podman info`, under the same empty environment plus list that the navigator gives podman, says exactly `true` for
  rootless (an error, no answer or another word is a no). **Root is refused by mapping your uid**, whatever it is, through `/proc/self/uid_map`: a
  host uid of 0, a uid outside the map or a map that cannot be read is a no; the root of a rootless container, where the tests run, maps to you
  and passes. Both rules are in `scripts/run-rules.sh`. The residual of the runner mount names the whole `/etc/ssh/` directory. The engine check of
  `make test-make` refuses the mounts spelled `--volume`, `--mount` or `-v=`. Mutants MU1 to MU9, MS1 to MS5.
- Round 10 of the lsn-security review, the low items and the review of reviewer B (on 5cabf67: L-a to L-j, B-1 to B-9). **One file of rules,
  `scripts/run-rules.sh`,** sourced by `make-run.sh`, `navigator.sh` and `ee/pin.sh`: HOME (yours, not a link, only you can write it, a plain real path,
  not inside a directory of lsn-socle), the variables of the terminal, PATH (no entry is, or resolves into, a directory of lsn-socle), and the programs
  that run on the host (the navigator, python3, the AWS CLI, skopeo, cosign: refused when their path, their real path or the interpreter of their `#!`
  line is in a directory of lsn-socle; what runs is the path that was judged). The state directory and the tools directory are judged with their
  parents before anything is made or changed (a link in the middle was followed). **What a container prints is filtered** (control characters other
  than line breaks and tabs are removed) and it reads nothing of the terminal; `ee-check` runs its versions without network. The images of `test-*` and
  `ee-check` reach `scripts/navigator.sh` through the environment, never pasted into a recipe. The image gate reads the environment of make without a
  pipeline. The role `tofu` takes the cluster name rule of openshift-install for the target `aws-ipi`; every `is match` of the roles ends with `\Z`
  (a value ending in a line break matched `$`). The pin of git-cliff cannot be replaced from the environment or the command line; `ee/pin.sh` copies
  cosign into the checked tools directory, never under `TMPDIR`. Docs: what the test images can read from the tree, the troubleshooting command
  without network, the umask 002 refusals. `make test-make` has 179 cases (`ee/pin.sh` offline with stubs among them); mutants ML, MO, MX, MZ, MD, MG3
  to MG5, MI1, MY1, MY2, MR1, MR2.
- Round 10 of the lsn-security review, sixth pass (on dc9743a: H1, F2, M1, M2, L1, L3, L4, F4 to F7 and the rest of the list). **The navigator
  runs from an empty directory, never from the tree**: ansible_runner mounts the current directory read-write into the container (and the directory of a
  playbook given by a host path), so every `make run` and `make test-*` gave the container `release.mk`, `ee/pin.sh`, the `Makefile`, `.git` and the
  `.terraform` of the host to rewrite. `make run` now runs it from an empty directory of the run, and the directory of the run (the file of extra
  variables, the answer of the checker, the empty user base, the `HOME` of the navigator) moves from the cache root to `~/.local/state/lsn-socle`, which no
  run mounts: the container of a run in progress could rewrite them for the next run. The targets `test-*` and `ee-check` go through the new
  `scripts/navigator.sh` (an empty directory, `env -i`, a private empty `HOME`, the log in `~/.local/state/lsn-socle`, the tree **read-only** at
  `/lsn-socle-tree`, a fake AWS directory made by the script); `make test-make` checks the argument vector given to podman by the real navigator for
  `make run`, `test-*` and `ee-aws-profile`. **The five directories of `make run` are exact** (a subdirectory could be swapped for a link by a running
  container), their parents up to the home must be yours and not writable by others, and a `HOME` inside a directory of lsn-socle is refused. The shape of a
  Git directory includes a `commondir`; the check of the variable named in the refusal of another image uses `grep -E` (a sed BRE with `\|` is GNU only).
  `ee/pin.sh` runs cosign from a private copy checked just before; the playbook `aws_ipi` judges the cluster name (2 to 19 characters, no double dash)
  before its tofu steps. Docs: the residuals of what a container writes (the kubeconfig, a `.git` in the output root), a release from a fresh clone, the
  installer of the cache never run on the host, the log path, the name rule. Mutants: MP51, MM9 and MK16 back with cases, MA8 to MA19, MM8b, MB4w, MQ1 to
  MQ11. `scripts/navigator.sh` judges like `make-run.sh` (lsn-main review: N1 to N3): a tree or a home with a character outside `A-Za-z0-9._/-`
  (a `:` or a `,` would reach `--eev`), a `HOME` inside the tree (before anything is made under it), and `PATH` (printable, at most 4000 characters,
  absolute entries only). The walks from a place up to the home (in `make-run.sh` and `navigator.sh`) also stop at `/` and refuse a walk that did not end
  at the home: unreachable while the exact check holds, but without it the walk looped forever on `dirname /` (MA1, MA3 and MA9 went UNKNOWN on the
  timeout of the harness). Mutant MA20.
- Round 10 of the lsn-security review, fifth pass (on 23ece67: A-F1 to A-F9, B-1 to B-4, C). **The directories of `make run` have one place each** (user decision of 2026-12-20, given to
  lsn-main: fixed paths):
  `OUTPUT_ROOT` is `~/.local/share/lsn-socle` or under it, `CACHE_ROOT` is `~/.cache/lsn-socle` or under it, `AWS_DIR` is `~/.config/lsn/aws`,
  `SECRETS_DIR` is `~/.config/lsn/secrets`, `AWS_SSO_CACHE` is `~/.aws/sso/cache` (the defaults; `XDG_CACHE_HOME` no longer moves the cache): every list
  of directories to refuse missed one from which the host runs code (`~/go/bin`, a virtual environment holding the navigator). The deny-lists it replaces
  are gone (the directories of the system, the hidden directories of the home, the home of the account). The real path is judged as a value before
  anything is created; a bare repository whose `HEAD` is a dangling link is seen; the search for repositories below a mount is bounded to 60 seconds; the
  log of the navigator is written to `~/.local/state/lsn-socle`, outside every mount; the refusal of another image names the variable to unset. **The tools
  of a release** (`git-cliff`, `cosign`) move to `~/.local/share/lsn-socle-tools`, never mounted (they were under the output root and the cache root,
  mounted read-write), and the archive of `git-cliff` is checked against its SHA-512 before every use and run from a private directory. The role
  `openshift_install` takes a cluster name of 2 to 19 characters (tests: 1, 19, 20 characters and a double dash). `make test-make` (104 cases) adds the
  argument rules in a clean environment, and shows that `ee-aws-profile` (used by `ee-check`) keeps its temporary AWS directory: it does not go through
  `make run`.

- Round 10 of the lsn-security review, fourth pass (on 470d038: B-1, B-2, C-1, B-3, B-4/C-2, B-5, B-7, C-3, A-F1 and nits). `make run`: under the home
  (`HOME` and the home of the account), a mount is allowed only on a path without a hidden directory (not `~/bin`) or on the dedicated directories of
  lsn-socle (`~/.local/share/lsn-socle*`, `~/.cache/lsn-socle*`, `~/.config/lsn/<directory>`, `~/.aws/sso/cache`): a deny-list missed
  `~/.local/lib/python3.X/site-packages`, `~/.config/git`, `~/.cargo/bin` and more. A Git repository is found by the shape of its files (a `.git`, or
  `HEAD` with `objects/` and `refs/`, or a name ending in `.git`) above a mount and down four levels below it, whatever `GIT_*` says. `SECRETS_DIR`, like
  the others, is mounted by the real path that was judged, checked again as a value. Another image needs `MAKEFLAGS`, `GNUMAKEFLAGS` and `MAKEFILES` out of
  the environment of make, and an assignment counts only when the argument before it is not an option. The script runs under `umask 077`; an output root
  in a Git work tree exits 2. The precheck spares a kept id only when it is written as the installer writes it and no `lsn-socle` tag of another value
  sits beside it; the role `openshift_install` takes a cluster name of 19 characters at most, without a double dash, like the precheck.

- Round 10 of the lsn-security review, third pass (on 468c51c: A3b, A8-A10, C8-C10, M1, S1, S2 and nits). The precheck cleans `PATH` with builtins
  before it runs any program (a `./grep`, `./tr` or `./wc` of the current directory ran), keeps a cluster name of 19 characters at most and without a
  double dash (the installer cuts names at 21 characters before its suffix, `generateInfraID` of openshift/installer release-4.22: a longer name could not be
  told from another cluster), gives `aws` no instance metadata or `/etc/boto.cfg` and no standard input, refuses a `=` in the path of `env`, `aws` or
  `python3`, names no cluster but the ones of this repository, masks a profile that holds a number, compares the Name without case, counts
  `eks:eks-cluster-name` and `elbv2.k8s.aws/cluster`, and refuses two VPCs of the kept cluster. `make run` refuses a mounted directory above the working
  tree, inside a `.git`, in a Git work tree or holding a repository (a `.git/hooks` mounted read-write would run on the host what the container writes),
  and a hidden directory right under the home, `~/bin`, `~/.local/bin` and the start-up settings of `~/.config`; it mounts the real path that was judged;
  its check of the command line of make compares whole arguments that are assignments (not the value of `-o`, not a line of a value with line breaks).
  `make run-image` prints the RUN_* values given to the script. `make test-make` (97 cases at that pass) covers one word from `MAKEFLAGS` and the other typed, both ways,
  the values of `-o` and a value with line breaks, `RUN_*` of the environment with and without `make -e`, runs with `SHELL=/bin/sh`, checks the refusal
  message, has a stub `ansible-navigator` first on `PATH`, and fails in CI when it cannot run `make run`.

- Round 10 of the lsn-security review, second pass (on 73f9b48: P1-P5, A1-A7, B1-B8, C1-C7). The precheck `scripts/no-other-cluster.sh` is rewritten to fail
  closed: a value with a line break or a leading dash is refused before it is used, no value is pasted into a program or split into words (a line break in
  `AWS_CONFIG_FILE` ran a program, a region ran a `sed` command in the dry run), `aws` and `python3` are found on the absolute entries of `PATH` only, an item
  without the keys the judgement needs, tags under another key, a second description of one load balancer or any key with next or marker give exit 2; a
  cluster being destroyed counts; the marks of EKS, eksctl, Cluster API, ROSA and the cloud provider count, tag keys without case or blanks; the cluster
  kept is matched by its installer ids and by the marks whose value is its name, and two installs of its name refuse; no tag value is printed (the
  first segment of a name was, until the third pass). `make run`: `HOME` and the five mounted
  directories are written plainly (no `//`, `.` or `..`, no `/` at the end) and judged by `realpath`; a mounted directory that exists must be yours and not
  writable by others, and is never the working tree or a directory of the system; the probe that looks for PyYAML runs with `-I`; the last line of the checker is read
  without a line break; the account is judged as one line; a profile cannot start with a dash. Another image than the pinned one runs only when both words
  are typed on the command line of the `make` that runs the script (read from `/proc`): `MAKEFLAGS`, `GNUMAKEFLAGS` and `MAKEFILES` gave them. A typed name
  in `MAKE%` or `.%` is refused. `make test-make` runs `make run` end to end with a stub navigator and is part of `make check` and CI. The mutation harness
  refuses an unknown mutant name, reads the last recap and the last failing task, does not count a mutant that breaks the Makefile, and takes a mutant of
  several edits.

- Round 10 of the lsn-security review (interim NOT OK on 0041d9f: N1 to N7, should-fix and nits). `make run`: no start of Python reads the user site of `HOME`
  (a `HOME` that holds one ran code in the checker: N2): `-s` where PyYAML is still found, otherwise an empty user base of the run, `HOME` must be a directory of yours that neither the group nor everyone can write, and PyYAML must come from the
  system or from `PYTHON` (not `pip install --user`); the navigator starts only with the file the checker wrote. The image (N3): `EE_IMAGE` and
  `LSN_SOCLE_EE_IMAGE_OVERRIDE` from the command line only, their origins read before the Makefile makes every typed value plain text (`EE_IMAGE` on the command line
  was never seen), `EE_PUBLISHED` always read from `ansible-navigator.yml` (one of the environment was run); `make run-image` prints the choice and
  `make test-make` tests it on the host with the real make. Values are judged in the C locale and `PATH` by its length and its bytes, not a pattern (N4). Mounts:
  a directory of the system is refused (S1), and the checks run before anything is created or made private, and again after (S8). The credential check on the
  host runs with the profile of the lab only, refuses credentials or an endpoint set in the shell, and no longer prints the account number. The mutation harness
  (N5) runs each suite once unmutated first (the baseline must pass), counts a mutant killed only when a task with a fatal line fails and names it, exits 1 when a mutant is
  not killed (UNKNOWN included) and 2 on an error, a failing baseline or no mutant, and has a suite `make` for the Makefile; the three mutants whose text was gone are updated, and the ones of this round are added. The precheck
  `scripts/no-other-cluster.sh` fails closed (its own entry below). The other should-fix items of the round are task T12 of WP-0002 (v0.12).

- `tests/mutation/`: the mutation harness of the run path and of the role, now in the repository (`run.py`, the mutants in `mutants.py`, a README). A mutant removes
  one protection on a copy of the tree and a test must fail. `tests/gitops/run-path.yml` carries a tag per part (`normalise`, `makerun`, `precheck`, `static`, `guard`,
  `apply`) and `tests/gitops/run-path-driver.yml` runs it alone, so a mutant of one script runs in minutes, on the whole driver only if it survives. Run the mutants of
  the protections a change adds or alters, before a security review, not on every commit.

- `scripts/no-other-cluster.sh`: the first step of every cluster run (user condition of 2026-12-19: no other cluster may run at the same time). A person runs
  it with an AWS profile; it only reads (`describe-*` of EC2, ELBv2 and ELB). Round 10 of lsn-security: it **fails closed**. `AWS_PROFILE` is required and
  passed as `--profile`, `aws` runs with an empty environment (an `AWS_ENDPOINT_URL` of the shell is not used), an answer that is not the expected list, a
  truncated answer (`NextToken`, `NextMarker`), a failed call or any error is exit 2, never a `PASS`. Another cluster is any resource with a
  `kubernetes.io/cluster/*` tag key, the `lsn-socle` tag key or a `lsnsocle-` Name, load balancers judged by their tags, and any VPC but the default one;
  only the cluster named by `--keep-cluster` is spared, by its exact name. The output is filtered to `[a-z0-9-]` with suffixes, numbers, identifiers and
  addresses masked, and names the region, the profile and the cluster kept. Tests with a stub `aws`; documented in the first-run guide, B1.

- Round 8 of the lsn-security review (round 9 of the work, on top of the 21.3.502 commit: 2 must-fix, 5 should-fix, nits). `make run`: the **real path of
  `KUBECONFIG_FILE`** is checked again after the links are resolved (the typed path was, the target was not: a link to a file in a directory named `{{ ... }}` or with
  a line break reopened MF12 and let a line of the checker's answer become a flag), in a directory that only you can write, and `make-run.sh` reads the checker's answer
  as a protocol (`FLAG --check`, `FLAG --diff`, one `KUBECONFIG /abs/path`, nothing else). `AWS_PROFILE`, `AWS_REGION`, `AWS_DEFAULT_REGION` and the other variables that
  the navigator is given are validated in every mode (the navigator writes them as lines of podman's env-file: `AWS_REGION=$'x\nANSIBLE_COLLECTIONS_PATH=...'` put a
  variable of Ansible back into the container); `PATH` keeps its absolute entries; `XDG_*`, `PYTHONUSERBASE`, `XDG_RUNTIME_DIR` and the bus are derived from the checked home, no longer taken
  from the shell (a planted containers.conf, a planted user base); the checker runs under `env -i`. A mount that is the home directory, above it, or in `.ssh` or `.gnupg`
  is refused; `EE_IMAGE` is taken from the command line only and another image than the pinned one needs `LSN_SOCLE_EE_IMAGE_OVERRIDE=yes`. Make: every variable of the command line is
  made plain text (`TOFU='$(shell ...)'` ran; 7 names ran with the previous Makefile, none now), the claim is narrowed in the docs. Rendering judge: a merge key is refused.
  Docs: the stale defaults, the playbook headers and role messages name `STEP`, `SHA` and `EXTRA`, the `lasuite-*` residual is in the role README, and WP-0002 has the task for the
  exact list (T11).

- `gitops`: **cluster-argocd 21.3.502 is the default** (2026-12-18). It carries E1c: each Application of the La Suite root is frozen whole by the chart (only
  `application.vars` and the order are free) and `s3Endpoint` is a required variable (https, a DNS name of at least three labels, no path, query or fragment, no
  local or cluster name). The role derives it from the object storage that it provisions (`socle_suite_s3` in the region of `socle_aws`); `socle_gitops.s3_endpoint`
  is for a store that it does not provision, passes the same rule, and when the buckets are provisioned here and the two differ the run stops. The AppProject
  `lasuite` of 21.3.502 is the one of 21.3.477 (one role for `system:cluster-admins`, the destination pattern `lasuite-*`): the residual noted in ADR-0007 holds.
  The default `chart_repo_url` is now the repository of the line 21, `https://sx-helm-repository-prod.s3.eu-west-3.amazonaws.com/21`, not `stable`: since 2026-12-17
  `stable` keeps only the two latest versions of each chart and dropped 21.3.477, `/21` never loses a version and holds the `.tgz` and the `.prov` of each
  (the signature is checked with the pinned key on that URL). `make test-gitops-chart` passes on the real 21.3.502.

- Round 7 of the lsn-security review (a9e6d3f..; two must-fix, nine should-fix, nits). `make run`: the navigator runs under `env -i` with a short list (`PATH`, `LANG`,
  `LC_ALL`, `LC_CTYPE`, `TERM`, `XDG_*` for podman, `PYTHONUSERBASE`, `AWS_PROFILE`, `AWS_REGION`, `AWS_DEFAULT_REGION`) and `ANSIBLE_NAVIGATOR_CONFIG` of the tree: the
  navigator forwarded every `ANSIBLE_*` of the shell into the container (a `ANSIBLE_COLLECTIONS_PATH` replaced the collection and the guard, `ANSIBLE_NAVIGATOR_CONTAINER_OPTIONS=--privileged`
  was applied; a stub podman showed it), and the runner mounted `~/.ssh` (its `HOME` is now an empty directory of the run, `SSH_AUTH_SOCK` is not passed). The run refuses an
  `ansible.cfg` in the working directory. Make: every variable a person may give is made plain text at the top of the Makefile (14 of 20 variables ran a typed `$(shell ...)`
  before, none now; checked on the host with make, not in the image, which has no make); `CACHE_ROOT` follows `XDG_CACHE_HOME`. `make-run.sh`: a value with a second line is refused;
  the checker runs with `python -E` (`-I` also drops `/usr/local/.../site-packages`, where PyYAML is in the image). `normalise-run.py`: `socle_step`, `socle_kubeconfig` and `tofu_apply_sha256` cannot be given in the file or in `EXTRA`;
  `KUBECONFIG_FILE` must be an existing file (its real path is used; a directory, `~` or a missing path is refused); a YAML tag that cannot read its scalar is a refusal
  without the value; the file is read with a bound; a key counts as a node; several documents give exit 1; keys that start with `__ansible`, and format and private-use
  characters, are refused; messages name a line, never a key or a value; the output file is never overwritten. `gitops`: the namespace `lasuite-*` is accepted only in the
  AppProject named `lasuite` (residual, user decision of 2026-12-17: it covers every `lasuite-<x>`, stated in ADR-0007); the judge of the operation allows `syncStrategy` only as
  `{}`, `apply: {}` or `hook: {}` (a `hook.force` forced the sync), the `syncOptions` of an operation must be among the ones of the root, and `status.operationState.syncResult`
  is judged; the rendering judge refuses a key given twice; a destination without a namespace gets a clear refusal. Docs: the stale 21.3.474 defaults, the playbook headers.

- Round 6 of the lsn-security review (85805c9..96a5a7b; MF12 to MF15 and the rest). **Breaking** for `make run`: **Ansible no longer gets your environment file.**
  `scripts/normalise-run.py` parses it (no YAML tag, anchor, alias, template, `#jinja2` header, control character, NaN or number beyond 2^53; `socle_*` keys only) and
  writes the one file of extra variables that Ansible gets, as strict JSON in a fresh directory of the cache root; `scripts/make-run.sh` builds the command from
  validated words (`STEP`, `SHA`, paths, `EXTRA`: `--check`, `--diff` and `-e KEY=VALUE` from a strict character class), so no text of the person is ever pasted
  into a shell line; `make` exports it raw as `RUN_*`. The options of the roles (`tofu_*`, `openshift_install_*`) are no longer accepted in the file: the
  confirmations (`tofu_unlock_id`, `tofu_unlock_confirm`, `openshift_install_confirm_destroy`) go in `EXTRA`, the plan in `SHA=`. The guard takes no input and
  judges every role of the collection through the lookup plugin `role_options` (its prefixes and options come from `roles/*/meta/argument_specs.yml`); the
  playbooks no longer advertise `ansible-playbook -e`: only `make run` is checked. `gitops`: **cluster-argocd 21.3.477 is the default** (its AppProject role is for
  `system:cluster-admins` only; the 21.3.474 role also gave the project to a group called `admin` and is refused), the AppProject destination `lasuite-*` is the
  only pattern accepted, and only in an AppProject; `apply` copies 35 values once before anything is checked or rendered; the judgement of the operation in flight
  covers prune, `Replace=true`, force and `status.operationState`; the rendering judge checks types (`items`, `destinations`, `spec`). `tofu` errors: separators
  `_` and `/` in accounts, 16 digits, long hex ids, lower-case zone ids, a key id after a letter.

- Round 5 of the lsn-security review (a022395..85805c9, five must-fix). **Breaking** for the environment file and `EXTRA`: `make run` refuses a key that is not
  `socle_*` or one of eleven documented options of `tofu` and `openshift_install`, and any Jinja template (`{{`, `{%`, `{#`) in a key or a value
  (`scripts/refuse-env-keys.py`; a file with several documents or a `!vault` tag gives exit 2); the new role `guard` runs first in every playbook and refuses a variable
  `<role>_*` that is not an option of the role (so `openshift_install_on_path`, `tofu_plan_file`, `gitops_ns_squatted`... cannot be given); the playbooks include
  their role with `include_role`. The rights of the controller, `gitops_reserved_names` and `gitops_root_vars` are no longer options of `gitops`. `apply`
  copies the values that the checks and the writes share once and judges the inputs again on the copies. The platform label is added with the marker by the
  patch held to the uid, not at the creation. The rendering of the root: any object with `items` other than a v1 List is refused, `apiVersion` and name are
  required, an AppProject may not carry `sourceNamespaces` or `destinationServiceAccounts`, and its only accepted role is the reviewed one, an Application must be in the Argo CD namespace; an
  operation in flight is accepted only with its revision equal to the chart version and no other override. `tofu` errors: more identifier shapes. `check`: the
  checksum of the script is held at run time. `make ee-build` tries up to three times (a name server that does not answer fails a step). The committed render
  output of `tests/gitops/out` is removed and `tests/*/out/` is ignored.

- Round 4 of the lsn-security review (edf9966..f923386, six must-fix). Role `gitops`: a variable that holds a verdict or an input of the checks
  (`gitops_ns_squatted`, `gitops_rb_foreign`, `gitops_destinations_open`, `gitops_child_destinations`, `gitops_ns_created`, ...) given as an extra
  variable or from an environment file is refused at the start of `apply`, and `make run` refuses an environment file with a key outside `socle_*`
  (`scripts/refuse-env-keys.py` of that round, replaced by `scripts/normalise-run.py` in round 6); a destination that is a pattern (`*`, `kube-*`, `openshift-?`) is refused before the prefix rule;
  a name that was absent at the first check is created WITHOUT the marker, the answer must be `method: create` with a uid, and the marker is added by a
  JSON patch that tests that uid on the server, so it can never land on an object that someone else made (checks 2 and 3 compare the uid too); the root may
  render only Applications and AppProjects (a List is unwrapped, an ApplicationSet is refused) and each Application must be in an AppProject that the root
  renders, never `default`; the read-back compares annotations, owner references and an operation that overrides the source; the way out for a namespace
  of an earlier release is only the migration (the read-then-annotate option was removed). Role `tofu`: every identifier shape is redacted, resource ids
  before account numbers. Role `check`: the script runs only if its sha256 is the reviewed one (version 7). Role `openshift_install`: the installer
  directory is closed before the run too. The guard against outputs inside a Git work tree now also refuses a parent that holds a `.git`.

- Role `gitops` (lsn-security, second review of 2026-12-14): the effect check of the role bindings judges exact names (a User `system:serviceaccount:<ns>:<name>` as
  that service account; a Group only the admin groups and `system:serviceaccounts:<its own namespace>`; a service account only of its namespace, `openshift-*`,
  `kube-*` and `lasuite-operator`; every other `system:*` refused). The checks right after the creation and right before the root fail closed (every namespace
  exists, is Active and carries the marker; one that did not exist at the start has no requester, and one that existed is the same object by its uid). The AppProject is replaced and read back like the root, and the live root is compared with the rendered one (repository, chart, version, files,
  project, destination, prune, vars). The destinations of the child Applications of the verified root must be covered, else nothing is applied. Lists given as a
  string are refused. A `tofu` failure prints only its `Error:` lines, with ARNs, account numbers and encoded messages removed.
- Role `check` (lsn-security): the Applications are projected to names and states in one task under `no_log` before anything loops over them (a loop label does not
  hide `item` with `-v`); the secret-name check treats a missing Application API as a check that could not run; script version 7 (a credential-shaped map key is a
  finding and is not printed; env name/value pairs and `basicAuth`).
- Role `openshift_install` (lsn-main, 2026-12-14): `install-config.yaml.kept` no longer holds the pull secret (it is redacted), and the whole installer directory,
  its log included, is made readable by the user only after an install and a destroy.
- **Breaking** (role `gitops`, lsn-security, helm E1 v6 and v7). Read before the first `apply` on a cluster that an earlier release set up.
  - `socle_gitops.root_values` is removed and refused if set: it overrode every checked var, and the chart declares exactly the vars that the role sets
    from `socle_gitops.*` (E1 v7 refuses any other key). `socle_gitops.operator_namespace` is gone too: `lsn-operator` runs in the fixed `lasuite-operator`
    (user decision of 2026-12-13). The root Application carries `application.vars` and nothing else in its `valuesObject`, and no `helm.parameters`.
  - The root Application is **replaced**, not merge-patched (a merge keeps old keys), and `apply` reads it back and fails if it holds anything
    but `application.vars`. A root of an earlier release that holds more than that is not replaced while it prunes (a dropped key changes what
    the chart renders, and a pruned child with its finalizer cascades to the Suite): run the first `apply` after the upgrade with
    `socle_gitops.root_prune: false`, read what Argo CD shows as OutOfSync, then run it again without it.
  - **No adoption of a namespace** (user decision of 2026-12-14). On a cluster that an earlier release set up, the namespaces were made by the chart
    (requester `project`) and carry no marker: `apply` refuses them, and `socle_gitops.namespaces_adopted` does not exist (refused if set). Nothing
    reads a namespace and annotates it by hand (a reading cannot see the tokens that TokenRequest issues): the operator namespaces are deleted and
    created again by `apply`; the data namespaces are backed up (CloudNativePG backups and the S3 buckets), deleted, created again by `apply`, restored
    and the restore checked. Designed offline, not tested on a cluster
    ([docs/environment-file.md](docs/environment-file.md#namespaces-of-an-earlier-release)). An upgrade of such a cluster is a migration, not a rerun.
  - The variables that the namespace checks keep between their steps (`gitops_ns_*`) are refused when they come from an environment file or `-e`.
- Role `gitops` (lsn-security, helm E1 v7): `apply` creates as the administrator, before any wait and any Secret, every namespace that Argo CD
  will manage (platform, Suite, `lasuite-operator`, the namespaces of the cluster-wide operators of the root, those of `socle_gitops.secrets`),
  marked with `lsn-socle.startx.fr/created-by`, and refuses one that another user made (`openshift.io/requester` not empty and not in
  `socle_gitops.namespace_admins`, default `kube:admin` and `system:admin`; `project` only with the marker) and a role binding for a subject that is not
  an administrator or the platform. The check runs before the creation, right after it, and again right before the root Application.
  `make test-gitops-chart` fails when the root deploys into a namespace that these checks do not cover.
- Role `gitops` (lsn-security, helm E1 v6): `s3_endpoint`, `cnpg_source` and the namespaces are checked as the chart checks them, on their final value
  and with the end of the string anchored; every value of `application.vars` is limited to `A-Za-z0-9._:/-`; the scalars of the root Application and of its
  AppProject are written as JSON and checked, so a crafted value cannot add a key (`sources:`) to the manifest. Environment files are trusted operator
  files: they are templated and given the highest precedence, so keep them out of shared hands.
- Role `check` (lsn-security, 2026-12-13): at scope `day2`, no Argo CD Application of any namespace may carry a secret-like name in its Helm parameters, values,
  `valuesObject`, plugin env or jsonnet variables (`FAIL`; names only, never a value; the Applications stay in memory). `files/app-secret-names.py` is
  lsn-security's script, run with `-E -P` because `-I` hides the packages of the execution environment (`-P` needs Python 3.11 or later; the image has 3.14). Its sha256 is pinned in `make test-check`: version 5 `a133c29f…ea3d`, version 6 `43c06b9b…945b2`, and now version 7 `1ade4b8a…adc7` (a name/value pair such as `env: [{name: DB_PASSWORD, value: …}]` is judged under its name, `basicAuth` and `htpasswd` are secret names, a file path and a switch are not secrets). Version 5 also finds a user name or a password in any URL, kustomize, secret-like values that are not names, and a value with the shape of an AWS key id, a GitHub token or a private key under any name.
- Role `gitops` (helm E1 v6): `socle_gitops.cnpg_source` must be `certified-operators` or `community-operators`; `platform_namespace` and `suite_namespace`
  must differ, start with `lasuite-` and not be the Argo CD namespace. Refused before the render, with tests.
- Role `tofu`: `apply` prints the summary line of tofu (`Apply complete! Resources: N added, N changed, N destroyed.`, counts only), which the
  playbook output did not show; `make test-tofu` checks it.
- Role `gitops` (helm E1 v5): `socle_gitops.s3_endpoint` must be `https://` with a host name (no IP address, credentials or path); the role refuses anything else
  before the chart sees it, and `make test-gitops` checks three refusals. `docs/environment-file.md` says that the keys of `root_values` must be declared by
  `cluster-argocd`. The refusal does not print the value (it may hold a password); a test asserts that.
- Role `gitops`: both Helm passes install the archive that was verified (`chart_ref` is that file, no repository URL), so a chart uploaded
  again between the verification and the install cannot get in; `make test-gitops` fails if an install task names a repository, and
  `make test-gitops-chart` renders the chart unpacked from the verified archive instead of pulling its own copy.
- Role `gitops` (ADR-0009, lsn-security R2): `apply` verifies the provenance of every chart before anything is applied. The chart of the two
  passes, the root and each chart the root renders are pulled with `helm pull --verify` against a keyring that holds the one
  pinned "Startx DevTeam" key (shipped in the role, fingerprint pinned), and any failure stops the step; the verified archive is the one
  unpacked. `make test-gitops-chart` runs the same code on the published charts and checks three refusals.
- Role `openshift_install` (lsn-security): the install-config requires IMDSv2 on every node (`metadataService.authentication: Required`
  on the control plane and the workers; `socle_openshift.imds_authentication: Optional` brings back the installer default, which lets a pod
  read the credentials of its node by IMDSv1). `Required` alone does not promise that a pod is blocked: it only requires a token. What
  keeps a pod away from the node credentials is a hop limit of 1; with 2 or more a pod still gets a token. The hop limit is not an
  install-config field: it is read on the first cluster (`aws ec2 describe-instances`, MetadataOptions, the `imds-read` phase of
  the run script), and a value above 1 needs an AdminNetworkPolicy or a MachineSet change. A cluster installed before this
  change keeps IMDSv1 until it is rebuilt.
- Role `gitops`: default `cluster-argocd` 21.3.474 (helm-repository, 2026-12-13): its root installs `lsn-operator` v0.10.0 (the
  catalog `@sha256:5154782b…` is pinned by digest) and the Suite release 2027.1.0-alpha.12, `cluster-lasuite` 21.3.474 inside. A cluster set up with 21.3.471 goes from
  v0.8.1 to v0.10.0 in one OLM step (a skip, proven by the OLM job of lsn-operator only, not on a cluster of ours). Since 21.3.471
  (2026-12-12) the chart labels the three La Suite namespaces `argocd.argoproj.io/managed-by` (the role passes `argocdNamespace`)
  and renders the SCC `lsn-opensearch` as the API stores it (sorted `volumes`, `userNamespaceLevel`), the two fixes asked after the
  first real run. `make test-gitops-chart` is strict: no object is left uncovered, the labels are there, the SCC is stored-equal;
  it fails on 21.3.467.
- Execution environment (ADR-0006, lsn-security E1): `make run` mounts only `~/.config/lsn/aws/` (the lab profile: `config`, and
  `credentials` for static keys) and `~/.aws/sso/cache/`, read-only, never the whole `~/.aws`; it stops with instructions when the lab
  `config` is missing. **Create `~/.config/lsn/aws/` before the next `make run`** (first-run guide). `make ee-check` proves the mounts.
- Role `openshift_install`: the installer of an OpenShift version outside the execution environment is downloaded only after
  the inline signature of the mirror's `sha256sum.txt.gpg` is verified against the Red Hat release key 2 (shipped in the role,
  fingerprint pinned) and its signed text is the downloaded list; tested offline on the real list of 4.22.24, on a changed text and
  on another fingerprint (lsn-security R6).
- Security review of 2026-12-12 (lsn-security): the WARN of an Application OutOfSync after a successful sync names the objects that
  differ (`gitops` and `check`); `teardown_check` asks EC2 only about the types seen lagging (`vpc-endpoint`), any other EC2
  resource the tagging index lists stays a leftover; the workflows pin every action by commit SHA and the gitleaks tarball by
  SHA-256, with Dependabot for the SHAs; ADR-0009 records the chart source as the trust anchor.
- Compact cluster and OKD (ADR-0010, proposed): `check` expects the nodes of the shape (fewer is a FAIL, more a WARN) and counts only
  the nodes that accept pods; `gitops` refuses `apply` on OKD (its day 2 needs the OKD variants of the charts) instead of
  waiting 30 minutes for a CSV; `install` records the installer's version and release image in `installer-version.txt`.
- Role `teardown_check`: an EC2 resource that the tagging index still lists but that EC2 no longer knows (`describe-tags`)
  is not a leftover; the detail names it. Found at the first teardown: a deleted VPC endpoint stayed listed for hours.
- Role `gitops` (ADR-0009, proposed): the rights Argo CD needs for La Suite, by kind, applied before the root
  (ClusterRole and binding `lsn-socle-argocd-lasuite` for CRDs, validating webhook configurations, SCCs and
  SuitePlatforms; a Role for `tuneds`); the root gets `argocdNamespace` for the label `argocd.argoproj.io/managed-by` of
  the La Suite namespaces. `make test-gitops-chart` renders every child chart and fails on an object nothing covers.
- Roles `gitops` and `check`: an Application is done when it is `Healthy` and `Synced`, or `OutOfSync` after a last
  sync that `Succeeded` (a field the API server changes, such as the SCC `lsn-opensearch`): a WARN with the list, no
  longer a failure. `Healthy` alone is not enough (an Application whose sync failed can show it). On a timeout, `gitops`
  prints the sync, health and last operation of each Application not done. Troubleshooting: how to start a new sync that
  keeps the Application's syncOptions.
- Role `openshift_install`: `destroy-cluster` keeps `metadata.json` next to the outputs *before* the destroy (a successful
  destroy removes it, so the step failed after destroying the cluster) and then sets the installer directory aside;
  `make test-openshift-install` destroys with a fake installer. The rescue of a failed install no longer stops on a
  missing `metadata.json`.
- Role `gitops`: default `cluster-argocd` 21.3.467, whose root installs `lsn-operator` v0.8.1 (security fix).
- Role `gitops`: default `cluster-argocd` 21.3.440, whose root installs `lsn-operator` v0.8.0 (`cluster-lasuite` 21.3.439).
- Role `gitops` on the published charts (tag 21.3.438): default `cluster-argocd` 21.3.438; both passes install
  `values-lasuite-gitops.yaml` (the chart's defaults rendered another OperatorGroup, a ConsolePlugin and the Namespace
  `openshift-gitops`); pass 2 takes over the operator's `ArgoCD` with the Helm ownership, never one of another release;
  `make test-gitops-chart` renders both passes and the root with the pinned chart.
- Founding decisions (ADR-0001 to ADR-0005), WP-0001 and WP-0002.
- Collection metadata, offline checks (`make check`) and CI.
- Role `tofu` and playbook `tofu.yml`: init, plan to a saved file, apply of that plan only (bound to its SHA-256), outputs; offline test `make test-tofu`
  (plan, apply bound to the SHA-256, refusals, outputs without the sensitive ones).
- The role `tofu` writes the backend block; roots declare none.
- Module `state_bucket`, root `targets/state-bucket` and playbook `state_bucket.yml`: the
  OpenTofu state bucket of an environment, bootstrapped on a local state then migrated into itself.
- Target `aws-ipi` (WP-0001 T4, not run yet): modules `dns_zone` and `suite_s3`, roots `dns-zone` and
  `aws-ipi`, role `openshift_install`, playbooks `dns_zone.yml` and `aws_ipi.yml`, offline test
  `make test-openshift-install`.
- Execution environment (ADR-0006): `execution-environment.yml` (UBI 10 minimal, Python 3.14,
  ansible-core 2.22, the collection, `kubernetes.core`, pinned OpenTofu, `oc`, `openshift-install`,
  AWS CLI), `ansible-navigator.yml`, `make ee-build`, `ee-check`, `run`; the role tests run in the EE;
  workflow `Execution environment` (build, tests, publication from `devel` to Quay).
- Role `gitops` (ADR-0007, against placeholders): Argo CD from `cluster-argocd`, the Secrets it must not
  carry from local `KEY=VALUE` files, an AppProject and a root Application on a pinned helm-repository
  chart, waits for the Applications and the SuitePlatform; steps `gitops-render` and `gitops` of
  `aws_ipi.yml`, playbook `gitops.yml`; helm 3.22.2 in the EE; offline test `make test-gitops`.
- Role `gitops`: two passes of `cluster-argocd` (the GitOps operator pinned to `gitops-1.22` /
  `v1.22.6`, Automatic, in `openshift-gitops-operator`, no infra nodeSelector; then the `ArgoCD`
  instance), adoption of an existing GitOps Subscription, `SuitePlatform` waited for cluster-scoped,
  root Application on `cluster-argocd` with `values-aoa-lasuite.yaml`, the S3 release index of helm-repository.
- Role `gitops`: pass 2 from `values-lasuite-gitops.yaml` of the pulled chart, the six `application.vars`
  of the root, the AppProject `lsn-socle-root` for the root only, the platform namespace labelled
  `lasuite.startx.fr/platform`.
- Role `check` (WP-0001 T6): read-only checks of the cluster (version, cluster operators, nodes,
  capacity, default StorageClass, router domain, catalogs) and of day 2 (user workload monitoring, the
  SCC `lsn-opensearch`, the CRDs and the version each serves, the Argo CD Applications, the
  SuitePlatform); steps `check-cluster` and `check` of `aws_ipi.yml`, playbook `check.yml`,
  `make run KUBECONFIG_FILE=`, offline test `make test-check`.
- Role `check`: creates the report directory; counts only the Applications of the projects `lasuite`
  and `lsn-socle-root`. First read-only run against the STARTX lab.
- Role `gitops`: AppProject `lsn-socle-root` narrowed to Application and AppProject in
  `openshift-gitops`; optional root vars `s3Endpoint`, `s3Region`, `bucketPrefix`; chart version
  default 21.3.430 (planned).
- OKD (WP-0002 T1, T2): `socle_openshift.distribution: okd` in `openshift_install`, the installer from
  the okd-project release with its signed checksums verified against the pinned OKD release key,
  `gnupg2` in the EE; `check` expects only `community-operators` on OKD.
- Sizing per shape in `openshift_install` (single node, compact, standard); role `lb_test`, the throwaway
  port 25 test through the AWS NLB (steps `port25-*` of `aws_ipi.yml`), offline test `make test-lb`.
- The published execution environment is pinned by digest in `ansible-navigator.yml` (`make ee-pull`,
  `make run`); `make ee-build` and the tests use the image built from the tree (`EE_LOCAL`).
- DNS zone: the delegation in a parent zone of the same account, found by name (`socle_dns.parent_zone`),
  one NS record and nothing else there; offline `tofu test` with a mocked provider (`make tofu-test`, in CI).
- The lab sub-zone is `lsnsocle.startx.fr` (user decision, WP-0001).
- `openshift_install`: when `install` or `destroy` fails, the end of the installer log is printed without
  any line that could hold a secret (at most 30 lines); offline test with a fake log.
- Role `teardown_check` and step `teardown-check` of `aws_ipi.yml`: read-only, nothing of the cluster
  left (both tags, its DNS records), the environment zone and its delegation intact; offline test.
- Fix `openshift_install`: the checksum of the installer was never found in `sha256sum.txt`, and the installer
  of the execution environment was never recognised, because a regex with a backslash in a folded YAML
  block reached Jinja doubled. Both are now plain comparisons, tested offline (real OKD checksums, the
  installer of the image).
- `openshift_install`: after a successful destroy, the installer directory is set aside as
  `installer.destroyed-<date>` (logs kept) so that the same name can be installed again; `metadata.json` is kept
  next to the outputs after a failed install and a destroy, for `teardown-check`.
- Role `tofu`: actions `state-list` (read-only) and `unlock` (a stale lock, only with its ID typed twice); steps
  `tofu-state-list` and `tofu-unlock` of `aws_ipi.yml`, `state-list` and `unlock` of `state_bucket.yml` and `dns_zone.yml`.
- `make ee-pin` (`ee/pin.sh`): proposes the digest of the published `devel` image as the pin, names its
  `devel-<sha12>` tag, prints the diff; never commits.
