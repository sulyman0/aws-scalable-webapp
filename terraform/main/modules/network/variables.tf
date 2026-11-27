variable "name" {
  description = "Name prefix for resources."
  type        = string
}

variable "region" {
  description = "AWS region (used for the S3 endpoint service name)."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
}

variable "azs" {
  description = "Availability Zones to spread subnets across."
  type        = list(string)
}

variable "nat_type" {
  description = "\"instance\" (cheap, single NAT EC2) or \"gateway\" (managed NAT Gateway per AZ)."
  type        = string
}

variable "nat_instance_type" {
  description = "Instance type for the NAT instance (x86_64)."
  type        = string
  default     = "t3.micro"
}

variable "db_port" {
  description = "Database port allowed through the DB subnet NACL."
  type        = number
  default     = 5432
}
