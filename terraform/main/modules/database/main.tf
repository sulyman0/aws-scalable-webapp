resource "aws_db_subnet_group" "this" {
  name       = "${var.name}-db"
  subnet_ids = var.subnet_ids
  tags       = { Name = "${var.name}-db-subnets" }
}

resource "aws_db_instance" "this" {
  identifier     = "${var.name}-postgres"
  engine         = "postgres"
  engine_version = var.engine_version # major version only; AWS picks the default minor
  instance_class = var.instance_class

  allocated_storage = var.allocated_storage
  storage_type      = "gp2" # General Purpose SSD, covered by the free tier
  storage_encrypted = true

  db_name  = var.db_name
  username = "webapp_admin"
  # RDS generates the password and stores it in Secrets Manager, so it never
  # appears in Terraform code, variables or state.
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [var.security_group_id]
  publicly_accessible    = false
  port                   = var.port

  multi_az                = var.multi_az # standby replica in a second AZ with automatic failover
  backup_retention_period = var.backup_retention_days
  backup_window           = "03:00-04:00"
  maintenance_window      = "sun:04:30-sun:05:30"

  auto_minor_version_upgrade   = true
  performance_insights_enabled = false
  copy_tags_to_snapshot        = true
  apply_immediately            = true

  # Project settings so `terraform destroy` cleans up completely.
  skip_final_snapshot = true
  deletion_protection = false

  tags = { Name = "${var.name}-postgres" }
}
