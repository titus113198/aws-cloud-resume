# Active. Supply the private partial configuration at init. See docs/remote-state.md.
terraform {
  required_version = ">= 1.10.0, < 2.0.0"
  backend "s3" {
    key          = "state/account-security/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
