# --- Capability: java -----------------------------------------------------
cap_version_java() { echo "$JAVA_VERSION"; }
cap_path_java()    { echo "$TOOLS_DIR/java"; }

ensure_java() {
  local required_major="$JAVA_VERSION" dest; dest="$(cap_path_java)"
  # Ya instalado por Odin aunque esta shell no tenga cargado el PATH todavía.
  if [ -x "$dest/bin/java" ]; then
    local ver; ver="$("$dest/bin/java" -version 2>&1 | head -n 1 || true)"
    case "$ver" in
      *\"${required_major}.*|*\"${required_major}\"*)
        success "Java ${ver} ya instalado por Odin ($dest)"
        prepend_path "$dest/bin"
        return 0
        ;;
    esac
  fi
  if command -v java >/dev/null 2>&1; then
    local ver; ver="$(java -version 2>&1 | head -n 1 || true)"
    case "$ver" in
      *\"${required_major}.*|*\"${required_major}\"*)
        success "Java encontrado: ${ver}"
        return 0
        ;;
    esac
    if cap_was_explicit java; then
      warn "El java del PATH (${ver}) no cumple el major pedido (${required_major}); se instala el gestionado por Odin."
    else
      warn "El java del PATH (${ver}) difiere del major objetivo (${required_major}); se instala el gestionado por Odin."
    fi
  fi
  local api_os api_arch archive ext
  case "$PLATFORM" in
    windows) api_os="windows"; ext="zip" ;;
    mac)     api_os="mac";     ext="tar.gz" ;;
    *)       api_os="linux";   ext="tar.gz" ;;
  esac
  case "$ARCH_NORM" in
    arm64) api_arch="aarch64" ;;
    *)     api_arch="x64" ;;
  esac
  local url="https://api.adoptium.net/v3/binary/latest/${required_major}/ga/${api_os}/${api_arch}/jdk/hotspot/normal/eclipse"
  local tmp="$TOOLS_DIR/java-download.${ext}"
  info "Descargando Java ${required_major} (Temurin, ${api_os}-${api_arch}) ..."
  rm -f "$tmp" 2>/dev/null || true
  download "$url" "$tmp" || { error "Falló descarga de Java"; return 1; }
  info "Extrayendo Java en $dest ..."
  rm -rf "$dest"; mkdir -p "$dest"
  if [ "$ext" = "zip" ]; then
    if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp" -d "$dest"
    elif command -v powershell.exe >/dev/null 2>&1; then
      powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$tmp" 2>/dev/null || echo "$tmp")' -DestinationPath '$(cygpath -w "$dest" 2>/dev/null || echo "$dest")'"
    else rm -f "$tmp"; error "Necesito unzip o PowerShell para extraer Java"; return 1; fi
  else
    tar -xzf "$tmp" -C "$dest"
  fi
  rm -f "$tmp"
  local inner; inner="$(find "$dest" -mindepth 1 -maxdepth 1 -type d | head -n 1 || true)"
  if [ -n "$inner" ] && [ -d "$inner/bin" ]; then
    local tmpdir="$TOOLS_DIR/.java-tmp"; rm -rf "$tmpdir"; mv "$inner" "$tmpdir"; rm -rf "$dest"; mv "$tmpdir" "$dest"
  fi
  local bin_dir="$dest/bin"
  if [ -d "$bin_dir" ]; then
    prepend_path "$bin_dir"
    persist_path "$(win_to_posix "$bin_dir")" "Java"
    export JAVA_HOME="$(win_to_posix "$dest")"
    local bashrc="$HOME/.bashrc" marker="# odin: JAVA_HOME"
    if [ -f "$bashrc" ] && ! grep -qF "$marker" "$bashrc"; then
      { echo ""; echo "$marker"; echo "export JAVA_HOME=\"$(win_to_posix "$dest")\""; } >> "$bashrc"
      success "JAVA_HOME configurado en ~/.bashrc"
    fi
    hash -r 2>/dev/null || true
    if command -v java >/dev/null 2>&1; then success "Java listo: $(java -version 2>&1 | head -n 1)"
    else warn "Java instalado en $dest pero no quedó en PATH. Revisá $bin_dir"; fi
  else
    error "No se encontró bin/java dentro de $dest"; return 1
  fi
}
