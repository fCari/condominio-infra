#!/bin/bash
# Se ejecuta DENTRO del contenedor awscli:  make destroy-cleanup
# 1) vacía el bucket de documentos (todas las versiones y delete markers), 2) borra el índice y el vector bucket,
# 3) muestra el inventario de recursos que aún llevan la etiqueta Project=condo-assistant.
set -euo pipefail
NAME="${NAME:-condo-dev}"
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
DOCS="${DOCS_BUCKET:-${NAME}-docs-${ACCOUNT}}"
VBUCKET="${VECTOR_BUCKET:-${NAME}-vectors-${ACCOUNT}}"
VINDEX="${VECTOR_INDEX:-${NAME}-docs}"

empty_bucket() {
  local b="$1"
  aws s3api head-bucket --bucket "$b" 2>/dev/null || { echo "· bucket $b no existe (ok)"; return; }
  echo "· vaciando s3://$b (incluye versiones)"
  for kind in Versions DeleteMarkers; do
    while : ; do
      aws s3api list-object-versions --bucket "$b" --max-items 1000 --output json \
        --query "{Objects: ${kind}[].{Key:Key,VersionId:VersionId}}" > /tmp/batch.json
      if grep -q '"Objects": null' /tmp/batch.json || grep -q '"Objects": \[\]' /tmp/batch.json; then break; fi
      aws s3api delete-objects --bucket "$b" --delete file:///tmp/batch.json >/dev/null
    done
  done
}

empty_bucket "$DOCS"

echo "· borrando índice vectorial $VINDEX"
aws s3vectors delete-index --vector-bucket-name "$VBUCKET" --index-name "$VINDEX" 2>/dev/null || echo "  (no existe o ya borrado)"
echo "· borrando vector bucket $VBUCKET"
aws s3vectors delete-vector-bucket --vector-bucket-name "$VBUCKET" 2>/dev/null || echo "  (no existe o ya borrado)"

echo; echo "== Inventario restante (Project=condo-assistant) =="
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=condo-assistant \
  --query 'ResourceTagMappingList[].ResourceARN' --output text | tr '\t' '\n' || true
echo "(vacío = limpio; los recursos de bootstrap —bucket de estado y OIDC— se conservan a propósito)"
