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

# El rc que lee la shell del usuario al abrir una terminal interactiva.
# En macOS el default es zsh: escribir solo en ~/.bashrc deja `odin` invisible
# en Terminal.app. Windows/Git Bash y Linux/bash usan ~/.bashrc.
# Si ya hay ~/.zshrc (o $SHELL es zsh) se usa ese; en macOS/login shells se
# asegura además que ~/.bash_profile cargue ~/.bashrc (Terminal lo lee antes).
shell_rc() {
  if [ -n "${SHELL:-}" ]; then
    case "$SHELL" in
      */zsh) printf '%s' "$HOME/.zshrc"; return 0 ;;
      */bash) printf '%s' "$HOME/.bashrc"; return 0 ;;
    esac
  fi
  if [ -f "$HOME/.zshrc" ]; then printf '%s' "$HOME/.zshrc"; return 0; fi
  printf '%s' "$HOME/.bashrc"
}

# Asegura que un rc de login cargue el interactivo (macOS Terminal.app lee
# ~/.bash_profile en login shells bash; sin esto el bloque nunca corre).
ensure_login_profile() {
  local profile="$HOME/.bash_profile"
  [ "$PLATFORM" = "mac" ] || return 0
  [ -f "$profile" ] || touch "$profile"
  if ! grep -qF '.bashrc' "$profile" 2>/dev/null; then
    {
      echo ""
      echo '# odin: login->bashrc'
      echo '[ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"'
    } >> "$profile"
  fi
}

# Escribe un bloque con marcador en un rc (idempotente por marcador).
# $1 = rc, $2 = marcador, resto = líneas del bloque (sin el marcador).
persist_block() {
  local rc="$1" marker="$2"; shift 2
  [ -n "$rc" ] || return 0
  touch "$rc" 2>/dev/null || return 0
  if grep -qF "$marker" "$rc"; then return 0; fi
  {
    echo ""
    echo "$marker"
    printf '%s\n' "$@"
  } >> "$rc"
}

persist_path() {
  local posix_dir="$1" label="$2"
  local bashrc="$HOME/.bashrc" marker="# odin: $label"
  local rc; rc="$(shell_rc)"
  # Bloque PATH en el rc de la shell que el usuario sí abre (+ .bashrc siempre,
  # para no romper Git Bash en Windows ni bash en Linux).
  local line="export PATH=\"$posix_dir:\$PATH\""
  persist_block "$rc" "$marker" "$line"
  if [ "$rc" != "$bashrc" ]; then
    persist_block "$bashrc" "$marker" "$line"
  fi
  ensure_login_profile
  success "PATH persistido ($label) en ${rc/#$HOME/\~}"
  # En Windows, Git Bash lee .bashrc pero PowerShell/CMD leen el PATH de
  # Usuario del sistema: sin esto, `python`/`odin` no existen fuera de Bash.
  if [ "$PLATFORM" = "windows" ]; then
    persist_windows_user_path "$posix_dir" "$label"
  fi
}

# Persiste `export NAME="valor"` en el rc correcto (mismo criterio que arriba).
persist_env_var() {
  local name="$1" value="$2" label="$3"
  local bashrc="$HOME/.bashrc" marker="# odin: $label"
  local rc; rc="$(shell_rc)"
  local line="export ${name}=\"${value}\""
  persist_block "$rc" "$marker" "$line"
  if [ "$rc" != "$bashrc" ]; then
    persist_block "$bashrc" "$marker" "$line"
  fi
  ensure_login_profile
}

# Resuelve symlinks sin GNU `readlink -f` (no existe en macOS/BSD).
# Imprime la ruta real; si no se puede resolver, la ruta tal cual.
resolve_symlink() {
  local p="$1" target dir n=0
  while [ -L "$p" ] && [ "$n" -lt 20 ]; do
    target="$(readlink "$p" 2>/dev/null)" || break
    case "$target" in
      /*) p="$target" ;;
      *) dir="$(dirname "$p")"; p="$dir/$target" ;;
    esac
    n=$((n + 1))
  done
  printf '%s' "$p"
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
