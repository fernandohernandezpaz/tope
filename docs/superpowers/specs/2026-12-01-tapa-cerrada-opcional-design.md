# `tope`: modo de tapa cerrada opcional (diseño)

Fecha: 2026-12-01. Complementa `2026-11-24-tope-design.md` (sección «Reposo») y cambia
la Tarea 11 del plan `2026-11-30-tope.md`.

## Intención y el porqué

El uso diario del usuario es con la tapa **abierta**, con la carga en 80% como máximo, y al
terminar el día cierra la tapa y quiere que la Mac **se duerma**. El modo de tapa cerrada
del Hito 5 (mantenerla despierta en el monitor externo con el adaptador cortado) no es
parte de ese uso, pero el usuario quiere conservarlo **como función que se activa con un
comando propio**, para cuando haga falta.

La prueba en hardware de la Tarea 11 (2026-12-01) mostró además que el modo, tal como
está, falla en dos casos, y que hay un error de lectura de `CHIE` que afecta a todo `tope`.

## Hechos medidos (2026-12-01, captura cada 100 ms)

1. **Bit `0x10` de `CHIE`.** Unos 300 ms después de enchufar el cargador, el SMC enciende
   por su cuenta el bit `0x10` durante unos 120 ms (`08 → 18 → 08`, o `00 → 10 → 00`), sin
   que nadie escriba. A las 19:32:21 el daemon escribió `00`, releyó `0x10` y lo tomó como
   «no aplicado», aunque la escritura sí se aplicó.
2. **Caso A.** Si la tapa se cierra con el adaptador ya cortado, el kernel decide
   «Clamshell Sleep» en el mismo instante del cierre, antes de que el daemon reciba el aviso;
   desactivar el reposo después llega tarde y la Mac queda en DarkWake con el monitor negro.
   Con `pmset -a disablesleep 1` **ya activo antes de cerrar**, el kernel solo registra
   «System sleep prevented by kPMUserDisabledAllSleep» y el monitor sigue encendido.
3. **Fallo D.** Desenchufar el cargador con el adaptador cortado no genera aviso de IOPS
   (para macOS ya estaba en batería). El daemon solo se entera en el ciclo de 60 s, así que
   la Mac puede quedar con la tapa cerrada, en batería y con el reposo desactivado hasta
   un minuto.
4. **Parpadeo.** Al enchufar, `AdapterDetails` pasa por `Watts = 3`, luego 100, desaparece
   unos 600 ms y vuelve a 100. El modo se apaga y se enciende con esa señal.
5. A las 19:32:21 el kernel durmió la Mac con la tapa cerrada («sleep reason Clamshell
   Sleep»), en el mismo segundo en que el daemon escribió `CHIE = 00` y la fuente pasó de
   `AC` a `Batt`.

   **Corrección (2026-12-02):** ese reposo lo provocó el cambio de fuente, no la
   restauración del reposo. La prueba en hardware de la Tarea 6 lo mostró: con la tapa
   cerrada, el monitor conectado y el adaptador cortado, desenchufar el cargador no cambia
   la fuente (macOS ya estaba en batería). El daemon restauró el reposo en unos segundos
   (`SleepDisabled 0`, `AppleClamshellCausesSleep = Yes`), pero el kernel no durmió la Mac.
   La durmió en cuanto se desconectó el monitor («Clamshell Sleep» a las 08:57:57). El
   kernel solo decide el reposo por la tapa ante un evento (cierre de la tapa, cambio de
   fuente o de pantallas), no cuando el reposo vuelve a estar permitido.

## Objetivos

- Por defecto, `tope` **no toca nunca el reposo**: cerrar la tapa con el adaptador cortado
  duerme la Mac, como hace macOS.
- `sudo tope tapa activar` enciende el modo de tapa cerrada y `sudo tope tapa desactivar`
  lo apaga. Activado, cerrar la tapa con monitor y cargador mantiene la Mac despierta
  **siempre**, también si el adaptador ya estaba cortado.
- `CHIE` se interpreta por su bit de corte, en todos los modos.

## No-objetivos

- Dormir la Mac al cerrar la tapa mientras todavía carga con un monitor conectado. Con el
  modo apagado, macOS la deja despierta en el monitor hasta que llega al tope; entonces
  `tope` corta y se duerme. Se documenta como comportamiento conocido.
- Programar el comportamiento por hora del día.

## Anti-objetivos

- Que el reposo quede desactivado con el cargador desenchufado más de unos segundos
  (la Mac en la mochila sin dormirse).
- Que el modo apagado ejecute `pmset` en el ciclo normal.

## Enfoques considerados

1. **Archivar el Hito 5** y quedarse con el comportamiento nativo. Lo más barato, pero el
   usuario quiere conservar la función.
2. **Modo activable «a medias»:** solo funciona si la tapa se cierra mientras carga; con el
   adaptador cortado, la Mac se duerme limpia. Poco trabajo, pero el resultado depende del
   momento del cierre.
3. **Modo activable completo (elegido por el usuario):** activado, el reposo se desactiva
   ya con la tapa abierta mientras el adaptador está cortado con monitor y cargador, así
   que el cierre nunca llega tarde. Costo aceptado: con el modo activado y el adaptador
   cortado en el escritorio, la Mac no se duerme por inactividad (la pantalla sí se apaga).

## Diseño

### Lectura de `CHIE` (corrección para todo `tope`, va en el #4)

- `read()` devuelve `.cutOff` si el bit `0x08` está encendido y `.connected` si no; el
  resto de los bits se ignora.
- La relectura de `set(_:)` compara solo ese bit. `notApplied` sigue informando el byte
  leído completo.

### Configuración y comando

- `Config` gana `closedLid: Bool` (clave JSON `tapaCerrada`), `false` por defecto. Un
  archivo sin la clave se lee como `false`, así que las configuraciones existentes siguen
  valiendo. `tope set` conserva el valor.
- `tope tapa activar|desactivar` exige root, guarda la configuración y reinicia el daemon,
  como `set`. `tope status` muestra `Tapa cerrada: activada` o `desactivada`, y `ayuda`
  lista el comando.

### Daemon con el modo apagado

El controlador no aplica ninguna regla de tapa cerrada ni ejecuta `pmset` en el ciclo.
Sí restaura el reposo al arrancar y al detenerse, para limpiar un `disablesleep 1` que
haya dejado un daemon anterior con el modo activado (por ejemplo, tras un `kill -9`).

### Daemon con el modo activado

- **Condición de mantener despierta:** monitor externo **y** cargador físico, con la tapa
  abierta o cerrada.
- **Al cortar** con la condición cumplida: desactivar el reposo antes de escribir `08`,
  como hoy.
- **Adaptador ya cortado, condición cumplida y reposo activo:**
  - con la tapa abierta: desactivar el reposo (log `tapa: reposo desactivado`);
  - con la tapa cerrada: no hacer nada; la Mac ya se está durmiendo y despertarla en
    DarkWake dejaría el monitor negro. Se reemplaza la regla actual «tapa cerrada: se
    reconecta».
- **Para entrar** (desactivar el reposo sin estar cortando en ese momento), la condición
  debe cumplirse en dos lecturas seguidas, para no seguir los huecos de 600 ms del
  cargador. **Para salir** basta una lectura: restaurar el reposo es la dirección segura.
- **Salida:** si la condición deja de cumplirse con el reposo desactivado, se restaura de
  inmediato (log `tapa: reposo restaurado`), aunque la tapa esté cerrada. El kernel no
  duerme la Mac por eso (ver el hecho 5): con la tapa cerrada se duerme al desconectar el
  monitor o por inactividad. Decisión del usuario (2026-12-02): se acepta así, sin forzar el
  reposo con `pmset sleepnow`.
- **Revisión rápida (fallo D):** mientras el modo está activado y el adaptador cortado, el
  daemon ejecuta el ciclo cada 2 s además del de 60 s, porque ni desenchufar ni enchufar el
  cargador generan aviso en ese estado. Así, al desenchufar, el reposo queda desactivado
  como mucho unos 2 s, y entrar en el modo tras conectar monitor o cargador
  tarda unos 4 s (dos lecturas). Con el modo apagado no hay revisión rápida.
- Calibración, arranque, detención, error, `rescate` y `uninstall`: sin cambios respecto
  al Hito 5.

### Documentación

- README del #5: la sección «Tapa cerrada con monitor externo» explica que cerrar la tapa
  con el adaptador cortado duerme la Mac, el caso de cerrar mientras carga, y que el modo
  para mantenerla despierta llega en el #6.
- README del #6: el comando `tapa`, qué hace el modo activado, su costo (sin reposo por
  inactividad mientras corta con monitor) y la revisión cada 2 s.
- Plan: la Tarea 11 se amplía con estos cambios y sus pruebas en hardware.

## Qué queda a criterio del constructor

- Cómo se implementa la revisión de 2 s (un segundo temporizador o reprogramar el de 60 s),
  siempre en la cola principal.
- Cómo se cuentan las «dos lecturas seguidas» para entrar, mientras sea comprobable con
  falsos.
- El texto exacto de los mensajes de `status`, `ayuda` y el log.
