# Separate root and local state. Never include contact details in the public repo.
terraform {
  required_version = ">= 1.7.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 5.48.0"
    }
  }
}

variable "account_id" {
  type     = string
  nullable = false
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Enter the intended 12-digit standalone account ID."
  }
}

variable "contact" {
  description = "Approved SECURITY alternate contact. This mailbox also receives root sign-in alerts."
  type        = object({ name = string, title = string, email = string, phone = string })
  sensitive   = true
  nullable    = false
  validation {
    condition = try(
      length(trimspace(var.contact.name)) > 0 &&
      length(trimspace(var.contact.title)) > 0 &&
      can(regex("^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$", var.contact.email)) &&
      can(regex("^[+][1-9][0-9]{7,14}$", var.contact.phone)), false
    )
    error_message = "Provide a name, title, monitored email and phone with international prefix."
  }
}

provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.account_id]
}

provider "aws" {
  alias               = "ohio"
  region              = "us-east-2"
  allowed_account_ids = [var.account_id]
}

provider "aws" {
  alias               = "oregon"
  region              = "us-west-2"
  allowed_account_ids = [var.account_id]
}

resource "aws_account_alternate_contact" "security" {
  alternate_contact_type = "SECURITY"
  name                   = var.contact.name
  title                  = var.contact.title
  email_address          = var.contact.email
  phone_number           = var.contact.phone
}

# CloudTrail records root ConsoleLogin in one of these three Regions.
module "virginia" {
  source     = "./regional"
  account_id = var.account_id
  region     = "us-east-1"
  email      = var.contact.email
  depends_on = [aws_cloudtrail.management]
}

module "ohio" {
  source     = "./regional"
  providers  = { aws = aws.ohio }
  account_id = var.account_id
  region     = "us-east-2"
  email      = var.contact.email
  depends_on = [aws_cloudtrail.management]
}

module "oregon" {
  source     = "./regional"
  providers  = { aws = aws.oregon }
  account_id = var.account_id
  region     = "us-west-2"
  email      = var.contact.email
  depends_on = [aws_cloudtrail.management]
}
