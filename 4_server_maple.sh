#!/usr/bin/env bash
# 4 - Servidor OpenAI-compatible con Maple-Preview (variante avanzada).
# Soporta CPU/GPU según engine.env y maple_config.json.
#
# Toda la configuración vive en maple_config.json.
# Variables de entorno tienen prioridad.
#
# Variables opcionales:
#   PORT THREADS CTX MAXTOK VARIANT TEMP TOP_P TOP_K MIN_P
#   DEVICE=cpu|gpu  NGL  N_CPU_MOE  REASONING_FORMAT
#   IA_DIR CONFIG
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IA_DIR="${IA_DIR:-$HOME/IA}"

# shellcheck source=maple_load_config.sh
source "$HERE/maple_load_config.sh"

maple_apply_env_overrides
maple_paths

maple_require_variant "$VARIANT"
read -r FILE _min < <(resolve_model_file "$VARIANT")
MODEL="$MAPLE_MODEL_DIR/$FILE"
BIN="$MAPLE_BIN"

[[ -x "$BIN" ]]   || { echo "No encuentro $BIN (ejecuta 1_install_maple_engine.sh)" >&2; exit 1; }
[[ -s "$MODEL" ]] || { echo "No encuentro $MODEL (ejecuta 2_download_maple.sh)" >&2; exit 1; }

# Qué se compiló y dónde ejecutar (engine.env lo escribe el script 1)
BACKEND="cpu"
PLACEMENT="cpu"
if [[ -f "$IA_DIR/engine.env" ]]; then
  # shellcheck disable=SC1091
  source "$IA_DIR/engine.env"
fi
DEVICE="${DEVICE:-$PLACEMENT}"
case "$DEVICE" in cpu|gpu) ;; *) echo "DEVICE debe ser cpu o gpu" >&2; exit 1 ;; esac
if [[ "$DEVICE" == "gpu" && "${BACKEND:-cpu}" != "vulkan" ]]; then
  echo "AVISO: este motor se compiló sin soporte de GPU; se usa la CPU." >&2
  DEVICE="cpu"
fi

HELP="$("$BIN" --help 2>&1 || true)"
has_flag() { grep -qF -- "$1" <<<"$HELP"; }

ARGS=(-m "$MODEL" -t "$THREADS" -c "$CTX" --host "$HOST" --port "$PORT"
      --alias "$ALIAS"
      -np "$NP"
      -n "$MAXTOK"
      --temp "$TEMP" --top-p "$TOP_P")

[[ -n "${TOP_K:-}" && "$TOP_K" != "null" ]] && ARGS+=(--top-k "$TOP_K")
[[ -n "${MIN_P:-}" && "$MIN_P" != "null" ]] && ARGS+=(--min-p "$MIN_P")

if [[ "${CFG_JINJA:-true}" == "true" ]] && has_flag "--jinja"; then
  ARGS+=(--jinja)
fi

# Reparto CPU/GPU
if [[ "$DEVICE" == "gpu" ]]; then
  ARGS+=(-ngl "${NGL:-99}")
  if [[ -n "${N_CPU_MOE:-}" && "$N_CPU_MOE" != "null" ]]; then
    if has_flag "--n-cpu-moe"; then
      ARGS+=(--n-cpu-moe "$N_CPU_MOE")
    else
      echo "AVISO: este llama-server no admite --n-cpu-moe; se ignora N_CPU_MOE." >&2
    fi
  fi
elif [[ "${BACKEND:-cpu}" == "vulkan" ]]; then
  ARGS+=(-dev none -ngl 0)
fi

# Nota: no se pasa --cache-reuse por defecto en esta variante (SWA).
# Si lo quieres, pon cache_reuse en el JSON y descomenta, o usa 3_server_maple.sh.

if [[ -n "${REASONING_FORMAT:-}" && "$REASONING_FORMAT" != "null" ]]; then
  has_flag "--reasoning-format" && ARGS+=(--reasoning-format "$REASONING_FORMAT")
fi

if command -v ss >/dev/null && ss -ltnH "sport = :$PORT" | grep -q .; then
  echo "El puerto $PORT ya está en uso:" >&2
  ss -ltnp "sport = :$PORT" >&2 || true
  echo "Usa otro puerto:  PORT=8085 $0" >&2
  exit 1
fi

echo "Servidor en http://${HOST}:${PORT}/v1  (modelo: $ALIAS)"
echo "Config: $MAPLE_CONFIG_FILE"
echo "Motor: ${BACKEND:-cpu} | ejecución: $DEVICE | temp=$TEMP top-p=$TOP_P | hilos=$THREADS | contexto=$CTX"
echo "También tiene web propia en http://${HOST}:${PORT}"
exec "$BIN" "${ARGS[@]}" "$@"
