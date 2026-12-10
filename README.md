# odin-devtool

Bootstrap/runtime manager compartido (source of truth) para herramientas del ecosistema (`horus-devtool`, `ares-devtool`, etc.).

## Qué hace

- Instala runtimes/dependencias a nivel usuario en `~/.odin/tools/`.
- Mantiene un registry de consumidores por dependencia en `~/.odin/state/deps/*.json|.state`.
- No borra una dependencia mientras algún consumidor la siga usando.
- Define versiones objetivo (source of truth) en `toolchain.env`.

## Uso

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

## Flujo de ramas

Sin rama `development` (eliminada): todo nace de `master`.

- `release/<CODIGO>` nace de `master`; `feature/<CODIGO>-<descripcion>` también nace de `master`.
- El PR de una feature va a **su** release; el PR de la release va solo a `master` (merge commit).
- Lo valida `.github/workflows/validation-for-the-branch-workflow.yml`.

## Estado

- `~/.odin/tools/` binarios/runtime compartidos
- `~/.odin/state/deps/<cap>.state` registro (version/path/consumers)
- `~/.odin/toolchain.env` (o el de este repo) como versiones objetivo

