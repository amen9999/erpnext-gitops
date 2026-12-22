#!/usr/bin/env bash
# Generate a random Grafana admin password and write it, encrypted, to
# monitoring/manifests/grafana-admin.yaml. That file is safe to commit.
#
# Usage: ./scripts/seal-grafana-password.sh
# Needs: kubeseal, and kubectl access to the cluster that will decrypt it
set -euo pipefail
cd "$(dirname "$0")/.."

file="monitoring/manifests/grafana-admin.yaml"
seal() { kubeseal --raw --namespace monitoring --name grafana-admin; }

# The password only goes through pipes: never on screen, in a file or in the
# shell history.
password=$(openssl rand -hex 16 | tr -d '\n' | seal)
user=$(printf 'admin' | seal)

cat > "$file" <<EOF
# Grafana admin login, encrypted with kubeseal. Safe to commit: only the
# controller in this cluster can decrypt it. Written by
# scripts/seal-grafana-password.sh, see docs/monitoring.md.
apiVersion: bitnami.com/v1alpha1
kind: SealedSecret
metadata:
  name: grafana-admin
  namespace: monitoring
spec:
  encryptedData:
    admin-user: $user
    admin-password: $password
  template:
    metadata:
      name: grafana-admin
      namespace: monitoring
    type: Opaque
EOF
echo "Written: $file"
