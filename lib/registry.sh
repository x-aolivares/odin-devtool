# --- Registry (plain text, no python/jq dependency) ----------------------
reg_file() { printf '%s/%s.state' "$STATE_DIR" "$1"; }

reg_get_field() {
  local cap="$1" key="$2" f; f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  grep -E "^${key}=" "$f" 2>/dev/null | tail -n1 | cut -d= -f2- || true
}

reg_list_consumers() {
  # Solo nombres (compat con .state viejos: `consumer=<svc>`).
  # El consumidor manual histórico 'cli' se expone como 'user' (nombre
  # vigente): instalaciones viejas a mano siguen contando como del usuario.
  local cap="$1" f; f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  grep -E '^consumer=' "$f" 2>/dev/null | cut -d= -f2- | sed 's/@[^@]*$//; s/^cli$/user/' || true
}

reg_list_consumer_versions() {
  # Líneas `svc@version` de los consumidores que tienen versión registrada.
  local cap="$1" f; f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  grep -E '^consumer=.*@' "$f" 2>/dev/null | cut -d= -f2- || true
}

reg_consumer_version() {
  # $1=cap $2=svc -> versión con la que quedó registrado (o vacío).
  # 'user' también resuelve el registro legado 'cli'.
  local cap="$1" svc="$2" f line
  f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  line="$(grep -E "^consumer=${svc}@" "$f" 2>/dev/null | tail -n 1 || true)"
  if [ -z "$line" ] && [ "$svc" = "user" ]; then
    line="$(grep -E "^consumer=cli@" "$f" 2>/dev/null | tail -n 1 || true)"
  fi
  [ -n "$line" ] && printf '%s' "${line##*@}" || true
}

reg_migrate_legacy_user() {
  # Reescribe los .state viejos: consumer=cli[@versión] -> consumer=user...
  # Idempotente; solo toca archivos que realmente tienen 'cli'.
  local f cap ver path line
  for f in "$STATE_DIR"/*.state; do
    [ -f "$f" ] || continue
    grep -qE '^consumer=cli(@|$)' "$f" || continue
    cap="$(basename "$f" .state)"
    ver="$(reg_get_field "$cap" version)"
    path="$(reg_get_field "$cap" path)"
    local -a keep=()
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      case "$line" in
        consumer=cli@*) keep+=("user@${line#consumer=cli@}") ;;
        consumer=cli) keep+=("user") ;;
        consumer=*) keep+=("${line#consumer=}") ;;
      esac
    done < <(grep -E '^consumer=' "$f" 2>/dev/null || true)
    # Si ya existía 'user', quedarse con la entrada user existente y no duplicar.
    local -a dedup=() e n
    for e in "${keep[@]+"${keep[@]}"}"; do
      n="${e%%@*}"
      local dup=0 d
      for d in "${dedup[@]+"${dedup[@]}"}"; do
        if [ "${d%%@*}" = "$n" ]; then
          # Si la existente no tiene versión y esta sí, reemplazar.
          case "$d" in *@*) ;; *) case "$e" in *@*) dedup=("${e}") ;; esac ;; esac
          dup=1
        fi
      done
      [ "$dup" -eq 0 ] && dedup+=("$e")
    done
    reg_write "$cap" "$ver" "$path" ${dedup[@]+"${dedup[@]}"}
  done
}

reg_write() {
  local cap="$1" version="$2" path="$3"; shift 3
  local c f tmp; f="$(reg_file "$cap")"; tmp="${f}.tmp.$$"
  # Preservar active_version + installed_version si ya existían (layout
  # versionado); reg_set_version_state las reescribe explícitamente.
  local _act="" _line
  [ -f "$f" ] && { _line="$(grep -E '^active_version=' "$f" 2>/dev/null | tail -n 1 || true)"; [ -n "$_line" ] && _act="${_line#*=}"; }
  local -a _installed=()
  if [ -f "$f" ]; then
    while IFS= read -r _line; do
      case "$_line" in installed_version=*) _installed+=("${_line#installed_version=}") ;; esac
    done < <(grep -E '^installed_version=' "$f" 2>/dev/null || true)
  fi
  {
    printf 'name=%s\n' "$cap"
    printf 'version=%s\n' "$version"
    [ -n "$_act" ] && printf 'active_version=%s\n' "$_act"
    local _iv
    for _iv in ${_installed[@]+"${_installed[@]}"}; do [ -n "$_iv" ] && printf 'installed_version=%s\n' "$_iv"; done
    printf 'path=%s\n' "$path"
    for c in "$@"; do [ -n "$c" ] && printf 'consumer=%s\n' "$c"; done
  } > "$tmp"
  mv -f "$tmp" "$f"
}

reg_add_consumer() {
  local cap="$1" svc="$2" version="$3" path="$4"
  local -a consumers=()
  if [ -f "$(reg_file "$cap")" ]; then
    while IFS= read -r line; do [ -n "$line" ] && consumers+=("$line"); done < <(reg_list_consumers "$cap")
  fi
  # Aviso (no bloquea): otros consumidores registrados con otra versión.
  local other other_ver
  while IFS= read -r other; do
    [ -n "$other" ] || continue
    [ "$other" = "$svc" ] && continue
    other_ver="$(reg_consumer_version "$cap" "$other")"
    if [ -n "$other_ver" ] && [ "$other_ver" != "$version" ]; then
      warn "[$cap] ojo: '$other' quedó registrado con versión $other_ver y ahora se instala $version para '$svc'. Hay UNA sola instalación compartida en disco/PATH: la última corrida gana."
    fi
  done < <(reg_list_consumers "$cap")
  local c exists=0
  for c in "${consumers[@]+"${consumers[@]}"}"; do [ "$c" = "$svc" ] && exists=1; done
  [ "$exists" -eq 0 ] && consumers+=("$svc")
  # Escribir con versión por consumidor (svc@version); conservar la de los demás.
  local -a entries=()
  for c in "${consumers[@]+"${consumers[@]}"}"; do
    if [ "$c" = "$svc" ]; then
      entries+=("${c}@${version}")
    else
      local cv; cv="$(reg_consumer_version "$cap" "$c")"
      if [ -n "$cv" ]; then entries+=("${c}@${cv}"); else entries+=("$c"); fi
    fi
  done
  reg_write "$cap" "$version" "$path" ${entries[@]+"${entries[@]}"}
}

reg_remove_consumer() {
  local cap="$1" svc="$2" f; f="$(reg_file "$cap")"
  [ -f "$f" ] || return 0
  # Al quitar 'user' también sale su etiqueta legada 'cli' si quedó suelta.
  local -a targets=("$svc")
  [ "$svc" = "user" ] && targets+=("cli")
  local version path
  version="$(reg_get_field "$cap" version)"
  path="$(reg_get_field "$cap" path)"
  local -a keep=()
  local c name cv skip
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    name="${c%%@*}"
    skip=0
    local t
    for t in "${targets[@]}"; do [ "$name" = "$t" ] && skip=1; done
    [ "$skip" -eq 1 ] && continue
    cv="$(reg_consumer_version "$cap" "$name")"
    if [ -n "$cv" ]; then keep+=("${name}@${cv}"); else keep+=("$name"); fi
  done < <(reg_list_consumers "$cap")
  reg_write "$cap" "$version" "$path" ${keep[@]+"${keep[@]}"}
}

reg_consumer_count() {
  local cap="$1"
  local n; n="$(reg_list_consumers "$cap" | grep -c . 2>/dev/null || true)"
  echo "${n:-0}"
}
