terraform {
  required_providers {
    aws = { source = "hashicorp/aws" }
  }
}

variable "account_id" { type = string }
variable "region" { type = string }
variable "email" {
  type      = string
  sensitive = true
}

resource "aws_sns_topic" "root" {
  name = "greeneteck-root-signin"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.root.arn
  protocol  = "email"
  endpoint  = var.email
}

resource "aws_cloudwatch_event_rule" "root" {
  name  = "greeneteck-root-signin"
  state = "ENABLED_WITH_ALL_CLOUDTRAIL_MANAGEMENT_EVENTS"
  event_pattern = jsonencode({
    account = [var.account_id]
    source  = ["aws.signin"]
    detail = {
      eventSource  = ["signin.amazonaws.com"]
      eventName    = ["ConsoleLogin"]
      userIdentity = { type = ["Root"] }
    }
  })
}

# Match the service and operation together. Do not rely on readOnly alone:
# some console events omit it, and unrelated writes should stay quiet.
locals {
  sensitive_actions = {
    iam = [
      "ChangePassword", "CreateLoginProfile", "UpdateLoginProfile", "DeleteLoginProfile",
      "CreateAccessKey", "UpdateAccessKey", "DeleteAccessKey",
      "CreateVirtualMFADevice", "EnableMFADevice", "DeactivateMFADevice",
      "DeleteVirtualMFADevice", "ResyncMFADevice",
      "UpdateAccountPasswordPolicy", "DeleteAccountPasswordPolicy"
    ]
    account = [
      "PutAlternateContact", "DeleteAlternateContact", "PutContactInformation",
      "PutAccountName", "StartPrimaryEmailUpdate", "AcceptPrimaryEmailUpdate",
      "EnableRegion", "DisableRegion"
    ]
    organizations = ["CreateOrganization", "DeleteOrganization", "LeaveOrganization", "CloseAccount"]
    cloudtrail    = ["StopLogging", "DeleteTrail", "UpdateTrail", "PutEventSelectors"]
  }

  # Only these scalar fields are sent to SNS. Never forward entire API events.
  event_fields = {
    time   = "$.detail.eventTime"
    region = "$.region"
    ip     = "$.detail.sourceIPAddress"
    id     = "$.detail.eventID"
  }
}

resource "aws_cloudwatch_event_rule" "sensitive" {
  name  = "greeneteck-root-sensitive"
  state = "ENABLED"
  event_pattern = jsonencode({
    account = [var.account_id]
    "$or" = [for service, actions in local.sensitive_actions : {
      source = ["aws.${service}"]
      detail = {
        eventSource  = ["${service}.amazonaws.com"]
        eventName    = actions
        userIdentity = { type = ["Root"] }
      }
    }]
  })
}

# The two regional rules share one narrowly scoped publishing role.
resource "aws_iam_role" "publish" {
  name = "greeneteck-root-signin-${var.region}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "events.amazonaws.com" }
      Condition = {
        ArnEquals = {
          "aws:SourceArn" = [
            aws_cloudwatch_event_rule.root.arn,
            aws_cloudwatch_event_rule.sensitive.arn
          ]
        }
        StringEquals = { "aws:SourceAccount" = var.account_id }
      }
    }]
  })
}

resource "aws_iam_role_policy" "publish" {
  role = aws_iam_role.publish.id
  name = "PublishRootAlerts"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sns:Publish"
      Resource = aws_sns_topic.root.arn
    }]
  })
}

resource "aws_cloudwatch_event_target" "email" {
  rule      = aws_cloudwatch_event_rule.root.name
  target_id = "RootSignInEmail"
  arn       = aws_sns_topic.root.arn
  role_arn  = aws_iam_role.publish.arn
  input_transformer {
    input_paths = merge(local.event_fields, {
      result = "$.detail.responseElements.ConsoleLogin"
      mfa    = "$.detail.additionalEventData.MFAUsed"
    })
    # EventBridge expects each line of a multi-line text message to be quoted.
    input_template = <<-TEXT
      "AWS root console sign-in | <result>"
      "MFA used: <mfa>"
      "Source IP: <ip>"
      "Region: <region>"
      "Time (UTC): <time>"
      "CloudTrail event ID: <id>"
      "Blank fields mean unreported. If unexpected, review this event in CloudTrail immediately."
    TEXT
  }
  depends_on = [aws_iam_role_policy.publish]
}

resource "aws_cloudwatch_event_target" "sensitive" {
  rule      = aws_cloudwatch_event_rule.sensitive.name
  target_id = "RootSensitiveEmail"
  arn       = aws_sns_topic.root.arn
  role_arn  = aws_iam_role.publish.arn
  input_transformer {
    input_paths = merge(local.event_fields, {
      service = "$.detail.eventSource"
      action  = "$.detail.eventName"
      mfa     = "$.detail.userIdentity.sessionContext.attributes.mfaAuthenticated"
      error   = "$.detail.errorCode"
    })
    input_template = <<-TEXT
      "AWS root action | <action> on <service>"
      "Session authenticated with MFA: <mfa>"
      "Source IP: <ip>"
      "Region: <region>"
      "Time (UTC): <time>"
      "CloudTrail event ID: <id>"
      "API error code (if reported): <error>"
      "Blank fields mean unreported. Check CloudTrail to confirm the outcome and affected resource."
    TEXT
  }
  depends_on = [aws_iam_role_policy.publish]
}
