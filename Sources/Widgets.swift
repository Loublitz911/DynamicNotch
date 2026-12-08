import AppKit
import SwiftUI

// MARK: - Widget-Katalog

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case podcast, nowPlaying, weather, calendar, clock, battery, batteries, power, system, notes, apps, command

    var id: String { rawValue }

    var name: String {
        switch self {
        case .podcast: return "Podcast"
        case .nowPlaying: return "Jetzt läuft"
        case .weather: return "Wetter"
        case .calendar: return "Kalender"
        case .clock: return "Uhr"
        case .battery: return "Batterie"
        case .batteries: return "Batterien"
        case .power: return "Wattmeter"
        case .system: return "System"
        case .notes: return "Notiz"
        case .apps: return "Apps"
        case .command: return "Eigenes Widget"
        }
    }

    var icon: String {
        switch self {
        case .podcast: return "mic.fill"
        case .nowPlaying: return "play.circle.fill"
        case .weather: return "cloud.sun.fill"
        case .calendar: return "calendar"
        case .clock: return "clock.fill"
        case .battery: return "battery.75percent"
        case .batteries: return "airpods"
        case .power: return "bolt.fill"
        case .system: return "cpu"
        case .notes: return "note.text"
        case .apps: return "square.grid.2x2.fill"
        case .command: return "terminal.fill"
        }
    }

    var color: Color {
        switch self {
        case .podcast: return Color(red: 0.72, green: 0.38, blue: 0.98)
        case .nowPlaying: return Color(red: 0.98, green: 0.24, blue: 0.35)
        case .weather: return Color(red: 0.25, green: 0.55, blue: 0.95)
        case .calendar: return Color(red: 1, green: 0.27, blue: 0.23)
        case .clock: return Color(white: 0.55)
        case .battery: return Color(red: 0.2, green: 0.8, blue: 0.35)
        case .batteries: return Color(red: 0.25, green: 0.78, blue: 0.4)
        case .power: return Color(red: 1, green: 0.72, blue: 0.1)
        case .system: return Color(red: 0.3, green: 0.75, blue: 0.85)
        case .notes: return Color(red: 1, green: 0.8, blue: 0.2)
        case .apps: return Color(red: 0.35, green: 0.45, blue: 0.95)
        case .command: return Color(red: 0.45, green: 0.45, blue: 0.5)
        }
    }

    var summary: String {
        switch self {
        case .podcast: return "Steuert die Folge in der Podcasts-App."
        case .nowPlaying: return "Alles, was gerade läuft: Musik, Spotify, YouTube …"
        case .weather: return "Temperatur und Vorhersage für deinen Ort."
        case .calendar: return "Datum, Woche und nächste Termine."
        case .clock: return "Große Uhrzeit mit Datum."
        case .battery: return "Akkustand und Restlaufzeit."
        case .batteries: return "Akkus von iPhone, AirPods, Maus und Mac – wie Apples Widget."
        case .power: return "Verbrauch, Laden und Restzeit aus der App WattMeter."
        case .system: return "Auslastung von Prozessor, Grafik und Arbeitsspeicher."
        case .notes: return "Ein Text, den du selbst schreibst."
        case .apps: return "Deine Lieblings-Apps zum Starten."
        case .command: return "Zeigt die Ausgabe eines Terminal-Befehls."
        }
    }

    var defaultSize: WidgetSize {
        switch self {
        case .podcast, .nowPlaying, .weather, .calendar: return .medium
        default: return .small
        }
    }
}

enum WidgetSize: String, Codable, CaseIterable {
    case small, medium

    var width: CGFloat { self == .small ? 128 : 266 }
    var label: String { self == .small ? "Klein" : "Mittel" }
}

struct WidgetItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: WidgetKind
    var size: WidgetSize
    /// Notiz: Überschrift · Eigenes Widget: Name
    var title = ""
    /// Notiz: Text · Eigenes Widget: Befehl
    var text = ""
    /// Apps: Pfade zu .app-Bundles
    var apps: [String] = []
    /// Eigenes Widget: Aktualisierung in Sekunden
    var interval: Double = 60
    /// Batterien: MacBook anzeigen (nil = ja)
    var showMac: Bool?

    init(kind: WidgetKind) {
        self.kind = kind
        self.size = kind.defaultSize
        switch kind {
        case .notes:
            title = "Notiz"
            text = "Hier steht dein Text. Ändern kannst du ihn unter „Notch anpassen“."
        case .command:
            title = "Festplatte"
            text = "df -h / | awk 'NR==2 {print $4 \" frei von \" $2}'"
            interval = 300
        case .apps:
            apps = ["/System/Applications/Mail.app", "/Applications/Safari.app",
                    "/System/Applications/Notes.app", "/System/Applications/Messages.app"]
                .filter { FileManager.default.fileExists(atPath: $0) }
        default: break
        }
    }
}

// MARK: - Speicher

/// Die Auswahl liegt als JSON in ~/Library/Application Support/DynamicNotch/widgets.json
final class WidgetStore: ObservableObject {
    @Published var items: [WidgetItem] { didSet { save() } }
    @Published var selection: UUID?

    static let maxBodyWidth: CGFloat = 860
    static let gap: CGFloat = 10
    static let padding: CGFloat = 36

    let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("DynamicNotch", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("widgets.json")
    }()

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([WidgetItem].self, from: data) {
            items = saved
        } else {
            items = [WidgetItem(kind: .podcast), WidgetItem(kind: .weather)]
        }
    }

    func reloadFromDisk() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([WidgetItem].self, from: data), saved != items {
            items = saved
        }
    }

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(items) { try? data.write(to: fileURL, options: .atomic) }
    }

    func add(_ kind: WidgetKind) {
        let item = WidgetItem(kind: kind)
        items.append(item)
        selection = item.id
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        if selection == id { selection = items.first?.id }
    }

    func move(from: IndexSet, to: Int) { items.move(fromOffsets: from, toOffset: to) }

    func binding(for id: UUID) -> Binding<WidgetItem>? {
        guard items.contains(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { self.items.first { $0.id == id } ?? WidgetItem(kind: .clock) },
            set: { new in
                if let i = self.items.firstIndex(where: { $0.id == id }) { self.items[i] = new }
            })
    }

    /// Breite aller Widgets nebeneinander
    var contentWidth: CGFloat {
        guard !items.isEmpty else { return 0 }
        return items.map(\.size.width).reduce(0, +) + CGFloat(items.count - 1) * Self.gap
    }

    /// Breite des geöffneten Notch: passt sich den Widgets an
    func bodyWidth(notchWidth: CGFloat) -> CGFloat {
        let minimum = max(notchWidth + 300, 500)
        return min(Self.maxBodyWidth, max(minimum, contentWidth + Self.padding))
    }

    var hasPodcast: Bool { items.contains { $0.kind == .podcast } }
    var hasNowPlaying: Bool { items.contains { $0.kind == .nowPlaying } }
    func has(_ kind: WidgetKind) -> Bool { items.contains { $0.kind == kind } }
}
