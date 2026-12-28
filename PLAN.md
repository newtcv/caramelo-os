# Caramelo OS - Plano de Desenvolvimento

> Documento de planejamento técnico para o desenvolvimento do Caramelo OS.
> Criado em: 2026-08-06
> **Status: Fases 1-3 Concluídas, Fase 4 Em Progresso**

---

## 📋 Visão Geral

O Caramelo OS é uma distribuição derivada do Ubuntu 24.04 (Noble) que prioriza:
1. **Escolha do usuário** - Duas variantes de desktop puro (GNOME/KDE Vanilla)
2. **Liberdade de formato** - Snap removido, Flatpak como padrão
3. **Simplicidade** - Firefox via APT, não via snap

---

## 🔍 Análise do Build Atual (build.sh)

### Pontos Fortes
- ✅ Uso do `mmdebstrap` para criar base do sistema
- ✅ Separação limpa por variantes (gnome/kde via flag)
- ✅ Remoção adequada do snap (serviços, pacotes, lock via apt preferences)
- ✅ Configuração do Flatpak com Flathub
- ✅ Firefox via repositório com políticas de configuração
- ✅ **ISO bootável completa** (GRUB2 BIOS+UEFI, squashfs, xorriso)
- ✅ **Branding visual** (logo, wallpaper, Plymouth, dconf)
- ✅ **Instalador gráfico** (Calamares, com programas adicionais opcionais)
- ✅ **Instalador CLI** (particionamento automático/manual, BIOS/UEFI)
- ✅ **CI/CD** (GitHub Actions + Gitea Actions)

### Problemas Resolvidos

#### ✅ ISO Bootável
- ✅ Kernel + initramfs gerados corretamente
- ✅ Bootloader GRUB2 para BIOS e UEFI
- ✅ Estrutura ISO híbrida (bootável em USB e CD)
- ✅ Live boot + instalador CLI

#### ✅ Robustez no Build
- ✅ `trap` para cleanup seguro de mounts
- ✅ Verificação de espaço em disco (mínimo 15GB)
- ✅ Checksums SHA256 da ISO
- ✅ Funções modularizadas no build.sh

#### ✅ Branding e UX
- ✅ Logo, wallpaper e tema personalizado
- ✅ Plymouth boot theme
- ✅ Configurações GNOME/KDE via dconf/kconf
- ✅ Atalho "Instalar Caramelo OS" na área de trabalho

### Melhorias Futuras
- 🟡 Cache de pacotes APT persistente entre builds
- 🟡 Testes automatizados em VM (QEMU/KVM)
- 🟡 Repositório de pacotes próprio

---

## 🎯 Plano de Desenvolvimento Priorizado

### Fase 1: Build Funcional ✅ CONCLUÍDA
**Objetivo:** Ter uma ISO bootável em modo Live

#### 1.1 Corrigir o build.sh ✅
- [x] Adicionar `trap` para cleanup seguro de mounts
- [x] Verificar espaço em disco antes do build
- [x] Adicionar progress bars/logs detalhados
- [x] Criar funções modularizadas

#### 1.2 Gerar ISO Bootável ✅
- [x] Instalar e configurar kernel (`linux-generic`)
- [x] Gerar initramfs com `update-initramfs`
- [x] Configurar GRUB2 para BIOS e UEFI
- [x] Criar estrutura ISO (casper/filesystem.squashfs)
- [x] Script `iso.sh` para montar tudo

#### 1.3 Sistema Live ✅
- [x] Configurar usuário live (`caramelo` sem senha)
- [x] Auto-login no ambiente gráfico
- [x] Ícone "Install Caramelo OS" na área de trabalho

---

### Fase 2: Instalador ✅ CONCLUÍDA
**Objetivo:** Instalação do sistema no disco

#### 2.1 Instalador CLI ✅
- [x] Script `installer/install.sh` para instalação via terminal
- [x] Detecção automática de BIOS/UEFI
- [x] Particionamento automático (EFI+Root+Swap) ou manual
- [x] Copiar sistema com `rsync`
- [x] Configurar bootloader no disco alvo (GRUB2)
- [x] Gerar fstab
- [x] Configurar usuário, hostname, timezone, locale

#### 2.2 Calamares ✅
- [x] Pacote do Ubuntu com configuração própria em `config/calamares/`
- [x] Módulos de configuração
- [x] Branding do Calamares
- [x] Tela de programas adicionais (Flatpak)

---

### Fase 3: Polimento e Branding ✅ CONCLUÍDA
**Objetivo:** Distro com identidade visual própria

#### 3.1 Identidade Visual ✅
- [x] Logo Caramelo OS (doguinho 🐕)
- [x] Wallpaper padrão (SVG dinâmico)
- [x] Plymouth boot theme
- [x] Login screen theme (GDM/SDDM)

#### 3.2 Ajustes de Desktop ✅
- [x] Configurações padrão do GNOME/KDE (dconf)
- [x] Apps favoritos na barra
- [x] Tema escuro padrão

#### 3.3 Flatpak Padrão ✅
- [x] Flathub pré-configurado
- [x] Apps comuns disponíveis (Discord, Spotify, Telegram)

---

### Fase 4: CI/CD e Testes 🔄 EM PROGRESSO
**Objetivo:** Builds automáticos e testáveis

#### 4.1 Pipeline de Build ✅
- [x] GitHub Actions workflow (`.github/workflows/build.yml`)
- [x] Gitea Actions workflow (`.gitea/workflows/build.yml`)
- [x] Build de ambas as variantes (GNOME + KDE)
- [x] Geração de checksums (SHA256)
- [x] Upload de artefatos

#### 4.2 Testes 🔄
- [x] Teste em VM (QEMU/KVM) automatizado (`scripts/test-iso.sh`)
- [ ] Teste de instalação automatizado
- [ ] Validação de pacotes
- [x] Teste de boot (BIOS + UEFI)

---

## 🛠️ Stack Técnica Recomendada

| Componente | Tecnologia | Alternativa |
|------------|-----------|-------------|
| Build System | mmdebstrap + custom scripts | live-build, cubic |
| Bootloader | GRUB2 | Syslinux |
| Instalador | Calamares | Custom GTK/Qt |
| Init System | systemd | - |
| Display Server | Wayland (padrão) | X11 (fallback) |
| Packaging | .deb (APT) + Flatpak | - |

---

## 📦 Estrutura de Diretórios Atual

```
caramelo-os/
├── assets/                 # Assets visuais
│   ├── branding.json
│   ├── logo/
│   │   └── caramelo-os-logo.png
│   ├── wallpaper/
│   └── themes/
├── build/                  # Scripts de build
│   ├── build.sh            # Entry point do build
│   ├── iso.sh              # Gerador de ISO bootável
│   └── branding.sh         # Aplica branding visual
├── config/                 # Configurações da distro
│   ├── packages/           # Listas de pacotes (base, gnome, kde)
│   ├── flatpak/
│   ├── calamares/          # Instalador gráfico
│   └── skel/               # /etc/skel
├── installer/              # Instalador
│   ├── launch.sh           # Abre o instalador gráfico
│   ├── install.sh          # Instalador CLI completo
│   ├── clean-target.sh
│   ├── install-app.sh
│   └── pending-apps.sh
├── scripts/                # Scripts utilitários
│   ├── remove-snap.sh
│   ├── setup-flatpak.sh
│   ├── live-boot-report.sh
│   └── test-iso.sh
├── .github/workflows/      # CI/CD GitHub Actions
│   └── build.yml
├── .gitea/workflows/       # CI/CD Gitea Actions
│   └── build.yml
├── README.md
├── PLAN.md
└── LICENSE
```

---

## ⚡ Próximos Passos

1. **Testar build real** - Executar build completo e testar ISO em VM
2. **Cache de pacotes** - Implementar cache APT persistente entre builds
3. **Testes automatizados** - QEMU/KVM para validação de boot e instalação
4. **Documentação** - Guia de instalação em pt-BR completo

---

## 📝 Notas

- Ubuntu 24.04 (Noble) é LTS com suporte até 2029
- Kernel linux-generic deve ser suficiente para hardware moderno
- Firefox via APT significa usar `firefox` e não `firefox` snap (já tratado)
- Flatpak precisa do portal de permissões: `xdg-desktop-portal`
