#!/usr/bin/env bash
# maple_load_config.sh — carga uniforme de maple_config.json
#
# Uso (desde cualquier script del paquete):
#   source "$HERE/maple_load_config.sh"   # o la ruta donde esté
#
# Tras sourcer, quedan definidas:
#   MAPLE_CONFIG_FILE
#   CFG_*  (valores del JSON)
#   resolve_model_file <variant>  → imprime el nombre del .gguf
#   maple_apply_env_overrides     → aplica PORT/THREADS/... sobre CFG_*
#
# Prioridad: variables de entorno > maple_config.json > defaults internos.
#
# Requiere: python3

# Evitar doble carga
[[ -n "${_MAPLE_CONFIG_LOADED:-}" ]] && return 0
_MAPLE_CONFIG_LOADED=1

_maple_die() { echo "❌ $*" >&2; exit 1; }

# -----------------------------------------------------------------------
# Localizar maple_config.json
# -----------------------------------------------------------------------
_maple_find_config() {
  if [[ -n "${CONFIG:-}" && -f "$CONFIG" ]]; then
    echo "$CONFIG"
    return
  fi
  local candidates=()
  # 1) Junto al script que nos está sourcando (BASH_SOURCE[1] = caller)
  if [[ -n "${BASH_SOURCE[1]:-}" ]]; then
    local caller_dir
    caller_dir="$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)"
    candidates+=("$caller_dir/maple_config.json")
  fi
  # 2) Junto a este propio fichero
  local self_dir
  self_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  candidates+=("$self_dir/maple_config.json")
  # 3) $IA_DIR/scripts/
  local ia="${IA_DIR:-$HOME/IA}"
  candidates+=("$ia/scripts/maple_config.json")
  # 4) $HERE si el caller lo definió
  [[ -n "${HERE:-}" ]] && candidates+=("$HERE/maple_config.json")

  local c
  for c in "${candidates[@]}"; do
    if [[ -f "$c" ]]; then
      echo "$c"
      return
    fi
  done
  return 1
}

MAPLE_CONFIG_FILE="$(_maple_find_config)" || _maple_die \
  "No encuentro maple_config.json. Colócalo junto a los scripts o en \$IA_DIR/scripts/. También puedes fijar CONFIG=/ruta/maple_config.json"

# -----------------------------------------------------------------------
# Parsear JSON → CFG_*
# -----------------------------------------------------------------------
eval "$(python3 - "$MAPLE_CONFIG_FILE" <<'PY'
import json, sys, shlex

with open(sys.argv[1]) as f:
    c = json.load(f)

def out(name, value):
    if value is None:
        return
    if isinstance(value, bool):
        value = "true" if value else "false"
    print(f"{name}={shlex.quote(str(value))}")

model = c.get("model", {})
server = c.get("server", {})
runtime = c.get("runtime", {})
sampling = c.get("sampling", {})
paths = c.get("paths", {})

out("CFG_ALIAS", model.get("alias", "maple-preview"))
out("CFG_VARIANT", model.get("variant", "tq2"))
out("CFG_REPO", model.get("repo", "deepgrove/maple-preview-GGUF"))
out("CFG_DOWNLOAD_BASE", model.get("download_base_url",
    "https://huggingface.co/deepgrove/maple-preview-GGUF/resolve/main"))

variants = model.get("variants", {})
# mapa: "tq2:file:min_bytes tq1:file:min_bytes ..."
pairs = []
for k, v in variants.items():
    pairs.append(f"{k}:{v.get('file', '')}:{v.get('min_bytes', 0)}")
out("CFG_VARIANT_MAP", " ".join(pairs))
out("CFG_VARIANT_KEYS", " ".join(variants.keys()))

out("CFG_HOST", server.get("host", "127.0.0.1"))
out("CFG_PORT", server.get("port", 10000))
out("CFG_NP", server.get("parallel_slots", 1))
out("CFG_JINJA", server.get("jinja", True))
out("CFG_CACHE_REUSE", server.get("cache_reuse"))
out("CFG_REASONING_FORMAT", server.get("reasoning_format"))

out("CFG_THREADS", runtime.get("threads", 4))
out("CFG_CTX", runtime.get("context_size", 32768))
out("CFG_MAXTOK", runtime.get("max_tokens", 8192))
out("CFG_DEVICE", runtime.get("device", "cpu"))
out("CFG_NGL", runtime.get("ngl", 99))
out("CFG_N_CPU_MOE", runtime.get("n_cpu_moe"))

out("CFG_TEMP", sampling.get("temperature", 0.6))
out("CFG_TOP_P", sampling.get("top_p", 0.95))
out("CFG_TOP_K", sampling.get("top_k"))
out("CFG_MIN_P", sampling.get("min_p"))

out("CFG_MODEL_DIR_REL", paths.get("model_dir_relative", "Modelos/maple"))
out("CFG_BIN_REL", paths.get("bin_relative", "llama.cpp/build/bin/llama-server"))
out("CFG_CLI_BIN_REL", paths.get("cli_bin_relative", "llama.cpp/build/bin/llama-cli"))
PY
)"

# -----------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------

# resolve_model_file <variant>  → imprime "filename min_bytes"
resolve_model_file() {
  local want="$1" pair key val rest file minb
  for pair in $CFG_VARIANT_MAP; do
    key="${pair%%:*}"
    rest="${pair#*:}"
    file="${rest%%:*}"
    minb="${rest#*:}"
    if [[ "$key" == "$want" ]]; then
      echo "$file $minb"
      return 0
    fi
  done
  return 1
}

# Lista de variantes válidas (para mensajes de error)
maple_variant_list() {
  echo "$CFG_VARIANT_KEYS"
}

# Aplica overrides de entorno sobre variables de trabajo.
# Tras llamarla quedan: PORT THREADS CTX MAXTOK VARIANT TEMP TOP_P TOP_K MIN_P
#                        REASONING_FORMAT HOST ALIAS NP DEVICE NGL N_CPU_MOE
maple_apply_env_overrides() {
  PORT="${PORT:-$CFG_PORT}"
  THREADS="${THREADS:-$CFG_THREADS}"
  CTX="${CTX:-$CFG_CTX}"
  MAXTOK="${MAXTOK:-$CFG_MAXTOK}"
  VARIANT="${VARIANT:-$CFG_VARIANT}"
  TEMP="${TEMP:-$CFG_TEMP}"
  TOP_P="${TOP_P:-$CFG_TOP_P}"
  TOP_K="${TOP_K:-${CFG_TOP_K:-}}"
  MIN_P="${MIN_P:-${CFG_MIN_P:-}}"
  REASONING_FORMAT="${REASONING_FORMAT:-${CFG_REASONING_FORMAT:-}}"
  HOST="${HOST:-$CFG_HOST}"
  ALIAS="${ALIAS:-$CFG_ALIAS}"
  NP="${NP:-$CFG_NP}"
  DEVICE="${DEVICE:-$CFG_DEVICE}"
  NGL="${NGL:-$CFG_NGL}"
  N_CPU_MOE="${N_CPU_MOE:-${CFG_N_CPU_MOE:-}}"
}

# Rutas derivadas (requiere IA_DIR)
maple_paths() {
  local ia="${IA_DIR:-$HOME/IA}"
  MAPLE_BIN="$ia/$CFG_BIN_REL"
  MAPLE_CLI_BIN="$ia/$CFG_CLI_BIN_REL"
  MAPLE_MODEL_DIR="$ia/$CFG_MODEL_DIR_REL"
}

# Comprueba que una variante existe; si no, sale con error
maple_require_variant() {
  local v="$1"
  if ! resolve_model_file "$v" >/dev/null; then
    _maple_die "VARIANT='$v' no válida. Opciones: $(maple_variant_list)"
  fi
}
