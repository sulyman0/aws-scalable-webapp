output "asg_name" {
  value = aws_autoscaling_group.app.name
}

output "artifact_bucket" {
  value = aws_s3_bucket.artifacts.bucket
}

output "artifact_param_name" {
  value = aws_ssm_parameter.artifact_key.name
}

output "instance_role_name" {
  value = aws_iam_role.app.name
}
