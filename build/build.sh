#!/bin/bash
set -euo pipefail

# Caramelo OS Build Script
# Uso: sudo ./build.sh --desktop=[gnome|kde] --output=/path/to/iso
# Opcional: --apt-cache=/path (cache de pacotes persistente)
#           --from=<fase> (reexecuta a partir da fase dada; fases anteriores são puladas)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Configurações padrão
DESKTOP="gnome"
OUTPUT_DIR="$PROJECT_ROOT/out"
ARCH="amd64"
UBUNTU_VERSION="noble"  # 24.04
CARAMELO_VERSION="0.1.0"
APT_CACHE_DIR=""
FROM_PHASE=""

# Cores
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# ============================================================================
# UTILITÁRIOS
# ============================================================================
log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()   { echo -e "${GREEN}[OK]${NC}   $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()  { echo -e "${RED}[ERR]${NC}  $*" >&2; }

# Extrai nomes de pacotes de um arquivo de lista (ignora comentários e vazias)
package_list() {
    local file="$1"
    [[ -f "$file" ]] || { log_err "Lista de pacotes não encontrada: $file"; exit 1; }
    grep -vE '^\s*(#|$)' "$file" | tr '\n' ' '
}

# Verificar espaço em disco
check_disk_space() {
    local required_gb=14
    if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
        required_gb=12
    fi
    local available_kb
    available_kb=$(df -P "$OUTPUT_DIR" 2>/dev/null | awk 'NR==2 {print $4}' || df -P "$PROJECT_ROOT" | awk 'NR==2 {print $4}')
    local available_gb=$((available_kb / 1024 / 1024))
    
    if [[ $available_gb -lt $required_gb ]]; then
        log_err "Espaço insuficiente: ${available_gb}GB disponível, ${required_gb}GB necessários."
        exit 1
    fi
    log_ok "Espaço em disco: ${available_gb}GB disponível"
}

# Verificar dependências
check_dependencies() {
    local deps=("debootstrap" "chroot" "mksquashfs" "xorriso")
    local missing=()
    for dep in "${deps[@]}"; do
        if ! command -v "$dep" &>/dev/null; then
            missing+=("$dep")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        log_err "Dependências faltando: ${missing[*]}"
        log_info "Instale com: sudo apt-get install debootstrap squashfs-tools xorriso"
        exit 1
    fi
    log_ok "Dependências OK"
}

# Cleanup seguro com trap
cleanup() {
    if [[ -n "${CHROOT_DIR:-}" && -d "$CHROOT_DIR" ]]; then
        log_warn "Executando cleanup de mounts..."
        umount -lf "$CHROOT_DIR/dev" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/proc" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/sys" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/run" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/tmp" 2>/dev/null || true
    fi
}

# Garante que os filesystems do chroot estão montados
ensure_mounts() {
    mountpoint -q "$CHROOT_DIR/dev"  || mount --bind /dev "$CHROOT_DIR/dev"
    mountpoint -q "$CHROOT_DIR/proc" || mount --bind /proc "$CHROOT_DIR/proc"
    mountpoint -q "$CHROOT_DIR/sys"  || mount --bind /sys "$CHROOT_DIR/sys"
    mountpoint -q "$CHROOT_DIR/run"  || mount --bind /run "$CHROOT_DIR/run"
}

# Executa uma fase com marker de progresso.
# Fases já concluídas (marker presente) são puladas, exceto se
# --from=<fase> pedir reexecução a partir dali.
run_phase() {
    local phase="$1"
    local func="$2"
    local markers_dir="$WORK_DIR/.markers"
    local marker="$markers_dir/$phase"

    if [[ -f "$marker" && "$FROM_PHASE" == "" ]]; then
        log_info "Fase '$phase' já concluída; pulando (use --from=$phase para reexecutar)"
        return 0
    fi

    if [[ -d "$CHROOT_DIR/bin" && "$phase" != "base" ]]; then
        ensure_mounts
    fi
    log_info "==> Fase: $phase"
    "$func"
    mkdir -p "$markers_dir"
    touch "$marker"
}

# ============================================================================
# SETUP BASE
# ============================================================================
setup_base() {
    log_info "Criando base do sistema com debootstrap..."
    
    if [[ ! -d "$CHROOT_DIR/bin" ]]; then
        debootstrap --arch="$ARCH" "$UBUNTU_VERSION" "$CHROOT_DIR" http://archive.ubuntu.com/ubuntu/
    fi
    
    # Montar sistemas de arquivos
    ensure_mounts
    
    # Network
    if [[ /etc/resolv.conf -ef "$CHROOT_DIR/etc/resolv.conf" ]]; then
        log_warn "resolv.conf já aponta para o mesmo arquivo; pulando cópia."
    else
        cp /etc/resolv.conf "$CHROOT_DIR/etc/resolv.conf"
    fi
    
    # Repositórios
    cat > "$CHROOT_DIR/etc/apt/sources.list" <<EOF
deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION-updates main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION-backports main restricted universe multiverse
deb http://security.ubuntu.com/ubuntu/ $UBUNTU_VERSION-security main restricted universe multiverse
EOF

    # Cache APT persistente (opcional)
    setup_apt_cache
    
    # Pacotes base (fonte de verdade: config/packages/base.txt)
    local base_pkgs
    base_pkgs="$(package_list "$PROJECT_ROOT/config/packages/base.txt") linux-generic casper laptop-detect os-prober discover"
    
    chroot "$CHROOT_DIR" apt-get update
    chroot "$CHROOT_DIR" apt-get install -y $base_pkgs
    
    log_ok "Base do sistema criada"
}

# Configura cache APT persistente via --apt-cache=<dir>
setup_apt_cache() {
    if [[ -z "$APT_CACHE_DIR" ]]; then
        return 0
    fi
    log_info "Usando cache APT persistente: $APT_CACHE_DIR"
    mkdir -p "$APT_CACHE_DIR/partial" "$CHROOT_DIR/var/cache/apt/archives"
    mount --rbind "$APT_CACHE_DIR" "$CHROOT_DIR/var/cache/apt/archives"
    mkdir -p "$CHROOT_DIR/etc/apt/apt.conf.d"
    cat > "$CHROOT_DIR/etc/apt/apt.conf.d/99caramelo-cache" <<'EOF'
APT::Keep-Downloaded-Packages "true";
EOF
}

# ============================================================================
# SETUP DESKTOP
# ============================================================================
setup_desktop() {
    log_info "Instalando ambiente desktop: $DESKTOP..."
    
    local desktop_pkgs
    desktop_pkgs="$(package_list "$PROJECT_ROOT/config/packages/$DESKTOP.txt")"
    chroot "$CHROOT_DIR" apt-get install -y $desktop_pkgs
    
    if [[ "$DESKTOP" == "gnome" ]]; then
        chroot "$CHROOT_DIR" apt-get autoremove -y 2>/dev/null \
            gnome-shell-extension-ubuntu-dock \
            gnome-shell-extension-ubuntu-appindicators \
            yaru-theme-gnome-shell || true
        
        chroot "$CHROOT_DIR" systemctl enable gdm3
        
    elif [[ "$DESKTOP" == "kde" ]]; then
        chroot "$CHROOT_DIR" apt-get autoremove -y 2>/dev/null \
            plasma-discover-backend-snap || true
        
        chroot "$CHROOT_DIR" systemctl enable sddm
    fi
    
    log_ok "Desktop $DESKTOP instalado"
}

# ============================================================================
# SETUP SNAP REMOVE
# ============================================================================
setup_snap_remove() {
    log_info "Removendo snap..."
    
    chroot "$CHROOT_DIR" systemctl stop snapd snapd.socket snapd.seeded.service 2>/dev/null || true
    chroot "$CHROOT_DIR" systemctl disable snapd snapd.socket snapd.seeded.service 2>/dev/null || true
    
    chroot "$CHROOT_DIR" apt-get purge -y \
        snapd \
        ubuntu-report \
        popularity-contest 2>/dev/null || true
    
    rm -rf "$CHROOT_DIR/snap" "$CHROOT_DIR/var/snap" "$CHROOT_DIR/var/lib/snapd" \
           "$CHROOT_DIR/var/cache/snapd" "$CHROOT_DIR/usr/lib/snapd" "$CHROOT_DIR/root/snap"
    
    mkdir -p "$CHROOT_DIR/etc/apt/preferences.d"
    cat > "$CHROOT_DIR/etc/apt/preferences.d/nosnap.pref" <<'EOF'
Package: snapd
Pin: release a=*
Pin-Priority: -10
EOF
    
    log_ok "Snap removido"
}

# ============================================================================
# SETUP FLATPAK
# ============================================================================
setup_flatpak() {
    log_info "Configurando Flatpak..."
    
    chroot "$CHROOT_DIR" flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    
    mkdir -p "$CHROOT_DIR/etc/flatpak/remotes.d"
    cat > "$CHROOT_DIR/etc/flatpak/remotes.d/flathub.flatpakrepo" <<EOF
[Flatpak Repo]
Title=Flathub
URL=https://flathub.org/repo/
GPGKey=mQINBFlD2sABEADsiUZUOYBg1UdDaZ2OCgNRcvrXmjrXlhkGDT3Oq2Dz/qAPvbRUEfqWpnK
eD7D6Y1R/8L8e5in2j0H1e++7Ygp0R6+W3Zb1J6eRvy0vd8EfN7J0G2hHK7tZO1nP54zASO
EOF
    
    log_ok "Flatpak configurado"
}

# ============================================================================
# SETUP FIREFOX
# ============================================================================
setup_firefox() {
    log_info "Configurando Firefox..."
    
    mkdir -p "$CHROOT_DIR/etc/firefox/policies"
    cat > "$CHROOT_DIR/etc/firefox/policies/policies.json" <<'EOF'
{
  "policies": {
    "DisableAppUpdate": true,
    "DontCheckDefaultBrowser": false,
    "EnableTrackingProtection": {
      "Value": true,
      "Locked": false,
      "Cryptomining": true,
      "Fingerprinting": true
    }
  }
}
EOF
    
    log_ok "Firefox configurado"
}

# ============================================================================
# SETUP SISTEMA
# ============================================================================
setup_system() {
    log_info "Configurando sistema..."
    
    # Hostname
    chroot "$CHROOT_DIR" bash -c 'echo "caramelo-os" > /etc/hostname'
    
    cat > "$CHROOT_DIR/etc/hosts" <<EOF
127.0.0.1   localhost
127.0.1.1   caramelo-os
EOF
    
    # Locale
    chroot "$CHROOT_DIR" apt-get install -y locales
    cat > "$CHROOT_DIR/etc/default/locale" <<EOF
LANG=pt_BR.UTF-8
LC_ALL=pt_BR.UTF-8
EOF
    chroot "$CHROOT_DIR" locale-gen pt_BR.UTF-8
    
    # Timezone
    chroot "$CHROOT_DIR" ln -sf /usr/share/zoneinfo/America/Sao_Paulo /etc/localtime
    chroot "$CHROOT_DIR" apt-get install -y tzdata
    
    # Usuário live (sem senha, para auto-login)
    if ! chroot "$CHROOT_DIR" id caramelo &>/dev/null; then
        chroot "$CHROOT_DIR" useradd -m -s /bin/bash -G sudo,audio,video,netdev caramelo
    fi
    # Sem senha para auto-login no live
    chroot "$CHROOT_DIR" bash -c 'echo "caramelo::" | chpasswd'
    
    # Sudo sem senha
    cat > "$CHROOT_DIR/etc/sudoers.d/caramelo" <<EOF
%sudo   ALL=(ALL:ALL) NOPASSWD: ALL
EOF
    chmod 440 "$CHROOT_DIR/etc/sudoers.d/caramelo"
    
    log_ok "Sistema configurado"
}

# ============================================================================
# SETUP LIVE BOOT
# ============================================================================
setup_live() {
    log_info "Configurando sistema live..."
    
    # Auto-login para GDM (GNOME)
    if [[ "$DESKTOP" == "gnome" ]]; then
        mkdir -p "$CHROOT_DIR/etc/gdm3"
        cat > "$CHROOT_DIR/etc/gdm3/custom.conf" <<EOF
[daemon]
AutomaticLoginEnable=true
AutomaticLogin=caramelo
EOF
    fi
    
    # Auto-login para SDDM (KDE)
    if [[ "$DESKTOP" == "kde" ]]; then
        mkdir -p "$CHROOT_DIR/etc/sddm.conf.d"
        cat > "$CHROOT_DIR/etc/sddm.conf.d/autologin.conf" <<EOF
[Autologin]
User=caramelo
Session=plasma.desktop
EOF
    fi
    
    log_ok "Live boot configurado"
}

# ============================================================================
# SETUP BRANDING
# ============================================================================
setup_branding() {
    log_info "Aplicando branding visual..."
    
    # Chamar script de branding
    if [[ -f "$SCRIPT_DIR/branding.sh" ]]; then
        bash "$SCRIPT_DIR/branding.sh" "$CHROOT_DIR" "$DESKTOP"
    fi
    
    log_ok "Branding aplicado"
}

# ============================================================================
# SETUP FIRST BOOT
# ============================================================================
setup_firstboot() {
    log_info "Configurando first-boot..."
    
    cat > "$CHROOT_DIR/usr/local/bin/caramelo-first-boot" <<'EOF'
#!/bin/bash
LOG_FILE="/var/log/caramelo-first-boot.log"
exec 1> >(tee -a "$LOG_FILE")
exec 2>&1

echo "=== Caramelo OS First Boot ==="
echo "Data: $(date)"

apt-get update
apt-get upgrade -y

flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install -y flathub \
    com.spotify.Client \
    com.discordapp.Discord \
    org.telegram.desktop \
    org.libreoffice.LibreOffice \
    org.mozilla.Thunderbird \
    org.gimp.GIMP 2>/dev/null || true

echo "First boot concluído!"
EOF
    chmod +x "$CHROOT_DIR/usr/local/bin/caramelo-first-boot"
    
    cat > "$CHROOT_DIR/etc/systemd/system/caramelo-first-boot.service" <<EOF
[Unit]
Description=Caramelo OS First Boot Setup
After=network-online.target
Wants=network-online.target
Before=getty@tty1.service
ConditionPathExists=!/var/lib/caramelo/first-boot-done

[Service]
Type=oneshot
ExecStart=/usr/local/bin/caramelo-first-boot
ExecStartPost=/bin/mkdir -p /var/lib/caramelo
ExecStartPost=/bin/touch /var/lib/caramelo/first-boot-done
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
    
    chroot "$CHROOT_DIR" systemctl enable caramelo-first-boot.service
    
    log_ok "First-boot configurado"
}

# ============================================================================
# LIMPEZA
# ============================================================================
setup_cleanup() {
    log_info "Limpando..."
    
    chroot "$CHROOT_DIR" apt-get autoremove -y
    
    if [[ -n "$APT_CACHE_DIR" ]]; then
        log_info "Cache APT ativo; mantendo pacotes baixados"
    else
        chroot "$CHROOT_DIR" apt-get clean
        rm -rf "$CHROOT_DIR/var/cache/apt/archives/*"
    fi
    rm -rf "$CHROOT_DIR/var/lib/apt/lists/*"
    rm -rf "$CHROOT_DIR/tmp/*"
    rm -rf "$CHROOT_DIR/var/tmp/*"
    
    log_ok "Limpeza concluída"
}

# ============================================================================
# SETUP INSTALLER
# ============================================================================
setup_installer() {
    log_info "Instalando instalador no sistema live..."
    
    # Copiar instalador
    mkdir -p "$CHROOT_DIR/usr/local/bin"
    cp "$SCRIPT_DIR/../installer/install.sh" "$CHROOT_DIR/usr/local/bin/caramelo-install"
    chmod +x "$CHROOT_DIR/usr/local/bin/caramelo-install"
    
    # Criar atalho na área de trabalho
    mkdir -p "$CHROOT_DIR/home/caramelo/Desktop"
    
    cat > "$CHROOT_DIR/home/caramelo/Desktop/install-caramelo.desktop" <<EOF
[Desktop Entry]
Name=🍪 Instalar Caramelo OS
Comment=Instalar Caramelo OS no disco
Exec=pkexec /usr/local/bin/caramelo-install
Icon=system-software-install
Type=Application
Terminal=true
Categories=System;
EOF
    
    chmod +x "$CHROOT_DIR/home/caramelo/Desktop/install-caramelo.desktop"
    chroot "$CHROOT_DIR" chown -R caramelo:caramelo /home/caramelo/Desktop
    
    # Instalar dependências do instalador
    chroot "$CHROOT_DIR" apt-get install -y rsync arch-install-scripts || true
    
    log_ok "Instalador configurado"
}
# ============================================================================
main() {
    echo "🍪 Caramelo OS Build"
    echo "   Desktop: $DESKTOP"
    echo "   Arch: $ARCH"
    echo "   Ubuntu Base: $UBUNTU_VERSION"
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
            --arch=*)
                ARCH="${1#*=}"
                shift
                ;;
            --apt-cache=*)
                APT_CACHE_DIR="${1#*=}"
                shift
                ;;
            --from=*)
                FROM_PHASE="${1#*=}"
                shift
                ;;
            *)
                echo "Uso: $0 --desktop=[gnome|kde] --output=/path [--apt-cache=/dir] [--from=<fase>]"
                exit 1
                ;;
        esac
    done
    
    # Validar desktop
    if [[ "$DESKTOP" != "gnome" && "$DESKTOP" != "kde" ]]; then
        log_err "Desktop inválido. Use: gnome ou kde"
        exit 1
    fi
    
    # Setup diretórios
    WORK_DIR="$OUTPUT_DIR/work"
    CHROOT_DIR="$WORK_DIR/chroot"
    ISO_DIR="$WORK_DIR/iso"
    mkdir -p "$OUTPUT_DIR" "$WORK_DIR" "$CHROOT_DIR" "$ISO_DIR"
    
    # Verificações
    check_disk_space
    check_dependencies
    
    # Trap para cleanup seguro
    trap cleanup EXIT INT TERM
    
    # Executar setup em sequência (com markers de fase)
    run_phase "base"      setup_base
    run_phase "desktop"   setup_desktop
    run_phase "snap"      setup_snap_remove
    run_phase "flatpak"   setup_flatpak
    run_phase "firefox"   setup_firefox
    run_phase "system"    setup_system
    run_phase "live"      setup_live
    run_phase "branding"  setup_branding
    run_phase "installer" setup_installer
    run_phase "firstboot" setup_firstboot
    run_phase "cleanup"   setup_cleanup
    
    # Desmontar antes de gerar ISO
    cleanup
    if [[ -n "$APT_CACHE_DIR" && -d "$CHROOT_DIR/var/cache/apt/archives" ]]; then
        umount -l "$CHROOT_DIR/var/cache/apt/archives" 2>/dev/null || true
    fi
    trap - EXIT INT TERM
    
    log_ok "Build do sistema concluído!"
    log_info "Chroot disponível em: $CHROOT_DIR"
    log_info "Próximo passo: sudo ./build/iso.sh --desktop=$DESKTOP --output=$OUTPUT_DIR"
}

main "$@"
