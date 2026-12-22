# Image pipeline

ERPNext runs from a custom image: the official `frappe/erpnext` image plus the apps in
`images/erpnext/apps/`. A commit is built, tested and deployed to dev without any manual step. Prod
needs an approval.

```mermaid
flowchart LR
    commit[Commit in images/] --> build[Build] --> test[Test on a<br/>temporary site]
    test --> ghcr[(ghcr.io)]
    ghcr --> bump[Commit the new tag<br/>in envs/dev]
    bump --> argodev[ArgoCD<br/>deploys dev]
    argodev -.->|validated by a person| pr[Promote workflow:<br/>pull request for prod]
    pr -->|merge| argoprod[ArgoCD<br/>deploys prod]
```

CI has no access to the cluster. It only writes to Git, and ArgoCD pulls from Git.

| Step | Where |
|---|---|
| Build, test, push, deploy to dev | [`image.yaml`](../.github/workflows/image.yaml) |
| Open the pull request for prod | [`promote.yaml`](../.github/workflows/promote.yaml) |
| Write a tag in the chart values and in the site Jobs | [`set-image.sh`](../scripts/set-image.sh) |
| Point prod to a release | [`set-release.sh`](../scripts/set-release.sh) |
| Migrate the site after a rollout | [`migrate-job.yaml`](../site/base/migrate-job.yaml) |

Images are named `ghcr.io/amen9999/erpnext:<ERPNext version>-<commit>`. A tag is never overwritten, so Git
always says exactly which code runs in each environment.

## The custom app

`erpnext_tunisia` checks the tax ID (*matricule fiscal*) of Tunisian customers and suppliers. It
rewrites `1234567aam000` as `1234567A/A/M/000`, and shows a warning when the format is wrong. It uses
Frappe hooks, so ERPNext itself is not modified.

## One-time setup

1. **Allow the promote workflow to open pull requests.** In the repository, go to *Settings > Actions >
   General > Workflow permissions* and check *Allow GitHub Actions to create and approve pull requests*.
2. **Make the image public.** GitHub creates the package as private, so the first *Deploy to dev* job
   fails on purpose and dev keeps its current image. Open the package from your GitHub profile, then
   *Package settings > Change visibility > Public*, and re-run the failed job.

The image contains only open source code, and no password. To keep it private instead, seal a
`docker-registry` Secret in each namespace, reference it in `imagePullSecrets` in the values and in the
two site Jobs, and remove the visibility check from `image.yaml`. Never commit the registry token in clear.

## What the test covers

[`test.sh`](../images/erpnext/test.sh) starts MariaDB and Valkey, creates a site with the image
that prod runs, then upgrades it to the new image with the scripts of the real Kubernetes Jobs. It checks that:

- the app is installed, the database migrated and the scheduler enabled
- the tax ID hook works on a real document
- a second sync does not migrate again
- a broken site that holds company data is never recreated
- a lost site is never replaced by an empty one, and is restored from the daily backup

Run it locally with:

```bash
docker build -t local/erpnext:test images/erpnext
images/erpnext/test.sh local/erpnext:test
```

## Migration

`erpnext-migrate` is an ArgoCD `PostSync` hook: it starts once all pods run the new image. It backs up
the site, installs missing apps, runs `bench migrate` and enables the scheduler. It does nothing
more than the last step when the image has not changed.

If a migration fails, the next try keeps the first backup. See [Backups and restore](backups.md).
