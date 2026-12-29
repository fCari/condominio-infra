# Roles separados: ejecución ECS, tarea (app), pipeline de despliegue (OIDC). El rol de la KB vive en el módulo knowledge.
locals {
  kb_arn        = var.knowledge_base_arn
  model_arn     = "arn:aws:bedrock:${var.region}::foundation-model/${var.model_id}"
  profile_arn   = "arn:aws:bedrock:${var.region}:${var.account_id}:inference-profile/us.${var.model_id}"
  ecr_repo_arn  = "arn:aws:ecr:${var.region}:${var.account_id}:repository/${var.ecr_repository_name}"
  service_arn   = "arn:aws:ecs:${var.region}:${var.account_id}:service/${var.ecs_cluster_name}/${var.ecs_service_name}"
}

# ---- Secreto de la app (solo el contenedor; los VALORES se cargan con `make secrets`, nunca pasan por Terraform) ----
resource "aws_secretsmanager_secret" "app" {
  name                    = "${var.name}/app"
  description             = "JWT_SECRET, AUTH_RESIDENT_HASH, AUTH_ADMIN_HASH"
  recovery_window_in_days = 0
}

data "aws_iam_policy_document" "ecs_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
  }
}

# ---- 1) Rol de ejecución: lo usa ECS (no la app) para bajar la imagen, escribir logs y leer el secreto ----
resource "aws_iam_role" "ecs_execution" {
  name               = "${var.name}-ecs-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_trust.json
}

resource "aws_iam_role_policy_attachment" "ecs_execution" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

data "aws_iam_policy_document" "ecs_execution_secret" {
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.app.arn]
  }
}

resource "aws_iam_role_policy" "ecs_execution_secret" {
  name   = "read-app-secret"
  role   = aws_iam_role.ecs_execution.id
  policy = data.aws_iam_policy_document.ecs_execution_secret.json
}

# ---- 2) Rol de la tarea: permisos de la aplicación en runtime ----
resource "aws_iam_role" "ecs_task" {
  name               = "${var.name}-ecs-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_trust.json
}

data "aws_iam_policy_document" "ecs_task" {
  statement {
    sid       = "ListDocs"
    actions   = ["s3:ListBucket"]
    resources = [var.docs_bucket_arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["docs/*"]
    }
  }
  statement {
    sid       = "ObjectsDocs"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.docs_bucket_arn}/docs/*"]
  }
  statement {
    sid       = "ChatRetrieveAndGenerate"
    actions   = ["bedrock:RetrieveAndGenerate"] # la acción no admite restricción por recurso
    resources = ["*"]
  }
  statement {
    sid       = "KnowledgeBase"
    actions   = ["bedrock:Retrieve", "bedrock:StartIngestionJob", "bedrock:GetIngestionJob", "bedrock:ListIngestionJobs"]
    resources = [local.kb_arn]
  }
  statement {
    sid       = "GenerationModel"
    actions   = ["bedrock:InvokeModel"]
    resources = [local.model_arn, local.profile_arn, "arn:aws:bedrock:*::foundation-model/${var.model_id}"]
  }
}

resource "aws_iam_role_policy" "ecs_task" {
  name   = "app-runtime"
  role   = aws_iam_role.ecs_task.id
  policy = data.aws_iam_policy_document.ecs_task.json
}

# ---- 3) Rol del pipeline de aplicación (GitHub OIDC): solo ECR push + desplegar ESTE servicio ----
data "aws_iam_policy_document" "deploy_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.github_oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repository}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "deploy" {
  name                 = "${var.name}-github-deploy"
  assume_role_policy   = data.aws_iam_policy_document.deploy_trust.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "deploy" {
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid = "EcrPush"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage", "ecr:DescribeImages",
    ]
    resources = [local.ecr_repo_arn]
  }
  statement {
    sid       = "EcsTaskDefinitions"
    actions   = ["ecs:RegisterTaskDefinition", "ecs:DescribeTaskDefinition", "ecs:ListTasks", "ecs:DescribeTasks"]
    resources = ["*"] # estas acciones no admiten restricción por recurso
  }
  statement {
    sid       = "EcsService"
    actions   = ["ecs:UpdateService", "ecs:DescribeServices"]
    resources = [local.service_arn]
  }
  statement {
    sid       = "FindTaskIp"
    actions   = ["ec2:DescribeNetworkInterfaces"]
    resources = ["*"]
  }
  statement {
    sid       = "PassTaskRoles"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.ecs_execution.arn, aws_iam_role.ecs_task.arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "deploy" {
  name   = "deploy-app"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.deploy.json
}
