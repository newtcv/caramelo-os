# Caramelo OS

Uma distribuição Linux baseada em Ubuntu 24.04, focada em simplicidade, liberdade e escolha do usuário.

## 🍮 Sobre

Caramelo OS é uma distro derivada do Ubuntu que oferece uma experiência limpa e sem snap, com foco em:
- **Escolha de desktop**: GNOME Vanilla ou KDE Vanilla
- **Sem snap**: Removido por completo, com bloqueio de reinstalação
- **Flatpak**: Pré-instalado e pré-configurado com Flathub
- **Firefox**: Instalado diretamente dos repositórios APT (não snap)
- **Branding Visual**: Logo, wallpaper e tema personalizado
- **Instalador**: CLI completo com detecção automática BIOS/UEFI
- **ISO Bootável**: Live CD/USB pronto para usar e instalar

## 🚀 Como Buildar

### Requisitos

- Ubuntu 22.04+ ou Debian 12+
- Acesso root (sudo)
- **Espaço em disco**: Mínimo 15GB livres
- **Memória RAM**: 4GB+ recomendado

### Dependências

```bash
sudo apt-get update
sudo apt-get install -y \
    debootstrap \
    squashfs-tools \
    xorriso \
    isolinux \
    syslinux-efi \
    grub-pc-bin \
    grub-efi-amd64-bin \
    mtools \
    dosfstools
```

### Build Passo a Passo

#### 1. Clonar o repositório

```bash
git clone https://github.com/newtcv/caramelo-os.git
cd caramelo-os
```

#### 2. Build do sistema (chroot)

```bash
# Variante GNOME
sudo ./build/build.sh --desktop=gnome --output=./out

# Variante KDE
sudo ./build/build.sh --desktop=kde --output=./out
```

Este passo:
- Cria a base do sistema com `debootstrap`
- Instala o ambiente desktop escolhido (GNOME/KDE Vanilla)
- Remove completamente o snap e bloqueia reinstalação
- Configura o Flatpak com Flathub
- Instala o Firefox via APT
- Aplica branding visual (logo, wallpaper, tema)
- Instala o instalador CLI no sistema live
- Configura usuário live (`caramelo` com auto-login)

**Tempo estimado**: 30-60 minutos no primeiro build; builds seguintes são muito mais rápidos (veja otimizações abaixo)

#### Otimizações de velocidade

O build suporta duas formas de acelerar builds repetidos:

```bash
# Cache APT persistente: pacotes baixados ficam em /opt/caramelo-os/apt-cache
# e são reaproveitados nos builds seguintes (incluindo entre as variantes GNOME/KDE)
sudo ./build/build.sh --desktop=kde --output=./out --apt-cache=/opt/caramelo-os/apt-cache

# Retomar de uma fase específica: fases já concluídas são puladas via markers
sudo ./build/build.sh --desktop=kde --output=./out --from=branding
```

Fases disponíveis para `--from`: `base`, `desktop`, `snap`, `flatpak`, `firefox`, `system`, `live`, `branding`, `installer`, `firstboot`, `cleanup`.

O gerador de ISO usa compressão `zstd` no SquashFS, muito mais rápida que `xz` tanto no build quanto no boot live.

#### 3. Gerar ISO bootável

```bash
# Após o build do sistema, gere a ISO
sudo ./build/iso.sh --desktop=gnome --output=./out

# Ou para KDE
sudo ./build/iso.sh --desktop=kde --output=./out
```

Este passo:
- Instala kernel e gera initramfs
- Configura GRUB2 para BIOS e UEFI
- Cria estrutura ISO com casper/filesystem.squashfs
- Gera `.iso` híbrida bootável em USB e CD

**Tempo estimado**: 10-20 minutos

#### 4. Resultado

```
out/
├── caramelo-os-0.1.0-gnome-amd64.iso
├── caramelo-os-0.1.0-gnome-amd64.iso.sha256
└── work/
    ├── chroot/          # Sistema de arquivos completo
    └── iso-work/        # Arquivos temporários da ISO
```

### 🍮 Instalar no Disco

Ao iniciar o Live CD/USB, você verá um atalho **"🍮 Instalar Caramelo OS"** na área de trabalho. Clique nele para iniciar o instalador CLI.

O instalador:
- Detecta automaticamente se o sistema está em modo BIOS ou UEFI
- Oferece particionamento automático (recomendado) ou manual
- Copia o sistema completo para o disco
- Configura usuário, hostname, timezone e locale
- Instala o bootloader GRUB2

```bash
# Ou execute diretamente no terminal:
sudo /usr/local/bin/caramelo-install
```

### Testar a ISO

```bash
# Usando QEMU/KVM
qemu-system-x86_64 -m 4096 -cdrom out/caramelo-os-0.1.0-gnome-amd64.iso -boot d

# Gravar em USB (substitua /dev/sdX pelo seu dispositivo)
sudo dd if=out/caramelo-os-0.1.0-gnome-amd64.iso of=/dev/sdX bs=4M status=progress
```

## 🖥️ Variantes

| Variante | Desktop | Status |
|----------|---------|--------|
| Caramelo OS GNOME | GNOME 46+ (Vanilla) | ✅ Funcional |
| Caramelo OS KDE | KDE Plasma 6+ (Vanilla) | ✅ Funcional |

## 🏗️ Estrutura do Projeto

```
caramelo-os/
├── assets/             # Assets visuais
│   ├── logo/           # Logo do Caramelo OS
│   ├── wallpaper/      # Wallpapers
│   └── themes/         # Temas customizados
├── build/              # Scripts de build
│   ├── build.sh        # Build do sistema (chroot)
│   ├── iso.sh          # Geração da ISO bootável
│   └── branding.sh     # Aplica branding visual
├── config/             # Configurações da distro
│   ├── packages/       # Listas de pacotes
│   ├── flatpak/        # Configuração do Flatpak
│   └── skel/           # Arquivos padrão do usuário
├── installer/          # Instalador
│   └── install.sh      # Instalador CLI completo
├── scripts/            # Scripts de pós-instalação
│   ├── remove-snap.sh
│   ├── setup-flatpak.sh
│   └── first-boot.sh
├── .github/workflows/  # CI/CD GitHub Actions
├── .gitea/workflows/   # CI/CD Gitea Actions
├── README.md
├── PLAN.md             # Plano de desenvolvimento detalhado
└── LICENSE
```

## 📋 Roadmap

- [x] Estrutura base do projeto
- [x] Script de build com debootstrap
- [x] Remoção completa do snap
- [x] Configuração do Flatpak + Flathub
- [x] Firefox via repositório
- [x] ISO bootável (BIOS + UEFI)
- [x] Sistema live com auto-login
- [x] Branding visual (logo, wallpaper, tema)
- [x] Instalador CLI
- [x] CI/CD automatizado (GitHub/Gitea Actions)
- [ ] Instalador gráfico (Calamares)
- [ ] Testes em VM automatizados
- [ ] Repositório de pacotes próprio
- [ ] Documentação completa em pt-BR

## 🛠️ Stack Técnica

| Componente | Tecnologia |
|------------|-----------|
| Build System | debootstrap + custom scripts |
| Bootloader | GRUB2 (BIOS/UEFI) |
| Live System | casper |
| Init System | systemd |
| Display Server | Wayland (padrão) / X11 (fallback) |
| Packaging | .deb (APT) + Flatpak |

## 🤝 Contribuindo

1. Faça um fork do repositório
2. Crie uma branch para sua feature (`git checkout -b feature/nova-feature`)
3. Commit suas mudanças (`git commit -am 'Adiciona nova feature'`)
4. Push para a branch (`git push origin feature/nova-feature`)
5. Abra um Pull Request

## 📝 Licença

MIT License - Veja [LICENSE](LICENSE)

---

> 🍮 **Caramelo OS** - Doce, simples e sem snap.
