#!/bin/bash
# Caramelo OS Installer
# Instalador CLI para instalar o sistema no disco

set -euo pipefail

# Cores
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()   { echo -e "${GREEN}[OK]${NC}   $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()  { echo -e "${RED}[ERR]${NC}  $*" >&2; }
log_step() { echo -e "${CYAN}==>${NC} $*"; }

# ============================================================================
# UTILITÁRIOS
# ============================================================================
confirm() {
    local msg="$1"
    echo -n "$msg [s/N]: "
    read -r response
    [[ "$response" =~ ^[Ss]$ ]]
}

# ============================================================================
# LIMPEZA
# ============================================================================
TARGET=/mnt/caramelo
SOURCE=/mnt/caramelo-src

cleanup() {
    umount -R "$TARGET" 2>/dev/null || true
    umount "$SOURCE" 2>/dev/null || true
}

# Nome da partição N de um disco. Discos cujo nome termina em número (NVMe,
# eMMC) usam "p" antes do número: /dev/nvme0n1p1, mas /dev/sda1.
part_path() {
    local disk="$1" num="$2"
    if [[ "$disk" =~ [0-9]$ ]]; then
        echo "${disk}p${num}"
    else
        echo "${disk}${num}"
    fi
}

# Espera o kernel criar os dispositivos das partições novas
wait_partitions() {
    partprobe "$DISK" 2>/dev/null || true
    udevadm settle
    local part
    for part in "$@"; do
        if [[ ! -b "$part" ]]; then
            log_err "Partição não encontrada: $part"
            exit 1
        fi
    done
}

# ============================================================================
# DETECTAR DISCO
# ============================================================================
detect_disks() {
    log_step "Detectando discos disponíveis..."
    
    # Não oferecer a própria mídia de instalação
    local live_source live_disk=""
    live_source=$(findmnt -no SOURCE /cdrom 2>/dev/null || true)
    if [[ -n "$live_source" ]]; then
        live_disk=$(lsblk -dnpo PKNAME "$live_source" 2>/dev/null || true)
        live_disk="${live_disk:-$live_source}"
    fi
    
    local disks=() name type
    while read -r name type; do
        [[ "$type" == "disk" && "$name" != "$live_disk" ]] || continue
        [[ "$name" != /dev/zram* && "$name" != /dev/fd* ]] || continue
        disks+=("$name")
    done < <(lsblk -dnpo NAME,TYPE)
    
    if [[ ${#disks[@]} -eq 0 ]]; then
        log_err "Nenhum disco encontrado!"
        exit 1
    fi
    
    echo ""
    echo "Discos disponíveis:"
    echo "-------------------"
    local i
    for i in "${!disks[@]}"; do
        echo "  $((i + 1)). $(lsblk -dnpo NAME,SIZE,MODEL "${disks[$i]}")"
    done
    echo ""
    
    local choice
    echo -n "Escolha o disco para instalação (número): "
    read -r choice
    if [[ ! "$choice" =~ ^[1-9][0-9]*$ ]] || (( choice > ${#disks[@]} )); then
        log_err "Seleção inválida!"
        exit 1
    fi
    
    DISK="${disks[$((choice - 1))]}"
    log_ok "Disco selecionado: $DISK"
}

# ============================================================================
# PARTICIONAMENTO
# ============================================================================
confirm_erase() {
    if ! confirm "TODOS os dados de $DISK serão apagados. Confirma?"; then
        log_info "Instalação cancelada. Nada foi alterado."
        exit 0
    fi
}

# Lê uma partição digitada pelo usuário e valida
ask_partition() {
    local prompt="$1" part
    while true; do
        read -r -p "$prompt: " part || exit 1
        [[ "$part" == /dev/* ]] || part="/dev/$part"
        if [[ -b "$part" ]]; then
            REPLY_PART="$part"
            return
        fi
        log_warn "$part não é uma partição"
    done
}

partition_manual() {
    log_info "Abrindo cfdisk para particionamento manual..."
    cfdisk "$DISK"
    wait_partitions
    
    echo "Partições detectadas:"
    lsblk -npo NAME,SIZE,FSTYPE,LABEL "$DISK"
    echo ""
    
    if [[ "$BOOT_MODE" == "uefi" ]]; then
        ask_partition "Partição EFI"
        EFI_PART="$REPLY_PART"
        if [[ "$(blkid -s TYPE -o value "$EFI_PART")" != "vfat" ]]; then
            if ! confirm "$EFI_PART não está em FAT32. Formatar?"; then
                log_err "A partição EFI precisa ser FAT32"
                exit 1
            fi
            mkfs.fat -F32 -n "EFI" "$EFI_PART"
        fi
    fi
    
    ask_partition "Partição Root"
    ROOT_PART="$REPLY_PART"
    if ! confirm "$ROOT_PART será formatada como ext4. Confirma?"; then
        log_info "Instalação cancelada."
        exit 0
    fi
    mkfs.ext4 -q -F -L "caramelo-root" "$ROOT_PART"
    
    if confirm "Usar uma partição de swap?"; then
        ask_partition "Partição Swap"
        SWAP_PART="$REPLY_PART"
        if [[ "$(blkid -s TYPE -o value "$SWAP_PART")" != "swap" ]]; then
            if confirm "$SWAP_PART será formatada como swap. Confirma?"; then
                mkswap -L "swap" "$SWAP_PART"
            else
                SWAP_PART=""
            fi
        fi
    fi
}

partition_auto_bios() {
    log_info "Criando tabela de partições MBR..."
    parted -s "$DISK" mklabel msdos
    parted -s "$DISK" mkpart primary ext4 1MiB 100%
    parted -s "$DISK" set 1 boot on
    
    ROOT_PART=$(part_path "$DISK" 1)
    wait_partitions "$ROOT_PART"
    
    log_info "Formatando $ROOT_PART como ext4..."
    mkfs.ext4 -q -F -L "caramelo-root" "$ROOT_PART"
}

partition_auto_uefi() {
    log_info "Criando tabela de partições GPT..."
    
    # Tamanho do swap (metade da RAM, entre 2GB e 8GB)
    local ram_gb swap_gb swap_end
    ram_gb=$(free -g | awk 'NR==2{print $2}')
    swap_gb=$((ram_gb / 2))
    if [[ $swap_gb -gt 8 ]]; then swap_gb=8; fi
    if [[ $swap_gb -lt 2 ]]; then swap_gb=2; fi
    swap_end=$((512 + swap_gb * 1024))
    
    parted -s "$DISK" mklabel gpt
    parted -s "$DISK" mkpart EFI fat32 1MiB 512MiB
    parted -s "$DISK" set 1 esp on
    parted -s "$DISK" mkpart SWAP linux-swap 512MiB ${swap_end}MiB
    parted -s "$DISK" mkpart ROOT ext4 ${swap_end}MiB 100%
    
    EFI_PART=$(part_path "$DISK" 1)
    SWAP_PART=$(part_path "$DISK" 2)
    ROOT_PART=$(part_path "$DISK" 3)
    wait_partitions "$EFI_PART" "$SWAP_PART" "$ROOT_PART"
    
    log_info "Formatando partições..."
    mkfs.fat -F32 -n "EFI" "$EFI_PART"
    mkswap -L "swap" "$SWAP_PART"
    mkfs.ext4 -q -F -L "caramelo-root" "$ROOT_PART"
}

partition_disk() {
    log_step "Particionando disco ($BOOT_MODE)..."
    
    echo ""
    echo "Opções de particionamento:"
    if [[ "$BOOT_MODE" == "uefi" ]]; then
        echo "  1. Automático (EFI + Root + Swap)"
    else
        echo "  1. Automático (todo o disco)"
    fi
    echo "  2. Manual (avançado)"
    echo ""
    echo -n "Escolha: "
    local part_choice
    read -r part_choice
    
    case "$part_choice" in
        1)
            confirm_erase
            "partition_auto_$BOOT_MODE"
            ;;
        2)
            partition_manual
            ;;
        *)
            log_err "Opção inválida!"
            exit 1
            ;;
    esac
    
    log_ok "Particionamento concluído"
}

# ============================================================================
# COPIAR SISTEMA
# ============================================================================
copy_system() {
    log_step "Copiando sistema para o disco..."
    
    mkdir -p "$TARGET" "$SOURCE"
    mount "$ROOT_PART" "$TARGET"
    
    if [[ -n "$EFI_PART" ]]; then
        mkdir -p "$TARGET/boot/efi"
        mount "$EFI_PART" "$TARGET/boot/efi"
    fi
    
    # Copiar da imagem original, não da sessão em uso: a sessão live tem um
    # usuário com auto-login e sudo sem senha que não pode ir para o disco.
    mount -o loop,ro "$SQUASHFS" "$SOURCE"
    
    log_info "Copiando arquivos (isso pode demorar)..."
    rsync -aHAX --info=progress2 "$SOURCE/" "$TARGET/"
    
    log_ok "Sistema copiado"
}

# ============================================================================
# CONFIGURAR SISTEMA
# ============================================================================
write_fstab() {
    log_info "Gerando fstab..."
    {
        echo "# <dispositivo> <ponto de montagem> <tipo> <opções> <dump> <pass>"
        echo "UUID=$(blkid -s UUID -o value "$ROOT_PART") / ext4 errors=remount-ro 0 1"
        if [[ -n "$EFI_PART" ]]; then
            echo "UUID=$(blkid -s UUID -o value "$EFI_PART") /boot/efi vfat umask=0077 0 1"
        fi
        if [[ -n "$SWAP_PART" ]]; then
            echo "UUID=$(blkid -s UUID -o value "$SWAP_PART") none swap sw 0 0"
        fi
    } > "$TARGET/etc/fstab"
}

create_user() {
    local fullname username attempt
    echo ""
    read -r -p "Nome completo do usuário: " fullname
    fullname="${fullname//[:,]/}"
    while true; do
        read -r -p "Nome de usuário (login): " username || exit 1
        if [[ ! "$username" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then
            log_warn "Use letras minúsculas, números, - e _, começando por letra"
        elif chroot "$TARGET" id "$username" &>/dev/null; then
            log_warn "O nome $username é reservado pelo sistema"
        else
            break
        fi
    done
    
    chroot "$TARGET" useradd -m -s /bin/bash -c "$fullname" -G sudo,audio,video,plugdev,netdev "$username"
    
    echo "Defina a senha para $username:"
    for attempt in 1 2 3; do
        if chroot "$TARGET" passwd "$username"; then
            return
        fi
        log_warn "Senha não definida (tentativa $attempt de 3)"
    done
    log_err "Não foi possível definir a senha"
    exit 1
}

configure_system() {
    log_step "Configurando sistema instalado..."
    
    # Mounts necessários para chroot
    local dir
    for dir in dev proc sys run; do
        mount --rbind "/$dir" "$TARGET/$dir"
        mount --make-rslave "$TARGET/$dir"
    done
    
    write_fstab
    
    # Hostname
    local hostname
    while true; do
        read -r -p "Digite o hostname do sistema: " hostname || exit 1
        if [[ "$hostname" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]; then
            break
        fi
        log_warn "Use apenas letras, números e hífen"
    done
    echo "$hostname" > "$TARGET/etc/hostname"
    printf '127.0.0.1   localhost\n127.0.1.1   %s\n' "$hostname" > "$TARGET/etc/hosts"
    
    # Relógio (timezone e locale já vêm configurados na imagem)
    hwclock --systohc || log_warn "Não foi possível ajustar o relógio de hardware"
    
    # Remover o que só faz sentido na sessão live (antes de criar o usuário,
    # que herda o /etc/skel)
    rm -f "$TARGET/usr/share/applications/install-caramelo.desktop" \
          "$TARGET/etc/skel/Desktop/install-caramelo.desktop" \
          "$TARGET/usr/local/bin/caramelo-install" \
          "$TARGET/etc/systemd/system/multi-user.target.wants/caramelo-live-boot-report.service" \
          "$TARGET/etc/systemd/system/caramelo-live-boot-report.service" \
          "$TARGET/usr/local/sbin/caramelo-live-boot-report"
    rmdir "$TARGET/etc/skel/Desktop" 2>/dev/null || true
    chroot "$TARGET" env DEBIAN_FRONTEND=noninteractive apt-get purge -y casper
    
    create_user
    
    log_ok "Sistema configurado"
}

# ============================================================================
# INSTALAR BOOTLOADER
# ============================================================================
install_bootloader() {
    log_step "Instalando kernel e bootloader..."
    
    if ! compgen -G "$TARGET/boot/vmlinuz-*" >/dev/null; then
        log_err "Nenhum kernel em $TARGET/boot"
        exit 1
    fi
    log_info "Gerando initramfs..."
    chroot "$TARGET" update-initramfs -c -k all
    
    if [[ -n "$EFI_PART" ]]; then
        log_info "Instalando GRUB para UEFI..."
        # O GRUB assinado pela Canonical só procura a configuração em
        # EFI/ubuntu, por isso o bootloader-id não pode ter outro nome.
        chroot "$TARGET" grub-install --target=x86_64-efi \
            --efi-directory=/boot/efi \
            --bootloader-id=ubuntu \
            --uefi-secure-boot \
            --no-nvram
        # Cópia em EFI/BOOT para firmwares que ignoram ou perdem a NVRAM
        chroot "$TARGET" grub-install --target=x86_64-efi \
            --efi-directory=/boot/efi \
            --uefi-secure-boot \
            --removable
        efibootmgr --quiet --create --disk "$(lsblk -dnpo PKNAME "$EFI_PART")" \
            --part "$(cat "/sys/class/block/${EFI_PART##*/}/partition")" \
            --label "Caramelo OS" --loader '\EFI\ubuntu\shimx64.efi' ||
            log_warn "Entrada UEFI não criada; o boot usará EFI/BOOT"
    else
        log_info "Instalando GRUB para BIOS..."
        chroot "$TARGET" grub-install --target=i386-pc "$DISK"
    fi
    
    chroot "$TARGET" update-grub
    
    log_ok "Bootloader instalado"
}

# ============================================================================
# FINALIZAR
# ============================================================================
finish() {
    log_step "Finalizando instalação..."
    
    # Desabilitar serviço de first-boot
    chroot "$TARGET" systemctl disable caramelo-first-boot.service 2>/dev/null || true
    
    sync
    cleanup
    
    log_ok "Instalação concluída!"
    echo ""
    echo -e "${GREEN}✅ Caramelo OS instalado com sucesso!${NC}"
    echo ""
    echo "Remova a mídia de instalação e reinicie o sistema."
    echo ""
    
    if confirm "Reiniciar agora?"; then
        reboot
    fi
}

# ============================================================================
# MAIN
# ============================================================================
main() {
    clear 2>/dev/null || true
    echo ""
    echo -e "${CYAN}╔══════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║${NC}           🍮 CARAMELO OS - Instalador                        ${CYAN}║${NC}"
    echo -e "${CYAN}║${NC}           Sistema Operacional Baseado em Ubuntu              ${CYAN}║${NC}"
    echo -e "${CYAN}╚══════════════════════════════════════════════════════════════╝${NC}"
    echo ""
    
    # Verificar se está rodando como root
    if [[ $EUID -ne 0 ]]; then
        log_err "Este instalador deve ser executado como root (sudo)"
        exit 1
    fi
    
    # Detectar modo de boot
    if [[ -d /sys/firmware/efi ]]; then
        BOOT_MODE="uefi"
        log_info "Modo de boot detectado: UEFI"
    else
        BOOT_MODE="bios"
        log_info "Modo de boot detectado: BIOS (Legacy)"
    fi
    
    SQUASHFS=/cdrom/casper/filesystem.squashfs
    if [[ ! -f "$SQUASHFS" ]]; then
        log_err "Imagem do sistema não encontrada em $SQUASHFS"
        log_info "Execute o instalador a partir da mídia live do Caramelo OS"
        exit 1
    fi
    
    EFI_PART=""
    SWAP_PART=""
    trap cleanup EXIT
    
    # Disclaimer
    echo ""
    echo -e "${YELLOW}⚠️  AVISO: Este processo irá apagar todos os dados do disco selecionado!${NC}"
    echo ""
    
    if ! confirm "Deseja continuar com a instalação?"; then
        log_info "Instalação cancelada."
        exit 0
    fi
    
    # Executar etapas
    detect_disks
    
    partition_disk
    
    copy_system
    configure_system
    install_bootloader
    finish
}

main "$@"
