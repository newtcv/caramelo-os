#!/bin/bash
# Caramelo OS Branding Installer
# Instala branding visual no chroot

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
CHROOT_DIR="${1:-}"
DESKTOP="${2:-gnome}"

if [[ -z "$CHROOT_DIR" || ! -d "$CHROOT_DIR" ]]; then
    echo "Uso: $0 <chroot_dir> [gnome|kde]"
    exit 1
fi

log_info() { echo "[INFO] $*"; }
log_ok()   { echo "[OK]   $*"; }

# ============================================================================
# 1. PLYMOUTH (Boot Theme)
# ============================================================================
setup_plymouth() {
    log_info "Configurando Plymouth boot theme..."
    
    mkdir -p "$CHROOT_DIR/usr/share/plymouth/themes/caramelo"
    
    # Copiar logo
    cp "$PROJECT_ROOT/assets/logo/caramelo-os-logo.png" \
       "$CHROOT_DIR/usr/share/plymouth/themes/caramelo/caramelo-logo.png"
    
    # Tema Plymouth simples com spinner
    cat > "$CHROOT_DIR/usr/share/plymouth/themes/caramelo/caramelo.plymouth" <<EOF
[Plymouth Theme]
Name=Caramelo OS
Description=Caramelo OS Boot Theme
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/caramelo
ScriptFile=/usr/share/plymouth/themes/caramelo/caramelo.script
EOF
    
    cat > "$CHROOT_DIR/usr/share/plymouth/themes/caramelo/caramelo.script" <<'SCRIPT'
// Caramelo OS Plymouth Script
var logo = new Image("caramelo-logo.png");
var spinner = new Image("spinner.png");
var screen_width = Window.GetWidth();
var screen_height = Window.GetHeight();
var logo_x = (screen_width - logo.GetWidth()) / 2;
var logo_y = (screen_height - logo.GetHeight()) / 2 - 50;

fun refresh_callback () {
    logo.SetPosition(logo_x, logo_y);
    logo.Draw(screen_height);
}

Plymouth.SetRefreshFunction(refresh_callback);
SCRIPT
    
    # Alternativa: usar tema spinner padrão do Ubuntu com logo customizado
    cat > "$CHROOT_DIR/usr/share/plymouth/themes/caramelo/caramelo.plymouth" <<EOF
[Plymouth Theme]
Name=Caramelo OS
Description=Caramelo OS Boot Theme
ModuleName=two-step

[two-step]
ImageDir=/usr/share/plymouth/themes/caramelo
HorizontalAlignment=.5
VerticalAlignment=.5
Transition=none
BackgroundStartColor=0x1a1a1a
BackgroundEndColor=0x1a1a1a
EOF
    
    # Criar link simbólico para o logo no tema spinner
    chroot "$CHROOT_DIR" update-alternatives --install \
        /usr/share/plymouth/themes/default.plymouth default.plymouth \
        /usr/share/plymouth/themes/caramelo/caramelo.plymouth 100 || true
    
    chroot "$CHROOT_DIR" update-initramfs -u -k all || true
    
    log_ok "Plymouth configurado"
}

# ============================================================================
# 2. WALLPAPER
# ============================================================================
setup_wallpaper() {
    log_info "Configurando wallpaper..."
    
    mkdir -p "$CHROOT_DIR/usr/share/backgrounds/caramelo"
    
    # Copiar logo como wallpaper base (pode ser melhorado depois)
    cp "$PROJECT_ROOT/assets/logo/caramelo-os-logo.png" \
       "$CHROOT_DIR/usr/share/backgrounds/caramelo/caramelo-default.png"
    
    # Criar wallpaper SVG dinâmico com cores do Caramelo
    cat > "$CHROOT_DIR/usr/share/backgrounds/caramelo/caramelo-wallpaper.svg" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080" viewBox="0 0 1920 1080">
  <defs>
    <linearGradient id="bg" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" style="stop-color:#2C1810;stop-opacity:1" />
      <stop offset="50%" style="stop-color:#4A2511;stop-opacity:1" />
      <stop offset="100%" style="stop-color:#8B4513;stop-opacity:1" />
    </linearGradient>
    <linearGradient id="accent" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" style="stop-color:#D2691E;stop-opacity:0.3" />
      <stop offset="100%" style="stop-color:#CD853F;stop-opacity:0.1" />
    </linearGradient>
  </defs>
  <rect width="1920" height="1080" fill="url(#bg)"/>
  <circle cx="960" cy="540" r="300" fill="url(#accent)"/>
  <circle cx="200" cy="200" r="150" fill="#D2691E" opacity="0.1"/>
  <circle cx="1700" cy="800" r="200" fill="#CD853F" opacity="0.08"/>
  <text x="960" y="850" text-anchor="middle" font-family="sans-serif" font-size="48" fill="#CD853F" opacity="0.6">CARAMELO OS</text>
  <text x="960" y="890" text-anchor="middle" font-family="sans-serif" font-size="20" fill="#D2691E" opacity="0.4">Sistema Operacional Baseado em Ubuntu</text>
</svg>
EOF
    
    # Converter SVG para PNG (se librsvg disponível)
    if command -v rsvg-convert &>/dev/null; then
        rsvg-convert -w 1920 -h 1080 \
            "$CHROOT_DIR/usr/share/backgrounds/caramelo/caramelo-wallpaper.svg" \
            -o "$CHROOT_DIR/usr/share/backgrounds/caramelo/caramelo-wallpaper.png" 2>/dev/null || true
    fi
    
    log_ok "Wallpaper configurado"
}

# ============================================================================
# 3. GNOME CONFIGURAÇÕES
# ============================================================================
setup_gnome_branding() {
    log_info "Configurando branding GNOME..."
    
    mkdir -p "$CHROOT_DIR/etc/dconf/db/local.d"
    mkdir -p "$CHROOT_DIR/etc/dconf/profile"
    
    # Profile dconf
    cat > "$CHROOT_DIR/etc/dconf/profile/user" <<EOF
user-db:user
system-db:local
EOF
    
    # Configurações padrão do GNOME
    cat > "$CHROOT_DIR/etc/dconf/db/local.d/01-caramelo" <<EOF
[org/gnome/desktop/background]
picture-uri='file:///usr/share/backgrounds/caramelo/caramelo-wallpaper.png'
picture-uri-dark='file:///usr/share/backgrounds/caramelo/caramelo-wallpaper.png'
primary-color='#2C1810'

[org/gnome/desktop/interface]
gtk-theme='Adwaita-dark'
icon-theme='Adwaita'
cursor-theme='Adwaita'
color-scheme='prefer-dark'

[org/gnome/shell]
favorite-apps=['firefox.desktop', 'org.gnome.Nautilus.desktop', 'org.gnome.Console.desktop', 'org.gnome.Settings.desktop']

[org/gnome/desktop/wm/preferences]
button-layout='appmenu:minimize,maximize,close'

[org/gnome/settings-daemon/plugins/power]
sleep-inactive-ac-timeout=3600
sleep-inactive-battery-timeout=1800
EOF
    
    # Aplicar dconf
    chroot "$CHROOT_DIR" dconf update || true
    
    # GDM branding
    mkdir -p "$CHROOT_DIR/etc/gdm3"
    cat > "$CHROOT_DIR/etc/gdm3/greeter.dconf-defaults" <<EOF
[org/gnome/desktop/background]
picture-uri='file:///usr/share/backgrounds/caramelo/caramelo-wallpaper.png'
EOF
    
    log_ok "GNOME branding configurado"
}

# ============================================================================
# 4. KDE CONFIGURAÇÕES
# ============================================================================
setup_kde_branding() {
    log_info "Configurando branding KDE..."
    
    mkdir -p "$CHROOT_DIR/usr/share/plasma/desktoptheme"
    mkdir -p "$CHROOT_DIR/etc/skel/.config"
    
    # Wallpaper KDE
    cat > "$CHROOT_DIR/etc/skel/.config/plasma-org.kde.plasma.desktop-appletsrc" <<EOF
[Containments][1]
wallpaperplugin=org.kde.image

[Containments][1][Wallpaper][org.kde.image][General]
Image=file:///usr/share/backgrounds/caramelo/caramelo-wallpaper.png
EOF
    
    # SDDM theme
    mkdir -p "$CHROOT_DIR/etc/sddm.conf.d"
    cat > "$CHROOT_DIR/etc/sddm.conf.d/caramelo.conf" <<EOF
[Theme]
Current=breeze
EOF
    
    log_ok "KDE branding configurado"
}

# ============================================================================
# 5. OS RELEASE BRANDING
# ============================================================================
setup_os_release() {
    log_info "Atualizando os-release..."
    
    cat > "$CHROOT_DIR/etc/os-release" <<EOF
PRETTY_NAME="Caramelo OS 0.1.0 ($DESKTOP)"
NAME="Caramelo OS"
VERSION_ID="0.1.0"
VERSION="0.1.0"
VERSION_CODENAME="caramelo"
ID=caramelo
ID_LIKE=ubuntu debian
HOME_URL="https://caramelo-os.github.io"
SUPPORT_URL="https://github.com/caramelo-os/caramelo-os/issues"
BUG_REPORT_URL="https://github.com/caramelo-os/caramelo-os/issues"
PRIVACY_POLICY_URL="https://caramelo-os.github.io/privacy"
LOGO=caramelo-os-logo
UBUNTU_CODENAME="noble"
EOF
    
    cat > "$CHROOT_DIR/etc/lsb-release" <<EOF
DISTRIB_ID=CarameloOS
DISTRIB_RELEASE=0.1.0
DISTRIB_CODENAME=caramelo
DISTRIB_DESCRIPTION="Caramelo OS 0.1.0"
EOF
    
    log_ok "os-release atualizado"
}

# ============================================================================
# 6. LOGO EM VARIOS TAMANHOS
# ============================================================================
setup_logos() {
    log_info "Instalando logos..."
    
    mkdir -p "$CHROOT_DIR/usr/share/pixmaps"
    
    # Logo principal
    cp "$PROJECT_ROOT/assets/logo/caramelo-os-logo.png" \
       "$CHROOT_DIR/usr/share/pixmaps/caramelo-os-logo.png"
    
    # Logo para menu/icone
    if command -v convert &>/dev/null; then
        convert "$PROJECT_ROOT/assets/logo/caramelo-os-logo.png" \
            -resize 48x48 \
            "$CHROOT_DIR/usr/share/pixmaps/caramelo-os-logo-48.png" 2>/dev/null || true
        convert "$PROJECT_ROOT/assets/logo/caramelo-os-logo.png" \
            -resize 256x256 \
            "$CHROOT_DIR/usr/share/pixmaps/caramelo-os-logo-256.png" 2>/dev/null || true
    fi
    
    log_ok "Logos instalados"
}

# ============================================================================
# MAIN
# ============================================================================
main() {
    echo "🎨 Caramelo OS Branding Installer"
    echo "   Chroot: $CHROOT_DIR"
    echo "   Desktop: $DESKTOP"
    echo ""
    
    setup_logos
    setup_wallpaper
    setup_plymouth
    setup_os_release
    
    if [[ "$DESKTOP" == "gnome" ]]; then
        setup_gnome_branding
    elif [[ "$DESKTOP" == "kde" ]]; then
        setup_kde_branding
    fi
    
    echo ""
    echo "✅ Branding instalado com sucesso!"
}

main
