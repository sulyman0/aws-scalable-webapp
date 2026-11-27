output "app_url" {
  description = "Open this in a browser."
  value       = var.hosted_zone_name == "" ? "http://${module.loadbalancer.alb_dns_name}" : module.dns[0].app_url
}

output "alb_dns_name" {
  value = module.loadbalancer.alb_dns_name
}

output "cloudfront_domain" {
  value = module.static_assets.domain_name
}

output "cloudfront_distribution_id" {
  value = module.static_assets.distribution_id
}

output "static_bucket" {
  value = module.static_assets.bucket_name
}

output "artifact_bucket" {
  value = module.compute.artifact_bucket
}

output "artifact_param_name" {
  value = module.compute.artifact_param_name
}

output "asg_name" {
  value = module.compute.asg_name
}

output "db_endpoint" {
  value = "${module.database.address}:${module.database.port}"
}

output "db_secret_arn" {
  value = module.database.master_user_secret_arn
}

output "nat_mode" {
  value = "${var.nat_type} (public IPs: ${join(", ", module.network.nat_public_ips)})"
}

output "sns_topic_arn" {
  value = module.monitoring.sns_topic_arn
}

output "dashboard_url" {
  value = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards/dashboard/${module.monitoring.dashboard_name}"
}
