#!/usr/bin/env bash
# Rebuilds and relaunches the app whenever a source file changes.
# Uses watchexec when it is installed, otherwise falls back to polling.
set -uo pipefail

cd "$(dirname "$0")/.."

WATCH_PATHS=(Sources project.yml)
EXTENSIONS=(swift yml json svg png)

reload() {
    printf '\n\033[1;34m[watch]\033[0m rebuilding…\n'
    if make --no-print-directory run; then
        printf '\033[1;32m[watch]\033[0m running · %s\n' "$(date +%H:%M:%S)"
    else
        printf '\033[1;31m[watch]\033[0m build failed — fix and save again\n'
    fi
}

if command -v watchexec >/dev/null 2>&1; then
    exec watchexec \
        --exts "$(IFS=,; echo "${EXTENSIONS[*]}")" \
        $(printf -- '--watch %s ' "${WATCH_PATHS[@]}") \
        --restart --debounce 300ms \
        -- "$0" --once
fi

if [ "${1:-}" = "--once" ]; then
    reload
    exit $?
fi

# Fingerprint every watched file by path + modification time.
stamp() {
    local find_args=()
    for ext in "${EXTENSIONS[@]}"; do
        find_args+=(-o -name "*.$ext")
    done
    find "${WATCH_PATHS[@]}" -type f \( "${find_args[@]:1}" \) -exec stat -f '%m %N' {} + 2>/dev/null \
        | sort | shasum | cut -d' ' -f1
}

echo "[watch] polling every 1s · install watchexec for instant reloads · Ctrl-C to stop"
reload
previous=$(stamp)

while true; do
    sleep 1
    current=$(stamp)
    if [ "$current" != "$previous" ]; then
        previous=$current
        reload
    fi
done
