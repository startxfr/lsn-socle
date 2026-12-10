# lsn-socle

STARTX infrastructure layer for La Suite numérique: provisions an OpenShift or managed
Kubernetes cluster with the prerequisites of `lsn-operator`. The repository is the Ansible
collection `startx.lasuite_socle`, with OpenTofu under `extensions/tofu/`.

- Workspace rules come from `../lsn-startx-context/CLAUDE.md`. This is a STARTX project
  (not a fork) listed in `../lsn-startx-context/repos.tsv` (context ADR-0016, ADR-0024): same
  `devel` model as the forks, without upstream.
- Branches (context ADR-0019): `devel` is the single working branch, checked out here;
  `main` and `devel` are the only branches on `origin`, and `main` stays the GitHub
  default branch. Never commit on `main`, never push `main` or `devel` by hand; the
  guard hook refuses it. Work goes through the scripts in `../lsn-startx-context/scripts/`,
  with the repository name `socle`:
  1. `lsn-push.sh socle --local -m "docs(adr): ..." -- <paths>`: commit on `devel`
     (Conventional Commits, signed, no sign-off). Name only your own files, never `-a`:
     several sessions may share this checkout.
  2. `lsn-push.sh socle`: push `devel`, once the change is reviewed (lsn-main reviews every
     commit; send it the hashes).
  3. `lsn-promote.sh socle`: fast-forward `main` to `devel` and push it; done by lsn-main
     or when the user asks.
  A feature branch is optional, for an experiment: `lsn-branch.sh socle <type>/<slug>`,
  kept local, then `lsn-merge.sh socle <type>/<slug>`. `lsn-status.sh socle` and
  `lsn-sync.sh socle` show and update the state.
- Push, merge and promote only after review or when the user asks.
- English everywhere. Commits: Conventional Commits (`feat(aws): ...`, `docs(adr): ...`),
  signed with `-S` (`commit.gpgsign` is not set; the scripts pass it). A gitleaks
  pre-commit hook scans every commit (context ADR-0018): never bypass it, never use
  `--no-verify`. `.gitleaks.toml` is a copy of the workspace one: change it there first,
  through lsn-main.
- Decisions about this project go in `docs/adr/` (MADR, `ADR-NNNN-kebab-title.md`, index in
  `docs/adr/README.md`); planned work in `docs/wp/`. Read ADR-0002 to ADR-0005 before adding
  code. Changes to lsn-startx-context (pointer ADR-0024, WP-0010 roadmap, WP-0012, the
  `environments/openshift` baseline, cross-repo rules) are proposed to lsn-main, not
  committed from here.
- Who runs what (ADR-0004):
  - never handle cloud credentials, pull secrets, tokens or kubeconfig contents; inputs are
    files in `~/.config/lsn/secrets/` passed by path, outputs go outside every Git repository;
  - never run anything that calls a cloud API or creates cloud resources (`aws`, `tofu plan`,
    `tofu apply`, `openshift-install`): the user runs them;
  - run only offline checks (`tofu fmt`, `tofu validate` without a backend, `ansible-lint`,
    `ansible-test sanity`); every script gets a safe `--help` and a `--dry-run`;
  - STARTX lab: `KUBECONFIG=~/.kube/lsnsno.kubeconfig` only, never `~/.kube/config`;
    destructive cluster actions go to lsn-main and the user.
