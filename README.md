# Caramelo OS

Uma distribuição Linux baseada em Ubuntu 24.04, focada em simplicidade, liberdade e escolha do usuário.

## 🍮 Sobre

Caramelo OS é uma distro derivada do Ubuntu que oferece uma experiência limpa e sem snap, com foco em:
- **Escolha de desktop**: GNOME Vanilla ou KDE Vanilla
- **Sem snap**: Removido por completo, com bloqueio de reinstalação
- **Flatpak**: Pré-instalado e pré-configurado com Flathub
- **Firefox**: Instalado do repositório APT oficial da Mozilla (não snap)
- **Branding Visual**: Logo, wallpaper e tema personalizado
- **Instalador**: gráfico (Calamares), com opção de linha de comando; BIOS e UEFI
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
    mmdebstrap \
    squashfs-tools \
    xorriso \
    grub-common \
    mtools \
    dosfstools \
    librsvg2-bin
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
- Cria a base do sistema com `mmdebstrap`
- Instala o ambiente desktop escolhido (GNOME/KDE Vanilla)
- Bloqueia o snap antes de instalar qualquer pacote
- Configura o Flatpak com Flathub
- Instala o Firefox pelo repositório APT da Mozilla
- Aplica branding visual (logo, wallpaper, tema)
- Instala o instalador gráfico (Calamares) e o de linha de comando no sistema live
- Configura a sessão live (o usuário `caramelo` é criado em memória a cada boot e não existe no sistema instalado)

**Tempo medido**: 4 a 9 minutos em uma VM com 6 vCPUs, conforme a velocidade da internet

#### Otimizações de velocidade

O build suporta duas formas de acelerar builds repetidos:

```bash
# Cache APT persistente: pacotes baixados ficam em /opt/caramelo-os/apt-cache
# e são reaproveitados nos builds seguintes (incluindo entre as variantes GNOME/KDE)
sudo ./build/build.sh --desktop=kde --output=./out --apt-cache=/opt/caramelo-os/apt-cache

# Retomar de uma fase específica: fases já concluídas são puladas via markers
sudo ./build/build.sh --desktop=kde --output=./out --from=branding
```

Fases disponíveis para `--from`: `base`, `desktop`, `snap`, `flatpak`, `firefox`, `system`, `live`, `branding`, `installer`, `cleanup`.

O gerador de ISO usa compressão `zstd` no SquashFS, muito mais rápida que `xz` tanto no build quanto no boot live. Para uma ISO menor, use `SQUASHFS_COMP_LEVEL=19`.

#### 3. Gerar ISO bootável

```bash
# Após o build do sistema, gere a ISO
sudo ./build/iso.sh --desktop=gnome --output=./out

# Ou para KDE
sudo ./build/iso.sh --desktop=kde --output=./out
```

Este passo:
- Gera o initramfs live
- Configura GRUB2 para BIOS e UEFI (com Secure Boot)
- Cria estrutura ISO com casper/filesystem.squashfs
- Gera `.iso` híbrida bootável em USB e CD

**Tempo medido**: menos de 1 minuto na mesma VM (6 a 7 minutos com `SQUASHFS_COMP_LEVEL=19`)

#### 4. Resultado

```
out/
├── caramelo-os-0.1.0-gnome-amd64.iso
├── caramelo-os-0.1.0-gnome-amd64.iso.sha256
└── work/
    └── gnome/           # Um diretório por variante
        ├── chroot/      # Sistema de arquivos completo
        └── iso-work/    # Arquivos temporários da ISO
```

### 🍮 Instalar no Disco

Ao iniciar o Live CD/USB, abra **"Instalar Caramelo OS"** na barra lateral (GNOME) ou na área de trabalho (KDE) para iniciar o instalador gráfico.

O instalador:
- Funciona em BIOS e UEFI (com Secure Boot)
- Formata o disco, instala ao lado de outro sistema, substitui uma partição ou aceita particionamento manual
- Ao formatar o disco, permite escolher o swap: em arquivo de 2 GB (padrão), em partição de até 8 GB ("Swap (sem hibernação)") ou nenhum
- Só altera o disco depois da tela de resumo
- Pergunta se você quer programas adicionais (LibreOffice, GIMP, Thunderbird, Spotify, Discord, Telegram). **É necessário estar conectado à internet**; se o download falhar, a instalação termina normalmente e os programas são instalados depois, quando houver conexão

Para mudar a lista de programas, edite `config/calamares/modules/netinstall_apps.conf`.

```bash
# Instalador de linha de comando (sem programas adicionais):
sudo /usr/local/bin/caramelo-install
```

### Testar a ISO

```bash
# Teste automático: boot em QEMU até a sessão gráfica
./scripts/test-iso.sh out/caramelo-os-0.1.0-gnome-amd64.iso bios
./scripts/test-iso.sh out/caramelo-os-0.1.0-gnome-amd64.iso uefi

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
│   ├── calamares/      # Telas, marca e módulos do instalador gráfico
│   └── skel/           # Arquivos padrão do usuário
├── installer/          # Instalador
│   ├── launch.sh       # Abre o instalador gráfico
│   ├── install.sh      # Instalador CLI completo
│   ├── clean-target.sh # Remove as peças live do sistema instalado
│   ├── install-app.sh  # Instala um programa adicional
│   └── pending-apps.sh # Instala depois os que falharam
├── scripts/            # Scripts de pós-instalação
│   ├── remove-snap.sh
│   ├── setup-flatpak.sh
│   ├── live-boot-report.sh
│   └── test-iso.sh
├── .github/workflows/  # CI/CD GitHub Actions
├── .gitea/workflows/   # CI/CD Gitea Actions
├── README.md
├── PLAN.md             # Plano de desenvolvimento detalhado
└── LICENSE
```

## 📋 Roadmap

- [x] Estrutura base do projeto
- [x] Script de build com mmdebstrap
- [x] Remoção completa do snap
- [x] Configuração do Flatpak + Flathub
- [x] Firefox via repositório
- [x] ISO bootável (BIOS + UEFI)
- [x] Sistema live com auto-login
- [x] Branding visual (logo, wallpaper, tema)
- [x] Instalador CLI
- [x] CI/CD automatizado (GitHub/Gitea Actions)
- [x] Instalador gráfico (Calamares)
- [ ] Testes em VM automatizados
- [ ] Repositório de pacotes próprio
- [ ] Documentação completa em pt-BR

## 🛠️ Stack Técnica

| Componente | Tecnologia |
|------------|-----------|
| Build System | mmdebstrap + custom scripts |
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
