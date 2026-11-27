locals {
  az_count     = length(var.azs)
  public_cidrs = [for i in range(local.az_count) : cidrsubnet(var.vpc_cidr, 8, i)]      # 10.0.0.0/24, 10.0.1.0/24
  app_cidrs    = [for i in range(local.az_count) : cidrsubnet(var.vpc_cidr, 8, i + 10)] # 10.0.10.0/24, 10.0.11.0/24
  db_cidrs     = [for i in range(local.az_count) : cidrsubnet(var.vpc_cidr, 8, i + 20)] # 10.0.20.0/24, 10.0.21.0/24
  use_nat_gw   = var.nat_type == "gateway"
  use_nat_ec2  = var.nat_type == "instance"
}

# ------------------------------------------------------------------ VPC ---
resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.name}-vpc" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-igw" }
}

# -------------------------------------------------------------- subnets ---
resource "aws_subnet" "public" {
  count                   = local.az_count
  vpc_id                  = aws_vpc.this.id
  cidr_block              = local.public_cidrs[count.index]
  availability_zone       = var.azs[count.index]
  map_public_ip_on_launch = true
  tags                    = { Name = "${var.name}-public-${var.azs[count.index]}", Tier = "public" }
}

resource "aws_subnet" "app" {
  count             = local.az_count
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.app_cidrs[count.index]
  availability_zone = var.azs[count.index]
  tags              = { Name = "${var.name}-app-${var.azs[count.index]}", Tier = "private-app" }
}

resource "aws_subnet" "db" {
  count             = local.az_count
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.db_cidrs[count.index]
  availability_zone = var.azs[count.index]
  tags              = { Name = "${var.name}-db-${var.azs[count.index]}", Tier = "private-db" }
}

# --------------------------------------------------------- public routes ---
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-public-rt" }
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  count          = local.az_count
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ------------------------------------------- NAT option 1: NAT Gateway(s) ---
# Production-grade: managed, one per AZ so losing an AZ doesn't cut egress.
# Not free: each gateway bills per hour plus per GB processed.
resource "aws_eip" "nat" {
  count  = local.use_nat_gw ? local.az_count : 0
  domain = "vpc"
  tags   = { Name = "${var.name}-nat-eip-${var.azs[count.index]}" }
}

resource "aws_nat_gateway" "this" {
  count         = local.use_nat_gw ? local.az_count : 0
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id
  tags          = { Name = "${var.name}-natgw-${var.azs[count.index]}" }
  depends_on    = [aws_internet_gateway.this]
}

# ---------------------------------------- NAT option 2: NAT instance (cheap) ---
# A single small EC2 instance doing NAT with iptables. Fine for a learning
# project; it is a single point of failure for outbound traffic only.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_security_group" "nat" {
  count       = local.use_nat_ec2 ? 1 : 0
  name_prefix = "${var.name}-nat-"
  description = "NAT instance: accept traffic from inside the VPC"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.name}-nat-sg" }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "nat_from_vpc" {
  count             = local.use_nat_ec2 ? 1 : 0
  security_group_id = aws_security_group.nat[0].id
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "-1"
  description       = "All traffic from the VPC"
}

resource "aws_vpc_security_group_egress_rule" "nat_out" {
  count             = local.use_nat_ec2 ? 1 : 0
  security_group_id = aws_security_group.nat[0].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Forward to the internet"
}

resource "aws_instance" "nat" {
  count                       = local.use_nat_ec2 ? 1 : 0
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.nat_instance_type
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.nat[0].id]
  associate_public_ip_address = true
  source_dest_check           = false # required for an instance that forwards packets
  user_data                   = file("${path.module}/nat_user_data.sh")
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
  }

  tags = { Name = "${var.name}-nat-instance" }

  lifecycle {
    ignore_changes = [ami] # don't replace the NAT box every time AWS publishes a new AMI
  }
}

# ---------------------------------------------------- private app routes ---
resource "aws_route_table" "app" {
  count  = local.az_count
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-app-rt-${var.azs[count.index]}" }
}

resource "aws_route" "app_via_nat_gateway" {
  count                  = local.use_nat_gw ? local.az_count : 0
  route_table_id         = aws_route_table.app[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.this[count.index].id
}

resource "aws_route" "app_via_nat_instance" {
  count                  = local.use_nat_ec2 ? local.az_count : 0
  route_table_id         = aws_route_table.app[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  network_interface_id   = aws_instance.nat[0].primary_network_interface_id
}

resource "aws_route_table_association" "app" {
  count          = local.az_count
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.app[count.index].id
}

# ------------------------------------------------- private DB routes ---
# No route to the internet at all: the database tier is fully isolated.
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-db-rt" }
}

resource "aws_route_table_association" "db" {
  count          = local.az_count
  subnet_id      = aws_subnet.db[count.index].id
  route_table_id = aws_route_table.db.id
}

# S3 gateway endpoint: free, and keeps artifact downloads off the NAT.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = concat(aws_route_table.app[*].id, [aws_route_table.db.id])
  tags              = { Name = "${var.name}-s3-endpoint" }
}

# ------------------------------------------------------- NACL (DB tier) ---
# Stateless second layer behind the DB security group: the DB subnets only
# talk PostgreSQL with the app subnets (plus each other for Multi-AZ).
resource "aws_network_acl" "db" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = aws_subnet.db[*].id
  tags       = { Name = "${var.name}-db-nacl" }

  dynamic "ingress" {
    for_each = local.app_cidrs
    content {
      rule_no    = 100 + ingress.key
      protocol   = "tcp"
      action     = "allow"
      cidr_block = ingress.value
      from_port  = var.db_port
      to_port    = var.db_port
    }
  }

  dynamic "ingress" {
    for_each = local.db_cidrs
    content {
      rule_no    = 200 + ingress.key
      protocol   = "-1"
      action     = "allow"
      cidr_block = ingress.value
      from_port  = 0
      to_port    = 0
    }
  }

  # Return traffic to the app tier goes to ephemeral ports (NACLs are stateless).
  dynamic "egress" {
    for_each = local.app_cidrs
    content {
      rule_no    = 100 + egress.key
      protocol   = "tcp"
      action     = "allow"
      cidr_block = egress.value
      from_port  = 1024
      to_port    = 65535
    }
  }

  dynamic "egress" {
    for_each = local.db_cidrs
    content {
      rule_no    = 200 + egress.key
      protocol   = "-1"
      action     = "allow"
      cidr_block = egress.value
      from_port  = 0
      to_port    = 0
    }
  }
}
