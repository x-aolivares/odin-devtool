#!/usr/bin/env bash
# Odin - shared devtool bootstrap/runtime manager (source of truth)
# Usage:
#   bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh)
#     └─ sin argumentos: instala el comando `odin` y lo deja listo en la terminal
#   odin install python:3.15.3
#   odin install python:3.15.3,awscli:1.48.15
#   install.sh --service <name> --need python,node,...          (Horus/Ares)
#   install.sh --service <name> --need python:3.14.10,java:26
#   install.sh --service <name> --release
#   install.sh --list
#   install.sh --dependencies
#   install.sh --services
#   install.sh --version
#
# Variables opcionales:
#   ODIN_NO_RELOAD=1   no abrir una shell interactiva nueva tras instalar el
#                      comando `odin` (modo standalone)
#   --remote           (install/uninstall) refresca Odín desde master antes
#                      de actuar: baja el install.sh remoto y se re-ejecuta
#                      con los mismos argumentos (toolchain + módulos nuevos)
set -uo pipefail

ODIN_VERSION="0.1.6"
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

# --- --remote: refrescar desde master ANTES de cargar módulos -------------
# Si la corrida trae --remote, se baja el install.sh remoto (misma URL base)
# y se re-ejecuta con los argumentos originales. Así toolchain, módulos y
# entrypoint son siempre los de master, y la acción (install/uninstall) corre
# ya con el código actualizado. Sin --remote no se toca nada de esto.
odin_maybe_remote_refresh() {
  local has_remote=0 a
  for a in "$@"; do [ "$a" = "--remote" ] && has_remote=1; done
  [ "$has_remote" -eq 1 ] || return 0

  # Evitar loop infinito: la re-ejecución ya viene refrescada.
  [ "${ODIN_REMOTE_REFRESHED:-0}" = "1" ] && return 0

  command -v curl >/dev/null 2>&1 || {
    printf '%s[err]%s  --remote necesita curl para refrescar Odín desde %s\n' "$C_RED" "$C_RESET" "$ODIN_INSTALL_URL" >&2
    exit 1
  }

  local -a _auth=()
  case "$ODIN_INSTALL_URL" in
    *raw.githubusercontent.com*)
      if [ -n "${GITHUB_TOKEN:-}" ]; then
        _auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
      elif [ -n "${GH_TOKEN:-}" ]; then
        _auth=(-H "Authorization: Bearer $GH_TOKEN")
      fi
      ;;
  esac

  printf '%s[odin]%s Refrescando Odín desde master (--remote) ...\n' "$C_CYAN" "$C_RESET"
  local tmp
  tmp="$(mktemp "${ODIN_HOME}/install-remote.XXXXXX.sh")"
  if ! curl -fsSL --ssl-no-revoke "${_auth[@]}" -o "$tmp" "$ODIN_INSTALL_URL"; then
    printf '%s[err]%s  No se pudo refrescar Odín desde %s\n' "$C_RED" "$C_RESET" "$ODIN_INSTALL_URL" >&2
    rm -f "$tmp"
    exit 1
  fi
  # Quitar --remote: la corrida refrescada ya es la versión de master.
  local -a _args=()
  for a in "$@"; do [ "$a" != "--remote" ] && _args+=("$a"); done
  ODIN_REMOTE_REFRESHED=1 exec bash "$tmp" "${_args[@]}"
}

odin_maybe_remote_refresh "$@"

# --- Módulos (lib/) -------------------------------------------------------
# install.sh sigue siendo el ÚNICO entrypoint público: Horus/Ares lo
# descargan por curl y ejecutan `--service/--need/--release` sin cambios.
# Al correr desde el repo, los módulos se cargan desde ./lib. Al venir por
# one-liner (`bash <(curl …)`), no hay repo local: cada módulo se baja desde
# la misma base remota que el propio install.sh. En ambos casos el resultado
# es idéntico; si un módulo no se puede cargar, se aborta — nunca a medias.
ODIN_MODULES="lib/common.sh lib/toolchain.sh lib/path.sh lib/external.sh lib/registry.sh lib/versions.sh lib/repos.sh lib/caps/python.sh lib/caps/node.sh lib/caps/java.sh lib/caps/maven.sh lib/caps/awscli.sh lib/caps/session-manager.sh lib/caps/kafka.sh lib/dispatch.sh lib/ensure.sh lib/release.sh lib/uninstall.sh lib/report.sh lib/cli.sh"

odin_load_modules() {
  local src_dir="" mod base
  case "${BASH_SOURCE[0]:-}" in
    ''|/dev/fd/*|*/fd/*) ;;
    *)
      local d
      d="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
      [ -n "$d" ] && [ -d "$d/lib/caps" ] && src_dir="$d"
      ;;
  esac
  if [ -z "$src_dir" ] && [ -d "./lib/caps" ]; then
    src_dir="$(pwd)"
  fi
  # Base remota = directorio del propio install.sh (…/master/), para que un
  # ODIN_INSTALL_URL custom (fork/rama) traiga los módulos de esa misma ref.
  base="${ODIN_INSTALL_URL%/*}"
  for mod in $ODIN_MODULES; do
    if [ -n "$src_dir" ] && [ -f "$src_dir/$mod" ]; then
      # shellcheck disable=SC1090
      . "$src_dir/$mod"
    elif command -v curl >/dev/null 2>&1; then
      # Repos privados: propagar el token SOLO si ya está en el entorno.
      # (El primer curl lo trae el usuario; estos módulos son llamadas hijas.)
      local -a _auth=()
      case "$base/$mod" in
        *raw.githubusercontent.com*)
          if [ -n "${GITHUB_TOKEN:-}" ]; then
            _auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
          elif [ -n "${GH_TOKEN:-}" ]; then
            _auth=(-H "Authorization: Bearer $GH_TOKEN")
          fi
          ;;
      esac
      # shellcheck disable=SC1090
      . <(curl -fsSL --ssl-no-revoke "${_auth[@]}" "$base/$mod") || {
        printf '%s[err]%s  No se pudo cargar el módulo %s desde %s/%s
' "$C_RED" "$C_RESET" "$mod" "$base" >&2
        exit 1
      }
    else
      printf '%s[err]%s  Falta el módulo %s y no hay curl para descargarlo (¿repo incompleto?)
' "$C_RED" "$C_RESET" "$mod" >&2
      exit 1
    fi
  done
}

odin_load_modules

# Migra el consumidor legado 'cli' (instalaciones manuales viejas) a 'user'.
reg_migrate_legacy_user

# --- Args / main ----------------------------------------------------------
SERVICE=""
RELEASE=0
LIST=0
SHOW_SERVICES=0
SHOW_DEPENDENCIES=0
SHOW_VERSION=0
DO_UNINSTALL=0
UNINSTALL_ALL=0
UNINSTALL_PURGE=0
UNINSTALL_TARGET=""
UNINSTALL_FORCE=0
UNINSTALL_MODE=""
UNINSTALL_SERVICE="user"
INSTALL_MODE=""
INSTALL_ALL=0
DO_SWITCH=0
DO_UPDATE=0
SWITCH_TARGET=""
DO_README=0
README_PROJECT="odin"
README_FILE="README.md"
README_OPEN=0
DO_OPEN=0
OPEN_PROJECT="odin"
OPEN_PRINT=0
OPEN_PATH="" 
declare -a NEEDS=()
declare -a NEED_VERSIONS=()

while [ $# -gt 0 ]; do
  case "$1" in
    uninstall|remove)
      DO_UNINSTALL=1
      shift
      # Consume flags y argumentos de destino de esta misma línea.
      # Modos:
      #   odin uninstall <deps>                          -> dependencias de 'user'
      #   odin uninstall --dependencies <deps>|--all    -> idem, explícito
      #     (singular: --dependency)
      #   odin uninstall --services <svcs>|--all        -> libera esos servicios
      #     de todas sus dependencias (singular: --service)
      #   odin uninstall --service <svc> <deps>        -> dependencias de ese svc
      #   odin uninstall odin [--purge]                -> el propio Odín
      while [ $# -gt 0 ]; do
        case "$1" in
          odin|Odin|ODIN) UNINSTALL_TARGET="odin"; shift ;;
          --dependencies|--dependency)
            DO_UNINSTALL=1; UNINSTALL_MODE="dependencies"; shift ;;
          --dependencies=*|--dependency=*)
            DO_UNINSTALL=1; UNINSTALL_MODE="dependencies"
            case "${1#*=}" in
              "") ;;
              *) UNINSTALL_TARGET="${1#*=}" ;;
            esac
            shift ;;
          --services|--service)
            # --service acepta valor (nombre|lista); --services también, y
            # como plural puede venir sin valor (modo servicios + --all/destino).
            if [ "$1" = "--services" ]; then
              DO_UNINSTALL=1; UNINSTALL_MODE="services"; shift
            else
              [ $# -ge 2 ] || { error "--service para uninstall requiere un nombre"; usage; exit 2; }
              DO_UNINSTALL=1; UNINSTALL_MODE="service"; UNINSTALL_SERVICE="$2"; shift 2
            fi ;;
          --services=*) DO_UNINSTALL=1; UNINSTALL_MODE="services"; UNINSTALL_TARGET="${1#*=}"; shift ;;
          --service=*)
            DO_UNINSTALL=1
            UNINSTALL_MODE="service"
            UNINSTALL_SERVICE="${1#*=}"; shift ;;
          --all) UNINSTALL_ALL=1; shift ;;
          --purge) UNINSTALL_PURGE=1; shift ;;
          --remote) shift ;;  # ya refrescado arriba; se tolera repetido
          --force|-f) UNINSTALL_FORCE=1; shift ;;
          --) shift; break ;;
          -*) error "Flag desconocida para uninstall: $1"; usage; exit 2 ;;
          *)
            # Destino posicional: en modo services son nombres de servicio;
            # en el resto (default/dependencies/service) son dependencias.
            if [ -n "$UNINSTALL_TARGET" ] && [ "$UNINSTALL_TARGET" != "odin" ]; then
              UNINSTALL_TARGET="${UNINSTALL_TARGET},$1"
            else
              UNINSTALL_TARGET="$1"
              # Sin modo explícito, un token suelto sigue siendo dependencia.
              if [ -z "$UNINSTALL_MODE" ]; then UNINSTALL_MODE="dependencies"; fi
            fi
            shift ;;
        esac
      done
      break ;;
    readme)
      DO_README=1
      shift
      # odin readme [--open] [proyecto] [archivo]  (archivo default README.md)
      while [ $# -gt 0 ]; do
        case "$1" in
          --open) README_OPEN=1; shift ;;
          --remote) shift ;;  # ya refrescado arriba
          odin|odin-devtool|horus|horus-devtool|ares|ares-devtool)
            README_PROJECT="$(normalize_project "$1")"; shift ;;
          -*) error "Flag desconocida para readme: $1"; usage; exit 2 ;;
          *) README_FILE="$1"; shift ;;
        esac
      done
      break ;;
    open)
      DO_OPEN=1
      shift
      # odin open [proyecto] [--print] [--path <ruta>]  (proyecto default: odin)
      while [ $# -gt 0 ]; do
        case "$1" in
          --print) OPEN_PRINT=1; shift ;;
          --path) OPEN_PATH="${2:-}"; shift 2 ;;
          --path=*) OPEN_PATH="${1#*=}"; shift ;;
          odin|odin-devtool|horus|horus-devtool|ares|ares-devtool)
            OPEN_PROJECT="$(normalize_project "$1")"; shift ;;
          --remote) shift ;;  # ya refrescado arriba
          -*) error "Flag desconocida para open: $1"; usage; exit 2 ;;
          *) error "Proyecto desconocido para open: '$1' (conocidos: $KNOWN_PROJECTS)"; usage; exit 2 ;;
        esac
      done
      break ;;
    update)
      # `odin update`: baja install.sh de master y lo ejecuta standalone
      # (sin args): regenera wrapper, odin.cmd y función de shell. No toca
      # dependencias ya instaladas. Vía el wrapper normal ya venimos de
      # master; esto garantiza el comando recién publicado en el remoto.
      DO_UPDATE=1
      shift
      while [ $# -gt 0 ]; do
        case "$1" in
          --remote|--force|-f) shift ;;
          -*) error "Flag desconocida para update: $1"; usage; exit 2 ;;
          *) error "Argumento desconocido para update: '$1'"; usage; exit 2 ;;
        esac
      done
      break ;;
    switch)
      DO_SWITCH=1
      shift
      # odin switch --dependencies <dep>:<versión>[,...]  (sin descargar)
      while [ $# -gt 0 ]; do
        case "$1" in
          --dependencies|--dependency) shift ;;
          --remote) shift ;;  # ya refrescado arriba
          --) shift; break ;;
          -*) error "Flag desconocida para switch: $1"; usage; exit 2 ;;
          *)
            if [ -n "$SWITCH_TARGET" ]; then
              SWITCH_TARGET="${SWITCH_TARGET},$1"
            else
              SWITCH_TARGET="$1"
            fi
            shift ;;
        esac
      done
      break ;;
    install)
      # Forma corta declarativa: odin install python:3.15.3[,awscli:1.48.15]
      #   odin install --dependencies --all [--remote]
      # Los tokens que siguen se parsean abajo como dependencias sueltas,
      # salvo los dedicados --dependencies/--dependency/--all/--remote.
      INSTALL_MODE="dependencies"
      shift
      while [ $# -gt 0 ]; do
        case "$1" in
          --dependencies|--dependency) INSTALL_MODE="dependencies"; shift ;;
          --dependencies=*|--dependency=*)
            INSTALL_MODE="dependencies"
            case "${1#*=}" in
              "") ;;
              *)
                IFS=',' read -r -a _parts <<< "${1#*=}"
                for _p in "${_parts[@]}"; do NEEDS+=("$_p"); NEED_VERSIONS+=(""); done ;;
            esac
            shift ;;
          --all) INSTALL_ALL=1; shift ;;
          --remote) shift ;;
          --service|--service=*) break ;;  # lo resuelve el parser externo
          -*) error "Flag desconocida para install: $1"; usage; exit 2 ;;
          *)
            IFS=',' read -r -a _parts <<< "$1"
            for _p in "${_parts[@]}"; do NEEDS+=("$_p"); NEED_VERSIONS+=(""); done
            shift ;;
        esac
      done
      break ;;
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
    --force|-f) UNINSTALL_FORCE=1; shift ;;
    --purge) UNINSTALL_PURGE=1; shift ;;
    --list) LIST=1; shift ;;
    --dependencies) SHOW_DEPENDENCIES=1; shift ;;
    --remote) shift ;;  # ya refrescado arriba; se tolera suelto
    --services) SHOW_SERVICES=1; shift ;;
    --version) SHOW_VERSION=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      # Token suelto: dependencia[:versión] o lista separada por comas.
      # Ej: odin install python:3.15.3,awscli:1.48.15
      case "$1" in
        *:*|python|node|npm|angular|java|maven|awscli|aws_cli|aws|aws-cli|session-manager|ssm|kafka|mvn|nodejs|ng)
          IFS=',' read -r -a _parts <<< "$1"
          for _p in "${_parts[@]}"; do
            NEEDS+=("$_p")
            NEED_VERSIONS+=("")
          done
          shift ;;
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
  echo "  odin --dependencies       # ver qué puede instalar Odín"
  echo "  odin --services           # ver los devtools registrados"
  echo "  odin uninstall <dep>      # quitar una dependencia instalada a mano"
}

install_standalone() {
  # Modo sin argumentos: solo disponibiliza el comando `odin`. No instala
  # ningún runtime (eso es --need, vía Horus/Ares o directamente).
  info "Instalando el comando 'odin'..."
  ensure_odin_wrapper
  # Si estamos corriendo desde un clon local, registrar su ruta (odin open).
  case "${BASH_SOURCE[0]:-}" in
    ''|/dev/fd/*|*/fd/*) ;;
    *)
      local _d
      _d="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
      [ -n "$_d" ] && [ -f "$_d/toolchain.env" ] && register_repo odin "$_d"
      ;;
  esac
  hash -r 2>/dev/null || true
  if command -v odin >/dev/null 2>&1; then
    success "odin listo: $(command -v odin)"
  else
    warn "El wrapper quedó en $ODIN_HOME/bin/odin; se activa con la shell nueva (abajo)."
  fi
  echo
  success "Odin (comando) instalado. Las dependencias se instalan con: odin install <dep>[:<versión>]"
  maybe_reload_shell
}

main() {
  printf '\n%s=== Odin bootstrap (%s/%s) ===%s\n\n' "$C_CYAN" "$PLATFORM" "$ARCH_NORM" "$C_RESET"
  info "ODIN_HOME: $ODIN_HOME"
  info "Tools: $TOOLS_DIR"
  echo

  # `odin readme [proyecto]`: ver el README del proyecto, centralizado.
  if [ "$DO_README" -eq 1 ]; then
    ensure_odin_wrapper
    if [ "$README_OPEN" -eq 1 ]; then
      show_readme "$README_PROJECT" "$README_FILE" "--open"
    else
      show_readme "$README_PROJECT" "$README_FILE"
    fi
    exit $?
  fi

  # `odin open [proyecto] [--print] [--path <ruta>]`: navega al repo clonado.
  if [ "$DO_OPEN" -eq 1 ]; then
    ensure_odin_wrapper
    if [ "$OPEN_PRINT" -eq 1 ]; then
      if [ -n "$OPEN_PATH" ]; then
        open_repo "$OPEN_PROJECT" --print --path "$OPEN_PATH"
      else
        open_repo "$OPEN_PROJECT" --print
      fi
    else
      if [ -n "$OPEN_PATH" ]; then
        open_repo "$OPEN_PROJECT" --path "$OPEN_PATH"
      else
        open_repo "$OPEN_PROJECT"
      fi
    fi
    exit $?
  fi

  # `odin update`: reejecuta el install.sh remoto de master (solo comando).
  if [ "$DO_UPDATE" -eq 1 ]; then
    if [ "${ODIN_UPDATE_REFRESHED:-0}" = "1" ]; then
      install_standalone
      exit 0
    fi
    local _upd_tmp
    _upd_tmp="$(mktemp "$ODIN_HOME/install-update.XXXXXX.sh")"
    download "$ODIN_INSTALL_URL" "$_upd_tmp" || { error "No se pudo descargar $ODIN_INSTALL_URL para actualizar"; exit 1; }
    info "Actualizando el comando 'odin' desde master ..."
    ODIN_UPDATE_REFRESHED=1 exec bash "$_upd_tmp"
  fi

  # `odin switch --dependencies dep:versión`: cambia la versión activa sin
  # descargar (solo re-apunta current + .state + pin local).
  if [ "$DO_SWITCH" -eq 1 ]; then
    if [ -z "$SWITCH_TARGET" ]; then
      error "Uso: odin switch --dependencies <dep>:<versión>[,<dep>:<versión>...]"
      usage
      exit 2
    fi
    switch_dependencies "$SWITCH_TARGET" "user"
    exit $?
  fi

  # `odin uninstall …`: desinstala dependencias a mano o el propio Odín.
  # Va antes del gate standalone para que el one-liner pelado no lo capture.
  if [ "$DO_UNINSTALL" -eq 1 ]; then
    if [ "$UNINSTALL_TARGET" = "odin" ]; then
      uninstall_odin_itself "$UNINSTALL_PURGE"
      exit $?
    fi
    if [ "$UNINSTALL_MODE" = "services" ] || { [ "$UNINSTALL_MODE" = "service" ] && [ -z "$UNINSTALL_TARGET" ] && [ "$UNINSTALL_ALL" -eq 0 ]; }; then
      # --services <nombres>|--all  |  --service <nombre> (sin deps: ese servicio, todo)
      if [ "$UNINSTALL_MODE" = "service" ]; then
        uninstall_services "$UNINSTALL_SERVICE"
      elif [ "$UNINSTALL_ALL" -eq 1 ]; then
        uninstall_services ""
      else
        uninstall_services "$UNINSTALL_TARGET"
      fi
      exit $?
    fi
    if [ "$UNINSTALL_ALL" -eq 1 ]; then
      uninstall_deps_for_service "" "$UNINSTALL_SERVICE"
      exit $?
    fi
    if [ -z "$UNINSTALL_TARGET" ]; then
      error "Uso: odin uninstall [--dependencies|--services] [--all|<destinos>] [--service <nombre>] | odin [--purge]"
      usage
      exit 2
    fi
    uninstall_deps_for_service "$UNINSTALL_TARGET" "$UNINSTALL_SERVICE"
    exit $?
  fi

  # `odin install --dependencies --all [--remote]`: todas las del toolchain.
  # --remote ya se resolvió arriba (refresco + re-ejecución); acá solo se
  # expande --all a las conocidas, respetando pins locales y ODIN_* (las
  # versiones explícitas por argumento, si las hay, ya quedaron aplicadas).
  if [ "$INSTALL_ALL" -eq 1 ]; then
    local _c
    for _c in $KNOWN_CAPS; do
      NEEDS+=("$_c"); NEED_VERSIONS+=("")
    done
  fi

  # Sin argumentos (one-liner pelado): solo el comando `odin`.
  # No confunde con Horus/Ares: ellos siempre pasan --service/--need/--release
  # y nunca llegan acá.
  if [ -z "$SERVICE" ] && [ "$RELEASE" -eq 0 ] && [ "$LIST" -eq 0 ] \
    && [ "$SHOW_SERVICES" -eq 0 ] && [ "$SHOW_DEPENDENCIES" -eq 0 ] \
    && [ "$SHOW_VERSION" -eq 0 ] && [ "$DO_UNINSTALL" -eq 0 ] && [ "$DO_OPEN" -eq 0 ] && [ "$DO_SWITCH" -eq 0 ] && [ "$DO_README" -eq 0 ] && [ "$DO_UPDATE" -eq 0 ] \
    && [ "$INSTALL_ALL" -eq 0 ] \
    && [ "${#NEEDS[@]}" -eq 0 ]; then
    install_standalone
    exit 0
  fi

  if [ "$SHOW_VERSION" -eq 1 ]; then
    print_version
    exit 0
  fi

  if [ "$SHOW_DEPENDENCIES" -eq 1 ]; then
    list_dependencies
    exit 0
  fi

  if [ "$SHOW_SERVICES" -eq 1 ]; then
    list_registered_services
    exit 0
  fi

  if [ "$LIST" -eq 1 ]; then
    list_state
    exit 0
  fi

  # En modo CLI (`odin install …`) el consumidor default es 'user'
  # (lo instalás vos, a mano; no es un devtool del ecosistema).
  if [ -z "$SERVICE" ] && [ "${#NEEDS[@]}" -gt 0 ]; then
    # Solo si la corrida parece interactiva/CLI: se distingue por tener
    # NEEDS sin --service explícito. Horus/Ares siempre pasan --service.
    SERVICE="user"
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

  # Dejar siempre el wrapper `odin` disponible (idempotente) y registrar
  # este repo si corremos desde un clon local (para `odin open odin`).
  ensure_odin_wrapper
  case "${BASH_SOURCE[0]:-}" in
    ''|/dev/fd/*|*/fd/*) ;;
    *)
      local _rd
      _rd="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"
      [ -n "$_rd" ] && [ -f "$_rd/toolchain.env" ] && register_repo odin "$_rd"
      ;;
  esac

  info "Servicio: $SERVICE"
  info "Dependencias solicitadas: ${caps[*]}"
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
