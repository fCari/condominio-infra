variable "name" { type = string }
variable "region" { type = string }
variable "app_port" { type = number }
variable "allowed_cidrs" { type = list(string) }
