# --- Capability: python ---------------------------------------------------
cap_version_python() { echo "$PYTHON_VERSION"; }
cap_path_python()    { echo "$TOOLS_DIR/python"; }

# Política de índice pip (centralizada). Por defecto PyPI público para evitar
# índices corporativos que sirven artefactos corruptos (ej. setuptools 0 bytes).
odin_pip_index_args() {
  # Imprime args de índice para pip (se usan sin comillas en invocaciones simples).
  local idx="${ODIN_PIP_INDEX_URL-${PIP_INDEX_URL-https://pypi.org/simple}}"
  if [ -n "$idx" ]; then
    printf '%s
' "--index-url" "$idx"
  fi
}

odin_pip_install() {
  # $1 = python exe, resto = paquetes/args de pip install
  local pyexe="$1"; shift
  local idx="${ODIN_PIP_INDEX_URL-${PIP_INDEX_URL-https://pypi.org/simple}}"
  local -a args=( -m pip install --no-warn-script-location )
  [ -n "$idx" ] && args+=( --index-url "$idx" )
  # Solo heredar extra-index si el usuario lo pidió explícitamente.
  if [ -n "${ODIN_PIP_EXTRA_INDEX_URL:-}" ]; then
    args+=( --extra-index-url "$ODIN_PIP_EXTRA_INDEX_URL" )
  elif [ -n "${PIP_EXTRA_INDEX_URL:-}" ] && [ -n "${ODIN_PIP_INDEX_URL:-}" ]; then
    # Respeta PIP_EXTRA_INDEX_URL solo cuando se configuró ODIN_PIP_INDEX_URL explícitamente.
    args+=( --extra-index-url "$PIP_EXTRA_INDEX_URL" )
  fi
  "$pyexe" "${args[@]}" "$@"
}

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

ensure_python_build_tools() {
  # setuptools+wheel son necesarios para builds con --no-build-isolation.
  # Política por defecto: PyPI público (evita artefactos corruptos en índices corporativos).
  local pyexe="$1"
  if "$pyexe" -c "import setuptools, wheel" >/dev/null 2>&1; then
    return 0
  fi
  if odin_pip_install "$pyexe" setuptools wheel >/dev/null 2>&1; then
    return 0
  fi
  warn "Fallo instalando setuptools/wheel con la política configurada; reintentando con PyPI público..."
  if "$pyexe" -m pip install --no-warn-script-location --index-url https://pypi.org/simple setuptools wheel >/dev/null 2>&1; then
    return 0
  fi
  warn "No se pudieron instalar setuptools/wheel en $pyexe (algunos builds van a fallar)."
  return 1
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
      # setuptools/wheel pueden faltar si el índice corporativo falló antes.
      ensure_python_build_tools "$pyexe" || true
      cap_mark_version_installed python "$ver" 1
      success "Python $ver ya instalado (con pip) ($pyexe)"
      prepend_path "$current_link"
      [ "$PLATFORM" = "windows" ] && [ -d "$dest/Scripts" ] && prepend_path "$current_link/Scripts"
      [ "$PLATFORM" != "windows" ] && prepend_path "$current_link/bin"
      # Repersistir también en el camino rápido: si el PATH de Windows/.bashrc
      # se limpió, la próxima sesión PowerShell/apps debe seguir resolviendo
      # a este Python (current/, no la base del layout versionado).
      persist_path "$(win_to_posix "$current_link")" "Odin Python"
      if [ "$PLATFORM" = "windows" ]; then
        [ -d "$dest/Scripts" ] && persist_path "$(win_to_posix "$current_link/Scripts")" "Odin Python Scripts"
      else
        persist_path "$(win_to_posix "$current_link/bin")" "Odin Python"
      fi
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
      ensure_python_build_tools "$dest/python.exe" || true
      cap_mark_version_installed python "$PYTHON_VERSION" 1
      prepend_path "$current_link"
      prepend_path "$current_link/Scripts"
      persist_path "$(win_to_posix "$current_link")" "Odin Python"
      persist_path "$(win_to_posix "$current_link/Scripts")" "Odin Python Scripts"
      ;;
    mac|linux)
      # 1) Python del sistema/PATH que cumple exactamente.
      local _cand _ver
      for _cand in python3 python3.14 python; do
        if command -v "$_cand" >/dev/null 2>&1; then
          _ver="$("$_cand" -V 2>&1 | awk '{print $2}' || true)"
          if [[ "$_ver" == "$PYTHON_VERSION"* ]]; then
            mkdir -p "$dest/bin"
            ln -sf "$(command -v "$_cand")" "$dest/bin/python3"
            [ -x "$dest/bin/python3" ] || cp "$(command -v "$_cand")" "$dest/bin/python3"
            ln -sf "python3" "$dest/bin/python" 2>/dev/null || true
            cap_mark_version_installed python "$_ver" 1
            prepend_path "$current_link/bin"
            persist_path "$(win_to_posix "$current_link/bin")" "Odin Python"
            success "Python del sistema cumple ($_ver)"
            return 0
          fi
        fi
      done
      # 2) Instalaciones gestionadas por uv (python-build-standalone), comunes en Codespaces.
      local _uvpy
      for _uvpy in \
        "$HOME/.local/share/uv/python"/cpython-"${PYTHON_VERSION}"-*/bin/python3 \
        "$HOME/.local/share/uv/python"/cpython-"${PYTHON_VERSION%.*}"*-*/bin/python3; do
        if [ -x "$_uvpy" ]; then
          _ver="$("$_uvpy" -V 2>&1 | awk '{print $2}' || true)"
          if [[ "$_ver" == "$PYTHON_VERSION"* ]]; then
            mkdir -p "$dest/bin"
            ln -sf "$_uvpy" "$dest/bin/python3"
            ln -sf "python3" "$dest/bin/python" 2>/dev/null || true
            cap_mark_version_installed python "$_ver" 1
            prepend_path "$current_link/bin"
            persist_path "$(win_to_posix "$current_link/bin")" "Odin Python"
            success "Python (uv) cumple ($_ver): $_uvpy"
            return 0
          fi
        fi
      done
      # 3) Intentar instalar con uv si está disponible.
      if command -v uv >/dev/null 2>&1; then
        info "Instalando Python $PYTHON_VERSION con uv ..."
        if uv python install "$PYTHON_VERSION" >/dev/null 2>&1; then
          _uvpy="$(uv python find "$PYTHON_VERSION" 2>/dev/null || true)"
          if [ -n "$_uvpy" ] && [ -x "$_uvpy" ]; then
            _ver="$("$_uvpy" -V 2>&1 | awk '{print $2}' || true)"
            mkdir -p "$dest/bin"
            ln -sf "$_uvpy" "$dest/bin/python3"
            ln -sf "python3" "$dest/bin/python" 2>/dev/null || true
            cap_mark_version_installed python "${_ver:-$PYTHON_VERSION}" 1
            prepend_path "$current_link/bin"
            persist_path "$(win_to_posix "$current_link/bin")" "Odin Python"
            success "Python $PYTHON_VERSION instalado via uv ($_uvpy)"
            return 0
          fi
        fi
      fi
      # 4) Último recurso: aceptar python3 del sistema si coincide en major.minor (con aviso).
      if command -v python3 >/dev/null 2>&1; then
        _ver="$(python3 -V 2>&1 | awk '{print $2}' || true)"
        if [[ "$_ver" == "${PYTHON_VERSION%.*}"* ]]; then
          warn "No se encontró Python $PYTHON_VERSION exacto; se usa python3 del sistema ($_ver, misma minor)."
          mkdir -p "$dest/bin"
          ln -sf "$(command -v python3)" "$dest/bin/python3"
          ln -sf "python3" "$dest/bin/python" 2>/dev/null || true
          cap_mark_version_installed python "$_ver" 1
          prepend_path "$current_link/bin"
          persist_path "$(win_to_posix "$current_link/bin")" "Odin Python"
          success "Python del sistema aceptado ($_ver)"
          return 0
        fi
      fi
      error "No pude instalar Python $PYTHON_VERSION en $PLATFORM automáticamente. Instalalo (ej. 'uv python install $PYTHON_VERSION') y reintentá."
      return 1
      ;;
  esac
  hash -r 2>/dev/null || true
  success "Python $PYTHON_VERSION instalado"
}
