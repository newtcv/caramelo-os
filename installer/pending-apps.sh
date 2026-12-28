#!/bin/bash
# Instala os programas que não puderam ser baixados durante a instalação.
# Roda por caramelo-pending-apps.service, que tenta de novo se algo falhar.
set -uo pipefail

QUEUE=/var/lib/caramelo/pending-apps
mapfile -t apps < "$QUEUE"

failed=()
for app in "${apps[@]}"; do
    [[ -n "$app" ]] || continue
    /usr/local/lib/caramelo/install-app / "$app" || failed+=("$app")
done

if [[ ${#failed[@]} -gt 0 ]]; then
    printf '%s\n' "${failed[@]}" > "$QUEUE"
    exit 1
fi
rm -f "$QUEUE"
