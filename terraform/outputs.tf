output "ecr_repository_url" {
  value = module.compute.ecr_repository_url
}
output "ecs_cluster_name" {
  value = module.compute.cluster_name
}
output "ecs_service_name" {
  value = module.compute.service_name
}
output "docs_bucket" {
  value = module.documents.bucket_name
}
output "knowledge_base_id" {
  value = module.knowledge.knowledge_base_id
}
output "data_source_id" {
  value = module.knowledge.data_source_id
}
output "vector_index_arn" {
  value = module.knowledge.vector_index_arn
}
output "app_secret_name" {
  description = "Secreto a poblar con `make secrets` (JWT_SECRET, AUTH_*_HASH)."
  value       = module.identity.app_secret_name
}
output "deploy_role_arn" {
  description = "Rol OIDC del pipeline de aplicación → variable de repo AWS_DEPLOY_ROLE_ARN."
  value       = module.identity.deploy_role_arn
}
output "log_group" {
  value = module.compute.log_group_name
}
output "how_to_find_public_ip" {
  value = "aws ecs list-tasks --cluster ${module.compute.cluster_name} --service-name ${module.compute.service_name} → describe-tasks → ENI → IP pública (https://<ip>:8080)"
}
