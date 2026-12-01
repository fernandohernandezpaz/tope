// Yes/no gate of the project: checks on the hardware that `CHIE` cuts off and reconnects.

/// Readings, one per second, to see the power source change.
private let attemptsPerTransition = 10

/// Cuts off the adapter, confirms the Mac switches to battery and reconnects it.
///
/// The criterion is the power source change ("Battery Power"), as the design
/// asks, not `chargerConnected`: with the adapter cut off, macOS may stop
/// seeing the charger.
///
/// - Parameters:
///   - chie: control of the adapter.
///   - battery: source of readings.
///   - hold: seconds the cut is held after confirming it, to test with the lid closed.
///   - wait: waits the given seconds (`Thread.sleep` in the binary).
///   - print: shows one line to the user (in Spanish).
/// - Returns: `true` if both changes were seen: to battery on cutting off and
///   to AC power on reconnecting.
/// - Important: Always ends with `CHIE = 00`, even if something fails, except
///   when it never touches `CHIE` because the Mac was already on battery.
public func runDiagnostic(
    chie: CHIEControl, battery: BatterySource, hold: Double,
    wait: (Double) -> Void, print: (String) -> Void
) -> Bool {
    do {
        let initial = try battery.read()
        print(describe(initial))
        print("CHIE: \(try chie.read() == .connected ? "conectado" : "cortado")")
        if initial.onBattery {
            print("Conecta el cargador y repite")
            return false
        }
    } catch {
        print("error: \(error)")
        return false
    }

    // From here on `CHIE` is touched: the defer guarantees the reconnection
    // whatever happens next.
    defer {
        do { try chie.set(.connected) } catch { print("error al reconectar: \(error)") }
    }

    /// Reads the battery once per second until it reports the requested source.
    func waitForSource(onBattery: Bool) throws -> Bool {
        for _ in 0..<attemptsPerTransition {
            wait(1)
            let reading = try battery.read()
            print(describe(reading))
            if reading.onBattery == onBattery { return true }
        }
        return false
    }

    do {
        print("Cortando el adaptador (CHIE = 08)…")
        try chie.set(.cutOff)
        let switchedToBattery = try waitForSource(onBattery: true)
        if hold > 0 {
            print("Manteniendo el corte \(Int(hold)) s…")
            wait(hold)
            print(describe(try battery.read()))
        }

        print("Reconectando el adaptador (CHIE = 00)…")
        try chie.set(.connected)
        let switchedBackToAC = try waitForSource(onBattery: false)
        return switchedToBattery && switchedBackToAC
    } catch {
        print("error: \(error)")
        return false
    }
}

/// Describes a reading in one line for the user, in Spanish.
func describe(_ reading: BatteryReading) -> String {
    let source = reading.onBattery ? "batería" : "corriente"
    let charger = reading.chargerConnected ? "sí" : "no"
    return "\(reading.percentage)%, fuente: \(source), cargador: \(charger)"
}
