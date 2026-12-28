# Instalador gráfico (Calamares): design

**Intenção:** permitir que alguém sem experiência em Linux instale o Caramelo OS sozinho, no GNOME e no KDE.

## Decisões aprovadas

- Calamares 3.3 dos repositórios do Ubuntu, com configuração própria.
- Etapas: Boas-vindas, Local, Teclado, Disco, Usuário, Programas adicionais, Resumo, Instalando, Fim.
- Português do Brasil, São Paulo e teclado br pré-selecionados.
- Disco: apagar tudo, instalar ao lado, substituir partição ou manual. Nada é gravado antes do Resumo.
- **Programas adicionais:** pergunta se a pessoa quer instalar extras e avisa que é preciso estar conectado à internet. Nada vem marcado.
- O sistema instalado continua com kernel, Secure Boot, swap, `sudo` com senha e sem usuário live.
- O instalador de terminal continua na ISO (`caramelo-install`), sem atalho.

## Fora do escopo

Criptografia de disco, modo OEM e programas adicionais no instalador de terminal.

## Abordagens

1. **Configuração própria (escolhida):** controle total, pouco para manter.
2. Pacote do Kubuntu: traz marca e integração com Snap a remover.
3. Interface própria: refaria o particionamento do zero.

## Escolhas do implementador

- Extras via Flatpak, o formato padrão da distro: LibreOffice, GIMP, Thunderbird, Spotify, Discord e Telegram.
- Falha de rede não interrompe a instalação: o programa vai para `/var/lib/caramelo/pending-apps` e um serviço o instala quando houver internet. Isso substitui o `caramelo-first-boot`, que o instalador já desativava.
- Swap em arquivo de 2 GB por padrão, para funcionar igual ao instalar ao lado de outro sistema. Ao formatar o disco, também dá para usar uma partição; onde o Calamares não a cria, o arquivo entra no lugar.
- A remoção das peças live fica em um script único, usado pelos dois instaladores.
