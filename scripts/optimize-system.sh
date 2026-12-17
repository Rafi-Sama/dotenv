#!/usr/bin/env bash
set -euo pipefail

echo "========================================================"
echo " Running System & Boot Acceleration Optimizations"
echo "========================================================"

echo ""
echo "[1/4] Disabling blocking background services..."
systemctl disable --now mariadb.service 2>/dev/null || true
systemctl disable linux-modules-cleanup.service 2>/dev/null || true

echo ""
echo "[2/4] Resolving orphaned and failing systemd units..."
# Mailpit service file in /etc references non-existent /usr/local/bin/mailpit
if [ -f /etc/systemd/system/mailpit.service ]; then
    echo "Backing up and removing orphaned /etc/systemd/system/mailpit.service..."
    mv /etc/systemd/system/mailpit.service /etc/systemd/system/mailpit.service.bak
fi

# Disable and mask dnsmasq so it doesn't conflict with systemd-resolved
systemctl disable --now dnsmasq.service 2>/dev/null || true
systemctl mask dnsmasq.service 2>/dev/null || true

# Reload systemd manager configuration
systemctl daemon-reload
systemctl reset-failed

echo ""
echo "[3/4] Enabling weekly automated maintenance timers..."
systemctl enable --now paccache.timer
systemctl enable --now fstrim.timer

echo ""
echo "[4/4] Pruning old pacman package archives (freeing ~10 GB)..."
paccache -r -k 2

echo ""
echo "========================================================"
echo " Optimization Completed Successfully!"
echo " Systemd failed unit check:"
systemctl --failed
echo "========================================================"
