# ERPNext on K3s with GitOps (ArgoCD + Helm)

Deploys **ERPNext** (open source ERP, Frappe framework) on a single-node **K3s** cluster.
**ArgoCD** keeps the cluster in sync with this Git repo. The app is installed from the
**official Frappe Helm chart**, with values per environment (**dev** and **prod**).

> Summer internship project at OpsForAll. This README covers weeks 1–4 (core GitOps).
> Sealed Secrets (week 5) is done too. CI, backups and monitoring come next.

## Architecture

```
            git push                      pulls every ~3 min
 Developer ─────────► GitHub repo ◄──────────────────────── ArgoCD (ns argocd)
                      (this repo)                               │
                                                                │ helm template + apply
 helm.erpnext.com ◄── chart erpnext 8.0.97 ─────────────────────┤
                                                                ▼
                                   K3s (single node, Traefik, local-path storage)
                                   ├── ns erpnext-dev  → http://erp-dev.localhost
                                   └── ns erpnext-prod → http://erp.localhost
```

What runs in each namespace (one Helm release called `erpnext`):

| Component | Kind | Role |
|---|---|---|
| `erpnext-nginx` | Deployment | Serves static files, proxies to gunicorn and socketio |
| `erpnext-gunicorn` | Deployment | Frappe/ERPNext Python web app |
| `erpnext-worker-{default,short,long}` | Deployment | Background job workers (RQ queues) |
| `erpnext-scheduler` | Deployment | Cron-like scheduled jobs |
| `erpnext-socketio` | Deployment | Realtime (websocket) updates |
| `erpnext-valkey-cache` / `-queue` | Deployment | Redis-compatible cache and job queue |
| `erpnext-mariadb-sts` | StatefulSet | MariaDB 11.8 database (PVC on local-path) |
| `erpnext` | PVC | Shared `sites/` folder (config, uploaded files) |
| `erpnext-configure-bench-v2` | Job | Writes DB, Redis and backend (`webserver_host/port`) settings into `common_site_config.json` |
| `erpnext-create-site` | Job (ArgoCD Sync hook, from `site/`) | Creates the site, or repairs a half-created one |
| `erpnext` | Ingress (Traefik) | `erp-dev.localhost` / `erp.localhost` |

## Repo layout

```
bootstrap/root-app.yaml        # "App of Apps": the only thing applied by hand
argocd/project.yaml            # AppProject "erpnext": allowed repos + namespaces
argocd/apps/erpnext-dev.yaml   # Application dev  (auto sync, prune, self-heal)
argocd/apps/erpnext-prod.yaml  # Application prod (auto sync, self-heal, NO prune)
argocd/apps/sealed-secrets.yaml # Sealed Secrets controller (decrypts passwords in the cluster)
envs/common-values.yaml        # values shared by both envs
envs/dev/values.yaml           # dev: small resources, host erp-dev.localhost
envs/prod/values.yaml          # prod: bigger resources, 2 nginx replicas, host erp.localhost
site/base/                     # our create-site Job (Kustomize base)
site/overlays/{dev,prod}/      # site name + encrypted passwords per env
scripts/render.sh              # preview what ArgoCD will apply (helm template)
```

Each Application uses **three sources**: the Helm chart from `https://helm.erpnext.com`
(pinned version), this repo as `$values` to read the values files, and this repo's
`site/overlays/<env>` (Kustomize) for the site creation Job.
So the repo holds no copy of the chart, only our configuration.

## Design choices (and why)

| Choice | Why |
|---|---|
| Official chart `frappe/erpnext`, pinned to `8.0.97` | Vendor-maintained; pinning makes every deploy reproducible. Upgrades are a Git commit. |
| Built-in `mariadb-sts`, image `mariadb:11.8` | The chart enables no database by default; Bitnami subcharts are legacy. The MariaDB client in recent ERPNext images **requires TLS**: MariaDB 11.4+ enables it on its own, the chart's default 10.6 doesn't (error *"SSL is required, but the server does not support it"*). 11.8 is also what the official `frappe_docker` uses. |
| `local-path` storage, `ReadWriteOnce` | The chart asks for `ReadWriteMany` (NFS). K3s' local-path only supports RWO, but on one node every pod can still mount the same volume, so no NFS server is needed. **Limit:** this does not work on a multi-node cluster. |
| Fixed Job names | By default the chart puts a timestamp in Job names. Under ArgoCD that name changes on every refresh, so the app is never "Synced" and a new Job starts every few minutes. |
| Own create-site Job (`site/`) instead of the chart's | The chart's Job only checks that the site *folder* exists. After a failed run the folder exists but the DB is empty, so it says "already exists" and the site stays broken. Ours checks the DB (`bench list-apps`) and recreates the site with `--force` if needed. It's a Sync hook, rerun on every sync (not PostSync, which waits for every pod to be healthy). |
| `ignoreDifferences` on Jobs | A Job's spec is immutable. Without it, bumping the image would make the sync fail with `field is immutable`. To really rerun the configure Job, bump its `-vN` name. |
| Custom configure script | Recent `frappe/erpnext` images refuse to start socketio unless `webserver_host`/`webserver_port` point to gunicorn. Chart 8.0.97 doesn't set them, so we add them (same as the official `frappe_docker` configurator). |
| `frappeSiteNameHeader` set to the site name | Frappe picks the site from the `Host` header. Forcing it makes `kubectl port-forward` work too. |
| prod: `prune: false` | A bad commit (like a deleted file) can't delete prod resources on its own. |
| App of Apps | Adding an environment = adding a file in `argocd/apps/`. Nothing else is applied by hand. |

## Prerequisites

- Linux PC with 16 GB RAM (dev + prod together request about 3.5 GB; limits add up to about 11 GB, but real use is usually 5–6 GB).
- K3s, kubectl and Helm 3 installed (see the installation guide in the project).
- This repo pushed to GitHub as a **public** repo. If your URL is not
  `https://github.com/amen9999/erpnext-gitops.git`, replace it in
  `bootstrap/root-app.yaml`, `argocd/project.yaml` and `argocd/apps/*.yaml`.

## Week 1–2: install the platform and understand the chart

### 1. K3s

```bash
curl -sfL https://get.k3s.io | sh -
mkdir -p ~/.kube && sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config && sudo chown $USER ~/.kube/config
kubectl get nodes                    # STATUS Ready
kubectl get storageclass             # local-path (default)
kubectl -n kube-system get pods      # traefik-... Running
```

### 2. Deploy ERPNext by hand once (learning step, no ArgoCD yet)

```bash
helm repo add frappe https://helm.erpnext.com
helm repo update
./scripts/render.sh dev | less       # read what the chart generates
# The sealed passwords only work in erpnext-dev/erpnext-prod, so choose test ones here
kubectl create namespace erpnext-test
kubectl -n erpnext-test create secret generic erpnext --from-literal=mariadb-root-password='<db password>'
kubectl -n erpnext-test create secret generic erpnext-site-admin --from-literal=password='<admin password>'
helm install erpnext frappe/erpnext --version 8.0.97 -n erpnext-test \
  -f envs/common-values.yaml -f envs/dev/values.yaml
kubectl kustomize site/base | sed 's/erp.example.local/erp-dev.localhost/' \
  | kubectl apply -n erpnext-test -f -               # site creation Job
kubectl -n erpnext-test get pods -w
```

First start takes **5–10 minutes**: the image is ~1.5 GB, and `create-site` installs
ERPNext into the database. The ArgoCD hook annotations are ignored by plain kubectl,
so the Job just starts right away (it waits for the config and the DB).

When all pods are `Running` and the `erpnext-create-site` Job is `Complete`:

```bash
kubectl -n erpnext-test port-forward svc/erpnext 8080:8080
# open http://localhost:8080 → login Administrator / <admin password>
```

Then remove it: `helm uninstall erpnext -n erpnext-test && kubectl delete ns erpnext-test`
(deleting the namespace also removes the Job and the volumes).

### 3. ArgoCD

```bash
kubectl create namespace argocd
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd rollout status deploy/argocd-server
# admin password
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
# UI
kubectl -n argocd port-forward svc/argocd-server 8443:443   # https://localhost:8443
```

Optional CLI: install `argocd` from the ArgoCD releases page, then
`argocd login localhost:8443 --insecure --username admin`.

## Week 3–4: GitOps

### 4. Bootstrap (the only manual `kubectl apply`)

```bash
kubectl apply -f bootstrap/root-app.yaml
```

ArgoCD then creates, from Git: the `erpnext` AppProject, `erpnext-dev` and `erpnext-prod`.

```bash
kubectl -n argocd get applications
# NAME           SYNC STATUS   HEALTH STATUS
# root           Synced        Healthy
# erpnext-dev    Synced        Progressing → Healthy
# erpnext-prod   Synced        Progressing → Healthy
```

### 5. Open the apps

`*.localhost` resolves to 127.0.0.1 in Chrome and Firefox, and Traefik listens on port 80:

- dev: http://erp-dev.localhost
- prod: http://erp.localhost

Log in as `Administrator`. To read the password (use `erpnext-prod` for prod):

```bash
kubectl -n erpnext-dev get secret erpnext-site-admin -o jsonpath='{.data.password}' | base64 -d; echo
```

If your browser or `curl` doesn't resolve them, add to `/etc/hosts`:
`127.0.0.1 erp-dev.localhost erp.localhost`.

Run the setup wizard once in each env (company, currency TND, etc.).

## Secrets (Sealed Secrets)

Passwords are in Git only in encrypted form, in `site/overlays/<env>/sealed-secrets.yaml`.
The controller (`argocd/apps/sealed-secrets.yaml`, in `kube-system`) decrypts them into the
Secrets `erpnext` (MariaDB root password) and `erpnext-site-admin` (site admin password).

To seal a value again:

```bash
kubectl create secret generic erpnext-site-admin -n erpnext-dev \
  --from-literal=password='<new password>' --dry-run=client -o yaml | kubeseal --format yaml
```

Put the new `encryptedData` value in the file and push. This only changes the Secret: change
the password in ERPNext or MariaDB as well, because both only read it when they are created.

**Back up the controller's private key**, outside Git. Without it, a rebuilt cluster cannot
decrypt these files:

```bash
kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml > sealed-secrets-key.yaml
```

## Tests to run and screenshot for the report

Each test: what you do, what you should see, what it proves.

### Test 1: continuous deployment (Git → cluster)

```bash
# envs/dev/values.yaml: nginx.replicaCount: 1 → 2
git commit -am "dev: scale nginx to 2" && git push
```

Within ~3 minutes (or click **Refresh** in the UI) ArgoCD shows *OutOfSync*, syncs,
and `kubectl -n erpnext-dev get deploy erpnext-nginx` shows `2/2`. Prod is untouched.
**Proves:** Git is the only way to change the cluster, and environments are isolated.

### Test 2: self-heal (drift correction)

```bash
kubectl -n erpnext-dev scale deploy erpnext-nginx --replicas=0
kubectl -n erpnext-dev get deploy erpnext-nginx -w
```

ArgoCD sees the drift and puts back the value from Git within seconds.
Try also `kubectl -n erpnext-dev delete svc erpnext`: it comes back.
**Proves:** manual changes in the cluster are reverted. Git wins.

### Test 3: rollback with `git revert`

Simulate a bad release with an image that doesn't exist:

```bash
# envs/dev/values.yaml: add  image: { tag: v16.99.99 }
git commit -am "dev: bad image tag" && git push
kubectl -n erpnext-dev get pods     # new pods in ImagePullBackOff
```

The old pods keep serving traffic during this (rolling update), so the site stays up.
Roll back:

```bash
git revert HEAD && git push
```

ArgoCD returns to the previous state, and the history of what happened stays in Git.
**Proves:** rollback = `git revert`, with a full audit trail.

> Do **not** use a rollback to go back to an older ERPNext *version* after a database
> migration: the schema has already changed. Restore a backup instead (week 6).

### Test 4: promotion dev → prod

Copy a tested change from `envs/dev/values.yaml` to `envs/prod/values.yaml` in a pull
request, merge it, and watch `erpnext-prod` sync. With 2 nginx replicas in prod,
`kubectl -n erpnext-prod rollout status deploy/erpnext-nginx` shows a rollout with no downtime.

### Test 5: ERPNext upgrade (patch version)

1. Check the latest chart version: `helm search repo frappe/erpnext --versions | head`.
2. In `argocd/apps/erpnext-dev.yaml`, bump `targetRevision`. Set the image tag to the
   chart's appVersion in `envs/common-values.yaml` **and** `site/base/create-site-job.yaml`
   (or override `image.tag` in `envs/dev/values.yaml` to try it on dev first).
3. Push. Pods roll to the new image.
4. Run the database migration:
   ```bash
   kubectl -n erpnext-dev exec deploy/erpnext-gunicorn -- bench --site erp-dev.localhost migrate
   ```
   (Advanced, GitOps-style: enable `jobs.migrate` in the values with a `jobName` that
   contains the version, like `erpnext-migrate-v16-65-0`. A new name for each version
   avoids the "immutable Job" problem.)
5. Repeat on prod once dev is OK.

## Troubleshooting

| Symptom | Check |
|---|---|
| App stays *Progressing* a long time | First pull of `frappe/erpnext` is ~1.5 GB: `kubectl -n erpnext-dev get events --sort-by=.lastTimestamp` |
| *"SSL is required, but the server does not support it"* | MariaDB is older than 11.4. Check `mariadb-sts.image.tag` is `11.8`. |
| `erpnext-create-site` failed | `kubectl -n erpnext-dev logs job/erpnext-create-site`. Often memory (raise the limit in `site/base/create-site-job.yaml`) or the DB was not ready yet: click **Sync** to rerun the hook. |
| socketio CrashLoopBackOff: *"requires ... webserver_host and webserver_port"* | The configure Job didn't write them. Check `kubectl -n erpnext-dev logs job/erpnext-configure-bench-v2`, then delete the socketio pod. |
| Browser shows "*site does not exist*" | The site name and the host must match. Check `jobs.createSite.siteName` and `nginx.environment.frappeSiteNameHeader`. |
| PVC `Pending` | `kubectl get sc`: `local-path` must exist; access mode must be `ReadWriteOnce`. |
| OOMKilled pods | `kubectl top pods -A` (metrics-server is included in K3s), then raise limits in the env values. |
| App OutOfSync on a Job | Normal for one refresh after a chart upgrade, see `ignoreDifferences` in the Application. |

## Known limits (honest list for the report)

- The first passwords were committed in clear text, so they are still in the **Git history**.
  Sealing them does not hide them: change them before any real use.
- Single node with local-path storage: no high availability, and the volumes live on the PC's disk.
- ArgoCD polls Git every ~3 min (no webhook, since the cluster is not reachable from GitHub).
- No backups yet (**week 6**: chart's `jobs.backup` + a CronJob).

## Next steps (weeks 5–8)

- **Week 5:** GitHub Actions (lint + `helm template` on each PR; optional custom image
  with extra Frappe apps). Sealed Secrets is done.
- **Week 6:** backups (ERPNext backup Job, restore test) and Prometheus + Grafana (kube-prometheus-stack).
- **Weeks 7–8:** run the tests above again, write the report, and record a demo.

## References

- Frappe Helm chart: https://github.com/frappe/helm/tree/main/erpnext
- ERPNext: https://github.com/frappe/erpnext
- ArgoCD multiple sources: https://argo-cd.readthedocs.io/en/stable/user-guide/multiple_sources/
- ArgoCD resource hooks: https://argo-cd.readthedocs.io/en/stable/user-guide/resource_hooks/
- K3s storage (local-path): https://docs.k3s.io/storage
