# aws-organizations-landing-zone

A production-style **AWS Organizations** landing zone with multi-account structure, **Service Control Policies (SCPs)**, and governance guardrails — all managed via Terraform.

> **Note:** This Terraform configuration must be applied from the **AWS Organizations management account**. It cannot be applied from a member account. The code is structured as a reference implementation demonstrating enterprise AWS governance patterns.

---

## Architecture

```
Management Account (root)
├── Root
│   └── SCPs applied at root:
│       ├── deny-root-access.json          ← block all root user API calls
│       └── require-mfa-for-iam.json       ← deny sensitive actions without MFA
│
├── Organizational Unit: Security
│   └── Security Tooling Account           ← GuardDuty, Security Hub, centralized logging
│
├── Organizational Unit: Infrastructure
│   └── Shared Services Account            ← Transit Gateway, DNS, ECR, artifact repos
│
├── Organizational Unit: Workloads
│   ├── Development OU
│   │   └── Dev Account
│   │       └── SCPs: deny-disable-guardduty, deny-cloudtrail-delete, region-restrict
│   └── Production OU
│       └── Prod Account
│           └── SCPs: deny-disable-guardduty, deny-cloudtrail-delete, region-restrict
│               + deny-delete-vpc-flowlogs, deny-s3-public-access
```

---

## Service Control Policies

| SCP | Applied At | Purpose |
|---|---|---|
| `deny-root-access` | Root | Block all API calls from root user |
| `require-mfa-for-iam` | Root | Deny IAM mutations without MFA |
| `deny-disable-guardduty` | Workloads OU | Prevent disabling threat detection |
| `deny-cloudtrail-delete` | Workloads OU | Protect audit trail integrity |
| `deny-region-restriction` | Workloads OU | Limit to approved regions only |
| `deny-s3-public-access` | Production OU | Block all S3 public access in prod |
| `deny-delete-vpc-flowlogs` | Production OU | Protect network audit logs |

---

## Stack

| Layer | Technology |
|---|---|
| Account governance | AWS Organizations (OUs, accounts) |
| Guardrails | Service Control Policies (SCPs) |
| Audit | CloudTrail (organization-level trail) |
| Billing | Consolidated billing, Cost Allocation Tags |
| IaC | Terraform (aws_organizations_* resources) |

---

## Repository Structure

```
aws-organizations-landing-zone/
├── scps/
│   ├── deny_root_access.json
│   ├── require_mfa_for_iam.json
│   ├── deny_disable_guardduty.json
│   ├── deny_cloudtrail_delete.json
│   ├── deny_region_restriction.json
│   ├── deny_s3_public_access.json
│   └── deny_delete_vpc_flowlogs.json
├── terraform/
│   ├── providers.tf
│   ├── variables.tf
│   ├── main.tf           # Organizations, OUs, SCPs, CloudTrail, Cost Tags
│   └── outputs.tf
├── README.md
└── .gitignore
```

---

## Deployment

### Prerequisites
- AWS CLI configured for the **management account** (root)
- `terraform` >= 1.5.0
- AWS Organizations not yet enabled (or already enabled — Terraform handles both)

```bash
cd terraform/
terraform init
terraform apply \
  -var="dev_account_email=dev@yourcompany.com" \
  -var="prod_account_email=prod@yourcompany.com" \
  -var="security_account_email=security@yourcompany.com" \
  -var="cloudtrail_bucket=your-org-cloudtrail-bucket"
```

> Account creation via Terraform triggers AWS to send verification emails. New accounts take 5–15 minutes to provision.

---

## Key Design Decisions

**SCPs are DENY-only guardrails** — they restrict what member accounts can do. They do not grant permissions. IAM policies in each account still control what's allowed within the SCP guardrails.

**Root SCP deny-root-access** — even the root user in member accounts cannot make API calls. This is the single most impactful security control in an AWS Organization.

**Organization-level CloudTrail** — a single trail captures API activity from every account in the org, delivered to a centralized S3 bucket in the Security account that member accounts cannot delete (SCP-enforced).

**Region restriction SCP** — limits all resource creation to approved regions (us-east-1, us-west-2 by default), preventing shadow IT and cost surprises in unexpected regions.
