$env:ECR_REPOSITORY = "condo-dev-app"
$env:ECS_CLUSTER = "condo-dev-cluster"
$env:ECS_SERVICE = "condo-dev-service"
$env:AWS_REGION = "us-east-1"
$env:AWS_DEFAULT_REGION = "us-east-1"
$env:AWS_PROFILE = "dev"
$env:TF_CLI_ARGS_init = '-backend-config="bucket=condo-tfstate-526106069320" -backend-config="region=us-east-1" -backend-config="key=condo-assistant/terraform.tfstate"'