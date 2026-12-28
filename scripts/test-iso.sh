#!/bin/bash
# Dá boot na ISO em QEMU e espera a sessão gráfica live subir.
# Uso: scripts/test-iso.sh <arquivo.iso> [bios|uefi]
set -euo pipefail

ISO="${1:?Uso: $0 <arquivo.iso> [bios|uefi]}"
MODE="${2:-bios}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-300}"
WORK=$(mktemp -d)
QEMU_PID=""
trap '[[ -n "$QEMU_PID" ]] && kill "$QEMU_PID" 2>/dev/null; rm -rf "$WORK"' EXIT

args=(-m 4096 -smp 2 -display none -vga std -cdrom "$ISO" -boot d
      -nic none -serial "file:$WORK/serial.log")

if [[ -w /dev/kvm ]]; then
    args+=(-enable-kvm -cpu host)
else
    echo "Aviso: sem KVM, o boot será bem mais lento"
    args+=(-cpu max)
fi

if [[ "$MODE" == "uefi" ]]; then
    for dir in /usr/share/OVMF /usr/share/edk2/ovmf; do
        for suffix in _4M.fd .fd; do
            if [[ -f "$dir/OVMF_CODE$suffix" && -f "$dir/OVMF_VARS$suffix" ]]; then
                code="$dir/OVMF_CODE$suffix"
                cp "$dir/OVMF_VARS$suffix" "$WORK/vars.fd"
                break 2
            fi
        done
    done
    [[ -n "${code:-}" ]] || { echo "OVMF não encontrado (pacote ovmf)" >&2; exit 1; }
    args+=(-machine q35
           -drive "if=pflash,format=raw,readonly=on,file=$code"
           -drive "if=pflash,format=raw,file=$WORK/vars.fd")
fi

touch "$WORK/serial.log"
qemu-system-x86_64 "${args[@]}" &
QEMU_PID=$!

start=$SECONDS
while (( SECONDS - start < BOOT_TIMEOUT )); do
    if grep -aq CARAMELO_LIVE_OK "$WORK/serial.log"; then
        echo "OK ($MODE): sessão live em $((SECONDS - start))s"
        exit 0
    fi
    if grep -a CARAMELO_LIVE_FAIL "$WORK/serial.log"; then
        exit 1
    fi
    kill -0 "$QEMU_PID" 2>/dev/null || { echo "QEMU encerrou antes da hora" >&2; exit 1; }
    sleep 2
done
echo "FALHA ($MODE): sem sessão live em ${BOOT_TIMEOUT}s" >&2
tail -c 2000 "$WORK/serial.log" >&2
exit 1
