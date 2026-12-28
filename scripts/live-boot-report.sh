#!/bin/bash
# Roda dentro do sistema live, só em VM. Escreve na serial se o usuário live
# chegou a uma sessão gráfica. Lido por scripts/test-iso.sh.

report() { echo "$1" > /dev/ttyS0; }

for _ in $(seq 120); do
    while read -r session _; do
        [[ -n "$session" ]] || continue
        props="$(loginctl show-session "$session" -p Name -p Type -p Active 2>/dev/null)"
        if [[ "$props" == *"Name=caramelo"* && "$props" == *"Active=yes"* ]] &&
           grep -qE 'Type=(x11|wayland)' <<< "$props"; then
            report "CARAMELO_LIVE_OK $(tr '\n' ' ' <<< "$props")"
            exit 0
        fi
    done < <(loginctl list-sessions --no-legend 2>/dev/null)
    sleep 2
done
report "CARAMELO_LIVE_FAIL sem sessao grafica; $(systemctl --failed --no-legend --plain | tr '\n' ';')"
