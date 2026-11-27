data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  name     = "${var.project_name}-${var.environment}"
  azs      = slice(data.aws_availability_zones.available.names, 0, var.az_count)
  app_port = 8080
  db_port  = 5432
  app_dir  = "${path.root}/../../app"
}

module "network" {
  source   = "./modules/network"
  name     = local.name
  region   = var.aws_region
  vpc_cidr = var.vpc_cidr
  azs      = local.azs
  nat_type = var.nat_type
  db_port  = local.db_port
}

module "security" {
  source   = "./modules/security"
  name     = local.name
  vpc_id   = module.network.vpc_id
  app_port = local.app_port
  db_port  = local.db_port
}

module "database" {
  source                = "./modules/database"
  name                  = local.name
  subnet_ids            = module.network.db_subnet_ids
  security_group_id     = module.security.db_sg_id
  instance_class        = var.db_instance_class
  multi_az              = var.db_multi_az
  backup_retention_days = var.db_backup_retention_days
  port                  = local.db_port
}

module "static_assets" {
  source     = "./modules/static_assets"
  name       = local.name
  static_dir = "${local.app_dir}/static"
}

module "loadbalancer" {
  source            = "./modules/loadbalancer"
  name              = local.name
  vpc_id            = module.network.vpc_id
  public_subnet_ids = module.network.public_subnet_ids
  alb_sg_id         = module.security.alb_sg_id
  app_port          = local.app_port
  enable_waf        = var.enable_waf
}

module "compute" {
  source             = "./modules/compute"
  name               = local.name
  region             = var.aws_region
  private_subnet_ids = module.network.app_subnet_ids
  app_sg_id          = module.security.app_sg_id
  target_group_arn   = module.loadbalancer.target_group_arn
  app_source_dir     = local.app_dir
  instance_type      = var.instance_type
  min_size           = var.asg_min_size
  max_size           = var.asg_max_size
  desired_capacity   = var.asg_desired_capacity
  cpu_target         = var.cpu_target
  db_host            = module.database.address
  db_port            = module.database.port
  db_name            = module.database.db_name
  db_secret_arn      = module.database.master_user_secret_arn
  static_url         = module.static_assets.static_url

  # Instances need outbound internet (via NAT) at boot to install packages.
  depends_on = [module.network]
}

module "dns" {
  count            = var.hosted_zone_name == "" ? 0 : 1
  source           = "./modules/dns"
  name             = local.name
  hosted_zone_name = var.hosted_zone_name
  subdomain        = var.app_subdomain
  alb_arn          = module.loadbalancer.alb_arn
  alb_dns_name     = module.loadbalancer.alb_dns_name
  alb_zone_id      = module.loadbalancer.alb_zone_id
  target_group_arn = module.loadbalancer.target_group_arn
}

module "monitoring" {
  source                  = "./modules/monitoring"
  name                    = local.name
  region                  = var.aws_region
  alarm_email             = var.alarm_email
  alb_arn_suffix          = module.loadbalancer.alb_arn_suffix
  target_group_arn_suffix = module.loadbalancer.target_group_arn_suffix
  asg_name                = module.compute.asg_name
  db_identifier           = module.database.identifier
  web_acl_name            = module.loadbalancer.web_acl_name
}
