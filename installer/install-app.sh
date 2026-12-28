#!/bin/bash
# Instala um programa do Flathub no sistema que está em <raiz>.
# Uso: install-app <raiz> <id>
set -euo pipefail

ROOT="${1:?Uso: $0 <raiz> <id>}"
APP="${2:?Uso: $0 <raiz> <id>}"

# Baixa direto no disco de destino: na sessão live, /var fica na memória
export FLATPAK_SYSTEM_DIR="${ROOT%/}/var/lib/flatpak"
export FLATPAK_SYSTEM_CACHE_DIR="${ROOT%/}/var/tmp/flatpak-cache"
mkdir -p "$FLATPAK_SYSTEM_CACHE_DIR"
trap 'rm -rf "$FLATPAK_SYSTEM_CACHE_DIR"' EXIT

flatpak install --system --noninteractive --or-update flathub "$APP"
