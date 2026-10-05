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
    if [[ -n "${ISO_WORK_DIR:-}" && -d "$ISO_WORK_DIR" ]]; then
        log_warn "Limpando diretório de trabalho ISO..."
        umount -lf "$ISO_WORK_DIR/chroot/dev" 2>/dev/null || true
        umount -lf "$ISO_WORK_DIR/chroot/proc" 2>/dev/null || true
        umount -lf "$ISO_WORK_DIR/chroot/sys" 2>/dev/null || true
        umount -lf "$ISO_WORK_DIR/chroot/run" 2>/dev/null || true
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
    local deps=("mksquashfs" "xorriso" "grub-mkimage" "grub-mkstandalone")
    local missing=()
    for dep in "${deps[@]}"; do
        if ! command -v "$dep" &>/dev/null; then
            missing+=("$dep")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        log_err "Dependências faltando: ${missing[*]}"
        log_info "Instale com: sudo apt-get install syslinux isolinux grub-pc-bin grub-efi-amd64-bin xorriso squashfs-tools"
        exit 1
    fi
    log_ok "Dependências OK"
}

# ============================================================================
# PREPARAR CHROOT PARA ISO
# ============================================================================
prepare_chroot() {
    log_info "Preparando chroot para ISO..."
    
    # Remontar filesystems
    mount --bind /dev "$CHROOT_DIR/dev"
    mount --bind /proc "$CHROOT_DIR/proc"
    mount --bind /sys "$CHROOT_DIR/sys"
    mount --bind /run "$CHROOT_DIR/run"
    
    # Re-gerar initramfs (apenas do kernel em uso)
    local kernel_version
    kernel_version=$(ls "$CHROOT_DIR/boot/vmlinuz-"* 2>/dev/null | head -1 | sed 's/.*vmlinuz-//')
    if [[ -n "$kernel_version" ]]; then
        log_info "Gerando initramfs para kernel $kernel_version..."
        chroot "$CHROOT_DIR" update-initramfs -c -k "$kernel_version" || true
    else
        log_warn "Nenhum kernel encontrado no chroot; pulando initramfs"
    fi
    
    # Desmontar filesystems virtuais antes do squashfs:
    # mksquashfs não deve ler /proc, /sys, /dev montados (warnings, I/O errors)
    log_info "Desmontando filesystems virtuais do chroot..."
    umount -lf "$CHROOT_DIR/dev" 2>/dev/null || true
    umount -lf "$CHROOT_DIR/proc" 2>/dev/null || true
    umount -lf "$CHROOT_DIR/sys" 2>/dev/null || true
    umount -lf "$CHROOT_DIR/run" 2>/dev/null || true
    
    # Garantir que o kernel está instalado
    if [[ ! -f "$CHROOT_DIR/vmlinuz" ]]; then
        local kernel_version
        kernel_version=$(ls "$CHROOT_DIR/boot/vmlinuz-"* 2>/dev/null | head -1 | sed 's/.*vmlinuz-//')
        if [[ -n "$kernel_version" ]]; then
            cp "$CHROOT_DIR/boot/vmlinuz-$kernel_version" "$CHROOT_DIR/vmlinuz"
            cp "$CHROOT_DIR/boot/initrd.img-$kernel_version" "$CHROOT_DIR/initrd.img"
        fi
    fi
    
    log_ok "Chroot preparado"
}

# ============================================================================
# CRIAR ESTRUTURA ISO
# ============================================================================
setup_iso_structure() {
    log_info "Criando estrutura ISO..."
    
    # Diretórios
    mkdir -p "$ISO_DIR/boot/grub"
    mkdir -p "$ISO_DIR/casper"
    mkdir -p "$ISO_DIR/isolinux"
    mkdir -p "$ISO_DIR/EFI/boot"
    
    # Copiar kernel e initramfs
    local kernel_version
    kernel_version=$(ls "$CHROOT_DIR/boot/vmlinuz-"* 2>/dev/null | head -1 | sed 's/.*vmlinuz-//')
    
    cp "$CHROOT_DIR/boot/vmlinuz-$kernel_version" "$ISO_DIR/casper/vmlinuz"
    cp "$CHROOT_DIR/boot/initrd.img-$kernel_version" "$ISO_DIR/casper/initrd.img"
    
    log_ok "Estrutura ISO criada"
}

# ============================================================================
# CRIAR SQUASHFS
# ============================================================================
create_squashfs() {
    log_info "Criando filesystem.squashfs (isso pode demorar)..."
    
    # zstd: compressão muito mais rápida que xz tanto no build quanto no boot live.
    # Nível ajustável via SQUASHFS_COMP_LEVEL (default 3: rápido mesmo em runners
    # de 2 vCPU; níveis altos como 15/19 podem custar 10x mais tempo CPU)
    local comp_level="${SQUASHFS_COMP_LEVEL:-3}"
    mksquashfs "$CHROOT_DIR" "$ISO_DIR/casper/filesystem.squashfs" \
        -comp zstd \
        -Xcompression-level "$comp_level" \
        -b 1M \
        -processors "$(nproc)" \
        -e boot \
        -e var/cache/apt/archives \
        -e var/lib/apt/lists \
        -e tmp \
        -e var/tmp \
        -e "*.iso" \
        -e "*.tar.gz"
    
    local squash_size
    squash_size=$(du -h "$ISO_DIR/casper/filesystem.squashfs" | cut -f1)
    log_ok "SquashFS criado: $squash_size"
}

# ============================================================================
# CONFIGURAR GRUB2 (BIOS + UEFI)
# ============================================================================
setup_grub() {
    log_info "Configurando GRUB2..."
    
    # GRUB config
    cat > "$ISO_DIR/boot/grub/grub.cfg" <<EOF
set timeout=10
set default=0

# Cores
set menu_color_normal=white/black
set menu_color_highlight=black/light-gray

# Título
menuentry "🍮 Caramelo OS $CARAMELO_VERSION ($DESKTOP)" {
    linux /casper/vmlinuz boot=casper quiet splash ---
    initrd /casper/initrd.img
}

menuentry "🍮 Caramelo OS $CARAMELO_VERSION ($DESKTOP) (modo seguro)" {
    linux /casper/vmlinuz boot=casper nomodeset quiet splash ---
    initrd /casper/initrd.img
}

menuentry "🔧 Memtest86+" {
    linux16 /boot/memtest86+.bin
}
EOF
    
    # Configurar casper
    cat > "$ISO_DIR/isolinux/isolinux.cfg" <<EOF
DEFAULT caramelo
LABEL caramelo
  MENU LABEL 🍮 Caramelo OS $CARAMELO_VERSION ($DESKTOP)
  KERNEL /casper/vmlinuz
  APPEND initrd=/casper/initrd.img boot=casper quiet splash ---
TIMEOUT 100
UI gfxboot bootlogo
EOF
    
    log_ok "GRUB configurado"
}

# ============================================================================
# CONFIGURAR UEFI
# ============================================================================
setup_uefi() {
    log_info "Configurando UEFI..."
    
    # Criar imagem EFI bootável
    mkdir -p "$ISO_WORK_DIR/efi-boot"
    dd if=/dev/zero of="$ISO_WORK_DIR/efi-boot/efiboot.img" bs=1M count=10
    mkfs.vfat -F 32 "$ISO_WORK_DIR/efi-boot/efiboot.img" >/dev/null 2>&1 || \
        mkfs.fat -F 32 "$ISO_WORK_DIR/efi-boot/efiboot.img" >/dev/null 2>&1
    
    mkdir -p "$ISO_WORK_DIR/efi-mount"
    mount -o loop "$ISO_WORK_DIR/efi-boot/efiboot.img" "$ISO_WORK_DIR/efi-mount"
    
    # Instalar GRUB EFI
    grub-install --target=x86_64-efi \
        --efi-directory="$ISO_WORK_DIR/efi-mount" \
        --boot-directory="$ISO_DIR/boot" \
        --removable \
        --no-nvram \
        --no-bootloader-id \
        2>/dev/null || true
    
    # Copiar arquivo EFI
    if [[ -f "$ISO_WORK_DIR/efi-mount/EFI/boot/bootx64.efi" ]]; then
        mkdir -p "$ISO_DIR/EFI/boot"
        cp "$ISO_WORK_DIR/efi-mount/EFI/boot/bootx64.efi" "$ISO_DIR/EFI/boot/"
    fi
    
    umount "$ISO_WORK_DIR/efi-mount" 2>/dev/null || true
    rm -rf "$ISO_WORK_DIR/efi-mount"
    
    log_ok "UEFI configurado"
}

# ============================================================================
# GERAR ISO FINAL
# ============================================================================
generate_iso() {
    log_info "Gerando ISO bootável..."
    
    local iso_name="caramelo-os-${CARAMELO_VERSION}-${DESKTOP}-${ARCH}.iso"
    local iso_path="$OUTPUT_DIR/$iso_name"
    
    # Copiar bootloader files
    if [[ -f /usr/lib/ISOLINUX/isolinux.bin ]]; then
        cp /usr/lib/ISOLINUX/isolinux.bin "$ISO_DIR/isolinux/"
    fi
    if [[ -f /usr/lib/syslinux/modules/bios/ldlinux.c32 ]]; then
        cp /usr/lib/syslinux/modules/bios/ldlinux.c32 "$ISO_DIR/isolinux/"
    fi
    
    # Gerar ISO com xorriso
    xorriso -as mkisofs \
        -iso-level 3 \
        -full-iso9660-filenames \
        -volid "CARAMELO_OS" \
        -eltorito-boot isolinux/isolinux.bin \
        -eltorito-catalog isolinux/isolinux.cat \
        -no-emul-boot -boot-load-size 4 -boot-info-table \
        --eltorito-alt-boot \
        -e EFI/boot/bootx64.efi \
        -no-emul-boot -isohybrid-gpt-basdat \
        -isohybrid-mbr /usr/lib/ISOLINUX/isohdpfx.bin \
        -output "$iso_path" \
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
    echo "💿 Caramelo OS ISO Generator"
    echo "   Desktop: $DESKTOP"
    echo "   Arch: $ARCH"
    echo "   Output: $OUTPUT_DIR"
    echo ""
    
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
    
    # Diretórios
    WORK_DIR="$OUTPUT_DIR/work"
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
