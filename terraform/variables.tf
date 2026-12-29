variable "region" {
  description = "Región AWS (Bedrock + S3 Vectors + Nova Lite)."
  type        = string
  default     = "us-east-1"
  validation {
    condition     = var.region == "us-east-1"
    error_message = "El proyecto está diseñado y presupuestado para us-east-1."
  }
}

variable "project" {
  description = "Prefijo de nombres."
  type        = string
  default     = "condo"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,15}$", var.project))
    error_message = "project: minúsculas, números y guiones (3-16 caracteres)."
  }
}

variable "environment" {
  type    = string
  default = "dev"
  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment debe ser dev o prod."
  }
}

variable "allowed_cidrs" {
  description = "CIDRs con acceso al puerto de la app. Usa tu IP /32; 0.0.0.0/0 expone la demo a Internet."
  type        = list(string)
  validation {
    condition     = length(var.allowed_cidrs) > 0 && alltrue([for c in var.allowed_cidrs : can(cidrhost(c, 0))])
    error_message = "allowed_cidrs debe contener CIDRs válidos."
  }
}

variable "cpu_architecture" {
  description = "X86_64 o ARM64 (debe coincidir con la plataforma con que se construye la imagen)."
  type        = string
  default     = "X86_64"
  validation {
    condition     = contains(["X86_64", "ARM64"], var.cpu_architecture)
    error_message = "cpu_architecture: X86_64 o ARM64."
  }
}

variable "bootstrap_image_tag" {
  description = "Tag inicial de la imagen. Luego el pipeline de aplicación controla la versión desplegada."
  type        = string
  default     = "bootstrap"
}

variable "desired_count" {
  description = "Tareas Fargate. 0 = apagado (sin costo de cómputo)."
  type        = number
  default     = 1
  validation {
    condition     = var.desired_count >= 0 && var.desired_count <= 3
    error_message = "desired_count entre 0 y 3."
  }
}

variable "budget_limit_usd" {
  type    = number
  default = 5
  validation {
    condition     = var.budget_limit_usd > 0
    error_message = "El presupuesto debe ser positivo."
  }
}

variable "budget_emails" {
  description = "Correos para alertas de AWS Budgets."
  type        = list(string)
  validation {
    condition     = length(var.budget_emails) > 0
    error_message = "Define al menos un correo para las alertas."
  }
}

variable "github_repository" {
  description = "owner/repo autorizado a asumir el rol de despliegue de la aplicación vía OIDC."
  type        = string
  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "Formato esperado: owner/repo."
  }
}

variable "github_oidc_provider_arn" {
  description = "ARN del proveedor OIDC de GitHub (lo crea infra/bootstrap; ver output)."
  type        = string
}

variable "model_id" {
  description = "Modelo de generación."
  type        = string
  default     = "amazon.nova-lite-v1:0"
}

variable "log_retention_days" {
  type    = number
  default = 7
}

variable "tags" {
  type    = map(string)
  default = {}
}
