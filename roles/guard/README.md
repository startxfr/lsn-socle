# guard

First step of every playbook of the collection: it refuses a variable of a role that the role does not declare as an option.

Extra variables (the environment file, `-e`, `EXTRA` of `make run`) beat every fact that a role sets. Before any role has run, a variable called
`openshift_install_on_path`, `tofu_plan_file` or `gitops_ns_squatted` can only come from outside, and giving one would skip a verification or make a
check pass. The role reads the options of each listed role from its `meta/argument_specs.yml` and refuses the other names (names only in the message).

```yaml
- ansible.builtin.include_role:
    name: startx.lasuite_socle.guard
  vars:
    guard_roles: [tofu, openshift_install]
```

Not covered: the options themselves (a person who passes `-e tofu_binary=...` chose it; `make run` refuses most of them in `EXTRA`), and a name that a
role sets after the start. See `scripts/refuse-env-keys.py` for the environment file.
