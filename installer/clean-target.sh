#!/bin/bash
# Remove do sistema recém-copiado o que só faz sentido na sessão live.
# Usado pelo Calamares e por caramelo-install.
# Uso: clean-target <raiz>  (com /dev, /proc e /sys montados na raiz)
set -euo pipefail

ROOT="${1:?Uso: $0 <raiz>}"
if [[ "$(realpath "$ROOT")" == "/" || ! -d "$ROOT/etc" ]]; then
    echo "Raiz inválida: $ROOT" >&2
    exit 1
fi

# Só saem se nada mais precisar delas (o Plasma precisa)
chroot "$ROOT" apt-mark auto qml-module-qtquick2 qml-module-qtquick-window2

chroot "$ROOT" env DEBIAN_FRONTEND=noninteractive \
    apt-get purge -y --autoremove casper calamares

rm -f "$ROOT/etc/systemd/system/multi-user.target.wants/caramelo-live-boot-report.service" \
      "$ROOT/etc/systemd/system/caramelo-live-boot-report.service" \
      "$ROOT/usr/local/sbin/caramelo-live-boot-report" \
      "$ROOT/usr/share/applications/install-caramelo.desktop" \
      "$ROOT/etc/skel/Desktop/install-caramelo.desktop" \
      "$ROOT/usr/local/bin/caramelo-install" \
      "$ROOT/usr/local/bin/caramelo-installer" \
      "$ROOT/usr/local/lib/caramelo/clean-target"
rmdir "$ROOT/etc/skel/Desktop" 2>/dev/null || true
rm -rf "$ROOT/etc/calamares" "$ROOT/usr/lib/calamares"
