#!/usr/bin/env bash
# Odin - shared devtool bootstrap/runtime manager (source of truth)
# Usage:
#   bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh)
#     └─ sin argumentos: instala el comando `odin` y lo deja listo en la terminal
#   install.sh --service <name> --need python,node,...
#   install.sh --service <name> --need python:3.14.10,java:26
#   install.sh --service <name> --release
#   install.sh --list
#   install.sh --services
#   install.sh --version
#
# Variables opcionales:
#   ODIN_NO_RELOAD=1   no abrir una shell interactiva nueva tras instalar el
#                      comando `odin` (modo standalone)
set -uo pipefail

ODIN_VERSION="0.1.0"
ODIN_INSTALL_URL="${ODIN_INSTALL_URL:-https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh}"

ODIN_HOME_DEFAULT="$HOME/.odin"
ODIN_HOME="${ODIN_HOME:-$ODIN_HOME_DEFAULT}"
TOOLS_DIR="$ODIN_HOME/tools"
STATE_DIR="$ODIN_HOME/state/deps"
LOG_DIR="$ODIN_HOME/logs"

# --- Colors ---------------------------------------------------------------
if [ -t 1 ]; then
  C_GREEN=$'\033[0;32m'; C_YELLOW=$'\033[1;33m'; C_RED=$'\033[0;31m'
  C_CYAN=$'\033[0;36m'; C_BOLD=$'\033[1m'; C_RESET=$'\033[0m'
else
  C_GREEN=""; C_YELLOW=""; C_RED=""; C_CYAN=""; C_BOLD=""; C_RESET=""
fi
info()    { printf '%s[odin]%s %s\n' "$C_CYAN" "$C_RESET" "$*"; }
success() { printf '%s[ok]%s   %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn()    { printf '%s[warn]%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
error()   { printf '%s[err]%s  %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die()     { error "$*"; exit 1; }

# --- Platform -------------------------------------------------------------
case "$(uname -s 2>/dev/null || echo unknown)" in
  MINGW*|MSYS*|CYGWIN*|Windows_NT) PLATFORM="windows" ;;
  Darwin*)                          PLATFORM="mac" ;;
  Linux*)                           PLATFORM="linux" ;;
  *)                                PLATFORM="linux" ;;
esac
case "$(uname -m 2>/dev/null || echo x86_64)" in
  x86_64|amd64|AMD64) ARCH_NORM="x64" ;;
  arm64|aarch64)      ARCH_NORM="arm64" ;;
  *)                  ARCH_NORM="x64" ;;
esac

mkdir -p "$TOOLS_DIR" "$STATE_DIR" "$LOG_DIR" "$ODIN_HOME/bin"

# --- Toolchain (source of truth) -----------------------------------------
# Precedencia de versión objetivo (de mayor a menor):
#   1. `capacidad:versión` en --need (solo esa corrida)
#   2. variable de entorno ODIN_<CAP>_VERSION
#   3. ~/.odin/toolchain.local.env  (pin local, sobrevive entre corridas)
#   4. toolchain.env del repo (hardcodeado abajo como fallback)
# El toolchain.env de master nunca se modifica desde la CLI.
TOOLCHAIN_LOCAL_FILE="$ODIN_HOME/toolchain.local.env"

read_local_toolchain() {
  # $1 = KEY ; imprime el último valor no comentado, o nada.
  local key="$1" file="$TOOLCHAIN_LOCAL_FILE" line
  [ -f "$file" ] || return 0
  line="$(grep -E "^[[:space:]]*${key}=" "$file" 2>/dev/null | tail -n 1 || true)"
  [ -n "$line" ] || return 0
  printf '%s' "${line#*=}" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

local_pin() {
  case "$1" in
    python) read_local_toolchain PYTHON_VERSION ;;
    node) read_local_toolchain NODE_VERSION ;;
    npm) read_local_toolchain NPM_VERSION ;;
    angular) read_local_toolchain ANGULAR_CLI_VERSION ;;
    java) read_local_toolchain JAVA_VERSION ;;
    maven) read_local_toolchain MAVEN_VERSION ;;
    kafka) read_local_toolchain KAFKA_VERSION ;;
    *) return 0 ;;
  esac
}

cap_env_key() {
  case "$1" in
    python) echo "PYTHON_VERSION" ;;
    node) echo "NODE_VERSION" ;;
    npm) echo "NPM_VERSION" ;;
    angular) echo "ANGULAR_CLI_VERSION" ;;
    java) echo "JAVA_VERSION" ;;
    maven) echo "MAVEN_VERSION" ;;
    kafka) echo "KAFKA_VERSION" ;;
    *) echo "" ;;
  esac
}

set_local_pin() {
  # $1 = capacidad, $2 = versión. Persiste en toolchain.local.env.
  local key val tmp
  key="$(cap_env_key "$1")"; val="$2"
  [ -n "$key" ] && [ -n "$val" ] || return 0
  tmp="${TOOLCHAIN_LOCAL_FILE}.tmp.$$"
  if [ -f "$TOOLCHAIN_LOCAL_FILE" ]; then
    grep -vE "^[[:space:]]*${key}=" "$TOOLCHAIN_LOCAL_FILE" > "$tmp" || true
  else
    printf '# Odin toolchain local (pin por usuario; NO commitear)\n' > "$tmp"
  fi
  printf '%s=%s\n' "$key" "$val" >> "$tmp"
  mv -f "$tmp" "$TOOLCHAIN_LOCAL_FILE"
}

# Versiones del toolchain del repo (fallback / defaults históricos).
PYTHON_VERSION="${PYTHON_VERSION:-3.14.3}"
NODE_VERSION="${NODE_VERSION:-24.15.0}"
NPM_VERSION="${NPM_VERSION:-11.12.1}"
ANGULAR_CLI_VERSION="${ANGULAR_CLI_VERSION:-22.1.6}"
JAVA_VERSION="${JAVA_VERSION:-25}"
MAVEN_VERSION="${MAVEN_VERSION:-3.9.16}"
KAFKA_VERSION="${KAFKA_VERSION:-4.3.1}"
SCALA_VERSION="${SCALA_VERSION:-2.13}"
KAFDROP_VERSION="${KAFDROP_VERSION:-4.2.0}"

# Pin local (~/.odin/toolchain.local.env) pisa al del repo.
if [ -f "$TOOLCHAIN_LOCAL_FILE" ]; then
  _v="$(read_local_toolchain PYTHON_VERSION)"; [ -n "$_v" ] && PYTHON_VERSION="$_v"
  _v="$(read_local_toolchain NODE_VERSION)"; [ -n "$_v" ] && NODE_VERSION="$_v"
  _v="$(read_local_toolchain NPM_VERSION)"; [ -n "$_v" ] && NPM_VERSION="$_v"
  _v="$(read_local_toolchain ANGULAR_CLI_VERSION)"; [ -n "$_v" ] && ANGULAR_CLI_VERSION="$_v"
  _v="$(read_local_toolchain JAVA_VERSION)"; [ -n "$_v" ] && JAVA_VERSION="$_v"
  _v="$(read_local_toolchain MAVEN_VERSION)"; [ -n "$_v" ] && MAVEN_VERSION="$_v"
  _v="$(read_local_toolchain KAFKA_VERSION)"; [ -n "$_v" ] && KAFKA_VERSION="$_v"
  _v="$(read_local_toolchain SCALA_VERSION)"; [ -n "$_v" ] && SCALA_VERSION="$_v"
  _v="$(read_local_toolchain KAFDROP_VERSION)"; [ -n "$_v" ] && KAFDROP_VERSION="$_v"
  unset _v
fi

# Variables ODIN_<CAP>_VERSION pisan al pin local y al del repo.
PYTHON_VERSION="${ODIN_PYTHON_VERSION:-$PYTHON_VERSION}"
NODE_VERSION="${ODIN_NODE_VERSION:-$NODE_VERSION}"
NPM_VERSION="${ODIN_NPM_VERSION:-$NPM_VERSION}"
ANGULAR_CLI_VERSION="${ODIN_ANGULAR_CLI_VERSION:-$ANGULAR_CLI_VERSION}"
JAVA_VERSION="${ODIN_JAVA_VERSION:-$JAVA_VERSION}"
MAVEN_VERSION="${ODIN_MAVEN_VERSION:-$MAVEN_VERSION}"
KAFKA_VERSION="${ODIN_KAFKA_VERSION:-$KAFKA_VERSION}"
SCALA_VERSION="${ODIN_SCALA_VERSION:-$SCALA_VERSION}"
KAFDROP_VERSION="${ODIN_KAFDROP_VERSION:-$KAFDROP_VERSION}"

# Versiones pedidas explícitamente en esta corrida (`cap:versión`), por
# capacidad. Sin arrays asociativos (compat. con bash 3.2 de macOS).
CAP_EXPLICIT=""

cap_was_explicit() {
  printf '%s\n' "$CAP_EXPLICIT" | grep -q "^$1:" 2>/dev/null
}

cap_explicit_version() {
  printf '%s\n' "$CAP_EXPLICIT" | grep "^$1:" | tail -n 1 | cut -d: -f2- || true
}

set_cap_version() {
  # $1 = capacidad normalizada, $2 = versión pedida explícitamente
  case "$1" in
    python) PYTHON_VERSION="$2" ;;
    node) NODE_VERSION="$2" ;;
    npm) NPM_VERSION="$2" ;;
    angular) ANGULAR_CLI_VERSION="$2" ;;
    java) JAVA_VERSION="$2" ;;
    maven) MAVEN_VERSION="$2" ;;
    kafka) KAFKA_VERSION="$2" ;;
    *) return 1 ;;
  esac
  # Reemplazar si ya estaba marcada (último pin gana en esta corrida).
  CAP_EXPLICIT="$(printf '%s\n' "$CAP_EXPLICIT" | grep -v "^$1:" || true)"
  CAP_EXPLICIT="${CAP_EXPLICIT}${1}:${2}
"
}

win_to_posix() {
  local p="$1"
  if command -v cygpath >/dev/null 2>&1; then cygpath -u "$p"; return; fi
  if [[ "$p" =~ ^([A-Za-z]):[\/](.*)$ ]]; then
    local drive="${BASH_REMATCH[1],,}" rest="${BASH_REMATCH[2]}"
    printf '/%s/%s' "$drive" "${rest//\//}"
  else
    printf '%s' "$p"
  fi
}

prepend_path() {
  local dir="$1"
  [ -d "$dir" ] || return 0
  case ":$PATH:" in *":$dir:"*) ;; *) export PATH="$dir:$PATH" ;; esac
}

persist_path() {
  local posix_dir="$1" label="$2"
  local bashrc="$HOME/.bashrc" marker="# odin: $label"
  [ -f "$bashrc" ] || touch "$bashrc"
  if grep -qF "$marker" "$bashrc"; then return 0; fi
  {
    echo ""
    echo "$marker"
    echo "if [ -d \"$posix_dir\" ]; then"
    echo "  case \":\$PATH:\" in *:\"$posix_dir\":*) ;; *) export PATH=\"$posix_dir:\$PATH\" ;; esac"
    echo "fi"
  } >> "$bashrc"
  success "PATH persistido en ~/.bashrc ($label)"
}

download() {
  local url="$1" out="$2"
  if command -v curl >/dev/null 2>&1; then curl -fsSL --ssl-no-revoke --retry 3 --retry-delay 1 -o "$out" "$url"
  elif command -v wget >/dev/null 2>&1; then wget -O "$out" "$url"
  else die "No hay curl ni wget para descargar: $url"; fi
}

# --- Registry (plain text, no python/jq dependency) ----------------------
reg_file() { printf '%s/%s.state' "$STATE_DIR" "$1"; }

reg_get_field() {
  local cap="$1" key="$2" f; f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  grep -E "^${key}=" "$f" 2>/dev/null | tail -n1 | cut -d= -f2- || true
}

reg_list_consumers() {
  # Solo nombres (compat con .state viejos: `consumer=<svc>`).
  local cap="$1" f; f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  grep -E '^consumer=' "$f" 2>/dev/null | cut -d= -f2- | sed 's/@[^@]*$//' || true
}

reg_list_consumer_versions() {
  # Líneas `svc@version` de los consumidores que tienen versión registrada.
  local cap="$1" f; f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  grep -E '^consumer=.*@' "$f" 2>/dev/null | cut -d= -f2- || true
}

reg_consumer_version() {
  # $1=cap $2=svc -> versión con la que quedó registrado (o vacío).
  local cap="$1" svc="$2" f line
  f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  line="$(grep -E "^consumer=${svc}@" "$f" 2>/dev/null | tail -n 1 || true)"
  [ -n "$line" ] && printf '%s' "${line##*@}" || true
}

reg_write() {
  local cap="$1" version="$2" path="$3"; shift 3
  local c f tmp; f="$(reg_file "$cap")"; tmp="${f}.tmp.$$"
  {
    printf 'name=%s\n' "$cap"
    printf 'version=%s\n' "$version"
    printf 'path=%s\n' "$path"
    for c in "$@"; do [ -n "$c" ] && printf 'consumer=%s\n' "$c"; done
  } > "$tmp"
  mv -f "$tmp" "$f"
}

reg_add_consumer() {
  local cap="$1" svc="$2" version="$3" path="$4"
  local -a consumers=()
  if [ -f "$(reg_file "$cap")" ]; then
    while IFS= read -r line; do [ -n "$line" ] && consumers+=("$line"); done < <(reg_list_consumers "$cap")
  fi
  # Aviso (no bloquea): otros consumidores registrados con otra versión.
  local other other_ver
  while IFS= read -r other; do
    [ -n "$other" ] || continue
    [ "$other" = "$svc" ] && continue
    other_ver="$(reg_consumer_version "$cap" "$other")"
    if [ -n "$other_ver" ] && [ "$other_ver" != "$version" ]; then
      warn "[$cap] ojo: '$other' quedó registrado con versión $other_ver y ahora se instala $version para '$svc'. Hay UNA sola instalación compartida en disco/PATH: la última corrida gana."
    fi
  done < <(reg_list_consumers "$cap")
  local c exists=0
  for c in "${consumers[@]+"${consumers[@]}"}"; do [ "$c" = "$svc" ] && exists=1; done
  [ "$exists" -eq 0 ] && consumers+=("$svc")
  # Escribir con versión por consumidor (svc@version); conservar la de los demás.
  local -a entries=()
  for c in "${consumers[@]+"${consumers[@]}"}"; do
    if [ "$c" = "$svc" ]; then
      entries+=("${c}@${version}")
    else
      local cv; cv="$(reg_consumer_version "$cap" "$c")"
      if [ -n "$cv" ]; then entries+=("${c}@${cv}"); else entries+=("$c"); fi
    fi
  done
  reg_write "$cap" "$version" "$path" ${entries[@]+"${entries[@]}"}
}

reg_remove_consumer() {
  local cap="$1" svc="$2" f; f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  local version path
  version="$(reg_get_field "$cap" version)"
  path="$(reg_get_field "$cap" path)"
  local -a keep=()
  local c name cv
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    name="${c%%@*}"
    [ "$name" = "$svc" ] && continue
    cv="$(reg_consumer_version "$cap" "$name")"
    if [ -n "$cv" ]; then keep+=("${name}@${cv}"); else keep+=("$name"); fi
  done < <(reg_list_consumers "$cap")
  reg_write "$cap" "$version" "$path" ${keep[@]+"${keep[@]}"}
}

reg_consumer_count() {
  local cap="$1"
  local n; n="$(reg_list_consumers "$cap" | grep -c . 2>/dev/null || true)"
  echo "${n:-0}"
}
# --- Capability: python ---------------------------------------------------
cap_version_python() { echo "$PYTHON_VERSION"; }
cap_path_python()    { echo "$TOOLS_DIR/python"; }

ensure_python() {
  local dest; dest="$(cap_path_python)"
  local pyexe
  if [ "$PLATFORM" = "windows" ]; then pyexe="$dest/python.exe"; else pyexe="$dest/bin/python3"; fi
  if [ -x "$pyexe" ]; then
    local ver; ver="$($pyexe -V 2>&1 | awk '{print $2}' || true)"
    if [[ "$ver" == "$PYTHON_VERSION"* ]]; then
      success "Python $ver ya instalado ($pyexe)"
      prepend_path "$(dirname "$pyexe")"
      [ "$PLATFORM" != "windows" ] && prepend_path "$dest/bin"
      return 0
    fi
    info "Python $ver difiere de $PYTHON_VERSION; se reinstala."
  fi
  info "Instalando Python $PYTHON_VERSION ..."
  mkdir -p "$dest"
  case "$PLATFORM" in
    windows)
      local arch_tag="amd64"; [ "$ARCH_NORM" = "arm64" ] && arch_tag="arm64"
      local url="https://www.python.org/ftp/python/${PYTHON_VERSION}/python-${PYTHON_VERSION}-embed-${arch_tag}.zip"
      local tmp="$TOOLS_DIR/python-embed.zip"
      download "$url" "$tmp"
      if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp" -d "$dest"
      elif command -v powershell.exe >/dev/null 2>&1; then
        powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$tmp" 2>/dev/null || echo "$tmp")' -DestinationPath '$(cygpath -w "$dest" 2>/dev/null || echo "$dest")'"
      else rm -f "$tmp"; error "Necesito unzip o PowerShell para extraer Python"; return 1; fi
      rm -f "$tmp"
      # enable site-packages in embedded python
      local pth; pth="$(ls "$dest"/python*._pth 2>/dev/null | head -n1 || true)"
      if [ -n "$pth" ]; then
        grep -q '^import site' "$pth" || echo 'import site' >> "$pth"
        grep -q '^Lib\site-packages' "$pth" || echo 'Lib\site-packages' >> "$pth"
      fi
      # ensure pip
      local getpip="$TOOLS_DIR/get-pip.py"
      download "https://bootstrap.pypa.io/get-pip.py" "$getpip"
      "$dest/python.exe" "$getpip" --no-warn-script-location >/dev/null
      rm -f "$getpip"
      # El get-pip actual solo instala pip; los builds (setuptools.build_meta)
      # necesitan setuptools+wheel ya presentes en el interprete.
      "$dest/python.exe" -m pip install --no-warn-script-location setuptools wheel >/dev/null
      prepend_path "$dest"
      prepend_path "$dest/Scripts"
      persist_path "$(win_to_posix "$dest")" "Odin Python"
      persist_path "$(win_to_posix "$dest/Scripts")" "Odin Python Scripts"
      ;;
    mac|linux)
      # Use prebuilt if available via uv-like simple route: rely on system package manager is not allowed; fallback to python.org build is complex.
      # Pragmatic: try python.org tarball build? too heavy. Instead use the official standalone builds (indygreg) pattern is non-trivial.
      # Minimal pragmatic approach: if system python3 matches, symlink/wrap; else instruct.
      if command -v python3 >/dev/null 2>&1; then
        local sysver; sysver="$(python3 -V 2>&1 | awk '{print $2}' || true)"
        if [[ "$sysver" == "$PYTHON_VERSION"* ]]; then
          mkdir -p "$dest/bin"
          ln -sf "$(command -v python3)" "$dest/bin/python3"
          prepend_path "$dest/bin"
          persist_path "$(win_to_posix "$dest/bin")" "Odin Python"
          success "Python del sistema cumple ($sysver)"; return 0
        fi
      fi
      error "Instalación automática de Python $PYTHON_VERSION en $PLATFORM no implementada en v1; instalalo y reintentá."; return 1
      ;;
  esac
  hash -r 2>/dev/null || true
  success "Python $PYTHON_VERSION instalado"
}
# --- Capability: node -----------------------------------------------------
cap_version_node() { echo "$NODE_VERSION"; }
cap_path_node()    { echo "$TOOLS_DIR/node"; }

ensure_node() {
  local dest; dest="$(cap_path_node)"
  local nodecmd="$dest/node"
  [ "$PLATFORM" = "windows" ] && nodecmd="$dest/node.exe"
  if [ -x "$nodecmd" ]; then
    local ver; ver="$($nodecmd -v 2>/dev/null | tr -d 'v\r' || true)"
    if [[ "$ver" == "$NODE_VERSION"* ]]; then
      success "Node $ver ya instalado"
      prepend_path "$dest"
      return 0
    fi
    info "Node $ver difiere de $NODE_VERSION; se reinstala."
  fi
  info "Instalando Node $NODE_VERSION ..."
  mkdir -p "$dest"
  case "$PLATFORM" in
    windows)
      local arch_tag="$ARCH_NORM" # x64 / arm64
      local url="https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-win-${arch_tag}.zip"
      local tmp="$TOOLS_DIR/node.zip"
      download "$url" "$tmp"
      local extract="$TOOLS_DIR/node-extract"
      rm -rf "$extract"; mkdir -p "$extract"
      if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp" -d "$extract"
      elif command -v powershell.exe >/dev/null 2>&1; then
        powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$tmp" 2>/dev/null || echo "$tmp")' -DestinationPath '$(cygpath -w "$extract" 2>/dev/null || echo "$extract")'"
      else rm -f "$tmp"; error "Necesito unzip o PowerShell para extraer Node"; return 1; fi
      rm -f "$tmp"
      local inner; inner="$(find "$extract" -mindepth 1 -maxdepth 1 -type d | head -n1 || true)"
      rm -rf "$dest"; mv "$inner" "$dest"; rm -rf "$extract"
      prepend_path "$dest"
      persist_path "$(win_to_posix "$dest")" "Odin Node"
      ;;
    mac)
      local arch_tag="x64"; [ "$ARCH_NORM" = "arm64" ] && arch_tag="arm64"
      local url="https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-darwin-${arch_tag}.tar.gz"
      local tmp="$TOOLS_DIR/node.tar.gz"
      download "$url" "$tmp"
      local extract="$TOOLS_DIR/node-extract"
      rm -rf "$extract"; mkdir -p "$extract"
      tar -xzf "$tmp" -C "$extract"; rm -f "$tmp"
      local inner; inner="$(find "$extract" -mindepth 1 -maxdepth 1 -type d | head -n1 || true)"
      rm -rf "$dest"; mv "$inner" "$dest"; rm -rf "$extract"
      prepend_path "$dest/bin"; persist_path "$(win_to_posix "$dest/bin")" "Odin Node"
      ;;
    linux)
      local arch_tag="x64"; [ "$ARCH_NORM" = "arm64" ] && arch_tag="arm64"
      local url="https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${arch_tag}.tar.xz"
      local tmp="$TOOLS_DIR/node.tar.xz"
      download "$url" "$tmp"
      local extract="$TOOLS_DIR/node-extract"
      rm -rf "$extract"; mkdir -p "$extract"
      tar -xJf "$tmp" -C "$extract"; rm -f "$tmp"
      local inner; inner="$(find "$extract" -mindepth 1 -maxdepth 1 -type d | head -n1 || true)"
      rm -rf "$dest"; mv "$inner" "$dest"; rm -rf "$extract"
      prepend_path "$dest/bin"; persist_path "$(win_to_posix "$dest/bin")" "Odin Node"
      ;;
  esac
  hash -r 2>/dev/null || true
  success "Node $(node -v 2>/dev/null | tr -d '\r') instalado"
}

# --- Capability: npm ------------------------------------------------------
cap_version_npm() { echo "$NPM_VERSION"; }
cap_path_npm()    { echo "$(cap_path_node)"; }

ensure_npm() {
  if ! command -v npm >/dev/null 2>&1; then error "npm no disponible (instalá node primero)"; return 1; fi
  local current; current="$(npm -v 2>/dev/null | tr -d '\r' || true)"
  if [ "$current" = "$NPM_VERSION" ]; then
    success "npm $current (ok)"; return 0
  fi
  info "Ajustando npm a $NPM_VERSION (actual: ${current:-ninguna}) ..."
  npm install -g "npm@${NPM_VERSION}" >/dev/null 2>&1 || { warn "No se pudo fijar npm@$NPM_VERSION"; return 0; }
  hash -r 2>/dev/null || true
  success "npm $(npm -v 2>/dev/null | tr -d '\r') listo"
}

# --- Capability: angular --------------------------------------------------
cap_version_angular() { echo "$ANGULAR_CLI_VERSION"; }
cap_path_angular()    { echo "$(cap_path_node)"; }

ensure_angular() {
  if ! command -v npm >/dev/null 2>&1; then error "npm no disponible (instalá node/npm primero)"; return 1; fi
  local current
  current="$(npm list -g --depth=0 @angular/cli 2>/dev/null | grep -oE '@angular/cli@[0-9]+\.[0-9]+\.[0-9]+' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
  if [ "$current" = "$ANGULAR_CLI_VERSION" ]; then success "Angular CLI $current (ok)"; return 0; fi
  [ -n "$current" ] && info "Angular CLI $current difiere del objetivo $ANGULAR_CLI_VERSION; se ajustará."
  info "Instalando Angular CLI @${ANGULAR_CLI_VERSION} ..."
  npm install -g "@angular/cli@${ANGULAR_CLI_VERSION}" || { error "Falló instalación de Angular CLI"; return 1; }
  hash -r 2>/dev/null || true
  local installed
  installed="$(npm list -g --depth=0 @angular/cli 2>/dev/null | grep -oE '@angular/cli@[0-9]+\.[0-9]+\.[0-9]+' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
  if [ "$installed" = "$ANGULAR_CLI_VERSION" ]; then success "Angular CLI $installed instalado"
  else warn "Angular CLI no se pudo confirmar (detectado: ${installed:-ninguno})"; fi
}
# --- Capability: java -----------------------------------------------------
cap_version_java() { echo "$JAVA_VERSION"; }
cap_path_java()    { echo "$TOOLS_DIR/java"; }

ensure_java() {
  local required_major="$JAVA_VERSION" dest; dest="$(cap_path_java)"
  # Ya instalado por Odin aunque esta shell no tenga cargado el PATH todavía.
  if [ -x "$dest/bin/java" ]; then
    local ver; ver="$("$dest/bin/java" -version 2>&1 | head -n 1 || true)"
    case "$ver" in
      *\"${required_major}.*|*\"${required_major}\"*)
        success "Java ${ver} ya instalado por Odin ($dest)"
        prepend_path "$dest/bin"
        return 0
        ;;
    esac
  fi
  if command -v java >/dev/null 2>&1; then
    local ver; ver="$(java -version 2>&1 | head -n 1 || true)"
    case "$ver" in
      *\"${required_major}.*|*\"${required_major}\"*)
        success "Java encontrado: ${ver}"
        return 0
        ;;
    esac
    if cap_was_explicit java; then
      warn "El java del PATH (${ver}) no cumple el major pedido (${required_major}); se instala el gestionado por Odin."
    else
      warn "El java del PATH (${ver}) difiere del major objetivo (${required_major}); se instala el gestionado por Odin."
    fi
  fi
  local api_os api_arch archive ext
  case "$PLATFORM" in
    windows) api_os="windows"; ext="zip" ;;
    mac)     api_os="mac";     ext="tar.gz" ;;
    *)       api_os="linux";   ext="tar.gz" ;;
  esac
  case "$ARCH_NORM" in
    arm64) api_arch="aarch64" ;;
    *)     api_arch="x64" ;;
  esac
  local url="https://api.adoptium.net/v3/binary/latest/${required_major}/ga/${api_os}/${api_arch}/jdk/hotspot/normal/eclipse"
  local tmp="$TOOLS_DIR/java-download.${ext}"
  info "Descargando Java ${required_major} (Temurin, ${api_os}-${api_arch}) ..."
  rm -f "$tmp" 2>/dev/null || true
  download "$url" "$tmp" || { error "Falló descarga de Java"; return 1; }
  info "Extrayendo Java en $dest ..."
  rm -rf "$dest"; mkdir -p "$dest"
  if [ "$ext" = "zip" ]; then
    if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp" -d "$dest"
    elif command -v powershell.exe >/dev/null 2>&1; then
      powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$tmp" 2>/dev/null || echo "$tmp")' -DestinationPath '$(cygpath -w "$dest" 2>/dev/null || echo "$dest")'"
    else rm -f "$tmp"; error "Necesito unzip o PowerShell para extraer Java"; return 1; fi
  else
    tar -xzf "$tmp" -C "$dest"
  fi
  rm -f "$tmp"
  local inner; inner="$(find "$dest" -mindepth 1 -maxdepth 1 -type d | head -n 1 || true)"
  if [ -n "$inner" ] && [ -d "$inner/bin" ]; then
    local tmpdir="$TOOLS_DIR/.java-tmp"; rm -rf "$tmpdir"; mv "$inner" "$tmpdir"; rm -rf "$dest"; mv "$tmpdir" "$dest"
  fi
  local bin_dir="$dest/bin"
  if [ -d "$bin_dir" ]; then
    prepend_path "$bin_dir"
    persist_path "$(win_to_posix "$bin_dir")" "Java"
    export JAVA_HOME="$(win_to_posix "$dest")"
    local bashrc="$HOME/.bashrc" marker="# odin: JAVA_HOME"
    if [ -f "$bashrc" ] && ! grep -qF "$marker" "$bashrc"; then
      { echo ""; echo "$marker"; echo "export JAVA_HOME=\"$(win_to_posix "$dest")\""; } >> "$bashrc"
      success "JAVA_HOME configurado en ~/.bashrc"
    fi
    hash -r 2>/dev/null || true
    if command -v java >/dev/null 2>&1; then success "Java listo: $(java -version 2>&1 | head -n 1)"
    else warn "Java instalado en $dest pero no quedó en PATH. Revisá $bin_dir"; fi
  else
    error "No se encontró bin/java dentro de $dest"; return 1
  fi
}

# --- Capability: maven ------------------------------------------------------
cap_version_maven() { echo "$MAVEN_VERSION"; }
cap_path_maven()    { echo "$TOOLS_DIR/maven"; }

maven_ver() {
  "$1" -v 2>/dev/null | head -n 1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true
}

# Deja un Maven en el PATH (sesión + ~/.bashrc) y exporta MAVEN_HOME.
# Sin argumento usa el gestionado por Odin; con argumento, ese home (sistema).
maven_activate() {
  local dest="${1:-}"
  [ -n "$dest" ] || dest="$(cap_path_maven)"
  prepend_path "$dest/bin"
  persist_path "$(win_to_posix "$dest/bin")" "Maven"
  export MAVEN_HOME="$(win_to_posix "$dest")"
  local bashrc="$HOME/.bashrc" marker="# odin: MAVEN_HOME"
  if [ -f "$bashrc" ] && ! grep -qF "$marker" "$bashrc"; then
    { echo ""; echo "$marker"; echo "export MAVEN_HOME=\"$(win_to_posix "$dest")\""; } >> "$bashrc"
    success "MAVEN_HOME configurado en ~/.bashrc"
  fi
}

ensure_maven() {
  local dest; dest="$(cap_path_maven)"
  local bin_dir="$dest/bin"

  # Maven necesita un JDK: si esta shell no heredó JAVA_HOME, tomarlo del
  # Java gestionado por Odin.
  if [ -z "${JAVA_HOME:-}" ] && [ -d "$TOOLS_DIR/java/bin" ]; then
    export JAVA_HOME="$(win_to_posix "$TOOLS_DIR/java")"
  fi

  # Ya instalado por Odin aunque esta shell no tenga cargado el PATH todavía.
  local managed_mvn=""
  if [ -x "$bin_dir/mvn" ]; then managed_mvn="$bin_dir/mvn";
  elif [ -f "$bin_dir/mvn.cmd" ]; then managed_mvn="$bin_dir/mvn.cmd"; fi
  if [ -n "$managed_mvn" ]; then
    local ver; ver="$(maven_ver "$managed_mvn")"
    # Igualdad exacta: un prefijo aceptaría otra versión (3.9.1 vs 3.9.16).
    if [ "$ver" = "$MAVEN_VERSION" ]; then
      success "Maven $ver ya instalado por Odin ($dest)"
      maven_activate
      return 0
    fi
    info "Maven $ver difiere de $MAVEN_VERSION; se reinstala."
  fi

  # Maven de sistema: se acepta solo si es exactamente la versión objetivo.
  if command -v mvn >/dev/null 2>&1; then
    local mvn_path ver
    mvn_path="$(command -v mvn)"
    ver="$(maven_ver "$mvn_path")"
    if [ "$ver" = "$MAVEN_VERSION" ]; then
      success "Maven $ver encontrado: $mvn_path"
      # Dejar MAVEN_HOME exportado/persistido también en este camino: derivar
      # el home desde el binario (resolviendo symlinks) y confirmar que es un
      # home de Maven (tiene conf/ o boot/) antes de persistirlo.
      local resolved sys_home
      resolved="$(readlink -f "$mvn_path" 2>/dev/null || echo "$mvn_path")"
      sys_home="$(dirname "$(dirname "$resolved")")"
      if [ -d "$sys_home/conf" ] || [ -d "$sys_home/boot" ]; then
        maven_activate "$sys_home"
      else
        warn "No se pudo derivar MAVEN_HOME desde $mvn_path; revisá tu instalación de Maven de sistema."
      fi
      return 0
    fi
    info "Maven del sistema (${ver:-sin versión legible}) difiere de $MAVEN_VERSION; se instala el gestionado."
  fi

  local archive="apache-maven-${MAVEN_VERSION}-bin.tar.gz"
  local url="https://dlcdn.apache.org/maven/maven-3/${MAVEN_VERSION}/binaries/${archive}"
  local archive_url="https://archive.apache.org/dist/maven/maven-3/${MAVEN_VERSION}/binaries/${archive}"
  local tmp="$TOOLS_DIR/${archive}"
  info "Descargando Maven ${MAVEN_VERSION} desde Apache ..."
  rm -f "$tmp" 2>/dev/null || true
  if ! download "$url" "$tmp"; then
    # dlcdn solo conserva las últimas versiones por línea; el resto vive en archive.
    warn "dlcdn no respondió por ${MAVEN_VERSION}; probando archive.apache.org ..."
    rm -f "$tmp" 2>/dev/null || true
    download "$archive_url" "$tmp" || { error "Falló descarga de Maven $MAVEN_VERSION"; return 1; }
  fi

  info "Extrayendo Maven en $dest ..."
  rm -rf "$dest" "$TOOLS_DIR/apache-maven-${MAVEN_VERSION}"
  # Ruta relativa dentro del dir: en Windows/MSYS, un path con "C:/" hace que
  # GNU tar lo interprete como host remoto (mismo cuidado que en Kafka).
  if ! (cd "$TOOLS_DIR" && tar -xzf "$archive"); then
    rm -f "$tmp" 2>/dev/null || true
    error "No se pudo extraer Maven. Necesitás 'tar' (incluido en Git Bash)."
    return 1
  fi
  mv "$TOOLS_DIR/apache-maven-${MAVEN_VERSION}" "$dest"
  rm -f "$tmp"
  [ "$PLATFORM" = "windows" ] || chmod +x "$dest/bin/mvn" 2>/dev/null || true

  maven_activate
  hash -r 2>/dev/null || true
  if command -v mvn >/dev/null 2>&1; then
    success "Maven listo: $(mvn -v 2>/dev/null | head -n 1 | tr -d '\r')"
  else
    error "Maven instalado en $dest pero no quedó en PATH. Revisá $bin_dir"
    return 1
  fi
}

# --- Capability: awscli ---------------------------------------------------
cap_version_awscli() { echo "managed"; }
cap_path_awscli()    { echo "$TOOLS_DIR/python"; } # installed via python pip

ensure_awscli() {
  if command -v aws >/dev/null 2>&1 && aws --version >/dev/null 2>&1; then
    success "AWS CLI encontrado: $(aws --version 2>&1 | head -n 1)"
    return 0
  fi
  # Preferir el Python de Odin; en Windows `python3` suele ser el stub de
  # Microsoft Store ("Python was not found"), que esta en el PATH pero no corre.
  local py=""
  local cand
  for cand in "$TOOLS_DIR/python/python.exe" "$TOOLS_DIR/python/bin/python3" python3 python; do
    if [ -x "$cand" ] || command -v "$cand" >/dev/null 2>&1; then
      if "$cand" -V >/dev/null 2>&1; then py="$cand"; break; fi
    fi
  done
  [ -n "$py" ] || { error "Python no disponible para instalar awscli"; return 1; }
  info "Instalando AWS CLI (pip, usuario) ..."
  "$py" -m pip install --upgrade "awscli>=1.45.0" || { error "No se pudo instalar awscli"; return 1; }
  hash -r 2>/dev/null || true
  if command -v aws >/dev/null 2>&1; then success "AWS CLI listo: $(aws --version 2>&1 | head -n 1)"
  else warn "awscli instalado pero 'aws' no quedó en PATH (revisá Scripts/bin de Python)"; fi
}

# --- Capability: session-manager -----------------------------------------
cap_version_session_manager() { echo "latest"; }
cap_path_session_manager()    { echo "$TOOLS_DIR/session-manager-plugin"; }

ensure_session_manager() {
  if command -v session-manager-plugin >/dev/null 2>&1; then
    success "session-manager-plugin encontrado: $(command -v session-manager-plugin)"; return 0
  fi
  local dest; dest="$(cap_path_session_manager)"; mkdir -p "$dest"
  local sm_arch="$ARCH_NORM"; [ "$sm_arch" = "x64" ] && sm_arch="64bit" || sm_arch="arm64"
  if [ "$PLATFORM" = "windows" ]; then
    local url="https://s3.amazonaws.com/session-manager-downloads/plugin/latest/windows/SessionManagerPlugin.zip"
    local tmp="$dest/session-manager-plugin.zip"
    info "Descargando Session Manager Plugin (zip) ..."
    download "$url" "$tmp" || { error "Falló descarga de session-manager-plugin"; return 1; }
    info "Extrayendo Session Manager Plugin ..."
    if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp" -d "$dest"
    elif command -v powershell.exe >/dev/null 2>&1; then
      powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$tmp" 2>/dev/null || echo "$tmp")' -DestinationPath '$(cygpath -w "$dest" 2>/dev/null || echo "$dest")'"
    else rm -f "$tmp"; error "Necesito unzip o PowerShell"; return 1; fi
    rm -f "$tmp"
    # inner package.zip
    if [ -f "$dest/package.zip" ]; then
      if command -v unzip >/dev/null 2>&1; then unzip -qo "$dest/package.zip" -d "$dest"
      elif command -v powershell.exe >/dev/null 2>&1; then
        powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$dest/package.zip" 2>/dev/null || echo "$dest/package.zip")' -DestinationPath '$(cygpath -w "$dest" 2>/dev/null || echo "$dest")'"
      fi
    fi
    local p
    for p in "$dest/bin" "$dest" "$dest/SessionManagerPlugin/bin"; do
      if [ -f "$p/session-manager-plugin.exe" ]; then
        prepend_path "$p"; persist_path "$(win_to_posix "$p")" "Session Manager Plugin"; break
      fi
    done
  else
    # linux/mac simple fallback
    local os="linux"; [ "$PLATFORM" = "mac" ] && os="mac"
    local arch_tag="64bit"; [ "$ARCH_NORM" = "arm64" ] && arch_tag="arm64"
    local url="https://s3.amazonaws.com/session-manager-downloads/plugin/latest/${os}_${arch_tag}/session-manager-plugin.deb"
    warn "Instalación automática de session-manager-plugin en $PLATFORM no totalmente soportada en v1; instalalo manualmente si lo necesitás."
    return 0
  fi
  hash -r 2>/dev/null || true
  if command -v session-manager-plugin >/dev/null 2>&1; then success "session-manager-plugin listo"
  else warn "session-manager-plugin no quedó en PATH. Revisá $dest/bin"; fi
}

# --- Capability: kafka (server+ui artifacts) ------------------------------
cap_version_kafka() { echo "$KAFKA_VERSION"; }
cap_path_kafka()    { echo "$TOOLS_DIR/kafka"; }

ensure_kafka() {
  local dest; dest="$(cap_path_kafka)"
  local kafka_core="$dest/kafka-core" kafka_ui="$dest/kafka-ui"
  mkdir -p "$kafka_core" "$kafka_ui"
  local tgz="kafka_${SCALA_VERSION}-${KAFKA_VERSION}.tgz"
  local url="https://dlcdn.apache.org/kafka/${KAFKA_VERSION}/${tgz}"
  if [ ! -d "$kafka_core/bin" ]; then
    info "Instalando Kafka ${KAFKA_VERSION} ..."
    local tmp="$dest/$tgz"
    download "$url" "$tmp" || { error "Falló descarga de Kafka"; return 1; }
    tar -xzf "$tmp" -C "$dest"
    local extracted="$dest/kafka_${SCALA_VERSION}-${KAFKA_VERSION}"
    if [ -d "$extracted" ]; then rm -rf "$kafka_core"; mv "$extracted" "$kafka_core"; fi
    rm -f "$tmp"
    mkdir -p "$kafka_core/config/kraft"
    if [ -f "$kafka_core/config/server.properties" ] && [ ! -f "$kafka_core/config/kraft/server.properties" ]; then
      cp "$kafka_core/config/server.properties" "$kafka_core/config/kraft/server.properties"
    fi
    success "Kafka ${KAFKA_VERSION} instalado"
  else
    success "Kafka ya presente ($kafka_core)"
  fi
  if [ ! -f "$kafka_ui/main.jar" ]; then
    info "Instalando Kafdrop UI ${KAFDROP_VERSION} ..."
    download "https://github.com/obsidiandynamics/kafdrop/releases/download/${KAFDROP_VERSION}/kafdrop-${KAFDROP_VERSION}.jar" "$kafka_ui/main.jar" \
      || { error "Falló descarga de Kafdrop"; return 1; }
    success "Kafdrop UI ${KAFDROP_VERSION} instalado"
  else
    success "Kafdrop UI ya presente"
  fi
}
# --- Capability dispatch --------------------------------------------------
cap_norm() {
  case "$1" in
    aws|aws-cli) echo "awscli" ;;
    session-manager|session_manager|ssm) echo "session-manager" ;;
    angular|angular-cli|ng) echo "angular" ;;
    nodejs) echo "node" ;;
    mvn) echo "maven" ;;
    *) echo "$1" ;;
  esac
}

cap_version() {
  case "$1" in
    python) cap_version_python ;;
    node) cap_version_node ;;
    npm) cap_version_npm ;;
    angular) cap_version_angular ;;
    java) cap_version_java ;;
    maven) cap_version_maven ;;
    awscli) cap_version_awscli ;;
    session-manager) cap_version_session_manager ;;
    kafka) cap_version_kafka ;;
    *) echo "unknown" ;;
  esac
}

cap_path() {
  case "$1" in
    python) cap_path_python ;;
    node) cap_path_node ;;
    npm) cap_path_npm ;;
    angular) cap_path_angular ;;
    java) cap_path_java ;;
    maven) cap_path_maven ;;
    awscli) cap_path_awscli ;;
    session-manager) cap_path_session_manager ;;
    kafka) cap_path_kafka ;;
    *) echo "$TOOLS_DIR/$1" ;;
  esac
}

cap_ensure() {
  case "$1" in
    python) ensure_python ;;
    node) ensure_node ;;
    npm) ensure_npm ;;
    angular) ensure_angular ;;
    java) ensure_java ;;
    maven) ensure_maven ;;
    awscli) ensure_awscli ;;
    session-manager) ensure_session_manager ;;
    kafka) ensure_kafka ;;
    *) error "Capacidad desconocida: $1"; return 2 ;;
  esac
}

KNOWN_CAPS="python node npm angular java maven awscli session-manager kafka"

is_known_cap() {
  local c; for c in $KNOWN_CAPS; do [ "$c" = "$1" ] && return 0; done; return 1
}

# --- Ensure (modular, per-dep) --------------------------------------------
ensure_one() {
  local cap="$1" service="$2"
  local version path
  version="$(cap_version "$cap")"
  path="$(cap_path "$cap")"

  info "[$cap] asegurando (version objetivo: $version) para servicio '$service' ..."
  if cap_ensure "$cap"; then
    # upsert consumer only on success
    if reg_add_consumer "$cap" "$service" "$version" "$path"; then
      success "[$cap] OK (registrado: $service)"
      return 0
    else
      error "[$cap] instalado pero falló el registro de consumidor"
      return 1
    fi
  else
    error "[$cap] FALLÓ (servicio '$service' NO registrado para esta capacidad)"
    return 1
  fi
}

# --- Release (desregistrar + GC) -----------------------------------------
release_service() {
  local service="$1"
  info "Liberando consumidor '$service' ..."
  local f cap count
  local -a removed=() kept=() gc_failed=()

  # 1) desmarcar de inmediato en todas las deps
  for f in "$STATE_DIR"/*.state; do
    [ -f "$f" ] || continue
    cap="$(basename "$f" .state)"
    if reg_list_consumers "$cap" | grep -qFx "$service"; then
      reg_remove_consumer "$cap" "$service"
      info "[$cap] consumidor '$service' desregistrado"
    fi
  done

  # 2) garbage-collect deps sin consumidores
  for f in "$STATE_DIR"/*.state; do
    [ -f "$f" ] || continue
    cap="$(basename "$f" .state)"
    count="$(reg_consumer_count "$cap")"
    if [ "${count:-0}" -eq 0 ]; then
      local path; path="$(reg_get_field "$cap" path)"
      if [ -n "$path" ] && [ -e "$path" ]; then
        info "[$cap] sin consumidores -> eliminando $path"
        if rm -rf "$path"; then
          rm -f "$f"
          removed+=("$cap")
          success "[$cap] eliminado"
        else
          gc_failed+=("$cap")
          warn "[$cap] sin consumidores pero no se pudo borrar $path (se reintentará en próxima corrida)"
        fi
      else
        rm -f "$f"
        removed+=("$cap")
      fi
    else
      local who; who="$(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//')"
      kept+=("$cap(usado por: $who)")
    fi
  done

  echo
  info "Resumen release '$service':"
  echo "  eliminadas: ${removed[*]:-ninguna}"
  echo "  conservadas: ${kept[*]:-ninguna}"
  echo "  fallos GC: ${gc_failed[*]:-ninguno}"
  [ "${#gc_failed[@]}" -eq 0 ]
}

list_state() {
  info "Estado de dependencias (ODIN_HOME=$ODIN_HOME)"
  local f cap ver path count who
  local any=0
  for f in "$STATE_DIR"/*.state; do
    [ -f "$f" ] || continue
    any=1
    cap="$(basename "$f" .state)"
    ver="$(reg_get_field "$cap" version)"
    path="$(reg_get_field "$cap" path)"
    count="$(reg_consumer_count "$cap")"
    who="$(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//')"
    printf '  - %-16s version=%-10s consumers=%s path=%s\n' "$cap" "${ver:-?}" "${who:-none}" "${path:-?}"
  done
  [ "$any" -eq 1 ] || echo "  (sin registros)"
}

usage() {
  cat <<EOF
Odin - shared devtool bootstrap/runtime manager (v$ODIN_VERSION)

Uso:
  bash <(curl -fsSL --ssl-no-revoke <url>/install.sh)
    └─ sin argumentos: instala el comando 'odin' y lo deja listo en la terminal
       (no instala Python/Java/etc.: eso es --need, vía Horus/Ares o a mano)
  install.sh --service <name> --need python,node,npm,...
  install.sh --service <name> --need python:3.14.10,java:26
  install.sh --service <name> --release
  install.sh --list
  install.sh --services
  install.sh --version

Opciones:
  --service <name>     Nombre del consumidor (ej: horus-devtool, ares-devtool).
                       Con 'odin install', si omitís --service se usa 'cli'.
  --need <caps>        Capacidades separadas por coma (o repetir flag).
                       Forma 'cap:versión' (ej: python:3.14.10, java:26):
                       instala esa versión y la deja pineada en
                       ~/.odin/toolchain.local.env (sin tocar el repo).
  --release            Desregistra el servicio y hace GC de deps sin consumidores
  --list               Muestra estado/consumidores (solo lo instalado)
  --services           Lista las capacidades conocidas: versión objetivo
                       resuelta, destino, instalada/consumidores
  --version            Imprime la versión de Odín
  install              Subcomando alias del modo --need (para 'odin install …')
  -h, --help           Ayuda

Entorno:
  ODIN_NO_RELOAD=1     En modo standalone, no abrir una shell nueva al final

Capacidades: $KNOWN_CAPS

Precedencia de versión: cap:versión > ODIN_<CAP>_VERSION > pin local
(~/.odin/toolchain.local.env) > toolchain.env del repo (master).
EOF
}

print_version() {
  printf 'odin %s\n' "$ODIN_VERSION"
}

ensure_odin_wrapper() {
  # Genera ~/.odin/bin/odin (wrapper mínimo que ejecuta master) y lo deja
  # en el PATH persistido. Idempotente.
  local bin_dir="$ODIN_HOME/bin" wrapper="$ODIN_HOME/bin/odin"
  mkdir -p "$bin_dir"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' '# Generado por Odin: ejecuta siempre el install.sh de master.'
    printf 'ODIN_INSTALL_URL="${ODIN_INSTALL_URL:-%s}"\n' "$ODIN_INSTALL_URL"
    printf '%s\n' 'exec bash <(curl -fsSL --ssl-no-revoke "$ODIN_INSTALL_URL") "$@"'
  } > "$wrapper"
  chmod +x "$wrapper" 2>/dev/null || true
  prepend_path "$(win_to_posix "$bin_dir")"
  persist_path "$(win_to_posix "$bin_dir")" "bin"
}

list_services() {
  info "Servicios de Odín (ODIN_HOME=$ODIN_HOME, v$ODIN_VERSION)"
  local cap ver path state who installed
  for cap in $KNOWN_CAPS; do
    ver="$(cap_version "$cap")"
    path="$(cap_path "$cap")"
    if [ -f "$(reg_file "$cap")" ]; then
      state="$(reg_get_field "$cap" version)"
      who="$(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//')"
      installed="instalado (registrado: ${state:-?}; consumidores: ${who:-ninguno})"
    else
      installed="no instalado"
    fi
    printf '  - %-16s version=%-12s path=%-55s %s\n' "$cap" "${ver}" "$path" "$installed"
  done
  # Origen de la versión resuelta (para que se entienda el pin local).
  if [ -f "$TOOLCHAIN_LOCAL_FILE" ]; then
    info "Pin local activo: $TOOLCHAIN_LOCAL_FILE"
  fi
}

# --- Args / main ----------------------------------------------------------
SERVICE=""
RELEASE=0
LIST=0
SHOW_SERVICES=0
SHOW_VERSION=0
declare -a NEEDS=()
declare -a NEED_VERSIONS=()

while [ $# -gt 0 ]; do
  case "$1" in
    install) shift ;;
    --service) SERVICE="${2:-}"; shift 2 ;;
    --service=*) SERVICE="${1#*=}"; shift ;;
    --need)
      IFS=',' read -r -a _parts <<< "${2:-}"
      for _p in "${_parts[@]}"; do
        NEEDS+=("$_p")
        NEED_VERSIONS+=("")
      done
      shift 2 ;;
    --need=*)
      IFS=',' read -r -a _parts <<< "${1#*=}"
      for _p in "${_parts[@]}"; do
        NEEDS+=("$_p")
        NEED_VERSIONS+=("")
      done
      shift ;;
    --release) RELEASE=1; shift ;;
    --list) LIST=1; shift ;;
    --services) SHOW_SERVICES=1; shift ;;
    --version) SHOW_VERSION=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      # Token suelto con forma capacidad[:versión] (p. ej. tras `odin install`):
      # se interpreta como --need. Ej: odin install python:3.14.10
      case "$1" in
        *:*|python|node|npm|angular|java|maven|awscli|aws|aws-cli|session-manager|ssm|kafka|mvn|nodejs|ng)
          NEEDS+=("$1"); NEED_VERSIONS+=(""); shift ;;
        *) error "Argumento desconocido: $1"; usage; exit 2 ;;
      esac
      ;;
  esac
done

maybe_reload_shell() {
  # Dejar el PATH recién persistido activo en ESTA terminal sin pedirle al
  # usuario un `source ~/.bashrc` a mano. Solo en corrida interactiva
  # standalone (stdin+stdout TTY); nunca vía `curl | bash` (stdin es pipe)
  # ni cuando lo invoca Horus/Ares como proceso hijo (--need/--release).
  if [ -t 0 ] && [ -t 1 ] && [ -z "${ODIN_NO_RELOAD:-}" ]; then
    info "Abriendo una nueva shell con 'odin' listo..."
    exec "${SHELL:-bash}" -i
  fi
  echo
  echo "Siguientes pasos:"
  echo "  source ~/.bashrc          # cargar el PATH de Odin en esta terminal"
  echo "  odin --version            # verificar el comando"
  echo "  odin --services           # ver qué puede instalar Odín"
}

install_standalone() {
  # Modo sin argumentos: solo disponibiliza el comando `odin`. No instala
  # ningún runtime (eso es --need, vía Horus/Ares o directamente).
  info "Instalando el comando 'odin'..."
  ensure_odin_wrapper
  hash -r 2>/dev/null || true
  if command -v odin >/dev/null 2>&1; then
    success "odin listo: $(command -v odin)"
  else
    warn "El wrapper quedó en $ODIN_HOME/bin/odin; se activa con la shell nueva (abajo)."
  fi
  echo
  success "Odin (comando) instalado. Los runtimes se instalan con: odin install --need <caps>"
  maybe_reload_shell
}

main() {
  printf '\n%s=== Odin bootstrap (%s/%s) ===%s\n\n' "$C_CYAN" "$PLATFORM" "$ARCH_NORM" "$C_RESET"
  info "ODIN_HOME: $ODIN_HOME"
  info "Tools: $TOOLS_DIR"
  echo

  # Sin argumentos (one-liner pelado): solo el comando `odin`.
  # No confunde con Horus/Ares: ellos siempre pasan --service/--need/--release
  # y nunca llegan acá.
  if [ -z "$SERVICE" ] && [ "$RELEASE" -eq 0 ] && [ "$LIST" -eq 0 ] \
    && [ "$SHOW_SERVICES" -eq 0 ] && [ "$SHOW_VERSION" -eq 0 ] \
    && [ "${#NEEDS[@]}" -eq 0 ]; then
    install_standalone
    exit 0
  fi

  if [ "$SHOW_VERSION" -eq 1 ]; then
    print_version
    exit 0
  fi

  if [ "$SHOW_SERVICES" -eq 1 ]; then
    list_services
    exit 0
  fi

  if [ "$LIST" -eq 1 ]; then
    list_state
    exit 0
  fi

  # En modo CLI (`odin install …`) el consumidor default es 'cli'.
  if [ -z "$SERVICE" ] && [ "${#NEEDS[@]}" -gt 0 ]; then
    # Solo si la corrida parece interactiva/CLI: se distingue por tener
    # NEEDS sin --service explícito. Horus/Ares siempre pasan --service.
    SERVICE="cli"
  fi
  [ -n "$SERVICE" ] || { error "--service es obligatorio"; usage; exit 2; }

  if [ "$RELEASE" -eq 1 ]; then
    release_service "$SERVICE"
    exit $?
  fi

  [ "${#NEEDS[@]}" -gt 0 ] || { error "--need es obligatorio (o usá --release)"; usage; exit 2; }

  # normalize + validate (con soporte capacidad:versión)
  local -a caps=()
  local -a pinned_caps=()
  local n c req_ver
  local i=0
  for n in "${NEEDS[@]}"; do
    n="$(echo "$n" | tr -d '[:space:]')"
    req_ver="${NEED_VERSIONS[$i]:-}"
    i=$((i + 1))
    [ -n "$n" ] || continue
    # Forma cap:versión
    case "$n" in
      *:*)
        req_ver="${n#*:}"
        n="${n%%:*}"
        ;;
    esac
    c="$(cap_norm "$n")"
    if ! is_known_cap "$c"; then
      error "Capacidad desconocida: '$n' (conocidas: $KNOWN_CAPS)"
      exit 2
    fi
    # Deduplicar: si la misma capacidad viene dos veces, gana la última
    # mención con versión (o la única con versión).
    local kept=() kc
    for kc in ${caps[@]+"${caps[@]}"}; do
      [ "$kc" != "$c" ] && kept+=("$kc")
    done
    caps=(${kept[@]+"${kept[@]}"})
    caps+=("$c")
    if [ -n "$req_ver" ]; then
      if ! set_cap_version "$c" "$req_ver"; then
        warn "La capacidad '$c' no acepta versión por argumento (se ignora :$req_ver; usa el toolchain/env)."
      else
        pinned_caps+=("$c")
      fi
    fi
  done

  # Dejar siempre el wrapper `odin` disponible (idempotente).
  ensure_odin_wrapper

  info "Servicio: $SERVICE"
  info "Capacidades solicitadas: ${caps[*]}"
  if [ "${#pinned_caps[@]}" -gt 0 ]; then
    info "Versiones pineadas en esta corrida: ${pinned_caps[*]} (se guardan en $TOOLCHAIN_LOCAL_FILE)"
  fi
  echo

  local -a ok=() failed=()
  for c in "${caps[@]}"; do
    echo
    if ensure_one "$c" "$SERVICE"; then
      ok+=("$c")
      # Persistir el pin local solo si instaló bien (nunca tocar toolchain del repo).
      if cap_was_explicit "$c"; then
        local _ev=""
        _ev="$(cap_explicit_version "$c")"
        [ -n "$_ev" ] && set_local_pin "$c" "$_ev"
      fi
    else
      failed+=("$c")
    fi
  done

  echo
  info "=== Resumen ==="
  echo "  servicio:  $SERVICE"
  echo "  ok:        ${ok[*]:-ninguno}"
  echo "  fallidos:  ${failed[*]:-ninguno}"
  echo
  if [ "${#failed[@]}" -gt 0 ]; then
    error "Completado con fallos (${#failed[@]}). Revisá los mensajes arriba."
    exit 1
  fi
  success "Todo OK. El entorno está listo para '$SERVICE'."
}

main "$@"
