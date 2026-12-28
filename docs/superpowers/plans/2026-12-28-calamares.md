# Calamares: plano de implementação

**Goal:** instalar o Caramelo OS por interface gráfica, com programas adicionais opcionais.

**Architecture:** configuração em `config/calamares/`, copiada para `/etc/calamares` no build. Scripts em `installer/`, compartilhados com o instalador de terminal. Um módulo Python local instala os Flatpaks no disco de destino.

**Spec:** `docs/superpowers/specs/2026-12-28-calamares-design.md`

## Global Constraints

- ISO de release menor que 2 GiB nas duas variantes.
- Sem Snap. Instalação sem internet precisa funcionar.

## Review Focus

- Extras marcados sem internet: a instalação termina e os programas ficam na fila.
- Rede cai no meio do download: igual, só para o que faltou.
- Instalar ao lado de outro sistema: o sistema existente permanece e aparece no menu.
- Secure Boot sem entrada na NVRAM: inicia por `EFI/BOOT`.
- Sessão live em Wayland: a janela, que roda como root, abre.

## Tasks

- [x] **1. Scripts compartilhados** (`installer/clean-target.sh <raiz>`, `installer/install-app.sh <raiz> <id>`, `installer/pending-apps.sh`); `installer/install.sh` passa a usar o primeiro.
- [x] **2. Configuração, marca e módulo `caramelo-apps`** em `config/calamares/`.
- [x] **3. Build:** pacote, cópia dos arquivos, atalho gráfico, serviço da fila no lugar do first-boot.
- [x] **4. Validação em VM** com cliques reais: GNOME em UEFI/NVMe com extras; KDE em BIOS/SATA sem internet com extra marcado; instalação ao lado de outro sistema; instalador de terminal ainda funciona.
- [x] **5. README, PLAN.md e tamanho das ISOs de release.**
