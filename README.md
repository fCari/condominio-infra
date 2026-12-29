# condominio-infra
Terraform (AWS), entorno local y documentación. Repos hermanos: `condominio-frontend` y `condominio-backend`.

    terraform/        raíz + modules/ (network, documents, knowledge, compute, identity, budget), bootstrap/, envs/
    local/            docker compose de desarrollo, LocalStack y mock de Bedrock
    knowledge-docs/   documentos de ejemplo del asistente
    scripts/  docs/
    legacy/           archivos archivados de una implementación anterior; no forman parte del despliegue actual

## Local
Clona los tres repos en la misma carpeta y ejecuta (frontend :4200, API :8080):

    docker compose -f local/docker-compose.yml up -d --build --wait
    docker compose -f local/docker-compose.yml down

Estos comandos levantan y detienen el entorno local; no despliegan a AWS ni tienen un modo de producción.

Usuarios de desarrollo: `admin`/`admin123`, `resident`/`resident123`.

## AWS (Terraform)

Completa `terraform/envs/dev.tfvars` y/o `terraform/envs/prod.tfvars` copiando las plantillas `.example`. El bucket de estado debe existir; el bootstrap que lo crea se ejecuta una sola vez. Si el proveedor OIDC de GitHub ya existe en AWS, no vuelvas a aplicar el bootstrap sin resolver primero ese recurso en el estado de Terraform.

### Ejecutar desde WSL

Necesitas AWS CLI v2, Terraform y un perfil con permisos para administrar los recursos del proyecto. OIDC es para GitHub Actions; desde WSL usa el perfil `dev` que ya está configurado allí.

Desde la raíz del proyecto, carga las variables Bash:

    source ./local-dev.sh

El archivo define `AWS_PROFILE`, regiones, nombres de recursos ECR/ECS y `TF_CLI_ARGS_init` con bucket, región y clave de estado. Los valores ECR/ECS solo sirven para comandos de despliegue de la aplicación; por sí solos no la despliegan.

Si `dev` es un perfil SSO y la sesión venció, inicia sesión. Después comprueba la cuenta:

    aws sso login --profile dev
    aws sts get-caller-identity

Si `dev` no usa SSO, omite `aws sso login`. Desde la raíz, ejecuta Terraform así:

    cd terraform
    terraform init -reconfigure
    terraform plan -var-file="envs/dev.tfvars" -out=tfplan
    terraform apply tfplan

El bucket configurado en `local-dev.sh` debe existir. Si el nombre real es diferente, corrígelo en ese archivo. No necesitas configurar `AWS_DEPLOY_ROLE_ARN` en WSL. `local-dev.ps1` es solo para PowerShell.

### Ejecutar Terraform directamente desde PowerShell

El archivo local `local-dev.ps1` define el perfil, las regiones y `TF_CLI_ARGS_init`, que entrega a `terraform init` el bucket S3, la región y la clave de estado. Cárgalo desde la raíz del proyecto:

    . .\local-dev.ps1
    aws sts get-caller-identity --profile dev

Si el perfil `dev` usa SSO y la sesión venció, ejecuta `aws sso login --profile dev` antes de verificar la identidad. Luego, desde `terraform/`, ejecuta:

    terraform init -reconfigure
    terraform plan -var-file="envs/dev.tfvars" -out=tfplan
    terraform apply tfplan

El bucket configurado en `local-dev.ps1` debe existir en tu cuenta. No escribas `yes` cuando Terraform pregunte el nombre del bucket: usa el bucket real creado por el bootstrap. Para prod, configura `TF_CLI_ARGS_init` con la clave `condo-assistant/prod/terraform.tfstate` y planifica con `envs/prod.tfvars`.

Reemplaza `<account-id>` por tu ID de cuenta AWS. Planifica y revisa los cambios antes de aplicar:

    # Dev
    make tf-init ENV=dev BACKEND_BUCKET=condo-tfstate-<account-id>
    make tf-plan ENV=dev
    make tf-apply ENV=dev

    # Prod
    make tf-init ENV=prod BACKEND_BUCKET=condo-tfstate-<account-id>
    make tf-plan ENV=prod
    make tf-apply ENV=prod

`ENV` selecciona el archivo `envs/<ENV>.tfvars` y una clave de estado separada. Para cargar los secretos de la aplicación después de aplicar Terraform:

    make secrets

`github_repository`: en `bootstrap.tfvars` es el repo de **infra**; en `envs/*.tfvars` es el del **backend**.

## Variables de GitHub Actions

En el repositorio GitHub **`condominio-infra`**, abre **Settings → Secrets and variables → Actions → Variables** y agrega:

| Nombre (Name) | Valor (Value) |
| --- | --- |
| `AWS_TF_PLAN_ROLE_ARN` | Output `tf_plan_role_arn` de `make tf-bootstrap`. |
| `AWS_TF_APPLY_ROLE_ARN` | Output `tf_apply_role_arn` de `make tf-bootstrap`. |
| `TF_STATE_BUCKET` | Output `state_bucket` de `make tf-bootstrap`. |
| `TF_VARS_DEV` | Contenido completo de `terraform/envs/dev.tfvars`, sin secretos. |

## Pendiente antes de desplegar
1. El health check en `modules/compute/main.tf` debe usar el comando de verificación de salud que soporte el backend actual.
2. `readonlyRootFilesystem = true` con `TLS_MODE=selfsigned`: confirma que el backend tenga acceso de escritura a `/tmp`.
3. Terraform define un solo contenedor; falta publicar el frontend (por ejemplo, como segundo contenedor o mediante S3 + CloudFront).

Revisa que las instrucciones de `docs/` y el diagrama coincidan con la implementación y los comandos actuales antes de usarlos.




source ./local-dev.sh
# Solo si el perfil dev usa SSO:
aws sso login --profile dev
aws sts get-caller-identity

cd terraform
terraform init -reconfigure
terraform plan -var-file="envs/dev.tfvars" -out=tfplan
terraform apply tfplan