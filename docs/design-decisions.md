# Design decisions

| Decision | Reason |
|---|---|
| Official `frappe/erpnext` chart, pinned to an exact version | It is maintained by the vendor, and pinning makes deployments reproducible. An upgrade is a commit. |
| Custom image built on the official one | It adds an app without rebuilding ERPNext, so a build takes minutes. The official image is pinned by digest. |
| CI commits the image tag, ArgoCD deploys it | GitHub needs no access to the cluster, which is not reachable from the Internet anyway. A rollback is a `git revert`. |
| Dev follows `main`, prod follows a release tag | Images, shared values and site Jobs are all tried in dev first. Prod changes only when a pull request moves it to a new release. |
| App of Apps | Adding an application means adding a file in `argocd/apps/`. Nothing else is applied by hand. |
| Prod cannot be deleted by a commit | The prod Application does not prune its resources. It also has no `resources-finalizer`, and has `Prune=false,Delete=false`, so deleting its file in Git leaves prod running. |
| Dedicated AppProject | The ERPNext Applications can only use two repositories and two namespaces. |
| Network policies in each environment | Without them, a dev pod can reach the prod database. Each environment only accepts its own pods, and Traefik on nginx. K3s enforces them without an extra component. |
| MariaDB 11.8 through the chart's `mariadb-sts` | The MariaDB client in recent ERPNext images requires TLS. MariaDB enables it by default since 11.4; the chart's default, 10.6, does not. |
| `local-path` storage with `ReadWriteOnce` | The chart asks for `ReadWriteMany`, which needs NFS. On a single node, all pods can share a `ReadWriteOnce` volume. This does not work on several nodes. |
| Monitoring in the `default` project | It installs CRDs and cluster roles, which the ERPNext AppProject forbids. |
| Reduced kube-prometheus-stack | One PC runs everything. Metrics are read once a minute, and the API server metrics that K3s adds to the kubelet are dropped. In a test on an empty K3s, this kept 429 of 28,278 kubelet series. |
| Alerts sent to Discord | A webhook needs no mail server or mail password. Its URL lets anyone post in the channel, so it is stored as a Sealed Secret. |
| `frappeSiteNameHeader` set to the site name | Frappe selects the site from the `Host` header. Forcing it also makes `kubectl port-forward` work. |

## Jobs under ArgoCD

**Fixed names.** The chart puts a timestamp in its Job names. ArgoCD would see a new Job at each
refresh, never be in sync, and start Jobs in a loop.

**`ignoreDifferences` on Job specs.** A Job cannot be modified once created, so an image upgrade
would fail with `field is immutable`. To run the configure Job again, change the `-vN` suffix of its
name in `envs/common-values.yaml`.

**Custom configure script.** Recent ERPNext images need `webserver_host` and `webserver_port` to
start socketio, and chart 8.0.97 does not set them.

**Own site creation Job.** The chart's Job only checks that the site folder exists. If a first run
fails halfway, it reports that the site exists although the database is empty. The Job in
`site/base/` checks the database and repairs the site, but never recreates one that holds a company. If the site files or the
database are lost while a database with a company or a backup exists, it stops with an error instead of
creating an empty site. It is a `Sync` hook, because a `PostSync`
hook waits for all pods to be healthy.

**Migration after the rollout.** The migrate Job is a `PostSync` hook, because old pods cannot load an
app that their image does not contain. For a short time, the new code runs on the old schema.
