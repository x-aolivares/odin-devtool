# --- Capability: node -----------------------------------------------------
cap_version_node() { echo "$NODE_VERSION"; }
cap_path_node()    { echo "$TOOLS_DIR/node"; }

ensure_node() {
  local base; base="$(cap_path_node)"
  cap_migrate_legacy_layout node ""
  local dest; dest="$(cap_version_dir node "$NODE_VERSION")"
  local current_link; current_link="$(cap_current_link node)"
  local nodecmd="$dest/node"
  [ "$PLATFORM" = "windows" ] && nodecmd="$dest/node.exe"
  if [ -x "$nodecmd" ]; then
    local ver; ver="$($nodecmd -v 2>/dev/null | tr -d 'v\r' || true)"
    if [[ "$ver" == "$NODE_VERSION"* ]]; then
      cap_mark_version_installed node "$ver" 1
      success "Node $ver ya instalado"
      prepend_path "$current_link"
      [ "$PLATFORM" != "windows" ] && prepend_path "$current_link/bin"
      persist_path "$(win_to_posix "$current_link")" "Odin Node"
      [ "$PLATFORM" != "windows" ] && persist_path "$(win_to_posix "$current_link/bin")" "Odin Node"
      return 0
    fi
    info "Node $ver difiere de $NODE_VERSION; se instala la versión pedida."
  fi
  info "Instalando Node $NODE_VERSION ..."
  mkdir -p "$dest"
  case "$PLATFORM" in
    windows)
      local arch_tag="$ARCH_NORM" # x64 / arm64
      local url="https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-win-${arch_tag}.zip"
      local tmp="$TOOLS_DIR/node.zip"
      download "$url" "$tmp"
      local extract="$TOOLS_DIR/node-extract"
      rm -rf "$extract"; mkdir -p "$extract"
      if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp" -d "$extract"
      elif command -v powershell.exe >/dev/null 2>&1; then
        powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$tmp" 2>/dev/null || echo "$tmp")' -DestinationPath '$(cygpath -w "$extract" 2>/dev/null || echo "$extract")'"
      else rm -f "$tmp"; error "Necesito unzip o PowerShell para extraer Node"; return 1; fi
      rm -f "$tmp"
      local inner; inner="$(find "$extract" -mindepth 1 -maxdepth 1 -type d | head -n1 || true)"
      [ -n "$inner" ] && [ -d "$inner" ] || { error "No se encontró el directorio extraído de Node"; rm -rf "$extract"; return 1; }
      rm -rf "$dest" || { error "No se pudo limpiar $dest"; rm -rf "$extract"; return 1; }
      mv "$inner" "$dest" || { error "No se pudo mover Node a $dest"; rm -rf "$extract"; return 1; }
      rm -rf "$extract"
      cap_mark_version_installed node "$NODE_VERSION" 1
      prepend_path "$current_link"
      persist_path "$(win_to_posix "$current_link")" "Odin Node"
      ;;
    mac)
      local arch_tag="x64"; [ "$ARCH_NORM" = "arm64" ] && arch_tag="arm64"
      local url="https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-darwin-${arch_tag}.tar.gz"
      local tmp="$TOOLS_DIR/node.tar.gz"
      download "$url" "$tmp"
      local extract="$TOOLS_DIR/node-extract"
      rm -rf "$extract"; mkdir -p "$extract"
      tar -xzf "$tmp" -C "$extract"; rm -f "$tmp"
      local inner; inner="$(find "$extract" -mindepth 1 -maxdepth 1 -type d | head -n1 || true)"
      [ -n "$inner" ] && [ -d "$inner" ] || { error "No se encontró el directorio extraído de Node"; rm -rf "$extract"; return 1; }
      rm -rf "$dest" || { error "No se pudo limpiar $dest"; rm -rf "$extract"; return 1; }
      mv "$inner" "$dest" || { error "No se pudo mover Node a $dest"; rm -rf "$extract"; return 1; }
      rm -rf "$extract"
      cap_mark_version_installed node "$NODE_VERSION" 1
      prepend_path "$current_link/bin"; persist_path "$(win_to_posix "$current_link/bin")" "Odin Node"
      ;;
    linux)
      local arch_tag="x64"; [ "$ARCH_NORM" = "arm64" ] && arch_tag="arm64"
      local url="https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${arch_tag}.tar.xz"
      local tmp="$TOOLS_DIR/node.tar.xz"
      download "$url" "$tmp"
      local extract="$TOOLS_DIR/node-extract"
      rm -rf "$extract"; mkdir -p "$extract"
      tar -xJf "$tmp" -C "$extract"; rm -f "$tmp"
      local inner; inner="$(find "$extract" -mindepth 1 -maxdepth 1 -type d | head -n1 || true)"
      [ -n "$inner" ] && [ -d "$inner" ] || { error "No se encontró el directorio extraído de Node"; rm -rf "$extract"; return 1; }
      rm -rf "$dest" || { error "No se pudo limpiar $dest"; rm -rf "$extract"; return 1; }
      mv "$inner" "$dest" || { error "No se pudo mover Node a $dest"; rm -rf "$extract"; return 1; }
      rm -rf "$extract"
      cap_mark_version_installed node "$NODE_VERSION" 1
      prepend_path "$current_link/bin"; persist_path "$(win_to_posix "$current_link/bin")" "Odin Node"
      ;;
  esac
  hash -r 2>/dev/null || true
  success "Node $(node -v 2>/dev/null | tr -d '\r') instalado"
}

# --- Capability: npm ------------------------------------------------------
cap_version_npm() { echo "$NPM_VERSION"; }
cap_path_npm()    { echo "$(cap_path_node)"; }

ensure_npm() {
  if ! command -v npm >/dev/null 2>&1; then error "npm no disponible (instalá node primero)"; return 1; fi
  local current; current="$(npm -v 2>/dev/null | tr -d '\r' || true)"
  if [ "$current" = "$NPM_VERSION" ]; then
    success "npm $current (ok)"; return 0
  fi
  info "Ajustando npm a $NPM_VERSION (actual: ${current:-ninguna}) ..."
  npm install -g "npm@${NPM_VERSION}" >/dev/null 2>&1 || { warn "No se pudo fijar npm@$NPM_VERSION"; return 0; }
  hash -r 2>/dev/null || true
  success "npm $(npm -v 2>/dev/null | tr -d '\r') listo"
}

# --- Capability: angular --------------------------------------------------
cap_version_angular() { echo "$ANGULAR_CLI_VERSION"; }
cap_path_angular()    { echo "$(cap_path_node)"; }

ensure_angular() {
  if ! command -v npm >/dev/null 2>&1; then error "npm no disponible (instalá node/npm primero)"; return 1; fi
  local current
  current="$(npm list -g --depth=0 @angular/cli 2>/dev/null | grep -oE '@angular/cli@[0-9]+\.[0-9]+\.[0-9]+' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
  if [ "$current" = "$ANGULAR_CLI_VERSION" ]; then success "Angular CLI $current (ok)"; return 0; fi
  [ -n "$current" ] && info "Angular CLI $current difiere del objetivo $ANGULAR_CLI_VERSION; se ajustará."
  info "Instalando Angular CLI @${ANGULAR_CLI_VERSION} ..."
  npm install -g "@angular/cli@${ANGULAR_CLI_VERSION}" || { error "Falló instalación de Angular CLI"; return 1; }
  hash -r 2>/dev/null || true
  local installed
  installed="$(npm list -g --depth=0 @angular/cli 2>/dev/null | grep -oE '@angular/cli@[0-9]+\.[0-9]+\.[0-9]+' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
  if [ "$installed" = "$ANGULAR_CLI_VERSION" ]; then success "Angular CLI $installed instalado"
  else warn "Angular CLI no se pudo confirmar (detectado: ${installed:-ninguno})"; fi
}
