mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      arn        = "arn:aws:iam::123456789012:user/test-admin"
      account_id = "123456789012"
    }
  }
  mock_resource "aws_s3_bucket" {
    defaults = {
      id  = "test-private-state"
      arn = "arn:aws:s3:::test-private-state"
    }
  }
}

variables {
  administrator_arn = "arn:aws:iam::123456789012:user/test-admin"
}

run "private_versioned_bucket" {
  command = apply
  assert {
    condition = (
      !aws_s3_bucket.state.force_destroy &&
      aws_s3_bucket_public_access_block.state.block_public_acls &&
      aws_s3_bucket_public_access_block.state.ignore_public_acls &&
      aws_s3_bucket_public_access_block.state.block_public_policy &&
      aws_s3_bucket_public_access_block.state.restrict_public_buckets &&
      one(aws_s3_bucket_ownership_controls.state.rule).object_ownership == "BucketOwnerEnforced" &&
      one(one(aws_s3_bucket_server_side_encryption_configuration.state.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256" &&
      one(aws_s3_bucket_versioning.state.versioning_configuration).status == "Enabled"
    )
    error_message = "Require a private, versioned, owner-controlled SSE-S3 bucket."
  }
  assert {
    condition = (
      length(aws_s3_bucket_lifecycle_configuration.history.rule) == 1 &&
      alltrue([for r in aws_s3_bucket_lifecycle_configuration.history.rule :
        r.status == "Enabled" && one(r.filter).prefix == "state/" &&
        length(r.expiration) == 0 && one(r.noncurrent_version_expiration).noncurrent_days == 90
      ])
    )
    error_message = "Expire only superseded versions after 90 days."
  }
}

run "access_and_lock_safety" {
  command = apply
  assert {
    condition = (
      length(jsondecode(aws_s3_bucket_policy.state.policy).Statement) == 4 &&
      alltrue([for s in jsondecode(aws_s3_bucket_policy.state.policy).Statement :
        s.Effect == "Deny" && s.Principal == "*"
      ]) &&
      alltrue([for s in jsondecode(aws_s3_bucket_policy.state.policy).Statement :
        s.Action == "s3:*" && toset(s.Resource) == toset(["arn:aws:s3:::test-private-state", "arn:aws:s3:::test-private-state/*"])
        if contains(["RequireTLS", "RestrictStateAccess"], s.Sid)
      ]) &&
      one([for s in jsondecode(aws_s3_bucket_policy.state.policy).Statement : s if s.Sid == "RequireTLS"]).Condition.Bool["aws:SecureTransport"] == "false" &&
      one([for s in jsondecode(aws_s3_bucket_policy.state.policy).Statement : s if s.Sid == "RestrictStateAccess"]).Condition.ArnNotEquals["aws:PrincipalArn"] == var.administrator_arn &&
      one([for s in jsondecode(aws_s3_bucket_policy.state.policy).Statement : s if s.Sid == "ProtectBucket"]).Action == "s3:DeleteBucket" &&
      one([for s in jsondecode(aws_s3_bucket_policy.state.policy).Statement : s if s.Sid == "ProtectStateObjects"]).Resource == "arn:aws:s3:::test-private-state/state/*/terraform.tfstate" &&
      toset(one([for s in jsondecode(aws_s3_bucket_policy.state.policy).Statement : s if s.Sid == "ProtectStateObjects"]).Action) == toset(["s3:DeleteObject", "s3:DeleteObjectVersion"])
    )
    error_message = "Deny other callers, insecure transport and manual state deletion. Allow normal lock release."
  }
  assert {
    condition = (
      trimspace(output.backend_config) == trimspace(<<-HCL
        bucket              = "test-private-state"
        allowed_account_ids = ["123456789012"]
      HCL
      )
    )
    error_message = "The shared configuration must contain only the bucket and account guard."
  }
}

run "wrong_identity" {
  command = plan
  variables {
    administrator_arn = "arn:aws:iam::123456789012:user/other"
  }
  expect_failures = [data.aws_caller_identity.operator]
}

run "reject_non_user" {
  command = plan
  variables {
    administrator_arn = "arn:aws:iam::123456789012:role/publisher"
  }
  expect_failures = [var.administrator_arn]
}
