# `tope` — limitador de carga propio para MacBook (diseño)

Fecha: 2026-11-24

## Intención y el porqué

El usuario usa `battery` (actuallymentor, v1.3.4, Homebrew cask) para mantener la
batería de su MacBook Pro M4 Pro en 80%. Tras instalar macOS Tahoe 26.7.3 el
2026-11-23 (firmware `20457.41.3`), `battery` dejó de limitar la carga
(`smc charging unknown`, batería observada en 88% con límite 80%).

El usuario quiere **su propio paquete** para **depender menos de terceros**. No
busca funciones nuevas: quiere lo que hacía `battery` (mantener la carga en un
tope), hecho por él y bajo su control.

## Hechos medidos en la máquina (2026-11-24)

- MacBook Pro, Apple M4 Pro, macOS 26.7.3 (25G342), firmware `20457.41.3`.
- Claves SMC de inhibición de carga `CHTE`, `CH0B`, `CH0C`: **no existen** (`no data`).
- Según reportes de la comunidad (PR #480 de actuallymentor/battery), las claves
  sustitutas `bfD0`/`bfE0`/`bfF0` devuelven `kIOReturnNotPrivileged` incluso como root en M4.
- Clave `CHIE` (corte del adaptador): **existe y es legible**; se leyó `08` mientras
  `battery` estaba activo, lo que indica que la escritura funciona en esta máquina
  (`08` = adaptador cortado, `00` = normal). Debe confirmarse en la puerta de sí/no del plan (Tarea 2).
- Límite nativo de Apple (`PowerUISmartChargeClient.isMCLSupported` en
  `PowerUI.framework`): **`false`** en esta máquina. `pmset -g battlimit` →
  "No battery level limits set".
- Swift 6.4 disponible (`/usr/bin/swiftc`). Rust no instalado.

## Objetivos

- Mantener la batería entre un tope (por defecto **80%**) y un piso (por defecto **75%**).
- Funcionar hoy en esta Mac con 26.7.3.
- Usar el límite nativo de Apple automáticamente cuando el sistema lo soporte
  (`isMCLSupported == true`), sin cambiar el programa.
- Cero dependencias de terceros: solo Swift + frameworks de Apple (IOKit, Foundation,
  PowerUI privado). No usa el binario `smc` de `battery`.
- Correr solo en segundo plano desde el arranque, sin sesión iniciada.

## No-objetivos

- Barra de menú / interfaz gráfica.
- Color del LED MagSafe, descarga forzada a demanda, notificaciones. (La calibración se
  agregó el 2026-11-30; ver «Calibración».)
- Soporte para Macs Intel o versiones de macOS distintas a las del usuario
  (no se bloquean, pero no se prueban).
- Distribución pública (Homebrew, firma, notarización).

## Anti-objetivos (sería un fracaso aunque "funcione")

- **Que la Mac se quede sin cargar.** Si `tope` se detiene, falla, se desinstala o
  pierde el control, el adaptador debe quedar conectado (`CHIE = 00`). Nunca dejar
  `CHIE = 08` huérfano.
- Que la batería se vacíe estando enchufada por debajo del piso.
- Competir con `battery`: ambos escribiendo `CHIE` a la vez.
- Dejar el reposo del sistema desactivado (`SleepDisabled = 1`) cuando ya no hace falta:
  la Mac no se dormiría nunca, ni siquiera dentro de una mochila.

## Enfoques considerados

1. **Ciclo corto con `CHIE`** — al llegar al tope corta el adaptador (la Mac
   funciona con batería); al bajar al piso lo reconecta. Funciona hoy. Requiere
   root. Apple podría retirar `CHIE` en otra actualización.
2. **Límite nativo de Apple (PowerUI)** — limpio, sin root para ≥80%. No disponible
   hoy en esta Mac.
3. **Combinado** — **elegido por el usuario.** Detecta en cada arranque del daemon
   qué método existe: si `isMCLSupported` es `true`, fija el límite nativo y no toca
   `CHIE`; si no, usa el ciclo con `CHIE`.

Lenguaje: se consideraron Swift y Rust. **El usuario eligió Swift**: ya está
instalado, todo es de Apple, y la parte de PowerUI (Objective-C) es directa. Rust
habría requerido instalar su toolchain y una librería externa (`objc2`) o un script.

## Diseño

### Piezas

- **Binario único `tope`** (Swift Package, ejecutable), con subcomandos:
  - `tope daemon` — bucle de control; lo lanza launchd como root.
  - `tope status` — muestra %, si hay cargador, método activo (nativo / CHIE),
    estado de `CHIE`, tope/piso configurados.
  - `sudo tope set <tope> [piso]` — guarda configuración (tope 50–100, piso de 20 a
    tope − 1; piso por defecto = tope − 5). *(El mínimo de 20 es una decisión del
    diseñador del 2026-11-30: evita que una configuración deje vaciarse la batería con
    la Mac enchufada.)*
  - `sudo tope install` / `sudo tope uninstall` — instala/quita el LaunchDaemon y el
    binario; `uninstall` deja `CHIE = 00`.
  - `sudo tope calibrar` / `sudo tope calibrar cancelar` — inicia o cancela la
    calibración (ver «Calibración»).
- **Módulo SMC propio** (~150 líneas): abre `AppleSMC` vía IOKit
  (`IOServiceOpen`, `IOConnectCallStructMethod`), lee y escribe claves de 4
  caracteres. Solo necesita `CHIE` y lectura genérica para diagnóstico.
- **Módulo batería**: lee `CurrentCapacity` y `ExternalConnected` de
  `AppleSmartBattery` vía IOKit (o `IOPSCopyPowerSourcesInfo`).
- **Módulo límite nativo**: carga `PowerUI.framework` en tiempo de ejecución,
  `PowerUISmartChargeClient` → `isMCLSupported`, `setMCLLimit…`. *(Decisiones del
  diseñador:)*
  - Se usa solo si `isMCLSupported == true` **y** tope ≥ 80. Con tope < 80 se usa
    el ciclo con `CHIE` aunque exista el nativo.
  - El valor se pasa tal cual (los reportes dicen que acepta cualquier entero ≥ 80);
    si la llamada falla o `pmset -g battlimit` no refleja el valor, se registra y se
    cae al ciclo con `CHIE`.
  - `uninstall` quita el límite nativo (vuelve a 100%).
  - Esta ruta **no se puede probar en esta Mac hoy**: se entrega escrita, registrada
    en el log y con caída automática a `CHIE`. No bloquea dar el proyecto por terminado.

### Archivos instalados

- `/usr/local/bin/tope`
- `/Library/LaunchDaemons/com.<usuario>.tope.plist` (RunAtLoad, KeepAlive)
- Configuración: `/Library/Application Support/tope/config.json` (`{"tope":80,"piso":75}`)
- Estado de la calibración, que solo existe mientras dura:
  `/Library/Application Support/tope/calibracion.json`
- Log: `/Library/Logs/tope.log` (con rotación simple o tamaño máximo)

### Lógica del ciclo con `CHIE`

Cada 60 s (y al despertar de reposo):

- Si % ≥ tope → `CHIE = 08` (adaptador cortado).
- Si % ≤ piso → `CHIE = 00` (adaptador conectado, carga).
- Entre piso y tope → mantener el estado actual (histéresis).
- Tras cada escritura, releer `CHIE` y registrar si no quedó como se pidió.

### Seguridad (anti-objetivos)

- Al recibir SIGTERM/SIGINT o al salir por error: `CHIE = 00` antes de terminar.
- Al iniciar el daemon: si la configuración no se puede leer, usar 80/75; si el SMC
  no responde, dejar `CHIE = 00` y registrar el error.
- `install` detecta el LaunchAgent de `battery` (`~/Library/LaunchAgents/battery.plist`)
  y se niega a continuar hasta que el usuario lo descargue/desactive, indicando el
  comando exacto.
- **Alcance de la garantía** *(decisión del diseñador)*: no es absoluta. Casos como
  `kill -9`, un crash dentro de IOKit o borrar el plist a mano pueden dejar `CHIE = 08`.
  Mitigación: launchd con `KeepAlive` relanza el daemon, y lo **primero** que hace
  el daemon al arrancar es escribir `CHIE = 00` antes de evaluar nada. Además:
  - `sudo tope rescate`: comando de emergencia que solo escribe `CHIE = 00`.
  - La verificación mide si `CHIE` sobrevive a un reinicio (si no sobrevive, reiniciar
    también es un rescate; si sobrevive, el daemon al arrancar lo corrige).
  - `ThrottleInterval` de launchd bajo para que un crash repetido se reintente.

### Reposo

*(Revisado el 2026-11-30 según el uso que indicó el usuario: casi siempre enchufada y, a
ratos, con la tapa cerrada y un monitor externo, siempre conectada a la corriente.)*

**Requisitos del usuario:**
- Por debajo del tope debe cargar, también con la Mac dormida.
- Al llegar al tope no debe seguir cargando, tampoco con la tapa cerrada (dormida o usada
  con el monitor externo).
- Dormida se tolera que pase hasta 10 puntos del tope (90% con tope 80). *(Aprobado el
  2026-11-30.)*

- **Mientras duerme**, `tope` no corre y solo actúa en los despertares breves que hace
  macOS. Según el registro de energía del 23 al 30 de noviembre de 2026, en esta Mac,
  con corriente, ningún reposo duró más de 17,5 minutos, y la carga sube unos 0,8–1 punto
  por minuto con el cargador de 100 W. En un reposo puede subir hasta ~18 puntos.
- **Antes de dormir**, con la tapa abierta o cerrada, se aplica el ciclo normal (con el
  tope o más, corta) y además la regla de tolerancia: si está cargando y el % ya está en
  tope − 8 o más (72% con tope 80), corta antes de dormir. Por debajo de ese valor sigue
  cargando dormida. Así, dormida nunca pasa de tope + 10 (10 − 18 = −8). El margen de 8
  se ajusta con la medición de la Tarea 8 del plan.
- **Al despertar**, incluidos los despertares breves de Power Nap, se reevalúa con el
  ciclo normal: si bajó hasta el piso o por debajo, se reconecta.
- **Costo aceptado:** en un reposo de varios días con el adaptador cortado, la batería
  puede bajar unos puntos por debajo del piso. Se corrige en el siguiente despertar.
- **Tapa cerrada con monitor externo:** el ciclo es el mismo, y al llegar al tope se
  corta. El riesgo es que, al cortar, macOS crea que la Mac funciona con batería y, con
  la tapa cerrada, la duerma. Se comprueba en la puerta. Si no se duerme, no hace falta
  nada más. Si se duerme, rige la **regla de tapa cerrada** *(aprobada el 2026-11-30)*:
  - Hay **modo tapa cerrada** cuando se cumplen las tres condiciones: tapa cerrada,
    monitor externo en uso y cargador físicamente conectado.
  - En ese modo, `tope` desactiva el reposo del sistema antes de cortar (lo mismo que
    `pmset -a disablesleep 1`) y lo restaura después de reconectar.
  - Restaura el reposo en cuanto se deja de cumplir cualquiera de las tres condiciones,
    al arrancar y al detenerse el daemon, en `rescate` y en `uninstall`.
  - Si se entra en el modo con el adaptador ya cortado, primero reconecta.
  - Las señales de cargador físico y de monitor se eligen con datos medidos en la
    puerta. Sin una señal fiable de cargador físico no se implementa: sería inseguro.
  - Tropiezo aceptado: si la tapa se cierra con el adaptador ya cortado, macOS puede
    dormir la Mac una vez. Al despertarla con el teclado, `tope` reconecta.

### Calibración

*(Aprobada por el usuario el 2026-11-30.)* Hace lo mismo que `battery calibrate`:
descarga hasta 15%, carga hasta 100% y después se estabiliza en el tope.

1. **Descarga:** corta el adaptador (`08`) hasta que la batería llegue a 15%.
2. **Carga:** reconecta (`00`) hasta llegar a 100%.
3. **Espera:** se queda conectada una hora de reloj desde que llegó a 100%.
4. **Fin:** vuelve sola al ciclo normal. Como está en 100%, corta, la batería baja hasta
   el piso y desde ahí se estabiliza en la franja de siempre (75–80%).

- `sudo tope calibrar` la inicia y `sudo tope calibrar cancelar` la detiene y vuelve al
  ciclo normal. `tope status` muestra la fase. Con uso normal, la descarga de 80% a 15%
  tarda unas 4–6 horas.
- Mientras dura (fases 1 a 3), la Mac no se duerme por inactividad: el daemon mantiene
  una aserción `PreventUserIdleSystemSleep` llamada `tope: calibracion` (sin tilde, para
  buscarla en `pmset -g assertions`). Cerrar la tapa sí la duerme, y la calibración se
  pausa hasta que despierte. Si el proceso termina, macOS libera la aserción solo.
- La hace el daemon. El comando guarda la fase en
  `/Library/Application Support/tope/calibracion.json` y reinicia el daemon, igual que
  `set`. Si el daemon o la Mac se reinician, sigue desde la fase guardada, después de
  escribir `00` como siempre. `uninstall` borra ese archivo.
- Con el método nativo, el límite nativo se quita al empezar y se vuelve a fijar al
  terminar, porque la descarga necesita `CHIE`.
- **Suelo duro, para todo `tope`:** con 10% o menos se reconecta siempre, en cualquier
  modo.

## Plan de verificación mínimo

1. **Puerta de sí/no del proyecto** *(decisión del diseñador)*: un subcomando de
   diagnóstico escribe `CHIE=08` con el módulo SMC propio, confirma "drawing from
   Battery Power" con el cargador enchufado, y restaura `00`. Se hace con `battery`
   ya desactivado. Si falla, se detiene el trabajo y se vuelve al usuario; no se
   investigan otras claves sin hablarlo.
2. Prueba del ciclo con tope cercano al % actual.
3. `kill` (SIGTERM) → `CHIE` vuelve a `00`. `kill -9` → launchd relanza y el daemon
   escribe `00` al arrancar. Reiniciar con `CHIE=08` y ver qué valor queda.
4. Lógica de histéresis cubierta con pruebas unitarias (sin tocar hardware).
5. Reposo con tolerancia: con el % dentro de los 8 puntos bajo el tope, corta antes de
   dormir. Más abajo, carga dormida, corta en un despertar breve y no pasa de tope + 10.
   Se mide el ritmo de carga mientras duerme para ajustar el margen de 8.
6. Tapa cerrada con monitor externo: en la puerta, mantener el corte 30 s con la tapa
   cerrada y ver si la Mac se duerme. En la puerta también se miden las señales de
   cargador físico y de monitor. Si rige la regla de tapa cerrada, se verifican sus
   salvaguardas: desenchufar, abrir la tapa, `kill -9` y `rescate` restauran el reposo.
7. Calibración: iniciarla con el daemon instalado y comprobar que corta, que la aserción
   aparece en `pmset -g assertions` y que `cancelar` vuelve al ciclo normal. La
   calibración completa, de varias horas, se hace cuando el usuario quiera; el log debe
   mostrar las tres fases y la vuelta al ciclo.

## Qué queda a criterio del constructor

- Nombres internos, estructura del paquete Swift, formato exacto del log.
- Usar IOKit directo vs `IOPSCopyPowerSourcesInfo` para leer la batería.
- Firma ad-hoc del binario si macOS lo exige para launchd.
