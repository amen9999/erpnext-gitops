#!/usr/bin/env bash
# Ask for the Discord webhook URL, send a test message with it, and write it,
# encrypted, to monitoring/manifests/alertmanager-discord.yaml. That file is
# safe to commit. The URL itself is not: anyone who has it can post in the
# channel.
#
# Usage: ./scripts/seal-discord-webhook.sh
# Needs: curl, kubeseal, and kubectl access to the cluster that will decrypt it
set -euo pipefail
cd "$(dirname "$0")/.."

file="monitoring/manifests/alertmanager-discord.yaml"

# -s: the URL is not shown, and never goes in the shell history.
read -rsp "Paste the Discord webhook URL, then press Enter: " url
echo
url="${url//[[:space:]]/}"
if [[ ! "$url" =~ ^https://(discord|discordapp)\.com/api/webhooks/[0-9]+/[A-Za-z0-9_-]+$ ]]; then
  echo "ERROR: this is not a Discord webhook URL (https://discord.com/api/webhooks/...)" >&2
  exit 1
fi

# The URL goes through a pipe, so that it does not show in the process list.
if ! printf 'url = "%s"\n' "$url" | curl --config - --silent --fail --output /dev/null \
  --json '{"content": "Test message: the alerts of the cluster will arrive here."}'; then
  echo "ERROR: Discord refused the test message. Check the URL and the Internet access." >&2
  exit 1
fi
echo "Test message sent: check the Discord channel."

sealed=$(printf '%s' "$url" | kubeseal --raw --namespace monitoring --name alertmanager-discord)

cat > "$file" <<EOF
# Discord webhook URL, encrypted with kubeseal. Safe to commit: only the
# controller in this cluster can decrypt it. Written by
# scripts/seal-discord-webhook.sh, see docs/monitoring.md.
apiVersion: bitnami.com/v1alpha1
kind: SealedSecret
metadata:
  name: alertmanager-discord
  namespace: monitoring
spec:
  encryptedData:
    webhook-url: $sealed
  template:
    metadata:
      name: alertmanager-discord
      namespace: monitoring
    type: Opaque
EOF
echo "Written: $file"
