#!/bin/bash
# ==============================================================================
# One-time kernel tuning of the HOST (run as root) for a 128 GB / 32 core
# server running all three nodes.   sudo scripts/host-tuning.sh
#
# Huge pages: 3 nodes x 12 GB shared_buffers (+~5% for other shared memory)
#   = ~38 GB = 19500 pages of 2 MB. They are reserved permanently: lower
#   NR_HUGEPAGES if you lower shared_buffers. With huge_pages = try PostgreSQL
#   simply falls back to normal pages when not enough are reserved.
# ==============================================================================
set -Eeuo pipefail
[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }

NR_HUGEPAGES="${NR_HUGEPAGES:-19500}"

cat > /etc/sysctl.d/90-postgres-cluster.conf <<SYSCTL
# --- memory ---
vm.nr_hugepages = ${NR_HUGEPAGES}
vm.swappiness = 1
# Start background writeback early and cap dirty memory, so checkpoints and
# fsyncs never have to flush many GB at once (defaults are % of 128 GB).
vm.dirty_background_bytes = 268435456
vm.dirty_bytes = 1073741824
# --- network ---
net.core.somaxconn = 4096
net.ipv4.tcp_max_syn_backlog = 4096
net.ipv4.ip_local_port_range = 10240 65535
# --- many backends + async I/O ---
fs.aio-max-nr = 1048576
fs.file-max = 2097152
SYSCTL
sysctl --system >/dev/null
echo ">>> sysctl applied: /etc/sysctl.d/90-postgres-cluster.conf"

# Transparent huge pages cause latency spikes for databases; explicit huge
# pages (above) are used instead.
for f in enabled defrag; do
  [ -w /sys/kernel/mm/transparent_hugepage/$f ] && echo never > /sys/kernel/mm/transparent_hugepage/$f
done
cat > /etc/systemd/system/disable-thp.service <<'UNIT'
[Unit]
Description=Disable Transparent Huge Pages
After=sysinit.target local-fs.target
Before=docker.service

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'echo never > /sys/kernel/mm/transparent_hugepage/enabled; echo never > /sys/kernel/mm/transparent_hugepage/defrag'

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload && systemctl enable disable-thp.service >/dev/null 2>&1 || true
echo ">>> transparent huge pages disabled (persistent)"

grep -E 'HugePages_(Total|Free)' /proc/meminfo
echo ">>> done. If HugePages_Total is below ${NR_HUGEPAGES}, memory is fragmented: reboot once."
echo ">>> then restart the nodes one by one:  docker compose exec pg-1 patronictl restart pg-cluster"
