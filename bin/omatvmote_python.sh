#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKER="$SCRIPT_DIR/omatvmote_worker.py"

resolve_pyatv_python() {
    local atv_bin=""
    if command -v atvremote >/dev/null 2>&1; then
        atv_bin="$(command -v atvremote)"
    elif [[ -x "${HOME}/.local/bin/atvremote" ]]; then
        atv_bin="${HOME}/.local/bin/atvremote"
    fi

    if [[ -n "$atv_bin" && -r "$atv_bin" ]]; then
        local first_line=""
        IFS= read -r first_line < "$atv_bin" || true
        if [[ "$first_line" == "#!"* ]]; then
            local candidate="${first_line#\#!}"
            candidate="${candidate%% *}"
            if [[ -x "$candidate" ]]; then
                printf '%s\n' "$candidate"
                return 0
            fi
        fi
    fi

    if command -v python3 >/dev/null 2>&1; then
        command -v python3
        return 0
    fi

    echo '{"type":"error","error":"No Python interpreter found for pyatv"}' >&2
    return 1
}

PY_BIN="$(resolve_pyatv_python)"
exec "$PY_BIN" -u "$WORKER" "$@"
