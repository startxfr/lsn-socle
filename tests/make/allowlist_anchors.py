"""Every allow-list of match or search in the roles and playbooks ends with \\Z, not $ (lsn-security, round 11, S3).

In Python, which Jinja uses, $ also matches before a last line break, so a value that ends with one passes a pattern that ends with $. Prints the
places that end with $ and are not a named exception; prints nothing when there is none. Run from the root of the repository (tests/make/test-make.sh).
"""
import pathlib
import re

# a filter form (select, reject, selectattr, rejectattr with 'match' or 'search') or a test form (is match, is search, is not ...)
FORM = re.compile(r"(?:\b(?:select|reject|selectattr|rejectattr)\((?:'[^']*',\s*)?['\"](?:match|search)['\"]\s*,"
                  r"|\bis\s+(?:not\s+)?(?:match|search)\()")
# a pattern whose last literal ends with $ right before the closing parenthesis
DOLLAR_END = re.compile(r"\$['\"]\s*\)")
# the named exceptions: a deny list (a line break there only adds a refusal), and searches of the lines of a file and of DNS records, where none arrives
ALLOWED = (
    ('roles/gitops/tasks/operation_judge.yml', "(?i)^(Replace|Force)=true$'"),
    ('roles/openshift_install/tasks/checksum.yml', "regex_escape) ~ '$'"),
    ('roles/teardown_check/tasks/evaluate.yml', "regex_escape ~ '$'"),
)


def main():
    paths = sorted(pathlib.Path('roles').rglob('*.yml')) + sorted(pathlib.Path('playbooks').rglob('*.yml'))
    for path in paths:
        for number, line in enumerate(path.read_text().splitlines(), 1):
            if FORM.search(line) and DOLLAR_END.search(line):
                if not any(str(path) == name and text in line for name, text in ALLOWED):
                    print(f'{path}:{number}')


if __name__ == '__main__':
    main()
