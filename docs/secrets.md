# Secrets

Passwords are committed only in encrypted form, with
[Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets). The controller in `kube-system`
holds the private key and turns each `SealedSecret` into a normal Kubernetes `Secret`.

| Secret | Key | Used for |
|---|---|---|
| `erpnext` | `mariadb-root-password` | MariaDB root password |
| `erpnext-site-admin` | `password` | ERPNext `Administrator` password |

The Grafana password and the Discord webhook have their own scripts, see
[Monitoring](monitoring.md#set-the-grafana-password).

Both exist in each environment, in `site/overlays/<env>/sealed-secrets.yaml`. A sealed value only
works for its own name and namespace, so a dev value cannot be reused in prod.

## Seal a value

This reads the password without showing it or saving it in the shell history:

```bash
read -rs PASSWORD
printf '%s' "$PASSWORD" | kubeseal --raw \
  --namespace erpnext-dev --name erpnext-site-admin
unset PASSWORD
```

Paste the output as the value of the key in `encryptedData`, then commit and push. For prod, also
[promote](operations.md#promote-from-dev-to-prod): prod reads its secrets from its release.

## Set up a new cluster

A new cluster has a new key and cannot decrypt the committed values. Either restore the original
key (see [Back up the key](#back-up-the-key)), or seal new passwords:

1. Wait for the controller:

   ```bash
   kubectl -n kube-system rollout status deploy/sealed-secrets-controller
   ```

2. Seal the two values above for `erpnext-dev`, then for `erpnext-prod`.
3. Replace them in `site/overlays/<env>/sealed-secrets.yaml`, commit and push.

## Rotate a password

MariaDB and ERPNext read these passwords only when they are first created, so changing the
`Secret` is not enough. Change the password in the application as well. For the ERPNext administrator:

```bash
kubectl -n erpnext-dev exec -it deploy/erpnext-gunicorn -- \
  bench --site erp-dev.localhost set-admin-password     # asks for the password
```

For the MariaDB root password, change it in the database first:

```bash
kubectl -n erpnext-dev exec -it erpnext-mariadb-sts-0 -- mariadb -u root -p     # asks for the current one
```

```sql
ALTER USER 'root'@'%' IDENTIFIED BY '<new password>', 'root'@'localhost' IDENTIFIED BY '<new password>';
```

Then [seal](#seal-a-value) the same password with `--name erpnext`, as `mariadb-root-password`. ERPNext itself uses
another database user, so it keeps running.

## Back up the key

Without the private key, a rebuilt cluster cannot decrypt anything in this repository:

```bash
kubectl -n kube-system get secret \
  -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml > sealed-secrets-key.yaml
```

The controller adds a new key every 30 days, and seals new values with it. Repeat this backup after sealing
a value: an older backup may not contain the key it needs.

Keep this file outside Git, for example in a password manager. To restore it:

```bash
kubectl apply -f sealed-secrets-key.yaml
kubectl -n kube-system rollout restart deploy/sealed-secrets-controller
```

## Safeguards

- `.gitignore` excludes key backups, password lists, `.env` files and kubeconfigs.
- CI rejects any plain `Secret` manifest and scans the whole history with `gitleaks`.
