#!/bin/bash
set -euo pipefail

# Caramelo OS ISO Generator
# Gera ISO bootável a partir do chroot criado pelo build.sh
# Uso: sudo ./iso.sh --desktop=[gnome|kde] --output=/path/to/iso

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Configurações padrão
DESKTOP="gnome"
OUTPUT_DIR="$PROJECT_ROOT/out"
ARCH="amd64"
CARAMELO_VERSION="0.1.0"

# Cores
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()   { echo -e "${GREEN}[OK]${NC}   $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()  { echo -e "${RED}[ERR]${NC}  $*" >&2; }

# ============================================================================
# UTILITÁRIOS
# ============================================================================
cleanup() {
    if [[ -n "${CHROOT_DIR:-}" && -d "$CHROOT_DIR" ]]; then
        umount -lf "$CHROOT_DIR/dev" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/proc" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/sys" 2>/dev/null || true
    fi
}

check_chroot() {
    if [[ ! -d "$CHROOT_DIR/bin" ]]; then
        log_err "Chroot não encontrado em $CHROOT_DIR"
        log_info "Execute primeiro: sudo ./build.sh --desktop=$DESKTOP"
        exit 1
    fi
}

check_dependencies() {
    local deps=("mksquashfs" "xorriso" "grub-mkstandalone" "mkfs.vfat" "mcopy")
    local missing=()
    for dep in "${deps[@]}"; do
        if ! command -v "$dep" &>/dev/null; then
            missing+=("$dep")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        log_err "Dependências faltando: ${missing[*]}"
        log_info "Instale com: sudo apt-get install grub-common xorriso squashfs-tools mtools dosfstools"
        exit 1
    fi
    log_ok "Dependências OK"
}

# ============================================================================
# PREPARAR CHROOT PARA ISO
# ============================================================================
prepare_chroot() {
    log_info "Preparando chroot para ISO..."
    
    KERNEL_VERSION=$(find "$CHROOT_DIR/boot" -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' | sort -V | tail -1 | sed 's/^vmlinuz-//')
    if [[ -z "$KERNEL_VERSION" ]]; then
        log_err "Nenhum kernel encontrado em $CHROOT_DIR/boot"
        exit 1
    fi
    
    mount --bind /dev "$CHROOT_DIR/dev"
    mount --bind /proc "$CHROOT_DIR/proc"
    mount --bind /sys "$CHROOT_DIR/sys"
    
    log_info "Gerando initramfs para kernel $KERNEL_VERSION..."
    rm -f "$CHROOT_DIR/boot/initrd.img-$KERNEL_VERSION"
    chroot "$CHROOT_DIR" update-initramfs -c -k "$KERNEL_VERSION"
    
    # mksquashfs não pode ler /proc, /sys e /dev montados: além de inchar a
    # imagem, a leitura trava.
    cleanup
    local dir
    for dir in dev proc sys run; do
        if mountpoint -q "$CHROOT_DIR/$dir"; then
            log_err "$CHROOT_DIR/$dir continua montado"
            exit 1
        fi
    done
    
    log_ok "Chroot preparado"
}

# ============================================================================
# CRIAR ESTRUTURA ISO
# ============================================================================
setup_iso_structure() {
    log_info "Criando estrutura ISO..."
    
    mkdir -p "$ISO_DIR/boot/grub" "$ISO_DIR/casper" "$ISO_DIR/.disk"
    
    cp "$CHROOT_DIR/boot/vmlinuz-$KERNEL_VERSION" "$ISO_DIR/casper/vmlinuz"
    cp "$CHROOT_DIR/boot/initrd.img-$KERNEL_VERSION" "$ISO_DIR/casper/initrd.img"
    
    # O GRUB localiza a mídia por este arquivo
    echo "Caramelo OS $CARAMELO_VERSION ($DESKTOP) - $ARCH" > "$ISO_DIR/.disk/info"
    
    log_ok "Estrutura ISO criada"
}

# ============================================================================
# CRIAR SQUASHFS
# ============================================================================
create_squashfs() {
    log_info "Criando filesystem.squashfs (isso pode demorar)..."
    
    # zstd: compressão muito mais rápida que xz no build e no boot live.
    # Nível 3 para builds do dia a dia; use SQUASHFS_COMP_LEVEL=19 em releases
    # para uma ISO menor, ao custo de mais CPU.
    #
    # O kernel fica na imagem: é dela que o instalador copia o sistema. Só o
    # initrd live sai, porque o instalador gera um próprio. Também ficam de fora
    # ~150MB de firmware de switches de datacenter, que o linux-firmware obriga
    # a instalar.
    mksquashfs "$CHROOT_DIR" "$ISO_DIR/casper/filesystem.squashfs" \
        -noappend \
        -no-progress \
        -comp zstd \
        -Xcompression-level "${SQUASHFS_COMP_LEVEL:-3}" \
        -b 1M \
        -wildcards \
        -e 'boot/initrd.img-*' \
           'usr/lib/firmware/mellanox/mlxsw_spectrum*' \
           'usr/lib/firmware/mrvl/prestera' \
           'var/cache/apt/archives/*' \
           'var/lib/apt/lists/*' \
           'tmp/*' \
           'var/tmp/*'
    
    local squash_size
    squash_size=$(du -h "$ISO_DIR/casper/filesystem.squashfs" | cut -f1)
    log_ok "SquashFS criado: $squash_size"
}

# ============================================================================
# CONFIGURAR GRUB2 (BIOS + UEFI)
# ============================================================================
setup_grub() {
    log_info "Configurando GRUB2..."
    
    local args="boot=casper locale=pt_BR.UTF-8 console-setup/layoutcode=br"
    cat > "$ISO_DIR/boot/grub/grub.cfg" <<EOF
set timeout=10
set default=0

set menu_color_normal=white/black
set menu_color_highlight=black/light-gray

menuentry "Caramelo OS $CARAMELO_VERSION ($DESKTOP)" {
    linux /casper/vmlinuz $args quiet splash ---
    initrd /casper/initrd.img
}

menuentry "Caramelo OS $CARAMELO_VERSION ($DESKTOP) - modo seguro de video" {
    linux /casper/vmlinuz $args nomodeset ---
    initrd /casper/initrd.img
}
EOF
    
    # BIOS: GRUB embutido em uma imagem El Torito
    local grub_pc="$CHROOT_DIR/usr/lib/grub/i386-pc"
    cat > "$ISO_WORK_DIR/bios.cfg" <<'EOF'
search --no-floppy --set=root --file /.disk/info
set prefix=($root)/boot/grub
configfile /boot/grub/grub.cfg
EOF
    grub-mkstandalone \
        --directory="$grub_pc" \
        --format=i386-pc \
        --output="$ISO_WORK_DIR/core.img" \
        --install-modules="linux normal iso9660 biosdisk memdisk search search_fs_file tar ls configfile" \
        --modules="linux normal iso9660 biosdisk search search_fs_file configfile" \
        --locales="" --fonts="" --themes="" \
        "boot/grub/grub.cfg=$ISO_WORK_DIR/bios.cfg"
    cat "$grub_pc/cdboot.img" "$ISO_WORK_DIR/core.img" > "$ISO_DIR/boot/grub/bios.img"
    
    log_ok "GRUB configurado"
}

# ============================================================================
# CONFIGURAR UEFI
# ============================================================================
setup_uefi() {
    log_info "Configurando UEFI..."
    
    # shim e GRUB assinados pela Canonical, os mesmos da ISO do Ubuntu: o boot
    # funciona também com Secure Boot. O gcdx64 é a variante para mídia óptica,
    # que procura /.disk/info e carrega /boot/grub/grub.cfg.
    local shim="$CHROOT_DIR/usr/lib/shim/shimx64.efi.signed.latest"
    [[ -f "$shim" ]] || shim="$CHROOT_DIR/usr/lib/shim/shimx64.efi.signed"
    
    # O firmware exige uma partição FAT, não o .efi solto dentro da ISO
    EFI_IMG="$ISO_WORK_DIR/efiboot.img"
    rm -f "$EFI_IMG"
    mkfs.vfat -C -F 16 -n CARAMELOEFI "$EFI_IMG" 10240 >/dev/null
    mmd -i "$EFI_IMG" ::/EFI ::/EFI/BOOT
    mcopy -i "$EFI_IMG" "$shim" ::/EFI/BOOT/BOOTX64.EFI
    mcopy -i "$EFI_IMG" "$CHROOT_DIR/usr/lib/shim/mmx64.efi" ::/EFI/BOOT/mmx64.efi
    mcopy -i "$EFI_IMG" "$CHROOT_DIR/usr/lib/grub/x86_64-efi-signed/gcdx64.efi.signed" ::/EFI/BOOT/grubx64.efi
    
    log_ok "UEFI configurado"
}

# ============================================================================
# GERAR ISO FINAL
# ============================================================================
generate_iso() {
    log_info "Gerando ISO bootável..."
    
    local iso_name="caramelo-os-${CARAMELO_VERSION}-${DESKTOP}-${ARCH}.iso"
    local iso_path="$OUTPUT_DIR/$iso_name"
    rm -f "$iso_path" "$iso_path.sha256"
    
    # Conferido pelo casper-md5check no boot live
    (cd "$ISO_DIR" && find . -type f ! -name md5sum.txt ! -path ./boot/grub/bios.img -print0 |
        sort -z | xargs -0 md5sum > "$ISO_WORK_DIR/md5sum.txt")
    mv "$ISO_WORK_DIR/md5sum.txt" "$ISO_DIR/md5sum.txt"
    
    # Mesmo layout da ISO oficial do Ubuntu: híbrida para USB e DVD, com a
    # imagem EFI anexada como partição GPT.
    xorriso -as mkisofs \
        -r -J -joliet-long -iso-level 3 \
        -V "CARAMELO_OS" \
        --grub2-mbr "$CHROOT_DIR/usr/lib/grub/i386-pc/boot_hybrid.img" \
        -partition_offset 16 \
        --mbr-force-bootable \
        -append_partition 2 28732ac11ff8d211ba4b00a0c93ec93b "$EFI_IMG" \
        -appended_part_as_gpt \
        -iso_mbr_part_type a2a0d0ebe5b9334487c068b6b72699c7 \
        -c /boot.catalog \
        -b /boot/grub/bios.img \
        -no-emul-boot -boot-load-size 4 -boot-info-table --grub2-boot-info \
        -eltorito-alt-boot \
        -e '--interval:appended_partition_2:::' \
        -no-emul-boot \
        -o "$iso_path" \
        "$ISO_DIR"
    
    if [[ -f "$iso_path" ]]; then
        local iso_size
        iso_size=$(du -h "$iso_path" | cut -f1)
        log_ok "ISO gerada: $iso_path ($iso_size)"
        
        # Gerar checksum
        cd "$OUTPUT_DIR"
        sha256sum "$iso_name" > "${iso_name}.sha256"
        log_ok "Checksum SHA256: ${iso_name}.sha256"
    else
        log_err "Falha ao gerar ISO"
        exit 1
    fi
}

# ============================================================================
# MAIN
# ============================================================================
main() {
    # Parse args
    while [[ $# -gt 0 ]]; do
        case $1 in
            --desktop=*)
                DESKTOP="${1#*=}"
                shift
                ;;
            --output=*)
                OUTPUT_DIR="${1#*=}"
                shift
                ;;
            *)
                echo "Uso: $0 --desktop=[gnome|kde] --output=/path"
                exit 1
                ;;
        esac
    done
    
    if [[ ! -d "$OUTPUT_DIR" ]]; then
        log_err "Diretório de saída não encontrado: $OUTPUT_DIR"
        exit 1
    fi
    OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
    
    echo "💿 Caramelo OS ISO Generator"
    echo "   Desktop: $DESKTOP"
    echo "   Arch: $ARCH"
    echo "   Output: $OUTPUT_DIR"
    echo ""
    
    # Diretórios
    WORK_DIR="$OUTPUT_DIR/work/$DESKTOP"
    CHROOT_DIR="$WORK_DIR/chroot"
    ISO_WORK_DIR="$WORK_DIR/iso-work"
    ISO_DIR="$ISO_WORK_DIR/iso-root"
    
    mkdir -p "$ISO_WORK_DIR" "$ISO_DIR"
    
    # Verificações
    check_chroot
    check_dependencies
    
    # Trap para cleanup
    trap cleanup EXIT INT TERM
    
    # Executar
    prepare_chroot
    setup_iso_structure
    create_squashfs
    setup_grub
    setup_uefi
    generate_iso
    
    # Cleanup
    cleanup
    trap - EXIT INT TERM
    
    echo ""
    log_ok "ISO gerada com sucesso!"
    log_info "Arquivo: $OUTPUT_DIR/caramelo-os-${CARAMELO_VERSION}-${DESKTOP}-${ARCH}.iso"
    log_info "Checksum: $OUTPUT_DIR/caramelo-os-${CARAMELO_VERSION}-${DESKTOP}-${ARCH}.iso.sha256"
}

main "$@"
