# odin-devtool

Bootstrap/runtime manager compartido (source of truth) para herramientas del ecosistema (`horus-devtool`, `ares-devtool`, etc.).

## Instalación (bootstrap)

Para tener el comando `odin` en la terminal (sin instalar ningún runtime), alcanza con ejecutar el script pelado:

```bash
bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh)
```

Eso genera `~/.odin/bin/odin`, lo deja en el PATH y abre una shell nueva ya lista para `odin --version`, `odin --dependencies`, `odin --services` y `odin install …` — sin `source ~/.bashrc` manual ni clonar el repo. (Con `ODIN_NO_RELOAD=1` no abre la shell nueva.)

Para actualizar solo el comando (wrapper, `odin.cmd` y función de shell) desde master, sin tocar dependencias instaladas:

```bash
odin update
```

**PATH en dos mundos:** cada dependencia instalada se habilita en Git Bash (`~/.bashrc`) **y** en el PATH de Usuario de Windows (PowerShell/CMD/IntelliJ/VS Code), siempre al frente y apuntando a `tools/<dep>/current/...` — así la versión de Odín gana sobre runtimes del sistema. `JAVA_HOME`/`MAVEN_HOME` también se fijan como variables de Usuario de Windows (las apps abiertas deben reiniciarse para tomarlas). En Node, Odín retira los shims `.ps1` (`npm.ps1`/`npx.ps1`) del Node gestionado: PowerShell los resuelve antes que los `.cmd` y la Execution Policy los bloquea; con los `.cmd` todo corre sin tocar esa policy.

**Respaldo de instalaciones del sistema:** antes de instalar una dependencia, Odín busca una instalación previa fuera de Odín (PATH de sesión, PATH de Usuario/Máquina de Windows, ubicaciones conocidas, `JAVA_HOME`/`MAVEN_HOME`). Si existe, avisa y la respalda en `~/.odin/state/deps/external/<cap>.env`. Esa instalación previa se **rehabilita automáticamente** cuando la dependencia se desinstala (GC) o al desinstalar Odín completo: vuelve al PATH de Windows y a Git Bash (bloques `# odin-restore:` en `~/.bashrc`, que sobreviven a Odín a propósito).

Los runtimes se instalan aparte, con `--need` (lo hacen Horus/Ares al instalarse, o a mano):

```bash
bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) \
  --service horus-devtool \
  --need python,node,npm,angular,java,maven,awscli,session-manager,kafka
```

- El primer bloque asegura las dependencias pedidas para el servicio consumidor (idempotente).
- `curl ... | bash` (pipe) también funciona para ejecutar el script, pero no puede recargar la shell actual: en ese caso hacé `source ~/.bashrc` (o usá la forma `<(...)`, que sí habilita el comando en la terminal).

## Desinstalación

Odin libera por consumidor: al desregistrar un servicio, las dependencias que ya nadie más usa se eliminan (GC); las que otro devtool sigue usando quedan intactas:

```bash
bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) \
  --service horus-devtool --release
```

Para lo instalado **a mano** (`odin install …`, consumidor `user`):

```bash
odin uninstall python            # una dependencia (solo libera a 'user')
odin uninstall python,java       # varias
odin uninstall --all             # todo lo registrado solo por 'user'
```

Si quedan otros consumidores (Horus/Ares), la dependencia se conserva y avisa; `odin uninstall <dep> --force` la borra igual.

Para desinstalar **el propio Odín** (comando + estado), igual que Horus/Ares:

```bash
bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/uninstall.sh)
```

- Desde fuera del repo, elimina también el clon; dentro del repo, no toca el código fuente.
- Sin `--purge` conserva `~/.odin/tools` y `state/` (liberalos primero con `odin uninstall …`). Con `--purge` los elimina también.
- La baja limpia es **Horus/Ares primero, Odín al final**: Odín avisa si quedan proyectos registrados sobre él. Al desinstalar, se barren del PATH de Usuario de Windows **solo las entradas de este `ODIN_HOME`** (nunca las de otra instalación), se quitan `JAVA_HOME`/`MAVEN_HOME` de Usuario si apuntan a Odín, y se rehabilitan las instalaciones del sistema respaldadas (ver arriba).

## Qué hace

- Instala runtimes/dependencias a nivel usuario en `~/.odin/tools/`.
- Mantiene un registry de consumidores por dependencia en `~/.odin/state/deps/*.json|.state`.
- No borra una dependencia mientras algún consumidor la siga usando. Las dependencias "en paquete" dentro de otro runtime (`awscli` en Python, `npm`/`angular` en Node) solo desinstalan su paquete: nunca borran el directorio del runtime compartido.
- Define versiones objetivo (source of truth) en `toolchain.env`.
- Persiste el PATH en Git Bash **y** en el PATH de Usuario de Windows (delante, vía `current/`), y `JAVA_HOME`/`MAVEN_HOME` en ambos mundos. Horus/Ares no persisten PATH de Odín por su cuenta: Odín es la única verdad de dependencias.
- Respalda instalaciones previas del sistema y las rehabilita al desinstalar (ver "Respaldo de instalaciones del sistema").

## Qué instala

Odín garantiza las capacidades pedidas con `--need`, en las versiones de `toolchain.env`, y deja los binarios en el PATH de la sesión y persistidos en `~/.bashrc`:

1. **Python** — versión requerida, en `~/.odin/tools/python`.
2. **Node + npm** — versión requerida, en `~/.odin/tools/node`.
3. **Angular CLI** — versión alineada al proyecto (`npm install -g`).
4. **Java** — Temurin de la major requerida, en `~/.odin/tools/java`, con `JAVA_HOME` exportado.
5. **Maven** — versión requerida, en `~/.odin/tools/maven`, con `MAVEN_HOME` exportado.
6. **AWS CLI** — `awscli` (Python, user-level) desde el Python de Odin.
7. **Session Manager Plugin** — en `~/.odin/tools/session-manager-plugin` (user-level).
8. **Kafka** — server + Kafdrop UI en `~/.odin/tools/kafka`.

> Para subir una versión del toolchain, editá el valor en `toolchain.env` (o la variable `ODIN_*` correspondiente) y volvé a ejecutar el bootstrap. Para probar otra versión **sin tocar el repo**, ver [Versiones por argumento](#versiones-por-argumento).

## Comandos

```bash
# Forma corta (humana): instalar dependencias declaradas, sin --service/--need
odin install python:3.15.3
odin install python:3.15.3,awscli:1.48.15

# Cambiar la versión activa SIN descargar (reutiliza lo ya instalado)
odin switch --dependencies python:3.14.3

# Actualizar solo el comando odin (wrapper/shims/función) desde master
odin update

# Desinstalar dependencias instaladas a mano (consumidor 'user')
odin uninstall python
odin uninstall --all

# Asegurar dependencias para un consumidor (forma que usan Horus/Ares)
bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) \
  --service horus-devtool \
  --need python,node,npm,angular,java,maven,awscli,session-manager,kafka

# Desregistrar consumidor (GC elimina deps sin consumidores)
bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) \
  --service horus-devtool --release

# Ver el catálogo de dependencias / los servicios registrados / lo instalado
odin --dependencies
odin --services
bash <(curl -fsSL --ssl-no-revoke https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) --list

# Versión de Odín
odin --version
```

### Versiones por argumento

Se puede pedir una versión distinta a la del `toolchain.env` de `master` **sin modificar el repo**, con la forma `capacidad:versión` dentro de `--need`:

```bash
bash install.sh --service horus-devtool --need python:3.14.10,java:26,maven:3.9.16
```

La versión pedida se aplica a esa corrida y queda **pineada en `~/.odin/toolchain.local.env`** (fuera del repo), para que las corridas siguientes —de cualquier consumidor— la respeten en vez de pisarla con la del toolchain. Precedencia de versión objetivo: `capacidad:versión` > variable `ODIN_<CAP>_VERSION` > pin local > `toolchain.env` del repo. El `toolchain.env` de `master` nunca se modifica desde la CLI.

El binario `odin` se genera en `~/.odin/bin` (y queda en el PATH persistido) la primera vez que corre cualquier comando: ejecuta siempre el `install.sh` de `master`. Con él, `odin install python:3.14.10`, `odin --dependencies`, `odin --services` y `odin --version` funcionan sin clonar el repo (sin `--service`, el consumidor es `user`).

### Versiones lado a lado y `switch`

Cada dependencia con versión guarda sus instalaciones en `tools/<dep>/<versión>/`
y un enlace estable `tools/<dep>/current` apunta a la activa. El estado vive en
el `.state` de la dependencia (`active_version=` + una línea
`installed_version=` por versión en disco; `consumer=` se conserva como estaba):

```bash
odin switch --dependencies python:3.14.3   # instantáneo, sin descargar
odin switch --dependencies java:25,python:3.15.3
```

`switch` solo re-apunta `current`, actualiza `active_version=` y el pin local.
Si esa versión nunca se instaló, falla indicando el `odin install` previo —
nunca borra versiones. Hay **una** versión activa global por dependencia: la
comparten Horus, Ares y los proyectos externos en el momento dado (los procesos
ya abiertos siguen con el intérprete anterior hasta reiniciarlos).

Layout:

```
~/.odin/tools/python/
├── current -> 3.15.3
├── 3.14.3/
└── 3.15.3/
```

Al actualizar Odín sobre una instalación vieja (carpeta suelta, sin layout
versionado), la migración mueve el contenido tal cual a `<su versión>/` y
deja `current` apuntando ahí, sin descargar nada.

Terminología: **servicio** = consumidora registrada (Horus, Ares, o `user` cuando instalás a mano desde la terminal); **dependencia** = lo que Odín instala (Python, Java, Maven…). `odin --services` lista los servicios con su versión registrada por dependencia; `odin --dependencies` lista el catálogo de dependencias.

## Estructura del código

`install.sh` es el **único entrypoint público** (lo descargan Horus/Ares por curl): parsea argumentos y carga los módulos de `lib/` en orden. Desde el repo se cargan desde `./lib`; por one-liner, el loader los baja desde la **misma base remota** que el propio `install.sh` (si falla uno, aborta). Cada flujo/dependencia vive en su archivo — tocar Python es tocar solo `lib/caps/python.sh`:

```
install.sh               # entrypoint: args + loader de módulos + main
lib/
  common.sh              # colores/info/success/warn/error + plataforma
  toolchain.sh           # versiones: toolchain.env, pin local, ODIN_*, cap:versión
  path.sh                # win_to_posix, prepend/persist PATH (bashrc + Windows), download()
  external.sh            # detección/respaldo/restauración de instalaciones del sistema
  registry.sh            # ~/.odin/state/deps/*.state (consumidores + versiones)
  caps/
    python.sh  node.sh (incluye npm+angular)  java.sh  maven.sh
    awscli.sh  session-manager.sh  kafka.sh
  dispatch.sh            # cap_norm / cap_version / cap_path / cap_ensure
  ensure.sh  release.sh  uninstall.sh  report.sh   # asegurar, liberar+GC, desinstalar, listar
  cli.sh                 # usage, --version/--dependencies/--services, standalone
```

> Hay **una sola instalación compartida por capacidad** en disco y PATH: si dos consumidores piden versiones distintas, la última corrida gana y Odín avisa del conflicto al registrar (`[cap] ojo: 'x' quedó registrado con versión …`). El registro guarda la versión por consumidor (`consumer=nombre@versión`).

## Capacidades

`python`, `node`, `npm`, `angular`, `java`, `maven`, `awscli`, `session-manager`, `kafka`

| Capacidad | Versión (toolchain.env) | Destino |
|---|---|---|
| `python` | `PYTHON_VERSION` | `~/.odin/tools/python` |
| `node` | `NODE_VERSION` | `~/.odin/tools/node` |
| `npm` | `NPM_VERSION` | (vía node) |
| `angular` | `ANGULAR_CLI_VERSION` | (vía npm, global) |
| `java` | `JAVA_VERSION` (major) | `~/.odin/tools/java`, `JAVA_HOME` |
| `maven` | `MAVEN_VERSION` | `~/.odin/tools/maven`, `MAVEN_HOME` |
| `awscli` | `managed` | Python de Odin (pip) |
| `session-manager` | `latest` | `~/.odin/tools/session-manager-plugin` |
| `kafka` | `KAFKA_VERSION` | `~/.odin/tools/kafka` |

Alias: `mvn` → `maven`, `nodejs` → `node`, `aws`/`aws-cli`/`aws_cli` → `awscli`, `ssm` → `session-manager`.

## Configuración

Las versiones objetivo viven en `toolchain.env` (source of truth). Se pueden sobrescribir sin tocar el archivo, en este orden: argumento `capacidad:versión` en `--need` > variable de entorno (`ODIN_PYTHON_VERSION`, `ODIN_NODE_VERSION`, `ODIN_NPM_VERSION`, `ODIN_ANGULAR_CLI_VERSION`, `ODIN_JAVA_VERSION`, `ODIN_MAVEN_VERSION`, `ODIN_KAFKA_VERSION`, `ODIN_SCALA_VERSION`, `ODIN_KAFDROP_VERSION`) > pin local `~/.odin/toolchain.local.env` (lo escribe Odín al instalar con `cap:versión`).

## Flujo de ramas

Sin rama `development` (eliminada): todo nace de `master`. `release/<CODIGO>` y
`feature/<CODIGO>-<descripcion>` nacen de `master`; el PR de una feature va a
**su** release y el de la release solo a `master` (merge commit). Lo valida
`.github/workflows/validation-for-the-branch-workflow.yml`.

## Estado

- `~/.odin/tools/` binarios/runtime compartidos
- `~/.odin/state/deps/<cap>.state` registro (version/path/consumers)
- `~/.odin/toolchain.env` (o el de este repo) como versiones objetivo
