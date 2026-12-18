# --- Capability: java -----------------------------------------------------
cap_version_java() { echo "$JAVA_VERSION"; }
cap_path_java()    { echo "$TOOLS_DIR/java"; }

ensure_java() {
  local required_major="$JAVA_VERSION"
  local base; base="$(cap_path_java)"
  cap_migrate_legacy_layout java ""
  local dest; dest="$(cap_version_dir java "$required_major")"
  local current_link; current_link="$(cap_current_link java)"
  # Ya instalado por Odin aunque esta shell no tenga cargado el PATH todavía.
  if [ -x "$dest/bin/java" ]; then
    local ver; ver="$("$dest/bin/java" -version 2>&1 | head -n 1 || true)"
    case "$ver" in
      *\"${required_major}.*|*\"${required_major}\"*)
        cap_mark_version_installed java "$required_major" 1
        success "Java ${ver} ya instalado por Odin ($dest)"
        prepend_path "$current_link/bin"
        persist_path "$(win_to_posix "$current_link/bin")" "Java"
        export JAVA_HOME="$(win_to_posix "$current_link")"
        if [ "$PLATFORM" = "windows" ]; then
          persist_windows_user_env JAVA_HOME "$(win_to_posix "$current_link")"
        fi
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
  # (solo esta versión: las demás quedan intactas en versions/)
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
    local tmpdir="$TOOLS_DIR/.java-tmp"
    rm -rf "$tmpdir" || true
    mv "$inner" "$tmpdir" || { error "No se pudo preparar Java extraído"; return 1; }
    rm -rf "$dest" || { error "No se pudo limpiar $dest (¿proceso usando Java?)"; rm -rf "$tmpdir"; return 1; }
    mv "$tmpdir" "$dest" || { error "No se pudo mover Java a $dest"; return 1; }
  fi
  cap_mark_version_installed java "$required_major" 1
  local bin_dir="$dest/bin"
  if [ -d "$bin_dir" ]; then
    prepend_path "$current_link/bin"
    persist_path "$(win_to_posix "$current_link/bin")" "Java"
    # JAVA_HOME debe apuntar al JDK real (contiene bin/java), no al raíz del layout.
    local java_home_target="$current_link"
    export JAVA_HOME="$(win_to_posix "$java_home_target")"
    local bashrc="$HOME/.bashrc" marker="# odin: JAVA_HOME"
    if [ -f "$bashrc" ]; then
      if ! grep -qF "$marker" "$bashrc"; then
        { echo ""; echo "$marker"; echo "export JAVA_HOME=\"$(win_to_posix "$java_home_target")\""; } >> "$bashrc"
        success "JAVA_HOME configurado en ~/.bashrc"
      else
        # Actualiza valor si el bloque existente apunta al raíz viejo (sin bin/java).
        local _tmp_bashrc
        _tmp_bashrc="$(mktemp "${bashrc}.XXXXXX" 2>/dev/null || echo "${bashrc}.tmp")"
        awk -v marker="$marker" -v val="export JAVA_HOME=\"$(win_to_posix "$java_home_target")\"" '
          $0==marker { print; getline; if ($0 ~ /^export JAVA_HOME=/) { print val } else { print val; print } ; next }
          { print }
        ' "$bashrc" > "$_tmp_bashrc" && mv "$_tmp_bashrc" "$bashrc"
      fi
    fi
    # PowerShell/IntelliJ/VS Code no leen ~/.bashrc: JAVA_HOME también va a
    # la variable de Usuario de Windows.
    if [ "$PLATFORM" = "windows" ]; then
      persist_windows_user_env JAVA_HOME "$(win_to_posix "$java_home_target")"
    fi
    hash -r 2>/dev/null || true
    if command -v java >/dev/null 2>&1; then success "Java listo: $(java -version 2>&1 | head -n 1)"
    else warn "Java instalado en $dest pero no quedó en PATH. Revisá $bin_dir"; fi
  else
    error "No se encontró bin/java dentro de $dest"; return 1
  fi
}
