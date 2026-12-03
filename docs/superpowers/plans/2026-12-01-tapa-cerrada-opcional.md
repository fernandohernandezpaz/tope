# Modo de tapa cerrada opcional: plan de implementación

> **Para agentes:** SUB-SKILL REQUERIDA: usar superpowers:subagent-driven-development (recomendada) o superpowers:executing-plans para ejecutar este plan tarea por tarea. Los pasos usan casillas (`- [ ]`).

**Objetivo:** que el modo de tapa cerrada del Hito 5 quede apagado por defecto y se active con `sudo tope tapa activar`; que, activado, funcione también si el adaptador ya estaba cortado al cerrar la tapa; y que `CHIE` se lea por su bit de corte.

**Arquitectura:** la corrección de `CHIE` va en `CHIEControl` (PR #4, rama `feat/daemon-e-instalacion`). El resto va en la rama del #6 (`feat/tapa-cerrada`). Una opción nueva de `Config` llega al `Controller` como `closedLidEnabled`. Con ella activa, el controlador desactiva el reposo ya con la tapa abierta mientras corta con monitor y cargador, y expone `fastPoll` para que el daemon ejecute el ciclo cada 2 s.

**Tecnología:** Swift 6, swift-testing, IOKit, `pmset`.

**Diseño:** `docs/superpowers/specs/2026-12-01-tapa-cerrada-opcional-design.md` (y `2026-11-24-tope-design.md` para lo que no cambia).

## Restricciones globales

- Identificadores, comentarios y pruebas en inglés; subcomandos, mensajes, log, commits y PRs en español (`CONTRIBUTING.md`).
- Cada commit compila y deja las pruebas en verde; prueba y código en el mismo commit. `git add` por nombre de archivo.
- Commits terminan con `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Sin `--amend`, `rebase` ni `push --force` en ramas publicadas.
- Pruebas: `swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing` (abreviado «el comando de pruebas»).
- Clave JSON nueva: `tapaCerrada`, `false` por defecto. Comando: `tope tapa activar|desactivar`, exige root.
- Revisión rápida: cada **2 s**. Entrar al modo sin estar cortando exige **2** lecturas seguidas; salir, 1.
- Push y cambios en GitHub, solo con autorización del usuario.

## Foco de revisión

1. Cargador desenchufado con 10% o menos y el reposo desactivado: el reposo se restaura igual (hoy el suelo duro sale antes). Prueba `hardFloorStillRestoresSleep` (Tarea 3).
2. Un `config.json` anterior, sin `tapaCerrada`: se lee con el modo apagado y sin problema. Prueba `loadWithoutClosedLidKeyDefaultsToFalse` (Tarea 4).
3. `tope set 85` después de `tope tapa activar`: el modo sigue activado. Prueba `updatingLimitsKeepsClosedLid` (Tarea 4).
4. Un daemon anterior murió con `SleepDisabled 1` y el modo ya está apagado: el arranque lo restaura. Prueba `startRestoresSleepWhenDisabled` (Tarea 3).
5. Calibración con el modo activado y la tapa abierta: no desactiva el reposo. Prueba `calibrationDoesNotDisableSleep` (Tarea 3).

---

### Tarea 1: leer `CHIE` por su bit de corte (#4)

**Archivos:**
- Modificar: `Sources/TopeCore/Adapter.swift` (`read()`, `set(_:)`, constante nueva)
- Modificar: `Tests/TopeCoreTests/Fakes.swift` (`FakeSMC`)
- Pruebas: `Tests/TopeCoreTests/AdapterTests.swift`

**Interfaces:**
- Produce: `CHIEControl.cutOffBit: UInt8 = 0x08`; `read()` → `.cutOff` si `byte & 0x08 != 0`; `set(_:)` compara solo ese bit y en `notApplied` informa el byte completo. `FakeSMC.extraReadBits: UInt8` (por defecto `0`), que se suma con OR al primer byte de cada lectura de `CHIE`.

- [ ] **Paso 1:** `git switch feat/daemon-e-instalacion`.
- [ ] **Paso 2: pruebas que fallan**

```swift
@Test func readUsesOnlyTheCutOffBit() throws {
    #expect(try CHIEControl(smc: FakeSMC(keys: ["CHIE": [0x10]])).read() == .connected)
    #expect(try CHIEControl(smc: FakeSMC(keys: ["CHIE": [0x18]])).read() == .cutOff)
}
@Test func setConnectedAcceptsExtraBits() throws {   // el SMC enciende 0x10 al enchufar
    let smc = FakeSMC(keys: ["CHIE": [0x08]]); smc.extraReadBits = 0x10
    try CHIEControl(smc: smc).set(.connected)
}
@Test func setCutOffWithoutCutBitThrows() {
    let smc = FakeSMC(keys: ["CHIE": [0x10]]); smc.ignoreWrites = true
    #expect(throws: CHIEControlError.notApplied(requested: .cutOff, read: [0x10])) {
        try CHIEControl(smc: smc).set(.cutOff)
    }
}
```

- [ ] **Paso 3:** correr el comando de pruebas. Esperado: las tres fallan (la primera y la segunda por el `0x10`).
- [ ] **Paso 4:** implementar. El comentario de `cutOffBit` cita la captura del 2026-12-01 (`08 → 18 → 08` unos 300 ms después de enchufar, sin escrituras).
- [ ] **Paso 5:** correr el comando de pruebas. Esperado: 52 pruebas, 0 fallas.
- [ ] **Paso 6: commit** `fix(chie): interpreta solo el bit de corte al leer y releer`, con los tres archivos.
- [ ] **Paso 7:** integrar hacia arriba: `git switch feat/calibracion && git merge feat/daemon-e-instalacion` (esperado: 62 pruebas, 0 fallas), y `git switch feat/tapa-cerrada && git merge feat/calibracion` (esperado: 70 pruebas, 0 fallas).

### Tarea 2: README del #5, tapa cerrada sin el modo

**Archivos:**
- Modificar: `README.md`, sección «Tapa cerrada con monitor externo» (rama `feat/calibracion`)

- [ ] **Paso 1:** `git switch feat/calibracion` y reescribir la sección con tres puntos:
  - con el adaptador cortado, cerrar la tapa duerme la Mac, haya monitor o no;
  - si todavía carga, con el monitor conectado macOS la deja despierta en el monitor hasta llegar al tope; entonces `tope` corta y se duerme;
  - mantenerla despierta con la tapa cerrada será un modo opcional (`tope tapa activar`, en el Hito 5).
- [ ] **Paso 2: commit** `docs(readme): explica qué pasa al cerrar la tapa sin el modo opcional`.
- [ ] **Paso 3:** `git switch feat/tapa-cerrada && git merge feat/calibracion`. El conflicto en esa sección se resuelve conservando la versión de `feat/tapa-cerrada`, que la Tarea 5 reescribe. Esperado: 70 pruebas, 0 fallas.

### Tarea 3: reglas del modo activado en el controlador

**Archivos:**
- Modificar: `Sources/TopeCore/ClosedLid.swift` (`Environment`)
- Modificar: `Sources/TopeCore/Controller.swift` (`init`, `runCycle`, propiedades nuevas)
- Pruebas: `Tests/TopeCoreTests/ClosedLidTests.swift`, `Tests/TopeCoreTests/ControllerTests.swift` (`ClosedLidRig` y pruebas de tapa)

**Interfaces:**
- Consume: `Environment(lidClosed:externalDisplay:physicalCharger:)`, `SleepControl`.
- Produce:
  - `Environment.keepAwake: Bool` (`externalDisplay && physicalCharger`); reemplaza a `closedLidMode`.
  - `Controller.init(..., closedLidEnabled: Bool = false, environment: ..., sleep: ...)`. Con `false`, `environment()` no se llama nunca.
  - `Controller.fastPoll: Bool` (`public private(set)`): `closedLidEnabled && (adaptador cortado tras el ciclo || reposo desactivado)`.
  - Logs nuevos: `tapa: reposo desactivado`. Se elimina `tapa cerrada: se reconecta`.

Reglas de `runCycle`, en orden (diseño, «Daemon con el modo activado»):
1. Si el modo está activo y `keepAwake` es falso con el reposo desactivado, restaurar (`tapa: reposo restaurado`). Va **antes** del suelo duro.
2. Suelo duro, como hoy.
3. Calibración, como hoy (sus reglas no desactivan el reposo).
4. Con `keepAwake`, al cortar se desactiva el reposo antes de escribir `08` (como hoy, ahora también con la tapa abierta).
5. Adaptador ya cortado, `keepAwake`, reposo activo, tapa **abierta** y al menos 2 lecturas seguidas con `keepAwake`: desactivar el reposo. Con la tapa **cerrada**, no hacer nada.
6. La regla de tolerancia antes de dormir se salta cuando `keepAwake`, como hoy en el modo.

- [ ] **Paso 1: pruebas que fallan.** `ClosedLidRig` gana `init(chie:percentage:enabled: Bool = true, calibration: CalibrationState? = nil)` y pasa `closedLidEnabled: enabled`. `closedLidModeRequiresAllThreeSignals` pasa a `keepAwakeRequiresDisplayAndCharger` (la tapa no cuenta). `enteringWithAdapterCutReconnectsFirst` se reemplaza por la primera de estas:

```swift
let open = Environment(lidClosed: false, externalDisplay: true, physicalCharger: true)

@Test func lidClosedWithAdapterCutLetsItSleep() {        // chie 0x08, 85%, tapa cerrada; dos tick()
    // events == []
}
@Test func cutWithLidOpenDisablesSleepFirst() {          // chie 0x00, 80%, open; tick()
    // events == ["disable", "CHIE=08"]
}
@Test func adapterCutWithLidOpenDisablesAfterTwoReads() { // chie 0x08, 85%, open
    // tick() → events == []; tick() → events == ["disable"]; infos contiene "tapa: reposo desactivado"
}
@Test func chargerGapResetsTheCount() {                  // chie 0x08, 85%, open
    // tick(); physicalCharger = false; tick(); physicalCharger = true; tick() → events == []
}
@Test func disabledModeNeverTouchesSleep() {             // enabled: false, chie 0x00, 80%
    // tick() → events == ["CHIE=08"]; el closure de environment no se llamó
}
@Test func fastPollOnlyWhileEnabledAndCut() {
    // enabled, chie 0x00, 78%: tick() → !fastPoll; percentage = 80, tick() → fastPoll
    // enabled: false, chie 0x00, 80%: tick() → !fastPoll
}
@Test func hardFloorStillRestoresSleep() {               // chie 0x00, 80%, open
    // tick() (disable, CHIE=08); percentage = 10, physicalCharger = false; tick()
    // → events.contains("restore") y keys["CHIE"] == [0x00]
}
@Test func startRestoresSleepWhenDisabled() {            // enabled: false
    // start() → Array(events.prefix(2)) == ["CHIE=00", "restore"]
}
@Test func calibrationDoesNotDisableSleep() {            // chie 0x08, 60%, open, calibration .discharge
    // dos tick() → !events.contains("disable")
}
```

  El rig registra cuántas veces se llamó al closure de `environment` (contador `environmentReads`) para `disabledModeNeverTouchesSleep`.
- [ ] **Paso 2:** correr el comando de pruebas. Esperado: fallan las nuevas y no compila hasta existir `closedLidEnabled`, `keepAwake` y `fastPoll`.
- [ ] **Paso 3:** implementar las reglas 1 a 6 y `fastPoll`. El contador de lecturas seguidas es un `private var keepAwakeReads: Int`, que vuelve a 0 con cualquier lectura sin `keepAwake`. Actualizar los comentarios de `Environment`, `Controller` y la cabecera de `ClosedLid.swift`.
- [ ] **Paso 4:** correr el comando de pruebas. Esperado: 78 pruebas, 0 fallas.
- [ ] **Paso 5: commit** `feat(tapa): desactiva el reposo antes de cerrar la tapa`.

### Tarea 4: opción en la configuración y comando `tapa`

**Archivos:**
- Modificar: `Sources/TopeCore/Config.swift`, `Sources/TopeCore/Commands.swift`, `Sources/tope/main.swift`
- Pruebas: `Tests/TopeCoreTests/ConfigTests.swift`, `Tests/TopeCoreTests/CommandsTests.swift`

**Interfaces:**
- Consume: `Controller.init(..., closedLidEnabled:)` (Tarea 3).
- Produce:
  - `Config.closedLid: Bool` (clave `tapaCerrada`, decodificada con `decodeIfPresent`, `false` si falta).
  - `Config.init(ceiling:floor:closedLid: Bool = false)` y `Config.make(ceiling:floor:closedLid: Bool = false)`. `load` conserva `closedLid` tras validar.
  - `Config.updatingLimits(ceiling: Int, floor: Int?) throws -> Config`, que valida como `make` y conserva `closedLid`.
  - `Command.closedLid(enabled: Bool)`, `requiresRoot == true`.

- [ ] **Paso 1: pruebas que fallan**

```swift
@Test func loadWithoutClosedLidKeyDefaultsToFalse()  // {"tope":80,"piso":75} → closedLid == false, problem == nil
@Test func loadKeepsClosedLid()                      // {"tope":80,"piso":75,"tapaCerrada":true} → closedLid == true
@Test func saveAndLoadKeepsClosedLid()               // Config(ceiling: 85, floor: 80, closedLid: true) ida y vuelta
@Test func updatingLimitsKeepsClosedLid()            // Config(80, 75, closedLid: true).updatingLimits(ceiling: 85, floor: nil) == Config(85, 80, closedLid: true)
@Test func parseClosedLid()                          // ["tapa","activar"] → .closedLid(enabled: true); ["tapa","desactivar"] → false;
                                                     // ["tapa"] y ["tapa","x"] lanzan .arguments("uso: tope tapa activar|desactivar")
```

  Agregar `.closedLid(enabled: true)` a `onlyStatusAndHelpRunWithoutRoot`.
- [ ] **Paso 2:** correr el comando de pruebas. Esperado: fallan por no compilar.
- [ ] **Paso 3:** implementar en `TopeCore`. Luego, en `main.swift`:
  - `saveLimits` usa `Config.load(from:).config.updatingLimits(...)`.
  - `saveClosedLid(_ enabled: Bool)`: carga la configuración, cambia `closedLid`, guarda, imprime `Tapa cerrada: activada` o `desactivada` y reinicia el daemon si está cargado.
  - `printStatus` agrega `Tapa cerrada: activada|desactivada`. `printHelp` agrega `sudo tope tapa activar|desactivar` con una línea: «mantiene la Mac despierta con la tapa cerrada y un monitor».
  - `runDaemon` pasa `closedLidEnabled: config.closedLid`.
- [ ] **Paso 4:** correr el comando de pruebas. Esperado: 83 pruebas, 0 fallas. `swift build` sin advertencias del paquete.
- [ ] **Paso 5: commits**
  1. `feat(config): agrega la opción tapaCerrada`: `Config.swift` y `ConfigTests.swift`, con `saveLimits` usando `updatingLimits`.
  2. `feat(tapa): agrega el comando tapa activar y desactivar`: `Commands.swift`, `CommandsTests.swift` y el resto de `main.swift`.

### Tarea 5: revisión cada 2 s, README y plan

**Archivos:**
- Modificar: `Sources/tope/main.swift` (`runDaemon`), `README.md`, `docs/superpowers/plans/2026-11-30-tope.md` (Tarea 11)

**Interfaces:**
- Consume: `Controller.fastPoll` (Tarea 3), `Config.closedLid` (Tarea 4).

- [ ] **Paso 1:** en `runDaemon`, solo si `config.closedLid`, crear un segundo `DispatchSourceTimer` en la cola principal cada 2 s, cuyo manejador ejecuta `tick()` solo si `fastPoll`. El comentario explica que ni desenchufar ni enchufar el cargador generan aviso con el adaptador cortado (captura del 2026-12-01). Corregir el comentario «Reacting at once matters…», que hoy afirma lo contrario. No lleva prueba unitaria: es cableado; se prueba en la Tarea 6.
- [ ] **Paso 2:** README: reescribir «Tapa cerrada con monitor externo»:
  - apagado por defecto y qué pasa al cerrar la tapa (como en la Tarea 2);
  - `sudo tope tapa activar|desactivar`;
  - activado: condiciones (monitor y cargador), reposo desactivado ya con la tapa abierta, sin reposo por inactividad mientras corta, revisión cada 2 s, y que si la tapa se cerró antes de cumplirse las condiciones la Mac se duerme;
  - agregar `tapa` a la tabla de uso y `tapaCerrada` a «Archivos».
- [ ] **Paso 3:** en la Tarea 11 del plan original, una línea que remita a este plan.
- [ ] **Paso 4:** correr el comando de pruebas y `swift build -c release`. Esperado: 83 pruebas, 0 fallas; compila.
- [ ] **Paso 5: commits**
  1. `feat(daemon): revisa cada 2 s mientras corta con el modo de tapa`: `main.swift`.
  2. `docs(readme): documenta el modo de tapa cerrada opcional`.
  3. `docs(plan): remite la Tarea 11 al plan del modo opcional`.

### Tarea 6: prueba en hardware y PRs (con el usuario)

- [ ] **Paso 1:** `swift build -c release && sudo .build/release/tope install` (el usuario). Esperado: `tope status` muestra `Tapa cerrada: desactivada`.
- [ ] **Paso 2: modo apagado.** Con el adaptador cortado, monitor y cargador, `pmset -g | grep SleepDisabled` da `0` durante un minuto, y cerrar la tapa duerme la Mac (`pmset -g log`: «Clamshell Sleep»). El log de `tope` no tiene líneas `tapa:`.
- [ ] **Paso 3: modo activado.** `sudo tope tapa activar`. Con la tapa abierta y el adaptador cortado, en unos 4 s el log muestra `tapa: reposo desactivado` y `SleepDisabled 1`. Cerrar la tapa: el monitor sigue encendido.
- [ ] **Paso 4:** con la tapa cerrada, desenchufar. Esperado: `tapa: reposo restaurado` en ≤ 3 s y `SleepDisabled 0`. La Mac sigue despierta en el monitor (ver el hecho 5 del diseño, corregido el 2026-12-02); al desconectar el monitor se duerme («Clamshell Sleep» en `pmset -g log`).
- [ ] **Paso 5:** volver a enchufar con la tapa cerrada (sin acciones del daemon) y abrir la tapa. Esperado: en unos 4 s, `tapa: reposo desactivado` otra vez. Desconectar el monitor: `tapa: reposo restaurado`.
- [ ] **Paso 6:** en los enchufes de los pasos 4 y 5, el log no tiene `notApplied`.
- [ ] **Paso 7:** `sudo tope tapa desactivar`. Esperado: `SleepDisabled 0` y `Tapa cerrada: desactivada`. Quedan `CHIE` en manos del ciclo normal y `SleepDisabled 0`.
- [ ] **Paso 8: PRs**, con autorización del usuario para el push:
  - **#4:** decisión nueva (bit `0x10`, con la captura), 52 pruebas.
  - **#5:** README y 62 pruebas.
  - **#6:** resumen y cambios reescritos para el modo opcional, decisiones (caso A, fallo D, parpadeo, con la evidencia), resultados de la Tarea 11 y de esta tarea, y 83 pruebas.
  
  Push de las tres ramas en orden.
