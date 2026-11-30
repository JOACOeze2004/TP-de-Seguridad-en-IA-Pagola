#!/usr/bin/env bash
# Arranca ShopBot con un comando:  bash iniciar.sh
# Si faltan Python 3 u Ollama, ofrece instalarlos. Crea el venv, instala dependencias,
# baja el modelo, lo carga en memoria y abre la app.
#   ASUMIR_SI=1 bash iniciar.sh   instala lo que falte sin preguntar
set -euo pipefail
cd "$(dirname "$0")"

# deja ejecutables los scripts del repo (por si se perdio el permiso al copiar o descomprimir)
chmod +x iniciar.sh run_all.sh 2>/dev/null || true

SO=$(uname -s)
SUDO=""
if [ "$(id -u)" -ne 0 ] && command -v sudo >/dev/null; then SUDO="sudo"; fi

preguntar() {   # preguntar "texto" -> exit 0 si responde que si
  [ -n "${ASUMIR_SI:-}" ] && return 0
  local r
  read -r -p "$1 [S/n] " r </dev/tty || return 1
  case "${r:-s}" in s|S|si|SI|y|Y) return 0 ;; *) return 1 ;; esac
}

instalar_paquetes() {   # instalar_paquetes <paquetes apt> <paquetes dnf> <paquetes pacman>
  if command -v apt-get >/dev/null; then $SUDO apt-get update -y && $SUDO apt-get install -y $1
  elif command -v dnf >/dev/null; then $SUDO dnf install -y $2
  elif command -v pacman >/dev/null; then $SUDO pacman -S --noconfirm $3
  else return 1
  fi
}

# 1) Python 3 (con venv y pip)
if ! command -v python3 >/dev/null || ! python3 -c "import venv, ensurepip" 2>/dev/null; then
  echo "Falta Python 3 (o su modulo venv)."
  preguntar "¿Instalarlo ahora?" || { echo "Instalalo a mano (Ubuntu: sudo apt install python3 python3-venv python3-pip) y volve a correr."; exit 1; }
  case "$SO" in
    Linux)  instalar_paquetes "python3 python3-venv python3-pip" "python3 python3-pip" "python python-pip" \
              || { echo "No reconozco el gestor de paquetes. Instala Python 3 a mano."; exit 1; } ;;
    Darwin) command -v brew >/dev/null && brew install python || { echo "Instala Homebrew (https://brew.sh) o Python desde https://www.python.org"; exit 1; } ;;
    *)      echo "Sistema no soportado: $SO"; exit 1 ;;
  esac
fi

# 2) entorno virtual y dependencias
if [ ! -x venv/bin/python ]; then
  echo ">> Creando entorno virtual..."
  python3 -m venv venv
fi
# shellcheck disable=SC1091
source venv/bin/activate
if [ ! -f venv/.deps_ok ] || [ requirements.txt -nt venv/.deps_ok ]; then
  echo ">> Instalando dependencias (solo la primera vez)..."
  pip install -q -r requirements.txt
  touch venv/.deps_ok
fi

# 3) .env con el modelo
if [ ! -f .env ]; then
  if [ -f .env.example ]; then cp .env.example .env; else echo "MODELO=llama3.2" > .env; fi
fi
MODELO=$(grep -E '^MODELO=' .env | head -1 | cut -d= -f2- | tr -d '"\r' || true)
MODELO=${MODELO:-llama3.2}

# 4) Ollama instalado
if ! command -v ollama >/dev/null; then
  echo "Falta Ollama."
  if [ "$SO" = "Linux" ]; then
    preguntar "¿Instalarlo ahora? (corre el instalador oficial https://ollama.com/install.sh, pide sudo)" \
      || { echo "Instalalo con: curl -fsSL https://ollama.com/install.sh | sh  y volve a correr."; exit 1; }
    # el instalador necesita curl y zstd
    command -v curl >/dev/null && command -v zstd >/dev/null || instalar_paquetes "curl zstd" "curl zstd" "curl zstd" || true
    curl -fsSL https://ollama.com/install.sh | sh
  elif [ "$SO" = "Darwin" ]; then
    preguntar "¿Instalarlo ahora con Homebrew?" || { echo "Bajalo de https://ollama.com y volve a correr."; exit 1; }
    command -v brew >/dev/null && brew install ollama || { echo "Sin Homebrew: bajalo de https://ollama.com"; exit 1; }
  else
    echo "Instalalo desde https://ollama.com y volve a correr."; exit 1
  fi
  command -v ollama >/dev/null || { echo "La instalacion de Ollama no termino bien."; exit 1; }
fi

# 5) Ollama andando
if ! curl -sf http://localhost:11434 >/dev/null; then
  echo ">> Iniciando Ollama..."
  nohup ollama serve >/tmp/ollama.log 2>&1 &
  for _ in $(seq 1 30); do curl -sf http://localhost:11434 >/dev/null && break; sleep 1; done
  curl -sf http://localhost:11434 >/dev/null || { echo "Ollama no arranco. Mira /tmp/ollama.log"; exit 1; }
fi

# 6) modelo descargado
if ! ollama list | awk 'NR>1{print $1}' | grep -qE "^${MODELO}(:latest)?$|^${MODELO}$"; then
  echo ">> Bajando el modelo $MODELO (~2 GB, puede tardar unos minutos)..."
  ollama pull "$MODELO"
fi

# 7) cargar el modelo en memoria ahora, para que el primer ataque no tarde (en PCs lentas
#    la carga inicial puede pasar el timeout de la app)
echo ">> Cargando el modelo en memoria (en una PC sin GPU puede tardar un par de minutos)..."
curl -s -m 600 http://localhost:11434/api/generate \
  -d "{\"model\":\"$MODELO\",\"keep_alive\":\"30m\"}" >/dev/null || echo "   (no se pudo precargar; el primer mensaje sera lento)"

# 8) evita la pregunta del email la primera vez que corre Streamlit
mkdir -p "$HOME/.streamlit"
[ -f "$HOME/.streamlit/credentials.toml" ] || printf '[general]\nemail = ""\n' > "$HOME/.streamlit/credentials.toml"

echo ">> Listo. Abriendo ShopBot en http://localhost:8501  (Ctrl+C para cerrar)"
exec python -m streamlit run src/streamlit_chatbot.py
