# 🍁 Maple AI — Instalador local (solo motor de IA)

Instalador **independiente** del motor de IA local **Maple-Preview** para Linux (Debian/Ubuntu y derivados).

Este paquete **no incluye** los servidores MCP (calculadora, Wikipedia, man pages).  
Esos se instalan por separado.

---

## Qué instala

| Componente | Descripción |
|------------|-------------|
| **llama.cpp** | Motor de inferencia compilado solo para CPU (sin GPU) |
| **Maple-Preview** | Modelo GGUF (~5–6 GiB según variante) |
| **maple-server** | Servicio systemd con API compatible OpenAI |

**Endpoint resultante:**
```
http://127.0.0.1:10000/v1
Modelo: maple-preview
```

Compatible con **Page Assist**, Continue, Open WebUI, Cursor, etc.

---

## Requisitos

- Debian 12 / 13, Ubuntu o Linux Mint
- CPU con AVX2 recomendada (Intel Core i5 8ª gen+ o AMD Ryzen equivalente)
- 16 GB de RAM recomendados (mínimo ~8 GB)
- ~10 GB de disco libre
- `sudo` y `apt-get`

---

## Instalación rápida

```bash
# 1. Entra en esta carpeta
cd maple-ai-only

# 2. Ejecuta el instalador (como usuario normal)
./install_maple_ai.sh
```

Opciones útiles:

```bash
./install_maple_ai.sh -y                  # sin preguntar
./install_maple_ai.sh --no-services       # no crea servicio systemd
./install_maple_ai.sh --no-downloads      # no descarga el modelo
./install_maple_ai.sh --status            # ver estado
./install_maple_ai.sh --uninstall         # quitar servicio
./install_maple_ai.sh --uninstall --purge # quitar servicio + borrar modelo y llama.cpp
```

Variables de entorno opcionales:

```bash
IA_DIR=~/IA              # carpeta base (por defecto ~/IA)
MAPLE_PORT=10000         # puerto de la API
VARIANT=tq2              # tq2 | tq1 | tq2_f16 | tq1_f16
THREADS=4                # hilos de CPU
CTX=32768                # tamaño de contexto
ENGINE=upstream          # o deepgrove
```

---

## Scripts incluidos

| Script | Función |
|--------|---------|
| `install_maple_ai.sh` | Instalador principal (recomendado) |
| `maple_config.json` | Configuración del modelo y del servidor |
| `maple_load_config.sh` | Cargador compartido del JSON (lo usan todos los scripts) |
| `1_install_maple_engine.sh` | Compila llama.cpp (solo CPU) |
| `2_download_maple.sh` | Descarga el modelo GGUF desde Hugging Face |
| `3_server_maple.sh` | Lanza el servidor OpenAI-compatible |
| `4_run_maple_cli.sh` | Chat interactivo en terminal |
| `4_server_maple.sh` | Variante alternativa del servidor |

---

## Uso después de instalar

### Como servicio (por defecto)
```bash
sudo systemctl status maple-server
sudo systemctl restart maple-server
```

### A mano
```bash
~/IA/scripts/3_server_maple.sh
# o
PORT=10000 ~/IA/scripts/3_server_maple.sh
```

### Chat en terminal
```bash
~/IA/scripts/4_run_maple_cli.sh
```

### Page Assist / clientes
- **Base URL:** `http://127.0.0.1:10000/v1`
- **API Key:** cualquier valor (no se valida)
- **Modelo:** `maple-preview`

---

## Estructura de carpetas tras la instalación

```
~/IA/
├── llama.cpp/              # código y binarios compilados
├── Modelos/maple/          # archivos .gguf del modelo
├── scripts/                # copias de los scripts
├── engine-commit.txt
└── .installed-by-install.sh
```

---


---

## Configuración del modelo (`maple_config.json`)

**Un solo fichero** controla todo el paquete. Lo leen de forma uniforme:

- `2_download_maple.sh` — qué variante descargar, URL y tamaños
- `3_server_maple.sh` — puerto, hilos, contexto, muestreo, alias
- `4_run_maple_cli.sh` — mismos parámetros para el chat en terminal
- `4_server_maple.sh` — igual + opciones GPU

El cargador compartido es `maple_load_config.sh`.

Puedes editar el JSON y reiniciar el servicio sin tocar los scripts.
Las variables de entorno (`PORT=`, `TEMP=`, `VARIANT=`, …) **tienen prioridad** sobre el JSON.

| Sección | Qué controla |
|---------|----------------|
| `model.variant` | Qué GGUF se carga (`tq2`, `tq1`, `tq2_f16`, `tq1_f16`) |
| `server.port` | Puerto de la API (por defecto 10000) |
| `runtime.threads` | Hilos de CPU |
| `runtime.context_size` | Tamaño de contexto |
| `runtime.max_tokens` | Tope de tokens por respuesta |
| `sampling.temperature` | Temperatura (0.6 por defecto; DeepGrove recomienda 1.0) |
| `sampling.top_p` / `top_k` | Muestreo |

Las variables de entorno (`PORT=`, `TEMP=`, `VARIANT=`, etc.) **tienen prioridad** sobre el JSON.

Tras editar el JSON:
```bash
sudo systemctl restart maple-server
```

## Próximos pasos

Los **3 servidores MCP** se instalarán con paquetes separados:

1. **MCP Calculadora** (precisión 60 dígitos) — puerto 10001
2. **MCP Wikipedia** (Kiwix + puente MCP) — puertos 10002 / 10003
3. **MCP Man Pages** (manuales de Linux) — puerto 10004

---

## Notas

- Todo se ejecuta en **CPU**. No se necesita GPU NVIDIA.
- Maple siempre razona (su plantilla no tiene interruptor de “thinking”).
- El primer arranque puede tardar unos segundos mientras carga el modelo en RAM.
