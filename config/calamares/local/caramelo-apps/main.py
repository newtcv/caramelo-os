#!/usr/bin/env python3
# Instala no disco de destino os programas escolhidos em netinstall@apps.
#
# Nunca falha a instalação: nesta altura o sistema já está completo. O que não
# puder ser baixado fica na fila de caramelo-pending-apps.service.

import os
import subprocess

import libcalamares

NAMES = {
    "org.libreoffice.LibreOffice": "LibreOffice",
    "org.gimp.GIMP": "GIMP",
    "org.mozilla.Thunderbird": "Thunderbird",
    "com.spotify.Client": "Spotify",
    "com.discordapp.Discord": "Discord",
    "org.telegram.desktop": "Telegram",
}
TIMEOUT = 1800

status = "Programas adicionais"


def pretty_name():
    return "Programas adicionais"


def pretty_status_message():
    return status


def install(root, app):
    try:
        result = subprocess.run(
            ["/usr/local/lib/caramelo/install-app", root, app],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
            errors="replace", timeout=TIMEOUT)
    except subprocess.TimeoutExpired:
        libcalamares.utils.warning(f"{app}: tempo esgotado")
        return False
    if result.returncode != 0:
        libcalamares.utils.warning(f"{app}: {result.stdout[-2000:]}")
        return False
    return True


def chosen_apps():
    """IDs marcados na tela de programas adicionais."""
    operations = libcalamares.globalstorage.value("packageOperations") or []
    apps = []
    for operation in operations:
        for key in ("install", "try_install"):
            for item in operation.get(key, []):
                # Itens podem ser um nome ou um mapa com "package"
                apps.append(item["package"] if isinstance(item, dict) else item)
    return apps


def run():
    global status
    root = libcalamares.globalstorage.value("rootMountPoint")
    apps = chosen_apps()

    pending = []
    for index, app in enumerate(apps):
        status = f"Baixando {NAMES.get(app, app)} ({index + 1} de {len(apps)})"
        libcalamares.job.setprogress((index + 0.1) / len(apps))
        if not install(root, app):
            pending.append(app)

    if pending:
        queue = os.path.join(root, "var/lib/caramelo/pending-apps")
        os.makedirs(os.path.dirname(queue), exist_ok=True)
        with open(queue, "w") as f:
            f.write("\n".join(pending) + "\n")
        libcalamares.utils.warning(f"Na fila para o novo sistema: {pending}")
    return None
