# --- Capability: session-manager -----------------------------------------
cap_version_session_manager() { echo "latest"; }
cap_path_session_manager()    { echo "$TOOLS_DIR/session-manager-plugin"; }

ensure_session_manager() {
  if command -v session-manager-plugin >/dev/null 2>&1; then
    success "session-manager-plugin encontrado: $(command -v session-manager-plugin)"; return 0
  fi
  local dest; dest="$(cap_path_session_manager)"; mkdir -p "$dest"
  local sm_arch="$ARCH_NORM"; [ "$sm_arch" = "x64" ] && sm_arch="64bit" || sm_arch="arm64"
  if [ "$PLATFORM" = "windows" ]; then
    local url="https://s3.amazonaws.com/session-manager-downloads/plugin/latest/windows/SessionManagerPlugin.zip"
    local tmp="$dest/session-manager-plugin.zip"
    info "Descargando Session Manager Plugin (zip) ..."
    download "$url" "$tmp" || { error "Falló descarga de session-manager-plugin"; return 1; }
    info "Extrayendo Session Manager Plugin ..."
    if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp" -d "$dest"
    elif command -v powershell.exe >/dev/null 2>&1; then
      powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$tmp" 2>/dev/null || echo "$tmp")' -DestinationPath '$(cygpath -w "$dest" 2>/dev/null || echo "$dest")'"
    else rm -f "$tmp"; error "Necesito unzip o PowerShell"; return 1; fi
    rm -f "$tmp"
    # inner package.zip
    if [ -f "$dest/package.zip" ]; then
      if command -v unzip >/dev/null 2>&1; then unzip -qo "$dest/package.zip" -d "$dest"
      elif command -v powershell.exe >/dev/null 2>&1; then
        powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$dest/package.zip" 2>/dev/null || echo "$dest/package.zip")' -DestinationPath '$(cygpath -w "$dest" 2>/dev/null || echo "$dest")'"
      fi
    fi
    local p
    for p in "$dest/bin" "$dest" "$dest/SessionManagerPlugin/bin"; do
      if [ -f "$p/session-manager-plugin.exe" ]; then
        prepend_path "$p"; persist_path "$(win_to_posix "$p")" "Session Manager Plugin"; break
      fi
    done
  else
    # linux/mac simple fallback
    local os="linux"; [ "$PLATFORM" = "mac" ] && os="mac"
    local arch_tag="64bit"; [ "$ARCH_NORM" = "arm64" ] && arch_tag="arm64"
    local url="https://s3.amazonaws.com/session-manager-downloads/plugin/latest/${os}_${arch_tag}/session-manager-plugin.deb"
    warn "Instalación automática de session-manager-plugin en $PLATFORM no totalmente soportada en v1; instalalo manualmente si lo necesitás."
    return 0
  fi
  hash -r 2>/dev/null || true
  if command -v session-manager-plugin >/dev/null 2>&1; then success "session-manager-plugin listo"
  else warn "session-manager-plugin no quedó en PATH. Revisá $dest/bin"; fi
}
