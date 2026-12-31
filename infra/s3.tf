resource "aws_s3_bucket" "website" {
  bucket        = "tg-resume-challenge"
  force_destroy = false

  tags = {
    "resume-challenge" = "AWS Cloud Resume Challenge"
  }
}
