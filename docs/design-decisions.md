# Design decisions

| Decision | Reason |
|---|---|
| Official `frappe/erpnext` chart, pinned to an exact version | It is maintained by the vendor, and pinning makes deployments reproducible. An upgrade is a commit. |
| App of Apps | Adding an application means adding a file in `argocd/apps/`. Nothing else is applied by hand. |
| No prune in prod | A bad commit, such as a deleted file, cannot remove prod resources by itself. |
| Dedicated AppProject | The ERPNext Applications can only use two repositories and two namespaces. |
| MariaDB 11.8 through the chart's `mariadb-sts` | The MariaDB client in recent ERPNext images requires TLS. MariaDB enables it by default since 11.4; the chart's default, 10.6, does not. |
| `local-path` storage with `ReadWriteOnce` | The chart asks for `ReadWriteMany`, which needs NFS. On a single node, all pods can share a `ReadWriteOnce` volume. This does not work on several nodes. |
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
`site/base/` checks the database and repairs the site. It is a `Sync` hook, because a `PostSync`
hook waits for all pods to be healthy.
