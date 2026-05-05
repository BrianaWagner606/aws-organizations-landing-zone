variable "aws_region"              { default = "us-east-1" }
variable "dev_account_email"        { description = "Email for the dev member account" }
variable "prod_account_email"       { description = "Email for the prod member account" }
variable "security_account_email"   { description = "Email for the security tooling account" }
variable "cloudtrail_bucket"        { description = "S3 bucket name for org-level CloudTrail logs" }
variable "approved_regions"         {
  default     = ["us-east-1", "us-west-2"]
  description = "Regions allowed in workload accounts"
}
