variable "name" {
  type = string
}

variable "static_dir" {
  description = "Local folder whose files are uploaded under /static in the bucket."
  type        = string
}
