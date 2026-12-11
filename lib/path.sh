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
    if (\$parts -notcontains '$win_dir') {
      [Environment]::SetEnvironmentVariable('Path', ((\$parts + '$win_dir') -join ';'), 'User')
      Write-Output 'added'
    } else { Write-Output 'present' }
  " 2>/dev/null | grep -q '^added$'; then
    success "PATH de Usuario de Windows actualizado ($label): $win_dir"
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
