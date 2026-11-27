variable "project_name" {
  description = "Short name used as a prefix for resources."
  type        = string
  default     = "webapp"
}

variable "aws_region" {
  description = "Region for the state bucket (use the same region as the main stack)."
  type        = string
  default     = "eu-central-1"
}
