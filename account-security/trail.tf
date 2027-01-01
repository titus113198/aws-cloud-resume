# EventBridge needs a logging trail for ConsoleLogin. Keep audit logs separate
# from the website. Reuse this first management trail for future audit work.
locals {
  trail_name = "greeneteck-management"
  trail_arn  = "arn:aws:cloudtrail:us-east-1:${var.account_id}:trail/${local.trail_name}"
}

resource "aws_s3_bucket" "audit" {
  bucket_prefix = "greeneteck-audit-"
  force_destroy = false
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "audit" {
  bucket                  = aws_s3_bucket.audit.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "delivery" {
  bucket = aws_s3_bucket.audit.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "CheckBucket"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:GetBucketAcl"
        Resource  = aws_s3_bucket.audit.arn
        Condition = { StringEquals = { "aws:SourceArn" = local.trail_arn } }
      },
      {
        Sid       = "WriteAccountLogs"
        Effect    = "Allow"
        Principal = { Service = "cloudtrail.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.audit.arn}/AWSLogs/${var.account_id}/*"
        Condition = {
          StringEquals = {
            "aws:SourceArn" = local.trail_arn
            "s3:x-amz-acl"  = "bucket-owner-full-control"
          }
        }
      }
    ]
  })
  depends_on = [aws_s3_bucket_public_access_block.audit]
}

resource "aws_cloudtrail" "management" {
  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.audit.id
  enable_logging                = true
  enable_log_file_validation    = true
  include_global_service_events = true
  is_multi_region_trail         = true

  event_selector {
    include_management_events = true
    read_write_type           = "All"
  }
  depends_on = [aws_s3_bucket_policy.delivery]
}

# Limit expiry to this account's trail and its signed integrity digests.
# The dedicated audit bucket is unversioned. This never targets site files.
resource "aws_s3_bucket_lifecycle_configuration" "retention" {
  bucket = aws_s3_bucket.audit.id

  dynamic "rule" {
    for_each = toset(["CloudTrail", "CloudTrail-Digest"])
    content {
      id     = "expire-${rule.value}-365-days"
      status = "Enabled"
      filter {
        prefix = "AWSLogs/${var.account_id}/${rule.value}/"
      }
      expiration {
        days = 365
      }
    }
  }

  depends_on = [aws_s3_bucket_policy.delivery]
}
