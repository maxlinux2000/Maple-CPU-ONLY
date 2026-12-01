#!/usr/bin/env bash
# 3 - Servidor OpenAI-compatible con Ternary-Nemotron-3.5-Lightning-30B-A3B-GGUF
# Endpoint:  http://127.0.0.1:9999/v1    Modelo: nemotron-ternary
#
# Recomendaciones de los desarrolladores (NVIDIA) para Nemotron 3.5 Lightning:
#   - Temperatura: 1.0 (recomendada por defecto para razonamiento y flujos agénticos) o 0.6 (modo thinking estricto).
#   - Top_P: 0.95
#   - Contexto: Arquitectura híbrida Mamba-2 altamente eficiente en memoria RAM/KV caché.
#
# Variables opcionales:
#   PORT=9999  THREADS=4  CTX=32768  MAXTOK=8192  TEMP=1.0  TOP_P=0.95
set -euo pipefail


REASONING_FORMAT=auto # none|auto|deepseek   (por defecto: el del servidor)


INSTALL_DIR="${INSTALL_DIR:-$HOME/maple}"
BIN="$INSTALL_DIR/llama.cpp/build/bin/llama-server"
PORT="${PORT:-9999}"
THREADS="${THREADS:-4}"        # Ajustado para CPU-only (evita saturar el bus de memoria)
CTX="${CTX:-32768}"            # KV caché eficiente gracias a Mamba-2
MAXTOK="${MAXTOK:-8192}"       # Tope por respuesta
TEMP="${TEMP:-0.2}"            # Recomendación oficial NVIDIA: 1.0 (o 0.6 para thinking)
TOP_P="${TOP_P:-0.95}"

MODEL="$INSTALL_DIR/models/Ternary-Nemotron-3.5-Lightning-30B-A3B-GGUF.gguf"

[[ -x "$BIN" ]]   || { echo "No encuentro $BIN" >&2; exit 1; }
[[ -s "$MODEL" ]] || { echo "No encuentro $MODEL en la ruta ~/maple/models/" >&2; exit 1; }

HELP="$("$BIN" --help 2>&1 || true)"
has_flag() { grep -qF -- "$1" <<<"$HELP"; }

# Muestreo con los parámetros recomendados por NVIDIA
ARGS=(-m "$MODEL" -t "$THREADS" -c "$CTX" --host 127.0.0.1 --port "$PORT"
      --alias nemotron-ternary
      -np 1
      -n "$MAXTOK"
      --temp "$TEMP" --top-p "$TOP_P")

# Necesario para la plantilla de chat avanzada y manejo de razonamiento
has_flag "--jinja" && ARGS+=(--jinja)

# Reutiliza la caché del prompt entre turnos
has_flag "--cache-reuse" && ARGS+=(--cache-reuse 256)


if [[ -n "${REASONING_FORMAT:-}" ]]; then
  has_flag "--reasoning-format" && ARGS+=(--reasoning-format "$REASONING_FORMAT")
fi



# Comprobar que el puerto 9999 está libre
if command -v ss >/dev/null && ss -ltnH "sport = :$PORT" | grep -q .; then
  echo "El puerto $PORT ya está en uso:" >&2
  ss -ltnp "sport = :$PORT" >&2 || true
  echo "¿Sigue en marcha otro servidor? Páralo, o usa otro puerto: PORT=9998 $0" >&2
  exit 1
fi

echo "Servidor en http://127.0.0.1:$PORT/v1  (modelo: nemotron-ternary)"
echo "Parámetros aplicados -> Temperatura: $TEMP | Top-P: $TOP_P | Contexto: $CTX | Hilos: $THREADS"
exec "$BIN" "${ARGS[@]}" "$@"

