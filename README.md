# tope

Limitador de carga de batería para MacBook con Apple Silicon. Mantiene la batería entre un **piso** y un **tope** (75% y 80% por defecto) para reducir su desgaste cuando la Mac pasa mucho tiempo enchufada.

`tope` elige el método al arrancar, en este orden:

1. **Banda del firmware** (claves `bfD0`, `bfE0` y `bfF0` del chip SMC), si la Mac las tiene. `tope` programa el tope y el piso y el firmware mantiene la carga por su cuenta: con el cargador conectado la batería se queda fija en el tope (0 mA) y la Mac funciona con el cargador, sin cortar el adaptador. Funciona también dormida y con la tapa cerrada. Se comprobó en una Mac16,8 (M4 Pro) con macOS 26.7.3 el 2026-12-02. Si la banda no se puede escribir, `tope` pasa solo al ciclo con `CHIE`.
2. **Límite nativo de Apple**, si el sistema lo soporta y el tope es de 80% o más.
3. **Ciclo con `CHIE`:** corta y reconecta el adaptador de corriente. Al llegar al tope lo corta (la Mac funciona con batería) y al bajar al piso lo reconecta.

`tope estado` muestra el método en uso. Las secciones «Mientras la Mac duerme» y «Tapa cerrada» describen el ciclo con `CHIE`; con la banda del firmware no aplican.

Está escrito en Swift, sin dependencias de terceros, y corre en segundo plano como LaunchDaemon desde el arranque.

## ¿Por qué?

Las baterías de iones de litio se desgastan más rápido cuando pasan mucho tiempo cerca del 100% de carga. Si la Mac vive enchufada a un monitor o a un cargador, mantenerla entre 75% y 80% alarga la vida útil de la batería sin que tengas que desenchufarla a mano.

## Cómo funciona

1. Un daemon (`tope`) arranca con el sistema y lee el porcentaje de la batería periódicamente.
2. Si macOS ofrece el límite de carga nativo y el tope es 80% o más, delega en él.
3. Si no, aplica una histéresis sobre la clave `CHIE` del SMC:
   - batería ≥ **tope**: corta el adaptador (`CHIE` distinto de `00`) y la Mac funciona con batería;
   - batería ≤ **piso**: reconecta el adaptador (`CHIE = 00`) y vuelve a cargar.
4. Ante cualquier error, al detenerse o al desinstalarse, deja el adaptador conectado.

## Requisitos

- MacBook con Apple Silicon. Probado en una MacBook Pro M4 Pro con macOS 26.7.3.
- Las Command Line Tools de Xcode (`xcode-select --install`). No hace falta Xcode.
- Git, para clonar el repositorio (viene con las Command Line Tools).
- Una cuenta de administrador (la instalación usa `sudo`).
- Que `battery` (actuallymentor) no esté instalado: los dos escribirían `CHIE` a la vez. `tope instalar` lo comprueba.

## Instalación

1. Instala las Command Line Tools, si no las tienes:

   ```bash
   xcode-select --install
   ```

2. Clona el repositorio:

   ```bash
   git clone https://github.com/fernandohernandezpaz/tope.git
   cd tope
   ```

3. Compila en modo release:

   ```bash
   swift build -c release
   ```

4. (Opcional, recomendado) Comprueba que tu Mac admite el corte del adaptador antes de instalar el servicio:

   ```bash
   sudo .build/release/tope diagnostico 5
   ```

5. Instala:

   ```bash
   sudo .build/release/tope instalar
   ```

   `instalar` copia el binario a `/usr/local/bin/tope`, lo firma ad hoc, crea la configuración (80/75) si no existe y carga el LaunchDaemon `io.github.fernandohernandezpaz.tope`. macOS avisará de un ítem en segundo plano nuevo. Si se desactiva en **Ajustes del Sistema → General → Ítems de inicio**, `tope` deja de correr.

6. Verifica que está funcionando:

   ```bash
   tope estado
   ```

7. (Opcional) Cambia los límites, por ejemplo a tope 85 y piso 80:

   ```bash
   sudo tope fijar 85 80
   ```

### Actualizar

```bash
cd tope
git pull
swift build -c release
sudo .build/release/tope instalar
```

`instalar` reemplaza el binario y recarga el servicio. La configuración existente se conserva.

## Uso

| Comando | Qué hace |
|---|---|
| `tope estado` | Muestra el porcentaje, la fuente de energía, `CHIE`, el método y los límites. No requiere sudo. |
| `sudo tope fijar <tope> [piso]` | Guarda los límites y reinicia el servicio. Tope de 50 a 100; piso de 20 a tope − 1; si se omite, tope − 5. |
| `sudo tope descargar [objetivo]` | Corta el adaptador hasta que la batería baje al objetivo (por defecto, el tope) y vuelve al ciclo normal. Sirve cuando la batería quedó por encima del tope: la banda del firmware y el límite nativo solo dejan de cargar, no descargan. Requiere el servicio instalado. |
| `sudo tope descargar cancelar` | Cancela la descarga en curso. |
| `sudo tope rescate` | Emergencia: deja el adaptador conectado (`CHIE = 00`), quita la banda del firmware y deja el reposo del sistema activo (`SleepDisabled = 0`). |
| `sudo tope calibrar` | Inicia una calibración (ver más abajo). Requiere el servicio instalado. |
| `sudo tope calibrar cancelar` | Cancela la calibración en curso y vuelve al ciclo normal. |
| `sudo tope tapa activar\|desactivar` | Activa o desactiva el modo de tapa cerrada (ver más abajo) y reinicia el servicio. Desactivado por defecto. |
| `sudo tope diagnostico [segundos]` | Corta el adaptador, comprueba que la Mac pasa a batería y lo reconecta. Mantiene el corte los segundos pedidos (de 0 a 120). Se niega a correr con el servicio cargado. |
| `sudo tope detener` | Detiene el servicio sin desinstalarlo: deja el adaptador conectado, quita la banda del firmware y deja el reposo activo. Sin `tope`, la Mac carga hasta 100%. Vuelve a arrancar con `sudo tope iniciar` o al reiniciar la Mac. Una descarga o calibración en curso se retoma al volver a arrancar. |
| `sudo tope iniciar` | Vuelve a arrancar el servicio instalado, por ejemplo tras `detener`. |
| `sudo tope desinstalar` | Quita el servicio y el binario, y deja el adaptador conectado y el reposo activo. Conserva la configuración y los logs. |
| `tope ayuda` | Lista los comandos. |

Archivos:
- Configuración: `/Library/Application Support/tope/config.json` (`{"piso":75,"tapaCerrada":false,"tope":80}`). Un archivo sin `tapaCerrada` se lee con el modo de tapa cerrada desactivado.
- Descarga en curso: `/Library/Application Support/tope/descarga.json` (`{"objetivo":80}`). Solo existe mientras dura; `rescate` la cancela.
- Log: `/Library/Logs/tope.log` (rota a `tope.log.1` al pasar de 1 MB). Los errores de launchd van a `/Library/Logs/tope.stderr.log`.

## Seguridad: la Mac nunca debe quedarse sin cargar

- Lo primero que hace el servicio al arrancar es escribir `CHIE = 00`. También lo escribe al detenerse (SIGTERM, SIGINT, SIGHUP) y al desinstalarse.
- Si el servicio muere de golpe (`kill -9`, un fallo), launchd lo relanza en unos 5 s, y al arrancar reconecta el adaptador.
- Si falla una lectura o una escritura en medio del ciclo, el servicio intenta dejar `CHIE = 00` y lo registra.
- Nunca deja el reposo del sistema desactivado fuera del modo de tapa cerrada (ver más abajo): lo restaura al arrancar, al detenerse, al salir del modo, en `rescate` y en `desinstalar`.
- Ante cualquier duda: `sudo tope rescate`.
- La banda del firmware se quita al detener el servicio, en `rescate` y en `desinstalar`, así que sin `tope` la Mac carga hasta 100% como siempre. Si el servicio muere de golpe, la banda sigue activa hasta que launchd lo relanza: la Mac sigue cargando hasta el tope, no más.
- Si `CHIE` sobrevive a un reinicio: por medir (Tarea 8 del plan).

## Calibración

`sudo tope calibrar` hace un ciclo completo de la batería para que macOS recalibre su estimación de carga:

1. **Descarga:** corta el adaptador hasta que la batería llega a 15%.
2. **Carga:** lo reconecta hasta llegar a 100%.
3. **Espera:** se queda conectada una hora en 100%.
4. **Fin:** vuelve sola al ciclo normal. Como está en 100%, corta, baja hasta el piso y desde ahí se mantiene entre piso y tope.

Con uso normal, la descarga de 80% a 15% tarda unas 4 a 6 horas, y el ciclo completo, varias horas más. `tope estado` muestra la fase en curso, y `sudo tope calibrar cancelar` la detiene.

Mientras dura, la Mac no se duerme por inactividad: el servicio mantiene una aserción llamada `tope: calibracion` (visible con `pmset -g assertions`). **Cerrar la tapa sí la duerme**, y la calibración se pausa hasta que despierte. Si el servicio o la Mac se reinician, la calibración sigue desde la fase en que estaba. En cualquier modo, con 10% o menos el adaptador se reconecta siempre.

## Mientras la Mac duerme

Dormida, `tope` no corre: solo actúa en los despertares breves que hace macOS, que con corriente llegan como mucho cada ~17,5 minutos.

- Por debajo del tope carga también dormida, con una tolerancia de hasta **10 puntos** sobre el tope.
- Antes de dormir, si está cargando y el porcentaje ya está a 8 puntos o menos del tope (72% con tope 80), corta para no pasarse. El margen de 8 sale del registro de energía (unos 0,8–1 punto por minuto con el cargador de 100 W); el ritmo de carga dormida está por medir (Tarea 8 del plan).
- En un reposo de varios días con el adaptador cortado, la batería puede quedar unos puntos por debajo del piso. Se corrige en el siguiente despertar.

## Tapa cerrada con monitor externo

Por defecto, `tope` no toca el reposo del sistema:

- **Con el adaptador cortado**, cerrar la tapa duerme la Mac, haya monitor externo o no: para macOS funciona con batería. Se comprobó en esta Mac el 2026-11-30 y el 2026-12-01.
- **Si todavía carga** al cerrar la tapa y hay un monitor conectado, macOS la deja despierta en el monitor hasta que llega al tope. Entonces `tope` corta el adaptador y la Mac se duerme.

### Modo de tapa cerrada (opcional)

Para usar la Mac con la tapa cerrada en un monitor externo mientras el adaptador está cortado:

```bash
sudo tope tapa activar      # sudo tope tapa desactivar para volver al comportamiento normal
```

Activado, `tope` mantiene la Mac despierta cuando se cumplen **dos** condiciones, con la tapa abierta o cerrada:

| Condición | Cómo se lee |
|---|---|
| Hay un monitor externo | algún `IOMobileFramebufferShim` con `external = Yes` y `DisplayWidth` mayor que 0 |
| El cargador está enchufado | `AdapterDetails` de `AppleSmartBattery` con `Watts` mayor que 0, que sigue presente con el adaptador cortado y desaparece al desenchufar |

Si alguna señal no se puede leer, cuenta como falsa: ante la duda, no se mantiene despierta.

Con las dos condiciones:
- Antes de cortar, desactiva el reposo del sistema (`pmset -a disablesleep 1`); si no lo logra, no corta.
- Si el adaptador ya está cortado y la tapa abierta, desactiva el reposo tras dos lecturas seguidas (unos 4 s; en el log: `tapa: reposo desactivado`). Tiene que estar desactivado **antes** de cerrar la tapa: si se cierra con el reposo activo, macOS decide dormirla en ese mismo instante.
- Si la tapa se cerró antes de cumplirse las condiciones, la Mac se duerme y `tope` no la despierta. Esto incluye conectar el monitor o el cargador con la tapa ya cerrada. Como con el adaptador cortado para macOS funciona con batería, el teclado externo no la despierta: hay que abrir la tapa.
- Después de reconectar, restaura el reposo (`pmset -a disablesleep 0`).
- Con la tapa cerrada, antes de dormir no corta por tolerancia, para no dejarla dormida y cortada.

**Costo:** mientras corta con monitor y cargador, la Mac no se duerme por inactividad (la pantalla sí se apaga).

En cuanto deja de cumplirse alguna condición (se desconecta el monitor o se desenchufa el cargador), restaura el reposo de inmediato (`tapa: reposo restaurado`). Con la tapa cerrada, macOS no la duerme en ese momento: si se desconecta el monitor, se duerme enseguida; si solo se desenchufa el cargador, sigue despierta en el monitor, con batería, hasta que se desconecta el monitor o se duerme por inactividad, como cualquier Mac en uso de escritorio. Como con el adaptador cortado enchufar o desenchufar el cargador no genera aviso, mientras el modo está activado y el adaptador cortado el servicio revisa cada 2 s, además del ciclo de 60 s. Para comprobar el estado del reposo: `pmset -g | grep SleepDisabled`.

Durante una calibración el modo no desactiva el reposo: cerrar la tapa duerme la Mac y pausa la calibración.

## Desinstalar

```bash
sudo tope desinstalar
```

Para borrar también la configuración y los logs:

```bash
sudo rm -r "/Library/Application Support/tope" /Library/Logs/tope.log* /Library/Logs/tope.stderr.log
```

## Desarrollo

```bash
swift build
swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

Con solo las Command Line Tools, `swift test` necesita la ruta del plugin de macros de Swift Testing. La guía de trabajo está en [`CONTRIBUTING.md`](CONTRIBUTING.md).
