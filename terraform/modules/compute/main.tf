resource "aws_ecr_repository" "app" {
  name                 = "${var.name}-app"
  image_tag_mutability = "IMMUTABLE" # tag = SHA del commit, no se reescribe
  force_delete         = true        # permite `terraform destroy` aunque tenga imágenes (entorno de laboratorio)

  image_scanning_configuration { scan_on_push = true }
  encryption_configuration { encryption_type = "AES256" }
}

resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Conservar las últimas 10 imágenes"
      selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 10 }
      action       = { type = "expire" }
    }]
  })
}

resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${var.name}"
  retention_in_days = var.log_retention_days
}

resource "aws_ecs_cluster" "this" {
  name = "${var.name}-cluster"
  setting {
    name  = "containerInsights"
    value = "disabled" # Container Insights tiene costo; las métricas básicas AWS/ECS bastan
  }
}

resource "aws_ecs_task_definition" "app" {
  family                   = "${var.name}-app"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = var.task_role_arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }

  container_definitions = jsonencode([{
    name                   = "app"
    image                  = "${aws_ecr_repository.app.repository_url}:${var.image_tag}"
    essential              = true
    readonlyRootFilesystem = true
    portMappings           = [{ containerPort = var.app_port, protocol = "tcp" }]

    environment = [
      { name = "APP_ENV", value = "prod" },
      { name = "PORT", value = tostring(var.app_port) },
      { name = "TLS_MODE", value = "selfsigned" },
      { name = "LOG_LEVEL", value = "info" },
      { name = "AWS_REGION", value = var.region },
      { name = "BEDROCK_MODE", value = "aws" },
      { name = "DOCS_BUCKET", value = var.docs_bucket },
      { name = "BEDROCK_KB_ID", value = var.knowledge_base_id },
      { name = "BEDROCK_DS_ID", value = var.data_source_id },
      { name = "BEDROCK_MODEL_ARN", value = var.model_arn },
    ]
    # Valores en Secrets Manager (no en el estado de Terraform): ECS los inyecta como variables de entorno.
    secrets = [
      { name = "JWT_SECRET", valueFrom = "${var.secret_arn}:JWT_SECRET::" },
      { name = "AUTH_RESIDENT_HASH", valueFrom = "${var.secret_arn}:AUTH_RESIDENT_HASH::" },
      { name = "AUTH_ADMIN_HASH", valueFrom = "${var.secret_arn}:AUTH_ADMIN_HASH::" },
    ]
    healthCheck = {
      command     = ["CMD", "/app/condo-api", "-healthcheck"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 20
    }
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.app.name
        "awslogs-region"        = var.region
        "awslogs-stream-prefix" = "app"
      }
    }
  }])
}

resource "aws_ecs_service" "app" {
  name            = "${var.name}-service"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.app.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = [var.security_group_id]
    assign_public_ip = true # sin NAT: la IP pública permite salir a ECR/Bedrock/S3 y recibir tráfico
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  deployment_minimum_healthy_percent = 0 # 1 sola tarea: se reemplaza (breve corte) en lugar de duplicar costo
  deployment_maximum_percent         = 100

  # DECISIÓN: el pipeline de aplicación (application.yml) registra nuevas revisiones de la task definition
  # con la imagen del commit y actualiza el service. Terraform es dueño de la *forma* del servicio, no de la
  # versión desplegada: sin ignore_changes, cada `apply` revertiría la imagen al tag inicial.
  # desired_count también se ignora para poder apagar/encender manualmente sin drift.
  lifecycle {
    ignore_changes = [task_definition, desired_count]
  }
}

# Alarmas básicas (sin acciones SNS para no generar costo; se ven en la consola de CloudWatch).
resource "aws_cloudwatch_metric_alarm" "cpu" {
  alarm_name          = "${var.name}-cpu-high"
  namespace           = "AWS/ECS"
  metric_name         = "CPUUtilization"
  dimensions          = { ClusterName = aws_ecs_cluster.this.name, ServiceName = aws_ecs_service.app.name }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
}

resource "aws_cloudwatch_metric_alarm" "memory" {
  alarm_name          = "${var.name}-memory-high"
  namespace           = "AWS/ECS"
  metric_name         = "MemoryUtilization"
  dimensions          = { ClusterName = aws_ecs_cluster.this.name, ServiceName = aws_ecs_service.app.name }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 2
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
}
