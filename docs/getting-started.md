# Getting started

From an empty Linux or WSL2 machine to ERPNext managed by ArgoCD.

## Requirements

- 16 GB of RAM. Dev and prod together request about 3.5 GB, the monitoring 0.9 GB. On WSL2, first
  [give it enough memory](monitoring.md#give-wsl2-enough-memory).
- About 40 GB of free disk for the volumes, plus the container images.
- `git`, `curl`, Helm 3 and [`kubeseal`](https://github.com/bitnami-labs/sealed-secrets#kubeseal).

## 1. Install K3s

```bash
curl -sfL https://get.k3s.io | sh -
mkdir -p ~/.kube
sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
sudo chown "$USER" ~/.kube/config
chmod 600 ~/.kube/config
export KUBECONFIG=~/.kube/config
```

Check the node, the default storage class (`local-path`) and Traefik:

```bash
kubectl get nodes
kubectl get storageclass
kubectl -n kube-system get pods
```

## 2. Install ArgoCD

```bash
helm repo add argo https://argoproj.github.io/argo-helm
helm repo update argo
helm upgrade --install argocd argo/argo-cd \
  --namespace argocd --create-namespace \
  --set server.service.type=NodePort \
  --set server.service.nodePortHttps=30443 \
  --wait
```

Read the initial password, then log in as `admin` at `https://<node-ip>:30443`:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d; echo
```

On WSL2, `<node-ip>` is the [IP address of the WSL virtual machine](troubleshooting.md#access-from-windows-wsl2).

## 3. Bootstrap

This is the only manual `kubectl apply`:

```bash
kubectl apply -f bootstrap/root-app.yaml
```

ArgoCD creates the `erpnext` AppProject and four Applications: `sealed-secrets`, `erpnext-dev`,
`erpnext-prod` and `monitoring`.

On a new cluster, the ERPNext pods wait until their passwords can be decrypted. Follow
[Set up a new cluster](secrets.md#set-up-a-new-cluster) before going on. Grafana also waits, for
[its password](monitoring.md#set-the-grafana-password), and Alertmanager for
[its Discord webhook](monitoring.md#send-the-alerts-to-discord).

```bash
kubectl -n argocd get applications
```

```text
NAME             SYNC STATUS   HEALTH STATUS
erpnext-dev      Synced        Healthy
erpnext-prod     Synced        Healthy
monitoring       Synced        Healthy
root             Synced        Healthy
sealed-secrets   Synced        Healthy
```

The first start takes 5 to 10 minutes: the ERPNext image is about 1.5 GB, and the
`erpnext-create-site` Job then installs ERPNext in the database.

## 4. Log in to ERPNext

| Environment | URL |
|---|---|
| dev | <http://erp-dev.localhost> |
| prod | <http://erp.localhost> |

The user is `Administrator`. Read the password with (use `erpnext-prod` for prod):

```bash
kubectl -n erpnext-dev get secret erpnext-site-admin \
  -o jsonpath='{.data.password}' | base64 -d; echo
```

If the name does not resolve, add `127.0.0.1 erp-dev.localhost erp.localhost` to `/etc/hosts`.
If the page is not reachable from Windows, use a
[port-forward](troubleshooting.md#access-from-windows-wsl2).

ERPNext opens its setup wizard at the first login (company, currency and so on).

## Preview without deploying

```bash
./scripts/render.sh dev | less
```
