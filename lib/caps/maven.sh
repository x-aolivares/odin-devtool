# --- Capability: maven ------------------------------------------------------
cap_version_maven() { echo "$MAVEN_VERSION"; }
cap_path_maven()    { echo "$TOOLS_DIR/maven"; }

maven_ver() {
  "$1" -v 2>/dev/null | head -n 1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true
}

# Deja un Maven en el PATH (sesión + ~/.bashrc) y exporta MAVEN_HOME.
# Sin argumento usa el gestionado por Odin; con argumento, ese home (sistema).
maven_activate() {
  local dest="${1:-}" home
  if [ -n "$dest" ]; then
    home="$dest"  # home de sistema aceptado tal cual
  else
    # Gestionado por Odín: el ejecutable vive en current/bin (layout
    # versionado), no en la base. Persistir la base dejaba el PATH de
    # Windows sin efecto (PowerShell seguía resolviendo al Maven viejo).
    home="$(cap_current_link maven)"
    [ -d "$home/bin" ] || home="$(cap_path_maven)"
    dest="$home"
  fi
  prepend_path "$home/bin"
  persist_path "$(win_to_posix "$home/bin")" "Maven"
  export MAVEN_HOME="$(win_to_posix "$home")"
  local bashrc="$HOME/.bashrc" marker="# odin: MAVEN_HOME"
  if [ -f "$bashrc" ] && ! grep -qF "$marker" "$bashrc"; then
    { echo ""; echo "$marker"; echo "export MAVEN_HOME=\"$(win_to_posix "$home")\""; } >> "$bashrc"
    success "MAVEN_HOME configurado en ~/.bashrc"
  fi
  # PowerShell/IntelliJ/VS Code no leen ~/.bashrc: MAVEN_HOME también va a
  # la variable de Usuario de Windows.
  if [ "$PLATFORM" = "windows" ]; then
    persist_windows_user_env MAVEN_HOME "$(win_to_posix "$home")"
  fi
}

ensure_maven() {
  local base; base="$(cap_path_maven)"
  cap_migrate_legacy_layout maven ""
  local dest; dest="$(cap_version_dir maven "$MAVEN_VERSION")"
  local current_link; current_link="$(cap_current_link maven)"
  local bin_dir="$dest/bin"

  # Maven necesita un JDK: si esta shell no heredó JAVA_HOME, tomarlo del
  # Java gestionado por Odin.
  if [ -z "${JAVA_HOME:-}" ] && [ -d "$TOOLS_DIR/java/bin" ]; then
    export JAVA_HOME="$(win_to_posix "$TOOLS_DIR/java")"
  fi

  # Ya instalado por Odin aunque esta shell no tenga cargado el PATH todavía.
  local managed_mvn=""
  if [ -x "$bin_dir/mvn" ]; then managed_mvn="$bin_dir/mvn";
  elif [ -f "$bin_dir/mvn.cmd" ]; then managed_mvn="$bin_dir/mvn.cmd"; fi
  if [ -n "$managed_mvn" ]; then
    local ver; ver="$(maven_ver "$managed_mvn")"
    # Igualdad exacta: un prefijo aceptaría otra versión (3.9.1 vs 3.9.16).
    if [ "$ver" = "$MAVEN_VERSION" ]; then
      cap_mark_version_installed maven "$ver" 1
      success "Maven $ver ya instalado por Odin ($dest)"
      maven_activate
      return 0
    fi
    info "Maven $ver difiere de $MAVEN_VERSION; se instala la versión pedida."
  fi

  # Maven de sistema: se acepta solo si es exactamente la versión objetivo.
  if command -v mvn >/dev/null 2>&1; then
    local mvn_path ver
    mvn_path="$(command -v mvn)"
    ver="$(maven_ver "$mvn_path")"
    if [ "$ver" = "$MAVEN_VERSION" ]; then
      success "Maven $ver encontrado: $mvn_path"
      # Dejar MAVEN_HOME exportado/persistido también en este camino: derivar
      # el home desde el binario (resolviendo symlinks) y confirmar que es un
      # home de Maven (tiene conf/ o boot/) antes de persistirlo.
      local resolved sys_home
      resolved="$(readlink -f "$mvn_path" 2>/dev/null || echo "$mvn_path")"
      sys_home="$(dirname "$(dirname "$resolved")")"
      if [ -d "$sys_home/conf" ] || [ -d "$sys_home/boot" ]; then
        maven_activate "$sys_home"
      else
        warn "No se pudo derivar MAVEN_HOME desde $mvn_path; revisá tu instalación de Maven de sistema."
      fi
      return 0
    fi
    info "Maven del sistema (${ver:-sin versión legible}) difiere de $MAVEN_VERSION; se instala el gestionado."
  fi

  local archive="apache-maven-${MAVEN_VERSION}-bin.tar.gz"
  local url="https://dlcdn.apache.org/maven/maven-3/${MAVEN_VERSION}/binaries/${archive}"
  local archive_url="https://archive.apache.org/dist/maven/maven-3/${MAVEN_VERSION}/binaries/${archive}"
  local tmp="$TOOLS_DIR/${archive}"
  info "Descargando Maven ${MAVEN_VERSION} desde Apache ..."
  rm -f "$tmp" 2>/dev/null || true
  if ! download "$url" "$tmp"; then
    # dlcdn solo conserva las últimas versiones por línea; el resto vive en archive.
    warn "dlcdn no respondió por ${MAVEN_VERSION}; probando archive.apache.org ..."
    rm -f "$tmp" 2>/dev/null || true
    download "$archive_url" "$tmp" || { error "Falló descarga de Maven $MAVEN_VERSION"; return 1; }
  fi

  info "Extrayendo Maven en $dest ..."
  rm -rf "$dest" "$TOOLS_DIR/apache-maven-${MAVEN_VERSION}"
  mkdir -p "$(dirname "$dest")"
  # Extraer en el dir de versiones con ruta relativa: en Windows/MSYS, un
  # path con "C:/" hace que GNU tar lo interprete como host remoto.
  local _extract_dir; _extract_dir="$(dirname "$dest")"
  if ! (cd "$_extract_dir" && tar -xzf "$TOOLS_DIR/$archive"); then
    rm -f "$tmp" 2>/dev/null || true
    error "No se pudo extraer Maven. Necesitás 'tar' (incluido en Git Bash)."
    return 1
  fi
  mv "$_extract_dir/apache-maven-${MAVEN_VERSION}" "$dest"
  rm -f "$tmp"
  [ "$PLATFORM" = "windows" ] || chmod +x "$dest/bin/mvn" 2>/dev/null || true

  cap_mark_version_installed maven "$MAVEN_VERSION" 1
  maven_activate
  hash -r 2>/dev/null || true
  if command -v mvn >/dev/null 2>&1; then
    success "Maven listo: $(mvn -v 2>/dev/null | head -n 1 | tr -d '\r')"
  else
    error "Maven instalado en $dest pero no quedó en PATH. Revisá $bin_dir"
    return 1
  fi
}
