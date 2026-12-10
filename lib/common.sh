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
