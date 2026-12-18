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
UNINSTALL_SERVICE="user"

# Normaliza el nombre de servicio pedido en uninstall:
# el legado 'cli' es el mismo consumidor manual que hoy se llama 'user'.
normalize_uninstall_service() {
  if [ "$1" = "cli" ]; then printf '%s' "user"; else printf '%s' "$1"; fi
}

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
  # Dependencias "en paquete" dentro de OTRO runtime (awscli vive en el
  # Python de Odín; npm/angular en su Node): su `path` registrado es el
  # directorio del runtime compartido. Borrarlo acá eliminaría Python/Node
  # enteros. Para estas caps solo se desinstala el paquete, nunca el dir.
  case "$cap" in
    awscli|npm|angular)
      info "[$cap] es un paquete dentro de otro runtime: se desinstala el paquete, no el directorio $path"
      if [ "$cap" = "awscli" ]; then
        local _py=""
        for _py in "$TOOLS_DIR/python/current/python.exe" "$TOOLS_DIR/python/current/bin/python3" "$TOOLS_DIR/python/python.exe"; do
          [ -x "$_py" ] && { "$_py" -m pip uninstall -y awscli >/dev/null 2>&1 || true; break; }
        done
      else
        local _npm=""
        for _npm in "$TOOLS_DIR/node/current/npm.cmd" "$TOOLS_DIR/node/current/bin/npm" "$TOOLS_DIR/node/current/npm"; do
          [ -e "$_npm" ] && { "$_npm" uninstall -g "$([ "$cap" = "angular" ] && echo @angular/cli || echo npm)" >/dev/null 2>&1 || true; break; }
        done
      fi
      rm -f "$(reg_file "$cap")"
      clear_local_pin "$cap"
      restore_external_install "$cap" && clear_external_backup "$cap"
      return 0
      ;;
  esac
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
  # Simétrico a persist_path: quitar también del PATH de Usuario de Windows.
  if [ "$PLATFORM" = "windows" ]; then
    case "$path" in
      */python|*/node|*/java|*/maven|*/kafka|*/session-manager-plugin)
        unpersist_windows_user_path "$path"
        unpersist_windows_user_path "$path/Scripts"
        unpersist_windows_user_path "$path/bin"
        unpersist_windows_user_path "$path/current"
        unpersist_windows_user_path "$path/current/Scripts"
        unpersist_windows_user_path "$path/current/bin"
        unpersist_windows_user_path "$path/current/kafka-core/bin"
        ;;
    esac
  fi
  # Si antes de Odín había una instalación del sistema de esta dependencia,
  # rehabilitarla (PATH de Windows + Git Bash) y consumir el respaldo.
  if restore_external_install "$cap"; then
    clear_external_backup "$cap"
  fi
}

# Libera a UN servicio de UNA dependencia y hace GC si queda sola.
# $1 = cap normalizada, $2 = servicio (default 'user'; 'cli' se normaliza a 'user').
# Retorna: 0 = desinstalada de verdad;
#          1 = sigue viva (otros consumidores, o ese servicio no era consumidor);
#          2 = no estaba registrada (nada que hacer, no cuenta como desinstalada).
# Nunca reporta "desinstalada" si no se borró nada.
uninstall_dependency_for_service() {
  local cap="$1" svc="${2:-user}"
  svc="$(normalize_uninstall_service "$svc")"
  local f; f="$(reg_file "$cap")"
  if [ ! -f "$f" ]; then
    info "[$cap] no está registrado en Odín (nada que desinstalar)"
    return 2
  fi
  local was_svc=0
  if reg_list_consumers "$cap" | grep -qFx "$svc"; then
    was_svc=1
    reg_remove_consumer "$cap" "$svc"
    info "[$cap] consumidor '$svc' desregistrado"
  else
    info "[$cap] '$svc' no es consumidor (consumidores: $(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//'))"
  fi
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
  if [ "$was_svc" -eq 1 ]; then
    warn "[$cap] se conserva: todavía lo usan: $who  (si querés forzarlo: odin uninstall $cap --force${svc:+ --service $svc})"
  else
    warn "[$cap] se conserva: '$svc' no era consumidor y la usan: $who  (forzar con: odin uninstall $cap --force${svc:+ --service $svc})"
  fi
  return 1
}

# Compat: el nombre histórico era solo para 'user'.
uninstall_dependency_for_user() { uninstall_dependency_for_service "$1" "user"; }

uninstall_deps_for_service() {
  # $1 = lista separada por comas de dependencias (forma dep[:versión] tolerada:
  # solo se usa el nombre). Sin lista → todas donde el servicio está registrado.
  # $2 = servicio a liberar (default 'user'; 'cli' se normaliza a 'user').
  local svc; svc="$(normalize_uninstall_service "${2:-user}")"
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
    # --all: todas las que tienen a este servicio registrado ('cli' ya se
    # expone como 'user' vía reg_list_consumers). No fuerza: si quedan
    # otros consumidores, cada una se conserva con aviso.
    local f cap
    for f in "$STATE_DIR"/*.state; do
      [ -f "$f" ] || continue
      cap="$(basename "$f" .state)"
      is_known_cap "$cap" || continue
      if reg_list_consumers "$cap" | grep -qFx "$svc"; then
        targets+=("$cap")
      fi
    done
  fi
  if [ "${#targets[@]}" -eq 0 ]; then
    info "Sin dependencias registradas para '$svc' (nada que desinstalar)"
    return 0
  fi
  # Con --force explícito y destino concreto, aunque el servicio no sea
  # consumidor se borra igual (el guardián es el flag, no el registro). Ya
  # está cubierto por uninstall_dependency_for_service (remaining>0 + force).
  local -a done_list=() kept_list=() untouched_list=()
  local c rc
  for c in "${targets[@]}"; do
    uninstall_dependency_for_service "$c" "$svc"; rc=$?
    if [ "$rc" -eq 0 ]; then
      done_list+=("$c")
    elif [ "$rc" -eq 2 ]; then
      untouched_list+=("$c")
    else
      kept_list+=("$c")
    fi
  done
  echo
  info "Resumen uninstall ($svc):"
  echo "  desinstaladas: ${done_list[*]:-ninguna}"
  echo "  conservadas (otros consumidores): ${kept_list[*]:-ninguna}"
  echo "  sin cambios (no registradas): ${untouched_list[*]:-ninguno}"
  [ "${#kept_list[@]}" -eq 0 ]
}

# Compat: el nombre histórico era solo para 'user'.
uninstall_deps_for_user() { uninstall_deps_for_service "${1:-}" "user"; }

# Libera a VARIOS servicios de TODAS sus dependencias (modo --services).
# $1 = lista por comas de servicios (vacío = todos los registrados).
# Reutiliza uninstall_deps_for_service por cada servicio: desregistra,
# conserva lo que otros usan (salvo --force) y hace GC si queda sola.
# Retorna 1 si algún servicio quedó conservado en alguna dependencia.
uninstall_services() {
  local -a svcs=()
  if [ -n "${1:-}" ]; then
    local parts=() p s
    local _old_ifs="$IFS"
    IFS=','
    read -r -a parts <<< "$1"
    IFS="$_old_ifs"
    for p in "${parts[@]}"; do
      p="$(printf '%s' "$p" | tr -d '[:space:]')"
      [ -n "$p" ] || continue
      s="$(normalize_uninstall_service "$p")"
      svcs+=("$s")
    done
  else
    # Todos los registrados (incl. el legado 'cli', expuesto como 'user').
    local f cap svc
    local -a _all=()
    for f in "$STATE_DIR"/*.state; do
      [ -f "$f" ] || continue
      cap="$(basename "$f" .state)"
      is_known_cap "$cap" || continue
      while IFS= read -r svc; do
        [ -n "$svc" ] || continue
        case " ${_all[*]} " in *" ${svc} "*) ;; *) _all+=("$svc") ;; esac
      done < <(reg_list_consumers "$cap")
    done
    svcs=(${_all[@]+"${_all[@]}"})
  fi
  if [ "${#svcs[@]}" -eq 0 ]; then
    info "Sin servicios registrados (nada que desinstalar)"
    return 0
  fi
  local rc_all=0 s rc
  for s in "${svcs[@]}"; do
    echo
    info "Liberando servicio '$s' de todas sus dependencias..."
    uninstall_deps_for_service "" "$s"; rc=$?
    [ "$rc" -ne 0 ] && rc_all=$rc
  done
  echo
  info "Resumen uninstall servicios: ${svcs[*]}"
  return $rc_all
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
  # Contrato entre servicios: Odín es la base de Horus/Ares. Si siguen
  # registrados, avisar que quedan sin runtime (el orden sano de baja es
  # Ares/Horus primero, Odín último) — pero no bloquear: Odín manda.
  local _repo _still=""
  for _repo in "$STATE_DIR/repos"/*.path "$ODIN_HOME/state/repos"/*.path; do
    [ -f "$_repo" ] || continue
    [ -d "$(cat "$_repo" 2>/dev/null)" ] && _still="${_still} $(basename "$_repo" .path)"
  done
  [ -n "$_still" ] && warn "OJO: siguen registrados proyectos sobre Odín:$_still — sin Odín no corren. La baja limpia es: ares/horus primero, odin al final."
  # 1) El comando.
  rm -f "$ODIN_HOME/bin/odin" "$ODIN_HOME/bin/odin.cmd"
  success "Comando 'odin' eliminado ($ODIN_HOME/bin/odin)"
  # 1b) PATH de Usuario de Windows (inverso de persist_path): fuera TODA
  # entrada bajo ~/.odin (bin + tools/<dep> en todos sus layouts), no solo
  # bin/. Y fuera los JAVA_HOME/MAVEN_HOME de Usuario que apunten a Odín.
  if [ "$PLATFORM" = "windows" ]; then
    unpersist_windows_user_path "$(win_to_posix "$ODIN_HOME/bin")"
    # Acotado a ESTE ODIN_HOME: un barrido global *.odin\* borraría también
    # entradas de otra instalación de Odín (ej. una temporal de pruebas).
    unpersist_windows_user_path_matching "$(win_to_posix "$ODIN_HOME")"
    unset_windows_user_env_if_under JAVA_HOME "$(win_to_posix "$ODIN_HOME")"
    unset_windows_user_env_if_under MAVEN_HOME "$(win_to_posix "$ODIN_HOME")"
  fi
  # 2) PATH/bloques en ~/.bashrc.
  remove_odin_bashrc_blocks
  # 2b) Rehabilitar las instalaciones del sistema respaldadas antes de que
  # Odín instalara sus versiones (PATH de Windows + Git Bash + env vars).
  # Va DESPUÉS del barrido: lo restaurado es externo y no vuelve a entrar
  # ninguna ruta de Odín. Los bloques `# odin-restore:` quedan en ~/.bashrc
  # a propósito (no son bloques `# odin:`).
  if restore_all_external_installs; then
    info "Respaldo externo consumido: las rutas del sistema quedaron rehabilitadas en PATH/env."
    if [ "$purge" != "1" ]; then
      local _f
      for _f in "$(external_dir)"/*.env; do [ -f "$_f" ] && rm -f "$_f"; done
    fi
  fi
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
