# Budget-friendly settings: everything works, a few production features are
# downgraded to save money. See README "Cost and free tier".
project_name = "webapp"
environment  = "dev"
aws_region   = "eu-central-1"

nat_type    = "instance" # single NAT EC2 instead of NAT Gateways
db_multi_az = false      # single-AZ database
enable_waf  = true

instance_type        = "t3.micro"
asg_min_size         = 2
asg_max_size         = 4
asg_desired_capacity = 2

# alarm_email      = "you@example.com"
# hosted_zone_name = "example.com"   # only if you own a domain in Route 53
