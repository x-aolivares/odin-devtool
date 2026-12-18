# --- Registry de repos (dónde quedó clonado cada proyecto) ------------------
# Fuente única: ~/.odin/state/deps/repos/<proyecto>.path (una ruta por línea).
# Lo escribe cada install al resolver su repo; `odin open` lo lee y valida
# que la ruta siga existiendo antes de usarla. Nada de archivos repartidos
# por proyecto (~/.horus/repo-path, ~/.ares/...): un solo lugar, un formato.

REPOS_DIR="$STATE_DIR/repos"
KNOWN_PROJECTS="odin horus ares"

repo_file() { printf '%s/%s.path' "$REPOS_DIR" "$1"; }

# Normaliza el nombre pedido: odin|horus|ares (+ alias -devtool).
normalize_project() {
  case "$1" in
    odin|odin-devtool) echo "odin" ;;
    horus|horus-devtool) echo "horus" ;;
    ares|ares-devtool) echo "ares" ;;
    *) echo "" ;;
  esac
}

project_repo_url() {
  case "$1" in
    odin) echo "https://github.com/x-aolivares/odin-devtool.git" ;;
    horus) echo "https://github.com/x-aolivares/horus-devtool.git" ;;
    ares) echo "https://github.com/x-aolivares/ares-devtool.git" ;;
    *) echo "" ;;
  esac
}

project_marker() {
  # Archivo que identifica a cada repo (para validar candidatos).
  case "$1" in
    odin) echo "toolchain.env" ;;
    horus|ares) echo "pyproject.toml" ;;
    *) echo "" ;;
  esac
}

# Guarda la ruta resuelta de un proyecto. $1 = proyecto, $2 = ruta (absoluta o relativa).
register_repo() {
  local proj dir
  proj="$(normalize_project "${1:-}")"
  dir="${2:-}"
  [ -n "$proj" ] && [ -n "$dir" ] || return 0
  # Resolver a ruta absoluta si es relativa.
  case "$dir" in
    /*|[A-Za-z]:/*) ;;
    *) dir="$(cd "$dir" 2>/dev/null && pwd || printf '%s' "$dir")" ;;
  esac
  mkdir -p "$REPOS_DIR"
  printf '%s\n' "$dir" > "$(repo_file "$proj")"
}

# Lee la ruta registrada si sigue existiendo; si no, la descarta.
registered_repo() {
  # $1 = proyecto -> imprime la ruta válida o nada.
  local proj f dir
  proj="$(normalize_project "${1:-}")"
  [ -n "$proj" ] || return 0
  f="$(repo_file "$proj")"
  if [ ! -f "$f" ]; then
    # Compat: instalaciones viejas escribían en state/repos/ (fuera de deps/).
    # Se lee como fallback y se migra al canónico registrando la ruta.
    local legacy="$ODIN_HOME/state/repos/$proj.path"
    [ -f "$legacy" ] || return 0
    f="$legacy"
    dir="$(head -n 1 "$f" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    if [ -n "$dir" ] && [ -d "$dir" ]; then
      register_repo "$proj" "$dir"
      printf '%s' "$dir"
    fi
    return 0
  fi
  dir="$(head -n 1 "$f" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  [ -n "$dir" ] && [ -d "$dir" ] || return 0
  printf '%s' "$dir"
}

# Busca un clon existente del proyecto en los lugares habituales.
# $1 = proyecto. Imprime la primera ruta válida o nada.
find_repo_candidate() {
  local proj="$1" marker cand
  marker="$(project_marker "$proj")"
  [ -n "$marker" ] || return 0
  local -a bases=(
    "$PWD"
    "$(dirname "$PWD")"
    "$HOME"
    "$HOME/tools"
  )
  # Raíces configurables (separadas por ':' o ';') y del entorno Codespace.
  local _roots="${ODIN_REPOS_ROOTS:-}"
  if [ -n "${CODESPACE_VSCODE_FOLDER:-}" ]; then
    _roots="${_roots:+$_roots:}${CODESPACE_VSCODE_FOLDER}:$(dirname "$CODESPACE_VSCODE_FOLDER")"
  fi
  [ -d "/workspaces" ] && _roots="${_roots:+$_roots:}/workspaces"
  # Compat Windows/local (solo si existen).
  [ -d "/c/Development/tools" ] && _roots="${_roots:+$_roots:}/c/Development/tools"
  [ -d "/c/Development" ] && _roots="${_roots:+$_roots:}/c/Development"
  if [ -n "$_roots" ]; then
    local _r
    local IFS=':;'
    for _r in $_roots; do
      [ -n "$_r" ] && bases+=("$_r")
    done
    unset IFS
  fi
  local b
  for b in "${bases[@]}"; do
    case "$proj" in
      odin) cand="$b/odin-devtool" ;;
      horus) cand="$b/horus-devtool" ;;
      ares) cand="$b/ares-devtool" ;;
    esac
    if [ -d "$cand/.git" ] && [ -f "$cand/$marker" ]; then
      # Confirmar que sea este repo por el remoto, no otra carpeta homónima.
      if git -C "$cand" remote get-url origin 2>/dev/null | grep -q "${proj}-devtool"; then
        printf '%s' "$cand"
        return 0
      fi
    fi
  done
  return 0
}

# Resuelve la ruta de un proyecto: registro válido → candidato en disco →
# vacío. Si encontró candidato nuevo, lo registra (autocura).
resolve_repo_path() {
  # $1 = proyecto -> imprime ruta absoluta o nada.
  local proj dir
  proj="$(normalize_project "${1:-}")"
  [ -n "$proj" ] || return 0
  dir="$(registered_repo "$proj")"
  if [ -n "$dir" ]; then
    printf '%s' "$dir"
    return 0
  fi
  # Registro vencido o inexistente: buscar en disco y re-registrar.
  dir="$(find_repo_candidate "$proj")"
  if [ -n "$dir" ]; then
    register_repo "$proj" "$dir"
    printf '%s' "$dir"
  fi
  return 0
}

# Muestra/abre el README de un proyecto (centralizado en Odín, igual que open).
# $1 = proyecto (odin|horus|ares, default odin), $2 = archivo (default README.md)
#      o --open para abrir en el navegador en vez de imprimir por terminal.
# Retorno: 0 ok, 1 sin README/sin repo, 2 proyecto desconocido.
show_readme() {
  local proj="${1:-odin}" file="${2:-README.md}"
  proj="$(normalize_project "$proj")"
  if [ -z "$proj" ]; then
    error "Proyecto desconocido: '${1:-}' (conocidos: $KNOWN_PROJECTS)"
    return 2
  fi
  local dir target
  dir="$(resolve_repo_path "$proj")"
  if [ -z "$dir" ]; then
    warn "El repo de '$proj' no está clonado todavía. Abrilo/clonalo con: odin open $proj"
    return 1
  fi
  target="$dir/$file"
  if [ ! -f "$target" ]; then
    error "No existe $target"
    return 1
  fi
  if [ "${3:-}" = "--open" ] || [ "$file" = "--open" ]; then
    # Abrir en el navegador/editor por defecto del sistema.
    if command -v cmd.exe >/dev/null 2>&1; then
      cmd.exe /c start "" "$(cygpath -w "$target" 2>/dev/null || printf '%s' "$target")" >/dev/null 2>&1 && return 0
    fi
    if command -v xdg-open >/dev/null 2>&1; then xdg-open "$target" >/dev/null 2>&1 && return 0; fi
    if command -v open >/dev/null 2>&1; then open "$target" >/dev/null 2>&1 && return 0; fi
    warn "No pude abrir un navegador; te muestro el contenido:"
  fi
  cat "$target"
}

# Abre (navega a) el repo de un proyecto.
# Uso: open_repo <proyecto> [--print] [--path <ruta>]
#   --path <ruta>  registra la ruta indicada y la usa (útil en Codespace / layout no estándar).
# Retorno: 0 ok, 1 no encontrado/no clonado, 2 proyecto desconocido.
open_repo() {
  local proj="${1:-odin}"
  shift || true
  local print_only="" explicit_path=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --print) print_only="--print"; shift ;;
      --path)
        explicit_path="${2:-}"; shift 2 || true ;;
      --path=*) explicit_path="${1#*=}"; shift ;;
      *) shift ;;
    esac
  done

  proj="$(normalize_project "$proj")"
  if [ -z "$proj" ]; then
    error "Proyecto desconocido: '${proj:-}' (conocidos: $KNOWN_PROJECTS)"
    return 2
  fi

  local dir=""
  if [ -n "$explicit_path" ]; then
    if [ ! -d "$explicit_path" ]; then
      error "La ruta indicada no existe: $explicit_path"
      return 1
    fi
    register_repo "$proj" "$explicit_path"
    dir="$(registered_repo "$proj")"
  else
    dir="$(resolve_repo_path "$proj")"
  fi

  if [ -z "$dir" ]; then
    local url; url="$(project_repo_url "$proj")"
    warn "El repo de '$proj' no está clonado todavía (buscado en: registro, \$PWD, padre, ~/tools, \$CODESPACE_VSCODE_FOLDER, /workspaces, \$ODIN_REPOS_ROOTS)."
    # Ofrecer clonar en el directorio actual si es interactivo.
    if [ "$print_only" != "--print" ] && [ -t 0 ] && [ -t 1 ]; then
      local dest="$PWD/${proj}-devtool"
      printf '%s[odin]%s No se encontró. ¿Clonar %s en %s? [y/N] ' "$C_CYAN" "$C_RESET" "$url" "$dest"
      local ans=""
      read -r ans || ans=""
      case "$ans" in
        y|Y|yes|YES|s|S|si|sí)
          info "Clonando $proj en $dest ..."
          if git clone "$url" "$dest"; then
            register_repo "$proj" "$dest"
            dir="$dest"
          else
            error "No se pudo clonar $proj."
            return 1
          fi
          ;;
        *)
          warn "Sin clonar. Para instalarlo: odin install (o corré su install.sh)"
          return 1
          ;;
      esac
    else
      warn "Para clonarlo: git clone $url"
      warn "O registralo manualmente: odin open $proj --path <ruta>"
      return 1
    fi
  fi

  if [ "$print_only" = "--print" ]; then
    printf '%s\n' "$dir"
    return 0
  fi

  # Navegar de verdad: este proceso es hijo y NO puede cambiar el cd de la
  # shell del usuario. Por eso el wrapper `odin` es una función de shell
  # (ver ensure_odin_wrapper): evalúa esta salida. Acá se imprime la orden.
  printf 'cd %q\n' "$dir"
  return 0
}
