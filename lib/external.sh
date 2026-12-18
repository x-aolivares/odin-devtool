# --- Instalaciones externas previas (sistema) -------------------------------
# Antes de instalar/tocar una dependencia, Odín busca una instalación previa
# FUERA de Odín (ej. el Python nativo de python.org en AppData, un Java del
# sistema, Maven de sistema): si existe, la respalda en
# $STATE_DIR/external/<cap>.env y avisa. Ese respaldo vive mientras Odín
# esté instalado; al desinstalar la dependencia (GC) o al desinstalar Odín
# completo, las rutas/variables respaldadas se vuelven a habilitar en el
# PATH de Usuario de Windows (PowerShell/CMD/apps) y en ~/.bashrc (Git Bash),
# para que el sistema vuelva a resolver la versión que ya tenía.
#
# Formato del respaldo (texto plano, una entrada por línea):
#   dir=<ruta POSIX del directorio que contiene el ejecutable>
#   exe=<ruta POSIX del ejecutable encontrado>
#   env:<NOMBRE>=<ruta POSIX>   (JAVA_HOME / MAVEN_HOME externos)
#
# El respaldo es de una sola vez: si ya existe, no se pisa (la instalación
# externa original es la primera que se vio; las siguientes pueden ser la
# propia de Odín y no deben sobrescribirla).

external_dir() { printf '%s/external' "$STATE_DIR"; }
external_file() { printf '%s/%s.env' "$(external_dir)" "$1"; }

cap_exe_names() {
  case "$1" in
    python) echo "python.exe python python3.exe python3" ;;
    java) echo "java.exe java" ;;
    maven) echo "mvn.cmd mvn.exe mvn" ;;
    node) echo "node.exe node" ;;
    npm) echo "npm.cmd npm" ;;
    angular) echo "ng.cmd ng" ;;
    awscli) echo "aws.exe aws" ;;
    session-manager) echo "session-manager-plugin.exe session-manager-plugin" ;;
    kafka) echo "kafka-topics kafka-topics.sh" ;;
    *) echo "" ;;
  esac
}

# ¿Ruta bajo el propio Odín? (nunca es "instalación externa")
_is_odin_path() {
  case "/${1#/}" in
    */.odin/*|*/.odin|"${ODIN_HOME}"/*|"${TOOLS_DIR}"/*) return 0 ;;
  esac
  [ -n "${ODIN_HOME:-}" ] && case "$1" in "$ODIN_HOME"|"$ODIN_HOME"/*) return 0 ;; esac
  return 1
}

# Stub de Microsoft Store (WindowsApps\python.exe no corre nada útil): no es
# una instalación real, no se respalda.
_is_stub_path() {
  case "$(printf '%s' "$1" | tr '\\' '/' | tr '[:upper:]' '[:lower:]')" in
    */microsoft/windowsapps|*/microsoft/windowsapps/*) return 0 ;;
  esac
  return 1
}

# Dirs de sistema de MSYS/Git Bash (/usr/bin, /mingw64/bin): son del entorno
# Git, no una instalación del sistema para el usuario.
_is_msys_path() {
  case "$1" in /usr/*|/usr|/mingw*/*|/mingw*|/bin/*|/bin) return 0 ;; esac
  return 1
}

_external_add_dir() {
  # $1 = lista (variable name) acumulada vía stdout por el caller; acá solo
  # se usa como filtro: imprime la ruta si es candidata válida.
  local d="$1"
  [ -n "$d" ] || return 1
  [ -d "$d" ] || return 1
  _is_odin_path "$d" && return 1
  _is_stub_path "$d" && return 1
  _is_msys_path "$d" && return 1
  printf '%s' "$d"
}

# Imprime (uno por línea) los directorios externos que contienen alguno de
# los ejecutables de la capacidad. Fuentes: el PATH de esta sesión, el PATH
# de Usuario y de Máquina de Windows, ubicaciones conocidas y las variables
# JAVA_HOME/MAVEN_HOME heredadas.
external_install_dirs() {
  local cap="$1" d e found=""
  local -a _exes=() _parts=()
  read -ra _exes <<< "$(cap_exe_names "$cap")"
  _external_consider() {
    local cand="$1" exe
    [ -n "$cand" ] || return 0
    _external_add_dir "$cand" >/dev/null || return 0
    for exe in ${_exes[@]+"${_exes[@]}"}; do
      if [ -f "$cand/$exe" ]; then
        case "|$found|" in *"|$cand|"*) ;; *) found="${found:+$found$'\n'}$cand" ;; esac
        return 0
      fi
    done
  }

  # 1) PATH de la sesión (Git Bash lo hereda de Windows al abrir).
  IFS=':' read -ra _parts <<< "$PATH"
  local _p; for _p in ${_parts[@]+"${_parts[@]}"}; do _external_consider "$_p"; done

  # 2) PATH de Usuario + Máquina de Windows (lo que ven PowerShell y las
  #    apps): puede tener entradas que esta sesión heredó viejas o nunca tuvo.
  if [ "$PLATFORM" = "windows" ] && command -v powershell.exe >/dev/null 2>&1; then
    local win_path wd
    win_path="$(powershell.exe -NoProfile -Command "[Environment]::GetEnvironmentVariable('Path','User'); [Environment]::GetEnvironmentVariable('Path','Machine')" 2>/dev/null | tr -d '\r' | tr '\n' ';')"
    _parts=()
    IFS=';' read -ra _parts <<< "$win_path"
    for wd in ${_parts[@]+"${_parts[@]}"}; do
      [ -n "$wd" ] || continue
      _external_consider "$(win_to_posix "$wd")"
    done
  fi

  # 3) Ubicaciones conocidas de instaladores nativos (Windows).
  if [ "$PLATFORM" = "windows" ]; then
    local cand
    local local_posix=""
    [ -n "${LOCALAPPDATA:-}" ] && local_posix="$(win_to_posix "$LOCALAPPDATA")"
    for cand in "$local_posix"/Programs/Python/*/ \
                "/c/Program Files/nodejs" "/c/Program Files/Java/"*/ \
                "/c/Program Files/Eclipse Adoptium/"*/ "/c/Program Files/Microsoft/jdk-"*/ \
                "/c/Python"*/ "/c/Program Files/Python"*/; do
      [ -d "$cand" ] || continue
      _external_consider "${cand%/}"
    done
  fi

  if [ -n "$found" ]; then
    printf '%s' "$found" | awk '!s[$0]++'
  fi
}

# Respalda (una sola vez) la instalación externa de $1, si existe, y avisa.
# Retorna 1 en silencio si no hay nada externo que respaldar.
backup_external_install() {
  local cap="$1" f; f="$(external_file "$cap")"
  [ -s "$f" ] && return 1  # ya respaldado: la primera externa manda
  local dirs; dirs="$(external_install_dirs "$cap")"

  # Variables de entorno externas asociadas (JAVA_HOME para java, etc.).
  local -a env_lines=()
  case "$cap" in
    java)
      if [ -n "${JAVA_HOME:-}" ] && ! _is_odin_path "$JAVA_HOME" && [ -d "$JAVA_HOME" ]; then
        env_lines+=("env:JAVA_HOME=$(win_to_posix "$JAVA_HOME")")
      fi ;;
    maven)
      if [ -n "${MAVEN_HOME:-}" ] && ! _is_odin_path "$MAVEN_HOME" && [ -d "$MAVEN_HOME" ]; then
        env_lines+=("env:MAVEN_HOME=$(win_to_posix "$MAVEN_HOME")")
      fi ;;
  esac
  if [ "$PLATFORM" = "windows" ] && command -v powershell.exe >/dev/null 2>&1; then
    local vn vv
    for vn in JAVA_HOME MAVEN_HOME; do
      case "$cap:$vn" in java:JAVA_HOME|maven:MAVEN_HOME) ;; *) continue ;; esac
      vv="$(powershell.exe -NoProfile -Command "[Environment]::GetEnvironmentVariable('$vn','User'); [Environment]::GetEnvironmentVariable('$vn','Machine')" 2>/dev/null | tr -d '\r' | head -n 1)"
      [ -n "$vv" ] || continue
      vv="$(win_to_posix "$vv")"
      _is_odin_path "$vv" && continue
      [ -d "$vv" ] || continue
      case " ${env_lines[*]} " in *"env:$vn="*) ;; *) env_lines+=("env:$vn=$vv") ;; esac
    done
  fi

  [ -n "$dirs" ] || [ "${#env_lines[@]}" -gt 0 ] || return 1

  mkdir -p "$(external_dir)"
  local tmp="${f}.tmp.$$" d e exe first_exe=""
  {
    while IFS= read -r d; do
      [ -n "$d" ] || continue
      printf 'dir=%s\n' "$d"
      first_exe=""
      for e in $(cap_exe_names "$cap"); do
        if [ -f "$d/$e" ]; then first_exe="$d/$e"; break; fi
      done
      [ -n "$first_exe" ] && printf 'exe=%s\n' "$first_exe"
    done <<< "$dirs"
    local l; for l in ${env_lines[@]+"${env_lines[@]}"}; do printf '%s\n' "$l"; done
  } > "$tmp"
  mv -f "$tmp" "$f"

  warn "[$cap] OJO: antes de instalar, Odín detectó una instalación del sistema fuera de Odín. La ruta queda respaldada en ${f/#$HOME/\~} y se volverá a habilitar al desinstalar:"
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    exe=""
    for e in $(cap_exe_names "$cap"); do [ -f "$d/$e" ] && { exe="$d/$e"; break; }; done
    warn "[$cap]   externa: ${exe:-$d}"
  done <<< "$dirs"
  local l; for l in ${env_lines[@]+"${env_lines[@]}"}; do warn "[$cap]   ${l#env:} respaldada"; done
  return 0
}

# Bloque en ~/.bashrc que NO se borra con `odin uninstall`: el marcador es
# `# odin-restore:` (sin el `:` pegado a odin), a propósito, para que la
# limpieza de bloques `# odin:` de Odín nunca lo toque. Sobrevive a Odín.
_restore_bashrc_block() {
  local cap="$1" marker="# odin-restore: $cap" bashrc="$HOME/.bashrc"
  touch "$bashrc" 2>/dev/null || return 0
  grep -qF "$marker" "$bashrc" && return 0
  {
    echo ""
    echo "$marker"
    echo "# Restaurado por Odín al desinstalar: instalación del sistema previa a Odín (no borrar a mano si la querés activa)"
  } >> "$bashrc"
}

# Vuelve a habilitar la instalación externa respaldada de $1:
# PATH de Usuario de Windows (delante), ~/.bashrc (Git Bash) y JAVA_HOME/
# MAVEN_HOME de Usuario + export en ~/.bashrc. Idempotente.
restore_external_install() {
  local cap="$1" f; f="$(external_file "$cap")"
  [ -s "$f" ] || return 1
  local line key val restored=0
  _restore_bashrc_block "$cap"
  while IFS= read -r line; do
    case "$line" in
      dir=*)
        val="${line#dir=}"
        [ -n "$val" ] && [ -d "$val" ] || continue
        prepend_path "$val"
        if [ "$PLATFORM" = "windows" ]; then
          persist_windows_user_path "$val" "restore-$cap"
        fi
        if ! grep -qF "# odin-restore: $cap" "$HOME/.bashrc" 2>/dev/null; then :; fi
        grep -qF "export PATH=\"$val:" "$HOME/.bashrc" 2>/dev/null || \
          echo "export PATH=\"$val:\$PATH\"" >> "$HOME/.bashrc"
        restored=1 ;;
      env:*)
        key="${line#env:}"; key="${key%%=*}"; val="${line#*=}"
        [ -n "$key" ] && [ -n "$val" ] && [ -d "$val" ] || continue
        export "$key=$val"
        if [ "$PLATFORM" = "windows" ]; then
          persist_windows_user_env "$key" "$val"
        fi
        grep -qE "^export ${key}=" "$HOME/.bashrc" 2>/dev/null || \
          echo "export ${key}=\"$val\"" >> "$HOME/.bashrc"
        restored=1 ;;
    esac
  done < "$f"
  if [ "$restored" = "1" ]; then
    success "[$cap] Instalación del sistema rehabilitada (PATH de Windows + Git Bash): revisá el respaldo en ${f/#$HOME/\~}"
    hash -r 2>/dev/null || true
    return 0
  fi
  warn "[$cap] El respaldo externo existe pero sus rutas ya no están en disco; nada que rehabilitar."
  return 1
}

restore_all_external_installs() {
  local f any=0
  for f in "$(external_dir)"/*.env; do
    [ -f "$f" ] || continue
    any=1
    restore_external_install "$(basename "$f" .env)" || true
  done
  [ "$any" = "1" ]
}

clear_external_backup() { rm -f "$(external_file "$1")"; }
