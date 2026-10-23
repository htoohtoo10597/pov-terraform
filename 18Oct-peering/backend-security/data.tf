# Read state from the HCP Terraform remote workspace instead of a local file path
data "terraform_remote_state" "frontend_security" {
  backend = "remote"

  # config = {
  #   path = "${path.module}/../frontend-security/terraform.tfstate"
  # }
  config = {
    organization = "cloudnest-htoo"
    workspaces = {
      name = "fe-security"
    }
  }
}

# Read state from the HCP Terraform remote workspace instead of a local file path
data "terraform_remote_state" "network" {
  backend = "remote"

  # config = {
  #   path = "${path.module}/../backend-network/terraform.tfstate"
  # }
  config = {
    organization = "cloudnest-htoo"
    workspaces = {
      name = "be-network"
    }
  }
}