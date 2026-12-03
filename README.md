# tope

Limitador de carga de batería para MacBook con Apple Silicon. Mantiene la batería entre un **piso** y un **tope** (75% y 80% por defecto) para reducir su desgaste cuando la Mac pasa mucho tiempo enchufada.

Si el sistema soporta el límite de carga nativo de Apple y el tope es de 80% o más, `tope` usa ese límite. Si no, corta y reconecta el adaptador de corriente con la clave `CHIE` del chip SMC: al llegar al tope lo corta (la Mac funciona con batería) y al bajar al piso lo reconecta.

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
- Que `battery` (actuallymentor) no esté instalado: los dos escribirían `CHIE` a la vez. `tope install` lo comprueba.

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

4. (Opcional, recomendado) Comprueba que tu Mac admite el corte del adaptador antes de instalar el daemon:

   ```bash
   sudo .build/release/tope diagnostico 5
   ```

5. Instala:

   ```bash
   sudo .build/release/tope install
   ```

   `install` copia el binario a `/usr/local/bin/tope`, lo firma ad hoc, crea la configuración (80/75) si no existe y carga el LaunchDaemon `io.github.fernandohernandezpaz.tope`. macOS avisará de un ítem en segundo plano nuevo. Si se desactiva en **Ajustes del Sistema → General → Ítems de inicio**, `tope` deja de correr.

6. Verifica que está funcionando:

   ```bash
   tope status
   ```

7. (Opcional) Cambia los límites, por ejemplo a tope 85 y piso 80:

   ```bash
   sudo tope set 85 80
   ```

### Actualizar

```bash
cd tope
git pull
swift build -c release
sudo .build/release/tope install
```

`install` reemplaza el binario y recarga el daemon. La configuración existente se conserva.

## Uso

| Comando | Qué hace |
|---|---|
| `tope status` | Muestra el porcentaje, la fuente de energía, `CHIE`, el método y los límites. No requiere sudo. |
| `sudo tope set <tope> [piso]` | Guarda los límites y reinicia el daemon. Tope de 50 a 100; piso de 20 a tope − 1; si se omite, tope − 5. |
| `sudo tope rescate` | Emergencia: deja el adaptador conectado (`CHIE = 00`). |
| `sudo tope diagnostico [segundos]` | Corta el adaptador, comprueba que la Mac pasa a batería y lo reconecta. Mantiene el corte los segundos pedidos (de 0 a 120). Se niega a correr con el daemon cargado. |
| `sudo tope uninstall` | Quita el daemon y el binario, y deja el adaptador conectado. Conserva la configuración y los logs. |
| `tope ayuda` | Lista los comandos. |

Archivos:
- Configuración: `/Library/Application Support/tope/config.json` (`{"piso":75,"tope":80}`).
- Log: `/Library/Logs/tope.log` (rota a `tope.log.1` al pasar de 1 MB). Los errores de launchd van a `/Library/Logs/tope.stderr.log`.

## Seguridad: la Mac nunca debe quedarse sin cargar

- Lo primero que hace el daemon al arrancar es escribir `CHIE = 00`. También lo escribe al detenerse (SIGTERM, SIGINT, SIGHUP) y al desinstalarse.
- Si el daemon muere de golpe (`kill -9`, un fallo), launchd lo relanza en unos 5 s, y al arrancar reconecta el adaptador.
- Si falla una lectura o una escritura en medio del ciclo, el daemon intenta dejar `CHIE = 00` y lo registra.
- Ante cualquier duda: `sudo tope rescate`.
- Si `CHIE` sobrevive a un reinicio: por medir (Tarea 8 del plan).

## Mientras la Mac duerme

Dormida, `tope` no corre: solo actúa en los despertares breves que hace macOS, que con corriente llegan como mucho cada ~17,5 minutos.

- Por debajo del tope carga también dormida, con una tolerancia de hasta **10 puntos** sobre el tope.
- Antes de dormir, si está cargando y el porcentaje ya está a 8 puntos o menos del tope (72% con tope 80), corta para no pasarse. El margen de 8 sale del registro de energía (unos 0,8–1 punto por minuto con el cargador de 100 W); el ritmo de carga dormida está por medir (Tarea 8 del plan).
- En un reposo de varios días con el adaptador cortado, la batería puede quedar unos puntos por debajo del piso. Se corrige en el siguiente despertar.

## Tapa cerrada con monitor externo

Con la tapa cerrada y un monitor externo, macOS duerme la Mac en cuanto `tope` corta el adaptador, porque cree que funciona con batería. Se comprobó en esta Mac el 2026-11-30. La regla para mantenerla despierta mientras está cortada se implementa en el Hito 5 del plan.

## Desinstalar

```bash
sudo tope uninstall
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
