#!/usr/bin/env bash
# ============================================================================
# Horizon G54 Edition — Benchmark A/B e Monitoramento no Moto G54 5G
# ============================================================================
# Compara sessoes gravadas no aparelho fisico:
#   - Baseline (Preset "Baseline" nas Settings -> PowerVR opt OFF)
#   - Otimizado (Preset "Balanced" ou "120Hz" -> PowerVR opt ON)
#
# Coleta logs do Horizon, RSS de memoria, status termico e tempos de carregamento
# de chunks/frames quando executado via ADB ou Termux.
# ============================================================================
set -euo pipefail

MODE="${1:-help}"
OUT_DIR="${2:-/storage/emulated/0/Download/horizon-g54-bench}"
PKG="com.lukagejak.horizon"

usage() {
    cat <<'EOF'
Uso:
  bash tools/g54_benchmark.sh monitor <nome_da_rodada> [segundos]
      Coleta RSS (RAM), logcat do Horizon e temperatura durante uma sessao real.
      Exemplo:
        bash tools/g54_benchmark.sh monitor baseline 120
        bash tools/g54_benchmark.sh monitor g54_otimizado 120

  bash tools/g54_benchmark.sh compare <pasta_baseline> <pasta_otimizado>
      Compara duas rodadas gravadas e exibe tabela de FPS, memoria e estabilidade.
EOF
}

if [ "$MODE" = "monitor" ]; then
    LABEL="${2:-rodada}"
    DURATION="${3:-120}"
    RUN_DIR="/storage/emulated/0/Download/horizon-g54-bench/${LABEL}-$(date +%Y%m%d-%H%M%S)"
    [ -d "/storage/emulated/0/Download" ] || RUN_DIR="./horizon-g54-bench/${LABEL}-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$RUN_DIR"

    echo "== Monitorando Horizon G54 ($LABEL) por ${DURATION}s..."
    echo "   Pasta de saida: $RUN_DIR"
    echo "   Abra o jogo, entre no mundo de teste e mantenha o mesmo percurso."

    LOG_FILE="$RUN_DIR/horizon-logcat.txt"
    MEM_CSV="$RUN_DIR/memory_thermal.csv"
    echo "timestamp_s,rss_mb,thermal_temp_c" > "$MEM_CSV"

    LOGCAT_PID=""
    if command -v logcat >/dev/null 2>&1; then
        logcat -c 2>/dev/null || true
        logcat -v time -s Horizon:I > "$LOG_FILE" 2>/dev/null &
        LOGCAT_PID=$!
    fi

    START=$(date +%s)
    while true; do
        NOW=$(date +%s)
        ELAPSED=$((NOW - START))
        [ "$ELAPSED" -ge "$DURATION" ] && break

        RSS_MB="0"
        PID=$(pidof "$PKG" 2>/dev/null | awk '{print $1}' || true)
        if [ -n "$PID" ] && [ -r "/proc/$PID/status" ]; then
            RSS_KB=$(awk '/VmRSS:/ {print $2}' "/proc/$PID/status" 2>/dev/null || echo 0)
            RSS_MB=$(awk -v k="$RSS_KB" 'BEGIN {printf "%.1f", k/1024.0}')
        fi

        TEMP_C="N/A"
        for z in /sys/class/thermal/thermal_zone*/temp; do
            if [ -r "$z" ]; then
                RAW=$(cat "$z" 2>/dev/null || true)
                if [ -n "$RAW" ] && [ "$RAW" -gt 10000 ] 2>/dev/null; then
                    TEMP_C=$(awk -v t="$RAW" 'BEGIN {printf "%.1f", t/1000.0}')
                    break
                fi
            fi
        done

        echo "${ELAPSED},${RSS_MB},${TEMP_C}" >> "$MEM_CSV"
        printf "  [%3ds/%3ds] RAM RSS: %6s MiB | Temp: %s C" "$ELAPSED" "$DURATION" "$RSS_MB" "$TEMP_C"
        sleep 2
    done
    echo ""

    [ -n "$LOGCAT_PID" ] && kill "$LOGCAT_PID" 2>/dev/null || true

    # Copia latest.log do jogo se acessivel
    GAME_LOG="/storage/emulated/0/Android/data/${PKG}/files/horizon/logs/latest.log"
    [ -r "$GAME_LOG" ] && cp "$GAME_LOG" "$RUN_DIR/latest.log"

    echo "[OK] Coleta finalizada em: $RUN_DIR"
    echo "     Anote tambem os valores finais do HUD (FPS, 1% low, frame ms, hit/stutters, ram)."
elif [ "$MODE" = "compare" ]; then
    DIR_A="${2:-}"
    DIR_B="${3:-}"
    if [ ! -d "$DIR_A" ] || [ ! -d "$DIR_B" ]; then
        echo "[ERRO] Informe duas pastas validas criadas pelo modo 'monitor'."
        usage
        exit 1
    fi
    python3 - "$DIR_A" "$DIR_B" <<'PY'
import csv, os, sys

def summarize(folder):
    csv_path = os.path.join(folder, "memory_thermal.csv")
    rss, temps = [], []
    if os.path.exists(csv_path):
        with open(csv_path) as f:
            for row in csv.DictReader(f):
                v = float(row["rss_mb"])
                if v > 0:
                    rss.append(v)
                if row["thermal_temp_c"] != "N/A":
                    try:
                        temps.append(float(row["thermal_temp_c"]))
                    except ValueError:
                        pass
    return {
        "samples": len(rss),
        "rss_avg": sum(rss)/len(rss) if rss else 0.0,
        "rss_peak": max(rss) if rss else 0.0,
        "temp_max": max(temps) if temps else 0.0,
    }

a, b = summarize(sys.argv[1]), summarize(sys.argv[2])
print(f"{'Metrica':<24} | {'Baseline':>12} | {'G54 Otimizado':>14}")
print("-" * 58)
print(f"{'Amostras RAM':<24} | {a['samples']:>12d} | {b['samples']:>14d}")
print(f"{'RAM RSS media (MiB)':<24} | {a['rss_avg']:>12.1f} | {b['rss_avg']:>14.1f}")
print(f"{'RAM RSS pico (MiB)':<24} | {a['rss_peak']:>12.1f} | {b['rss_peak']:>14.1f}")
print(f"{'Temp max sensor (C)':<24} | {a['temp_max']:>12.1f} | {b['temp_max']:>14.1f}")
PY
else
    usage
fi
