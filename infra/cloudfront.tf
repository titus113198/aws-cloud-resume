resource "aws_cloudfront_distribution" "website" {
  enabled             = true
  is_ipv6_enabled     = true
  aliases             = [local.site_domain]
  default_root_object = "index.html"
  # Flat-rate plans use all edge locations. Restore the old restriction only
  # after cancellation has completed and the distribution is back on PAYG.
  price_class = var.cloudfront_stage == "payg_static" ? "PriceClass_100" : null
  web_acl_id  = local.attach_waf ? aws_wafv2_web_acl.counter[0].arn : null

  origin {
    domain_name              = aws_s3_bucket.website.bucket_regional_domain_name
    origin_id                = aws_s3_bucket.website.bucket_regional_domain_name
    origin_access_control_id = var.site_s3_oac_id
  }

  dynamic "origin" {
    for_each = local.counter_route ? [1] : []
    content {
      domain_name              = trimsuffix(trimprefix(aws_lambda_function_url.url1.function_url, "https://"), "/")
      origin_id                = "counter"
      origin_access_control_id = aws_cloudfront_origin_access_control.counter.id
      connection_attempts      = 1
      custom_origin_config {
        http_port              = 80
        https_port             = 443
        origin_protocol_policy = "https-only"
        origin_ssl_protocols   = ["TLSv1.2"]
      }
    }
  }

  # With the route paused, S3's GET/HEAD-only behavior rejects POSTs.
  dynamic "ordered_cache_behavior" {
    for_each = local.counter_route ? [1] : []
    content {
      path_pattern           = "/api/views"
      target_origin_id       = "counter"
      viewer_protocol_policy = "https-only"
      # CloudFront groups POST with all methods. Reject every other method at the edge.
      allowed_methods = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
      cached_methods  = ["GET", "HEAD"]
      # AWS-managed CachingDisabled and AllViewerExceptHostHeader. Fixed IDs
      # avoid both List*Policies calls, even when this route is disabled.
      cache_policy_id          = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
      origin_request_policy_id = "b689b0a8-53d0-40ab-baf2-68738e2966ac"
      function_association {
        event_type   = "viewer-request"
        function_arn = aws_cloudfront_function.counter_guard.arn
      }
    }
  }

  default_cache_behavior {
    target_origin_id       = aws_s3_bucket.website.bucket_regional_domain_name
    viewer_protocol_policy = "https-only"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true
    cache_policy_id        = "658327ea-f89d-4fab-a63d-7e88639e58f6"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = var.site_certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }
}
