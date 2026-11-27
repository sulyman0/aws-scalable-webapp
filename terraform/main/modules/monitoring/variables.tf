variable "name" {
  type = string
}

variable "region" {
  type = string
}

variable "alarm_email" {
  type    = string
  default = ""
}

variable "alb_arn_suffix" {
  type = string
}

variable "target_group_arn_suffix" {
  type = string
}

variable "asg_name" {
  type = string
}

variable "db_identifier" {
  type = string
}

variable "web_acl_name" {
  type    = string
  default = ""
}
