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
FROM_REACHED=0
PHASES="base desktop snap flatpak firefox system live branding installer cleanup"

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
    local deps=("mmdebstrap" "chroot" "mksquashfs" "xorriso")
    local missing=()
    for dep in "${deps[@]}"; do
        if ! command -v "$dep" &>/dev/null; then
            missing+=("$dep")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        log_err "Dependências faltando: ${missing[*]}"
        log_info "Instale com: sudo apt-get install mmdebstrap squashfs-tools xorriso"
        exit 1
    fi
    log_ok "Dependências OK"
}

# Cleanup seguro com trap
cleanup() {
    if [[ -n "${CHROOT_DIR:-}" && -d "$CHROOT_DIR" ]]; then
        log_warn "Executando cleanup de mounts..."
        umount -lf "$CHROOT_DIR/var/cache/apt/archives" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/dev" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/proc" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/sys" 2>/dev/null || true
        umount -lf "$CHROOT_DIR/run" 2>/dev/null || true
    fi
}

# Garante que os filesystems do chroot estão montados.
# /run é um tmpfs próprio: com o /run do host visível, os scripts dos pacotes
# conversam com o systemd e o snapd da máquina que está fazendo o build.
ensure_mounts() {
    mountpoint -q "$CHROOT_DIR/dev"  || mount --bind /dev "$CHROOT_DIR/dev"
    mountpoint -q "$CHROOT_DIR/proc" || mount --bind /proc "$CHROOT_DIR/proc"
    mountpoint -q "$CHROOT_DIR/sys"  || mount --bind /sys "$CHROOT_DIR/sys"
    if ! mountpoint -q "$CHROOT_DIR/run"; then
        mount -t tmpfs -o mode=755 tmpfs "$CHROOT_DIR/run"
        mkdir -p "$CHROOT_DIR/run/lock" "$CHROOT_DIR/run/systemd/resolve"
        # Destinos usados pelo symlink /etc/resolv.conf do systemd-resolved
        cat /etc/resolv.conf > "$CHROOT_DIR/run/systemd/resolve/stub-resolv.conf"
        cat /etc/resolv.conf > "$CHROOT_DIR/run/systemd/resolve/resolv.conf"
    fi
    if [[ ! -L "$CHROOT_DIR/etc/resolv.conf" ]]; then
        cat /etc/resolv.conf > "$CHROOT_DIR/etc/resolv.conf"
    fi
    if [[ -n "$APT_CACHE_DIR" ]] && ! mountpoint -q "$CHROOT_DIR/var/cache/apt/archives"; then
        log_info "Usando cache APT persistente: $APT_CACHE_DIR"
        mkdir -p "$APT_CACHE_DIR/partial"
        mount --bind "$APT_CACHE_DIR" "$CHROOT_DIR/var/cache/apt/archives"
    fi
}

# Executa uma fase com marker de progresso.
# Fases já concluídas são puladas; --from=<fase> reexecuta dela em diante.
run_phase() {
    local phase="$1"
    local func="$2"
    local marker="$WORK_DIR/.markers/$phase"

    if [[ "$phase" == "$FROM_PHASE" ]]; then
        FROM_REACHED=1
    fi
    if [[ -f "$marker" && $FROM_REACHED -eq 0 ]]; then
        log_info "Fase '$phase' já concluída; pulando (use --from=$phase para reexecutar)"
        return 0
    fi

    if [[ "$phase" != "base" ]]; then
        ensure_mounts
    fi
    log_info "==> Fase: $phase"
    "$func"
    mkdir -p "$WORK_DIR/.markers"
    touch "$marker"
}

# ============================================================================
# SETUP BASE
# ============================================================================
setup_base() {
    if [[ ! -d "$CHROOT_DIR/usr/bin" ]]; then
        log_info "Criando base do sistema com mmdebstrap..."
        mmdebstrap --mode=root --variant=important --arch="$ARCH" \
            --components=main,restricted,universe,multiverse \
            "$UBUNTU_VERSION" "$CHROOT_DIR" \
            "deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION main restricted universe multiverse" \
            "deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION-updates main restricted universe multiverse" \
            "deb http://security.ubuntu.com/ubuntu/ $UBUNTU_VERSION-security main restricted universe multiverse"
    fi
    
    ensure_mounts
    setup_build_tweaks
    
    # Repositórios
    cat > "$CHROOT_DIR/etc/apt/sources.list" <<EOF
deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION-updates main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION-backports main restricted universe multiverse
deb http://security.ubuntu.com/ubuntu/ $UBUNTU_VERSION-security main restricted universe multiverse
EOF
    
    # Antes de instalar qualquer pacote: sem isso o snapd entra como
    # dependência e o "firefox" do Ubuntu instala o snap durante o build.
    block_snap
    setup_mozilla_repo
    
    # Pacotes base (fonte de verdade: config/packages/base.txt)
    local base_pkgs
    base_pkgs="$(package_list "$PROJECT_ROOT/config/packages/base.txt")"
    
    chroot "$CHROOT_DIR" apt-get update
    # shellcheck disable=SC2086
    chroot "$CHROOT_DIR" apt-get install -y $base_pkgs
    
    log_ok "Base do sistema criada"
}

# Ajustes válidos só durante o build (desfeitos em setup_cleanup)
setup_build_tweaks() {
    # Não iniciar serviços dentro do chroot
    printf '#!/bin/sh\nexit 101\n' > "$CHROOT_DIR/usr/sbin/policy-rc.d"
    chmod +x "$CHROOT_DIR/usr/sbin/policy-rc.d"
    # Sem fsync por arquivo: o chroot é descartável
    echo "force-unsafe-io" > "$CHROOT_DIR/etc/dpkg/dpkg.cfg.d/99caramelo-build"
    if [[ -n "$APT_CACHE_DIR" ]]; then
        echo 'APT::Keep-Downloaded-Packages "true";' > "$CHROOT_DIR/etc/apt/apt.conf.d/99caramelo-build"
    fi
}

block_snap() {
    cat > "$CHROOT_DIR/etc/apt/preferences.d/nosnap.pref" <<'EOF'
Package: snapd
Pin: release a=*
Pin-Priority: -10
EOF
}

# Repositório oficial da Mozilla (.deb de verdade, com atualizações via APT)
setup_mozilla_repo() {
    install -D -m 644 "$PROJECT_ROOT/config/apt/packages.mozilla.org.asc" \
        "$CHROOT_DIR/etc/apt/keyrings/packages.mozilla.org.asc"
    echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" \
        > "$CHROOT_DIR/etc/apt/sources.list.d/mozilla.list"
    cat > "$CHROOT_DIR/etc/apt/preferences.d/mozilla.pref" <<'EOF'
Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000
EOF
}

# ============================================================================
# SETUP DESKTOP
# ============================================================================
setup_desktop() {
    log_info "Instalando ambiente desktop: $DESKTOP..."
    
    local desktop_pkgs
    desktop_pkgs="$(package_list "$PROJECT_ROOT/config/packages/$DESKTOP.txt")"
    # shellcheck disable=SC2086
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
    
    block_snap
    
    log_ok "Snap removido"
}

# ============================================================================
# SETUP FLATPAK
# ============================================================================
setup_flatpak() {
    log_info "Configurando Flatpak..."
    
    chroot "$CHROOT_DIR" flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    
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
    
    # Rede cabeada e Wi-Fi gerenciadas pelo NetworkManager
    mkdir -p "$CHROOT_DIR/etc/netplan"
    cat > "$CHROOT_DIR/etc/netplan/01-network-manager-all.yaml" <<EOF
network:
  version: 2
  renderer: NetworkManager
EOF
    chmod 600 "$CHROOT_DIR/etc/netplan/01-network-manager-all.yaml"
    
    log_ok "Sistema configurado"
}

# ============================================================================
# SETUP LIVE BOOT
# ============================================================================
setup_live() {
    log_info "Configurando sistema live..."
    
    # O casper cria este usuário a cada boot live, com auto-login e sudo sem
    # senha, apenas em memória. Nada disso existe na imagem, então nada disso
    # chega ao sistema instalado.
    cat > "$CHROOT_DIR/etc/casper.conf" <<EOF
export USERNAME="caramelo"
export USERFULLNAME="Caramelo OS Live"
export HOST="caramelo-os"
export BUILD_SYSTEM="Ubuntu"
export FLAVOUR="Caramelo"
EOF
    
    # Avisa pela serial quando a sessão gráfica live subiu (scripts/test-iso.sh)
    install -m 755 "$PROJECT_ROOT/scripts/live-boot-report.sh" \
        "$CHROOT_DIR/usr/local/sbin/caramelo-live-boot-report"
    cat > "$CHROOT_DIR/etc/systemd/system/caramelo-live-boot-report.service" <<EOF
[Unit]
Description=Caramelo OS live boot report
ConditionKernelCommandLine=boot=casper
ConditionVirtualization=vm

[Service]
ExecStart=/usr/local/sbin/caramelo-live-boot-report

[Install]
WantedBy=multi-user.target
EOF
    chroot "$CHROOT_DIR" systemctl enable caramelo-live-boot-report.service
    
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
# LIMPEZA
# ============================================================================
setup_cleanup() {
    log_info "Limpando..."
    
    chroot "$CHROOT_DIR" apt-get autoremove -y
    
    if [[ -n "$APT_CACHE_DIR" ]]; then
        log_info "Cache APT ativo; mantendo pacotes baixados"
        umount "$CHROOT_DIR/var/cache/apt/archives"
    fi
    chroot "$CHROOT_DIR" apt-get clean
    find "$CHROOT_DIR/var/lib/apt/lists" "$CHROOT_DIR/tmp" "$CHROOT_DIR/var/tmp" -mindepth 1 -delete
    
    rm -f "$CHROOT_DIR/usr/sbin/policy-rc.d" \
          "$CHROOT_DIR/etc/dpkg/dpkg.cfg.d/99caramelo-build" \
          "$CHROOT_DIR/etc/apt/apt.conf.d/99caramelo-build"
    
    # Cada máquina gera o próprio ID no primeiro boot
    : > "$CHROOT_DIR/etc/machine-id"
    
    # Não levar o DNS da máquina de build para a imagem
    rm -f "$CHROOT_DIR/etc/resolv.conf"
    if [[ -x "$CHROOT_DIR/usr/lib/systemd/systemd-resolved" ]]; then
        ln -s ../run/systemd/resolve/stub-resolv.conf "$CHROOT_DIR/etc/resolv.conf"
    fi
    
    log_ok "Limpeza concluída"
}

# ============================================================================
# SETUP INSTALLER
# ============================================================================
setup_installer() {
    log_info "Instalando instalador no sistema live..."

    # A limpeza apaga as listas do APT; com --from=installer elas não existem
    chroot "$CHROOT_DIR" apt-get update
    chroot "$CHROOT_DIR" apt-get install -y calamares squashfs-tools \
        qml-module-qtquick2 qml-module-qtquick-window2
    # O atalho do pacote abriria sem permissão e sem a nossa marca
    rm -f "$CHROOT_DIR/usr/share/applications/calamares.desktop"

    # Configuração e marca do Calamares
    local cala="$CHROOT_DIR/etc/calamares"
    rm -rf "$cala" "$CHROOT_DIR/usr/lib/calamares"
    mkdir -p "$cala" "$CHROOT_DIR/usr/lib/calamares/modules"
    cp -r "$PROJECT_ROOT/config/calamares/settings.conf" \
          "$PROJECT_ROOT/config/calamares/modules" \
          "$PROJECT_ROOT/config/calamares/branding" "$cala/"
    cp -r "$PROJECT_ROOT/config/calamares/local/." "$CHROOT_DIR/usr/lib/calamares/modules/"
    sed -i "s/@VERSION@/$CARAMELO_VERSION/g" "$cala/branding/caramelo/branding.desc"

    # Scripts: instalador gráfico, instalador de terminal e peças comuns
    local bin="$CHROOT_DIR/usr/local/bin" lib="$CHROOT_DIR/usr/local/lib/caramelo"
    install -D -m 755 "$PROJECT_ROOT/installer/launch.sh" "$bin/caramelo-installer"
    install -D -m 755 "$PROJECT_ROOT/installer/install.sh" "$bin/caramelo-install"
    install -D -m 755 "$PROJECT_ROOT/installer/clean-target.sh" "$lib/clean-target"
    install -D -m 755 "$PROJECT_ROOT/installer/install-app.sh" "$lib/install-app"
    install -D -m 755 "$PROJECT_ROOT/installer/pending-apps.sh" "$lib/pending-apps"

    # Programas adicionais que não puderam ser baixados durante a instalação
    cat > "$CHROOT_DIR/etc/systemd/system/caramelo-pending-apps.service" <<EOF
[Unit]
Description=Instala os programas adicionais escolhidos no instalador
ConditionPathExists=/var/lib/caramelo/pending-apps
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=0

[Service]
ExecStart=/usr/local/lib/caramelo/pending-apps
Restart=on-failure
RestartSec=2min

[Install]
WantedBy=multi-user.target
EOF
    chroot "$CHROOT_DIR" systemctl enable caramelo-pending-apps.service
    
    # Atalho no menu e na área de trabalho da sessão live. O instalador remove
    # os dois do sistema instalado.
    cat > "$CHROOT_DIR/usr/share/applications/install-caramelo.desktop" <<EOF
[Desktop Entry]
Name=Install Caramelo OS
Name[pt_BR]=Instalar Caramelo OS
Comment[pt_BR]=Instalar Caramelo OS neste computador
Exec=/usr/local/bin/caramelo-installer
Icon=system-software-install
Type=Application
Terminal=false
StartupNotify=true
Categories=System;
EOF
    install -D -m 755 "$CHROOT_DIR/usr/share/applications/install-caramelo.desktop" \
        "$CHROOT_DIR/etc/skel/Desktop/install-caramelo.desktop"
    
    log_ok "Instalador configurado"
}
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
    
    if [[ -n "$FROM_PHASE" && " $PHASES " != *" $FROM_PHASE "* ]]; then
        log_err "Fase inválida: $FROM_PHASE. Use uma de: $PHASES"
        exit 1
    fi
    
    # Validar desktop
    if [[ "$DESKTOP" != "gnome" && "$DESKTOP" != "kde" ]]; then
        log_err "Desktop inválido. Use: gnome ou kde"
        exit 1
    fi
    
    echo "🍮 Caramelo OS Build"
    echo "   Desktop: $DESKTOP"
    echo "   Arch: $ARCH"
    echo "   Ubuntu Base: $UBUNTU_VERSION"
    echo "   Output: $OUTPUT_DIR"
    echo ""
    
    # Setup diretórios (um por variante: os markers de fase não se misturam)
    mkdir -p "$OUTPUT_DIR"
    OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
    WORK_DIR="$OUTPUT_DIR/work/$DESKTOP"
    CHROOT_DIR="$WORK_DIR/chroot"
    mkdir -p "$CHROOT_DIR"
    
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
    run_phase "cleanup"   setup_cleanup
    
    # Desmontar antes de gerar ISO
    cleanup
    trap - EXIT INT TERM
    
    log_ok "Build do sistema concluído!"
    log_info "Chroot disponível em: $CHROOT_DIR"
    log_info "Próximo passo: sudo ./build/iso.sh --desktop=$DESKTOP --output=$OUTPUT_DIR"
}

main "$@"
