variable "owner" {
  type        = string
  description = "Owner tag to which the artifacts belong"
  default     = "htoo"
}

variable "aws_region" {
  type        = string
  description = "AWS Region for image"
  default     = "ap-southeast-1"
}
variable "aws_instance_type" {
  type        = string
  description = "Instance Type for Image"
  default     = "t2.small"
}

# ───────── 2. variables (top level, NOT inside build) ─────────
variable "fake_service_version" {
  type    = string
  default = "v0.26.2"
}

variable "upstream_domain" {
  type    = string
  default = "fake.internal"
}
