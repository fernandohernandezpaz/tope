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
| iPhone y iPad | Extender el proyecto | **No se puede controlar la carga.** iOS y iPadOS no permiten que una app acceda al chip de carga, y el iPhone 15 en adelante ya trae un límite integrado. Queda como **posible extensión futura** una app complementaria que muestre el estado de la Mac y cambie el límite a distancia. Para controlar la carga del iPad o del iPhone, la alternativa práctica es un enchufe inteligente HomeKit con Atajos. |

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
