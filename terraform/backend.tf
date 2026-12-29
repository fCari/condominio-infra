# Estado remoto en S3 con bloqueo nativo (use_lockfile, Terraform >= 1.11; sin DynamoDB).
# El bucket lo crea infra/bootstrap. Se pasa por CLI para no hardcodear cuentas:
#   make tf-init BACKEND_BUCKET=condo-tfstate-<account-id>
terraform {
  backend "s3" {
    key          = "condo-assistant/terraform.tfstate"
    use_lockfile = true
    encrypt      = true
  }
}
