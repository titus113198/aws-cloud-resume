mock_provider "aws" {
  mock_resource "aws_s3_bucket" {
    defaults = { id = "example-logs", arn = "arn:aws:s3:::example-logs" }
  }
  mock_resource "aws_cloudwatch_event_rule" {
    defaults = { arn = "arn:aws:events:us-east-1:123456789012:rule/greeneteck-root-signin" }
  }
  mock_resource "aws_sns_topic" {
    defaults = { arn = "arn:aws:sns:us-east-1:123456789012:greeneteck-root-signin" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/greeneteck-root-signin-us-east-1" }
  }
}

variables {
  account_id = "123456789012"
  contact    = { name = "Test Contact", title = "Test", email = "test@example.invalid", phone = "+12025550123" }
}

run "account" {
  providers = {
    aws        = aws
    aws.ohio   = aws
    aws.oregon = aws
  }
  command = apply
  assert {
    condition = (
      aws_account_alternate_contact.security.alternate_contact_type == "SECURITY" &&
      aws_cloudtrail.management.is_multi_region_trail &&
      aws_cloudtrail.management.include_global_service_events &&
      aws_cloudtrail.management.enable_log_file_validation &&
      aws_cloudtrail.management.enable_logging &&
      one(aws_cloudtrail.management.event_selector).include_management_events &&
      one(aws_cloudtrail.management.event_selector).read_write_type == "All" &&
      aws_s3_bucket_public_access_block.audit.restrict_public_buckets &&
      aws_s3_bucket_public_access_block.audit.block_public_policy &&
      aws_s3_bucket_public_access_block.audit.ignore_public_acls &&
      aws_s3_bucket_public_access_block.audit.block_public_acls &&
      !aws_s3_bucket.audit.force_destroy &&
      alltrue([for s in jsondecode(aws_s3_bucket_policy.delivery.policy).Statement :
        s.Principal.Service == "cloudtrail.amazonaws.com" && s.Condition.StringEquals["aws:SourceArn"] == local.trail_arn
      ])
    )
    error_message = "The security contact and a private, validated global management trail are required."
  }
}

run "retention" {
  providers = {
    aws        = aws
    aws.ohio   = aws
    aws.oregon = aws
  }
  command = apply
  assert {
    condition = (
      aws_s3_bucket_lifecycle_configuration.retention.bucket == aws_s3_bucket.audit.id &&
      length(aws_s3_bucket_lifecycle_configuration.retention.rule) == 2 &&
      toset([for r in aws_s3_bucket_lifecycle_configuration.retention.rule : one(r.filter).prefix]) ==
      toset(["AWSLogs/123456789012/CloudTrail/", "AWSLogs/123456789012/CloudTrail-Digest/"]) &&
      alltrue([for r in aws_s3_bucket_lifecycle_configuration.retention.rule :
        r.status == "Enabled" && one(r.expiration).days == 365
      ])
    )
    error_message = "Expire only this account's CloudTrail logs and digests after 365 days."
  }
}

run "invalid_contact" {
  command = plan
  providers = {
    aws        = aws
    aws.ohio   = aws
    aws.oregon = aws
  }
  variables {
    contact = { name = "", title = "Test", email = "invalid", phone = "123" }
  }
  expect_failures = [var.contact]
}

run "regional_rule" {
  module { source = "./regional" }
  override_resource {
    target = aws_cloudwatch_event_rule.sensitive
    values = { arn = "arn:aws:events:us-east-1:123456789012:rule/greeneteck-root-sensitive" }
  }
  command = apply
  variables {
    region = "us-east-1"
    email  = "test@example.invalid"
  }
  assert {
    condition = (
      jsondecode(aws_cloudwatch_event_rule.root.event_pattern) == {
        account = [var.account_id]
        source  = ["aws.signin"]
        detail = {
          eventSource  = ["signin.amazonaws.com"]
          eventName    = ["ConsoleLogin"]
          userIdentity = { type = ["Root"] }
        }
      } &&
      aws_cloudwatch_event_rule.root.state == "ENABLED_WITH_ALL_CLOUDTRAIL_MANAGEMENT_EVENTS" &&
      aws_cloudwatch_event_target.email.arn == aws_sns_topic.root.arn &&
      aws_cloudwatch_event_target.email.role_arn == aws_iam_role.publish.arn &&
      aws_sns_topic_subscription.email.protocol == "email" &&
      aws_cloudwatch_event_rule.sensitive.arn != aws_cloudwatch_event_rule.root.arn &&
      jsondecode(aws_iam_role.publish.assume_role_policy).Statement[0].Condition.ArnEquals["aws:SourceArn"] ==
      [aws_cloudwatch_event_rule.root.arn, aws_cloudwatch_event_rule.sensitive.arn] &&
      jsondecode(aws_iam_role.publish.assume_role_policy).Statement[0].Condition.StringEquals["aws:SourceAccount"] == var.account_id &&
      jsondecode(aws_iam_role_policy.publish.policy).Statement == [{
        Effect = "Allow", Action = "sns:Publish", Resource = aws_sns_topic.root.arn
      }]
    )
    error_message = "Root sign-ins require an account-scoped rule and a regional publishing role."
  }
  assert {
    condition = (
      aws_cloudwatch_event_target.email.rule == aws_cloudwatch_event_rule.root.name &&
      one(aws_cloudwatch_event_target.email.input_transformer).input_paths == tomap({
        result = "$.detail.responseElements.ConsoleLogin"
        mfa    = "$.detail.additionalEventData.MFAUsed"
        time   = "$.detail.eventTime"
        region = "$.region"
        ip     = "$.detail.sourceIPAddress"
        id     = "$.detail.eventID"
      }) &&
      alltrue([for target in [aws_cloudwatch_event_target.email, aws_cloudwatch_event_target.sensitive] :
        toset(flatten(regexall("<([a-z]+)>", one(target.input_transformer).input_template))) ==
        toset(keys(one(target.input_transformer).input_paths))
      ])
    )
    error_message = "Alert templates must use all expected fields and valid placeholders."
  }
}

run "sensitive_changes" {
  module { source = "./regional" }
  command = apply
  variables {
    region = "us-east-1"
    email  = "test@example.invalid"
  }
  assert {
    condition = (
      aws_cloudwatch_event_rule.sensitive.state == "ENABLED" &&
      jsondecode(aws_cloudwatch_event_rule.sensitive.event_pattern).account == [var.account_id] &&
      length(jsondecode(aws_cloudwatch_event_rule.sensitive.event_pattern)["$or"]) == 4 &&
      alltrue([for branch in jsondecode(aws_cloudwatch_event_rule.sensitive.event_pattern)["$or"] :
        branch.detail.userIdentity.type == ["Root"] &&
        one(branch.detail.eventSource) == "${trimprefix(one(branch.source), "aws.")}.amazonaws.com" &&
        alltrue([for action in branch.detail.eventName :
          !can(regex("^(Get|List|Describe|ConsoleLogin|[*])", action))
        ])
      ]) &&
      alltrue([for action in ["ChangePassword", "CreateAccessKey", "DeactivateMFADevice", "PutContactInformation", "DeleteAlternateContact", "StopLogging", "LeaveOrganization"] :
        contains(flatten([for branch in jsondecode(aws_cloudwatch_event_rule.sensitive.event_pattern)["$or"] : branch.detail.eventName]), action)
      ])
    )
    error_message = "Restrict security notifications to selected sensitive root actions."
  }
  assert {
    condition = (
      aws_cloudwatch_event_target.sensitive.rule == aws_cloudwatch_event_rule.sensitive.name &&
      aws_cloudwatch_event_target.sensitive.arn == aws_sns_topic.root.arn &&
      aws_cloudwatch_event_target.sensitive.role_arn == aws_iam_role.publish.arn &&
      one(aws_cloudwatch_event_target.sensitive.input_transformer).input_paths == tomap({
        service = "$.detail.eventSource"
        action  = "$.detail.eventName"
        mfa     = "$.detail.userIdentity.sessionContext.attributes.mfaAuthenticated"
        error   = "$.detail.errorCode"
        time    = "$.detail.eventTime"
        region  = "$.region"
        ip      = "$.detail.sourceIPAddress"
        id      = "$.detail.eventID"
      })
    )
    error_message = "Notify only the regional topic and omit raw request, response and credential data."
  }
}
