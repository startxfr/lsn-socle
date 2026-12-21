# -*- coding: utf-8 -*-
# Copyright (c) STARTX. MIT licence.
"""Lookup plugin role_options: the options of every role of the collection, read from roles/*/meta/argument_specs.yml (lsn-security, round 6, MF13).

The role guard judges the variables that come from outside against this list. It takes no argument and no path: it reads the roles of its own collection,
next to its own file, so that nothing a person gives can name another place, and a new role is covered without an edit. It fails closed: a role without a
readable argument spec, or a spec that holds no options, is an error, never an empty list.
"""
from __future__ import annotations

DOCUMENTATION = r"""
name: role_options
author: STARTX (@startxfr)
short_description: The options of every role of the collection, and the prefix of each role
description:
  - Returns the names of the options of every role of this collection (the keys of C(argument_specs.main.options)), and, with C(prefixes=true), the prefix
    C(<role>_) of each role instead. Takes no term.
options:
  prefixes:
    description: Return the prefixes C(<role>_) of the roles instead of the options.
    type: bool
    default: false
"""

RETURN = r"""
_raw:
  description: The sorted names.
  type: list
  elements: str
"""

import os

import yaml
from ansible.errors import AnsibleLookupError
from ansible.plugins.lookup import LookupBase


class LookupModule(LookupBase):
    def run(self, terms, variables=None, **kwargs):
        if terms:
            raise AnsibleLookupError('role_options takes no term')
        self.set_options(var_options=variables, direct=kwargs)
        roles_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), 'roles')
        names, prefixes = set(), set()
        try:
            roles = sorted(entry for entry in os.listdir(roles_dir) if os.path.isdir(os.path.join(roles_dir, entry)))
        except OSError as error:
            raise AnsibleLookupError('role_options: the roles of the collection cannot be listed') from error
        if not roles:
            raise AnsibleLookupError('role_options: the collection holds no role')
        for role in roles:
            if role == 'guard':
                continue  # the guard has no option: any variable guard_* is refused as it is
            path = os.path.join(roles_dir, role, 'meta', 'argument_specs.yml')
            try:
                with open(path, encoding='utf-8') as handle:
                    spec = yaml.safe_load(handle)
                options = spec['argument_specs']['main']['options']
            except (OSError, yaml.YAMLError, KeyError, TypeError) as error:
                raise AnsibleLookupError(f'role_options: the role {role} has no readable argument spec with options') from error
            if not isinstance(options, dict) or not options:
                raise AnsibleLookupError(f'role_options: the role {role} declares no options')
            prefixes.add(f'{role}_')
            names.update(str(option) for option in options)
        return sorted(prefixes) if self.get_option('prefixes') else sorted(names)
