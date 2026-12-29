#!/usr/bin/env bash
# Carga JWT_SECRET y hashes bcrypt en Secrets Manager (no pasan por el estado de Terraform).
# Uso: make secrets   (requiere el repo del backend; BACKEND_PATH si no está al lado)
set -euo pipefail
cd "$(dirname "$0")/.."
BACKEND_PATH="${BACKEND_PATH:-../condominio-backend}"
TOOLS="docker compose -f docker-compose.tools.yml"
SECRET_NAME=$($TOOLS run --rm -T terraform output -raw app_secret_name)

docker build -q -t condominio-backend:hash "$BACKEND_PATH" >/dev/null
hash() { printf '%s\n' "$1" | docker run --rm -i condominio-backend:hash python -m scripts.hashpw; }

read -r -s -p "Contraseña de RESIDENTE (min 8): " RES; echo
read -r -s -p "Contraseña de ADMIN (min 8): " ADM; echo
JWT=$(head -c 48 /dev/urandom | od -An -tx1 | tr -d ' \n')
RES_HASH=$(hash "$RES"); ADM_HASH=$(hash "$ADM")

SECRET_JSON=$(printf '{"JWT_SECRET":"%s","AUTH_RESIDENT_HASH":"%s","AUTH_ADMIN_HASH":"%s"}' "$JWT" "$RES_HASH" "$ADM_HASH")
SECRET_JSON="$SECRET_JSON" SECRET_NAME="$SECRET_NAME" $TOOLS run --rm -T -e SECRET_JSON -e SECRET_NAME awscli -c \
  'aws secretsmanager put-secret-value --secret-id "$SECRET_NAME" --secret-string "$SECRET_JSON" >/dev/null && echo "Secreto $SECRET_NAME actualizado"'
