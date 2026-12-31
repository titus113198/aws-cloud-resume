# Existing resources managed outside the portfolio. Supply these locally.
variable "site_s3_oac_id" {
  type     = string
  nullable = false
}

variable "site_certificate_arn" {
  type     = string
  nullable = false
}

variable "site_zone_id" {
  type     = string
  nullable = false
}
