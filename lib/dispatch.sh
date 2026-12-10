# --- Capability dispatch --------------------------------------------------
cap_norm() {
  case "$1" in
    aws|aws-cli|aws_cli) echo "awscli" ;;
    session-manager|session_manager|ssm|sessionmanager) echo "session-manager" ;;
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
