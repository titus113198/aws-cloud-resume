# Separate from myfunc, the current CloudFront counter. The old function,
# its code and its execution role remain outside this configuration.
# Import both retiring grants before rollout (docs/phase-3-security.md).
import {
  for_each = var.adopt_existing_controls ? ["cloud-resume-api"] : []
  to       = aws_lambda_function_url.legacy
  id       = each.value
}

resource "aws_lambda_function_url" "legacy" {
  function_name      = "cloud-resume-api"
  authorization_type = "AWS_IAM"
  invoke_mode        = "BUFFERED"

  lifecycle {
    prevent_destroy = true
  }
}
