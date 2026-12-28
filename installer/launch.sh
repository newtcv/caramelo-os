#!/bin/bash
# Abre o instalador gráfico a partir da sessão live.
# Enquanto ele estiver aberto, a tela não apaga e o computador não suspende.
keep_awake=()
if command -v gnome-session-inhibit >/dev/null; then
    # O GNOME ignora o bloqueio de inatividade do systemd
    keep_awake=(gnome-session-inhibit --inhibit idle:suspend --reason "Instalando o Caramelo OS")
fi

# Roda como root na tela do usuário; em Wayland isso exige passar pelo XWayland.
exec "${keep_awake[@]}" sudo --preserve-env=DISPLAY,XAUTHORITY,LANG,LANGUAGE \
    systemd-inhibit --what=idle:sleep --who="Instalador Caramelo OS" --why="Instalando o sistema" \
    env QT_QPA_PLATFORM=xcb calamares
