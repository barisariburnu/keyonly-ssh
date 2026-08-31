#!/usr/bin/env bash
set -euo pipefail
target="$1"; user=root
cat > /usr/bin/systemctl <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in reload) exit 0;; is-active) echo active;; *) exit 2;; esac
EOF
chmod +x /usr/bin/systemctl
if [[ "$target" == ubuntu ]]; then service=ssh.service; sshd_bin=/usr/sbin/sshd; else service=sshd.service; sshd_bin=/sbin/sshd; fi
audit="$(/src/lib/remote/audit-linux.sh --target-user "$user")"
grep -qx "TARGET_OS=$target" <<<"$audit"; grep -qx "SERVICE_NAME=$service" <<<"$audit"
apply="$(/src/lib/remote/apply-linux.sh --service "$service" --sshd-bin "$sshd_bin" --backup-root /root/keyonly-integration)"
grep -qx 'APPLY_STATUS=success' <<<"$apply"; /src/lib/remote/verify-linux.sh --service "$service" --sshd-bin "$sshd_bin" | grep -qx 'VERIFY_STATUS=success'
id="$(awk -F= '$1=="BACKUP_ID"{print $2}' <<<"$apply")"
/src/lib/remote/rollback-linux.sh --service "$service" --sshd-bin "$sshd_bin" --backup-root /root/keyonly-integration --backup-id "$id" | grep -qx 'ROLLBACK_STATUS=success'
echo "CONTAINER_${target^^}_OK"
