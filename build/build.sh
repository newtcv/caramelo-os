#!/bin/bash
set -e

# Caramelo OS Build Script
# Uso: sudo ./build.sh --desktop=[gnome|kde] --output=/path/to/iso

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Configurações padrão
DESKTOP="gnome"
OUTPUT_DIR="$PROJECT_ROOT/out"
ARCH="amd64"
UBUNTU_VERSION="noble"  # 24.04
CARAMELO_VERSION="0.1.0"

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
        *)
            echo "Uso: $0 --desktop=[gnome|kde] --output=/path"
            exit 1
            ;;
    esac
done

echo "🍮 Caramelo OS Build"
echo "   Desktop: $DESKTOP"
echo "   Arch: $ARCH"
echo "   Ubuntu Base: $UBUNTU_VERSION"
echo "   Output: $OUTPUT_DIR"
echo ""

# Diretórios de trabalho
WORK_DIR="$OUTPUT_DIR/work"
CHROOT_DIR="$WORK_DIR/chroot"
ISO_DIR="$WORK_DIR/iso"

mkdir -p "$OUTPUT_DIR" "$WORK_DIR" "$CHROOT_DIR" "$ISO_DIR"

# ============================================================================
# 1. CRIAR BASE COM DEBOOTSTRAP
# ============================================================================
echo "📦 Criando base do sistema com debootstrap..."
if [[ ! -d "$CHROOT_DIR/bin" ]]; then
    debootstrap --arch="$ARCH" "$UBUNTU_VERSION" "$CHROOT_DIR" http://archive.ubuntu.com/ubuntu/
fi

# Montar sistemas de arquivos necessários
mount --bind /dev "$CHROOT_DIR/dev"
mount --bind /proc "$CHROOT_DIR/proc"
mount --bind /sys "$CHROOT_DIR/sys"
mount --bind /run "$CHROOT_DIR/run"

# Copiar resolv.conf para network dentro do chroot
cp /etc/resolv.conf "$CHROOT_DIR/etc/resolv.conf"

# ============================================================================
# 2. CONFIGURAR REPOSITÓRIOS
# ============================================================================
echo "📋 Configurando repositórios..."
cat > "$CHROOT_DIR/etc/apt/sources.list" <<EOF
deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION-updates main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu/ $UBUNTU_VERSION-backports main restricted universe multiverse
deb http://security.ubuntu.com/ubuntu/ $UBUNTU_VERSION-security main restricted universe multiverse
EOF

# ============================================================================
# 3. INSTALAR PACOTES BASE
# ============================================================================
echo "🔧 Instalando pacotes base..."
chroot "$CHROOT_DIR" apt-get update
chroot "$CHROOT_DIR" apt-get install -y \
    linux-generic \
    systemd \
    systemd-sysv \
    sudo \
    nano \
    vim \
    wget \
    curl \
    git \
    htop \
    neofetch \
    flatpak \
    gnome-software-plugin-flatpak \
    firefox \
    libreoffice \
    thunderbird \
    gimp \
    vlc \
    celluloid \
    git \
    build-essential

# ============================================================================
# 4. INSTALAR AMBIENTE DESKTOP
# ============================================================================
echo "🖥️ Instalando ambiente desktop: $DESKTOP..."

if [[ "$DESKTOP" == "gnome" ]]; then
    # GNOME Vanilla (sem apps Ubuntu)
    chroot "$CHROOT_DIR" apt-get install -y \
        gnome-session \
        gnome-shell \
        gnome-terminal \
        nautilus \
        gnome-control-center \
        gnome-settings-daemon \
        gnome-calculator \
        gnome-characters \
        gnome-disk-utility \
        gnome-system-monitor \
        gnome-text-editor \
        gnome-clocks \
        gnome-weather \
        gnome-screenshot \
        eog \
        evince \
        file-roller \
        gedit \
        adwaita-icon-theme \
        gnome-themes-extra \
        mutter \
        gdm3
        
    # Remover extensões Ubuntu
    chroot "$CHROOT_DIR" apt-get autoremove -y \
        gnome-shell-extension-ubuntu-dock \
        gnome-shell-extension-ubuntu-appindicators \
        yaru-theme-gnome-shell 2>/dev/null || true
        
    # Habilitar GDM
    chroot "$CHROOT_DIR" systemctl enable gdm3

elif [[ "$DESKTOP" == "kde" ]]; then
    # KDE Plasma Vanilla
    chroot "$CHROOT_DIR" apt-get install -y \
        kde-plasma-desktop \
        plasma-workspace \
        plasma-desktop \
        plasma-nm \
        plasma-pa \
        konsole \
        dolphin \
        kate \
        gwenview \
        okular \
        ark \
        kcalc \
        kcharselect \
        spectacle \
        kinfocenter \
        systemsettings5 \
        plasma-discover \
        plasma-discover-backend-flatpak \
        sddm \
        breeze-theme \
        oxygen-cursor-theme \
        oxygen-icon-theme \
        kde-config-gtk-style
        
    # Remover apps KDE não-vanilla se existirem
    chroot "$CHROOT_DIR" apt-get autoremove -y \
        plasma-discover-backend-snap 2>/dev/null || true
        
    # Habilitar SDDM
    chroot "$CHROOT_DIR" systemctl enable sddm
fi

# ============================================================================
# 5. REMOVER SNAP COMPLETAMENTE
# ============================================================================
echo "🚫 Removendo snap..."

# Parar e remover serviços snap
chroot "$CHROOT_DIR" systemctl stop snapd snapd.socket snapd.seeded.service 2>/dev/null || true
chroot "$CHROOT_DIR" systemctl disable snapd snapd.socket snapd.seeded.service 2>/dev/null || true

# Remover pacotes snap
chroot "$CHROOT_DIR" apt-get purge -y \
    snapd \
    ubuntu-report \
    popularity-contest \
    2>/dev/null || true

# Limpar restos do snap
rm -rf "$CHROOT_DIR/snap" "$CHROOT_DIR/var/snap" "$CHROOT_DIR/var/lib/snapd" "$CHROOT_DIR/var/cache/snapd" "$CHROOT_DIR/usr/lib/snapd" "$CHROOT_DIR/root/snap"

# Prevenir reinstalação do snap
mkdir -p "$CHROOT_DIR/etc/apt/preferences.d"
cat > "$CHROOT_DIR/etc/apt/preferences.d/nosnap.pref" <<'EOF'
Package: snapd
Pin: release a=*
Pin-Priority: -10
EOF

# ============================================================================
# 6. CONFIGURAR FLATPAK
# ============================================================================
echo "📦 Configurando Flatpak..."

# Adicionar Flathub
chroot "$CHROOT_DIR" flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

# Configurar permissões padrão do Flatpak
mkdir -p "$CHROOT_DIR/etc/flatpak"
cat > "$CHROOT_DIR/etc/flatpak/remotes.d/flathub.flatpakrepo" <<EOF
[Flatpak Repo]
Title=Flathub
URL=https://flathub.org/repo/
GPGKey=mQINBFlD2sABEADsiUZUOYBg1UdDaZ2OCgNRcvrXmjrXlhkGDT3Oq2Dz/qAPvbRUEfqWpnK
eD7D6Y1R/8L8e5in2j0H1e++7Ygp0R6+W3Zb1J6eRvy0vd8EfN7J0G2hHK7tZO1nP54zASO
EOF

# ============================================================================
# 7. CONFIGURAR FIREFOX
# ============================================================================
echo "🦊 Configurando Firefox..."

# Garantir que o Firefox não seja instalado como snap (já feito acima)
# Criar política para desabilitar atualizações automáticas (gerenciadas pelo apt)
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

# ============================================================================
# 8. CONFIGURAR SISTEMA
# ============================================================================
echo "⚙️ Configurando sistema..."

# Hostname
chroot "$CHROOT_DIR" bash -c 'echo "caramelo-os" > /etc/hostname'

# Hosts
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

# Usuário padrão
chroot "$CHROOT_DIR" useradd -m -s /bin/bash -G sudo,audio,video,netdev caramelo
chroot "$CHROOT_DIR" bash -c 'echo "caramelo:caramelo" | chpasswd'

# Sudo sem senha para o grupo sudo
cat > "$CHROOT_DIR/etc/sudoers.d/caramelo" <<EOF
%sudo   ALL=(ALL:ALL) NOPASSWD: ALL
EOF
chmod 440 "$CHROOT_DIR/etc/sudoers.d/caramelo"

# ============================================================================
# 9. CONFIGURAR FIRST BOOT
# ============================================================================
echo "🚀 Configurando first-boot..."

cat > "$CHROOT_DIR/usr/local/bin/caramelo-first-boot" <<'EOF'
#!/bin/bash
# Caramelo OS First Boot Script

LOG_FILE="/var/log/caramelo-first-boot.log"
exec 1> >(tee -a "$LOG_FILE")
exec 2>&1

echo "=== Caramelo OS First Boot ==="
echo "Data: $(date)"

# Atualizar pacotes
apt-get update
apt-get upgrade -y

# Configurar Flatpak
flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

# Criar atalhos padrão do Flatpak
flatpak install -y flathub com.spotify.Client com.discordapp.Discord org.telegram.desktop 2>/dev/null || true

echo "First boot concluído!"
EOF
chmod +x "$CHROOT_DIR/usr/local/bin/caramelo-first-boot"

# Systemd service para first boot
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

# ============================================================================
# 10. BRANDING
# ============================================================================
echo "🎨 Aplicando branding..."

# OS Release
cat > "$CHROOT_DIR/etc/os-release" <<EOF
PRETTY_NAME="Caramelo OS $CARAMELO_VERSION ($DESKTOP)"
NAME="Caramelo OS"
VERSION_ID="$CARAMELO_VERSION"
VERSION="$CARAMELO_VERSION"
VERSION_CODENAME="caramelo"
ID=caramelo
ID_LIKE=ubuntu debian
HOME_URL="https://caramelo-os.github.io"
SUPPORT_URL="https://github.com/caramelo-os/caramelo-os/issues"
BUG_REPORT_URL="https://github.com/caramelo-os/caramelo-os/issues"
PRIVACY_POLICY_URL="https://caramelo-os.github.io/privacy"
UBUNTU_CODENAME="$UBUNTU_VERSION"
EOF

# LSB Release
mkdir -p "$CHROOT_DIR/etc/lsb-release"
cat > "$CHROOT_DIR/etc/lsb-release" <<EOF
DISTRIB_ID=CarameloOS
DISTRIB_RELEASE=$CARAMELO_VERSION
DISTRIB_CODENAME=caramelo
DISTRIB_DESCRIPTION="Caramelo OS $CARAMELO_VERSION"
EOF

# ============================================================================
# 11. LIMPEZA
# ============================================================================
echo "🧹 Limpando..."

chroot "$CHROOT_DIR" apt-get autoremove -y
chroot "$CHROOT_DIR" apt-get clean
chroot "$CHROOT_DIR" apt-get autoclean

rm -rf "$CHROOT_DIR/var/cache/apt/archives/*"
rm -rf "$CHROOT_DIR/var/lib/apt/lists/*"
rm -rf "$CHROOT_DIR/tmp/*"
rm -rf "$CHROOT_DIR/var/tmp/*"

# ============================================================================
# 12. DESMONTAR
# ============================================================================
echo "🔌 Desmontando sistemas de arquivos..."
umount "$CHROOT_DIR/dev" 2>/dev/null || true
umount "$CHROOT_DIR/proc" 2>/dev/null || true
umount "$CHROOT_DIR/sys" 2>/dev/null || true
umount "$CHROOT_DIR/run" 2>/dev/null || true

# ============================================================================
# 13. GERAR ISO (placeholder - expandir depois)
# ============================================================================
echo "💿 Gerando ISO..."
echo "   (Placeholder - necessita implementação completa de boot)"

# Criar tarball do sistema para testes
ISO_NAME="caramelo-os-${CARAMELO_VERSION}-${DESKTOP}-${ARCH}.tar.gz"
tar czf "$OUTPUT_DIR/$ISO_NAME" -C "$CHROOT_DIR" .

echo ""
echo "✅ Build concluído!"
echo "   Output: $OUTPUT_DIR/$ISO_NAME"
echo ""
echo "⚠️  Nota: A geração de ISO bootável completa requer configuração adicional"
echo "   de kernel, initrd, bootloader (GRUB/Syslinux) e estrutura de diretórios ISO."
