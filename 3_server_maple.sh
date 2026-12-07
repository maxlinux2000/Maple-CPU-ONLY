#!/usr/bin/env bash
# 3 - Servidor OpenAI-compatible con Maple-Preview (para Page Assist u otros clientes).
# Endpoint:  http://127.0.0.1:<port>/v1    Modelo: maple-preview
#
# Toda la configuración vive en maple_config.json (cargada por maple_load_config.sh).
# Variables de entorno tienen prioridad sobre el JSON.
#
# NOTA: Maple SIEMPRE razona (su plantilla no tiene interruptor de "thinking").
#
# Variables opcionales:
#   PORT  THREADS  CTX  MAXTOK  VARIANT  TEMP  TOP_P  TOP_K  MIN_P
#   REASONING_FORMAT=none|auto|deepseek
#   IA_DIR  CONFIG
# Argumentos extra se pasan tal cual a llama-server.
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

[[ -x "$BIN" ]]   || { echo "No encuentro $BIN" >&2; exit 1; }
[[ -s "$MODEL" ]] || { echo "No encuentro $MODEL (ejecuta 2_download_maple.sh)" >&2; exit 1; }

HELP="$("$BIN" --help 2>&1 || true)"
has_flag() { grep -qF -- "$1" <<<"$HELP"; }

# -----------------------------------------------------------------------
# Argumentos de llama-server
# -----------------------------------------------------------------------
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

if [[ -n "${CFG_CACHE_REUSE:-}" && "$CFG_CACHE_REUSE" != "null" ]] && has_flag "--cache-reuse"; then
  ARGS+=(--cache-reuse "$CFG_CACHE_REUSE")
fi

if [[ -n "${REASONING_FORMAT:-}" && "$REASONING_FORMAT" != "null" ]]; then
  has_flag "--reasoning-format" && ARGS+=(--reasoning-format "$REASONING_FORMAT")
fi

# Puerto libre
if command -v ss >/dev/null && ss -ltnH "sport = :$PORT" | grep -q .; then
  echo "El puerto $PORT ya está en uso:" >&2
  ss -ltnp "sport = :$PORT" >&2 || true
  echo "¿Sigue en marcha el servidor de maple? Páralo, o usa otro puerto:  PORT=10010 $0" >&2
  exit 1
fi

echo "Servidor en http://${HOST}:${PORT}/v1  (modelo: $ALIAS)"
echo "Config: $MAPLE_CONFIG_FILE"
echo "  variant=$VARIANT  temp=$TEMP  top_p=$TOP_P  threads=$THREADS  ctx=$CTX  max_tokens=$MAXTOK"
echo "También tiene web propia en http://${HOST}:${PORT}"
exec "$BIN" "${ARGS[@]}" "$@"
