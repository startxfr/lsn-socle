# The external S3 of the suite on AWS (from lsn-startx-context environments/openshift/s3, ADR-0005):
# one private bucket per app, encrypted, TLS 1.2 only, CORS (PUT) where browsers upload,
# and one IAM user per set with a policy on its buckets. No access key: the person creates it
# (aws iam create-access-key) and keeps it in ~/.config/lsn/secrets/, so no secret reaches the state.

locals {
  buckets = merge([
    for set_name, set in var.sets : {
      for app in set.apps : "${set_name}/${app}" => {
        set  = set_name
        app  = app
        name = "${set.bucket_prefix}-${app}"
        cors = contains(var.cors_apps, app) ? set.cors_origins : []
      }
    }
  ]...)
}

resource "aws_s3_bucket" "app" {
  for_each = local.buckets

  bucket        = each.value.name
  force_destroy = var.force_destroy
}

resource "aws_s3_bucket_ownership_controls" "app" {
  for_each = local.buckets
  bucket   = aws_s3_bucket.app[each.key].id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "app" {
  for_each = local.buckets
  bucket   = aws_s3_bucket.app[each.key].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "app" {
  for_each = local.buckets
  bucket   = aws_s3_bucket.app[each.key].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "app" {
  for_each = local.buckets
  bucket   = aws_s3_bucket.app[each.key].id

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"

    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }

  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_version_days
    }
  }
}

resource "aws_s3_bucket_cors_configuration" "app" {
  for_each = { for k, b in local.buckets : k => b if length(b.cors) > 0 }
  bucket   = aws_s3_bucket.app[each.key].id

  cors_rule {
    id              = "browser-uploads-from-the-apps"
    allowed_origins = each.value.cors
    allowed_methods = ["PUT"]
    allowed_headers = ["*"]
    expose_headers  = ["ETag"]
    max_age_seconds = 3000
  }
}

data "aws_iam_policy_document" "bucket" {
  for_each = local.buckets

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.app[each.key].arn, "${aws_s3_bucket.app[each.key].arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  statement {
    sid       = "DenyOldTls"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.app[each.key].arn, "${aws_s3_bucket.app[each.key].arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "NumericLessThan"
      variable = "s3:TlsVersion"
      values   = ["1.2"]
    }
  }
}

resource "aws_s3_bucket_policy" "app" {
  for_each = local.buckets
  bucket   = aws_s3_bucket.app[each.key].id
  policy   = data.aws_iam_policy_document.bucket[each.key].json

  depends_on = [aws_s3_bucket_public_access_block.app]
}

resource "aws_iam_user" "set" {
  for_each = var.sets

  name          = "${var.name_prefix}-${each.key}-s3"
  force_destroy = var.force_destroy
}

data "aws_iam_policy_document" "set" {
  for_each = var.sets

  statement {
    sid = "ListTheBuckets"
    actions = [
      "s3:ListBucket",
      "s3:GetBucketLocation",
      "s3:ListBucketMultipartUploads",
      "s3:GetBucketCORS",
    ]
    resources = [for app in each.value.apps : aws_s3_bucket.app["${each.key}/${app}"].arn]
  }

  statement {
    sid = "ObjectsOfTheBuckets"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
    ]
    resources = [for app in each.value.apps : "${aws_s3_bucket.app["${each.key}/${app}"].arn}/*"]
  }
}

resource "aws_iam_user_policy" "set" {
  for_each = var.sets

  name   = "${var.name_prefix}-${each.key}-s3-access"
  user   = aws_iam_user.set[each.key].name
  policy = data.aws_iam_policy_document.set[each.key].json
}
