# Monitoring

Prometheus reads metrics every minute and keeps them 7 days. Grafana shows them. Both are deployed
by ArgoCD from `argocd/apps/monitoring.yaml`, like the other applications.

```mermaid
flowchart LR
    argo[ArgoCD controller<br/>Synced? Healthy?] --> prom[(Prometheus)]
    ksm[kube-state-metrics<br/>pods, backups] --> prom
    kubelet[kubelet<br/>memory and CPU of containers] --> prom
    node[node-exporter<br/>machine] --> prom
    prom --> grafana[Grafana<br/>dashboards]
    prom --> alerts[Alert rules] --> grafana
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
Jobs and full disks. Alerts are shown in Grafana, but not sent by e-mail.

To see all rules in Prometheus, open <http://localhost:9090/alerts> with:

```bash
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
```

## Try it

Self-heal stops you from breaking dev by hand, so make the change in Git:

1. In `envs/dev/values.yaml`, set `worker.gunicorn.replicaCount` to `0`, commit and push.
2. After about 2 minutes, ERPNext dev is *Down* on the dashboard. After about 6 minutes, `ErpnextDown` fires.
3. Run `git revert HEAD` and push. The alert disappears.

## Remove it

Delete `argocd/apps/monitoring.yaml`, commit and push. ArgoCD removes the monitoring, and ERPNext keeps
running. The stored metrics stay on disk until you delete them:

```bash
kubectl delete namespace monitoring
```
