import AppKit
import Combine
import EventKit
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Jetzt läuft (über den MediaRemote-Helfer)

struct MediaState {
    var bundle: String
    var title: String
    var artist: String
    var playing: Bool
    var duration: Double
    var elapsed: Double
    var timestamp: Date
    var rate: Double
    var artwork: NSImage?
    var accent: Color

    func position(at date: Date) -> Double {
        guard playing else { return min(elapsed, duration) }
        return min(duration, elapsed + date.timeIntervalSince(timestamp) * max(rate, 0.1))
    }

    var appIcon: NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

/// Liest über einen kleinen Helfer aus, was macOS unter "Jetzt läuft" führt, und steuert es.
/// Der Helfer läuft in /usr/bin/perl, weil macOS diese Daten nur Apple-Programmen gibt.
final class NowPlayingController: ObservableObject {
    static let podcastsID = "com.apple.podcasts"
    static let defaultAccent = Color(white: 0.9)

    /// Was gerade läuft, egal in welcher App
    @Published private(set) var current: MediaState?
    /// Letzte Folge aus der Podcasts-App
    @Published private(set) var podcast: MediaState?

    private var input: FileHandle?
    private var lineBuffer = Data()

    func start() { launch() }

    private func launch() {
        guard let res = Bundle.main.resourceURL else { return }
        let script = res.appendingPathComponent("nowplaying.pl")
        let dylib = res.appendingPathComponent("NowPlaying.dylib")
        guard FileManager.default.fileExists(atPath: dylib.path) else { return }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [script.path, dylib.path]
        let out = Pipe(), inp = Pipe()
        p.standardOutput = out
        p.standardInput = inp
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty else { return }
            self?.consume(data)
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.launch() }
        }
        if (try? p.run()) != nil { input = inp.fileHandleForWriting }
    }

    private func consume(_ data: Data) {
        lineBuffer.append(data)
        while let nl = lineBuffer.firstIndex(of: 0x0A) {
            let line = lineBuffer[lineBuffer.startIndex..<nl]
            lineBuffer.removeSubrange(lineBuffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            var image: NSImage?? = nil
            if let b64 = obj["artwork"] as? String {
                image = .some(b64.isEmpty ? nil : Data(base64Encoded: b64).flatMap { NSImage(data: $0) })
            }
            DispatchQueue.main.async { self.apply(obj, artwork: image) }
        }
    }

    private func apply(_ o: [String: Any], artwork newArt: NSImage??) {
        let bundle = o["bundle"] as? String ?? ""
        let title = o["title"] as? String ?? ""
        let r = (o["rate"] as? NSNumber)?.doubleValue ?? 1
        var s = MediaState(
            bundle: bundle, title: title,
            artist: o["artist"] as? String ?? "",
            playing: o["playing"] as? Bool ?? false,
            duration: (o["duration"] as? NSNumber)?.doubleValue ?? 0,
            elapsed: (o["elapsed"] as? NSNumber)?.doubleValue ?? 0,
            timestamp: Date(timeIntervalSince1970: (o["timestamp"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970),
            rate: r > 0 ? r : 1, artwork: nil, accent: Self.defaultAccent)

        if let newArt {
            s.artwork = newArt
            s.accent = newArt?.accentColor ?? Self.defaultAccent
        } else if let c = current, c.bundle == bundle, c.title == title {
            s.artwork = c.artwork
            s.accent = c.accent
        } else if bundle == Self.podcastsID, let p = podcast, p.title == title {
            s.artwork = p.artwork
            s.accent = p.accent
        }

        current = title.isEmpty ? nil : s

        if bundle == Self.podcastsID, !title.isEmpty {
            podcast = s
        } else if var p = podcast {
            if NSRunningApplication.runningApplications(withBundleIdentifier: Self.podcastsID).isEmpty {
                podcast = nil
            } else if p.playing {
                p.elapsed = p.position(at: Date())
                p.playing = false
                podcast = p
            }
        }
    }

    // MARK: Steuerung

    /// Podcast-Widget: steuert nur, wenn Podcasts gerade die aktive Wiedergabe ist
    func togglePodcast() {
        guard current?.bundle == Self.podcastsID else { open(Self.podcastsID); return }
        toggle()
    }

    func toggle() {
        guard var c = current else { return }
        c.elapsed = c.position(at: Date())
        c.timestamp = Date()
        c.playing.toggle()
        current = c
        if c.bundle == Self.podcastsID { podcast = c }
        send("toggle")
    }

    func next() { send("next") }
    func previous() { send("prev") }
    func skipForward() { send("skipf") }
    func skipBackward() { send("skipb") }

    func seek(to fraction: Double) {
        guard let c = current, c.duration > 0 else { return }
        send("seek \(max(0, min(1, fraction)) * c.duration)")
    }

    func open(_ bundle: String?) {
        let id = bundle ?? current?.bundle ?? "com.apple.Music"
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    private func send(_ command: String) {
        guard let data = (command + "\n").data(using: .utf8) else { return }
        try? input?.write(contentsOf: data)
    }
}

// MARK: - Batterie

final class BatteryMonitor: ObservableObject {
    @Published private(set) var level = 100
    @Published private(set) var charging = false
    @Published private(set) var pluggedIn = false
    @Published private(set) var hasBattery = false
    @Published private(set) var minutesLeft: Int?

    func refresh() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            hasBattery = true
            level = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
            charging = d[kIOPSIsChargingKey] as? Bool ?? false
            pluggedIn = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let key = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let m = d[key] as? Int ?? -1
            minutesLeft = m > 0 ? m : nil
        }
    }
}

// MARK: - Wattmeter (Daten aus der App WattMeter)

/// Dynamic Notch misst den Stromverbrauch nicht selbst, sondern zeigt die Werte der App WattMeter
/// (https://github.com/Loublitz911/WattMeter). WattMeter sendet jede Sekunde eine lokale System-Nachricht
/// und schreibt alle 30 Sekunden den Verlauf der letzten Stunde in eine Datei.
final class WattMeterClient: ObservableObject {
    struct Sample {
        let t: Date
        let system: Double   // Gesamtverbrauch (W)
        let battery: Double  // Akku: + lädt, − entlädt (W)
        let adapter: Bool    // Ladekabel angesteckt
    }

    static let bundleID = "io.github.loublitz911.wattmeter"
    static let notification = Notification.Name("io.github.loublitz911.wattmeter.live")
    static let downloadURL = URL(string: "https://github.com/Loublitz911/WattMeter/releases/latest")!
    static let window: TimeInterval = 60 * 60

    @Published private(set) var connected = false
    @Published private(set) var systemWatts: Double = 0
    @Published private(set) var batteryWatts: Double = 0
    @Published private(set) var adapterWatts: Double = 0
    @Published private(set) var adapterRating: Int?
    @Published private(set) var voltage: Double = 0
    @Published private(set) var onAdapter = false
    @Published private(set) var remainingWh: Double = 0
    @Published private(set) var temperature: Double?
    @Published private(set) var minutesLeft: Int?
    @Published private(set) var averageDischarge: Double?
    @Published private(set) var estimateCoverageMinutes = 0
    @Published private(set) var samples: [Sample] = []

    var available: Bool { connected }
    var valid: Bool { true }

    private var lastUpdate = Date.distantPast
    private var lastFileRead = Date.distantPast
    private var timer: Timer?

    private let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/WattMeter/live.json")

    init() {
        DistributedNotificationCenter.default().addObserver(forName: Self.notification, object: nil, queue: .main) { [weak self] note in
            guard let self, let info = note.userInfo as? [String: Any] else { return }
            self.apply(info)
            if Date().timeIntervalSince(self.lastFileRead) > 30 { self.readFile() }
        }
        readFile()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.checkConnection() }
    }

    var installed: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) != nil }

    func openWattMeter() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        } else {
            NSWorkspace.shared.open(Self.downloadURL)
        }
    }

    private func checkConnection() {
        let fresh = Date().timeIntervalSince(lastUpdate) < 5
        if fresh != connected { connected = fresh }
    }

    private func apply(_ d: [String: Any]) {
        func num(_ k: String) -> Double? { (d[k] as? NSNumber)?.doubleValue }
        systemWatts = num("systemW") ?? 0
        adapterWatts = num("inputW") ?? 0
        batteryWatts = num("batteryW") ?? 0
        voltage = num("batteryV") ?? 0
        onAdapter = d["plugged"] as? Bool ?? false
        adapterRating = (d["adapterW"] as? NSNumber)?.intValue
        remainingWh = num("remainingWh") ?? 0
        temperature = num("batteryTempC")
        minutesLeft = (d["runtimeMinutes"] as? NSNumber)?.intValue
        averageDischarge = num("runtimeAverageW")
        estimateCoverageMinutes = (d["runtimeBasisMinutes"] as? NSNumber)?.intValue ?? 0
        if let history = d["history"] as? [[Double]] {
            samples = history.compactMap { h in
                h.count >= 4 ? Sample(t: Date(timeIntervalSince1970: h[0]), system: h[1], battery: h[3], adapter: h[2] > 0.5) : nil
            }
        }
        let updated = num("updated").map { Date(timeIntervalSince1970: $0) } ?? Date()
        lastUpdate = max(lastUpdate, updated)
        checkConnection()
    }

    private func readFile() {
        lastFileRead = Date()
        guard let data = try? Data(contentsOf: fileURL),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let history = d["history"] as? [[Double]] {
            samples = history.compactMap { h in
                h.count >= 4 ? Sample(t: Date(timeIntervalSince1970: h[0]), system: h[1], battery: h[3], adapter: h[2] > 0.5) : nil
            }
        }
        // Aktuelle Werte aus der Datei nur übernehmen, wenn noch keine Live-Nachricht kam
        if lastUpdate == .distantPast {
            var copy = d
            copy.removeValue(forKey: "history")
            apply(copy)
        }
    }
}

// MARK: - Kalender

final class CalendarModel: ObservableObject {
    private let store = EKEventStore()
    @Published private(set) var status = EKEventStore.authorizationStatus(for: .event)
    @Published private(set) var events: [EKEvent] = []
    @Published private(set) var now = Date()

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    var hasAccess: Bool { status == .fullAccess }

    func refresh() {
        now = Date()
        status = EKEventStore.authorizationStatus(for: .event)
        guard hasAccess else { events = []; return }
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now))!
        events = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(2)
            .map { $0 }
    }

    func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    func openApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}

// MARK: - System

final class SystemMonitor: ObservableObject {
    @Published private(set) var cpu: Double = 0
    @Published private(set) var memoryUsed: Double = 0
    @Published private(set) var gpu: Double = 0
    let memoryTotal = Double(ProcessInfo.processInfo.physicalMemory)

    private var lastTicks: (used: UInt64, total: UInt64)?

    var memoryFraction: Double { memoryTotal > 0 ? memoryUsed / memoryTotal : 0 }

    func refresh() {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r1 = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        if r1 == KERN_SUCCESS {
            let t = load.cpu_ticks
            let used = UInt64(t.0) + UInt64(t.1) + UInt64(t.3) // user, system, nice
            let total = used + UInt64(t.2)                   // + idle
            if let last = lastTicks, total > last.total {
                cpu = Double(used - last.used) / Double(total - last.total)
            }
            lastTicks = (used, total)
        }

        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r2 = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount)
            }
        }
        if r2 == KERN_SUCCESS {
            let page = Double(vm_kernel_page_size)
            memoryUsed = (Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page
        }

        if let g = Self.gpuUtilization() { gpu = g }
    }

    /// GPU-Auslastung aus der IORegistry (Grafikeinheit von Apple Silicon)
    private static func gpuUtilization() -> Double? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var best: Double?
        var entry = IOIteratorNext(it)
        while entry != 0 {
            if let perf = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
               let v = (perf["Device Utilization %"] as? NSNumber)?.doubleValue {
                best = max(best ?? 0, v / 100)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(it)
        }
        return best
    }
}

// MARK: - Eigene Widgets (Terminal-Befehle)

final class CommandRunner: ObservableObject {
    @Published private(set) var output: [UUID: String] = [:]
    private var lastRun: [UUID: Date] = [:]
    private var running: Set<UUID> = []

    /// Führt fällige Befehle aus
    func refresh(_ items: [WidgetItem], force: Bool = false) {
        for item in items where item.kind == .command {
            if running.contains(item.id) { continue }
            if !force, let last = lastRun[item.id], Date().timeIntervalSince(last) < max(item.interval, 2) { continue }
            run(item)
        }
    }

    func run(_ item: WidgetItem) {
        let id = item.id
        let command = item.text
        running.insert(id)
        lastRun[id] = Date()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Self.execute(command)
            DispatchQueue.main.async {
                self?.running.remove(id)
                self?.output[id] = result
            }
        }
    }

    static func execute(_ command: String) -> String {
        guard !command.trimmingCharacters(in: .whitespaces).isEmpty else { return "Kein Befehl festgelegt" }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-lc", command]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return "Fehler: \(error.localizedDescription)" }
        let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: timeout)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        timeout.cancel()
        let text = String(decoding: data.prefix(2000), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "(keine Ausgabe)" : text
    }
}

// MARK: - Ablage

final class ShelfStore: ObservableObject {
    @Published private(set) var items: [URL] = []
    private let key = "shelfItems"

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        items = paths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ providers: [NSItemProvider]) {
        for p in providers where p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = p.loadObject(ofClass: URL.self) { [weak self] url, _ in
                guard let url else { return }
                DispatchQueue.main.async { self?.add(url) }
            }
        }
    }

    func add(_ url: URL) {
        guard !items.contains(url) else { return }
        items.append(url)
        save()
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        save()
    }

    func clear() {
        items.removeAll()
        save()
    }

    func airDrop() {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: items)
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.path), forKey: key)
    }
}
