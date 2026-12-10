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
