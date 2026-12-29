#!/usr/bin/env bash
# Carga JWT_SECRET y los hashes bcrypt en Secrets Manager. Los valores NO pasan por Terraform ni quedan en el estado.
# Se ejecuta en el host (solo necesita Docker): hashea dentro del contenedor del backend y sube con el contenedor awscli.
set -euo pipefail
cd "$(dirname "$0")/.."
TOOLS="docker compose -f docker-compose.tools.yml"
SECRET_NAME=$($TOOLS run --rm -T terraform output -raw app_secret_name)

hash() { printf '%s\n' "$1" | docker compose run --rm -T --no-deps --entrypoint sh backend -c 'go mod tidy >/dev/null 2>&1 && go run ./cmd/hashpw'; }

read -r -s -p "Contraseña de RESIDENTE (min 8): " RES; echo
read -r -s -p "Contraseña de ADMIN (min 8): " ADM; echo
JWT=$(head -c 48 /dev/urandom | od -An -tx1 | tr -d ' \n')
RES_HASH=$(hash "$RES"); ADM_HASH=$(hash "$ADM")

SECRET_JSON=$(printf '{"JWT_SECRET":"%s","AUTH_RESIDENT_HASH":"%s","AUTH_ADMIN_HASH":"%s"}' "$JWT" "$RES_HASH" "$ADM_HASH")
SECRET_JSON="$SECRET_JSON" SECRET_NAME="$SECRET_NAME" $TOOLS run --rm -T -e SECRET_JSON -e SECRET_NAME awscli -c \
  'aws secretsmanager put-secret-value --secret-id "$SECRET_NAME" --secret-string "$SECRET_JSON" >/dev/null && echo "Secreto $SECRET_NAME actualizado"'
echo "Reinicia la tarea para que tome los nuevos valores: aws ecs update-service --force-new-deployment ..."
