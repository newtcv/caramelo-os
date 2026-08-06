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
# DETECTAR DISCO
# ============================================================================
detect_disks() {
    log_step "Detectando discos disponíveis..."
    
    local disks
    disks=$(lsblk -dno NAME,SIZE,MODEL -e 7,11,254 | grep -v loop | grep -v sr)
    
    if [[ -z "$disks" ]]; then
        log_err "Nenhum disco encontrado!"
        exit 1
    fi
    
    echo ""
    echo "Discos disponíveis:"
    echo "-------------------"
    local i=1
    while IFS= read -r line; do
        echo "  $i. $line"
        ((i++))
    done <<< "$disks"
    echo ""
    
    echo -n "Escolha o disco para instalação (número): "
    read -r choice
    
    DISK=$(lsblk -dno NAME -e 7,11,254 | grep -v loop | grep -v sr | sed -n "${choice}p")
    
    if [[ -z "$DISK" ]]; then
        log_err "Seleção inválida!"
        exit 1
    fi
    
    DISK="/dev/$DISK"
    log_ok "Disco selecionado: $DISK"
}

# ============================================================================
# PARTICIONAMENTO (BIOS)
# ============================================================================
partition_bios() {
    log_step "Particionando disco (BIOS/MBR)..."
    
    # Perguntar se quer criptografia
    echo ""
    echo "Opções de particionamento:"
    echo "  1. Automático (todo o disco)"
    echo "  2. Manual (avançado)"
    echo ""
    echo -n "Escolha: "
    read -r part_choice
    
    if [[ "$part_choice" == "2" ]]; then
        log_info "Abrindo cfdisk para particionamento manual..."
        cfdisk "$DISK"
        
        # Detectar partições criadas
        ROOT_PART=$(lsblk -nro NAME "$DISK" | grep -E "${DISK#/dev/}[0-9]+" | head -1)
        ROOT_PART="/dev/$ROOT_PART"
    else
        # Automático - criar tabela MBR com partição única
        log_info "Criando tabela de partições MBR..."
        parted -s "$DISK" mklabel msdos
        parted -s "$DISK" mkpart primary ext4 1MiB 100%
        parted -s "$DISK" set 1 boot on
        
        ROOT_PART="${DISK}1"
        
        # Formatar
        log_info "Formatando $ROOT_PART como ext4..."
        mkfs.ext4 -F -L "caramelo-root" "$ROOT_PART"
    fi
    
    log_ok "Particionamento concluído"
}

# ============================================================================
# PARTICIONAMENTO (UEFI)
# ============================================================================
partition_uefi() {
    log_step "Particionando disco (UEFI/GPT)..."
    
    echo ""
    echo "Opções de particionamento:"
    echo "  1. Automático (EFI + Root + Swap)"
    echo "  2. Manual (avançado)"
    echo ""
    echo -n "Escolha: "
    read -r part_choice
    
    if [[ "$part_choice" == "2" ]]; then
        log_info "Abrindo cfdisk para particionamento manual..."
        cfdisk "$DISK"
        
        # Detectar partições
        local parts
        parts=$(lsblk -nro NAME "$DISK" | grep -E "${DISK#/dev/}[0-9]+" | sed 's/^/\/dev\//')
        
        echo "Partições detectadas:"
        echo "$parts"
        echo ""
        echo -n "Partição EFI: "
        read -r EFI_PART
        echo -n "Partição Root: "
        read -r ROOT_PART
        echo -n "Partição Swap (opcional, deixe em branco se não houver): "
        read -r SWAP_PART
    else
        # Automático - GPT com EFI, Root e Swap
        log_info "Criando tabela de partições GPT..."
        
        # Calcular tamanho do disco em GB
        local disk_size_gb
        disk_size_gb=$(lsblk -dno SIZE -b "$DISK" | awk '{print int($1/1024/1024/1024)}')
        
        # Tamanho do swap (metade da RAM, máximo 8GB)
        local ram_gb
        ram_gb=$(free -g | awk 'NR==2{print $2}')
        local swap_gb=$((ram_gb / 2))
        [[ $swap_gb -gt 8 ]] && swap_gb=8
        [[ $swap_gb -lt 2 ]] && swap_gb=2
        
        # Criar partições
        parted -s "$DISK" mklabel gpt
        parted -s "$DISK" mkpart EFI fat32 1MiB 512MiB
        parted -s "$DISK" set 1 esp on
        parted -s "$DISK" mkpart SWAP linux-swap 512MiB $((512 + swap_gb * 1024))MiB
        parted -s "$DISK" mkpart ROOT ext4 $((512 + swap_gb * 1024))MiB 100%
        
        EFI_PART="${DISK}1"
        SWAP_PART="${DISK}2"
        ROOT_PART="${DISK}3"
        
        # Formatar
        log_info "Formatando partições..."
        mkfs.fat -F32 -n "EFI" "$EFI_PART"
        mkswap -L "swap" "$SWAP_PART"
        mkfs.ext4 -F -L "caramelo-root" "$ROOT_PART"
    fi
    
    log_ok "Particionamento concluído"
}

# ============================================================================
# COPIAR SISTEMA
# ============================================================================
copy_system() {
    log_step "Copiando sistema para o disco..."
    
    # Montar
    mkdir -p /mnt/caramelo
    mount "$ROOT_PART" /mnt/caramelo
    
    if [[ -n "${EFI_PART:-}" ]]; then
        mkdir -p /mnt/caramelo/boot/efi
        mount "$EFI_PART" /mnt/caramelo/boot/efi
    fi
    
    # Copiar sistema do live
    log_info "Copiando arquivos (isso pode demorar)..."
    rsync -aHAX --progress \
        --exclude="/dev/*" \
        --exclude="/proc/*" \
        --exclude="/sys/*" \
        --exclude="/tmp/*" \
        --exclude="/run/*" \
        --exclude="/mnt/*" \
        --exclude="/media/*" \
        --exclude="/lost+found" \
        / /mnt/caramelo/
    
    log_ok "Sistema copiado"
}

# ============================================================================
# CONFIGURAR SISTEMA
# ============================================================================
configure_system() {
    log_step "Configurando sistema instalado..."
    
    # Mounts necessários para chroot
    mount --bind /dev /mnt/caramelo/dev
    mount --bind /proc /mnt/caramelo/proc
    mount --bind /sys /mnt/caramelo/sys
    mount --bind /run /mnt/caramelo/run
    
    # Fstab
    log_info "Gerando fstab..."
    genfstab -U /mnt/caramelo > /mnt/caramelo/etc/fstab
    
    # Hostname
    echo -n "Digite o hostname do sistema: "
    read -r hostname
    echo "$hostname" > /mnt/caramelo/etc/hostname
    
    # Timezone
    log_info "Configurando timezone..."
    chroot /mnt/caramelo ln -sf /usr/share/zoneinfo/America/Sao_Paulo /etc/localtime
    chroot /mnt/caramelo hwclock --systohc
    
    # Locale
    chroot /mnt/caramelo locale-gen pt_BR.UTF-8
    
    # Usuário
    echo ""
    echo -n "Nome completo do usuário: "
    read -r fullname
    echo -n "Nome de usuário (login): "
    read -r username
    
    chroot /mnt/caramelo useradd -m -c "$fullname" -G sudo,audio,video,netdev "$username"
    echo "Defina a senha para $username:"
    chroot /mnt/caramelo passwd "$username"
    
    # Desabilitar auto-login (só no live)
    if [[ -f /mnt/caramelo/etc/gdm3/custom.conf ]]; then
        sed -i 's/AutomaticLoginEnable=true/AutomaticLoginEnable=false/' /mnt/caramelo/etc/gdm3/custom.conf
    fi
    
    if [[ -f /mnt/caramelo/etc/sddm.conf.d/autologin.conf ]]; then
        rm -f /mnt/caramelo/etc/sddm.conf.d/autologin.conf
    fi
    
    log_ok "Sistema configurado"
}

# ============================================================================
# INSTALAR BOOTLOADER
# ============================================================================
install_bootloader() {
    log_step "Instalando bootloader..."
    
    if [[ -n "${EFI_PART:-}" ]]; then
        # UEFI
        log_info "Instalando GRUB para UEFI..."
        chroot /mnt/caramelo grub-install --target=x86_64-efi \
            --efi-directory=/boot/efi \
            --bootloader-id=CarameloOS \
            --removable
    else
        # BIOS
        log_info "Instalando GRUB para BIOS..."
        chroot /mnt/caramelo grub-install --target=i386-pci "$DISK"
    fi
    
    # Gerar config
    chroot /mnt/caramelo update-grub
    
    log_ok "Bootloader instalado"
}

# ============================================================================
# FINALIZAR
# ============================================================================
finish() {
    log_step "Finalizando instalação..."
    
    # Desabilitar serviço de first-boot
    chroot /mnt/caramelo systemctl disable caramelo-first-boot.service 2>/dev/null || true
    
    # Unmount
    umount -R /mnt/caramelo/dev 2>/dev/null || true
    umount -R /mnt/caramelo/proc 2>/dev/null || true
    umount -R /mnt/caramelo/sys 2>/dev/null || true
    umount -R /mnt/caramelo/run 2>/dev/null || true
    umount -R /mnt/caramelo/boot/efi 2>/dev/null || true
    umount -R /mnt/caramelo 2>/dev/null || true
    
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
    clear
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
    
    if [[ "$BOOT_MODE" == "uefi" ]]; then
        partition_uefi
    else
        partition_bios
    fi
    
    copy_system
    configure_system
    install_bootloader
    finish
}

main "$@"
