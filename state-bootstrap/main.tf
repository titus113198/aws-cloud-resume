# This root owns the bucket and stays local. Back up its state separately.
terraform {
  required_version = ">= 1.10.0, < 2.0.0"
  backend "local" {}
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 5.48.0"
    }
  }
}

variable "administrator_arn" {
  description = "Approved IAM user ARN, supplied privately. Must match the active caller."
  type        = string
  nullable    = false
  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:user/[A-Za-z0-9+=,.@_-]+$", var.administrator_arn))
    error_message = "Supply the exact IAM user ARN of the dedicated administrator."
  }
}

locals {
  account_id = try(split(":", var.administrator_arn)[4], "")
}

provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [local.account_id]
}

data "aws_caller_identity" "operator" {
  lifecycle {
    postcondition {
      condition     = self.arn == var.administrator_arn
      error_message = "Stop. The active caller is not the approved state administrator."
    }
  }
}

resource "aws_s3_bucket" "state" {
  bucket_prefix = "greeneteck-tfstate-"
  force_destroy = false
  depends_on    = [data.aws_caller_identity.operator]

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "history" {
  bucket     = aws_s3_bucket.state.id
  depends_on = [aws_s3_bucket_versioning.state]

  # Includes old lock versions. Never expire current state or an active lock.
  rule {
    id     = "expire-superseded-state-after-90-days"
    status = "Enabled"
    filter {
      prefix = "state/"
    }
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

# No grants. The administrator's existing IAM permissions authorize access.
resource "aws_s3_bucket_policy" "state" {
  bucket     = aws_s3_bucket.state.id
  depends_on = [aws_s3_bucket_public_access_block.state]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "RequireTLS"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Sid       = "RestrictStateAccess"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.state.arn, "${aws_s3_bucket.state.arn}/*"]
        Condition = { ArnNotEquals = { "aws:PrincipalArn" = var.administrator_arn } }
      },
      {
        Sid       = "ProtectBucket"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:DeleteBucket"
        Resource  = aws_s3_bucket.state.arn
      },
      {
        Sid       = "ProtectStateObjects"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["s3:DeleteObject", "s3:DeleteObjectVersion"]
        Resource  = "${aws_s3_bucket.state.arn}/state/*/terraform.tfstate"
      }
    ]
  })
}

output "bucket_name" {
  sensitive = true
  value     = aws_s3_bucket.state.id
}

# Only the destination and account guard go into the private partial config.
# Both roots keep their own key in the reviewed backend template.
output "backend_config" {
  sensitive = true
  value     = <<-HCL
    bucket              = ${jsonencode(aws_s3_bucket.state.id)}
    allowed_account_ids = ${jsonencode([local.account_id])}
  HCL
}
