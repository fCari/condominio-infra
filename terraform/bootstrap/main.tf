# BOOTSTRAP (se ejecuta UNA vez, con estado local): bucket de estado remoto + proveedor OIDC de GitHub + roles del pipeline de infraestructura.
# Es el problema del huevo y la gallina: el pipeline y el backend remoto no pueden crearse a sí mismos.
terraform {
  required_version = ">= 1.11.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.20"
    }
  }
}

variable "region" {
  type    = string
  default = "us-east-1"
}
variable "github_repository" {
  type = string
  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "Formato owner/repo."
  }
}

provider "aws" {
  region = var.region
  default_tags { tags = { Project = "condo-assistant", ManagedBy = "terraform-bootstrap" } }
}

data "aws_caller_identity" "current" {}
locals { account_id = data.aws_caller_identity.current.account_id }

resource "aws_s3_bucket" "state" {
  bucket = "condo-tfstate-${local.account_id}"
}
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# --- Rol de PLAN (pull requests): solo lectura + escribir el lock del estado ---
data "aws_iam_policy_document" "plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repository}:pull_request"]
    }
  }
}
resource "aws_iam_role" "tf_plan" {
  name               = "condo-github-tf-plan"
  assume_role_policy = data.aws_iam_policy_document.plan_trust.json
}
resource "aws_iam_role_policy_attachment" "tf_plan_ro" {
  role       = aws_iam_role.tf_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}
data "aws_iam_policy_document" "state_rw" {
  statement {
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.state.arn}/*"]
  }
  statement {
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }
}
resource "aws_iam_role_policy" "tf_plan_state" {
  name   = "state-rw"
  role   = aws_iam_role.tf_plan.id
  policy = data.aws_iam_policy_document.state_rw.json
}

# --- Rol de APPLY: solo desde el environment protegido "production" (aprobación manual) ---
data "aws_iam_policy_document" "apply_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repository}:environment:production"]
    }
  }
}
resource "aws_iam_role" "tf_apply" {
  name               = "condo-github-tf-apply"
  assume_role_policy = data.aws_iam_policy_document.apply_trust.json
}
# Trade-off documentado: crear IAM/Bedrock/S3 Vectors/ECS requiere amplios permisos. Se acota por: confianza OIDC
# a un único environment protegido + cuenta de laboratorio. En producción real, sustituir por una policy a medida.
resource "aws_iam_role_policy_attachment" "tf_apply_power" {
  role       = aws_iam_role.tf_apply.name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}
resource "aws_iam_role_policy_attachment" "tf_apply_iam" {
  role       = aws_iam_role.tf_apply.name
  policy_arn = "arn:aws:iam::aws:policy/IAMFullAccess"
}

output "state_bucket" { value = aws_s3_bucket.state.id }
output "github_oidc_provider_arn" { value = aws_iam_openid_connect_provider.github.arn }
output "tf_plan_role_arn" { value = aws_iam_role.tf_plan.arn }
output "tf_apply_role_arn" { value = aws_iam_role.tf_apply.arn }
