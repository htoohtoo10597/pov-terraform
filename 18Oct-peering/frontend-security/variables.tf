variable "region" {
  description = "The region where the resources are created."
  default     = "ap-southeast-1"
}


variable "frontend_prefix" {
  description = "The prefix for the frontend resources."
  default     = "frontend"
}

#############################################################
# AWS keypairs
#############################################################

variable "aws_access_key" {
  type      = string
  sensitive = true # hides the value in plan/apply output
}

variable "aws_secret_key" {
  type      = string
  sensitive = true
}