#!/usr/bin/env bash
set -euo pipefail

# Выгружает текущие определения ролей из OpenSearch Security REST API
# и загружает их в OPA Data API (data.opensearch_roles), после чего запускает аудит.
#
# Пример использования:
#   OPENSEARCH_URL=https://127.0.0.1:9200 \
#   OPENSEARCH_USER=admin \
#   OPENSEARCH_PASSWORD='...' \
#   ./scripts/sync_opensearch_roles.sh

OPENSEARCH_URL="${OPENSEARCH_URL:-https://127.0.0.1:9200}"
OPENSEARCH_USER="${OPENSEARCH_USER:-admin}"
OPENSEARCH_PASSWORD="${OPENSEARCH_PASSWORD:?Set OPENSEARCH_PASSWORD environment variable}"
OPA_URL="${OPA_URL:-http://127.0.0.1:8181}"
CURL_INSECURE="${OPENSEARCH_INSECURE:-true}"

CURL_OPTS=(-fsS)
if [[ "${CURL_INSECURE}" == "true" ]]; then
  CURL_OPTS+=(-k)
fi

echo "==> Fetching security roles from OpenSearch (${OPENSEARCH_URL})..."
ROLES_JSON="$(curl "${CURL_OPTS[@]}" \
  -u "${OPENSEARCH_USER}:${OPENSEARCH_PASSWORD}" \
  "${OPENSEARCH_URL}/_plugins/_security/api/roles")"

echo "==> Pushing roles to OPA Data API (${OPA_URL}/v1/data/opensearch_roles)..."
curl -fsS -X PUT "${OPA_URL}/v1/data/opensearch_roles" \
  -H "Content-Type: application/json" \
  -d "${ROLES_JSON}"

echo "==> Running OPA policy audit (${OPA_URL}/v1/data/opensearch/roles/audit)..."
curl -fsS "${OPA_URL}/v1/data/opensearch/roles/audit"
echo
