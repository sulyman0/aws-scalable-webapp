output "app_url" {
  value = "https://${local.fqdn}"
}

output "health_check_id" {
  value = aws_route53_health_check.app.id
}
