variable "name" { type = string }
variable "region" { type = string }
variable "account_id" { type = string }
variable "docs_bucket" { type = string }
variable "docs_bucket_arn" { type = string }

variable "chunk_tokens" {
  type    = number
  default = 300
  validation {
    condition     = var.chunk_tokens >= 20 && var.chunk_tokens <= 8192
    error_message = "chunk_tokens fuera de rango."
  }
}
variable "chunk_overlap" {
  type    = number
  default = 20
  validation {
    condition     = var.chunk_overlap >= 1 && var.chunk_overlap <= 99
    error_message = "chunk_overlap debe estar entre 1 y 99 (%)."
  }
}
