# Full production-grade settings. Apply this only for the demo recording,
# then destroy: NAT Gateways and Multi-AZ RDS bill by the hour.
project_name = "webapp"
environment  = "dev"
aws_region   = "eu-central-1"

nat_type    = "gateway" # one managed NAT Gateway per AZ
db_multi_az = true      # standby database with automatic failover
enable_waf  = true

instance_type        = "t3.micro"
asg_min_size         = 2
asg_max_size         = 4
asg_desired_capacity = 2

# alarm_email      = "you@example.com"
# hosted_zone_name = "example.com"
