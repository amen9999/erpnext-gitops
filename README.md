# ERPNext on Kubernetes with GitOps

[![CI](https://github.com/amen9999/erpnext-gitops/actions/workflows/ci.yaml/badge.svg)](https://github.com/amen9999/erpnext-gitops/actions/workflows/ci.yaml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![ArgoCD](https://img.shields.io/badge/GitOps-ArgoCD-EF7B4D?logo=argo&logoColor=white)
![K3s](https://img.shields.io/badge/Kubernetes-K3s-FFC61C?logo=k3s&logoColor=black)
![Helm](https://img.shields.io/badge/Helm-erpnext%208.0.97-0F1689?logo=helm&logoColor=white)
![ERPNext](https://img.shields.io/badge/ERPNext-v16.64.0-0089FF)

This repository is the single source of truth for an [ERPNext](https://github.com/frappe/erpnext)
platform running on [K3s](https://k3s.io). [ArgoCD](https://argo-cd.readthedocs.io) watches it and
keeps two environments, **dev** and **prod**, in sync with what is committed here.

- **Continuous deployment:** a commit on `main` is live a few minutes later, with no `kubectl apply`.
- **Tested images:** a custom ERPNext image is built, tested on a real site and deployed to dev by CI.
- **Controlled releases:** prod runs a tagged release, which changes only through a pull request.
- **Daily backups:** database and files, on their own volume, with a restore tested in CI.
- **Self-healing:** manual changes in the cluster are detected and reverted.
- **App of Apps:** one manifest bootstraps everything else.
- **Encrypted secrets:** passwords are committed only as Sealed Secrets.
- **Monitoring:** Prometheus and Grafana show the state of ArgoCD, ERPNext and the backups, with alerts.
- **Checked changes:** CI renders and validates every manifest on each pull request.

> Internship project carried out at OpsForAll (Tunis).

## Screenshots

**ArgoCD:** the five applications, all `Healthy` and `Synced` with Git.

[![ArgoCD applications page with five healthy and synced applications](docs/images/argocd-applications.png)](docs/images/argocd-applications.png)

**Grafana:** the dashboard of the platform. The four firing alerts are a real problem caught by the
monitoring: the Windows drive of the host PC was 97.7% full. ERPNext itself was up in both environments.

[![Grafana dashboard with the state of ArgoCD, ERPNext, backups, disks and alerts](docs/images/grafana-dashboard.png)](docs/images/grafana-dashboard.png)

**ERPNext:** the dev environment, filled with fictional sample data.

| Home | Accounts dashboard |
|---|---|
| [![ERPNext home page with profit and loss and bank balance charts](docs/images/erpnext-home.png)](docs/images/erpnext-home.png) | [![ERPNext accounts dashboard with purchase and sales invoice charts](docs/images/erpnext-accounts.png)](docs/images/erpnext-accounts.png) |

## Architecture

```mermaid
flowchart LR
    dev([Developer]) -->|pull request| repo[(GitHub<br/>erpnext-gitops)]
    repo -->|validate, build, test| ci[GitHub Actions]
    ci -->|push image| ghcr[(ghcr.io)]
    ci -->|commit new tag| repo
    chart[(helm.erpnext.com<br/>official chart)]

    subgraph k3s["K3s cluster (single node)"]
        subgraph argocd["namespace: argocd"]
            root[root<br/>App of Apps]
            appdev[erpnext-dev]
            appprod[erpnext-prod]
            appss[sealed-secrets]
            appmon[monitoring]
        end
        ss["Sealed Secrets controller<br/>(kube-system)"]
        nsdev["namespace: erpnext-dev<br/>erp-dev.localhost"]
        nsprod["namespace: erpnext-prod<br/>erp.localhost"]
        nsmon["namespace: monitoring<br/>Prometheus, Grafana<br/>grafana.localhost"]
    end

    repo -->|polled by ArgoCD| root
    root --> appdev & appprod & appss & appmon
    chart --> appdev & appprod
    appmon --> nsmon
    nsmon -.->|reads metrics| argocd & nsdev & nsprod
    ghcr -.->|pulled by| nsdev & nsprod
    appdev -->|sync + prune + self-heal| nsdev
    appprod -->|sync release + self-heal| nsprod
    appss --> ss
    ss -.->|decrypts passwords| nsdev & nsprod
```

Inside each environment:

```mermaid
flowchart LR
    user([Browser]) --> traefik[Traefik Ingress] --> nginx
    nginx --> gunicorn[gunicorn<br/>ERPNext web app]
    nginx --> socketio[socketio<br/>realtime]
    scheduler --> queue[(Valkey<br/>queue)]
    gunicorn --> queue
    queue --> workers[workers<br/>default, short, long]
    gunicorn --> cache[(Valkey<br/>cache)]
    gunicorn --> db[(MariaDB 11.8)]
    workers --> db
```

| | dev | prod |
|---|---|---|
| Namespace | `erpnext-dev` | `erpnext-prod` |
| Host | `erp-dev.localhost` | `erp.localhost` |
| Follows | `main` | a release tag, changed by pull request |
| Sync | automatic | automatic |
| Self-heal | yes | yes |
| Prune (delete what is removed from Git) | yes | no, deletions are reviewed by hand |
| nginx replicas | 1 | 2 |
| Volumes (site files + database) | 4 Gi + 4 Gi | 8 Gi + 8 Gi |

## Repository layout

```text
.
├── bootstrap/root-app.yaml      # App of Apps: the only manifest applied by hand
├── argocd/
│   ├── project.yaml             # AppProject: allowed repositories and namespaces
│   └── apps/                    # One ArgoCD Application per file
│       ├── erpnext-dev.yaml
│       ├── erpnext-prod.yaml
│       ├── monitoring.yaml
│       └── sealed-secrets.yaml
├── envs/
│   ├── common-values.yaml       # Helm values shared by both environments
│   ├── dev/values.yaml          # Sizing and host for dev
│   └── prod/values.yaml         # Sizing and host for prod
├── images/erpnext/              # Custom image: Dockerfile, app and end-to-end test
├── monitoring/
│   ├── values.yaml              # Prometheus and Grafana, sized for one PC
│   └── manifests/               # Alerts, dashboard, ArgoCD metrics, sealed Grafana password
├── site/                        # Kustomize: site creation, migration and backup Jobs, sealed passwords
│   ├── base/
│   └── overlays/{dev,prod}/
├── scripts/
│   ├── render.sh                # Preview what ArgoCD applies
│   ├── seal-grafana-password.sh # Generate and seal the Grafana password
│   ├── set-image.sh             # Change the image of one environment
│   ├── set-release.sh           # Change the release that prod runs
│   └── validate.sh              # Run the CI checks locally
└── docs/                        # Guides, see below
```

The Helm chart is not copied here. Each ERPNext Application combines three sources: the official
chart at a pinned version, the values files in `envs/`, and the Kustomize overlay in `site/`. Dev reads
the last two from `main`, prod from a release.

## Quick start

**Prerequisites:** Linux or WSL2, 16 GB of RAM ([10 GB for WSL2](docs/monitoring.md#give-wsl2-enough-memory)), and K3s, `kubectl`, Helm 3, ArgoCD and `kubeseal`.
The [getting started guide](docs/getting-started.md) covers installing K3s and ArgoCD.

The committed passwords can only be decrypted by the original cluster. To deploy your own copy:

1. Fork the repository and replace `amen9999/erpnext-gitops` with your fork in `bootstrap/` and `argocd/`.
   In `argocd/apps/erpnext-prod.yaml`, set both `# release` lines to `main` until your first promotion.
2. Apply the root Application. ArgoCD creates everything else from Git:

   ```bash
   kubectl apply -f bootstrap/root-app.yaml
   ```

3. [Seal your own passwords](docs/secrets.md#set-up-a-new-cluster), including
   [the one of Grafana](docs/monitoring.md#set-the-grafana-password), commit and push them.
4. Wait for the applications to become `Synced` and `Healthy`, then open <http://erp-dev.localhost>:

   ```bash
   kubectl -n argocd get applications -w
   ```

On WSL2, see [Access from Windows](docs/troubleshooting.md#access-from-windows-wsl2).

## GitOps in action

| Scenario | Action | Result |
|---|---|---|
| Deploy | Change `replicaCount` in Git and push | ArgoCD scales the Deployment |
| Self-heal | `kubectl scale` by hand | ArgoCD restores the value from Git |
| Rollback | `git revert` and push | The previous state is redeployed |
| Release | Change the app in `images/` and push | CI tests the image, then ArgoCD deploys it to dev |
| Promote | Run the *Promote to prod* workflow and merge its pull request | Prod gets the image of dev and the current settings |

The steps and expected output are in [GitOps operations](docs/operations.md).

## Checks

[CI](.github/workflows/ci.yaml) runs on every pull request and on `main`:

- `yamllint`, `shellcheck` and `actionlint`
- `helm template` and `kustomize` rendering of both environments and of the monitoring
- schema validation with `kubeconform`, including the ArgoCD, Sealed Secrets and Prometheus resources
- the same ERPNext image in the chart and in the site Jobs
- no plain Kubernetes `Secret`, and a `gitleaks` scan of the whole history

The [image pipeline](docs/image-pipeline.md) also installs and upgrades a real site for each new image.

Run the main checks locally with `./scripts/validate.sh`.

## Documentation

| Guide | Content |
|---|---|
| [Getting started](docs/getting-started.md) | Install K3s and ArgoCD, bootstrap, first login |
| [GitOps operations](docs/operations.md) | Deploy, self-heal, roll back, promote, upgrade |
| [Image pipeline](docs/image-pipeline.md) | Custom image, tests, deployment to dev, promotion |
| [Backups and restore](docs/backups.md) | Daily backups, copy to another disk, restore |
| [Monitoring](docs/monitoring.md) | Prometheus, Grafana, alerts, memory settings |
| [Secrets](docs/secrets.md) | Seal, rotate and back up secrets |
| [Design decisions](docs/design-decisions.md) | Technical choices and the reasons behind them |
| [Troubleshooting](docs/troubleshooting.md) | WSL2 access and common errors |

## Limitations and roadmap

- Single node with `local-path` storage: no high availability, and data lives on one disk.
- ArgoCD polls Git, because GitHub cannot reach the cluster to send a webhook.
- Backups are on the same disk as the data until you [copy them elsewhere](docs/backups.md).
- Alerts are shown in Grafana, not sent by e-mail or chat.

## License

The configuration in this repository is under the [MIT License](LICENSE). ERPNext and the other
deployed components keep their own licenses.
