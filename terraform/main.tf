provider "aws" {
  region = var.region
  default_tags {
    tags = merge({ Project = "condo-assistant", Environment = var.environment, ManagedBy = "terraform" }, var.tags)
  }
}

data "aws_caller_identity" "current" {}

locals {
  name       = "${var.project}-${var.environment}"
  account_id = data.aws_caller_identity.current.account_id
}

module "network" {
  source        = "./modules/network"
  name          = local.name
  region        = var.region
  allowed_cidrs = var.allowed_cidrs
  app_port      = 8080
}

module "documents" {
  source     = "./modules/documents"
  name       = local.name
  account_id = local.account_id
}

module "knowledge" {
  source        = "./modules/knowledge"
  name          = local.name
  region        = var.region
  account_id    = local.account_id
  docs_bucket   = module.documents.bucket_name
  docs_bucket_arn = module.documents.bucket_arn
  chunk_tokens  = 300
  chunk_overlap = 20
}

module "identity" {
  source                   = "./modules/identity"
  name                     = local.name
  region                   = var.region
  account_id               = local.account_id
  docs_bucket_arn          = module.documents.bucket_arn
  knowledge_base_arn       = module.knowledge.knowledge_base_arn
  model_id                 = var.model_id
  github_repository        = var.github_repository
  github_oidc_provider_arn = var.github_oidc_provider_arn
  ecr_repository_name      = "${local.name}-app"
  ecs_cluster_name         = "${local.name}-cluster"
  ecs_service_name         = "${local.name}-service"
  log_group_name           = "/ecs/${local.name}"
}

module "compute" {
  source                 = "./modules/compute"
  name                   = local.name
  region                 = var.region
  subnet_ids             = module.network.public_subnet_ids
  security_group_id      = module.network.app_security_group_id
  execution_role_arn     = module.identity.ecs_execution_role_arn
  task_role_arn          = module.identity.ecs_task_role_arn
  secret_arn             = module.identity.app_secret_arn
  cpu_architecture       = var.cpu_architecture
  image_tag              = var.bootstrap_image_tag
  desired_count          = var.desired_count
  log_retention_days     = var.log_retention_days
  app_port               = 8080
  docs_bucket            = module.documents.bucket_name
  knowledge_base_id      = module.knowledge.knowledge_base_id
  data_source_id         = module.knowledge.data_source_id
  model_arn              = "arn:aws:bedrock:${var.region}::foundation-model/${var.model_id}"
}

module "budget" {
  source       = "./modules/budget"
  name         = local.name
  limit_usd    = var.budget_limit_usd
  emails       = var.budget_emails
}
