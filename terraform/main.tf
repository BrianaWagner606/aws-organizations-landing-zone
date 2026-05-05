locals {
  account_id = data.aws_caller_identity.current.account_id
}

# ── AWS Organizations ─────────────────────────────────────────────────────────

resource "aws_organizations_organization" "org" {
  aws_service_access_principals = [
    "cloudtrail.amazonaws.com",      # org-level CloudTrail
    "guardduty.amazonaws.com",       # delegated GuardDuty admin
    "securityhub.amazonaws.com",     # delegated Security Hub admin
    "sso.amazonaws.com",             # IAM Identity Center (SSO)
    "config.amazonaws.com",          # delegated Config aggregator
    "cost-optimization-hub.bcm.amazonaws.com",
  ]

  enabled_policy_types = [
    "SERVICE_CONTROL_POLICY",
    "TAG_POLICY",
  ]

  feature_set = "ALL"  # required for SCPs and consolidated billing
}

# ── Organizational Units ──────────────────────────────────────────────────────

resource "aws_organizations_organizational_unit" "security" {
  name      = "Security"
  parent_id = aws_organizations_organization.org.roots[0].id
}

resource "aws_organizations_organizational_unit" "infrastructure" {
  name      = "Infrastructure"
  parent_id = aws_organizations_organization.org.roots[0].id
}

resource "aws_organizations_organizational_unit" "workloads" {
  name      = "Workloads"
  parent_id = aws_organizations_organization.org.roots[0].id
}

resource "aws_organizations_organizational_unit" "development" {
  name      = "Development"
  parent_id = aws_organizations_organizational_unit.workloads.id
}

resource "aws_organizations_organizational_unit" "production" {
  name      = "Production"
  parent_id = aws_organizations_organizational_unit.workloads.id
}

# ── Member Accounts ───────────────────────────────────────────────────────────

resource "aws_organizations_account" "security" {
  name      = "security-tooling"
  email     = var.security_account_email
  parent_id = aws_organizations_organizational_unit.security.id

  # Prevent Terraform from closing the account on destroy
  close_on_deletion = false
}

resource "aws_organizations_account" "dev" {
  name      = "workloads-dev"
  email     = var.dev_account_email
  parent_id = aws_organizations_organizational_unit.development.id

  close_on_deletion = false
}

resource "aws_organizations_account" "prod" {
  name      = "workloads-prod"
  email     = var.prod_account_email
  parent_id = aws_organizations_organizational_unit.production.id

  close_on_deletion = false
}

# ── Service Control Policies ──────────────────────────────────────────────────

resource "aws_organizations_policy" "deny_root_access" {
  name        = "deny-root-access"
  description = "Block all API calls from the root user in any account"
  type        = "SERVICE_CONTROL_POLICY"
  content     = file("${path.root}/../scps/deny_root_access.json")
}

resource "aws_organizations_policy" "require_mfa_for_iam" {
  name        = "require-mfa-for-iam"
  description = "Deny IAM mutations without MFA session"
  type        = "SERVICE_CONTROL_POLICY"
  content     = file("${path.root}/../scps/require_mfa_for_iam.json")
}

resource "aws_organizations_policy" "deny_disable_guardduty" {
  name        = "deny-disable-guardduty"
  description = "Prevent member accounts from disabling GuardDuty"
  type        = "SERVICE_CONTROL_POLICY"
  content     = file("${path.root}/../scps/deny_disable_guardduty.json")
}

resource "aws_organizations_policy" "deny_cloudtrail_delete" {
  name        = "deny-cloudtrail-delete"
  description = "Prevent deletion or modification of CloudTrail trails"
  type        = "SERVICE_CONTROL_POLICY"
  content     = file("${path.root}/../scps/deny_cloudtrail_delete.json")
}

resource "aws_organizations_policy" "deny_region_restriction" {
  name        = "deny-region-restriction"
  description = "Restrict resource creation to approved regions only"
  type        = "SERVICE_CONTROL_POLICY"
  content     = file("${path.root}/../scps/deny_region_restriction.json")
}

resource "aws_organizations_policy" "deny_s3_public_access" {
  name        = "deny-s3-public-access"
  description = "Block all S3 public access grants in production"
  type        = "SERVICE_CONTROL_POLICY"
  content     = file("${path.root}/../scps/deny_s3_public_access.json")
}

resource "aws_organizations_policy" "deny_delete_vpc_flowlogs" {
  name        = "deny-delete-vpc-flowlogs"
  description = "Protect VPC Flow Logs and CloudWatch log groups in production"
  type        = "SERVICE_CONTROL_POLICY"
  content     = file("${path.root}/../scps/deny_delete_vpc_flowlogs.json")
}

# ── SCP Attachments ───────────────────────────────────────────────────────────

# Root-level: apply to every account in the org
resource "aws_organizations_policy_attachment" "deny_root_access_root" {
  policy_id = aws_organizations_policy.deny_root_access.id
  target_id = aws_organizations_organization.org.roots[0].id
}

resource "aws_organizations_policy_attachment" "require_mfa_root" {
  policy_id = aws_organizations_policy.require_mfa_for_iam.id
  target_id = aws_organizations_organization.org.roots[0].id
}

# Workloads OU: all workload accounts (dev + prod)
resource "aws_organizations_policy_attachment" "deny_guardduty_workloads" {
  policy_id = aws_organizations_policy.deny_disable_guardduty.id
  target_id = aws_organizations_organizational_unit.workloads.id
}

resource "aws_organizations_policy_attachment" "deny_cloudtrail_workloads" {
  policy_id = aws_organizations_policy.deny_cloudtrail_delete.id
  target_id = aws_organizations_organizational_unit.workloads.id
}

resource "aws_organizations_policy_attachment" "deny_region_workloads" {
  policy_id = aws_organizations_policy.deny_region_restriction.id
  target_id = aws_organizations_organizational_unit.workloads.id
}

# Production OU: extra guardrails for prod
resource "aws_organizations_policy_attachment" "deny_s3_public_prod" {
  policy_id = aws_organizations_policy.deny_s3_public_access.id
  target_id = aws_organizations_organizational_unit.production.id
}

resource "aws_organizations_policy_attachment" "deny_flowlogs_prod" {
  policy_id = aws_organizations_policy.deny_delete_vpc_flowlogs.id
  target_id = aws_organizations_organizational_unit.production.id
}

# ── Cost Allocation Tags ───────────────────────────────────────────────────────

resource "aws_organizations_delegated_administrator" "cost" {
  account_id        = aws_organizations_account.security.id
  service_principal = "cost-optimization-hub.bcm.amazonaws.com"
}

# ── Organization-Level CloudTrail ────────────────────────────────────────────

resource "aws_cloudtrail" "org_trail" {
  name                          = "org-cloudtrail"
  s3_bucket_name                = var.cloudtrail_bucket
  is_organization_trail         = true    # captures ALL accounts in the org
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true    # detect tampering with log files

  event_selector {
    read_write_type           = "All"
    include_management_events = true

    data_resource {
      type   = "AWS::S3::Object"
      values = ["arn:aws:s3:::"]          # log all S3 object-level access
    }
  }
}
