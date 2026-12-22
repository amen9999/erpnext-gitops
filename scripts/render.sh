#!/usr/bin/env bash
# Render what ArgoCD applies for one application, without touching the cluster.
#
# Usage: ./scripts/render.sh dev|prod|monitoring
#
# The chart version is read from the ArgoCD Application, so it is only defined
# in one place. To work offline, set ERPNEXT_CHART or MONITORING_CHART to a
# local .tgz.
set -euo pipefail

target="${1:-}"
cd "$(dirname "$0")/.."

# Prints the chart version of an ArgoCD Application file.
chart_version() {
  awk '$1 == "chart:" { found = 1 } found && $1 == "targetRevision:" { print $2; exit }' "$1"
}

case "$target" in
  dev | prod)
    if [[ -n "${ERPNEXT_CHART:-}" ]]; then
      chart=("$ERPNEXT_CHART")
    else
      chart=(erpnext --repo https://helm.erpnext.com
        --version "$(chart_version "argocd/apps/erpnext-$target.yaml")")
    fi
    helm template erpnext "${chart[@]}" \
      --namespace "erpnext-$target" \
      -f envs/common-values.yaml \
      -f "envs/$target/values.yaml"
    echo "---"
    kubectl kustomize "site/overlays/$target"
    ;;
  monitoring)
    if [[ -n "${MONITORING_CHART:-}" ]]; then
      chart=("$MONITORING_CHART")
    else
      chart=(kube-prometheus-stack --repo https://prometheus-community.github.io/helm-charts
        --version "$(chart_version argocd/apps/monitoring.yaml)")
    fi
    # The chart refuses the old Kubernetes version that some Helm builds assume.
    helm template monitoring "${chart[@]}" \
      --namespace monitoring \
      --kube-version "${K8S_VERSION:-1.37.0}" \
      -f monitoring/values.yaml
    for file in monitoring/manifests/*.yaml; do
      echo "---"
      cat "$file"
    done
    ;;
  *)
    echo "usage: $0 dev|prod|monitoring" >&2
    exit 2
    ;;
esac
