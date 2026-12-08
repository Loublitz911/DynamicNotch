import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Fenster "Notch anpassen"

final class EditorWindowController {
    private let window: NSWindow
    private let state = EditorState()
    private var timer: Timer?
    private let tick: () -> Void

    /// `wrap` gibt der Ansicht alle Datenquellen mit, damit die Vorschau echte Inhalte zeigt.
    /// `tick` frischt Live-Werte (System, Batterie …) auf, solange das Fenster offen ist.
    init(store: WidgetStore, weather: WeatherModel,
         wrap: (EditorView) -> AnyView, tick: @escaping () -> Void) {
        self.tick = tick
        let view = wrap(EditorView(state: state))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Notch anpassen"
        window.contentViewController = NSHostingController(rootView: view)
        window.setContentSize(NSSize(width: 920, height: 720))
        window.minSize = NSSize(width: 760, height: 600)
        window.isReleasedWhenClosed = false
        window.center()
        if store.selection == nil { store.selection = store.items.first?.id }
        state.cityText = weather.manualCity?.name ?? ""
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            self?.timer?.invalidate()
            self?.timer = nil
        }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        tick()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
    }
}

/// Zustand der Eingabefelder (statt @State, das die Command Line Tools nicht übersetzen können)
final class EditorState: ObservableObject {
    @Published var cityText = ""
    @Published var cityMessage = ""
}

struct EditorView: View {
    @EnvironmentObject var store: WidgetStore
    @ObservedObject var state: EditorState

    var body: some View {
        VStack(spacing: 0) {
            NotchPreview()
            Divider()
            editorBody
        }
        .frame(minWidth: 760, minHeight: 600)
    }

    private var editorBody: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 240)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let id = store.selection, let binding = store.binding(for: id) {
                        ItemEditor(item: binding, state: state)
                    }
                    Gallery()
                    fileInfo
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Im Notch")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)
            List(selection: $store.selection) {
                ForEach(store.items) { item in
                    HStack(spacing: 10) {
                        WidgetIcon(kind: item.kind, size: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.kind == .command || item.kind == .notes
                                 ? (item.title.isEmpty ? item.kind.name : item.title) : item.kind.name)
                                .lineLimit(1)
                            Text(item.size.label).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(item.id)
                }
                .onMove { store.move(from: $0, to: $1) }
            }
            .listStyle(.sidebar)
            Divider()
            HStack(spacing: 8) {
                Menu {
                    ForEach(WidgetKind.allCases) { kind in
                        Button(kind.name) { withAnimation { store.add(kind) } }
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Widget hinzufügen")
                Button {
                    if let id = store.selection { withAnimation { store.remove(id) } }
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(.borderless)
                .disabled(store.selection == nil)
                .help("Ausgewähltes Widget entfernen")
                Spacer()
                Text("Zum Sortieren ziehen")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var fileInfo: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Für Fortgeschrittene").font(.system(size: 13, weight: .semibold))
            Text("Die Auswahl wird als Textdatei gespeichert. Du kannst sie auch direkt bearbeiten und danach neu laden.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            HStack {
                Button("Datei im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL]) }
                Button("Datei neu laden") { store.reloadFromDisk() }
            }
            .controlSize(.small)
        }
    }
}

struct WidgetIcon: View {
    let kind: WidgetKind
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(LinearGradient(colors: [kind.color, kind.color.opacity(0.75)], startPoint: .top, endPoint: .bottom))
            Image(systemName: kind.icon)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Einstellungen eines Widgets

struct ItemEditor: View {
    @EnvironmentObject var store: WidgetStore
    @EnvironmentObject var weather: WeatherModel
    @EnvironmentObject var runner: CommandRunner
    @EnvironmentObject var calendar: CalendarModel
    @Binding var item: WidgetItem
    @ObservedObject var state: EditorState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                WidgetIcon(kind: item.kind, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.kind.name).font(.system(size: 18, weight: .semibold))
                    Text(item.kind.summary).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(role: .destructive) {
                    withAnimation { store.remove(item.id) }
                } label: {
                    Label("Entfernen", systemImage: "trash")
                }
            }

            Picker("Größe", selection: $item.size) {
                ForEach(WidgetSize.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 260)

            specific
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08)))
    }

    @ViewBuilder private var specific: some View {
        switch item.kind {
        case .notes:
            field("Überschrift") { TextField("Notiz", text: $item.title).textFieldStyle(.roundedBorder) }
            field("Text") {
                TextEditor(text: $item.text)
                    .font(.system(size: 13))
                    .frame(height: 90)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
            }

        case .command:
            field("Name") { TextField("z. B. Festplatte", text: $item.title).textFieldStyle(.roundedBorder) }
            field("Befehl (Terminal)") {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("echo Hallo", text: $item.text, axis: .vertical)
                        .font(.system(size: 12, design: .monospaced))
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                    HStack {
                        Menu("Beispiele") {
                            example("Freier Speicher", "Festplatte", "df -h / | awk 'NR==2 {print $4 \" frei von \" $2}'")
                            example("Lokale IP-Adresse", "IP-Adresse", "ipconfig getifaddr en0 || echo offline")
                            example("Laufzeit seit Neustart", "Laufzeit", "uptime | sed -E 's/.*up ([^,]*),.*/\\1/'")
                            example("Heutiges Datum", "Heute", "date '+%A, %d. %B'")
                            example("Countdown bis Silvester", "Silvester",
                                    "echo $(( ( $(date -j -f '%Y-%m-%d' \"$(date +%Y)-12-31\" +%s) - $(date +%s) ) / 86400 )) Tage")
                        }
                        .fixedSize()
                        Button("Jetzt ausführen") { runner.run(item) }
                    }
                    .controlSize(.small)
                }
            }
            field("Aktualisieren") {
                Picker("", selection: $item.interval) {
                    Text("alle 10 Sekunden").tag(10.0)
                    Text("alle 30 Sekunden").tag(30.0)
                    Text("jede Minute").tag(60.0)
                    Text("alle 5 Minuten").tag(300.0)
                    Text("alle 15 Minuten").tag(900.0)
                    Text("stündlich").tag(3600.0)
                }
                .labelsHidden()
                .frame(width: 200)
            }
            field("Ausgabe") {
                Text(runner.output[item.id] ?? "Noch nicht ausgeführt")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
            }

        case .apps:
            field("Apps") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(item.apps.enumerated()), id: \.offset) { i, path in
                        HStack(spacing: 8) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 22, height: 22)
                            Text(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
                            Spacer()
                            Button { item.apps.remove(at: i) } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button("App hinzufügen …") { addApps() }
                        .controlSize(.small)
                    Text(item.size == .small ? "Klein zeigt bis zu 4 Apps." : "Mittel zeigt bis zu 8 Apps.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: 360, alignment: .leading)
            }

        case .weather:
            field("Ort") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        TextField("Leer lassen = dein Standort", text: $state.cityText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 240)
                            .onSubmit { applyCity() }
                        Button("Übernehmen") { applyCity() }
                    }
                    if !state.cityMessage.isEmpty {
                        Text(state.cityMessage).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
            }

        case .batteries:
            Toggle("MacBook anzeigen", isOn: Binding(get: { item.showMac ?? true }, set: { item.showMac = $0 }))
            field("iPhone und iPad") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Verbinde dein iPhone einmal per Kabel, wähle es in der Finder-Seitenleiste aus und schalte „Dieses iPhone anzeigen, wenn WLAN verbunden ist“ ein. Danach erscheint sein Akku auch ohne Kabel, solange beide im selben WLAN sind.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Finder öffnen") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
                    }
                    .controlSize(.small)
                }
            }
            note("AirPods erscheinen, solange sie verbunden sind oder ihr Case in der Nähe geöffnet wird. Danach siehst du gedimmt den letzten Stand.")

        case .calendar:
            if !calendar.hasAccess {
                Button("Kalenderzugriff erlauben") { calendar.requestAccess() }
            } else {
                note("Zeigt deine nächsten Termine aus allen Kalendern.")
            }

        default:
            note("Für dieses Widget gibt es keine weiteren Einstellungen.")
        }
    }

    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            content()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
    }

    private func example(_ label: String, _ title: String, _ command: String) -> some View {
        Button(label) {
            item.title = title
            item.text = command
            var copy = item
            copy.text = command
            runner.run(copy)
        }
    }

    private func applyCity() {
        state.cityMessage = "Suche …"
        weather.setCity(state.cityText) { ok in
            if ok {
                state.cityMessage = state.cityText.trimmingCharacters(in: .whitespaces).isEmpty
                    ? "Verwendet deinen Standort." : "Ort übernommen."
            } else {
                state.cityMessage = "Ort nicht gefunden."
            }
        }
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Hinzufügen"
        if panel.runModal() == .OK {
            for url in panel.urls where !item.apps.contains(url.path) { item.apps.append(url.path) }
        }
    }
}

// MARK: - Katalog

struct Gallery: View {
    @EnvironmentObject var store: WidgetStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Widgets hinzufügen").font(.system(size: 15, weight: .semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(WidgetKind.allCases) { kind in
                    Button { withAnimation { store.add(kind) } } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                WidgetIcon(kind: kind, size: 30)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(kind.name).font(.system(size: 13, weight: .semibold))
                            Text(kind.summary)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(2, reservesSpace: true)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08)))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Vorschau

/// Zeigt den geöffneten Notch so, wie er gleich auf dem Bildschirm aussieht – mit echten Inhalten.
/// Ein Klick auf ein Widget wählt es zum Bearbeiten aus.
struct NotchPreview: View {
    @EnvironmentObject var store: WidgetStore
    @EnvironmentObject var model: NotchModel

    var body: some View {
        let notch = model.notchSize
        let bodyWidth = store.bodyWidth(notchWidth: notch.width)
        let flare: CGFloat = 14
        let shapeWidth = bodyWidth + 2 * flare
        let shapeHeight = notch.height + NotchModel.contentHeight

        GeometryReader { geo in
            let scale = min(1, (geo.size.width - 40) / shapeWidth, (geo.size.height - 34) / shapeHeight)
            ZStack(alignment: .top) {
                // angedeuteter Schreibtisch mit Menüleiste
                LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.36), Color(red: 0.36, green: 0.27, blue: 0.5)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(Color.black.opacity(0.35)).frame(height: notch.height * scale)

                ZStack(alignment: .top) {
                    NotchShape(topRadius: flare, bottomRadius: 32).fill(Color.black)
                    VStack(spacing: 0) {
                        header(notch: notch)
                            .frame(height: notch.height)
                        widgets
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.horizontal, 18)
                            .padding(.top, 8)
                            .padding(.bottom, 18)
                    }
                    .padding(.horizontal, flare)
                    .foregroundStyle(.white)
                    .environment(\.colorScheme, .dark)
                }
                .frame(width: shapeWidth, height: shapeHeight)
                .clipShape(NotchShape(topRadius: flare, bottomRadius: 32))
                .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
                .scaleEffect(scale, anchor: .top)
                .animation(.spring(response: 0.42, dampingFraction: 0.82), value: bodyWidth)

                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "eye.fill")
                        Text("Vorschau · Klick auf ein Widget, um es zu bearbeiten")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.black.opacity(0.3)))
                    .padding(.bottom, 8)
                }
            }
        }
        .frame(height: 262)
        .clipped()
    }

    private func header(notch: CGSize) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "house.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .frame(width: 34, height: 22)
                .background(Capsule().fill(Color.white.opacity(0.16)))
            Image(systemName: "tray.full.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 34, height: 22)
            Spacer(minLength: notch.width + 16)
            Image(systemName: "gearshape.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 26, height: 22)
        }
        .padding(.horizontal, 18)
        .padding(.top, 2)
        .overlay {
            // Kamera im echten Notch
            Circle().fill(Color(white: 0.12)).frame(width: 7, height: 7)
                .overlay(Circle().fill(Color(red: 0.15, green: 0.2, blue: 0.35)).frame(width: 3, height: 3))
        }
    }

    @ViewBuilder private var widgets: some View {
        if store.items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "square.grid.2x2").font(.system(size: 24, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                Text("Noch keine Widgets – füge unten welche hinzu").font(.system(size: 13, weight: .semibold))
            }
        } else {
            HStack(spacing: WidgetStore.gap) {
                ForEach(store.items) { item in
                    let selected = store.selection == item.id
                    WidgetHost(item: item)
                        .allowsHitTesting(false)
                        .focusEffectDisabled()
                        .focusable(false)
                        .frame(width: item.size.width)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Color.accentColor, lineWidth: selected ? 3 : 0)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color.white.opacity(0.001))
                                .onTapGesture { store.selection = item.id }
                        )
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.82), value: store.items)
            .animation(.easeOut(duration: 0.15), value: store.selection)
        }
    }
}
