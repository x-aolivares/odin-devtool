# --- Capability: python ---------------------------------------------------
cap_version_python() { echo "$PYTHON_VERSION"; }
cap_path_python()    { echo "$TOOLS_DIR/python"; }

# Deja pip utilizable en un Python embed ya extraído. El embed reciente
# (3.15+) ya no lo trae: se instala con get-pip.py del propio intérprete.
# Retorna 0 solo si `python -m pip --version` responde al final.
ensure_embed_paths() {
  # Habilita site-packages en TODOS los ._pth del embed (ver ensure_python:
  # mezclar versiones deja ._pth viejos que el intérprete nuevo no lee).
  local dest="$1" pth
  for pth in "$dest"/python*._pth; do
    [ -f "$pth" ] || continue
    grep -qx 'import site' "$pth" || echo 'import site' >> "$pth"
    grep -qx 'Lib\\site-packages' "$pth" || echo 'Lib\site-packages' >> "$pth"
  done
}

ensure_python_pip() {
  # $1 = ruta al ejecutable python
  local pyexe="$1"
  # Sin site-packages en el sys.path, get-pip instala en un sitio invisible:
  # primero el parcheo de ._pth, después el chequeo de pip.
  ensure_embed_paths "$(dirname "$pyexe")"
  if "$pyexe" -m pip --version >/dev/null 2>&1; then
    return 0
  fi
  local getpip="$TOOLS_DIR/get-pip.py"
  download "https://bootstrap.pypa.io/get-pip.py" "$getpip" \
    || { error "No se pudo descargar get-pip.py para instalar pip en $pyexe"; return 1; }
  "$pyexe" "$getpip" --no-warn-script-location >/dev/null 2>&1 || true
  rm -f "$getpip"
  if ! "$pyexe" -m pip --version >/dev/null 2>&1; then
    error "$pyexe quedó SIN pip utilizable tras get-pip.py (revisá el embed de python.org)."
    return 1
  fi
  return 0
}

ensure_python() {
  local base; base="$(cap_path_python)"
  # Layout versionado: versions/<ver>/ + current -> versions/<activa>.
  # $dest = carpeta de la versión objetivo; $base/current es lo que va al PATH.
  cap_migrate_legacy_layout python ""
  local dest; dest="$(cap_version_dir python "$PYTHON_VERSION")"
  local current_link; current_link="$(cap_current_link python)"
  local pyexe
  if [ "$PLATFORM" = "windows" ]; then pyexe="$dest/python.exe"; else pyexe="$dest/bin/python3"; fi
  # Ya instalado (esta versión exacta en disco): reutilizar sin descargar.
  if [ -x "$pyexe" ]; then
    local ver; ver="$($pyexe -V 2>&1 | awk '{print $2}' || true)"
    if [[ "$ver" == "$PYTHON_VERSION"* ]]; then
      if ! ensure_python_pip "$pyexe"; then
        error "Python $ver está instalado pero SIN pip; no se registra como OK. (Reintentá o desinstalá la dependencia: odin uninstall python)"
        return 1
      fi
      cap_mark_version_installed python "$ver" 1
      success "Python $ver ya instalado (con pip) ($pyexe)"
      prepend_path "$current_link"
      [ "$PLATFORM" = "windows" ] && [ -d "$dest/Scripts" ] && prepend_path "$current_link/Scripts"
      [ "$PLATFORM" != "windows" ] && prepend_path "$current_link/bin"
      hash -r 2>/dev/null || true
      return 0
    fi
    info "Python $ver difiere de $PYTHON_VERSION; se instala la versión pedida."
  fi
  info "Instalando Python $PYTHON_VERSION ..."
  mkdir -p "$dest"
  case "$PLATFORM" in
    windows)
      local arch_tag="amd64"; [ "$ARCH_NORM" = "arm64" ] && arch_tag="arm64"
      local url="https://www.python.org/ftp/python/${PYTHON_VERSION}/python-${PYTHON_VERSION}-embed-${arch_tag}.zip"
      local tmp="$TOOLS_DIR/python-embed.zip"
      download "$url" "$tmp"
      if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp" -d "$dest"
      elif command -v powershell.exe >/dev/null 2>&1; then
        powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$tmp" 2>/dev/null || echo "$tmp")' -DestinationPath '$(cygpath -w "$dest" 2>/dev/null || echo "$dest")'"
      else rm -f "$tmp"; error "Necesito unzip o PowerShell para extraer Python"; return 1; fi
      rm -f "$tmp"
      # enable site-packages en el embed (helper compartido con la reparación
      # in situ: parchea todos los ._pth, no solo el primero).
      ensure_embed_paths "$dest"
      # ensure pip: el embed reciente (3.15+) ya no lo trae. Si no queda pip,
      # la instalación NO es usable: se reporta FALLÓ (nada de éxito falso).
      if ! ensure_python_pip "$dest/python.exe"; then
        return 1
      fi
      # El get-pip actual solo instala pip; los builds (setuptools.build_meta)
      # necesitan setuptools+wheel ya presentes en el interprete.
      "$dest/python.exe" -m pip install --no-warn-script-location setuptools wheel >/dev/null 2>&1 \
        || warn "No se pudieron instalar setuptools/wheel en Python $PYTHON_VERSION (algunos builds van a fallar)."
      cap_mark_version_installed python "$PYTHON_VERSION" 1
      prepend_path "$current_link"
      prepend_path "$current_link/Scripts"
      persist_path "$(win_to_posix "$base")" "Odin Python"
      persist_path "$(win_to_posix "$base/Scripts")" "Odin Python Scripts"
      ;;
    mac)
      # Camino rápido: el python3 del sistema ya cumple -> symlink.
      if command -v python3 >/dev/null 2>&1; then
        local sysver; sysver="$(python3 -V 2>&1 | awk '{print $2}' || true)"
        if [[ "$sysver" == "$PYTHON_VERSION"* ]]; then
          mkdir -p "$dest/bin"
          ln -sf "$(command -v python3)" "$dest/bin/python3"
          cap_mark_version_installed python "$sysver" 1
          prepend_path "$current_link/bin"
          persist_path "$(win_to_posix "$base/bin")" "Odin Python"
          success "Python del sistema cumple ($sysver)"; return 0
        fi
      fi
      # Instalación puntual desde python.org (build por arquitectura), sin sudo:
      # el tarball portable deja un árbol con bin/python3 listo para usar.
      local arch_tag=""
      case "$ARCH_NORM" in
        arm64) arch_tag="macosx11.0-arm64" ;;
        *) arch_tag="macosx10.9-x86_64" ;;
      esac
      local py_url="https://www.python.org/ftp/python/${PYTHON_VERSION}/python-${PYTHON_VERSION}-${arch_tag}.tar.gz"
      local py_tgz="$TOOLS_DIR/python-${PYTHON_VERSION}-${arch_tag}.tar.gz"
      info "Descargando Python ${PYTHON_VERSION} (${arch_tag}) desde python.org ..."
      rm -f "$py_tgz" 2>/dev/null || true
      if ! download "$py_url" "$py_tgz"; then
        error "No se pudo descargar Python ${PYTHON_VERSION} para ${arch_tag} desde $py_url"
        return 1
      fi
      rm -rf "$dest"; mkdir -p "$dest"
      # Extraer con ruta relativa: tar de macOS interpreta "C:/" como host si
      # la ruta es absoluta estilo Windows; acá es POSIX, pero el cuidado no daña.
      if ! (cd "$dest" && tar -xzf "$py_tgz"); then
        rm -f "$py_tgz"
        error "No se pudo extraer Python ${PYTHON_VERSION}."
        return 1
      fi
      rm -f "$py_tgz"
      # El árbol puede venir como Python.framework o plano: normalizar a bin/.
      if [ ! -x "$dest/bin/python3" ] && [ -d "$dest/Python.framework" ]; then
        mkdir -p "$dest/bin"
        ln -sf "$dest/Python.framework/Versions/Current/bin/python3" "$dest/bin/python3" 2>/dev/null || true
      fi
      if [ ! -x "$dest/bin/python3" ] && [ -d "$dest"/python*/bin ]; then
        local _inner; _inner="$(echo "$dest"/python* | head -n1)"
        [ -d "$_inner" ] && mv "$_inner"/* "$dest"/ 2>/dev/null || true
      fi
      if [ ! -x "$dest/bin/python3" ]; then
        error "La descarga de Python ${PYTHON_VERSION} no dejó bin/python3 en $dest (layout inesperado)."
        return 1
      fi
      if ! ensure_python_pip "$dest/bin/python3"; then
        return 1
      fi
      "$dest/bin/python3" -m pip install --no-warn-script-location setuptools wheel >/dev/null 2>&1 \
        || warn "No se pudieron instalar setuptools/wheel en Python $PYTHON_VERSION."
      cap_mark_version_installed python "$PYTHON_VERSION" 1
      prepend_path "$current_link/bin"
      persist_path "$(win_to_posix "$base/bin")" "Odin Python"
      ;;
    linux)
      # En Linux se reutiliza el python3 del sistema si cumple; si no, se
      # instruye (compilar desde fuentes queda fuera de alcance v1).
      if command -v python3 >/dev/null 2>&1; then
        local sysver; sysver="$(python3 -V 2>&1 | awk '{print $2}' || true)"
        if [[ "$sysver" == "$PYTHON_VERSION"* ]]; then
          mkdir -p "$dest/bin"
          ln -sf "$(command -v python3)" "$dest/bin/python3"
          cap_mark_version_installed python "$sysver" 1
          prepend_path "$current_link/bin"
          persist_path "$(win_to_posix "$base/bin")" "Odin Python"
          success "Python del sistema cumple ($sysver)"; return 0
        fi
      fi
      error "Instalación automática de Python $PYTHON_VERSION en Linux no implementada en v1; instalalo y reintentá."; return 1
      ;;
  esac
  hash -r 2>/dev/null || true
  success "Python $PYTHON_VERSION instalado"
}
