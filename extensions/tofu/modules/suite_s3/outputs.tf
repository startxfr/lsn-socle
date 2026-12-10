output "buckets" {
  description = "Bucket name per set and app, for example buckets[\"suite\"][\"drive\"]."
  value = {
    for set_name, set in var.sets : set_name => {
      for app in set.apps : app => aws_s3_bucket.app["${set_name}/${app}"].id
    }
  }
}

output "iam_users" {
  description = "IAM user per set. Its access key is created by the person, outside OpenTofu."
  value       = { for k, u in aws_iam_user.set : k => u.name }
}
