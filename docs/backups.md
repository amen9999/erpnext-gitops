# Backups and restore

| Backup | When | Kept | Folder |
|---|---|---|---|
| Daily | 02:00 (Africa/Tunis), or when the cluster is back if the PC was off | 7 | `/backups/daily/` |
| Before a migration | Once per new image, before the first try | 5 | `/backups/pre-migrate/` |

Each backup holds the database, the uploaded files and `site_config.json`, which contains the
encryption key. They are written to the `erpnext-backups` volume, not to the volume of the site. ArgoCD
never deletes this volume.

> On this single node, both volumes are on the same disk. Copy the backups elsewhere regularly.

The examples use prod. For dev, replace `erpnext-prod` with `erpnext-dev`, and `erp.localhost` with
`erp-dev.localhost`.

## Run a backup now

```bash
kubectl -n erpnext-prod create job backup-now --from=cronjob/erpnext-backup
kubectl -n erpnext-prod wait --for=condition=complete job/backup-now --timeout=10m
kubectl -n erpnext-prod logs job/backup-now
kubectl -n erpnext-prod delete job backup-now
```

## Copy the backups out of the cluster

On WSL2, this copies them to the Windows disk:

```bash
sudo cp -r /var/lib/rancher/k3s/storage/*_erpnext-prod_erpnext-backups /mnt/c/Users/<you>/
```

The backups contain company data, the database password and the encryption key. Never commit them.

## Restore

If the site files or the database are lost, the `erpnext-create-site` Job fails on purpose instead of
creating an empty site. Follow the steps below. To really start again from an empty site, first delete the
old database and move the backups away.

A restore replaces the current data. Try it on dev first.

1. Start a pod that has both the site and the backups:

   ```bash
   kubectl -n erpnext-prod create job restore --from=cronjob/erpnext-backup --dry-run=client -o json \
     | jq '.spec.template.spec.containers[0].args = ["sleep 7200"] | del(.spec.activeDeadlineSeconds)' \
     | kubectl apply -f -
   kubectl -n erpnext-prod wait --for=condition=ready pod -l job-name=restore
   kubectl -n erpnext-prod exec -it job/restore -- bash
   ```

2. In this pod, choose a backup:

   ```bash
   ls -d /backups/*/*/
   BACKUP=/backups/daily/<date>
   ```

3. Only if the site folder or its `site_config.json` was lost, put the configuration back:

   ```bash
   mkdir -p "sites/$SITE_NAME"
   cp "$BACKUP"/*-site_config_backup.json "sites/$SITE_NAME/site_config.json"
   ```

4. Restore. It asks for the MariaDB root password, which is in the `erpnext` Secret:

   ```bash
   bench --site "$SITE_NAME" restore --force \
     --db-root-username root \
     --with-public-files "$BACKUP"/*localhost-files.tar \
     --with-private-files "$BACKUP"/*-private-files.tar \
     "$BACKUP"/*-database.sql.gz
   ```

5. Let every pod use the database. `restore` only allows the pod that runs it:

   ```bash
   DB=$(jq -r .db_name "sites/$SITE_NAME/site_config.json")
   DB_PASS=$(jq -r .db_password "sites/$SITE_NAME/site_config.json")
   mariadb -h erpnext-mariadb-sts -u root -p -e "
     CREATE USER IF NOT EXISTS '$DB'@'%' IDENTIFIED BY '$DB_PASS';
     GRANT ALL PRIVILEGES ON \`$DB\`.* TO '$DB'@'%';"
   exit
   ```

6. Clean up, then click **Sync** on the Application in ArgoCD. The site Jobs check the site and migrate it
   if needed:

   ```bash
   kubectl -n erpnext-prod delete job restore
   ```

`images/erpnext/test.sh` runs this restore in CI, after deleting the site folder and the database.
