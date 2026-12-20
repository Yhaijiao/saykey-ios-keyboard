#!/bin/bash
# Re-run the first-boot steps after the driver package step; safe to repeat.
# Reads the Tailscale key from this instance's own user data (IMDSv2).
set -euxo pipefail
exec >> /var/log/saykey-bootstrap.log 2>&1
export DEBIAN_FRONTEND=noninteractive
ver=$(dpkg-query -W -f='${Package}\n' 'linux-modules-nvidia-*' 2>/dev/null | sed -nE 's/^linux-modules-nvidia-([0-9]+-server)(-open)?-.*/\1/p' | head -n1 || true)
[ -n "$ver" ] && apt-get install -y "nvidia-utils-$ver" || true
command -v tailscale || curl -fsSL https://tailscale.com/install.sh | sh
if ! tailscale status >/dev/null 2>&1; then
  T=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')
  KEY=$(curl -s -H "X-aws-ec2-metadata-token: $T" http://169.254.169.254/latest/user-data | sed -nE "s/.*--auth-key='([^']+)'.*/\1/p")
  set +x; tailscale up --auth-key="$KEY" --hostname=saykey-aws --ssh; set -x
fi
cat > /etc/systemd/system/saykey-setup-guard.service <<'UNIT'
[Unit]
Description=Power off a SayKey server that was never set up
ConditionPathExists=!/srv/capswriter/app/cloud/idle_stop.sh
[Service]
Type=oneshot
ExecStart=/usr/bin/systemctl --no-block poweroff
UNIT
cat > /etc/systemd/system/saykey-setup-guard.timer <<'UNIT'
[Unit]
Description=Power off a SayKey server that was never set up
[Timer]
OnBootSec=60min
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable saykey-setup-guard.timer
touch /var/lib/saykey-bootstrap-done
systemctl --no-block reboot
