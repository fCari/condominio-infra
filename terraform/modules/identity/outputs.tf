output "ecs_execution_role_arn" { value = aws_iam_role.ecs_execution.arn }
output "ecs_task_role_arn" { value = aws_iam_role.ecs_task.arn }
output "deploy_role_arn" { value = aws_iam_role.deploy.arn }
output "app_secret_arn" { value = aws_secretsmanager_secret.app.arn }
output "app_secret_name" { value = aws_secretsmanager_secret.app.name }
