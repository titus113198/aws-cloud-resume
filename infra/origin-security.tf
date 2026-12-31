variable "adopt_existing_controls" {
  type        = bool
  default     = true
  nullable    = false
  description = "Adopt the live S3 settings and legacy URL. Only offline tests start without these resources."
}

# These settings predate Terraform. Adopt in place, without re-creating the bucket.
import {
  for_each = var.adopt_existing_controls ? ["tg-resume-challenge"] : []
  to       = aws_s3_bucket_policy.website
  id       = each.value
}

import {
  for_each = var.adopt_existing_controls ? ["tg-resume-challenge"] : []
  to       = aws_s3_bucket_public_access_block.website
  id       = each.value
}

resource "aws_s3_bucket_policy" "website" {
  bucket = aws_s3_bucket.website.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowCloudFrontServicePrincipal"
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource = [
        "${aws_s3_bucket.website.arn}/index.html",
        "${aws_s3_bucket.website.arn}/releases/*"
      ]
      Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.website.arn } }
    }]
  })

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "website" {
  bucket                  = aws_s3_bucket.website.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true

  # Serialize writes to the S3 control plane. Replace the public policy first.
  depends_on = [aws_s3_bucket_policy.website]

  lifecycle {
    prevent_destroy = true
  }
}
