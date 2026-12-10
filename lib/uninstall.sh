# --- Uninstall (dependencias a mano + Odín completo) ----------------------
# Dos niveles, sin tocar el contrato que usan Horus/Ares como hijos
# (`install.sh --service <svc> --release`, que sigue existiendo tal cual):
#
#   odin uninstall <dep>[,<dep>...]   Libera SOLO al consumidor 'user' de esas
#                                      dependencias. Si no queda ningún otro
#                                      consumidor, borra la instalación y el
#                                      .state (y el pin local asociado).
#   odin uninstall --all              Lo mismo, para TODAS las dependencias
#                                      donde 'user' está registrado.
#   odin uninstall odin [--purge]     Desinstala el propio Odín: wrapper,
#                                      bloques de PATH, pin local y estado.
#                                      Con --purge también tools/ + state/.
#                                      Ver uninstall.sh (one-liner) para el
#                                      camino completo con borrado del clon.
#
# Guardas: nunca borra una dependencia con otros consumidores vivos salvo
# --force explícito (con advertencia, nunca en silencio).

UNINSTALL_FORCE=0

# Quita el pin local de una capacidad (en toolchain.local.env).
clear_local_pin() {
  local cap="$1" key file tmp
  key="$(cap_env_key "$cap")"
  [ -n "$key" ] || return 0
  file="$TOOLCHAIN_LOCAL_FILE"
  [ -f "$file" ] || return 0
  tmp="${file}.tmp.$$"
  grep -vE "^[[:space:]]*${key}=" "$file" > "$tmp" || true
  mv -f "$tmp" "$file"
}

# Borra una dependencia instalada + su registro (ya sin consumidores).
remove_dependency_install() {
  # $1 = cap
  local cap="$1" path
  path="$(reg_get_field "$cap" path)"
  [ -n "$path" ] || path="$(cap_path "$cap")"
  if [ -n "$path" ] && [ -e "$path" ]; then
    info "[$cap] eliminando $path ..."
    if rm -rf "$path"; then
      success "[$cap] eliminado"
    else
      warn "[$cap] no se pudo borrar $path (revisá permisos)"
      return 1
    fi
  else
    info "[$cap] sin instalación en disco que borrar ($path)"
  fi
  rm -f "$(reg_file "$cap")"
  clear_local_pin "$cap"
}

# Libera a 'user' de UNA dependencia y hace GC si queda sola.
# Retorna 0 si quedó desinstalada o ya no estaba; 1 si sigue viva por otros.
uninstall_dependency_for_user() {
  # $1 = cap normalizada
  local cap="$1"
  local f; f="$(reg_file "$cap")"
  if [ ! -f "$f" ]; then
    info "[$cap] no está registrado en Odín (nada que desinstalar)"
    return 0
  fi
  if ! reg_list_consumers "$cap" | grep -qFx "user"; then
    info "[$cap] 'user' no es consumidor (consumidores: $(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//'))"
    return 0
  fi
  reg_remove_consumer "$cap" "user"
  info "[$cap] consumidor 'user' desregistrado"
  local remaining; remaining="$(reg_list_consumers "$cap" | grep -c . 2>/dev/null || true)"
  remaining="${remaining:-0}"
  if [ "$remaining" -eq 0 ]; then
    info "[$cap] sin consumidores -> eliminando instalación"
    remove_dependency_install "$cap"
    return 0
  fi
  if [ "$UNINSTALL_FORCE" -eq 1 ]; then
    local who; who="$(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//')"
    warn "[$cap] --force: se elimina igual aunque lo usan: $who"
    remove_dependency_install "$cap"
    return 0
  fi
  local who; who="$(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//')"
  warn "[$cap] se conserva: todavía lo usan: $who  (si querés forzarlo: odin uninstall $cap --force)"
  return 1
}

uninstall_deps_for_user() {
  # $1 = lista separada por comas de dependencias (forma dep[:versión] tolerada:
  # solo se usa el nombre). Sin lista → todas donde 'user' está registrado.
  local -a targets=()
  if [ -n "${1:-}" ]; then
    # Ojo: nada de `local IFS=','` — rompería el word-splitting de
    # is_known_cap/cap_* llamados desde acá adentro.
    local parts=() p c
    local _old_ifs="$IFS"
    IFS=','
    read -r -a parts <<< "$1"
    IFS="$_old_ifs"
    for p in "${parts[@]}"; do
      p="$(printf '%s' "$p" | tr -d '[:space:]')"
      p="${p%%:*}"
      [ -n "$p" ] || continue
      c="$(cap_norm "$p")"
      if ! is_known_cap "$c"; then
        error "Dependencia desconocida: '$p' (conocidas: $KNOWN_CAPS)"
        return 2
      fi
      targets+=("$c")
    done
  else
    # --all: todas las que tienen a 'user' registrado.
    local f cap
    for f in "$STATE_DIR"/*.state; do
      [ -f "$f" ] || continue
      cap="$(basename "$f" .state)"
      is_known_cap "$cap" || continue
      if reg_list_consumers "$cap" | grep -qFx "user"; then
        targets+=("$cap")
      fi
    done
  fi
  if [ "${#targets[@]}" -eq 0 ]; then
    info "Sin dependencias registradas para 'user' (nada que desinstalar)"
    return 0
  fi
  local -a done_list=() kept_list=() failed_list=()
  local c
  for c in "${targets[@]}"; do
    if uninstall_dependency_for_user "$c"; then
      done_list+=("$c")
    else
      kept_list+=("$c")
    fi
  done
  echo
  info "Resumen uninstall (user):"
  echo "  desinstaladas: ${done_list[*]:-ninguna}"
  echo "  conservadas (otros consumidores): ${kept_list[*]:-ninguna}"
  [ "${#kept_list[@]}" -eq 0 ]
}

# Quita de ~/.bashrc los bloques que Odín persistió (`# odin: <label>`
# + el `if [ -d ... ]` siguiente de persist_path, y exports sueltos
# tipo JAVA_HOME/MAVEN_HOME marcados igual).
remove_odin_bashrc_blocks() {
  local bashrc="$HOME/.bashrc"
  [ -f "$bashrc" ] || return 0
  grep -qF '# odin:' "$bashrc" || return 0
  local tmp; tmp="$(mktemp "${bashrc}.XXXXXX")"
  awk '
    BEGIN { skip=0 }
    {
      if (index($0, "# odin:") > 0) { skip=1; next }
      if (skip) {
        if ($0 ~ /^fi$/) { skip=0; next }
        # export suelto de una línea (JAVA_HOME/MAVEN_HOME)
        if ($0 ~ /^export /) { skip=0; next }
        next
      }
      print $0
    }
  ' "$bashrc" > "$tmp"
  mv "$tmp" "$bashrc"
  success "Bloques de Odín eliminados de ~/.bashrc"
}

uninstall_odin_itself() {
  # $1 = --purge (1/0): borra también tools/ y state/.
  local purge="${1:-0}"
  info "Desinstalando Odín (comando + estado)..."
  # 1) El comando.
  rm -f "$ODIN_HOME/bin/odin"
  success "Comando 'odin' eliminado ($ODIN_HOME/bin/odin)"
  # 2) PATH/bloques en ~/.bashrc.
  remove_odin_bashrc_blocks
  # 3) Pin local.
  rm -f "$TOOLCHAIN_LOCAL_FILE"
  success "Pin local eliminado ($TOOLCHAIN_LOCAL_FILE)"
  if [ "$purge" = "1" ]; then
    info "[purge] eliminando $TOOLS_DIR y $STATE_DIR ..."
    rm -rf "$TOOLS_DIR" "$STATE_DIR"
    rm -f "$ODIN_HOME/toolchain.local.env"
    success "[purge] Runtimes y registro eliminados. (Corré 'sync'/'install' de Horus/Ares para reinstalarlos si los necesitás)"
  else
    # Sin purge: se conserva tools/+state/. Solo se borran los wrappers bin.
    warn "Sin --purge se conservan $TOOLS_DIR y $STATE_DIR (las dependencias quedan en disco; liberá con 'odin uninstall …' primero si querés limpiarlas)"
    rmdir "$ODIN_HOME/bin" 2>/dev/null || true
  fi
  echo
  echo "Siguientes pasos:"
  echo "  source ~/.bashrc          # aplicar el PATH limpio en esta terminal"
  echo "  (el comando 'odin' ya no debería resolver)"
}
