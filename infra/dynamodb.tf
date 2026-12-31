resource "aws_dynamodb_table" "visitors" {
  name           = "cloud-resume-challenge"
  billing_mode   = "PROVISIONED"
  read_capacity  = 1
  write_capacity = 1
  hash_key       = "id"

  attribute {
    name = "id"
    type = "S"
  }

  tags = {
    "resume-challenge" = "AWS Cloud Resume Challenge"
  }
}
