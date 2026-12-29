#!/bin/bash
# Se ejecuta automáticamente cuando LocalStack está listo (ready.d).
set -euo pipefail
BUCKET="${DOCS_BUCKET:-condo-docs-local}"

awslocal s3api create-bucket --bucket "$BUCKET" >/dev/null
awslocal s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
awslocal s3api put-object --bucket "$BUCKET" --key docs/vigentes/.keep >/dev/null
awslocal s3api put-object --bucket "$BUCKET" --key docs/historico/.keep >/dev/null

# Documentos de ejemplo (solo archivos del primer nivel; /propuestas se usa para la demo de actualización)
for f in /seed/knowledge-docs/*.txt /seed/knowledge-docs/*.md; do
  [ -f "$f" ] && awslocal s3 cp "$f" "s3://$BUCKET/docs/vigentes/$(basename "$f")" >/dev/null
done

# Secrets Manager local (simula los secretos de producción)
awslocal secretsmanager create-secret --name condo/app \
  --secret-string '{"JWT_SECRET":"dev-only-secret-change-me-0123456789abcdef"}' >/dev/null || true

# Marca de "listo": el healthcheck y el mock-bedrock esperan este objeto.
awslocal s3api put-object --bucket "$BUCKET" --key docs/.ready >/dev/null
echo "init-aws: bucket $BUCKET listo"
