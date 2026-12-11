# --- Versiones lado a lado (switch sin re-descargar) ------------------------
# Cada dependencia versionada guarda sus instalaciones en
#   <base>/<versión>/          (p. ej. tools/python/3.15.3/)
# y un enlace estable <base>/current -> <versión activa> cuando puede
# crearse (symlink en Unix/macOS; junction en Windows vía PowerShell).
# En Git Bash/Windows el enlace puede no ser resoluble por binarios nativos
# (python.exe no sigue junctions de MSYS), así que el PATH persistido sigue
# siendo <base> y además se antepone <base>/current cuando resuelve.
#
# La fuente de verdad del estado es el .state de la dependencia:
#   version=<última instalada>  active_version=<activa>
#   installed_version=<v>       (repetida, una por versión en disco)
#   consumer=<svc>@<versión>   (repetida; formato actual, sin cambios)

cap_is_versioned() {
  case "$1" in
    python|node|java|maven|kafka) return 0 ;;
    *) return 1 ;;
  esac
}

cap_versions_dir() {
  # $1=cap -> directorio raíz de la dependencia (ahí viven <versión>/ y current/)
  cap_path "$1"
}

cap_version_dir() {
  # $1=cap $2=versión -> tools/<cap>/<versión>
  printf '%s/%s' "$(cap_path "$1")" "$2"
}

cap_current_link() {
  printf '%s/current' "$(cap_path "$1")"
}

# Instala (registra) una versión como disponible en disco.
reg_add_installed_version() {
  # $1=cap $2=versión
  reg_set_installed_versions "$1" "$2"
}

# Lee las versiones instaladas registradas (una por línea).
reg_list_installed_versions() {
  # $1=cap
  local f; f="$(reg_file "$1")"
  [ -f "$f" ] || return 0
  grep -E '^installed_version=' "$f" 2>/dev/null | cut -d= -f2- || true
}

reg_has_installed_version() {
  # $1=cap $2=versión
  reg_list_installed_versions "$1" | grep -qxF "$2"
}

reg_active_version() {
  # $1=cap -> active_version (o vacío si no hay .state)
  reg_get_field "$1" active_version
}

# Reescribe el .state conservando consumidores, fijando version/active/installed.
reg_set_version_state() {
  # $1=cap $2=version $3=active_version $4=path [rest = installed_versions...]
  local cap="$1" version="$2" active="$3" path="$4"; shift 4
  local -a installed=("$@")
  local -a consumers=()
  local c
  while IFS= read -r c; do [ -n "$c" ] && consumers+=("$c"); done < <(reg_list_consumers "$cap")
  # Incluir también la activa en la lista si faltaba.
  if [ -n "$active" ]; then
    local found=0 iv
    for iv in ${installed[@]+"${installed[@]}"}; do [ "$iv" = "$active" ] && found=1; done
    [ "$found" -eq 0 ] && installed+=("$active")
  fi
  local f tmp; f="$(reg_file "$cap")"; tmp="${f}.tmp.$$"
  {
    printf 'name=%s\n' "$cap"
    [ -n "$version" ] && printf 'version=%s\n' "$version"
    [ -n "$active" ] && printf 'active_version=%s\n' "$active"
    local iv
    for iv in ${installed[@]+"${installed[@]}"}; do [ -n "$iv" ] && printf 'installed_version=%s\n' "$iv"; done
    printf 'path=%s\n' "$path"
    local cv
    for c in ${consumers[@]+"${consumers[@]}"}; do
      cv="$(reg_consumer_version "$cap" "$c")"
      if [ -n "$cv" ]; then printf 'consumer=%s@%s\n' "$c" "$cv"; else printf 'consumer=%s\n' "$c"; fi
    done
  } > "$tmp"
  mv -f "$tmp" "$f"
}

# Forma de fijar installed_versions directamente (conserva consumidores).
reg_set_installed_versions() {
  # $1=cap [rest = versiones...]  (si no vienen, conserva las registradas)
  local cap="$1"; shift
  local cur_ver cur_act path
  cur_ver="$(reg_get_field "$cap" version)"
  cur_act="$(reg_active_version "$cap")"
  path="$(reg_get_field "$cap" path)"
  [ -n "$path" ] || path="$(cap_path "$cap")"
  if [ "$#" -eq 0 ]; then
    local -a _iv=()
    local _v
    while IFS= read -r _v; do [ -n "$_v" ] && _iv+=("$_v"); done < <(reg_list_installed_versions "$cap")
    set -- ${_iv[@]+"${_iv[@]}"}
  fi
  reg_set_version_state "$cap" "$cur_ver" "$cur_act" "$path" "$@"
}

# Crea/actualiza el acceso estable `current` -> versions/<versión>.
# En Unix: symlink. En Windows: junction vía PowerShell (New-Item -ItemType Junction),
# con fallback a symlink. Nunca falla la corrida si no se puede crear.
cap_link_current() {
  # $1=cap $2=versión
  local cap="$1" ver="$2"
  cap_is_versioned "$cap" || return 0
  [ -n "$ver" ] || return 0
  local base target link
  base="$(cap_path "$cap")"
  target="$(cap_version_dir "$cap" "$ver")"
  link="$(cap_current_link "$cap")"
  [ -d "$target" ] || return 0
  mkdir -p "$(dirname "$link")" 2>/dev/null || true

  if [ "$PLATFORM" = "windows" ]; then
    # Quitar enlace previo (archivo o junction) sin tocar versiones.
    if [ -e "$link" ] || [ -L "$link" ]; then rm -rf "$link" 2>/dev/null || true; fi
    if command -v powershell.exe >/dev/null 2>&1; then
      local win_target win_link
      win_target="$(cygpath -w "$target" 2>/dev/null || printf '%s' "$target" | sed -E 's#^/([A-Za-z])/#\U\1:\\#; s#/#\\#g')"
      win_link="$(cygpath -w "$link" 2>/dev/null || printf '%s' "$link" | sed -E 's#^/([A-Za-z])/#\U\1:\\#; s#/#\\#g')"
      powershell.exe -NoProfile -Command "New-Item -ItemType Junction -Path '$win_link' -Target '$win_target' -Force | Out-Null" >/dev/null 2>&1 && return 0
    fi
    ln -sfn "$target" "$link" 2>/dev/null || true
    return 0
  else
    ln -sfn "$target" "$link" 2>/dev/null || true
    return 0
  fi
}

# Marca una versión como instalada+activa (tras ensure_one exitoso o switch).
cap_mark_version_installed() {
  # $1=cap $2=versión [ $3 = activar (1/0, default 1) ]
  local cap="$1" ver="${2:-}" activate="${3:-1}"
  cap_is_versioned "$cap" || return 0
  [ -n "$ver" ] || return 0
  local -a installed=()
  local v
  while IFS= read -r v; do [ -n "$v" ] && installed+=("$v"); done < <(reg_list_installed_versions "$cap")
  local found=0 iv
  for iv in ${installed[@]+"${installed[@]}"}; do [ "$iv" = "$ver" ] && found=1; done
  [ "$found" -eq 0 ] && installed+=("$ver")
  local path cur_act
  path="$(reg_get_field "$cap" path)"
  [ -n "$path" ] || path="$(cap_path "$cap")"
  cur_act="$(reg_active_version "$cap")"
  if [ "$activate" = "1" ]; then cur_act="$ver"; fi
  reg_set_version_state "$cap" "$ver" "$cur_act" "$path" ${installed[@]+"${installed[@]}"}
  if [ "$activate" = "1" ]; then
    cap_link_current "$cap" "$ver"
  fi
}

# Migra una instalación legada (carpeta suelta) a layout versionado.
# $1=cap $2=versión-detectada-o-no (vacío = detectar)
# Mueve el contenido actual (excepto dirs ya versionados) a <ver>/
# y deja `current` apuntando ahí. Si no hay carpeta legada, no hace nada.
cap_migrate_legacy_layout() {
  local cap="$1" ver="${2:-}"
  cap_is_versioned "$cap" || return 0
  local base; base="$(cap_path "$cap")"
  [ -d "$base" ] || return 0
  # Si ya hay layout versionado (alguna subcarpeta <versión>/), no tocar.
  if reg_has_installed_version "$cap" "$(reg_active_version "$cap")" 2>/dev/null; then
    return 0
  fi
  local entry has_versioned=0
  for entry in "$base"/*; do
    [ -d "$entry" ] || continue
    case "$(basename "$entry")" in
      current) ;;
      [0-9]*) has_versioned=1; break ;;
    esac
  done
  [ "$has_versioned" -eq 1 ] && return 0
  # Contenido legado: binarios sueltos en la raíz (python.exe, bin/, lib/, Scripts/).
  local has_legacy=0
  for entry in "$base"/* "$base"/.[!.]*; do
    [ -e "$entry" ] || continue
    case "$(basename "$entry")" in
      current) ;;
      [0-9]*) ;;
      *) has_legacy=1; break ;;
    esac
  done
  [ "$has_legacy" -eq 1 ] || return 0

  if [ -z "$ver" ]; then
    ver="$(reg_get_field "$cap" version)"
  fi
  if [ -z "$ver" ] || [ "$ver" = "managed" ] || [ "$ver" = "latest" ] || [ "$ver" = "unknown" ]; then
    # Sin versión en registro: detectar por ejecutable si se puede, si no 'current-legacy'
    ver="legacy"
  fi
  local dest_dir; dest_dir="$(cap_version_dir "$cap" "$ver")"
  mkdir -p "$dest_dir"
  # Mover entradas legadas a <ver>/ (no copiar: mover).
  for entry in "$base"/* "$base"/.[!.]*; do
    [ -e "$entry" ] || continue
    case "$(basename "$entry")" in
      current) ;;
      [0-9]*) ;;
      *) mv "$entry" "$dest_dir/" 2>/dev/null || true ;;
    esac
  done
  info "[$cap] instalación legada migrada a $ver/ (sin descargar)"
  cap_link_current "$cap" "$ver"
  cap_mark_version_installed "$cap" "$ver" 1
}

# --- switch -------------------------------------------------------------------
# Cambia la versión activa de dependencias SIN descargar.
# $1 = servicio actual (solo informativo; el pin local es global)
switch_dependencies() {
  # $1 = lista dep:versión separada por comas
  local list="${1:-}" svc="${2:-user}"
  [ -n "$list" ] || { error "Uso: odin switch --dependencies <dep>:<versión>[,<dep>:<versión>...]"; return 2; }
  local -a parts=() p c ver
  local _old_ifs="$IFS"
  IFS=','
  read -r -a parts <<< "$list"
  IFS="$_old_ifs"
  local -a ok_list=() fail_list=()
  local rc_all=0
  for p in "${parts[@]}"; do
    p="$(printf '%s' "$p" | tr -d '[:space:]')"
    [ -n "$p" ] || continue
    case "$p" in
      *:*)
        c="${p%%:*}"; ver="${p#*:}" ;;
      *)
        error "Falta la versión en '$p' (forma: dep:versión, ej: python:3.14.3)"
        fail_list+=("$p"); rc_all=1; continue ;;
    esac
    c="$(cap_norm "$c")"
    if ! is_known_cap "$c"; then
      error "Dependencia desconocida: '$p' (conocidas: $KNOWN_CAPS)"
      fail_list+=("$p"); rc_all=2; continue
    fi
    if ! cap_is_versioned "$c"; then
      warn "[$c] no soporta switch (sin versiones lado a lado); usá install para cambiarla."
      fail_list+=("$c"); rc_all=1; continue
    fi
    # Migrar layout legado antes de validar (una instalación vieja cuenta).
    cap_migrate_legacy_layout "$c" ""
    if ! reg_has_installed_version "$c" "$ver"; then
      # ¿Existe en disco aunque no esté en el .state? Registrarla al vuelo.
      if [ -d "$(cap_version_dir "$c" "$ver")" ]; then
        cap_mark_version_installed "$c" "$ver" 0
      else
        error "[$c] la versión $ver no está instalada (en disco ni en el .state). Instalala primero:"
        error "       odin install --dependencies ${c}:${ver}"
        fail_list+=("${c}:${ver}"); rc_all=1; continue
      fi
    fi
    # Re-apuntar: solo cambia active + enlace + pin local. Sin descarga.
    local prev; prev="$(reg_active_version "$c")"
    reg_set_installed_versions "$c" \
      $(reg_list_installed_versions "$c") >/dev/null 2>&1 || true
    cap_mark_version_installed "$c" "$ver" 1
    if [ -n "$prev" ] && [ "$prev" != "$ver" ]; then
      info "[$c] activa: $prev -> $ver (copia local reutilizada, sin descargar)"
    else
      info "[$c] activa: $ver (sin descargar)"
    fi
    ok_list+=("${c}:${ver}")
  done
  echo
  info "Resumen switch ($svc):"
  echo "  cambiadas: ${ok_list[*]:-ninguna}"
  echo "  fallidas: ${fail_list[*]:-ninguna}"
  return $rc_all
}

# Libera a VARIOS servicios de TODAS sus dependencias ya está en uninstall.sh;
# switch solo cambia la versión activa global (ver arriba).
