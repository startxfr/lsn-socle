# Changelog

All notable changes to the collection `startx.lasuite_socle`. The format follows
[Keep a Changelog](https://keepachangelog.com) and the versions [SemVer](https://semver.org);
it is written by hand until git-cliff is configured, with the first release.

## Unreleased

- Founding decisions (ADR-0001 to ADR-0005), WP-0001 and WP-0002.
- Collection metadata, offline checks (`make check`) and CI.
- Role `tofu` and playbook `tofu.yml`: init, plan to a saved file, apply of that plan only (bound to its SHA-256), outputs; offline test `make test-tofu`
  (plan, apply bound to the SHA-256, refusals, outputs without the sensitive ones).
- The role `tofu` writes the backend block; roots declare none.
- Module `state_bucket`, root `targets/state-bucket` and playbook `state_bucket.yml`: the
  OpenTofu state bucket of an environment, bootstrapped on a local state then migrated into itself.
