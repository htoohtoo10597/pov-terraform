terraform {
  required_version = ">= 1.12"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.69.1"
    }
  }
  cloud {
    organization = "cloudnest-htoo"
    hostname     = "app.terraform.io" # Optional; defaults to app.terraform.io

    workspaces {
      project = "terraform-explore-01"
      name    = "fe-security" # quoted, and no tags here
    }
  }
}

