variable "project_name" {
  description = "Short lowercase name used as a prefix for every resource."
  type        = string
  default     = "webapp"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,11}$", var.project_name))
    error_message = "Use 2-12 lowercase letters, digits or hyphens (keeps ALB/TG names under AWS limits)."
  }
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "aws_region" {
  type    = string
  default = "eu-central-1"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "az_count" {
  description = "Number of Availability Zones to use."
  type        = number
  default     = 2
}

# ---------------------------------------------------------- cost toggles ---
variable "nat_type" {
  description = "\"instance\" = one cheap NAT EC2 (default). \"gateway\" = managed NAT Gateway per AZ (production, costs more)."
  type        = string
  default     = "instance"
  validation {
    condition     = contains(["instance", "gateway"], var.nat_type)
    error_message = "nat_type must be \"instance\" or \"gateway\"."
  }
}

variable "db_multi_az" {
  description = "Run a standby database in a second AZ with automatic failover. Not free-tier eligible."
  type        = bool
  default     = false
}

variable "enable_waf" {
  description = "Attach AWS WAF to the ALB. WAF is not free, but costs very little when run for a few days."
  type        = bool
  default     = true
}

# ----------------------------------------------------------------- compute ---
variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "asg_min_size" {
  type    = number
  default = 2
}

variable "asg_max_size" {
  type    = number
  default = 4
}

variable "asg_desired_capacity" {
  type    = number
  default = 2
}

variable "cpu_target" {
  type    = number
  default = 50
}

# ---------------------------------------------------------------- database ---
variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "db_backup_retention_days" {
  type    = number
  default = 1
}

# -------------------------------------------------------- monitoring / DNS ---
variable "alarm_email" {
  description = "Email for alarm and scaling notifications (leave empty to skip)."
  type        = string
  default     = ""
}

variable "hosted_zone_name" {
  description = "Existing Route 53 public hosted zone (e.g. example.com). Empty = no custom domain/HTTPS."
  type        = string
  default     = ""
}

variable "app_subdomain" {
  type    = string
  default = "app"
}
