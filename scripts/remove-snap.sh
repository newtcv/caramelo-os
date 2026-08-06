#!/bin/bash
# remove-snap.sh - Remove snap completamente de um sistema Ubuntu

set -e

echo "🚫 Removendo snap..."

# Parar serviços
sudo systemctl stop snapd 2>/dev/null || true
sudo systemctl stop snapd.socket 2>/dev/null || true
sudo systemctl stop snapd.seeded.service 2>/dev/null || true

# Desabilitar serviços
sudo systemctl disable snapd 2>/dev/null || true
sudo systemctl disable snapd.socket 2>/dev/null || true
sudo systemctl disable snapd.seeded.service 2>/dev/null || true

# Remover snaps instalados
for snap in $(snap list 2>/dev/null | tail -n +2 | awk '{print $1}'); do
    echo "   Removendo snap: $snap"
    sudo snap remove "$snap" 2>/dev/null || true
done

# Aguardar remoção
sleep 2

# Remover pacotes snapd
sudo apt-get purge -y snapd || true

# Limpar restos
sudo rm -rf ~/snap
sudo rm -rf /snap
sudo rm -rf /var/snap
sudo rm -rf /var/lib/snapd
sudo rm -rf /var/cache/snapd
sudo rm -rf /usr/lib/snapd
sudo rm -rf /etc/snap

# Prevenir reinstalação
sudo mkdir -p /etc/apt/preferences.d
sudo tee /etc/apt/preferences.d/nosnap.pref > /dev/null <<EOF
Package: snapd
Pin: release a=*
Pin-Priority: -10
EOF

echo "✅ Snap removido com sucesso!"
