#!/usr/bin/env bash
# 10 - Descarga la versión más reciente de Wikipedia sin imágenes (nopic)
# para Kiwix / Maple local usando wget.
#
# Pregunta al usuario qué versión quiere (mini: *_all_mini_, o maxi: *_all_nopic_)
# y comprueba antes de descargar que hay espacio suficiente en disco.
#
# Uso:
#   ./10_wikipedia.sh                  # inglés (por defecto)
#   WIKI_LANG=es ./10_wikipedia.sh     # español
#   RATE_LIMIT=5M ./10_wikipedia.sh    # limitar velocidad (vacío = máximo)
set -euo pipefail

INSTALL_DIR="${INSTALL_DIR:-$HOME/maple}"
WIKI_DIR="$INSTALL_DIR/wikipedia"
WIKI_LANG="${WIKI_LANG:-en}"
RATE_LIMIT="${RATE_LIMIT:-}"
BASE_URL="https://dumps.wikimedia.org/other/kiwix/zim/wikipedia/"

for cmd in curl wget awk; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "❌ Falta el comando '$cmd'." >&2; exit 1; }
done

echo "==> Preparando el directorio en $WIKI_DIR..."
mkdir -p "$WIKI_DIR"

echo "==> Obteniendo el listado de $BASE_URL ..."
LISTING=$(curl -fsSL "$BASE_URL") || {
  echo "❌ Error: no se pudo descargar el listado de $BASE_URL." >&2
  exit 1
}

# Busca en el listado (ya descargado una sola vez) el archivo más reciente
find_latest() {
  printf '%s\n' "$LISTING" | grep -oE "$1" | sort -uV | tail -n 1 || true
}

# ---------- Selección de versión: mini o maxi ----------

MINI_PATTERN="wikipedia_${WIKI_LANG}_all_mini_[0-9]{4}-[0-9]{2}\\.zim"
# La "maxi" es la completa sin imágenes: <lang>_all_nopic
MAXI_PATTERN="wikipedia_${WIKI_LANG}_all_nopic_[0-9]{4}-[0-9]{2}\\.zim"

echo "==> Buscando las versiones 'mini' y 'maxi' (nopic) para '${WIKI_LANG}'..."
MINI_ZIM=$(find_latest "$MINI_PATTERN")
MAXI_ZIM=$(find_latest "$MAXI_PATTERN")

if [ -z "$MINI_ZIM" ] && [ -z "$MAXI_ZIM" ]; then
  echo "❌ Error: no se pudo localizar un ZIM mini/maxi para '${WIKI_LANG}' en $BASE_URL." >&2
  exit 1
fi

echo ""
echo "¿Qué versión de Wikipedia quieres descargar?"
[ -n "$MINI_ZIM" ] && echo "  1) mini  -> $MINI_ZIM"
[ -n "$MAXI_ZIM" ] && echo "  2) maxi  -> $MAXI_ZIM"
if [ -z "$MINI_ZIM" ]; then
  echo "    (la versión mini no está disponible para '${WIKI_LANG}')"
  CHOICE=2
elif [ -z "$MAXI_ZIM" ]; then
  echo "    (la versión maxi no está disponible para '${WIKI_LANG}')"
  CHOICE=1
else
  read -r -p "Elige 1 (mini) o 2 (maxi): " CHOICE
  while [ "$CHOICE" != "1" ] && [ "$CHOICE" != "2" ]; do
    read -r -p "Respuesta no válida. Elige 1 (mini) o 2 (maxi): " CHOICE
  done
fi

if [ "$CHOICE" = "1" ]; then
  LATEST_ZIM="$MINI_ZIM"
else
  LATEST_ZIM="$MAXI_ZIM"
fi

echo "✅ Archivo ZIM seleccionado: $LATEST_ZIM"

DEST_FILE="$WIKI_DIR/$LATEST_ZIM"
PART_FILE="$DEST_FILE.part"
DOWNLOAD_URL="$BASE_URL$LATEST_ZIM"

# La URL siempre se muestra en pantalla, aunque no se llegue a descargar
echo ""
echo "🔗 URL de descarga:"
echo "    $DOWNLOAD_URL"
echo ""

if [ -f "$DEST_FILE" ]; then
  echo "✅ El archivo ya existe en: $DEST_FILE"
  exit 0
fi

# Tamaño real (si el servidor lo da)
SIZE=$(curl -fsIL "$DOWNLOAD_URL" | awk 'tolower($1)=="content-length:"{s=$2} END{print s+0}' || true)

if [ "${SIZE:-0}" -gt 0 ]; then
  echo "    Tamaño: $(( SIZE / 1024 / 1024 )) MiB"

  # ---------- Comprobación de espacio en disco ----------
  FREE=$(df -PB1 "$WIKI_DIR" | awk 'NR==2{print $4}')
  MARGIN=$(( SIZE / 10 ))   # 10% de margen extra por seguridad
  NEEDED=$(( SIZE + MARGIN ))

  echo "    Espacio libre en $WIKI_DIR: $(( FREE / 1024 / 1024 )) MiB (necesarios: $(( NEEDED / 1024 / 1024 )) MiB)"

  if [ "$FREE" -lt "$NEEDED" ]; then
    echo "❌ Error: no hay espacio suficiente en disco para descargar '$LATEST_ZIM'." >&2
    echo "   Libera espacio o elige otra versión (p. ej. la mini)." >&2
    exit 1
  fi
  echo "✅ Hay espacio suficiente en disco."
else
  echo "⚠️  No se pudo obtener el tamaño del archivo; se omite la comprobación de espacio." >&2
fi

echo ""
echo "==> Descargando $LATEST_ZIM con wget..."
echo "    URL: $DOWNLOAD_URL"

WGET_ARGS=(-c --progress=bar:force -O "$PART_FILE")
if [ -n "$RATE_LIMIT" ]; then
  echo "==> Aplicando límite de velocidad: $RATE_LIMIT"
  WGET_ARGS+=(--limit-rate="$RATE_LIMIT")
else
  echo "==> Descargando a máxima velocidad..."
fi

wget "${WGET_ARGS[@]}" "$DOWNLOAD_URL"

# Solo renombramos al terminar bien: así un corte no deja un ZIM "falso" completo
mv "$PART_FILE" "$DEST_FILE"

echo ""
echo "🎉 ¡Descarga completada!"
echo "📁 Guardado en: $DEST_FILE"
echo "🔗 URL: $DOWNLOAD_URL"

