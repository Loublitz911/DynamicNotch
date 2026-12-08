import AppKit
import CoreBluetooth
import IOBluetooth
import IOKit

// MARK: - Batterien: iPhone, AirPods, Maus, Tastatur …

struct DeviceBattery: Identifiable, Equatable {
    enum Kind: Int { case phone = 0, buds, budsCase, accessory }
    let id: String
    let name: String
    let symbol: String
    let level: Int
    var charging = false
    /// Zeitpunkt des letzten Messwerts, wenn das Gerät gerade nicht erreichbar ist
    var lastSeen: Date?
    let kind: Kind
}

/// Sammelt Akkustände aus mehreren Quellen:
/// - verbundene Bluetooth-Kopfhörer (IOBluetooth)
/// - AirPods in der Nähe über ihr Funksignal (Bluetooth LE, z. B. beim Öffnen des Case)
/// - iPhone/iPad per Kabel oder WLAN-Synchronisation (MobileDevice, wie Finder)
/// - Magic Mouse, Keyboard, Trackpad (IORegistry)
/// Der letzte bekannte Stand bleibt gespeichert und wird gedimmt angezeigt.
final class DeviceBatteryMonitor: NSObject, ObservableObject, CBCentralManagerDelegate {
    @Published private(set) var devices: [DeviceBattery] = []

    private struct Stored: Codable {
        var name: String, symbol: String, level: Int, charging: Bool, date: Date, kind: Int
    }

    private var known: [String: Stored] = [:]
    private let storeKey = "deviceBatteries"
    private var central: CBCentralManager?
    private var scanStop: DispatchWorkItem?
    private let phones = PhoneBatteryReader()

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: storeKey),
           let saved = try? JSONDecoder().decode([String: Stored].self, from: data) {
            known = saved
        }
        phones.onUpdate = { [weak self] id, name, level, charging, isPad in
            DispatchQueue.main.async {
                self?.remember(id: id, name: name, symbol: isPad ? "ipad" : "iphone", level: level,
                               charging: charging, kind: .phone)
                self?.publish()
            }
        }
    }

    /// Wird beim Öffnen des Notch und regelmäßig aufgerufen
    func refresh() {
        phones.start()
        phones.refresh()
        readBluetoothAudio()   // läuft im Hintergrund
        readHID()
        scanNearbyAirPods()
        publish()
    }

    // MARK: Liste

    private func remember(id: String, name: String, symbol: String, level: Int, charging: Bool, kind: DeviceBattery.Kind) {
        known[id] = Stored(name: name, symbol: symbol, level: level, charging: charging, date: Date(), kind: kind.rawValue)
        if let data = try? JSONEncoder().encode(known) { UserDefaults.standard.set(data, forKey: storeKey) }
    }

    private func publish() {
        let now = Date()
        // Messwerte älter als 3 Minuten gelten als "zuletzt gesehen"; älter als 3 Tage fallen weg
        let list = known.compactMap { id, s -> DeviceBattery? in
            let age = now.timeIntervalSince(s.date)
            guard age < 3 * 24 * 3600 else { return nil }
            return DeviceBattery(id: id, name: s.name, symbol: s.symbol, level: s.level, charging: s.charging,
                                 lastSeen: age > 180 ? s.date : nil, kind: DeviceBattery.Kind(rawValue: s.kind) ?? .accessory)
        }
        .sorted { a, b in
            if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
            if (a.lastSeen == nil) != (b.lastSeen == nil) { return a.lastSeen == nil }
            return a.name < b.name
        }
        // Case direkt hinter die zugehörigen AirPods
        var ordered: [DeviceBattery] = []
        for d in list where d.kind != .budsCase {
            ordered.append(d)
            if d.kind == .buds, let c = list.first(where: { $0.id == d.id + "-case" }) { ordered.append(c) }
        }
        ordered += list.filter { $0.kind == .budsCase && !ordered.contains($0) }
        if ordered != devices { devices = ordered }
    }

    // MARK: Verbundene Kopfhörer

    private let bluetoothQueue = DispatchQueue(label: "notch.bluetooth")
    private var bluetoothBusy = false

    /// IOBluetooth blockiert beim ersten Aufruf bis zu 20 Sekunden – deshalb nie auf dem Hauptthread
    private func readBluetoothAudio() {
        guard !bluetoothBusy else { return }
        bluetoothBusy = true
        bluetoothQueue.async { [weak self] in
            typealias Reading = (id: String, name: String, symbol: String, level: Int, kind: DeviceBattery.Kind)
            var readings: [Reading] = []
            let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
            let names = paired.compactMap(\.name)
            for d in paired where d.isConnected() {
                func value(_ key: String) -> Int? {
                    guard d.responds(to: NSSelectorFromString(key)),
                          let n = d.value(forKey: key) as? NSNumber, n.intValue > 0, n.intValue <= 100 else { return nil }
                    return n.intValue
                }
                let name = d.name ?? "Bluetooth-Gerät"
                let id = Self.key(name)
                let buds = [value("batteryPercentLeft"), value("batteryPercentRight")].compactMap { $0 }
                if !buds.isEmpty {
                    readings.append((id, name, Self.symbol(for: name), buds.min()!, .buds))
                    if let c = value("batteryPercentCase") {
                        readings.append((id + "-case", "\(name) – Case", Self.caseSymbol(for: name), c, .budsCase))
                    }
                } else if let single = value("batteryPercentSingle") ?? value("batteryPercentCombined") {
                    readings.append((id, name, Self.symbol(for: name), single, .buds))
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.bluetoothBusy = false
                self.pairedNames = names
                self.pairedNamesDate = Date()
                for r in readings {
                    self.remember(id: r.id, name: r.name, symbol: r.symbol, level: r.level, charging: false, kind: r.kind)
                }
                self.publish()
            }
        }
    }

    // MARK: AirPods in der Nähe (Funksignal)

    private func scanNearbyAirPods() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
            return // startet in centralManagerDidUpdateState
        }
        startScan()
    }

    private func startScan() {
        guard let central, central.state == .poweredOn, !central.isScanning else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        scanStop?.cancel()
        let stop = DispatchWorkItem { [weak self] in self?.central?.stopScan() }
        scanStop = stop
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: stop)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { startScan() }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        // Nur Geräte ganz in der Nähe, damit fremde AirPods nicht auftauchen
        guard RSSI.intValue > -62, RSSI.intValue < 0,
              let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              data.count >= 11 else { return }
        let b = [UInt8](data)
        // Apple (0x004C), Nachrichtentyp 0x07 = AirPods-Statusmeldung
        guard b[0] == 0x4C, b[1] == 0x00, b[2] == 0x07, b[3] >= 0x19 else { return }
        let model = UInt16(b[5]) << 8 | UInt16(b[6])
        let status = b[7]
        let pods = b[8], flags = b[9]
        let flipped = status & 0x20 == 0
        var left = Int(flipped ? pods & 0x0F : pods >> 4)
        var right = Int(flipped ? pods >> 4 : pods & 0x0F)
        let caseLevel = Int(flags & 0x0F)
        left = left <= 10 ? left * 10 : -1
        right = right <= 10 ? right * 10 : -1
        let budLevels = [left, right].filter { $0 >= 0 }

        let family = Self.family(model: model)
        guard let name = pairedName(for: family) else { return }  // nur eigene, gekoppelte AirPods
        let id = Self.key(name)
        let charging = flags & 0x30 != 0
        if let level = budLevels.min(), level > 0 {
            remember(id: id, name: name, symbol: Self.symbol(for: name), level: level, charging: charging, kind: .buds)
        }
        if caseLevel <= 10, caseLevel > 0 {
            remember(id: id + "-case", name: "\(name) – Case", symbol: Self.caseSymbol(for: name),
                     level: caseLevel * 10, charging: flags & 0x40 != 0, kind: .budsCase)
        }
        publish()
    }

    private static func family(model: UInt16) -> String {
        switch model {
        case 0x0E20, 0x1420, 0x2420, 0x2720: return "airpods pro"
        case 0x0A20, 0x1F20: return "airpods max"
        default: return "airpods"
        }
    }

    /// Name der gekoppelten AirPods dieser Bauart (z. B. "AirPods Pro von …")
    private var pairedNames: [String] = []
    private var pairedNamesDate = Date.distantPast

    /// Namen kommen aus dem Hintergrund-Abruf in readBluetoothAudio()
    private func pairedName(for family: String) -> String? {
        let names = pairedNames
        func matches(_ n: String) -> Bool {
            let l = n.lowercased()
            switch family {
            case "airpods pro": return l.contains("airpods pro")
            case "airpods max": return l.contains("airpods max")
            default: return l.contains("airpods") && !l.contains("pro") && !l.contains("max")
            }
        }
        return names.first(where: matches)
    }

    // MARK: Maus, Tastatur, Trackpad

    private func readHID() {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        var e = IOIteratorNext(it)
        while e != 0 {
            func prop(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(e, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            if let level = (prop("BatteryPercent") as? NSNumber)?.intValue, level > 0 {
                let name = prop("Product") as? String ?? "Gerät"
                remember(id: Self.key(name), name: name, symbol: Self.symbol(for: name), level: level,
                         charging: false, kind: .accessory)
            }
            IOObjectRelease(e)
            e = IOIteratorNext(it)
        }
    }

    // MARK: Symbole

    private static func key(_ name: String) -> String { name.lowercased() }
    private static func available(_ s: String) -> Bool { NSImage(systemSymbolName: s, accessibilityDescription: nil) != nil }

    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        let candidates: [String]
        if n.contains("airpods max") { candidates = ["airpodsmax", "headphones"] }
        else if n.contains("airpods pro") { candidates = ["airpods.pro", "airpodspro", "airpods"] }
        else if n.contains("airpods") { candidates = ["airpods.gen3", "airpods"] }
        else if n.contains("beats") { candidates = ["beats.headphones", "headphones"] }
        else if n.contains("mouse") || n.contains("maus") { candidates = ["magicmouse.fill", "computermouse.fill"] }
        else if n.contains("trackpad") { candidates = ["rectangle.and.hand.point.up.left.fill", "hand.point.up.left.fill"] }
        else if n.contains("keyboard") || n.contains("tastatur") { candidates = ["keyboard.fill"] }
        else { candidates = ["headphones"] }
        return candidates.first(where: available) ?? "battery.100percent"
    }

    static func caseSymbol(for name: String) -> String {
        let candidates = name.lowercased().contains("pro")
            ? ["airpods.pro.chargingcase.wireless.fill", "airpodspro.chargingcase.wireless.fill", "airpods.chargingcase.fill"]
            : ["airpods.chargingcase.fill", "airpods.chargingcase.wireless.fill"]
        return candidates.first(where: available) ?? "case.fill"
    }
}

// MARK: - iPhone / iPad (MobileDevice, wie Finder)

/// Liest den Akkustand von iPhone/iPad, die per Kabel verbunden sind oder in Finder
/// „Dieses iPhone anzeigen, wenn WLAN verbunden ist“ eingeschaltet haben.
final class PhoneBatteryReader {
    var onUpdate: ((_ id: String, _ name: String, _ level: Int, _ charging: Bool, _ isPad: Bool) -> Void)?

    private typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    private typealias Subscribe = @convention(c) (Callback, UInt32, UInt32, UnsafeMutableRawPointer?, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
    private typealias SubscribeOpts = @convention(c) (Callback, UInt32, UInt32, UnsafeMutableRawPointer?, UnsafeMutablePointer<UnsafeMutableRawPointer?>, CFDictionary) -> Int32
    private typealias DevFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    private typealias CopyID = @convention(c) (UnsafeMutableRawPointer) -> Unmanaged<CFString>?
    private typealias CopyValue = @convention(c) (UnsafeMutableRawPointer, CFString?, CFString) -> Unmanaged<CFTypeRef>?

    private static weak var shared: PhoneBatteryReader?
    private static var devices: [UnsafeMutableRawPointer] = []
    private static let lock = NSLock()

    private var started = false
    private var lastRead = Date.distantPast
    private let queue = DispatchQueue(label: "notch.mobiledevice")
    private var fns: (connect: DevFn, validate: DevFn, start: DevFn, stop: DevFn, disconnect: DevFn,
                      retain: DevFn, copyID: CopyID, copyValue: CopyValue)?

    func start() {
        guard !started else { return }
        started = true
        Self.shared = self
        guard let h = dlopen("/System/Library/PrivateFrameworks/MobileDevice.framework/MobileDevice", RTLD_NOW) else { return }
        func f<T>(_ n: String, _ t: T.Type) -> T? { dlsym(h, n).map { unsafeBitCast($0, to: t) } }
        guard let connect = f("AMDeviceConnect", DevFn.self), let validate = f("AMDeviceValidatePairing", DevFn.self),
              let startS = f("AMDeviceStartSession", DevFn.self), let stopS = f("AMDeviceStopSession", DevFn.self),
              let disc = f("AMDeviceDisconnect", DevFn.self), let retain = f("AMDeviceRetain", DevFn.self),
              let copyID = f("AMDeviceCopyDeviceIdentifier", CopyID.self), let copyValue = f("AMDeviceCopyValue", CopyValue.self)
        else { return }
        fns = (connect, validate, startS, stopS, disc, retain, copyID, copyValue)

        let callback: Callback = { info, _ in
            guard let info else { return }
            let device = info.load(as: UnsafeMutableRawPointer.self)
            let message = info.load(fromByteOffset: MemoryLayout<UnsafeMutableRawPointer>.size, as: UInt32.self)
            guard let reader = PhoneBatteryReader.shared, let fns = reader.fns else { return }
            PhoneBatteryReader.lock.lock()
            if message == 1 {
                _ = fns.retain(device)
                PhoneBatteryReader.devices.append(device)
            } else if message == 2 {
                PhoneBatteryReader.devices.removeAll { $0 == device }
            }
            PhoneBatteryReader.lock.unlock()
            if message == 1 { reader.read(device) }
        }
        var note: UnsafeMutableRawPointer?
        let options = ["NotificationOptionSearchForPairedDevices": true] as CFDictionary
        if let subOpts = f("AMDeviceNotificationSubscribeWithOptions", SubscribeOpts.self) {
            _ = subOpts(callback, 0, 0, nil, &note, options)
        } else if let sub = f("AMDeviceNotificationSubscribe", Subscribe.self) {
            _ = sub(callback, 0, 0, nil, &note)
        }
    }

    /// Höchstens einmal pro Minute alle bekannten Geräte abfragen
    func refresh() {
        guard Date().timeIntervalSince(lastRead) > 60 else { return }
        lastRead = Date()
        Self.lock.lock()
        let list = Self.devices
        Self.lock.unlock()
        list.forEach(read)
    }

    private func read(_ device: UnsafeMutableRawPointer) {
        guard let fns else { return }
        queue.async { [weak self] in
            guard fns.connect(device) == 0 else { return }
            defer { _ = fns.disconnect(device) }
            guard fns.validate(device) == 0, fns.start(device) == 0 else { return }
            defer { _ = fns.stop(device) }
            func value(_ domain: String?, _ key: String) -> Any? {
                fns.copyValue(device, domain as CFString?, key as CFString)?.takeRetainedValue()
            }
            let battery = "com.apple.mobile.battery"
            guard let level = (value(battery, "BatteryCurrentCapacity") as? NSNumber)?.intValue else { return }
            let charging = (value(battery, "BatteryIsCharging") as? Bool) ?? false
            let name = value(nil, "DeviceName") as? String ?? "iPhone"
            let isPad = (value(nil, "DeviceClass") as? String) == "iPad"
            let id = fns.copyID(device)?.takeRetainedValue() as String? ?? name
            self?.onUpdate?(id, name, level, charging, isPad)
        }
    }
}
