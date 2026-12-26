#!/usr/bin/env bash
# ============================================================================
# HORIZON G54 EDITION — SCRIPT AUTOMATIZADO DE COMPILACAO (TERMUX READY)
# ============================================================================
# Uso padrao (GitHub Actions — recomendado para Moto G54 5G):
#   bash build.sh
#
# Opcoes:
#   bash build.sh --cloud [release|android]   Compila na nuvem do GitHub e baixa o APK em Downloads
#   bash build.sh --local                     Tenta compilar localmente no Termux/Linux (exige >8GB RAM + NDK)
#   HORIZON_G54_REPO=usuario/meu-repo         Reutiliza um repositorio GitHub especifico
#   HORIZON_G54_VISIBILITY=public|private     Visibilidade do repo criado (padrao: public = minutos ilimitados)
# ============================================================================
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"

[ -f "$HOME/.android-termux-env" ] && . "$HOME/.android-termux-env"

MODE="--cloud"
PROFILE="release"
if [ "${1:-}" = "--local" ]; then
    MODE="--local"
elif [ "${1:-}" = "--cloud" ]; then
    MODE="--cloud"
    PROFILE="${2:-release}"
elif [ "${1:-}" = "android" ] || [ "${1:-}" = "release" ]; then
    PROFILE="$1"
fi

DOWNLOAD_DIR="/storage/emulated/0/Download"
if [ ! -d "$DOWNLOAD_DIR" ]; then
    DOWNLOAD_DIR="$PROJECT_DIR/dist"
    mkdir -p "$DOWNLOAD_DIR"
fi
FINAL_APK="$DOWNLOAD_DIR/horizon-g54-edition.apk"

echo "============================================================"
echo " HORIZON G54 EDITION — BUILD ($MODE | profile=$PROFILE)"
echo "============================================================"

# ----------------------------------------------------------------------------
# MODO LOCAL (Termux ARM64 / Linux com SDK + NDK)
# ----------------------------------------------------------------------------
if [ "$MODE" = "--local" ]; then
    echo "[AVISO] Compilacao local de Horizon (wgpu + naga + wasmtime) exige Rust 1.95+,"
    echo "        Android SDK 35 + NDK 27 e ~8-12 GB de RAM no link final."
    echo "        Se travar por falta de memoria no celular, rode: bash build.sh --cloud"
    echo ""
    bash "$PROJECT_DIR/check_deps.sh" --local

    export HORIZON_ANDROID_PROFILE="${HORIZON_ANDROID_PROFILE:-android}"
    export HORIZON_ANDROID_JOBS="${HORIZON_ANDROID_JOBS:-1}"
    export HORIZON_ANDROID_BUILD="g54-local-$(date -u +%Y%m%d%H%M)"

    if [ -f "$HOME/.horizon-g54-keys/horizon-g54-local.keystore" ] && [ -z "${HORIZON_ANDROID_KEYSTORE:-}" ]; then
        export HORIZON_ANDROID_KEYSTORE="$HOME/.horizon-g54-keys/horizon-g54-local.keystore"
        export HORIZON_ANDROID_KEYSTORE_PASSWORD="horizon-g54-local"
        export HORIZON_ANDROID_KEY_ALIAS="horizon-g54"
    fi

    # Baixa gradle-wrapper.jar se ainda nao existir
    JAR="android/gradle/wrapper/gradle-wrapper.jar"
    if [ ! -f "$JAR" ]; then
        echo "== Baixando gradle-wrapper.jar..."
        curl -fsSL -o "$JAR" https://raw.githubusercontent.com/gradle/gradle/v8.14.5/gradle/wrapper/gradle-wrapper.jar
    fi

    chmod +x android/build.sh android/gradlew android/tools/ndk-clang android/tools/aapt2
    bash android/build.sh

    BUILT_APK=$(ls -1t android/build/horizon-*-android-arm64.apk 2>/dev/null | head -n 1 || true)
    if [ -z "$BUILT_APK" ] || [ ! -f "$BUILT_APK" ]; then
        echo "[ERRO] APK nao foi encontrado em android/build/ apos a compilacao."
        exit 1
    fi

    cp "$BUILT_APK" "$FINAL_APK"
    if command -v apksigner >/dev/null 2>&1; then
        apksigner verify "$FINAL_APK" && echo "[OK] Assinatura do APK verificada com sucesso."
    fi
    echo ""
    echo "[SUCESSO] APK pronto em: $FINAL_APK"
    ls -lh "$FINAL_APK"
    exit 0
fi

# ----------------------------------------------------------------------------
# MODO GITHUB ACTIONS (Nuvem — zero uso de RAM do Moto G54)
# ----------------------------------------------------------------------------
if ! command -v git >/dev/null 2>&1 || ! command -v gh >/dev/null 2>&1; then
    echo "== Ferramentas ausentes; executando setup.sh automaticamente..."
    bash "$PROJECT_DIR/setup.sh" --cloud
fi

if ! gh auth status >/dev/null 2>&1; then
    echo ""
    echo "== Voce ainda nao fez login no GitHub CLI."
    echo "   Vamos autenticar agora (uma unica vez no Termux):"
    gh auth login -p https -h github.com -w
fi

bash "$PROJECT_DIR/check_deps.sh" --cloud

GH_USER=$(gh api user -q .login)
REPO_NAME="${HORIZON_G54_REPO:-$GH_USER/horizon-g54-edition}"
VISIBILITY="${HORIZON_G54_VISIBILITY:-public}"

# Garante que git tenha nome/email configurados para commit local
if ! git config user.name >/dev/null 2>&1; then
    git config --global user.name "$GH_USER"
fi
if ! git config user.email >/dev/null 2>&1; then
    git config --global user.email "$GH_USER@users.noreply.github.com"
fi

# Inicializa repositorio git se necessario
if [ ! -d ".git" ]; then
    echo "== Inicializando repositorio Git local..."
    git init -b main
fi

git add -A
if ! git diff --cached --quiet; then
    git commit -m "Horizon G54 Edition (PowerVR + Dimensity 7020 build $(date -u +%Y%m%d-%H%M))" >/dev/null
fi

# Cria ou reutiliza repositorio no GitHub
if ! gh repo view "$REPO_NAME" >/dev/null 2>&1; then
    echo "== Criando repositorio $REPO_NAME ($VISIBILITY) no GitHub..."
    gh repo create "$REPO_NAME" "--$VISIBILITY" --description "Horizon G54 Edition — Minecraft Rust Edition otimizado para Moto G54 5G"
fi

REMOTE_URL="https://github.com/$REPO_NAME.git"
if git remote get-url origin >/dev/null 2>&1; then
    git remote set-url origin "$REMOTE_URL"
else
    git remote add origin "$REMOTE_URL"
fi

# Garante autenticacao HTTPS do git via gh
gh auth setup-git >/dev/null 2>&1 || true

echo "== Enviando codigo para $REPO_NAME (pode levar 1-3 min na primeira vez)..."
git push -u origin HEAD:main --force

echo "== Disparando workflow GitHub Actions (android-g54.yml, profile=$PROFILE)..."
sleep 4
gh workflow run android-g54.yml --repo "$REPO_NAME" -f "profile=$PROFILE" || true
sleep 6

RUN_ID=$(gh run list --repo "$REPO_NAME" --workflow android-g54.yml --limit 1 --json databaseId -q '.[0].databaseId')
if [ -z "$RUN_ID" ] || [ "$RUN_ID" = "null" ]; then
    echo "[ERRO] Nao foi possivel localizar a execucao do workflow. Verifique em:"
    echo "       https://github.com/$REPO_NAME/actions"
    exit 1
fi

echo "== Acompanhando compilacao na nuvem (Run #$RUN_ID)..."
echo "   Link: https://github.com/$REPO_NAME/actions/runs/$RUN_ID"
echo "   (Primeiro build Rust completo leva ~15-25 min; builds seguintes usam cache)"
if ! gh run watch "$RUN_ID" --repo "$REPO_NAME" --exit-status; then
    echo "[ERRO] A compilacao na nuvem falhou. Veja o log completo com:"
    echo "       gh run view $RUN_ID --repo $REPO_NAME --log-failed"
    exit 1
fi

TMP_OUT="$PROJECT_DIR/.apk-download"
rm -rf "$TMP_OUT"
mkdir -p "$TMP_OUT"

echo "== Baixando APK assinado do GitHub Actions..."
gh run download "$RUN_ID" --repo "$REPO_NAME" -n horizon-g54-edition-apk -D "$TMP_OUT"

DL_APK=$(find "$TMP_OUT" -name '*.apk' | head -n 1 || true)
if [ -z "$DL_APK" ] || [ ! -f "$DL_APK" ]; then
    echo "[ERRO] Artifact baixado mas nenhum .apk foi encontrado em $TMP_OUT."
    exit 1
fi

cp "$DL_APK" "$FINAL_APK"
rm -rf "$TMP_OUT"

if [ ! -s "$FINAL_APK" ]; then
    echo "[ERRO] O APK final esta vazio: $FINAL_APK"
    exit 1
fi

echo ""
echo "============================================================"
echo " [SUCESSO] HORIZON G54 EDITION COMPILADO E ASSINADO!"
echo " APK salvo em: $FINAL_APK"
ls -lh "$FINAL_APK"
echo "============================================================"
echo " Abra o gerenciador de arquivos na pasta Downloads e toque"
echo " em horizon-g54-edition.apk para instalar no seu Moto G54."
