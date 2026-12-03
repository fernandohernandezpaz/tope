# `tope`: resumen de la conversación y propósito del proyecto

Fechas: del 2026-11-24 al 2026-11-30

## Propósito

`tope` es un **limitador de carga de batería para MacBook con Apple Silicon**, escrito en Swift. Mantiene la batería entre un **tope** (80% por defecto) y un **piso** (75% por defecto) para reducir su desgaste cuando la Mac pasa mucho tiempo enchufada.

El motivo principal es **depender menos de terceros**: tener una herramienta propia, bajo nuestro control, en lugar de esperar a que otro proyecto se adapte a cada actualización de macOS.

## Cómo llegamos aquí

### 1. El problema con `battery`

- Usábamos `battery` (actuallymentor, v1.3.4, instalado con Homebrew) para limitar la carga al 80%.
- El **2026-11-23** se instaló **macOS Tahoe 26.7.3**, con el firmware `20457.41.3`. Desde entonces `battery` registra `smc charging unknown` y la batería llegó al 88% con el límite en 80%.
- **Causa:** el firmware nuevo eliminó las claves del chip SMC con las que `battery` detenía la carga (`CHTE`, `CH0B`, `CH0C`). Las claves que las reemplazan (`bfD0`, `bfE0`, `bfF0`) están bloqueadas incluso para root en los chips M4.
- **Lo que sigue funcionando:** la clave `CHIE`, que desconecta el adaptador de corriente (`08` = cortado, `00` = conectado). Sigue existiendo y se pudo escribir en esta máquina.
- El **límite de carga nativo de Apple** (PowerUI, `isMCLSupported`) **no está disponible** en esta Mac por ahora.

### 2. Decisiones tomadas

| Tema | Opciones consideradas | Decisión y motivo |
|---|---|---|
| Lenguaje | Swift o Rust | **Swift.** Ya está instalado con las Command Line Tools, todo lo necesario es de Apple y la parte del límite nativo (PowerUI, en Objective-C) es directa. Rust habría requerido instalar su toolchain y una librería externa, y para este programa no aporta ventajas reales. |
| Método de control | Ciclo con `CHIE`, límite nativo de Apple o ambos | **Ambos.** Si el sistema soporta el límite nativo y el tope es ≥ 80, se usa ese. Si no, se usa el ciclo con `CHIE`: al llegar al tope corta el adaptador y al bajar al piso lo reconecta. |
| Fork de `battery` o proyecto propio | Hacer un fork con mejoras | **Proyecto propio.** Con un fork igual habría que reescribir el núcleo para usar `CHIE`, heredaríamos bash + Electron + un binario `smc` aparte, y seguiríamos dependiendo de otro proyecto. De `battery` se toman solo ideas. |
| Alcance | Funciones extra (interfaz gráfica, LED de MagSafe, calibración, notificaciones) | **Fuera por ahora**, salvo la calibración, que se agregó el 2026-11-30. Primero, lo que hacía `battery`: mantener la carga en el tope. |
| iPhone y iPad | Extender el proyecto | **Descartado.** El proyecto es solo para la Mac. |

### 3. Principios de seguridad

- **La Mac nunca debe quedarse sin cargar.** Si `tope` se detiene, falla o se desinstala, debe dejar `CHIE = 00`.
- Lo primero que hace el programa al arrancar es escribir `CHIE = 00`.
- Existe un comando de emergencia, `sudo tope rescate`, que solo reconecta el adaptador.
- `tope` no se instala mientras `battery` siga activo, para que los dos no escriban en `CHIE` a la vez.
- **Puerta de sí/no:** antes de construir el resto se prueba en el hardware que cortar y reconectar el adaptador funciona (`tope diagnostico`). Si falla, el proyecto se detiene y se revisa.

## Stack

- **Swift 6.4** con las Command Line Tools (sin Xcode) y **Swift Package Manager**.
- **Swift Testing** para las pruebas.
- **IOKit** para el SMC, la batería y los eventos de reposo, **PowerUI.framework** para el límite nativo y **launchd** (LaunchDaemon) para correr en segundo plano.
- **Cero dependencias de terceros.**

## Estado actual (2026-11-30)

- Proyecto local en `IdeaProjects/Me/tope`, con git inicializado en `main`.
- Repositorio público: https://github.com/fernandohernandezpaz/tope. Todavía está vacío, sin commits ni push.
- Documentos:
  - Diseño: `docs/superpowers/specs/2026-11-24-tope-design.md`
  - Plan de implementación (11 tareas en 5 hitos): `docs/superpowers/plans/2026-11-30-tope.md`
  - Guía de trabajo: `CONTRIBUTING.md`, con la plantilla de PR en `.github/pull_request_template.md`
- **Revisión del plan (2026-11-30):**
  - Los supuestos técnicos se verificaron en la Mac con sondas de solo lectura.
  - `battery` ya estaba desinstalado.
  - La puerta de sí/no pasó a la Tarea 2.
  - Uso indicado por el usuario: casi siempre enchufada y, a ratos, con la tapa cerrada y un monitor externo, siempre conectada a la corriente.
  - Requisitos del usuario: por debajo del tope debe cargar, también con la Mac dormida. Al llegar al tope no debe seguir cargando, tampoco con la tapa cerrada.
  - Con la Mac dormida se tolera que pase hasta 10 puntos del tope (aprobado). `tope` corta antes de dormir desde tope − 8, y si no, en el siguiente despertar breve, que con corriente llega como mucho cada 17,5 min.
  - El piso mínimo es 20%.
  - Calibración aprobada (Tarea 10): descarga hasta 15%, carga hasta 100%, se queda una hora en 100% y vuelve a estabilizarse en el tope.
  - En la puerta se comprueba si, con la tapa cerrada y el monitor externo, cortar duerme la Mac. Si la duerme, se hace la Tarea 11 (aprobada): desactivar el reposo solo mientras está cortada con la tapa cerrada, con salvaguardas para que nunca quede desactivado de más.
  - Flujo de trabajo (pedido del usuario):
    - código documentado;
    - commits pequeños y concisos, con el formato `tipo(ámbito): resumen` en español;
    - un PR con descripción formal por hito: 5 hitos, el último condicional, apilados.
  - El usuario hace los merges, con «Create a merge commit». Solo se hace push de `main` (los commits de documentación) y de las ramas de los PRs.
- **Decidido el 2026-11-30:** ejecución directa (sin subagentes).
- **Pendiente** para empezar la ejecución:
  - confirmar el plan completo (11 tareas en 5 hitos);
  - confirmar el correo de autor, que quedará público en los commits;
  - autorizar el push de `main` y de las ramas de los PRs.

## Comprobación del 2026-12-01: ¿se puede mantener la carga fija con el cargador conectado?

**Pregunta del usuario:** poder escribir `sudo tope set 80` y que la batería se quede en 80%, sin subir nunca y sin bajar mientras el cargador esté conectado, como hacía `battery`.

**Cómo lo hacía `battery`:** con `CHTE`, `CH0B` y `CH0C` pausaba la carga sin desconectar el cargador. La Mac funcionaba con el cargador y la batería no se movía.

**Qué se comprobó** (solo lectura, sin escribir en el SMC; macOS 26.7.3, compilación 25G342, firmware `20457.41.3`, Mac16,8, M4 Pro):

| Qué | Resultado |
|---|---|
| `CHTE`, `CH0B`, `CH0C`, `CH0I`, `CH0K`, `BCLM`, `CHWA` | No existen: el SMC responde `0x84`. `CH0J` tampoco se puede leer. |
| Claves del SMC | 3374 en total; 318 marcadas como escribibles (bit `0x40` del atributo). |
| `bfD0`, `bfE0`, `bfF0` | Existen, con atributo `0xd4` (el mismo que `CHIE`) y valor 0. Nunca se intentó escribirlas en esta Mac. |
| `CHIE` | Existe y funciona: es lo que usa `tope`. |
| Límite de carga de Apple (PowerUI) | `isMCLSupported` = 0, `availableChargeLimitsWithError:` devuelve una lista vacía, `currentChargeLimit:` = 0. `pmset -g battlimit` dice «No battery level limits set». |

**Fuentes externas** (no verificadas en esta Mac):
- [Ampere](https://github.com/az-code-lab/ampere) dice que el límite de carga de macOS llegó con la versión 26.4. Según un resumen automático de su página, `bfD0`, `bfE0` y `bfF0` rechazan a cualquier proceso sin el permiso privado `com.apple.private.iokit.soc-limit`, root incluido.
- [`battery` 2.0.0-beta.1](https://github.com/actuallymentor/battery/releases) (2026-11-12) elige el método probando, en orden, `CHTE`, `CH0B` y `CH0C`, el límite del firmware (`bfD0`, `bfE0` y `bfF0`) y, por último, el corte del adaptador.

**Conclusión:**
- En esta Mac ningún programa puede pausar la carga dejando el cargador conectado, y Apple no ofrece su límite en este modelo.
- Lo más cercano es `sudo tope set 80 79`: despierta se mantiene entre 79% y 80% y funciona con batería entre corte y corte.
- Dormida, si se duerme cargando por debajo de 72%, puede pasar hasta unos 10 puntos del tope (es la tolerancia aprobada).
- La actualización no quitó permisos: el firmware eliminó las claves que pausaban la carga.

**Decisión del usuario:** mantener por ahora el funcionamiento actual de `tope`.

**Pendiente, si se retoma el tema:**
- ~~Una prueba con sudo de `bfD0`, `bfE0` y `bfF0`~~: hecha el 2026-12-02, ver la sección siguiente.
- Volver a revisar el límite de Apple después de cada actualización de macOS.
- Mejoras posibles, no aprobadas:
  - controlar por mAh en vez de por porcentaje, para que el valor que se ve no se mueva de 80%;
  - un modo estricto que no deje cargar a la Mac dormida si con eso puede pasar del tope.

## Prueba del 2026-12-02: el límite del firmware (`bfD0`, `bfE0`, `bfF0`) sí funciona en esta Mac

**Cómo:** con una sonda temporal (fuera del repositorio) y el daemon de `tope` detenido (`CHIE = 00`, cargador conectado). Orden de escritura: `bfF0 = 00`, `bfD0 = tope`, `bfE0 = piso` (ui32 little-endian, en %), `bfF0 = 02` para activar. Cada escritura se releyó y al final las tres claves volvieron a 0.

| Prueba | Resultado |
|---|---|
| `bfD0 = 50` (80%) sola, 60 s | Aceptada por root y releída igual; sin efecto visible (falta activar con `bfF0`). |
| Banda 70/65 con la batería en 75%, 120 s | Las 4 escrituras aceptadas. A los ~120 s la corriente pasó a −1456 mA con el cargador conectado y `CHIE = 00`: el firmware descarga hasta la banda. |
| Banda 75/74 con la batería en 75%, 300 s | Desde los ~60 s, **0 mA** durante 4 minutos, con el cargador conectado y `CHIE = 00`. Minutos antes, sin banda y en 74%, sí cargaba. |

**Conclusión:** en esta Mac (Mac16,8, M4 Pro, macOS 26.7.3, firmware `20457.41.3`) root sí puede escribir el límite del firmware, y el firmware mantiene la carga fija con el cargador conectado, sin cortar el adaptador. Es lo que hacía `battery` antes de la actualización. Contradice lo que se leyó en fuentes externas (que root no podía), que vale para otro firmware.

**Siguiente:** diseñar un método nuevo de `tope` que use esta banda (pendiente de aprobación del usuario).

## Método «firmware» en `tope` (2026-12-02)

Rama `feat/limite-firmware`. `tope` usa la banda del firmware antes que el límite nativo y que `CHIE`. Prueba en hardware a las 22:54 con `sudo tope set 75`: el log registró `método: firmware, banda 70-75%`, cargó de 73% a 75% a unos 3,9 A con `CHIE = 00` y se detuvo sola en 75% con `Amperage = 0`, `IsCharging = No`, fuente AC y el cargador conectado, sin cortar el adaptador.

Pendiente: probarla dormida, con la tapa cerrada y tras un reinicio, y abrir el PR.
