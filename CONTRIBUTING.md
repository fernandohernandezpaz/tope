# Guía de trabajo

Esta guía fija cómo se documenta el código, cómo se hacen los commits y cómo se abren los pull requests (PR) en `tope`. Rige para todo cambio, lo haga una persona o un agente.

## 1. Reglas de base

- **`main` solo cambia por el merge de un PR.** No se hace commit ni push directo a `main`. La única excepción fueron los commits iniciales de documentación.
- **Cada cambio vive en una rama** `<tipo>/<tema>`, en minúsculas y con guiones: `feat/calibracion`, `fix/relectura-chie`. Los tipos son los de los commits (sección 4).
- **El merge lo hace el dueño del repositorio.** Un agente nunca hace merge.
- **El repositorio es público.** El código, los commits y los PRs no llevan secretos, datos personales ni números de serie. Por eso no se pegan volcados de `ioreg`, que incluyen números de serie.
- **La Mac nunca queda cortada.** Toda prueba en hardware termina con `CHIE = 00` y, si se tocó el reposo, con `SleepDisabled = 0`. Ante la duda: `sudo tope rescate`.

## 2. Ciclo de cada commit

1. **Prueba primero.** Escribe la prueba del comportamiento y ejecuta `swift test`. Debe fallar, y por la razón esperada.
2. **Implementa lo mínimo** para que pase y vuelve a ejecutar `swift test`. Debe pasar, junto con todas las anteriores.
3. **Documenta** lo nuevo según la sección 3.
4. **Verifica:** `swift build` sin advertencias nuevas y `swift test` en verde. Si probaste el cambio en el hardware, comprueba que la Mac quedó con `CHIE = 00`.
5. **Prepara el commit:** agrega los archivos por nombre (`git add <archivos>`; nunca `git add -A` ni `git add .`) y revisa `git diff --staged`.
6. **Haz el commit** con el formato de la sección 4.

Cada commit deja el proyecto compilando y con las pruebas en verde. Por eso la prueba y el código que la hace pasar van en el mismo commit: nunca se hace commit de una prueba en rojo.

Si el cambio no se puede cubrir con pruebas unitarias (llamadas reales a IOKit o a PowerUI, o `main.swift`), los pasos 1 y 2 se reemplazan por `swift build` y por la prueba en hardware que indique el plan.

## 3. Documentación del código

**Idioma:**

- **Inglés** para el código: identificadores, nombres de archivos, comentarios (`///` y `//`) y nombres de pruebas.
- **Español** para lo que ve quien usa `tope` (subcomandos, mensajes y log), los commits y los PRs.

**Cabecera de cada archivo:** de una a tres líneas que digan de qué se encarga.

```swift
// Cuts and reconnects the power adapter through the `CHIE` SMC key.
```

**Todo lo `public` lleva comentario de documentación (`///`):**

- La primera línea dice qué hace, en una oración.
- Si hace falta, un párrafo explica por qué existe o cuándo se usa.
- `- Parameters:`, `- Returns:` y `- Throws:` cuando correspondan.
- `- Important:` para las garantías de seguridad, por ejemplo que el adaptador debe quedar conectado.

```swift
/// Sets the adapter state and checks that the SMC applied it.
///
/// Reads `CHIE` back after writing, because the SMC can accept
/// a write without applying it.
///
/// - Parameter state: `.cutOff` writes `0x08`; `.connected`, `0x00`.
/// - Throws: `CHIEControlError.notApplied` if the value read back does not match.
/// - Important: On error, the caller must try `set(.connected)`.
public func set(_ state: AdapterState) throws
```

**Los comentarios dentro del código explican el porqué, no el qué.** Son obligatorios en:

- números y estructuras de hardware: selectores de IOKit, el resultado `0x84`, el tamaño y los desplazamientos de `SMCKeyData_t`;
- hechos verificados en la Mac, con la fecha y la versión de macOS: `// Verified on 2026-11-30 on macOS 26.7.3 (M4 Pro).`;
- el uso de APIs privadas (PowerUI) y los ajustes de concurrencia (`MainActor.assumeIsolated`, `CFRunLoopRun()`);
- todo orden que no se puede cambiar sin romper una garantía, como escribir `CHIE = 00` antes que nada al arrancar.

**No** se comenta lo obvio ni se deja código comentado. Lo que sobra se borra: queda en el historial de git.

**Pruebas:** el nombre describe el comportamiento (`smcErrorLeavesConnected`). Si la prueba cubre un riesgo del «Foco de revisión» del plan, un `///` lo indica.

**README:** todo cambio visible para quien usa `tope` (comandos, mensajes o comportamiento) actualiza el `README.md` en el mismo PR.

## 4. Commits

### Formato

```
<tipo>(<ámbito>): <resumen>

<cuerpo opcional>

<trailers>
```

**Tipo:**

| Tipo | Uso |
|---|---|
| `feat` | función nueva |
| `fix` | corrección de un error |
| `test` | solo pruebas |
| `refactor` | cambio de código sin efecto visible |
| `docs` | documentación |
| `build` | paquete y compilación |
| `chore` | mantenimiento |

**Ámbito:** la pieza que cambia, sin tildes: `smc`, `chie`, `bateria`, `diagnostico`, `config`, `histeresis`, `bitacora`, `controlador`, `nativo`, `cli`, `daemon`, `instalacion`, `calibracion`, `tapa` o `readme`. Se omite si el cambio no tiene una pieza principal.

**Resumen:** en español y en presente, como si completara la frase «Este commit…»: `agrega`, `corrige`, `documenta`. Va en minúscula y sin punto final. La primera línea completa mide como mucho 72 caracteres, y mejor si cabe en 50.

**Cuerpo:** opcional, separado del resumen por una línea en blanco, con líneas de hasta 72 caracteres. Explica el porqué y cualquier decisión que no se ve en el código. Si ayuda, cita la tarea del plan.

**Trailers:** los commits hechos con Claude Code terminan con el trailer `Co-Authored-By` que este agrega.

### Tamaño

- **Un cambio lógico por commit.** Si el resumen une con «y» dos cambios independientes, son dos commits.
- Cada commit compila y pasa las pruebas (sección 2).
- Una vez que la rama está en GitHub, las correcciones van en commits nuevos: no se usa `--amend`, `rebase` ni `push --force`.

### Ejemplos

| Mensaje | Valoración |
|---|---|
| `feat(chie): agrega CHIEControl con relectura tras escribir` | Bien |
| `fix(controlador): reconecta si falla la lectura de la batería` | Bien |
| `cambios` | Mal: no dice qué cambia |
| `feat: agrega config, bitácora y controlador` | Mal: son tres commits |
| `Fixed bug.` | Mal: en inglés, vago, con mayúscula y con punto |

## 5. Pull requests

### Cuándo

Se abre un PR por cada entrega que se pueda verificar por sí sola. En el plan actual, eso es un PR por hito (ver «Flujo de trabajo» en `docs/superpowers/plans/2026-11-30-tope.md`).

Si una entrega depende de otra que aún no tiene merge, su rama sale de la rama de esa otra y su PR apunta a ella. Son PRs apilados.

### Antes de abrirlo

1. `swift build` no da advertencias nuevas y `swift test` está en verde.
2. Las pruebas en hardware de la entrega están hechas y la Mac quedó con `CHIE = 00`.
3. `git log --oneline <base>..HEAD` muestra solo commits con el formato de la sección 4.
4. El diff completo (`git diff <base>...HEAD`) está revisado contra el plan y el diseño.

### Título

Formal, en una línea de hasta 72 caracteres y sin punto final. Dice qué entrega el PR, por ejemplo: `Hito 1: acceso al SMC, lectura de batería y puerta de hardware`.

### Descripción

- Se usa la plantilla `.github/pull_request_template.md` y se completan **todas** sus secciones. Si una no aplica, se escribe «No aplica» y el motivo.
- **Registro formal:** oraciones completas, en tono impersonal («Se agrega…», «Este PR implementa…»), sin coloquialismos, abreviaturas ni emojis.
- **Datos exactos:** cantidad de pruebas, porcentajes, valores de `CHIE` y comandos ejecutados.
- **Pruebas en hardware:** se resumen los pasos y sus resultados, sin volcados de `ioreg`.
- Los PRs abiertos con Claude Code terminan con su línea de atribución.

### Cómo abrirlo

```bash
gh auth status            # la cuenta activa debe ser la dueña del repositorio
git push -u origin <rama>
gh pr create --base <base> --head <rama> --title "<título>" --body-file <archivo>
```

### Revisión y merge

- Revisa y hace merge el dueño del repositorio.
- **Método: «Create a merge commit».** Así se conservan los commits pequeños, que «Squash and merge» juntaría en uno solo.
- **Con PRs apilados, el merge se hace en orden**, empezando por el de la base. Al borrar la rama ya mergeada, GitHub cambia solo la base del PR siguiente a `main`.
- **Cambios pedidos en la revisión:** se hacen con commits nuevos en la rama del PR. Si hay PRs apilados encima, esa rama se integra en las de ellos con `git merge` y se hace push.
- Después del merge se borra la rama.
