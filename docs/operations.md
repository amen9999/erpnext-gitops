# GitOps operations

Every change goes through Git. ArgoCD polls the repository every few minutes; click **Refresh** in
its UI to apply a commit right away.

## Deploy a change

1. In `envs/dev/values.yaml`, change `worker.gunicorn.replicaCount` from `1` to `2`.
2. Commit and push to `main`, directly or through a pull request.
3. Watch the rollout:

   ```bash
   kubectl -n erpnext-dev get deploy erpnext-gunicorn -w
   ```

The Application goes `OutOfSync`, then `Synced`, and the Deployment reaches `2/2`. Prod does not
change, because its values are in another file.

## Self-heal

Change the cluster by hand:

```bash
kubectl -n erpnext-dev scale deploy erpnext-gunicorn --replicas=5
kubectl -n erpnext-dev get deploy erpnext-gunicorn -w
```

ArgoCD detects the drift and restores the number of replicas defined in Git.

## Roll back

```bash
git revert <commit>
git push
```

ArgoCD redeploys the previous state, and Git keeps the history of the incident and its fix.

> Do not go back to an older ERPNext version this way after a database migration: the schema has
> already changed. Restore a backup instead. In the same way, do not go back to the official image
> once a site has the `erpnext_tunisia` app: uninstall the app from the site first.

## Promote from dev to prod

Prod runs a release: a tag of this repository. Promoting creates a new release from `main`, with the image
of dev, the shared settings in `envs/common-values.yaml` and `site/base/`, and the prod settings in
`envs/prod/` and `site/overlays/prod/`.

1. Check that dev works and that its `erpnext-migrate` Job succeeded:

   ```bash
   kubectl -n erpnext-dev logs job/erpnext-migrate
   ```

2. On GitHub, open *Actions > Promote to prod > Run workflow*. It tags a release and opens a pull
   request that points prod to it, with the list of changes. The workflow checks do not start by themselves on this pull request, because it
   is opened by GitHub Actions.
3. Merge it, then follow the rollout:

   ```bash
   kubectl -n erpnext-prod rollout status deploy/erpnext-gunicorn
   ```

To change a prod setting, edit `envs/prod/values.yaml` on `main`, then promote. Until then, prod does not
see it. The Application itself (`argocd/apps/erpnext-prod.yaml`, with the chart version) is not part of a
release and applies directly.

To go back to the previous release, revert the promotion pull request. Read the warning in
[Roll back](#roll-back) first if the image changed.

## Upgrade ERPNext

1. In `images/erpnext/Dockerfile`, change the version and the digest of the official image:

   ```bash
   docker buildx imagetools inspect frappe/erpnext:<new version> --format '{{.Manifest.Digest}}'
   ```

2. Open a pull request. CI builds the image and tests the installation of the app.
3. Merge it. The new image is deployed to dev, and the database is backed up and migrated.
4. When dev is validated, promote the image to prod as above.

If the new version also needs a new chart, change `targetRevision` in `argocd/apps/erpnext-dev.yaml`
first, then in `argocd/apps/erpnext-prod.yaml`.
