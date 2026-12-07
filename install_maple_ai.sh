#!/usr/bin/env bash
# =============================================================================
#  install_maple_ai.sh  —  Instalador SOLO del motor de IA local (Maple-Preview)
#
#  Instala y configura:
#    1. llama.cpp (solo CPU) compilado desde código fuente
#    2. Modelo Maple-Preview (GGUF)
#    3. Servicio systemd "maple-server" (OpenAI-compatible API)
#
#  NO instala ningún servidor MCP (calculadora, Wikipedia, man).
#  Esos van en instaladores separados.
#
#  Uso:
#    ./install_maple_ai.sh                  # instalación completa
#    ./install_maple_ai.sh --no-services    # no crea servicio systemd (lanza a mano)
#    ./install_maple_ai.sh --no-downloads   # no descarga el modelo (ya lo tienes)
#    ./install_maple_ai.sh -y               # sin preguntar
#    ./install_maple_ai.sh --dry-run        # solo muestra el plan
#    ./install_maple_ai.sh --status         # estado del servicio y puerto
#    ./install_maple_ai.sh --uninstall      # para y elimina el servicio (conserva datos)
#    ./install_maple_ai.sh --uninstall --purge  # además borra llama.cpp y el modelo
#
#  Variables opcionales:
#    IA_DIR=~/IA              carpeta base (también --ia-dir RUTA)
#    MAPLE_PORT=10000
#    ENGINE=upstream|deepgrove
#    LLAMA_REF=<sha|tag|branch>
#    VARIANT=tq2|tq1|tq2_f16|tq1_f16
#    THREADS=4  CTX=32768  MAXTOK=8192  REASONING_FORMAT=...
#
#  Ejecútalo como usuario normal; pide sudo cuando hace falta.
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
die() { echo "❌ $*" >&2; exit 1; }

MAPLE_PORT="${MAPLE_PORT:-10000}"
IA_DIR="${IA_DIR:-$HOME/IA}"
RUN_USER="${USER:-$(id -un)}"

MODE=install
ASSUME_YES=0
SERVICES=1
DOWNLOADS=1
DRY=0
PURGE=0

usage() {
  sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ia-dir|--install-dir) IA_DIR="${2:?Falta la carpeta}"; shift 2 ;;
    --no-services)  SERVICES=0; shift ;;
    --no-downloads) DOWNLOADS=0; shift ;;
    -y|--yes)       ASSUME_YES=1; shift ;;
    -n|--dry-run)   DRY=1; shift ;;
    --uninstall)    MODE=uninstall; shift ;;
    --purge)        PURGE=1; shift ;;
    --status)       MODE=status; shift ;;
    -h|--help)      usage; exit 0 ;;
    *) die "Opción desconocida: $1 (usa --help)" ;;
  esac
done

IA_DIR="$(realpath -m "$IA_DIR")"
LLAMA_DIR="$IA_DIR/llama.cpp"
MAPLE_DIR="$IA_DIR/Modelos/maple"
SCRIPTS_DIR="$IA_DIR/scripts"
export IA_DIR

# ---------------------------------------------------------------- utilidades
confirm() {
  [[ $ASSUME_YES == 1 ]] && return 0
  [[ -t 0 ]] || die "No hay terminal para preguntar; usa --yes."
  local a; read -r -p "$1 [s/N] " a
  [[ "$a" =~ ^[sSyY] ]]
}

port_in_use() { command -v ss >/dev/null 2>&1 && ss -ltnH "sport = :$1" | grep -q .; }
check_port_free() {
  if port_in_use "$1"; then
    echo "❌ El puerto $1 ($2) ya está en uso:" >&2
    ss -ltnp "sport = :$1" >&2 || true
    return 1
  fi
}
wait_up() {
  local i code
  for ((i = 0; i < $3; i++)); do
    if [[ "$2" == any ]]; then
      code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 2 "$1" || true)
      [[ "$code" != 000 ]] && return 0
    else
      curl -fs -o /dev/null --max-time 2 "$1" && return 0
    fi
    sleep 1
  done
  return 1
}

# ---------------------------------------------------------------- estado / desinstalación
do_status() {
  printf '%-22s %-10s %s\n' SERVICIO ESTADO PUERTO
  local st
  st=$(systemctl is-active maple-server.service 2>/dev/null || true)
  printf '%-22s %-10s %s\n' "maple-server.service" "${st:-desconocido}" "$MAPLE_PORT"
  if [[ -d "$LLAMA_DIR" ]]; then
    echo "llama.cpp:  $LLAMA_DIR"
  else
    echo "llama.cpp:  (no instalado)"
  fi
  if [[ -d "$MAPLE_DIR" ]]; then
    echo "Modelo:     $MAPLE_DIR"
    ls -lh "$MAPLE_DIR"/*.gguf 2>/dev/null | awk '{print "  " $9 " (" $5 ")"}' || true
  else
    echo "Modelo:     (no descargado)"
  fi
}

do_uninstall() {
  command -v systemctl >/dev/null 2>&1 || die "Sin systemd no hay servicios que quitar."
  echo "Se parará, deshabilitará y eliminará: maple-server.service"
  confirm "¿Continuar?" || exit 0
  sudo -v
  sudo systemctl disable --now maple-server.service 2>/dev/null || true
  sudo rm -f /etc/systemd/system/maple-server.service
  sudo systemctl daemon-reload
  echo "✅ Servicio eliminado."

  if [[ $PURGE == 1 ]]; then
    [[ -n "$IA_DIR" && "$IA_DIR" != "/" && "$IA_DIR" != "$HOME" ]] || die "IA_DIR no es seguro para borrar: '$IA_DIR'"
    [[ -e "$IA_DIR/.installed-by-install.sh" || -d "$LLAMA_DIR" ]] || die "$IA_DIR no parece una instalación de esta pila; no lo borro."

    local targets=() t
    for t in "$LLAMA_DIR" "$MAPLE_DIR" "$SCRIPTS_DIR" "$IA_DIR/engine-commit.txt" "$IA_DIR/.installed-by-install.sh"; do
      [[ -e "$t" ]] && targets+=("$t")
    done
    if [[ ${#targets[@]} -eq 0 ]]; then
      echo "No hay nada de esta pila que borrar en $IA_DIR."
      return 0
    fi
    echo "Se borrará:"
    du -sh "${targets[@]}" 2>/dev/null | sed 's/^/  /' || true
    echo "El resto de $IA_DIR no se toca."
    confirm "¿Borrar permanentemente?" || { echo "Cancelado (solo se eliminó el servicio)."; return 0; }
    rm -rf "${targets[@]}"
    echo "✅ Datos de Maple eliminados."
  fi
}

[[ $MODE == status ]]    && { do_status; exit 0; }
[[ $MODE == uninstall ]] && { do_uninstall; exit 0; }

# ---------------------------------------------------------------- validaciones
[[ "$MAPLE_PORT" =~ ^[0-9]+$ ]] && (( MAPLE_PORT >= 1024 && MAPLE_PORT <= 65535 )) \
  || die "MAPLE_PORT='$MAPLE_PORT' no es un puerto válido (1024-65535)."

for f in 1_install_maple_engine.sh 2_download_maple.sh 3_server_maple.sh maple_config.json maple_load_config.sh; do
  [[ -f "$HERE/$f" ]] || die "Falta junto a install_maple_ai.sh: $f"
done

HAS_SYSTEMD=0
[[ -d /run/systemd/system ]] && HAS_SYSTEMD=1
if [[ $HAS_SYSTEMD == 0 ]]; then
  SERVICES=0
  echo "AVISO: sin systemd; Maple se instalará sin servicio (lánzalo a mano)."
fi

# ---------------------------------------------------------------- plan
echo "======================================================"
echo " Instalador de Maple AI (solo motor de IA local)"
echo "======================================================"
echo " Carpeta base:    $IA_DIR"
echo "   llama.cpp:     $LLAMA_DIR"
echo "   modelo Maple:  $MAPLE_DIR"
echo "   scripts:       $SCRIPTS_DIR"
echo " Puerto API:      $MAPLE_PORT"
echo " Servicio systemd: $( [[ $SERVICES == 1 ]] && echo sí || echo no )"
echo " Descargar modelo: $( [[ $DOWNLOADS == 1 ]] && echo sí || echo no )"
echo "======================================================"
[[ $DRY == 1 ]] && { echo "(--dry-run: no se ha hecho ningún cambio)"; exit 0; }

[[ $EUID -ne 0 ]] || die "No ejecutes el instalador como root; hazlo como usuario normal."

mkdir -p "$IA_DIR"
need_gb=8
avail_gb=$(( $(df -Pk "$IA_DIR" | awk 'NR==2 {print $4}') / 1024 / 1024 ))
if (( avail_gb < need_gb )); then
  echo "AVISO: hay ~${avail_gb} GiB libres en $IA_DIR y se estiman ~${need_gb} GiB necesarios."
fi
confirm "¿Instalar Maple AI?" || { echo "Cancelado."; exit 0; }

command -v apt-get >/dev/null 2>&1 || die "Este instalador necesita apt-get (Debian/Ubuntu)."
command -v sudo    >/dev/null 2>&1 || die "Falta sudo."
sudo -v
# Mantiene viva la sesión de sudo durante compilaciones y descargas largas
( while kill -0 "$$" 2>/dev/null; do sudo -n true 2>/dev/null; sleep 50; done ) &
KEEPALIVE_PID=$!
trap 'kill "$KEEPALIVE_PID" 2>/dev/null || true' EXIT

# ---------------------------------------------------------------- pasos
FAILED=()
failed() { [[ " ${FAILED[*]} " == *" $1 "* ]]; }
run_step() {
  local key="$1" desc="$2" fn="$3"
  echo
  echo "==> $desc"
  if $fn; then
    echo "   ✅ $desc"
  else
    echo "   ❌ Falló: $desc" >&2
    FAILED+=("$key")
  fi
}

step_base() {
  local pk=(curl ca-certificates iproute2 build-essential cmake git)
  # Dependencias típicas de llama.cpp (CPU)
  pk+=(libcurl4-openssl-dev)
  sudo apt-get update
  sudo apt-get install -y "${pk[@]}"
}

step_scripts() {
  mkdir -p "$SCRIPTS_DIR"
  touch "$IA_DIR/.installed-by-install.sh"
  if [[ ! "$HERE" -ef "$SCRIPTS_DIR" ]]; then
    for f in 1_install_maple_engine.sh 2_download_maple.sh 3_server_maple.sh \
             4_run_maple_cli.sh 4_server_maple.sh maple_load_config.sh; do
      if [[ -f "$HERE/$f" ]]; then
        install -m 755 "$HERE/$f" "$SCRIPTS_DIR/$f"
      fi
    done
    [[ -f "$HERE/maple_config.json" ]] && install -m 644 "$HERE/maple_config.json" "$SCRIPTS_DIR/maple_config.json"
    [[ -f "$HERE/engine-commit.txt" ]] && cp "$HERE/engine-commit.txt" "$IA_DIR/" || true
    echo "Scripts, maple_load_config.sh y maple_config.json copiados a $SCRIPTS_DIR"
  fi
}

step_maple() {
  "$SCRIPTS_DIR/1_install_maple_engine.sh"
  [[ $DOWNLOADS == 1 ]] && "$SCRIPTS_DIR/2_download_maple.sh"
  [[ $SERVICES == 1 ]] || {
    echo "Sin servicio: lánzalo con:"
    echo "  PORT=$MAPLE_PORT $SCRIPTS_DIR/3_server_maple.sh"
    return 0
  }

  local envs="" v
  for v in VARIANT THREADS CTX MAXTOK REASONING_FORMAT; do
    [[ -n "${!v:-}" ]] && envs+="Environment=$v=${!v}"$'\n'
  done

  sudo systemctl stop maple-server.service 2>/dev/null || true
  check_port_free "$MAPLE_PORT" "Maple"

  sudo tee /etc/systemd/system/maple-server.service >/dev/null <<UNIT
[Unit]
Description=Maple-Preview (llama-server, puerto $MAPLE_PORT)
After=network.target

[Service]
Type=simple
User=$RUN_USER
Environment=IA_DIR=$IA_DIR
Environment=PORT=$MAPLE_PORT
${envs}ExecStart=$SCRIPTS_DIR/3_server_maple.sh
Restart=on-failure
RestartSec=5
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
UNIT

  sudo systemctl daemon-reload
  sudo systemctl enable --now maple-server.service
}

# Ejecutar pasos
run_step base    "Dependencias del sistema"   step_base
run_step scripts "Copiando scripts"           step_scripts
run_step maple   "Maple: motor, modelo y servidor (puerto $MAPLE_PORT)" step_maple

# ---------------------------------------------------------------- verificación
echo
echo "==> Verificando..."
if [[ $SERVICES == 1 ]]; then
  if wait_up "http://127.0.0.1:$MAPLE_PORT/health" strict 180; then
    echo "   ✅ Maple responde en http://127.0.0.1:$MAPLE_PORT"
  else
    echo "   ⚠️  Maple aún no responde (puede estar cargando el modelo; espera un minuto)"
  fi
fi

echo
echo "======================================================"
echo " Resumen — Maple AI instalado"
echo "======================================================"
echo " API OpenAI-compatible:  http://127.0.0.1:$MAPLE_PORT/v1"
echo " Modelo (alias):         maple-preview"
echo " Chat en terminal:       $SCRIPTS_DIR/4_run_maple_cli.sh"
echo " Estado del servicio:    $0 --status"
echo " Desinstalar:            $0 --uninstall"
echo " Todo en:                $IA_DIR"
echo "======================================================"
echo
echo " Configuración típica en Page Assist / clientes:"
echo "   Base URL:  http://127.0.0.1:$MAPLE_PORT/v1"
echo "   API Key:   (cualquier cosa, no se valida)"
echo "   Modelo:    maple-preview"
echo "======================================================"

if [[ ${#FAILED[@]} -gt 0 ]]; then
  echo "❌ Pasos con errores: ${FAILED[*]}" >&2
  exit 1
fi
