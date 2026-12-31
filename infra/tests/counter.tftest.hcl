# No AWS client or real state. Use a synthetic ARN for policy checks.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_region" {
    defaults = { name = "us-east-1" }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::123456789012:policy/test" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/test" }
  }
  mock_resource "aws_s3_bucket" {
    defaults = {
      id  = "tg-resume-challenge"
      arn = "arn:aws:s3:::tg-resume-challenge"
    }
  }
  mock_resource "aws_cloudfront_function" {
    defaults = { arn = "arn:aws:cloudfront::123456789012:function/test" }
  }
  mock_resource "aws_wafv2_web_acl" {
    defaults = { arn = "arn:aws:wafv2:us-east-1:123456789012:global/webacl/test/123" }
  }
  mock_resource "aws_dynamodb_table" {
    defaults = { arn = "arn:aws:dynamodb:us-east-1:123456789012:table/cloud-resume-challenge" }
  }
  mock_resource "aws_lambda_function_url" {
    defaults = { function_url = "https://test.lambda-url.us-east-1.on.aws/" }
  }
  mock_resource "aws_cloudfront_distribution" {
    defaults = { arn = "arn:aws:cloudfront::123456789012:distribution/TEST" }
  }
}
mock_provider "archive" {}

variables {
  adopt_existing_controls = false
  cloudfront_stage        = "free"
  site_zone_id            = "Z00000000000000000000"
  site_certificate_arn    = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000000"
  site_s3_oac_id          = "TESTOAC"
}

run "private_delivery" {
  command   = apply
  state_key = "origin"
  assert {
    condition = jsondecode(aws_s3_bucket_policy.website.policy).Statement == [{
      Sid       = "AllowCloudFrontServicePrincipal"
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource  = ["arn:aws:s3:::tg-resume-challenge/index.html", "arn:aws:s3:::tg-resume-challenge/releases/*"]
      Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.website.arn } }
    }]
    error_message = "Only this distribution may read the homepage and releases via the bucket policy."
  }
  assert {
    condition = (
      aws_s3_bucket_public_access_block.website.block_public_acls &&
      aws_s3_bucket_public_access_block.website.ignore_public_acls &&
      aws_s3_bucket_public_access_block.website.block_public_policy &&
      aws_s3_bucket_public_access_block.website.restrict_public_buckets
    )
    error_message = "All four bucket public access blocks are required."
  }
  assert {
    condition = (
      aws_lambda_function_url.legacy.function_name == "cloud-resume-api" &&
      aws_lambda_function_url.legacy.authorization_type == "AWS_IAM" &&
      length(aws_lambda_function_url.legacy.cors) == 0 &&
      aws_lambda_function_url.url1.function_name == "myfunc" &&
      aws_lambda_function_url.url1.authorization_type == "AWS_IAM"
    )
    error_message = "Keep the unused endpoint separate from the production counter and require signed access."
  }
}

run "enroll_static" {
  command = apply
  variables { cloudfront_stage = "free_static" }
  assert {
    condition = (
      length(aws_cloudformation_stack.free_plan) == 1 &&
      aws_cloudfront_distribution.website.web_acl_id == aws_wafv2_web_acl.counter[0].arn &&
      aws_cloudfront_distribution.website.price_class != "PriceClass_100" &&
      length(aws_cloudfront_distribution.website.ordered_cache_behavior) == 0 &&
      one(aws_cloudfront_distribution.website.origin).domain_name == aws_s3_bucket.website.bucket_regional_domain_name &&
      aws_cloudfront_distribution.website.default_cache_behavior[0].viewer_protocol_policy == "https-only"
    )
    error_message = "Enroll with HTTPS static delivery and WAF before opening the counter route."
  }
}

run "counter_access" {
  command = apply
  assert {
    condition = (
      aws_lambda_function_url.url1.authorization_type == "AWS_IAM" &&
      length(aws_lambda_function_url.url1.cors) == 0 &&
      aws_lambda_permission.counter_url.source_arn == aws_cloudfront_distribution.website.arn &&
      aws_lambda_permission.counter_invoke.source_arn == aws_cloudfront_distribution.website.arn &&
      aws_lambda_permission.counter_url.principal == "cloudfront.amazonaws.com" &&
      aws_lambda_permission.counter_invoke.principal == "cloudfront.amazonaws.com"
    )
    error_message = "The counter requires an IAM URL and distribution-scoped permissions."
  }
  assert {
    condition = (
      aws_iam_role.iam_for_lambda.permissions_boundary == aws_iam_policy.iam_policy_for_resume_project.arn &&
      length(jsondecode(aws_iam_policy.iam_policy_for_resume_project.policy).Statement) == 3 &&
      jsondecode(aws_iam_policy.iam_policy_for_resume_project.policy).Statement[2].Action == "dynamodb:UpdateItem" &&
      jsondecode(aws_iam_policy.iam_policy_for_resume_project.policy).Statement[2].Resource == aws_dynamodb_table.visitors.arn &&
      jsondecode(aws_iam_policy.iam_policy_for_resume_project.policy).Statement[2].Condition["ForAllValues:StringEquals"]["dynamodb:LeadingKeys"] == ["1"]
    )
    error_message = "Counter writes must be limited to key 1 in the visitor table."
  }
  assert {
    condition = (
      aws_cloudfront_distribution.website.web_acl_id == aws_wafv2_web_acl.counter[0].arn &&
      aws_cloudfront_distribution.website.ordered_cache_behavior[0].cache_policy_id == "4135ea2d-6df8-44a3-9df3-4b5a84be39ad" &&
      aws_cloudfront_distribution.website.ordered_cache_behavior[0].path_pattern == "/api/views" &&
      aws_cloudfront_origin_access_control.counter.signing_behavior == "always" &&
      aws_lambda_function.myfunc.reserved_concurrent_executions == -1
    )
    error_message = "Require the protected, uncached counter behavior and shared Lambda concurrency."
  }
}

run "free_subscription" {
  command = apply
  assert {
    condition = (
      length(aws_cloudformation_stack.free_plan) == 1 &&
      keys(jsondecode(aws_cloudformation_stack.free_plan[0].template_body).Resources) == ["Subscription"] &&
      jsondecode(aws_cloudformation_stack.free_plan[0].template_body).Resources.Subscription.Type == "AWS::PricingPlanManager::Subscription" &&
      jsondecode(aws_cloudformation_stack.free_plan[0].template_body).Resources.Subscription.Properties == {
        PlanFamily = "CloudFront"
        PlanTier   = "FREE"
        UsageLevel = "DEFAULT"
        ResourceArns = [
          aws_cloudfront_distribution.website.arn,
          aws_wafv2_web_acl.counter[0].arn
        ]
      }
    )
    error_message = "The stack must only subscribe this distribution and ACL to Free."
  }
  assert {
    condition = (
      aws_cloudfront_distribution.website.price_class != "PriceClass_100" &&
      length(aws_cloudfront_distribution.website.origin) == 2 &&
      aws_cloudfront_distribution.website.ordered_cache_behavior[0].origin_request_policy_id == "b689b0a8-53d0-40ab-baf2-68738e2966ac" &&
      one(aws_cloudfront_distribution.website.ordered_cache_behavior[0].function_association).function_arn == aws_cloudfront_function.counter_guard.arn
    )
    error_message = "Use managed policies and the viewer request guard for the counter."
  }
  assert {
    condition = (
      aws_wafv2_web_acl.counter[0].scope == "CLOUDFRONT" &&
      length(one(aws_wafv2_web_acl.counter[0].rule).action[0].block[0].custom_response) == 0 &&
      one(aws_wafv2_web_acl.counter[0].rule).statement[0].rate_based_statement[0].limit == 1000 &&
      one(aws_wafv2_web_acl.counter[0].rule).statement[0].rate_based_statement[0].aggregate_key_type == "IP" &&
      length(one(aws_wafv2_web_acl.counter[0].rule).statement[0].rate_based_statement[0].scope_down_statement) == 0
    )
    error_message = "Keep a single site-wide IP limit using the default WAF block."
  }
}

run "pause_counter" {
  command = apply
  variables { cloudfront_stage = "free_static" }
  assert {
    condition = (
      length(aws_cloudformation_stack.free_plan) == 1 &&
      aws_cloudfront_distribution.website.web_acl_id == aws_wafv2_web_acl.counter[0].arn &&
      length(aws_cloudfront_distribution.website.origin) == 1 &&
      length(aws_cloudfront_distribution.website.ordered_cache_behavior) == 0 &&
      aws_lambda_function_url.url1.authorization_type == "AWS_IAM"
    )
    error_message = "Pause must keep the Free plan, WAF and private function URL."
  }
}

run "cancel_only" {
  command = apply
  variables { cloudfront_stage = "payg_transition" }
  assert {
    condition = (
      length(aws_cloudformation_stack.free_plan) == 0 &&
      aws_cloudfront_distribution.website.web_acl_id == aws_wafv2_web_acl.counter[0].arn &&
      aws_cloudfront_distribution.website.price_class != "PriceClass_100" &&
      length(aws_cloudfront_distribution.website.ordered_cache_behavior) == 0
    )
    error_message = "Cancel the subscription before detaching WAF or restoring the price class."
  }
}

run "restore_static_delivery" {
  command = apply
  variables { cloudfront_stage = "payg_static" }
  assert {
    condition = (
      length(aws_cloudformation_stack.free_plan) == 0 &&
      length(aws_wafv2_web_acl.counter) == 0 &&
      aws_cloudfront_distribution.website.price_class == "PriceClass_100" &&
      length(aws_cloudfront_distribution.website.origin) == 1 &&
      length(aws_cloudfront_distribution.website.ordered_cache_behavior) == 0 &&
      aws_lambda_function_url.url1.authorization_type == "AWS_IAM"
    )
    error_message = "Restore the old delivery scope without exposing Lambda or retaining a billable ACL."
  }
}

run "reject_unknown_stage" {
  command = plan
  variables { cloudfront_stage = "pro" }
  expect_failures = [var.cloudfront_stage]
}
