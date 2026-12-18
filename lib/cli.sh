usage() {
  cat <<EOF
Odin - shared devtool bootstrap/runtime manager (v$ODIN_VERSION)

Uso:
  bash <(curl -fsSL --ssl-no-revoke <url>/install.sh)
    └─ sin argumentos: instala el comando 'odin' y lo deja listo en la terminal
       (no instala Python/Java/etc.: eso es install, vía Horus/Ares o a mano)
  odin install python:3.15.3
  odin install python:3.15.3,awscli:1.48.15
  odin install --dependencies --all [--remote]
  odin update                   # reejecuta el install.sh remoto de master (solo el comando)
  odin switch --dependencies python:3.14.3
  odin uninstall python
  odin uninstall --all
  odin uninstall --dependencies python,java
  odin uninstall --dependency python
  odin uninstall --services horus-devtool,ares-devtool
  odin uninstall --service horus-devtool
  odin uninstall odin [--purge]
  odin open [proyecto] [--path <ruta>]  # odin | horus | ares (default: odin)
  odin open horus --print               # solo imprime la ruta
  odin open horus --path /workspaces/horus-devtool  # registra ruta explícita
  odin readme [proyecto]        # ver el README del proyecto (centralizado)
  odin readme horus --open      # abrirlo en el navegador
  odin --dependencies
  odin --services
  install.sh --service <name> --need python,node,npm,...        (Horus/Ares)
  install.sh --service <name> --need python:3.14.10,java:26
  install.sh --service <name> --release
  install.sh --list
  install.sh --version

Opciones:
  install [deps]       Instala dependencias declaradas (forma corta para humanos):
                         odin install python:3.15.3
                         odin install python:3.15.3,awscli:1.48.15
                         odin install --dependencies --all
                       Sin --service, el consumidor queda registrado como 'user'.
                       Acepta también las formas largas (--service/--need).
  switch [deps]        Cambia la versión activa SIN descargar (reutiliza lo
                       ya instalado en disco):
                         odin switch --dependencies python:3.14.3
                       Solo re-apunta current + active_version en el .state
                       + pin local. Si esa versión nunca se instaló, falla:
                       primero `odin install --dependencies python:3.14.3`.
  --remote             (install/uninstall) Primero refresca Odín desde master
                       (install.sh + módulos + toolchain) y re-ejecuta la
                       acción ya con el código nuevo:
                         odin install --dependencies --all --remote
                         odin uninstall --dependencies --all --remote
  --dependencies       Lista las dependencias que Odín puede instalar:
                       versión objetivo resuelta, destino, estado/consumidores.
  --services           Lista los SERVICIOS del ecosistema registrados
                       (horus-devtool, ares-devtool, cli, …) y con qué
                       versión quedaron registrados por dependencia.
  --service <name>     Nombre del consumidor/servicio (ej: horus-devtool,
                       ares-devtool). En 'odin install'/'odin uninstall'
                       es opcional: install registra 'user', uninstall
                       libera a 'user' (o al nombre indicado).
  --need <caps>        Dependencias separadas por coma (o repetir flag).
                       Forma 'dep:versión' (ej: python:3.14.10, java:26):
                       instala esa versión y la deja pineada en
                       ~/.odin/toolchain.local.env (sin tocar el repo).
  --release            Desregistra el servicio y hace GC de deps sin consumidores
  uninstall [deps]     Desinstala dependencias instaladas a mano (consumidor 'user'):
                         odin uninstall python
                         odin uninstall python,java
                         odin uninstall --all
                         odin uninstall --dependencies python,java
                         odin uninstall --dependency python
                         odin uninstall --services horus-devtool,ares-devtool
                         odin uninstall --services --all
                         odin uninstall --service <nombre>
                         odin uninstall --service <nombre> python
                       Por defecto libera a 'user'; --service elige otro
                       (el legado 'cli' se trata como 'user'). Si no queda
                       nadie, borra la instalación. Con otros consumidores
                       vivos, conserva (salvo --force). 'odin uninstall odin
                       [--purge]' desinstala el propio Odín.
  open [proyecto]      Navega al repo clonado de un proyecto (odin|horus|ares):
                         odin open
                         odin open horus --print
                       La ruta se guarda en ~/.odin/state/repos/<proyecto>.path
                       al instalar y se valida al leer. Si no está clonado,
                       ofrece clonarlo en el directorio actual.
  readme [proyecto]    Muestra el README del proyecto (centralizado en Odín,
                         igual que open; resuelve vía el mismo registro):
                         odin readme
                         odin readme horus
                         odin readme horus --open
                       --open lo abre en el navegador; sin flag, por terminal.
  --force, -f          (uninstall) Borra aun si otros consumidores la usan:
                         odin uninstall -f python
                         odin uninstall --dependencies -f python,java
                         odin uninstall --services -f horus-devtool
  --purge              (uninstall odin) Borra también tools/ y state/
  --list               Muestra el estado de lo instalado (alias de --dependencies
                       filtrado a lo registrado; salida pensada para scripts)
  --version            Imprime la versión de Odín
  -h, --help           Ayuda

Entorno:
  ODIN_NO_RELOAD=1     En modo standalone, no abrir una shell nueva al final

Dependencias: $KNOWN_CAPS

Precedencia de versión: dep:versión > ODIN_<DEP>_VERSION > pin local
(~/.odin/toolchain.local.env) > toolchain.env del repo (master).
Alias de dependencia: aws_cli/aws-cli/aws → awscli; mvn → maven; ssm → session-manager.
EOF
}

print_version() {
  printf 'odin %s\n' "$ODIN_VERSION"
}

ensure_odin_wrapper() {
  # Genera ~/.odin/bin/odin (ejecutable: ejecuta master) + la función shell
  # `odin()` en ~/.bashrc (necesaria para que `odin open` pueda hacer cd real:
  # un proceso hijo nunca cambia el directorio de tu shell). Idempotente.
  local bin_dir="$ODIN_HOME/bin" wrapper="$ODIN_HOME/bin/odin"
  mkdir -p "$bin_dir"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' '# Generado por Odin: ejecuta siempre el install.sh de master.'
    printf 'ODIN_INSTALL_URL="${ODIN_INSTALL_URL:-%s}"\n' "$ODIN_INSTALL_URL"
    printf '%s\n' '_auth=()'
    printf '%s\n' 'if [ -n "${GITHUB_TOKEN:-}" ]; then _auth=(-H "Authorization: Bearer $GITHUB_TOKEN"); elif [ -n "${GH_TOKEN:-}" ]; then _auth=(-H "Authorization: Bearer $GH_TOKEN"); fi'
    printf '%s\n' 'exec bash <(curl -fsSL --ssl-no-revoke "${_auth[@]}" "$ODIN_INSTALL_URL") "$@"'
  } > "$wrapper"
  chmod +x "$wrapper" 2>/dev/null || true
  # Shim para Windows (PowerShell/CMD): permite ejecutar `odin ...` fuera de Git Bash.
  # Nota: `odin open` (cd en la sesión) solo funciona completo en bash (función abajo).
  if [ "$PLATFORM" = "windows" ]; then
    local wrapper_cmd="$ODIN_HOME/bin/odin.cmd"
    # La ruta va en formato POSIX (/c/...): Git Bash no abre el script si se
    # le pasa la ruta Windows (C:\...). Y sin bloque if(): %errorlevel% ahí
    # se expande al parsear (antes de correr bash) y el exit code salía mal.
    local odin_sh_posix; odin_sh_posix="$(win_to_posix "$ODIN_HOME/bin/odin")"
    {
      printf '%s\n' '@echo off'
      printf '%s\n' 'setlocal'
      printf '%s\n' "set \"ODIN_SH=$odin_sh_posix\""
      printf '%s\n' 'set "GITBASH=%ProgramFiles%\Git\bin\bash.exe"'
      printf '%s\n' 'if not exist "%GITBASH%" set "GITBASH=%ProgramFiles(x86)%\Git\bin\bash.exe"'
      printf '%s\n' 'if exist "%GITBASH%" goto usegit'
      printf '%s\n' 'where bash >nul 2>nul'
      printf '%s\n' 'if errorlevel 1 goto nobash'
      printf '%s\n' 'bash "%ODIN_SH%" %*'
      printf '%s\n' 'exit /b %ERRORLEVEL%'
      printf '%s\n' ':usegit'
      printf '%s\n' '"%GITBASH%" "%ODIN_SH%" %*'
      printf '%s\n' 'exit /b %ERRORLEVEL%'
      printf '%s\n' ':nobash'
      printf '%s\n' 'echo [odin] No se encontro bash en PATH. Instala Git for Windows o ejecuta desde Git Bash. 1>&2'
      printf '%s\n' 'exit /b 1'
    } > "$wrapper_cmd"
  fi
  prepend_path "$(win_to_posix "$bin_dir")"
  persist_path "$(win_to_posix "$bin_dir")" "bin"

  # Función de shell: intercepta `open` para poder hacer cd en TU sesión.
  # El resto de los comandos delega tal cual al ejecutable (la función solo
  # captura la salida de `open` sin --print y la evalúa si es un cd).
  local bashrc="$HOME/.bashrc" marker="# odin: shell-function"
  [ -f "$bashrc" ] || touch "$bashrc"
  # La ruta va HORNEADA (absoluta) en las tres ramas: el else usaba
  # "$ODIN_HOME" sin exportar y en una shell nueva eso era /bin/odin.
  local _fn_tmp; _fn_tmp="$(mktemp "${bashrc}.odinfn.XXXXXX")"
  {
    echo 'odin() {'
    echo "  if [ \"\$1\" = \"open\" ]; then"
    echo "    local _out _rc"
    echo "    _out=\"\$(\"$ODIN_HOME\"/bin/odin \"\$@\")\"; _rc=\$?"
    echo "    local _cd; _cd=\"\$(printf '%s\\n' \"\$_out\" | grep '^cd ' | tail -n 1)\""
    echo "    if [ \$_rc -eq 0 ] && [ -n \"\$_cd\" ]; then"
    echo "      eval \"\$_cd\""
    echo "    else"
    echo "      \"$ODIN_HOME\"/bin/odin \"\$@\""
    echo "    fi"
    echo "  else"
    echo "    \"$ODIN_HOME\"/bin/odin \"\$@\""
    echo "  fi"
    echo "}"
  } > "$_fn_tmp"
  if ! grep -qF "$marker" "$bashrc"; then
    { echo ""; echo "$marker"; cat "$_fn_tmp"; } >> "$bashrc"
    success "Función shell 'odin' persistida en ~/.bashrc (cd real con 'odin open')"
  else
    # Reemplaza el bloque existente (máquinas con la versión rota): desde el
    # marcador hasta su `}` de cierre se cambia por el recién generado.
    local _fn_out; _fn_out="$(mktemp "${bashrc}.odinfnout.XXXXXX")"
    awk -v repl="$_fn_tmp" -v marker="$marker" '
      inblock && /^}/ { inblock=0; next }
      inblock { next }
      $0 == marker { print; line=""; while ((getline line < repl) > 0) print line; inblock=1; next }
      { print }
    ' "$bashrc" > "$_fn_out" && mv "$_fn_out" "$bashrc"
    success "Función shell 'odin' actualizada en ~/.bashrc"
  fi
  rm -f "$_fn_tmp"
}

list_dependencies() {
  # Las dependencias que Odín puede instalar (python/java/maven/...).
  info "Dependencias de Odín (ODIN_HOME=$ODIN_HOME, v$ODIN_VERSION)"
  local cap ver path state who installed act ivs
  for cap in $KNOWN_CAPS; do
    ver="$(cap_version "$cap")"
    path="$(cap_path "$cap")"
    if [ -f "$(reg_file "$cap")" ]; then
      state="$(reg_get_field "$cap" version)"
      act="$(reg_active_version "$cap")"
      ivs="$(reg_list_installed_versions "$cap" | tr '\n' ',' | sed 's/,$//')"
      who="$(reg_list_consumers "$cap" | tr '\n' ',' | sed 's/,$//')"
      installed="instalado (registrado: ${state:-?}; activa: ${act:-?}; en disco: ${ivs:-?}; consumidores: ${who:-ninguno})"
    else
      installed="no instalado"
    fi
    printf '  - %-16s version=%-12s path=%-55s %s\n' "$cap" "${ver}" "$path" "$installed"
  done
  if [ -f "$TOOLCHAIN_LOCAL_FILE" ]; then
    info "Pin local activo: $TOOLCHAIN_LOCAL_FILE"
  fi
}

# Compat: el nombre viejo apuntaba a dependencias.
list_services() { list_dependencies; }

list_registered_services() {
  # Los SERVICIOS del ecosistema (devtools) registrados como consumidores:
  # horus-devtool, ares-devtool, cli, etc., cada uno con las dependencias y
  # versiones a las que quedó registrado.
  info "Servicios registrados en Odín (ODIN_HOME=$ODIN_HOME, v$ODIN_VERSION)"
  local f cap svc ver
  local -a names=()
  for f in "$STATE_DIR"/*.state; do
    [ -f "$f" ] || continue
    cap="$(basename "$f" .state)"
    while IFS= read -r svc; do
      [ -n "$svc" ] || continue
      case " ${names[*]} " in *" ${svc} "*) ;; *) names+=("$svc") ;; esac
    done < <(reg_list_consumers "$cap")
  done
  if [ "${#names[@]}" -eq 0 ]; then
    echo "  (sin servicios registrados todavía)"
    return 0
  fi
  local s deps d dv
  for s in "${names[@]}"; do
    deps=""
    for f in "$STATE_DIR"/*.state; do
      [ -f "$f" ] || continue
      d="$(basename "$f" .state)"
      if reg_list_consumers "$d" | grep -qFx "$s"; then
        dv="$(reg_consumer_version "$d" "$s")"
        if [ -n "$deps" ]; then deps="${deps}, "; fi
        if [ -n "$dv" ]; then deps="${deps}${d}@${dv}"; else deps="${deps}${d}"; fi
      fi
    done
    printf '  - %-16s %s\n' "$s" "${deps:-sin dependencias}"
  done
}
