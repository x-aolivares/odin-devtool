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
  if ! grep -qF "$marker" "$bashrc"; then
    {
      echo ""
      echo "$marker"
      echo "if [ -d \"$posix_dir\" ]; then"
      echo "  case \":\$PATH:\" in *:\"$posix_dir\":*) ;; *) export PATH=\"$posix_dir:\$PATH\" ;; esac"
      echo "fi"
    } >> "$bashrc"
    success "PATH persistido en ~/.bashrc ($label)"
  fi
  # En Windows, Git Bash lee .bashrc pero PowerShell/CMD leen el PATH de
  # Usuario del sistema: sin esto, `python`/`odin` no existen fuera de Bash.
  if [ "$PLATFORM" = "windows" ]; then
    persist_windows_user_path "$posix_dir" "$label"
  fi
}

# Agrega $1 (ruta POSIX /c/...) al PATH de Usuario de Windows, sin duplicados.
# Se inserta AL INICIO del PATH de usuario para que gane sobre instalaciones
# del sistema (ej. Corretto 21 vs Java 25 de Odin). Si ya existe, se mueve al frente.
# Nota: el PATH de Máquina (System) se evalúa antes que el de Usuario en Windows;
# si un runtime del sistema sigue ganando, hay que quitarlo del PATH de Máquina.
# Requiere PowerShell; si no está, solo avisa (el .bashrc ya quedó).
persist_windows_user_path() {
  local posix_dir="$1" label="$2"
  command -v powershell.exe >/dev/null 2>&1 || return 0
  local win_dir
  win_dir="$(cygpath -w "$posix_dir" 2>/dev/null || printf '%s' "$posix_dir" | sed -E 's#^/([A-Za-z])/#\U\1:\\#; s#/#\\#g')"
  [ -n "$win_dir" ] || return 0
  if powershell.exe -NoProfile -Command "
    \$p = [Environment]::GetEnvironmentVariable('Path', 'User')
    \$parts = @()
    if (\$p) { \$parts = \$p -split ';' | Where-Object { \$_ -ne '' } }
    \$filtered = @(\$parts | Where-Object { \$_.ToLowerInvariant() -ne '$win_dir'.ToLowerInvariant() })
    \$new = (@('$win_dir') + \$filtered) -join ';'
    if (\$new -ne (\$parts -join ';')) {
      [Environment]::SetEnvironmentVariable('Path', \$new, 'User')
      Write-Output 'added'
    } else { Write-Output 'present' }
  " 2>/dev/null | grep -q '^added$'; then
    success "PATH de Usuario de Windows actualizado (prepend, $label): $win_dir"
  fi
}

# Quita $1 del PATH de Usuario de Windows (inverso de persist_windows_user_path).
unpersist_windows_user_path() {
  local posix_dir="$1"
  command -v powershell.exe >/dev/null 2>&1 || return 0
  local win_dir
  win_dir="$(cygpath -w "$posix_dir" 2>/dev/null || printf '%s' "$posix_dir" | sed -E 's#^/([A-Za-z])/#\U\1:\\#; s#/#\\#g')"
  [ -n "$win_dir" ] || return 0
  powershell.exe -NoProfile -Command "
    \$p = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (\$p) {
      \$parts = \$p -split ';' | Where-Object { \$_ -ne '' -and \$_ -ne '$win_dir' }
      [Environment]::SetEnvironmentVariable('Path', (\$parts -join ';'), 'User')
    }
  " >/dev/null 2>&1 || true
}

# Persiste una variable de entorno (JAVA_HOME, MAVEN_HOME) en los DOS mundos:
# ~/.bashrc (Git Bash) con marcador `# odin: <label>` y la variable de Usuario
# de Windows (PowerShell/CMD/IntelliJ/VS Code leen esa, no el .bashrc).
persist_env_var() {
  local name="$1" posix_value="$2" label="$3"
  local bashrc="$HOME/.bashrc" marker="# odin: $label"
  touch "$bashrc" 2>/dev/null || true
  if [ -f "$bashrc" ] && ! grep -qF "$marker" "$bashrc"; then
    { echo ""; echo "$marker"; echo "export ${name}=\"${posix_value}\""; } >> "$bashrc"
    success "${name} configurado en ~/.bashrc"
  fi
  if [ "$PLATFORM" = "windows" ]; then
    persist_windows_user_env "$name" "$posix_value"
  fi
}

# Setea la variable de entorno de Usuario de Windows ($1) a la ruta POSIX $2.
persist_windows_user_env() {
  local name="$1" posix_dir="$2"
  command -v powershell.exe >/dev/null 2>&1 || return 0
  local win_val
  win_val="$(cygpath -w "$posix_dir" 2>/dev/null || printf '%s' "$posix_dir" | sed -E 's#^/([A-Za-z])/#\U\1:\\#; s#/#\\#g')"
  [ -n "$win_val" ] || return 0
  powershell.exe -NoProfile -Command "
    \$cur = [Environment]::GetEnvironmentVariable('$name', 'User')
    if (\$cur -ne '$win_val') {
      [Environment]::SetEnvironmentVariable('$name', '$win_val', 'User')
      Write-Output 'set'
    }
  " 2>/dev/null | grep -q '^set$' && success "${name} de Usuario de Windows actualizado: $win_val"
  return 0
}

# Borra la variable de Usuario de Windows $1 solo si apunta bajo $2 (posix).
unset_windows_user_env_if_under() {
  local name="$1" posix_prefix="$2"
  command -v powershell.exe >/dev/null 2>&1 || return 0
  local win_prefix
  win_prefix="$(cygpath -w "$posix_prefix" 2>/dev/null || printf '%s' "$posix_prefix" | sed -E 's#^/([A-Za-z])/#\U\1:\\#; s#/#\\#g')"
  [ -n "$win_prefix" ] || return 0
  powershell.exe -NoProfile -Command "
    \$cur = [Environment]::GetEnvironmentVariable('$name', 'User')
    if (\$cur -and (\$cur -eq '$win_prefix' -or \$cur.StartsWith('$win_prefix\\'))) {
      [Environment]::SetEnvironmentVariable('$name', \$null, 'User')
    }
  " >/dev/null 2>&1 || true
}

# Quita del PATH de Usuario de Windows TODA entrada que contenga $1
# (literal; se pasa la ruta POSIX del ODIN_HOME propio, convertida acá a
# Windows). Barrido de desinstalación completa acotado a esta instalación:
# no depende de conocer cada ruta persistida, pero jamás toca entradas de
# OTRO Odín (el needle nunca debe ser un genérico tipo `\.odin\`).
unpersist_windows_user_path_matching() {
  local needle_posix="$1" needle
  command -v powershell.exe >/dev/null 2>&1 || return 0
  needle="$(cygpath -w "$needle_posix" 2>/dev/null || printf '%s' "$needle_posix" | sed -E 's#^/([A-Za-z])/#\U\1:\\#; s#/#\\#g')"
  [ -n "$needle" ] || return 0
  powershell.exe -NoProfile -Command "
    \$p = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (\$p) {
      \$parts = \$p -split ';' | Where-Object { \$_ -ne '' -and \$_ -notlike '*$needle*' }
      [Environment]::SetEnvironmentVariable('Path', (\$parts -join ';'), 'User')
    }
  " >/dev/null 2>&1 || true
}

download() {
  local url="$1" out="$2"
  # Mismo criterio que el loader: autenticar solo descargas de GitHub si ya
  # hay token en el entorno (nunca enviarlo a hosts públicos de terceros).
  local -a _auth=()
  case "$url" in
    *raw.githubusercontent.com*)
      if [ -n "${GITHUB_TOKEN:-}" ]; then
        _auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
      elif [ -n "${GH_TOKEN:-}" ]; then
        _auth=(-H "Authorization: Bearer $GH_TOKEN")
      fi
      ;;
  esac
  if command -v curl >/dev/null 2>&1; then curl -fsSL --ssl-no-revoke "${_auth[@]}" --retry 3 --retry-delay 1 -o "$out" "$url"
  elif command -v wget >/dev/null 2>&1; then wget -O "$out" "$url"
  else die "No hay curl ni wget para descargar: $url"; fi
}
