# Troubleshooting

## Access from Windows (WSL2)

K3s runs inside the WSL2 virtual machine, so `localhost` on Windows may not reach it.

**ArgoCD UI:** use the IP address of the virtual machine. It can change when WSL restarts.

```bash
hostname -I | awk '{print $1}'     # then open https://<this-ip>:30443
```

**ERPNext:** keep a port-forward open, then browse to <http://erp-dev.localhost:18081>:

```bash
kubectl -n erpnext-dev port-forward svc/erpnext 18081:8080
```

For prod, use `-n erpnext-prod` with another local port, such as `18082`.

## Common problems

| Symptom | Cause and fix |
|---|---|
| Application stays `Progressing` | The first image pull is about 1.5 GB. Check `kubectl -n erpnext-dev get events --sort-by=.lastTimestamp`. |
| Pods in `CreateContainerConfigError` | The passwords are not decrypted. Check `kubectl -n erpnext-dev get sealedsecrets` and see [Set up a new cluster](secrets.md#set-up-a-new-cluster). |
| `SSL is required, but the server does not support it` | MariaDB is older than 11.4. Check `mariadb-sts.image.tag` in `envs/common-values.yaml`. |
| `erpnext-create-site` failed | Read `kubectl -n erpnext-dev logs job/erpnext-create-site`, then click **Sync** in ArgoCD to run it again. If it ran out of memory, raise its limit in `site/base/create-site-job.yaml`. |
| `erpnext-create-site` stops with "Not creating an empty site" | The site files or the database were lost. Follow [Restore](backups.md#restore). Do not delete the database. |
| A pod of another namespace cannot reach ERPNext or its database | Expected: `site/base/network-policy.yaml` refuses it. Add a rule there if the access is needed. |
| A change on `main` does not reach prod | Prod runs a release. See [Promote](operations.md#promote-from-dev-to-prod). |
| socketio in `CrashLoopBackOff`, asking for `webserver_host` | The configure Job did not finish. Read `kubectl -n erpnext-dev logs job/erpnext-configure-bench-v2`, then delete the socketio pod. |
| The browser shows that the site does not exist | The site name in `site/overlays/<env>/kustomization.yaml` and `frappeSiteNameHeader` in `envs/<env>/values.yaml` must match. |
| Volume claim stays `Pending` | Check that the `local-path` storage class exists and that the access mode is `ReadWriteOnce`. |
| Pods are `OOMKilled` | Check `kubectl top pods -A`, then raise the limits in `envs/<env>/values.yaml`. |
| Grafana pod in `CreateContainerConfigError` | Its password is not sealed yet. See [Set the Grafana password](monitoring.md#set-the-grafana-password). |
| Alertmanager pod stays in `Init` or `ContainerCreating` | Its Discord webhook is not sealed yet. See [Send the alerts to Discord](monitoring.md#send-the-alerts-to-discord). If it is sealed, Kubernetes retries within a few minutes. To retry now: `kubectl -n monitoring delete pod alertmanager-monitoring-kube-prometheus-alertmanager-0`. |
| Scheduled jobs do not run | The `erpnext-migrate` Job enables the scheduler after each sync. Read `kubectl -n erpnext-dev logs job/erpnext-migrate`. |
| Pods in `ImagePullBackOff` on a `ghcr.io` image | The package is not public. See [One-time setup](image-pipeline.md#one-time-setup). |
