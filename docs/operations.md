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
> already changed. Restore a backup instead.

## Promote from dev to prod

1. Test the change in dev.
2. Copy it from `envs/dev/values.yaml` to `envs/prod/values.yaml` in a pull request.
3. Merge once CI is green, then follow the rollout:

   ```bash
   kubectl -n erpnext-prod rollout status deploy/erpnext-nginx
   ```

## Upgrade ERPNext

`envs/common-values.yaml` is shared with prod, so override the version in dev first.

1. Find the new chart version and its ERPNext version:

   ```bash
   helm repo add frappe https://helm.erpnext.com
   helm search repo frappe/erpnext --versions | head
   ```

2. In dev only, set the new versions in three places:
   - `targetRevision` of the chart in `argocd/apps/erpnext-dev.yaml`
   - `image.tag` in `envs/dev/values.yaml`
   - the site Job image in `site/overlays/dev/kustomization.yaml`:

     ```yaml
     images:
       - name: frappe/erpnext
         newTag: <new version>
     ```

3. Run `./scripts/validate.sh`, which fails if the two images differ, then push.
4. Migrate the database when the new pods are running:

   ```bash
   kubectl -n erpnext-dev exec deploy/erpnext-gunicorn -- \
     bench --site erp-dev.localhost migrate
   ```

5. When dev is validated, back up prod. Then move the version to `envs/common-values.yaml` and
   `site/base/create-site-job.yaml`, remove the dev overrides, update
   `argocd/apps/erpnext-prod.yaml`, and migrate `erp.localhost` in `erpnext-prod`.
