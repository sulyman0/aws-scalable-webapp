output "bucket_name" {
  value = aws_s3_bucket.static.bucket
}

output "distribution_id" {
  value = aws_cloudfront_distribution.this.id
}

output "domain_name" {
  value = aws_cloudfront_distribution.this.domain_name
}

output "static_url" {
  value = "https://${aws_cloudfront_distribution.this.domain_name}/static"
}
