data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  function_name = "myfunc"
  site_domain   = "resume.greeneteck.com"
  site_origin   = "https://${local.site_domain}"
  log_group_arn = "arn:aws:logs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${local.function_name}"
}

resource "aws_lambda_function" "myfunc" {
  filename         = data.archive_file.zip_the_python_code.output_path
  source_code_hash = data.archive_file.zip_the_python_code.output_base64sha256
  function_name    = local.function_name
  role             = aws_iam_role.iam_for_lambda.arn
  handler          = "func.lambda_handler"
  runtime          = "python3.12"
  # Keep the existing shared pool. Zero would stop all invocations.
  reserved_concurrent_executions = -1

  depends_on = [aws_iam_role_policy_attachment.attach_iam_policy_to_iam_role]
}

resource "aws_iam_role" "iam_for_lambda" {
  name = "iam_for_lambda"
  # Keep future role grants within the same counter and logging permissions.
  permissions_boundary = aws_iam_policy.iam_policy_for_resume_project.arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
      Sid       = ""
    }]
  })
}

resource "aws_iam_policy" "iam_policy_for_resume_project" {
  name        = "aws_iam_policy_for_terraform_resume_project_policy"
  path        = "/"
  description = "AWS IAM Policy for managing the resume project role"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "logs:CreateLogGroup"
        Resource = local.log_group_arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${local.log_group_arn}:log-stream:*"
      },
      {
        Effect   = "Allow"
        Action   = "dynamodb:UpdateItem"
        Resource = aws_dynamodb_table.visitors.arn
        Condition = {
          "ForAllValues:StringEquals" = { "dynamodb:LeadingKeys" = ["1"] }
          Null                        = { "dynamodb:LeadingKeys" = "false" }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "attach_iam_policy_to_iam_role" {
  role       = aws_iam_role.iam_for_lambda.name
  policy_arn = aws_iam_policy.iam_policy_for_resume_project.arn
}

data "archive_file" "zip_the_python_code" {
  # Ship the two non-secret settings in the ZIP, keeping the original
  # Lambda environment unchanged. Preserve reproducible package metadata.
  type = "zip"
  source {
    filename = "func.py"
    content  = file("${path.module}/lambda/func.py")
  }
  source {
    filename = "counter.json"
    content = jsonencode({
      origin = local.site_origin
      table  = aws_dynamodb_table.visitors.name
    })
  }
  output_file_mode = "0666"
  output_path      = "${path.module}/lambda/func.zip"
}

resource "aws_lambda_function_url" "url1" {
  function_name      = aws_lambda_function.myfunc.function_name
  authorization_type = "AWS_IAM"
}
