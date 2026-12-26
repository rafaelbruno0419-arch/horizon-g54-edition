#!/usr/bin/env bash
# Horizon G54 Edition — Preparacao reutilizavel do ambiente Termux
# Uso:
#   bash setup.sh           -> prepara fluxo GitHub Actions (recomendado pro Moto G54)
#   bash setup.sh --local   -> tambem instala ferramentas locais experimentais no Termux
set -euo pipefail

MODE="${1:---cloud}"
ENV_FILE="$HOME/.android-termux-env"
KEY_DIR="$HOME/.horizon-g54-keys"

echo "============================================================"
echo " Horizon G54 Edition — Setup do Ambiente Termux ($MODE)"
echo "============================================================"

if [ ! -d "/data/data/com.termux" ]; then
    echo "[AVISO] Ambiente nao parece ser Termux; prosseguindo em modo Linux generico."
fi

if command -v pkg >/dev/null 2>&1; then
    echo "== Atualizando pacotes base do Termux..."
    pkg update -y
    pkg install -y git gh unzip curl jq
    if [ "$MODE" = "--local" ]; then
        echo "== Instalando ferramentas locais experimentais (pode exigir >8 GB de RAM no link)..."
        pkg install -y clang lld llvm rust openjdk-17 aapt2 apksigner python xz-utils zip
    fi
else
    echo "== Gerenciador pkg nao encontrado; certifique-se de ter git, gh, unzip, curl e jq instalados."
fi

if [ -d "/data/data/com.termux" ] && [ ! -d "/storage/emulated/0/Download" ]; then
    echo "== Solicitando permissao de armazenamento (aceite o pop-up no Android)..."
    termux-setup-storage || true
fi

# Keystore local reutilizavel (fora do ZIP, nunca versionada)
mkdir -p "$KEY_DIR"
if [ ! -f "$KEY_DIR/horizon-g54-local.keystore" ] && command -v keytool >/dev/null 2>&1; then
    echo "== Gerando keystore local de desenvolvimento em $KEY_DIR/horizon-g54-local.keystore..."
    keytool -genkeypair -noprompt         -keystore "$KEY_DIR/horizon-g54-local.keystore"         -storepass horizon-g54-local         -keypass horizon-g54-local         -alias horizon-g54         -keyalg RSA -keysize 2048 -validity 10000         -dname "CN=Horizon G54 Local, O=TermuxDev, C=BR" >/dev/null 2>&1 || true
fi

cat > "$ENV_FILE" <<'EOF'
# Variaveis reutilizaveis Horizon G54 Edition (Termux)
export HORIZON_G54_ENV_READY=1
export HORIZON_DOWNLOAD_DIR="/storage/emulated/0/Download"
export HORIZON_LOCAL_KEYSTORE="$HOME/.horizon-g54-keys/horizon-g54-local.keystore"
export HORIZON_ANDROID_PROFILE="${HORIZON_ANDROID_PROFILE:-android}"
export HORIZON_ANDROID_JOBS="${HORIZON_ANDROID_JOBS:-1}"
EOF

echo "== Configuracao salva em $ENV_FILE"

if [ "$MODE" != "--local" ]; then
    echo ""
    if command -v gh >/dev/null 2>&1; then
        if gh auth status >/dev/null 2>&1; then
            echo "[OK] GitHub CLI ja autenticado!"
        else
            echo "== Autenticacao unica no GitHub necessaria para compilar na nuvem:"
            echo "   Execute: gh auth login"
            echo "   (Escolha: GitHub.com -> HTTPS -> Yes -> Login with a web browser)"
        fi
    else
        echo "[ERRO] gh (GitHub CLI) nao encontrado apos instalacao."
        exit 1
    fi
fi

echo ""
echo "[OK] Setup concluido! Agora execute: bash build.sh"
