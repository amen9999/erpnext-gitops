#!/usr/bin/env bash
# Render what ArgoCD will apply for one env, without touching the cluster.
# Usage: ./scripts/render.sh dev|prod
set -euo pipefail
ENV="${1:?usage: render.sh dev|prod}"
CHART_VERSION=8.0.97
cd "$(dirname "$0")/.."
helm repo add frappe https://helm.erpnext.com >/dev/null 2>&1 || true
helm repo update frappe >/dev/null
helm template erpnext frappe/erpnext --version "$CHART_VERSION" \
  --namespace "erpnext-$ENV" \
  -f envs/common-values.yaml -f "envs/$ENV/values.yaml"
echo "---"
kubectl kustomize "site/overlays/$ENV"
