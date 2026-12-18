# --- Capability: awscli ---------------------------------------------------
cap_version_awscli() { echo "$AWSCLI_VERSION"; }
cap_path_awscli()    { echo "$TOOLS_DIR/python"; } # installed via python pip

ensure_awscli() {
  # Preferir el Python de Odin; en Windows `python3` suele ser el stub de
  # Microsoft Store ("Python was not found"), que esta en el PATH pero no corre.
  local py=""
  local cand
  for cand in "$TOOLS_DIR/python/current/python.exe" "$TOOLS_DIR/python/current/bin/python3" "$TOOLS_DIR/python/python.exe" "$TOOLS_DIR/python/bin/python3" python3 python; do
    if [ -x "$cand" ] || command -v "$cand" >/dev/null 2>&1; then
      if "$cand" -V >/dev/null 2>&1; then py="$cand"; break; fi
    fi
  done
  [ -n "$py" ] || { error "Python no disponible para instalar awscli"; return 1; }

  # Versión objetivo: pin explícito (awscli:X.Y.Z), toolchain o ">= floor".
  if [ -n "${AWSCLI_VERSION:-}" ] && [ "$AWSCLI_VERSION" != "managed" ]; then
    local spec="awscli==${AWSCLI_VERSION}"
  else
    local spec="awscli>=1.45.0"
  fi

  if command -v aws >/dev/null 2>&1 && aws --version >/dev/null 2>&1; then
    local cur; cur="$(aws --version 2>&1 | head -n 1 || true)"
    local have; have="$(printf '%s' "$cur" | grep -oE 'aws-cli/[0-9]+\.[0-9]+\.[0-9]+' | cut -d/ -f2 || true)"
    if [ -n "${AWSCLI_VERSION:-}" ] && [ "$AWSCLI_VERSION" != "managed" ]; then
      if [ "$have" = "$AWSCLI_VERSION" ]; then
        success "AWS CLI $have encontrado: $cur"
        return 0
      fi
      info "AWS CLI del sistema es ${have:-sin versión legible}; se instala $spec en el Python de Odin."
    else
      success "AWS CLI encontrado: $cur"
      return 0
    fi
  fi
  info "Instalando AWS CLI (pip, usuario) ..."
  local _pip_index="${ODIN_PIP_INDEX_URL-${PIP_INDEX_URL-https://pypi.org/simple}}"
  local -a _pip_idx_args=()
  [ -n "$_pip_index" ] && _pip_idx_args+=(--index-url "$_pip_index")
  "$py" -m pip install --upgrade "${_pip_idx_args[@]}" "$spec" || { error "No se pudo instalar awscli"; return 1; }
  # El entrypoint `aws` queda en el Scripts/bin del Python usado: sin esto,
  # la verificación de abajo no lo encuentra en esta sesión.
  local _pydir; _pydir="$(dirname "$py")"
  if [ -d "$_pydir/Scripts" ]; then prepend_path "$_pydir/Scripts"; persist_path "$(win_to_posix "$_pydir/Scripts")" "Odin Python Scripts"; fi
  if [ -d "$_pydir/bin" ]; then prepend_path "$_pydir/bin"; persist_path "$(win_to_posix "$_pydir/bin")" "Odin Python bin"; fi
  hash -r 2>/dev/null || true
  if command -v aws >/dev/null 2>&1; then success "AWS CLI listo: $(aws --version 2>&1 | head -n 1)"
  else warn "awscli instalado pero 'aws' no quedó en PATH (revisá Scripts/bin de Python)"; fi
}
