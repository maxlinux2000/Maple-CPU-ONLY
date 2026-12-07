#!/usr/bin/env bash
# 2 - Descarga Maple-Preview (GGUF) según maple_config.json
#
# Lee variant, repo, nombres de fichero y tamaños mínimos del JSON.
# Variables opcionales (tienen prioridad sobre el JSON):
#   IA_DIR  VARIANT  CONFIG  LEGACY_MODEL_DIR
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IA_DIR="${IA_DIR:-$HOME/IA}"

# shellcheck source=maple_load_config.sh
source "$HERE/maple_load_config.sh"

maple_apply_env_overrides
maple_paths

maple_require_variant "$VARIANT"
read -r FILE MIN_BYTES < <(resolve_model_file "$VARIANT")

MODEL_DIR="$MAPLE_MODEL_DIR"
REPO="$CFG_REPO"
BASE_URL="$CFG_DOWNLOAD_BASE"
DEST="$MODEL_DIR/$FILE"
URL="${BASE_URL}/${FILE}"

mkdir -p "$MODEL_DIR"

valid() {
  # tamaño mínimo y cabecera GGUF
  [[ -s "$1" ]] && (( $(stat -c %s "$1") >= MIN_BYTES )) && [[ "$(head -c 4 "$1")" == "GGUF" ]]
}

# Instalación antigua: copiar en vez de re-descargar
LEGACY="${LEGACY_MODEL_DIR:-$HOME/maple/models}/$FILE"
if ! valid "$DEST" && [[ -f "$LEGACY" ]] && valid "$LEGACY"; then
  echo "==> Encontrado en una instalación anterior: $LEGACY"
  echo "    Copiándolo a $DEST (el original no se borra)..."
  cp --sparse=auto "$LEGACY" "$DEST.part" && mv "$DEST.part" "$DEST"
fi

if valid "$DEST"; then
  echo "Ya está descargado y parece válido: $DEST ($(du -h "$DEST" | cut -f1))"
  echo "  (variant=$VARIANT  config=$MAPLE_CONFIG_FILE)"
  exit 0
fi

echo "==> Descargando $FILE (variant=$VARIANT, reanudable si se corta)..."
echo "    URL: $URL"
echo "    Config: $MAPLE_CONFIG_FILE"
curl -L --fail -C - --progress-bar -o "$DEST" "$URL" || {
  echo >&2
  echo "Falló la descarga. Comprueba el nombre del fichero en:" >&2
  echo "  https://huggingface.co/$REPO/tree/main" >&2
  exit 1
}

valid "$DEST" || {
  echo "El fichero descargado no es válido (tamaño o cabecera GGUF). Bórralo y reintenta." >&2
  exit 1
}
echo "==> Listo: $DEST ($(du -h "$DEST" | cut -f1))"
echo "Siguiente paso: ./3_server_maple.sh"
