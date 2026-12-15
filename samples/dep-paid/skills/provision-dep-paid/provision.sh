#!/usr/bin/env bash
set -euo pipefail

# Provisions a Dependency Paid resource: nothing to build, so it reports Complete. Status and results are two separate APIs.
SPEC_FILE="shared/dep-paid.json"

WORKSPACE_ID=$(jq -r '.ownerWorkspaceId' "$SPEC_FILE")
ID=$(jq -r '.id' "$SPEC_FILE")

BASE="${DUPLO_BASE:-$DUPLO_HOST}"
RES="$BASE/v1/aiservicedesk/user/data/workspaces/$WORKSPACE_ID/environment/extensions/dep-paids/$ID"

auth=(-H "Authorization: Bearer $DUPLO_TOKEN" -H "Content-Type: application/json")

curl -fsS -X POST "$RES/status" "${auth[@]}" -d '{"status":"Processing","subStatus":"Working"}'
curl -fsS -X POST "$RES/results" "${auth[@]}" -d '{"message":"Dependency Paid provisioned"}'
curl -fsS -X POST "$RES/status" "${auth[@]}" -d '{"status":"Complete","subStatus":"Done"}'
echo "Done: $ID"
