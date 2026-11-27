# Remote state in S3 with native S3 locking (no DynamoDB table needed).
# bucket and region come from backend.hcl (created from the bootstrap output):
#   terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {
    key          = "webapp/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}
