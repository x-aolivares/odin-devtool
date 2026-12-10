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
    awscli) read_local_toolchain AWSCLI_VERSION ;;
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
    awscli) echo "AWSCLI_VERSION" ;;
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
AWSCLI_VERSION="${AWSCLI_VERSION:-managed}"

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
  _v="$(read_local_toolchain AWSCLI_VERSION)"; [ -n "$_v" ] && AWSCLI_VERSION="$_v"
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
AWSCLI_VERSION="${ODIN_AWSCLI_VERSION:-$AWSCLI_VERSION}"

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
    awscli) AWSCLI_VERSION="$2" ;;
    *) return 1 ;;
  esac
  # Reemplazar si ya estaba marcada (último pin gana en esta corrida).
  CAP_EXPLICIT="$(printf '%s\n' "$CAP_EXPLICIT" | grep -v "^$1:" | grep -v '^$' || true)"
  if [ -n "$CAP_EXPLICIT" ]; then
    CAP_EXPLICIT="${CAP_EXPLICIT}
${1}:${2}
"
  else
    CAP_EXPLICIT="${1}:${2}
"
  fi
}
