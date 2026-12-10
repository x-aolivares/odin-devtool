# odin-devtool

Bootstrap/runtime manager compartido (source of truth) para herramientas del ecosistema (`horus-devtool`, `ares-devtool`, etc.).

## Instalación (bootstrap)

Odin no se instala a sí mismo: es un script que se ejecuta cuando un devtool lo necesita (`install.sh` de Horus/Ares lo descarga desde `master`). Requiere **Git** y, en Windows, **Git Bash** (o MSYS2/UCRT64). Todo se instala a nivel usuario (sin admin), estandarizado bajo `~/.odin/tools`:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) \
  --service horus-devtool \
  --need python,node,npm,angular,java,maven,awscli,session-manager,kafka
```

- El primer bloque asegura las dependencias pedidas para el servicio consumidor (idempotente).
- `curl ... | bash` también funciona para ejecutar el script, pero el PATH que Odin persiste en `~/.bashrc` aplica recién al abrir una shell nueva (o con `source ~/.bashrc`).

## Desinstalación

No hay un "uninstall" global: Odin libera por consumidor. Al desregistrar un servicio, las dependencias que ya nadie más usa se eliminan (GC); las que otro devtool sigue usando quedan intactas:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) \
  --service horus-devtool --release
```

## Qué hace

- Instala runtimes/dependencias a nivel usuario en `~/.odin/tools/`.
- Mantiene un registry de consumidores por dependencia en `~/.odin/state/deps/*.json|.state`.
- No borra una dependencia mientras algún consumidor la siga usando.
- Define versiones objetivo (source of truth) en `toolchain.env`.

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

> Para subir una versión del toolchain, editá el valor en `toolchain.env` (o la variable `ODIN_*` correspondiente) y volvé a ejecutar el bootstrap.

## Comandos

```bash
# Asegurar dependencias para un consumidor
bash <(curl -fsSL https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) \
  --service horus-devtool \
  --need python,node,npm,angular,java,maven,awscli,session-manager,kafka

# Desregistrar consumidor (GC elimina deps sin consumidores)
bash <(curl -fsSL https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) \
  --service horus-devtool --release

# Ver estado
bash <(curl -fsSL https://raw.githubusercontent.com/x-aolivares/odin-devtool/master/install.sh) --list
```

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

Alias: `mvn` → `maven`, `nodejs` → `node`, `aws`/`aws-cli` → `awscli`, `ssm` → `session-manager`.

## Configuración

Las versiones objetivo viven en `toolchain.env` (source of truth). Se pueden sobrescribir por variable de entorno sin tocar el archivo: `ODIN_PYTHON_VERSION`, `ODIN_NODE_VERSION`, `ODIN_NPM_VERSION`, `ODIN_ANGULAR_CLI_VERSION`, `ODIN_JAVA_VERSION`, `ODIN_MAVEN_VERSION`, `ODIN_KAFKA_VERSION`, `ODIN_SCALA_VERSION`, `ODIN_KAFDROP_VERSION`.

## Flujo de ramas

Sin rama `development` (eliminada): todo nace de `master`. `release/<CODIGO>` y
`feature/<CODIGO>-<descripcion>` nacen de `master`; el PR de una feature va a
**su** release y el de la release solo a `master` (merge commit). Lo valida
`.github/workflows/validation-for-the-branch-workflow.yml`.

## Estado

- `~/.odin/tools/` binarios/runtime compartidos
- `~/.odin/state/deps/<cap>.state` registro (version/path/consumers)
- `~/.odin/toolchain.env` (o el de este repo) como versiones objetivo

## Flujo de ramas

Sin rama `development` (eliminada): todo nace de `master`. `release/<CODIGO>` y
`feature/<CODIGO>-<descripcion>` nacen de `master`; el PR de una feature va a
**su** release y el de la release solo a `master` (merge commit). Lo valida
`.github/workflows/validation-for-the-branch-workflow.yml`.
