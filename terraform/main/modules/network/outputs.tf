output "vpc_id" {
  value = aws_vpc.this.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "app_subnet_ids" {
  value = aws_subnet.app[*].id
}

output "db_subnet_ids" {
  value = aws_subnet.db[*].id
}

output "nat_public_ips" {
  value = var.nat_type == "gateway" ? aws_eip.nat[*].public_ip : aws_instance.nat[*].public_ip
}
