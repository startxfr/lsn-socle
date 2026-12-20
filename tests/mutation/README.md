# Mutation tests of the run path and of the gitops role

A test that never fails proves nothing. For each protection that a security review asked for, `mutants.py` holds a **mutant**: one edit that removes or
widens that protection (for example `[ -d "$d" ]` replaced by `true`). `run.py` applies it to a copy of the tree, runs the tests on the copy, and reports:

| Verdict | Meaning |
|---|---|
| `KILLED` | a test task failed (its name is printed), on tests that pass on the unmutated tree: the protection is held by a test |
| `SURVIVED` | every test passed: add a case, or write down why the protection needs none |
| `UNKNOWN` | no recap, or a failure that is not a test task (time out, busy machine, the navigator did not start): rerun it, it counts for nothing |
| `SKIP` | the old text is no longer in the file: the mutant is out of date, update it |
| `ERROR` | the harness itself failed on this mutant |

Before any mutant, each suite it needs runs once on an unmutated copy, the **baseline**, and must end with `failed=0`; if it does not, no mutant of that
suite is judged and the harness exits 2. It exits 0 only when at least one mutant ran and every one is `KILLED`. A mutant is killed by the first test
task that fails (the last one before the recap, so a rescued failure earlier in the play is not credited); which task that must be is not yet checked
per mutant (a follow-up). A name given on the command line that matches no mutant exits 2. A mutant may make several edits at once (a tuple of old and
new texts), for a protection that is held twice. A mutant of the Makefile that breaks the Makefile itself counts as UNKNOWN.

It works offline, in the execution environment (`make ee-build` first), and touches the tree only through the copies.

```sh
python3 tests/mutation/run.py --list                   # the mutants and the suite that must kill each
python3 tests/mutation/run.py MK18 MP3                 # some of them (a name, or its first word)
python3 tests/mutation/run.py --group precheck         # one suite: precheck (minutes), runpath, full (about two hours each)
nice python3 tests/mutation/run.py                    # all of them, one at a time (on a shared machine, keep --jobs 1)
```

## When to run it

Not on every change. Run the mutants **of the protections that a change adds or alters**, before the code goes to a security review, and give the verdicts
in the report. Run all of them only for a new review round of the run path. The documentation, the examples and the changes that touch no protection need
none. A mutant that is killed stays killed until the code it edits changes.

## How the tests are cut

`tests/gitops/run-path.yml` is one file of about 1 300 lines; its top-level tasks carry a tag, and `tests/gitops/run-path-driver.yml` runs it alone:

| Tag | Part | Mutants of |
|---|---|---|
| `normalise` | `scripts/normalise-run.py`: what it accepts and refuses | `normalise-run.py` |
| `makerun` | `scripts/make-run.sh` with a stub in place of the navigator | `make-run.sh`, the Makefile |
| `precheck` | `scripts/no-other-cluster.sh` with a stub in place of `aws` | `no-other-cluster.sh` |
| `static` | the text of the Makefile and of the scripts | the three above |
| `guard` | the guard of the playbooks | the guard |
| `apply` | the refusals of the `apply` step | the role |

```sh
ansible-navigator run tests/gitops/run-path-driver.yml --eei localhost/lsn-socle-ee:dev --tags precheck \
  --eev "$PWD:/usr/share/ansible/collections/ansible_collections/startx/lasuite_socle:ro"
```

A mutant of the run path runs first on the tags of its file (`TAGS` in `mutants.py`: a few minutes); only if it survives there does it run on the whole
driver (about 20 minutes). A mutant of the role (`full`) needs `tests/gitops/test.yml`, the whole play. `make test-gitops` still runs everything.

## Adding a mutant

Add a line to `MUTANTS`: the name (`M` + letter + number + what it breaks), the file, the exact old text, the new text, how many times the old text
occurs, and the suite. Run it **on a tree where the test it needs is already written**: a mutant that survives means the test is missing, so write
the case, and run the mutant again until it is killed.
