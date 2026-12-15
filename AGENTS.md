# odin-devtool — Agent Instructions

## Nombrado de iniciativas

Todo trabajo se agrupa en una **iniciativa**: un cambio pequeño y entregable, con un
nombre que el equipo reconoce (ej. "Odín sin Kafka local"). Este repo no tiene
tracker de tickets, así que el **código de la iniciativa** se genera con una regla fija:

```
<SIGLAS>-<AAAAMM>          ejemplo: ODN-202612
```

- **SIGLAS**: primera letra de cada palabra del nombre, en mayúsculas y sin acentos.
  Solo se omiten estas palabras: `de, del, la, las, el, los, en, y, a, un, una`.
  Quedan entre 2 y 8 letras.
  - "Odín bootstrap" → `ODN`
  - "Yappy comercial en otros bancos" → `YCOB`
- **AAAAMM**: año y mes en que se definió la iniciativa (`date +%Y%m`). Es fijo: no
  cambia aunque el trabajo siga el mes siguiente.

### Cómo crear una iniciativa (agentes)

1. Pídele al mantenedor el **nombre de la iniciativa en palabras**. No lo inventes
   ni lo deduzcas.
2. Calcula las siglas con la regla, propón el código (ej. `ODN-202612`) y **espera
   su confirmación**. Si salen menos de 2 o más de 8 letras, pídele las siglas.
3. Verifica que no exista: `git ls-remote --heads origin "release/<CODIGO>"`. Si
   existe, detente y pregunta: ¿es la misma iniciativa (se reutiliza) o es otra
   (hay que cambiar las siglas)?
4. Con el código confirmado: trabaja directo sobre `master` (ver **Workflow**):
   no hace falta rama `release/<CODIGO>` ni PR por cada cambio. Si el mantenedor
   pide explícitamente el flujo completo, créala desde `origin/master` y pushéala
   sin commits; luego crea `feature/<CODIGO>-<descripcion-corta>` también desde
   `origin/master`.

La descripción corta va en minúsculas y con guiones
(`feature/ODN-202612-quitar-compose`). Varias features de la misma iniciativa
comparten el código y cambian la descripción.

## Ramas

El repo tiene ramas protegidas (rulesets de GitHub). Un `git push` directo a una
rama protegida falla para quien no sea admin, y no hay que intentar rodearlo.

**Modo de trabajo actual (fase de desarrollo, mantenedor único):** el mantenedor
tiene bypass de administrador (`always`) en los rulesets, así que **commitea y
pushea directo a `master`** al cerrar cada tarea (ver **Workflow**). Los repos
quedan **públicos** (para que los one-liners por `curl` funcionen sin token); el
bypass es por **rol de cuenta** (admin), no por protocolo SSH/HTTPS — GitHub no
distingue el transporte. Cualquier otro colaborador sigue obligado al flujo
completo de PR (feature → release → master).

| Rama | Qué es | Nace de | Va hacia |
|---|---|---|---|
| `master` | Producto final, lo que usa el usuario | — | — |
| `release/<CODIGO>` | Un entregable pequeño (días, no meses) | `master` | `master` |
| `feature/<CODIGO>-<descripcion>` | El trabajo concreto de una iniciativa | `master` | `release/<CODIGO>` |

No hay rama `development` (eliminada): todo nace de `master`.

Reglas:

- En el día a día **se trabaja directo sobre `master`** (push del mantenedor con
  bypass). El flujo feature/release/PR queda para cuando el mantenedor lo pida
  explícitamente o para otros colaboradores.
- **Nunca** commitees ni pushees a `master` ni `release/*` si no sos admin
  (sin bypass, GitHub lo rechaza).
- El `<CODIGO>` (`SIGLAS-AAAAMM`) es el mismo en la release, en la feature y en
  el scope de los commits.
- El PR de una feature va **solo** hacia su `release/<CODIGO>`; el de la release
  va solo a `master`, y lo abre/aprueba el mantenedor.
- Cualquier otra combinación origen → destino la rechaza el check
  `validar-flujo-de-ramas`. Una release debe cumplir
  `^release/[A-Z]{2,8}-20[0-9]{2}(0[0-9]|1[0-2])$`.
- Si vas a abrir PRs y `git branch --show-current` no devuelve una
  `feature/<CODIGO>-...` válida, **detente y pregunta** antes de modificar nada.
- Si la iniciativa no tiene su `release/<CODIGO>`, sigue
  [Cómo crear una iniciativa](#cómo-crear-una-iniciativa-agentes). No uses otra rama.

### Cómo está protegido

- `.github/workflows/validation-for-the-branch-workflow.yml`: valida origen → destino en cada PR.
- Rulesets sobre `master` y `release/**`: PR obligatorio, checks obligatorios
  (`validar-flujo-de-ramas` y `Shell (syntax + smoke)`), sin force push, sin
  borrado. **Bypass `always` para el rol Admin** (el mantenedor pushea directo).
- Método de merge: `squash` para feature → release; `merge` para release → master.
- **Los nombres de los checks son parte del contrato.** Renombrar un job de
  `ci.yml` o de `validation-for-the-branch-workflow.yml` rompe el ruleset: el check
  requerido deja de existir y todos los PR quedan bloqueados. Si hay que renombrar
  uno, se actualiza el ruleset en el mismo cambio.

## Versioning

La versión de Odín es la constante `ODIN_VERSION` en `install.sh` (la imprime
`odin --version`). **Cada cambio que se entrega (cada commit/tarea que aterriza
en `master`) debe subir la versión** en el mismo cambio. No se acumulan cambios
sin bump de versión.

Regla (conteo +1 por cambio entregado, con tope 9 en patch y minor):

- **Patch** (`x.y.Z`, Z: 0–9): ajuste pequeño / bug fix / tweak. Sube de a uno:
  `0.1.2 → 0.1.3`. Si el patch llega a 9, el siguiente ajuste pequeño rueda al
  minor: `0.1.9 → 0.2.0`.
- **Minor** (`x.Y.0`, Y: 0–9): cambio significativo **o disruptivo** (rompe
  compatibilidad/flujo esperado). Salta directo al siguiente minor (resetea
  patch), sin recorrer los parches uno a uno: `0.1.2 → 0.2.0`. Si el minor llega
  a 9, rueda al mayor: `0.9.9 → 1.0.0`.
- **Major** (`X.0.0`, X: 0–∞): nueva funcionalidad mayor / ruptura grande de
  producto. Salta directo al siguiente mayor: `0.9.9 → 1.0.0`.

Si el cambio agrupa varios ajustes, la versión la define el de mayor alcance.
Solo un cambio disruptivo/incompatible justifica saltar patch y subir minor o mayor.

## Convención de nombres de comandos

Los comandos se piensan como una conversación con la terminal: **verbo humano
+ objeto**, sin siglas obligatorias. Ejemplos: `odin open horus`,
`odin install --dependencies python:3.15.3`, `ares run`, `ares sync`.

- El **entrypoint manda**: `odin`, `ares`, `horus` + verbo. Nunca verbos sueltos
  que colisionen con binarios del sistema (`run`, `sync`, `build` a secas).
- Una sola fuente por concepto: la navegación va a un repo es `odin open
  <proyecto>`; ver/servir el README de un proyecto es `odin readme <proyecto>`.
  Los proyectos **no** mantienen comandos propios equivalentes
  (nada de `groot`, `horus edit`/`home`, ni `mdopen --<proyecto>` propio).
- Renombrar = agregar el nombre humano y conservar el viejo como **alias**
  (compatibilidad), nunca borrar funcionalidad ni cambiar parámetros.
- Los alias cortos históricos (`mrun`, `gfp`, …) se retiran solo cuando el
  mantenedor lo confirme; mientras tanto siguen funcionando.
- Superficie mínima: si dos comandos hacen lo mismo, queda uno. Si un flag
  solo sirve para un caso raro, va a `.env`/config, no a la CLI pública.

## Principles

- **Modular** — cada capacidad/flujo en su propio módulo (`lib/caps/python.sh`, `lib/registry.sh`, …)
- **Retrocompatible** — no romper comandos ni flags existentes (`--service/--need/--release`)
- **Versionable** — todo cambio se commitea y se pushea a `master` al cerrar la tarea (ver **Workflow**)
- **Un solo entrypoint público** — `install.sh` es el contrato; `lib/` es interno

## Workflow

When a user requests an adjustment:

1. Start from `master`: create the work branch
   `feature/<CODIGO>-<descripcion>` from `origin/master` and work there.
   (Direct edits on `master` are only for the maintainer's own one-line
   tweaks; the default for every requested change is the feature branch.)
2. Make the code change **and bump `ODIN_VERSION` in `install.sh`** (obligatorio
   en cada cambio; ver [Versioning](#versioning)).
3. Run the gate: `bash -n install.sh uninstall.sh lib/*.sh lib/caps/*.sh` plus
   the smoke (`--help`, `--list`, `--version`, `--dependencies`, `--services`).
   For a removed/renamed capability, also run a temp-`ODIN_HOME` install test.
4. `git add -A && git commit -m "tipo(<CODIGO>): descripción concisa"` (on the
   feature branch)
5. **Regression before merge (mandatory)**: re-run the gate plus a real
   end-to-end pass of the touched flow (install/switch/uninstall, temp
   `ODIN_HOME` where it applies). Only when the result is correct end-to-end
   ("perfecto tal cual") do you merge.
6. **Close every task by merging to `master` and pushing immediately**:
   `git checkout master && git merge --no-ff feature/<CODIGO>-<desc> &&
   git push origin master` (direct, admin bypass). Done means *remote*:
   verify `git status` is clean and `origin/master` has the new commit.
   Delete the feature branch after merging. Only open a PR
   (feature → release) when the maintainer explicitly asks for the full
   flow; never leave work sitting only on a feature branch.

The initiative code goes in the scope of the message — see
[Commit message format](#commit-message-format).

## Release

Lo hace el mantenedor (o un agente a pedido suyo) en `master` directo (fase de
desarrollo actual):

1. Confirmar que `ODIN_VERSION` en `install.sh` ya fue subida en el cambio (regla:
   cada cambio sube versión; ver [Versioning](#versioning)).
2. `git push origin master` y verificar que el remoto lo tenga.

Con flujo completo (para otros colaboradores o cuando lo pida el mantenedor):
PR de `release/<CODIGO>` → `master` con método de merge `merge`, y su aprobación.

## CI

`.github/workflows/ci.yml` corre `bash -n` sobre `install.sh`, `uninstall.sh` y
todos los `lib/*.sh` + `lib/caps/*.sh`, más un smoke (`--help`, `--list`,
`--version`, `--dependencies`, `--services`). El job
`Shell (syntax + smoke)` es check requerido en los rulesets: no renombrarlo
(ver [Ramas](#ramas)).

## Repo hygiene

Caches and machine-local artifacts do not go in the repo. If you see one of
them staged, it is a mistake, not a convention.

## Commit message format

Use conventional commits (tipo en inglés, descripción en español) **con el código de la iniciativa en el scope**:

```
tipo(<CODIGO>): descripción concisa en español
```

- `feat(ODN-202612):` — new feature
- `fix(ODN-202612):` — bug fix
- `refactor(ODN-202612):` — code restructuring
- `docs:` — documentation only
- `chore:` — tooling, config, dependencies

El **código de la iniciativa** (`SIGLAS-AAAAMM`, ver [Nombrado de iniciativas](#nombrado-de-iniciativas))
es el mismo que va en las ramas (`feature/ODN-202612-...`, `release/ODN-202612`). Números de
GitHub (`#12`) son otra cosa y no van en el scope.

Reglas del scope:

- **Obligatorio** para `feat`, `fix` y `refactor`: todo cambio de comportamiento lleva su iniciativa.
- **Opcional** para `chore` y `docs`: esas cosas no siempre pertenecen a una iniciativa.
- Sale de la rama actual: `master` → usa la iniciativa en curso; `feature/ODN-202612-quitar-compose` → `ODN-202612`.
- Si el trabajo no tiene iniciativa todavía, **créala primero** (ver
  [Cómo crear una iniciativa](#cómo-crear-una-iniciativa-agentes)) y recién ahí
  commiteá. No inventar un código.
- Un commit que cubre varias iniciativas va con la principal en el scope; las demás se mencionan en el
  cuerpo.

El mensaje debe ser descriptivo: sujeto corto en español y, si el cambio es grande, un cuerpo
con viñetas detallando qué se tocó.

> El historial anterior usaba el sufijo `(#2)` al final del asunto
> o códigos `REP-XXXXXX`. Esos formatos quedan superados: el código de la iniciativa va ahora en el scope. No
> reescribas historia para adaptarlo.

Ejemplos:

```
feat(ODN-202612): quitar Kafka del entorno de desarrollo local
fix(ODN-202612): el comando setup no falla si falta el compose
refactor(YCOB-202701): agrupar los repos por dependencia
chore: bumpear ruff a 0.15
```

## Config files

`toolchain.env` (raíz) es la fuente de verdad de versiones. Nunca commitees
credenciales ni valores específicos de una máquina. El pin local vive fuera del
repo (`~/.odin/toolchain.local.env`, generado por `odin install`). Al cambiar
el toolchain, actualizar **ambos** lugares que lo documentan (este `AGENTS.md`
y el README).
