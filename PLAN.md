# Caramelo OS - Plano de Desenvolvimento

> Documento de planejamento técnico para o desenvolvimento do Caramelo OS.
> Criado em: 2026-08-06
> Status: Em análise

---

## 📋 Visão Geral

O Caramelo OS é uma distribuição derivada do Ubuntu 24.04 (Noble) que prioriza:
1. **Escolha do usuário** - Duas variantes de desktop puro (GNOME/KDE Vanilla)
2. **Liberdade de formato** - Snap removido, Flatpak como padrão
3. **Simplicidade** - Firefox via APT, não via snap

---

## 🔍 Análise do Build Atual (build.sh)

### Pontos Fortes
- ✅ Uso correto do `debootstrap` para criar base do sistema
- ✅ Separação limpa por variantes (gnome/kde via flag)
- ✅ Remoção adequada do snap (serviços, pacotes, lock via apt preferences)
- ✅ Configuração do Flatpak com Flathub
- ✅ Firefox via repositório com políticas de configuração
- ✅ Script de first-boot para pós-instalação

### Problemas Identificados

#### 🔴 CRÍTICO - ISO Não Bootável
O build atual gera apenas um `.tar.gz` do sistema. Para uma distro real, precisamos:
- Kernel + initramfs gerados corretamente
- Bootloader (GRUB2 para BIOS/UEFI)
- Estrutura ISO híbrida (bootável em USB e CD)
- Live boot + instalador

#### 🟡 MÉDIO - Falta Robustez no Build
- Sem tratamento de erros em mounts/umounts
- Sem verificação de espaço em disco
- Sem cache de pacotes APT
- Sem checksums de integridade

#### 🟢 BAIXO - Melhorias de UX
- Sem branding visual (wallpaper, tema, logo)
- Sem instalador gráfico
- Sem documentação de instalação detalhada

---

## 🎯 Plano de Desenvolvimento Priorizado

### Fase 1: Build Funcional (Sprint 1-2)
**Objetivo:** Ter uma ISO bootável em modo Live

#### 1.1 Corrigir o build.sh
- [ ] Adicionar `trap` para cleanup seguro de mounts
- [ ] Verificar espaço em disco antes do build
- [ ] Implementar cache de pacotes APT
- [ ] Adicionar progress bars/logs detalhados
- [ ] Criar funções modularizadas (`setup_base()`, `setup_desktop()`, `setup_snap_remove()`, etc.)

#### 1.2 Gerar ISO Bootável
- [ ] Instalar e configurar kernel (`linux-generic`)
- [ ] Gerar initramfs com `update-initramfs`
- [ ] Configurar GRUB2 para BIOS e UEFI
- [ ] Criar estrutura ISO (casper/filesystem.squashfs)
- [ ] Script `iso.sh` para montar tudo

#### 1.3 Sistema Live
- [ ] Configurar usuário live (`caramelo` sem senha)
- [ ] Auto-login no ambiente gráfico
- [ ] Ícone "Install Caramelo OS" na área de trabalho

**Dependências:** `syslinux`, `isolinux`, `grub-pc-bin`, `grub-efi-amd64-bin`, `xorriso`

---

### Fase 2: Instalador (Sprint 3-4)
**Objetivo:** Instalação gráfica do sistema no disco

#### 2.1 Calamares (Recomendado)
- [ ] Empacotar/instalar Calamares
- [ ] Criar módulos de configuração:
  - Particionamento (automático/manual)
  - Fuso horário
  - Criação de usuário
  - Seleção de pacotes adicionais
- [ ] Configurar branding do Calamares (tema Caramelo)

#### 2.2 Alternativa: Instalador CLI
- [ ] Script `install-cli.sh` para instalação via terminal
- [ ] Particionamento com `parted`/`gdisk`
- [ ] Copiar sistema com `rsync`
- [ ] Configurar bootloader no disco alvo
- [ ] Gerar fstab

---

### Fase 3: Polimento e Branding (Sprint 5)
**Objetivo:** Distro com identidade visual própria

#### 3.1 Identidade Visual
- [ ] Wallpaper padrão Caramelo OS
- [ ] Tema de ícones (baseado em Papirus ou similar)
- [ ] Tema GTK/Qt coerente
- [ ] Plymouth boot theme
- [ ] Login screen theme (GDM/SDDM)

#### 3.2 Ajustes de Desktop
- [ ] Configurações padrão do GNOME/KDE (dconf/kconf)
- [ ] Dock/painel configurado
- [ ] Atalhos de teclado padrão
- [ ] Apps favoritos na barra

#### 3.3 Flatpak Padrão
- [ ] Lista de apps pré-instalados via Flatpak
  - Discord, Spotify, Telegram (comuns)
  - LibreOffice (ou via APT)
  - Code/IDE opcional

---

### Fase 4: CI/CD e Testes (Sprint 6)
**Objetivo:** Builds automáticos e testáveis

#### 4.1 Pipeline de Build
- [ ] GitHub Actions / Gitea Actions para build automatizado
- [ ] Build de ambas as variantes (GNOME + KDE)
- [ ] Geração de checksums (SHA256)
- [ ] Upload de artefatos

#### 4.2 Testes
- [ ] Teste em VM (QEMU/KVM)
- [ ] Teste de instalação automatizado
- [ ] Validação de pacotes
- [ ] Teste de boot (BIOS + UEFI)

---

## 🛠️ Stack Técnica Recomendada

| Componente | Tecnologia | Alternativa |
|------------|-----------|-------------|
| Build System | debootstrap + custom scripts | live-build, cubic |
| Bootloader | GRUB2 | Syslinux |
| Instalador | Calamares | Custom GTK/Qt |
| Init System | systemd | - |
| Display Server | Wayland (padrão) | X11 (fallback) |
| Packaging | .deb (APT) + Flatpak | - |

---

## 📦 Estrutura de Diretórios Futura

```
caramelo-os/
├── build/
│   ├── build.sh              # Entry point
│   ├── lib/
│   │   ├── 00-debootstrap.sh
│   │   ├── 10-base.sh
│   │   ├── 20-desktop.sh
│   │   ├── 30-snap-remove.sh
│   │   ├── 40-flatpak.sh
│   │   ├── 50-firefox.sh
│   │   ├── 60-live-boot.sh
│   │   ├── 70-iso.sh
│   │   └── common.sh         # Funções utilitárias
│   └── config/
│       ├── grub.cfg
│       ├── isolinux.cfg
│       └── casper.conf
├── config/
│   ├── packages/
│   ├── flatpak/
│   ├── skel/                 # /etc/skel
│   └── dconf/                # Configurações GNOME
├── installer/
│   ├── calamares/
│   │   ├── settings.conf
│   │   └── modules/
│   └── install-cli.sh
├── assets/
│   ├── wallpaper/
│   ├── icons/
│   ├── themes/
│   └── logo/
├── scripts/
│   ├── remove-snap.sh
│   ├── setup-flatpak.sh
│   └── first-boot.sh
├── tests/
│   ├── vm-test.sh
│   └── validate.sh
├── .github/workflows/        # ou .gitea/workflows/
├── README.md
├── PLAN.md
└── LICENSE
```

---

## ⚡ Próximos Passos Imediatos

1. **Refatorar build.sh** - Modularizar em scripts separados
2. **Implementar ISO bootável** - GRUB2 + squashfs
3. **Testar em VM** - QEMU para validar boot
4. **Adicionar Calamares** - Instalador gráfico

---

## 📝 Notas

- Ubuntu 24.04 (Noble) é LTS com suporte até 2029
- Kernel linux-generic deve ser suficiente para hardware moderno
- Firefox via APT significa usar `firefox` e não `firefox` snap (já tratado)
- Flatpak precisa do portal de permissões: `xdg-desktop-portal`
