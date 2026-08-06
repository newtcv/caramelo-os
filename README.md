# Caramelo OS

Uma distribuição Linux baseada em Ubuntu, focada em simplicidade e liberdade.

## 🍮 Sobre

Caramelo OS é uma distro derivada do Ubuntu que oferece uma experiência limpa e sem snap, com foco em:
- **Escolha de desktop**: GNOME Vanilla ou KDE Vanilla
- **Sem snap**: Removido por completo
- **Flatpak**: Pré-instalado e pré-configurado com Flathub
- **Firefox**: Instalado diretamente dos repositórios (não snap)

## 🏗️ Estrutura do Projeto

```
caramelo-os/
├── build/              # Scripts de build
│   ├── build.sh        # Script principal de build
│   ├── chroot.sh       # Configurações dentro do chroot
│   └── iso.sh          # Geração da ISO
├── config/             # Configurações da distro
│   ├── packages/       # Listas de pacotes
│   ├── flatpak/        # Configuração do Flatpak
│   └── skel/           # Arquivos padrão do usuário
├── scripts/            # Scripts de pós-instalação
│   ├── remove-snap.sh
│   ├── setup-flatpak.sh
│   └── first-boot.sh
└── README.md
```

## 🚀 Como Buildar

### Requisitos
- Ubuntu 22.04+ ou Debian 12+
- `debootstrap`, `squashfs-tools`, `xorriso`, `grub-pc-bin`
- ~20GB de espaço livre

### Quick Start
```bash
sudo ./build/build.sh --desktop=gnome
sudo ./build/build.sh --desktop=kde
```

## 🖥️ Variantes

| Variante | Desktop | Status |
|----------|---------|--------|
| Caramelo OS GNOME | GNOME 46+ (Vanilla) | Em desenvolvimento |
| Caramelo OS KDE | KDE Plasma 6+ (Vanilla) | Em desenvolvimento |

## 📋 Roadmap

- [x] Estrutura base do projeto
- [ ] Script de build com debootstrap
- [ ] Remoção completa do snap
- [ ] Configuração do Flatpak + Flathub
- [ ] Firefox via repositório
- [ ] ISO bootável
- [ ] Instalador gráfico

## 📝 Licença

MIT License - Veja [LICENSE](LICENSE)
