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

Necesitas Docker Desktop con integración WSL, GNU Make, AWS CLI v2 y un perfil con permisos para administrar los recursos del proyecto. OIDC es para GitHub Actions; desde tu PC usa el perfil AWS configurado en WSL. En tu WSL, `aws configure list-profiles` mostró `default` y `dev`; por eso los siguientes comandos usan `dev`, no `condo`.

En la terminal WSL, desde la raíz del proyecto:

    export ECR_REPOSITORY=condo-dev-app
    export ECS_CLUSTER=condo-dev-cluster
    export ECS_SERVICE=condo-dev-service
    export AWS_REGION=us-east-1
    export AWS_PROFILE=dev

Las variables `ECR_REPOSITORY`, `ECS_CLUSTER` y `ECS_SERVICE` identifican los recursos para comandos de despliegue de la aplicación. Los comandos `make tf-*` usan `AWS_PROFILE` y `AWS_REGION`; definir ECR/ECS no despliega la aplicación por sí solo.

Si quieres comprobar si `dev` usa SSO:

    aws configure get sso_start_url --profile dev
    aws configure get sso_session --profile dev

Si alguno de esos comandos muestra un valor, inicia o renueva la sesión SSO:

    aws sso login --profile dev

Exporta las credenciales del perfil para que Docker Compose pueda pasarlas al contenedor de Terraform y verifica la identidad:

    eval "$(aws configure export-credentials --profile dev --format env)"
    aws sts get-caller-identity

El último comando debe mostrar la cuenta AWS esperada. No guardes credenciales en archivos del proyecto. No necesitas configurar `AWS_DEPLOY_ROLE_ARN` en tu PC. El archivo `local-dev.ps1` es solo para PowerShell; no lo cargues desde WSL.

### Ejecutar Terraform directamente desde PowerShell

Si ejecutas `terraform` directamente (sin `make`), abre PowerShell en `terraform/`. Define el perfil y la región; si `dev` usa SSO y la sesión venció, inicia sesión. Comprueba que sea la cuenta esperada:

    $env:AWS_PROFILE = "dev"
    $env:AWS_REGION = "us-east-1"
    $env:AWS_DEFAULT_REGION = "us-east-1"
    aws sso login --profile dev
    aws sts get-caller-identity --profile dev

`aws sso login` solo aplica a perfiles SSO; omítelo si `dev` no usa SSO. `terraform init` también necesita recibir el nombre real del bucket de estado. No respondas `yes` al prompt `bucket`: especifica el bucket con `-backend-config`:

    terraform init -reconfigure -backend-config="bucket=condo-tfstate-<account-id>" -backend-config="region=us-east-1" -backend-config="key=condo-assistant/terraform.tfstate"
    terraform plan -var-file="envs/dev.tfvars" -out=tfplan
    terraform apply tfplan

Reemplaza `<account-id>` por tu ID de cuenta y confirma que el bucket ya exista. Para prod usa `envs/prod.tfvars` y la clave `condo-assistant/prod/terraform.tfstate`.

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
