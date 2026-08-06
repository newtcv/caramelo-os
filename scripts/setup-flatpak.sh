#!/bin/bash
# setup-flatpak.sh - Configurar Flatpak com Flathub

set -e

echo "📦 Configurando Flatpak..."

# Instalar flatpak se não estiver instalado
if ! command -v flatpak &> /dev/null; then
    sudo apt-get update
    sudo apt-get install -y flatpak gnome-software-plugin-flatpak
fi

# Adicionar Flathub
flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

# Atualizar
flatpak update -y

echo "✅ Flatpak configurado com sucesso!"
echo ""
echo "Apps recomendados do Flathub:"
echo "   flatpak install flathub com.spotify.Client"
echo "   flatpak install flathub com.discordapp.Discord"
echo "   flatpak install flathub org.telegram.desktop"
echo "   flatpak install flathub com.visualstudio.code"
echo "   flatpak install flathub com.valvesoftware.Steam"
