# No default. Losing a variable file must not silently subscribe or cancel.
variable "cloudfront_stage" {
  type        = string
  nullable    = false
  description = "Explicit rollout stage. See docs/cloudfront-free-plan.md before planning."
  validation {
    condition     = contains(["free", "free_static", "payg_transition", "payg_static"], var.cloudfront_stage)
    error_message = "Use free, free_static, payg_transition or payg_static."
  }
}

locals {
  free_plan     = contains(["free", "free_static"], var.cloudfront_stage)
  counter_route = var.cloudfront_stage == "free"
  attach_waf    = var.cloudfront_stage != "payg_static"
}

# The locked AWS provider predates PricingPlanManager. CloudFormation owns only
# the subscription. Terraform retains the distribution, ACL and both origins.
resource "aws_cloudformation_stack" "free_plan" {
  count = local.free_plan ? 1 : 0
  name  = "resume-cloudfront-free"
  template_body = jsonencode({
    AWSTemplateFormatVersion = "2010-09-09"
    Resources = {
      Subscription = {
        Type = "AWS::PricingPlanManager::Subscription"
        Properties = {
          PlanFamily = "CloudFront"
          PlanTier   = "FREE"
          UsageLevel = "DEFAULT"
          ResourceArns = [
            aws_cloudfront_distribution.website.arn,
            aws_wafv2_web_acl.counter[0].arn
          ]
        }
      }
    }
    Outputs = {
      SubscriptionArn = { Value = { Ref = "Subscription" } }
    }
  })
}
