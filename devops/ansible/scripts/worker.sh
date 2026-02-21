#!/bin/bash
# worker.sh – K8s worker node setup
set -euo pipefail

echo "=== [worker] Joining Kubernetes cluster ==="
# Wait until master has generated the join command
for i in {1..20}; do
  if [ -f /vagrant/join-command.sh ]; then
    bash /vagrant/join-command.sh
    break
  fi
  echo "Waiting for join-command.sh... (attempt $i)"
  sleep 15
done

echo "=== [worker] Installing Node Exporter ==="
useradd -rs /bin/false node_exporter || true
NODE_EXPORTER_VERSION="1.7.0"
cd /tmp
wget -q "https://github.com/prometheus/node_exporter/releases/download/v${NODE_EXPORTER_VERSION}/node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz"
tar xzf node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz
cp node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64/node_exporter /usr/local/bin/
chown node_exporter:node_exporter /usr/local/bin/node_exporter

cat <<EOF | tee /etc/systemd/system/node_exporter.service
[Unit]
Description=Node Exporter
After=network.target

[Service]
User=node_exporter
ExecStart=/usr/local/bin/node_exporter
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable node_exporter && systemctl start node_exporter

echo "=== [worker] Done ==="
