# Samples of describe output

One file per EC2 type of `teardown_check_ec2_describe`, in the shape of the response of its `aws ec2 describe-*` call (the AWS CLI
output with `--output json`, before `--query`). Ids are anonymised, the account is `000000000000`, the IP is a documentation
address. **They were written from the response shape that the API documents, not recorded from a run**: replace a file by a
real recording (ids anonymised) when you have one. `test_queries.py` runs every query of the map on its sample.
