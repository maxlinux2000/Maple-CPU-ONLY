#!/usr/bin/env bash
# 4 - Chat interactivo con Maple-Preview (llama-cli).
#
# Lee configuración de maple_config.json.
# Variables opcionales: THREADS CTX MAXTOK VARIANT TEMP TOP_P TOP_K IA_DIR CONFIG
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
BIN="$MAPLE_CLI_BIN"

[[ -x "$BIN" ]]   || { echo "No encuentro $BIN (ejecuta 1_install_maple_engine.sh primero)" >&2; exit 1; }
[[ -s "$MODEL" ]] || { echo "No encuentro $MODEL (ejecuta 2_download_maple.sh primero)" >&2; exit 1; }

HELP="$("$BIN" --help 2>&1 || true)"
has_flag() { grep -qF -- "$1" <<<"$HELP"; }

ARGS=(-m "$MODEL" -t "$THREADS" -c "$CTX"
      -n "$MAXTOK"
      --temp "$TEMP" --top-p "$TOP_P")

[[ -n "${TOP_K:-}" && "$TOP_K" != "null" ]] && ARGS+=(--top-k "$TOP_K")
[[ -n "${MIN_P:-}" && "$MIN_P" != "null" ]] && ARGS+=(--min-p "$MIN_P")

has_flag "--jinja" && ARGS+=(--jinja)
has_flag "-cnv" && ARGS+=(-cnv)

echo "==> Maple-Preview (modo interactivo)"
echo "    Config: $MAPLE_CONFIG_FILE"
echo "    variant=$VARIANT  temp=$TEMP  threads=$THREADS  ctx=$CTX"
echo "Escribe tu mensaje y Enter. Para salir: exit o Ctrl+C."
echo "------------------------------------------------------------------"
exec "$BIN" "${ARGS[@]}" "$@"
