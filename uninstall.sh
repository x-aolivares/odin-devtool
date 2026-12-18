#!/usr/bin/env bash
# Odin — desinstalador (mismo contrato que Horus/Ares).
#
# Deshace lo que el install standalone dejó:
#   - el comando `odin` (~/.odin/bin/odin)
#   - los bloques `# odin: …` de ~/.bashrc (PATH y JAVA_HOME/MAVEN_HOME)
#   - el pin local (~/.odin/toolchain.local.env)
#   - el repo clonado, si se ejecuta FUERA del repo (dentro del repo NO
#     elimina el código fuente, para poder reinstalar sin volver a GitHub)
#
# NO toca las dependencias instaladas sin --purge: cada dependencia se sigue
# por su consumidor (`odin uninstall <deps>` antes de esto, o este script con
# --purge si querés sumar tools/ + state/).
#
# Uso (one-liner, desde cualquier carpeta — p. ej. C:/Development/tools):
#   bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/uninstall.sh)
#
# Uso (dentro del repo):
#   bash uninstall.sh [--purge]
#
# Variables opcionales:
#   ODIN_INSTALL_DIR   Clon a buscar si se corre fuera del repo
#                      (default: $PWD/odin-devtool)
#   ODIN_NO_RELOAD=1   no abrir una shell interactiva nueva al final
set -uo pipefail

# --- Colores ------------------------------------------------------------------
if [ -t 1 ]; then
  C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_CYAN=$'\033[36m'; C_RESET=$'\033[0m'
else
  C_GREEN=""; C_YELLOW=""; C_CYAN=""; C_RESET=""
fi
info()    { printf '%s[odin]%s %s\n' "$C_CYAN" "$C_RESET" "$*"; }
success() { printf '%s[ok]%s    %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn()    { printf '%s[warn]%s  %s\n' "$C_YELLOW" "$C_RESET" "$*"; }

ODIN_HOME="${ODIN_HOME:-$HOME/.odin}"
INSTALL_DIR="${ODIN_INSTALL_DIR:-$PWD/odin-devtool}"
LEGACY_INSTALL_DIR="$HOME/odin-devtool"
PURGE=0
for a in "$@"; do [ "$a" = "--purge" ] && PURGE=1; done

RUNNING_FROM_REPO=0
REPO_DIR=""

# --- Localizar el repo (misma lógica que install.sh) -------------------------
resolve_repo() {
  RUNNING_FROM_REPO=0
  local src="${BASH_SOURCE[0]:-}"
  if [ -n "$src" ] && [ -f "$src" ]; then
    local script_dir
    script_dir="$(cd "$(dirname "$src")" 2>/dev/null && pwd || true)"
    if [ -n "$script_dir" ] && [ -f "$script_dir/toolchain.env" ]; then
      REPO_DIR="$script_dir"
      RUNNING_FROM_REPO=1
      return
    fi
  fi
  if [ -f "./toolchain.env" ]; then
    REPO_DIR="$(pwd)"
    RUNNING_FROM_REPO=1
    return
  fi
  # Fuera del repo: buscar el clon en $INSTALL_DIR, en el legacy, en el padre
  # del CWD (p. ej. correr desde ~ con el clon en ~/tools u otro padre) y en
  # las raíces legadas conocidas de Windows. Solo se acepta si es ESTE repo
  # (toolchain.env + remoto odin-devtool) para no borrar carpetas ajenas.
  local cand
  for cand in "$INSTALL_DIR" "$LEGACY_INSTALL_DIR" "$(dirname "$PWD")/odin-devtool" "/c/Development/tools/odin-devtool" "/c/Development/odin-devtool"; do
    if [ -d "$cand/.git" ] && [ -f "$cand/toolchain.env" ] && { git -C "$cand" remote get-url origin 2>/dev/null | grep -q 'odin-devtool'; }; then
      REPO_DIR="$cand"
      RUNNING_FROM_REPO=0
      return
    fi
  done
  REPO_DIR=""
  RUNNING_FROM_REPO=0
}

remove_odin_bashrc_blocks() {
  local bashrc="$HOME/.bashrc"
  [ -f "$bashrc" ] || return 0
  grep -qF '# odin:' "$bashrc" || return 0
  local tmp; tmp="$(mktemp "${bashrc}.XXXXXX")"
  awk '
    BEGIN { skip=0 }
    {
      if (index($0, "# odin:") > 0) { skip=1; next }
      if (skip) {
        if ($0 ~ /^fi$/) { skip=0; next }
        if ($0 ~ /^export /) { skip=0; next }
        next
      }
      print $0
    }
  ' "$bashrc" > "$tmp"
  mv "$tmp" "$bashrc"
  success "Bloques de Odín eliminados de ~/.bashrc"
}

# --- Windows User PATH/env (espejo mínimo de lib/path.sh) -------------------
# Este script corre solo (one-liner): no carga lib/. Acá va la versión
# standalone de: barrer entradas de Odín del PATH de Usuario, quitar
# JAVA_HOME/MAVEN_HOME de Usuario que apunten a Odín, y rehabilitar las
# instalaciones del sistema respaldadas en $ODIN_HOME/state/external/.
_win_from_posix() {
  cygpath -w "$1" 2>/dev/null || printf '%s' "$1" | sed -E 's#^/([A-Za-z])/#\U\1:\\#; s#/#\\#g'
}

sweep_windows_user_path() {
  command -v powershell.exe >/dev/null 2>&1 || return 0
  # Acotado a ESTE ODIN_HOME (nunca un genérico *.odin\*): no tocar entradas
  # de otra instalación de Odín en la misma máquina.
  local win_home; win_home="$(_win_from_posix "$ODIN_HOME")"
  [ -n "$win_home" ] || return 0
  powershell.exe -NoProfile -Command "
    \$p = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (\$p) {
      \$parts = \$p -split ';' | Where-Object { \$_ -ne '' -and \$_ -notlike '*$win_home*' }
      [Environment]::SetEnvironmentVariable('Path', (\$parts -join ';'), 'User')
    }
  " >/dev/null 2>&1 || true
  local n
  for n in JAVA_HOME MAVEN_HOME; do
    unset_windows_user_env_if_odin "$n"
  done
}

unset_windows_user_env_if_odin() {
  local name="$1" win_home
  command -v powershell.exe >/dev/null 2>&1 || return 0
  win_home="$(_win_from_posix "$ODIN_HOME")" || return 0
  [ -n "$win_home" ] || return 0
  powershell.exe -NoProfile -Command "
    \$cur = [Environment]::GetEnvironmentVariable('$name', 'User')
    if (\$cur -and (\$cur -eq '$win_home' -or \$cur.StartsWith('$win_home\\'))) {
      [Environment]::SetEnvironmentVariable('$name', \$null, 'User')
    }
  " >/dev/null 2>&1 || true
}

# Rehabilita el respaldo externo de UNA capacidad (o todas si no hay arg).
restore_external_backup_standalone() {
  local ext_dir="$ODIN_HOME/state/external" f cap line val key restored=0
  [ -d "$ext_dir" ] || return 1
  for f in "$ext_dir"/*.env; do
    [ -f "$f" ] || continue
    cap="$(basename "$f" .env)"
    local marker="# odin-restore: $cap" bashrc="$HOME/.bashrc"
    touch "$bashrc" 2>/dev/null || true
    grep -qF "$marker" "$bashrc" 2>/dev/null || printf '\n%s\n# Restaurado por Odín al desinstalar: instalación del sistema previa a Odín\n' "$marker" >> "$bashrc"
    while IFS= read -r line; do
      case "$line" in
        dir=*)
          val="${line#dir=}"; [ -n "$val" ] && [ -d "$val" ] || continue
          if command -v powershell.exe >/dev/null 2>&1; then
            local win_dir; win_dir="$(_win_from_posix "$val")"
            powershell.exe -NoProfile -Command "
              \$p = [Environment]::GetEnvironmentVariable('Path', 'User')
              \$parts = @(); if (\$p) { \$parts = \$p -split ';' | Where-Object { \$_ -ne '' } }
              \$filtered = @(\$parts | Where-Object { \$_.ToLowerInvariant() -ne '$win_dir'.ToLowerInvariant() })
              [Environment]::SetEnvironmentVariable('Path', ((@('$win_dir') + \$filtered) -join ';'), 'User')
            " >/dev/null 2>&1 || true
          fi
          grep -qF "export PATH=\"$val:" "$bashrc" 2>/dev/null || echo "export PATH=\"$val:\$PATH\"" >> "$bashrc"
          restored=1 ;;
        env:*)
          key="${line#env:}"; key="${key%%=*}"; val="${line#*=}"
          [ -n "$key" ] && [ -n "$val" ] && [ -d "$val" ] || continue
          if command -v powershell.exe >/dev/null 2>&1; then
            local win_val; win_val="$(_win_from_posix "$val")"
            powershell.exe -NoProfile -Command "[Environment]::SetEnvironmentVariable('$key', '$win_val', 'User')" >/dev/null 2>&1 || true
          fi
          grep -qE "^export ${key}=" "$bashrc" 2>/dev/null || echo "export ${key}=\"$val\"" >> "$bashrc"
          restored=1 ;;
      esac
    done < "$f"
    [ "$restored" = "1" ] && success "[odin] Instalación del sistema de '$cap' rehabilitada (respaldo: $f)"
  done
}

uninstall_odin_command() {
  info "[odin] Desinstalando el comando 'odin' ..."
  rm -f "$ODIN_HOME/bin/odin" "$ODIN_HOME/bin/odin.cmd"
  rmdir "$ODIN_HOME/bin" 2>/dev/null || true
  success "[odin] Comando 'odin' eliminado ($ODIN_HOME/bin/odin)"
  # Windows: fuera TODA entrada de Odín del PATH de Usuario (antes solo se
  # limpiaba ~/.bashrc y PowerShell/apps seguían resolviendo a Odín).
  sweep_windows_user_path
  remove_odin_bashrc_blocks
  # Rehabilitar lo que el sistema tenía ANTES de Odín (debe ir después del
  # barrido; los bloques `# odin-restore:` quedan a propósito en ~/.bashrc).
  restore_external_backup_standalone || true
  rm -f "$ODIN_HOME/toolchain.local.env"
  success "[odin] Pin local eliminado ($ODIN_HOME/toolchain.local.env)"
}

maybe_purge() {
  if [ "$PURGE" != "1" ]; then
    warn "[odin] Sin --purge se conservan $ODIN_HOME/tools y $ODIN_HOME/state (liberalos primero con: odin uninstall <deps> o --all)"
    return 0
  fi
  info "[purge] Eliminando runtimes y registro ..."
  rm -rf "$ODIN_HOME/tools" "$ODIN_HOME/state"
  success "[purge] tools/ y state/ eliminados."
}

maybe_remove_repo() {
  # Regla (igual que Horus/Ares):
  # - dentro del repo: NO borrar el código fuente.
  # - fuera del repo: borrar el repo clonado por el instalador.
  if [ "${RUNNING_FROM_REPO:-0}" = "1" ]; then
    info "Repo no eliminado (estás dentro del repo)."
    return 0
  fi
  local target="${REPO_DIR:-$INSTALL_DIR}"
  if [ -z "$target" ] || [ ! -d "$target" ]; then
    info "No se detectó repo odin-devtool para eliminar."
    return 0
  fi
  local cwd; cwd="$(pwd)"
  case "$cwd/" in
    "$target"/*|"$target")
      warn "No se elimina el repo porque es el directorio actual ($target)."
      return 0
      ;;
  esac
  info "Eliminando repo en $target ..."
  rm -rf "$target"
  success "Repo eliminado: $target"
}

verify_clean() {
  info "Verificando desinstalación ..."
  local leftovers=0
  if command -v odin >/dev/null 2>&1; then
    warn "El comando 'odin' todavía existe en PATH: $(command -v odin)"; leftovers=1
  else
    success "Comando 'odin': no está en PATH"
  fi
  if [ -f "$HOME/.bashrc" ] && grep -qF '# odin:' "$HOME/.bashrc"; then
    warn "Quedan bloques de Odín en ~/.bashrc"; leftovers=1
  else
    success "~/.bashrc: sin bloques de Odín"
  fi
  if [ -f "$ODIN_HOME/toolchain.local.env" ]; then
    warn "Queda el pin local: $ODIN_HOME/toolchain.local.env"; leftovers=1
  else
    success "Pin local: eliminado"
  fi
  if [ "$PURGE" = "1" ]; then
    if [ -d "$ODIN_HOME/tools" ] || [ -d "$ODIN_HOME/state" ]; then
      warn "Quedan tools/ o state/ tras --purge"; leftovers=1
    else
      success "tools/ + state/: eliminados (--purge)"
    fi
  fi
  return $leftovers
}

main() {
  printf '\n%s=== odin-devtool uninstall ===%s\n\n' "$C_CYAN" "$C_RESET"
  resolve_repo
  if [ -n "$REPO_DIR" ]; then
    info "Repo detectado: $REPO_DIR (desde dentro: $RUNNING_FROM_REPO)"
  else
    info "Repo: no detectado (se desinstala el comando + PATH/pin de Odín)"
  fi
  echo
  uninstall_odin_command
  echo
  maybe_purge
  echo
  maybe_remove_repo
  echo
  if verify_clean; then
    success "Desinstalación completa. El comando 'odin' ya no está disponible."
  else
    warn "Desinstalación terminada con advertencias (revisar arriba)."
  fi
  echo
  if [ -t 0 ] && [ -t 1 ] && [ -z "${ODIN_NO_RELOAD:-}" ]; then
    info "Abriendo una nueva shell con el PATH limpio..."
    exec "${SHELL:-bash}" -i
  fi
  echo "Siguientes pasos:"
  echo "  source ~/.bashrc          # aplicar el PATH limpio en esta terminal"
}

main "$@"
