# Monitoring

Prometheus reads metrics every minute and keeps them 7 days. Grafana shows them, and Alertmanager
sends the alerts to Discord. Everything is deployed by ArgoCD from `argocd/apps/monitoring.yaml`, like the other applications.

```mermaid
flowchart LR
    argo[ArgoCD controller<br/>Synced? Healthy?] --> prom[(Prometheus)]
    ksm[kube-state-metrics<br/>pods, backups] --> prom
    kubelet[kubelet<br/>memory and CPU of containers] --> prom
    node[node-exporter<br/>machine] --> prom
    prom --> grafana[Grafana<br/>dashboards]
    prom --> alerts[Alert rules] --> grafana
    alerts --> am[Alertmanager<br/>groups the alerts] --> discord([Discord])
```

The arrows show the metrics. Prometheus fetches them itself: nothing is installed in ERPNext or
changed in ArgoCD.

## Give WSL2 enough memory

By default, WSL2 gets half of the memory of the PC: 8 GB out of 16. That is too tight for dev, prod,
ArgoCD and the monitoring together. On Windows, in PowerShell:

1. Open the settings file, and accept to create it if asked:

   ```powershell
   notepad "$env:USERPROFILE\.wslconfig"
   ```

2. Put this in it. If the file already has a `[wsl2]` section, add the two lines there:

   ```ini
   [wsl2]
   memory=10GB
   swap=4GB
   ```

3. Restart WSL. This stops the cluster for a few minutes:

   ```powershell
   wsl --shutdown
   ```

4. Open the WSL terminal again and check. The `Mem` total must be about 9.7 GiB, and the node `Ready`:

   ```bash
   free -h
   kubectl get nodes
   ```

The IP address of the virtual machine may change, see
[Access from Windows](troubleshooting.md#access-from-windows-wsl2).

## Set the Grafana password

Grafana does not start without its password. The script generates a random one, encrypts it with
`kubeseal` and writes `monitoring/manifests/grafana-admin.yaml`. The password itself is never shown
or saved in clear.

```bash
bash scripts/seal-grafana-password.sh
git add monitoring/manifests/grafana-admin.yaml
git commit -m "Add the sealed Grafana password"
git push
```

To change the password later, run the same commands, wait for the sync, then restart Grafana:

```bash
kubectl -n monitoring rollout restart deploy/monitoring-grafana
```

## Send the alerts to Discord

Alertmanager does not start without the address of the Discord channel, called a webhook URL. **It works
like a password:** anyone who has it can post in the channel. Do not paste it in a file, a commit or a
chat. The script below encrypts it.

1. In Discord, create a server of your own, or use one where you can manage the channels. On a text channel,
   open *Edit Channel > Integrations > Webhooks > New Webhook*, then click *Copy Webhook URL*.
2. In the WSL terminal, run the script and paste the URL when it asks. Nothing is shown while you paste.
   It first sends a test message to the channel, then writes `monitoring/manifests/alertmanager-discord.yaml`:

   ```bash
   bash scripts/seal-discord-webhook.sh
   ```

3. Commit and push the encrypted file:

   ```bash
   git add monitoring/manifests/alertmanager-discord.yaml
   git commit -m "Add the sealed Discord webhook"
   git push
   ```

If the URL ever leaks, delete the webhook in Discord, create a new one and run the same commands.
Alertmanager uses the new one after a few minutes, without a restart.

## Open Grafana

Keep this command open, then go to <http://localhost:3000>:

```bash
kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80
```

From the machine that runs K3s, <http://grafana.localhost> also works. The user is `admin`. To read
the password:

```bash
kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

In *Dashboards*, open **ERPNext GitOps**. It shows the ArgoCD applications, ERPNext, the last backup,
the alerts, and the memory, CPU and disks used. The *Kubernetes / Compute Resources* dashboards give more
detail.

Two panels show the disks. *Virtual Linux disk used* is the disk of the WSL2 virtual machine. *Windows
drive C:* is the real disk of the PC, which holds the virtual one. The virtual disk can look almost empty
while C: is full, so watch C: first. Outside WSL2, the C: panel shows *No data*.

## Alerts

| Alert | Fires when |
|---|---|
| `ErpnextDown` | ERPNext has no web server available for 5 minutes |
| `ErpnextBackupTooOld` | No successful backup for 2 days |
| `ArgoAppNotSynced` | An application has differed from Git for 15 minutes |
| `ArgoAppNotHealthy` | An application has not been healthy for 15 minutes |
| `MachineMemoryLow` | Less than 10% of the machine's memory is available for 10 minutes |

They are defined in `monitoring/manifests/alerts.yaml`. The chart adds alerts on crashing pods, failed
Jobs and full disks. All of them are shown in Grafana.

Alertmanager sends them to Discord, except those of severity `info`. You get one message per problem, a
reminder every 24 hours while it lasts, and a message when it is resolved. To hide an alert for a while,
open <http://localhost:9093> with this command, and click *Silence*:

```bash
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-alertmanager 9093:9093
```

Alertmanager keeps silences only until its pod restarts. It also runs on the PC that it watches: when the PC is off
or has no Internet access, no message is sent.

To see all rules in Prometheus, open <http://localhost:9090/alerts> with:

```bash
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
```

## Try it

Self-heal stops you from breaking dev by hand, so make the change in Git:

1. In `envs/dev/values.yaml`, set `worker.gunicorn.replicaCount` to `0`, commit and push.
2. After about 2 minutes, ERPNext dev is *Down* on the dashboard. After about 6 minutes, `ErpnextDown` fires
   and arrives in Discord.
3. Run `git revert HEAD` and push. The alert disappears, and Discord shows that it is resolved.

## Remove it

Delete `argocd/apps/monitoring.yaml`, commit and push. ArgoCD removes the monitoring, and ERPNext keeps
running. The stored metrics stay on disk until you delete them:

```bash
kubectl delete namespace monitoring
```
