# Keep the public browser on the website origin. Only this distribution gets
# service-principal permissions for the signed Lambda URL.
resource "aws_cloudfront_origin_access_control" "counter" {
  name                              = "resume-counter"
  origin_access_control_origin_type = "lambda"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_lambda_permission" "counter_url" {
  statement_id           = "ResumeCloudFrontUrl"
  action                 = "lambda:InvokeFunctionUrl"
  function_url_auth_type = "AWS_IAM"
  function_name          = aws_lambda_function.myfunc.function_name
  principal              = "cloudfront.amazonaws.com"
  source_arn             = aws_cloudfront_distribution.website.arn
}

resource "aws_lambda_permission" "counter_invoke" {
  statement_id  = "ResumeCloudFrontInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.myfunc.function_name
  principal     = "cloudfront.amazonaws.com"
  source_arn    = aws_cloudfront_distribution.website.arn
}

resource "aws_cloudfront_function" "counter_guard" {
  name    = "resume-counter-guard"
  runtime = "cloudfront-js-1.0"
  publish = true
  code    = file("${path.module}/counter-guard.js")
}

# The site serves static files via GET/HEAD. Only the counter accepts POST.
resource "aws_wafv2_web_acl" "counter" {
  count = local.attach_waf ? 1 : 0
  name  = "resume-counter"
  scope = "CLOUDFRONT"

  default_action {
    allow {}
  }

  rule {
    name     = "PortfolioIpRate"
    priority = 0
    action {
      # The Free plan uses the WAF default 403 response.
      block {}
    }
    statement {
      rate_based_statement {
        aggregate_key_type = "IP"
        limit              = 1000 # All requests per viewer IP over five minutes.
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "PortfolioIpRate"
      sampled_requests_enabled   = false
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "ResumeCounter"
    sampled_requests_enabled   = false
  }
}
