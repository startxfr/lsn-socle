# guard

First step of every playbook of the collection: it refuses a variable of a role that the role does not declare as an option.

Extra variables (the file of `make run`, `-e`) beat every fact that a role sets. Before any role has run, a variable called `openshift_install_on_path`,
`tofu_plan_file` or `gitops_ns_squatted` can only come from outside, and giving one would skip a verification or make a check pass. The role takes **no
variable and no input**: it asks the lookup plugin `startx.lasuite_socle.role_options` for the options and the prefixes of **every role of the collection**
(read from `roles/*/meta/argument_specs.yml`), and refuses any variable that starts with the prefix of a role without being one of its options, and any
variable called `guard_*` (the guard has no option; this is what stops `-e guard_foreign=[]`). The names only are in the message.

```yaml
- ansible.builtin.include_role:
    name: startx.lasuite_socle.guard
```

Not covered, and said: a template inside a `socle_*` value (reading it here would render it), the names `ansible_*` (the implicit localhost sets some itself), and
an option of a role given on purpose. `make run` is the checked path: `scripts/normalise-run.py` writes the one file of extra variables itself, and
`scripts/make-run.sh` builds the command. A direct `ansible-playbook -e` gets this guard and nothing else.
