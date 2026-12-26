#!/usr/bin/env bash
# Horizon G54 Edition — Verificacao de dependencias (Termux / Linux)
# Uso: bash check_deps.sh [--cloud|--local]
set -euo pipefail

MODE="${1:---cloud}"
MISSING=0

check_cmd() {
    local cmd="$1"
    local label="$2"
    if command -v "$cmd" >/dev/null 2>&1; then
        local ver
        ver=$("$cmd" --version 2>&1 | head -n 1 || true)
        printf "  [OK]   %-14s %s
" "$label" "$ver"
    else
        printf "  [FALTA] %-13s (comando '%s' nao encontrado)
" "$label" "$cmd"
        MISSING=$((MISSING + 1))
    fi
}

echo "=== Verificacao de Ambiente — Horizon G54 Edition ($MODE) ==="
echo "  Arquitetura : $(uname -m)"
echo "  Sistema     : $(uname -s)"
if [ -d "/storage/emulated/0/Download" ]; then
    echo "  Downloads   : [OK] /storage/emulated/0/Download acessivel"
else
    echo "  Downloads   : [AVISO] /storage/emulated/0/Download inacessivel (rode: termux-setup-storage)"
fi

if [ "$MODE" = "--local" ]; then
    check_cmd rustc "Rust"
    check_cmd cargo "Cargo"
    check_cmd clang "Clang"
    check_cmd java "Java JDK"
    check_cmd aapt2 "aapt2"
    check_cmd python3 "Python 3"
    check_cmd zip "zip"
    check_cmd xz "xz"
    if [ -n "${ANDROID_HOME:-}" ] && [ -d "${ANDROID_HOME}" ]; then
        echo "  [OK]   ANDROID_HOME   $ANDROID_HOME"
    else
        echo "  [FALTA] ANDROID_HOME  (SDK/NDK Android nao configurado)"
        MISSING=$((MISSING + 1))
    fi
else
    check_cmd git "Git"
    check_cmd gh "GitHub CLI"
    check_cmd unzip "unzip"
    check_cmd curl "curl"
    if command -v gh >/dev/null 2>&1; then
        if gh auth status >/dev/null 2>&1; then
            echo "  [OK]   GitHub Auth    Sessao ativa"
        else
            echo "  [FALTA] GitHub Auth   Rode 'gh auth login' uma unica vez"
            MISSING=$((MISSING + 1))
        fi
    fi
fi

if [ "$MISSING" -gt 0 ]; then
    echo ""
    echo "[ERRO] $MISSING dependencia(s) ausente(s). Execute: bash setup.sh $MODE"
    exit 1
fi

echo ""
echo "[OK] Todas as dependencias para o modo $MODE estao prontas."
