import EventKit
import SwiftUI

// MARK: - Start-Reiter: alle gewählten Widgets nebeneinander

struct HomeView: View {
    @EnvironmentObject var store: WidgetStore
    @EnvironmentObject var model: NotchModel

    var body: some View {
        if store.items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                Text("Noch keine Widgets")
                    .font(.system(size: 13, weight: .semibold))
                Button("Notch anpassen …") { model.showEditor() }
                    .buttonStyle(PillButtonStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let row = HStack(spacing: WidgetStore.gap) {
                ForEach(store.items) { item in
                    WidgetHost(item: item)
                        .frame(width: item.size.width)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            if store.contentWidth + WidgetStore.padding > WidgetStore.maxBodyWidth {
                ScrollView(.horizontal, showsIndicators: false) { row }
            } else {
                row
            }
        }
    }
}

struct WidgetHost: View {
    let item: WidgetItem
    @EnvironmentObject var media: NowPlayingController

    var body: some View {
        switch item.kind {
        case .podcast: MediaWidget(state: media.podcast, podcastMode: true, size: item.size)
        case .nowPlaying: MediaWidget(state: media.current, podcastMode: false, size: item.size)
        case .weather: WeatherWidget(size: item.size)
        case .calendar: CalendarWidget(size: item.size)
        case .clock: ClockWidget(size: item.size)
        case .battery: BatteryWidget(size: item.size)
        case .batteries: BatteriesWidget(item: item)
        case .power: PowerWidget(size: item.size)
        case .system: SystemWidget(size: item.size)
        case .notes: NotesWidget(item: item)
        case .apps: AppsWidget(item: item)
        case .command: CommandWidget(item: item)
        }
    }
}

struct Card<Content: View>: View {
    var background: [Color] = [Color.white.opacity(0.07), Color.white.opacity(0.07)]
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: background, startPoint: .top, endPoint: .bottom))
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Podcast / Jetzt läuft

struct MediaWidget: View {
    @EnvironmentObject var media: NowPlayingController
    let state: MediaState?
    let podcastMode: Bool
    let size: WidgetSize

    private var isActive: Bool {
        guard let state else { return false }
        return media.current?.bundle == state.bundle && media.current?.title == state.title
    }

    var body: some View {
        Card {
            if let state {
                if size == .medium { medium(state) } else { small(state) }
            } else {
                empty
            }
        }
    }

    private func medium(_ s: MediaState) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 11) {
                ArtworkView(state: s, size: 50, corner: 11, badge: true, podcastMode: podcastMode)
                    .onTapGesture { media.open(s.bundle) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    Text(s.artist).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 0)
                MusicBars(color: s.accent, playing: s.playing).frame(width: 16, height: 14)
            }
            ProgressRow(state: s, seekable: isActive)
            controls(s, iconSize: 16, playSize: 22, spacing: 30)
                .frame(maxWidth: .infinity)
        }
    }

    private func small(_ s: MediaState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                ArtworkView(state: s, size: 44, corner: 10, badge: false, podcastMode: podcastMode)
                    .onTapGesture { media.open(s.bundle) }
                Spacer(minLength: 0)
                MusicBars(color: s.accent, playing: s.playing).frame(width: 14, height: 12)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(s.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(s.artist).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 0)
            controls(s, iconSize: 12, playSize: 17, spacing: 4)
                .frame(maxWidth: .infinity)
        }
    }

    private func controls(_ s: MediaState, iconSize: CGFloat, playSize: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            controlButton(podcastMode ? "gobackward.15" : "backward.fill", iconSize) {
                guard isActive else { return }
                podcastMode ? media.skipBackward() : media.previous()
            }
            controlButton(s.playing ? "pause.fill" : "play.fill", playSize) {
                podcastMode ? media.togglePodcast() : media.toggle()
            }
            controlButton(podcastMode ? "goforward.30" : "forward.fill", iconSize) {
                guard isActive else { return }
                podcastMode ? media.skipForward() : media.next()
            }
        }
    }

    private func controlButton(_ icon: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 18, height: size + 10)
        }
        .buttonStyle(HoverButtonStyle())
    }

    private var empty: some View {
        let title = podcastMode ? "Kein Podcast" : "Nichts läuft"
        let button = podcastMode ? "Podcasts öffnen" : "Musik öffnen"
        let open = { media.open(podcastMode ? NowPlayingController.podcastsID : "com.apple.Music") }
        return Group {
            if size == .medium {
                HStack(spacing: 12) {
                    PlaceholderArtwork(podcastMode: podcastMode, size: 50)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(.system(size: 13, weight: .semibold))
                        Text(podcastMode ? "Starte eine Folge in Podcasts, um sie hier zu steuern."
                                         : "Starte Musik, Spotify oder ein Video, um es hier zu steuern.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                            .fixedSize(horizontal: false, vertical: true)
                        Button(button, action: open).buttonStyle(PillButtonStyle())
                    }
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    PlaceholderArtwork(podcastMode: podcastMode, size: 40)
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 0)
                    Button("Öffnen", action: open).buttonStyle(PillButtonStyle())
                }
            }
        }
    }
}

struct PlaceholderArtwork: View {
    let podcastMode: Bool
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(LinearGradient(colors: podcastMode
                    ? [Color(red: 0.78, green: 0.42, blue: 1), Color(red: 0.55, green: 0.2, blue: 0.85)]
                    : [Color(red: 1, green: 0.38, blue: 0.45), Color(red: 0.9, green: 0.15, blue: 0.3)],
                    startPoint: .top, endPoint: .bottom))
            Image(systemName: podcastMode ? "mic.fill" : "music.note")
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

struct ProgressRow: View {
    @EnvironmentObject var media: NowPlayingController
    let state: MediaState
    let seekable: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let pos = state.position(at: ctx.date)
            let dur = max(state.duration, 1)
            HStack(spacing: 8) {
                Text(format(pos))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(Color.white.opacity(0.85))
                            .frame(width: geo.size.width * min(1, pos / dur))
                    }
                    .frame(height: 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { p in
                        if seekable { media.seek(to: p.x / max(geo.size.width, 1)) }
                    }
                }
                .frame(height: 12)
                Text("-" + format(max(0, state.duration - pos)))
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func format(_ t: Double) -> String {
        let s = Int(t.rounded(.down))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct ArtworkView: View {
    let state: MediaState?
    var size: CGFloat
    var corner: CGFloat
    var badge: Bool
    var podcastMode: Bool

    var body: some View {
        ZStack {
            if let art = state?.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            } else {
                PlaceholderArtwork(podcastMode: podcastMode, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if badge, let icon = state?.appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: size * 0.42, height: size * 0.42)
                    .offset(x: size * 0.12, y: size * 0.12)
            }
        }
        .scaleEffect(state?.playing == true || !badge ? 1 : 0.92)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: state?.playing)
    }
}

/// Animierte Pegelbalken wie bei der Dynamic Island
struct MusicBars: View {
    var color: Color
    var playing: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                HStack(alignment: .center, spacing: geo.size.width * 0.12) {
                    ForEach(0..<4) { i in
                        let phase = Double(i) * 1.3
                        let v = playing ? 0.3 + 0.7 * abs(sin(t * (2.6 + Double(i) * 0.7) + phase)) : 0.18
                        Capsule().fill(color).frame(height: max(2, geo.size.height * v))
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Wetter

struct WeatherWidget: View {
    @EnvironmentObject var weather: WeatherModel
    let size: WidgetSize

    var body: some View {
        let colors = weather.status == .ready
            ? WeatherCode.gradient(weather.code, day: weather.isDay)
            : [Color.white.opacity(0.08), Color.white.opacity(0.06)]
        Card(background: colors) {
            switch weather.status {
            case .ready: size == .medium ? AnyView(medium) : AnyView(small)
            case .loading: ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .needsLocation:
                hint("location.fill", "Wetter braucht deinen ungefähren Standort.", "Standort verwenden") { weather.requestLocation() }
            case .denied:
                hint("location.slash.fill", "Standort ist aus. Lege unter „Notch anpassen“ einen Ort fest.", "Einstellungen") { weather.openLocationSettings() }
            case .noLocation:
                hint("location.slash", "Dein Standort wurde nicht gefunden. Lege unter „Notch anpassen“ einen Ort fest.", "Erneut") { weather.refresh(force: true) }
            case .failed:
                hint("wifi.exclamationmark", "Der Wetterdienst antwortet nicht.", "Erneut") { weather.refresh(force: true) }
            }
        }
    }

    private var placeLabel: some View {
        HStack(spacing: 3) {
            Text(weather.place).lineLimit(1)
            if weather.manualCity == nil {
                Image(systemName: weather.approximate ? "location" : "location.fill").font(.system(size: 8))
            }
        }
        .font(.system(size: 12, weight: .semibold))
    }

    private var symbol: some View {
        Image(systemName: WeatherCode.symbol(weather.code, day: weather.isDay))
            .symbolRenderingMode(.multicolor)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            placeLabel
            Text("\(weather.temp)°").font(.system(size: 34, weight: .light)).monospacedDigit()
            Spacer(minLength: 0)
            symbol.font(.system(size: 15))
            Text(WeatherCode.text(weather.code)).font(.system(size: 11, weight: .medium)).lineLimit(1)
            Text("H:\(weather.high)°  T:\(weather.low)°").font(.system(size: 11, weight: .medium)).monospacedDigit()
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    placeLabel
                    Text("\(weather.temp)°").font(.system(size: 32, weight: .light)).monospacedDigit()
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    symbol.font(.system(size: 17))
                    Text(WeatherCode.text(weather.code)).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Text("H:\(weather.high)°  T:\(weather.low)°").font(.system(size: 11, weight: .medium)).monospacedDigit()
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                ForEach(Array(weather.hours.enumerated()), id: \.element.id) { i, h in
                    VStack(spacing: 3) {
                        Text(i == 0 ? "Jetzt" : "\(Calendar.current.component(.hour, from: h.id))")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                        Image(systemName: WeatherCode.symbol(h.code, day: h.isDay))
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 13))
                            .frame(height: 16)
                        Text("\(h.temp)°").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func hint(_ icon: String, _ text: String, _ button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.7))
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
            Button(button, action: action).buttonStyle(PillButtonStyle())
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }
}

// MARK: - Kalender

private let calendarRed = Color(red: 1, green: 0.27, blue: 0.23)
private let german = Locale(identifier: "de_DE")

struct CalendarWidget: View {
    @EnvironmentObject var cal: CalendarModel
    let size: WidgetSize

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: size == .medium ? 8 : 2) {
                if size == .medium {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(cal.now.formatted(.dateTime.weekday(.wide).locale(german)).uppercased())
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(calendarRed)
                        Text(cal.now.formatted(.dateTime.day().month(.wide).locale(german)))
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                    }
                    WeekStrip(today: cal.now)
                } else {
                    Text(cal.now.formatted(.dateTime.weekday(.wide).locale(german)).uppercased())
                        .font(.system(size: 10.5, weight: .bold)).foregroundStyle(calendarRed)
                    Text(cal.now.formatted(.dateTime.day().locale(german)).replacingOccurrences(of: ".", with: ""))
                        .font(.system(size: 34, weight: .regular)).monospacedDigit()
                }
                events
            }
            .contentShape(Rectangle())
            .onTapGesture { cal.openApp() }
        }
    }

    @ViewBuilder private var events: some View {
        if cal.hasAccess {
            if cal.events.isEmpty {
                Text("Keine weiteren Termine").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(cal.events.prefix(size == .medium ? 2 : 1), id: \.calendarItemIdentifier) { ev in
                        EventRow(event: ev, now: cal.now)
                    }
                }
            }
        } else if cal.status == .notDetermined {
            Spacer(minLength: 0)
            Button(size == .medium ? "Termine zeigen" : "Erlauben") { cal.requestAccess() }.buttonStyle(PillButtonStyle())
        } else {
            Text("Kalenderzugriff in den Systemeinstellungen erlauben")
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct WeekStrip: View {
    var today: Date

    var body: some View {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let start = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        let letters = ["M", "D", "M", "D", "F", "S", "S"]
        return HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                let isToday = cal.isDate(d, inSameDayAs: today)
                VStack(spacing: 3) {
                    Text(letters[i]).font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(i >= 5 ? 0.3 : 0.45))
                    Text("\(cal.component(.day, from: d))")
                        .font(.system(size: 11, weight: isToday ? .bold : .medium).monospacedDigit())
                        .foregroundStyle(isToday ? .white : .white.opacity(i >= 5 ? 0.5 : 0.8))
                        .frame(width: 21, height: 21)
                        .background { if isToday { Circle().fill(calendarRed) } }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct EventRow: View {
    let event: EKEvent
    let now: Date

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(nsColor: event.calendar?.color ?? .systemBlue))
                .frame(width: 3, height: 24)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title ?? "Termin").font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                Text(timeText).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
            }
        }
    }

    private var timeText: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        if event.startDate <= now { return "Jetzt · bis \(f.string(from: event.endDate))" }
        let range = "\(f.string(from: event.startDate))–\(f.string(from: event.endDate))"
        return Calendar.current.isDateInToday(event.startDate) ? range : "Morgen, \(range)"
    }
}

// MARK: - Uhr

struct ClockWidget: View {
    let size: WidgetSize

    var body: some View {
        Card {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let d = ctx.date
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.formatted(.dateTime.weekday(.wide).locale(german)))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(german)))
                            .font(.system(size: size == .medium ? 50 : 36, weight: .light, design: .rounded))
                            .monospacedDigit()
                        if size == .medium {
                            Text(d.formatted(.dateTime.second(.twoDigits)))
                                .font(.system(size: 20, weight: .light, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    Text(d.formatted(.dateTime.day().month(.wide).year().locale(german)))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    if size == .medium {
                        Text("Kalenderwoche \(Calendar(identifier: .iso8601).component(.weekOfYear, from: d))")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                }
            }
        }
    }
}

// MARK: - Batterie

struct Ring: View {
    var value: Double
    var color: Color
    var lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(1, value)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: value)
        }
    }
}

struct BatteryWidget: View {
    @EnvironmentObject var battery: BatteryMonitor
    let size: WidgetSize

    private var color: Color {
        battery.charging || battery.pluggedIn ? .green : (battery.level <= 20 ? .red : .green)
    }

    private var status: String {
        if !battery.hasBattery { return "Kein Akku" }
        if battery.charging {
            if let m = battery.minutesLeft { return "Voll in \(m / 60):\(String(format: "%02d", m % 60))" }
            return "Wird geladen"
        }
        if battery.pluggedIn { return "Am Netzteil" }
        if let m = battery.minutesLeft { return "Noch \(m / 60):\(String(format: "%02d", m % 60)) Std." }
        return "Akku"
    }

    var body: some View {
        Card {
            let ring = ZStack {
                Ring(value: Double(battery.level) / 100, color: color, lineWidth: 7)
                Image(systemName: battery.charging || battery.pluggedIn ? "bolt.fill" : "laptopcomputer")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(color)
            }
            if size == .medium {
                HStack(spacing: 16) {
                    ring.frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("MacBook").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                        Text("\(battery.level) %").font(.system(size: 30, weight: .light)).monospacedDigit()
                        Text(status).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    ring.frame(width: 60, height: 60)
                    Text("\(battery.level) %").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    Text(status).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Wattmeter

private let powerYellow = Color(red: 1, green: 0.78, blue: 0.2)

private func watts(_ w: Double, decimals: Int = 1) -> String {
    String(format: "%.\(decimals)f", w).replacingOccurrences(of: ".", with: ",")
}

struct PowerWidget: View {
    @EnvironmentObject var power: WattMeterClient
    let size: WidgetSize

    private let systemColor = Color(red: 1, green: 0.78, blue: 0.2)
    private let batteryColor = Color(red: 0.3, green: 0.85, blue: 0.45)
    private let adapterColor = Color(red: 0.4, green: 0.6, blue: 1)

    /// Skala für Ringe und Balken: Netzteil-Nennleistung, mindestens 60 W
    private var scale: Double {
        max(Double(power.adapterRating ?? 0), 60, (power.samples.map(\.system).max() ?? 0) * 1.2)
    }

    private var batteryLabel: String {
        if power.batteryWatts > 0.3 { return "Akku lädt" }
        if power.batteryWatts < -0.3 { return "Akku entlädt" }
        return "Akku"
    }

    var body: some View {
        Card {
            if !power.connected {
                notConnected
            } else if !power.onAdapter {
                batteryView
            } else if size == .medium {
                HStack(spacing: 8) {
                    gauge("W", power.systemWatts, systemColor, detail: "Verbrauch")
                    gauge("W", abs(power.batteryWatts), batteryColor, detail: batteryLabel)
                    gauge("W", power.adapterWatts, adapterColor,
                          detail: power.adapterRating.map { "Netzteil \($0) W" } ?? "Netzteil")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Wattmeter").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 0)
                    bar("SYSTEM", power.systemWatts, systemColor)
                    bar(power.batteryWatts > 0.3 ? "AKKU +" : "AKKU", abs(power.batteryWatts), batteryColor)
                    bar("NETZTEIL", power.adapterWatts, adapterColor)
                }
            }
        }
    }

    // MARK: WattMeter läuft nicht

    private var notConnected: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(systemColor)
            Text(power.installed ? "WattMeter ist nicht geöffnet" : "Braucht die App WattMeter")
                .font(.system(size: 12, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            if size == .medium {
                Text("Das Wattmeter zeigt die Messwerte der kostenlosen App WattMeter.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(power.installed ? "Starten" : "Laden") { power.openWattMeter() }
                .buttonStyle(PillButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Akkubetrieb: große Zahl mit Verlaufskurve

    private var remainingText: String {
        if let m = power.minutesLeft { return "Noch ca. \(m / 60):\(String(format: "%02d", m % 60)) Std." }
        if !power.valid { return "Messung läuft …" }
        return "Schätzung nach 1 Min."
    }

    private var averageText: String {
        guard let avg = power.averageDischarge else { return "Ø 10 Min: –" }
        let mins = max(1, min(10, power.estimateCoverageMinutes))
        return "Ø \(mins) Min: \(watts(avg)) W"
    }

    @ViewBuilder private var batteryView: some View {
        if size == .medium {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 0) {
                        usageLabel
                        reading(size: 32)
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(remainingText)
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .lineLimit(1)
                        detail("chart.line.downtrend.xyaxis", averageText)
                        detail("battery.50percent", "\(watts(power.remainingWh)) Wh übrig")
                    }
                }
                Sparkline(samples: power.samples, color: systemColor)
                HStack {
                    Text("–60 Min")
                    Spacer()
                    Text("–30 Min")
                    Spacer()
                    Text("Jetzt")
                }
                .font(.system(size: 8.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.35))
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                usageLabel
                reading(size: 28)
                Text(remainingText)
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 5)
                Sparkline(samples: power.samples, color: systemColor)
            }
        }
    }

    private var usageLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(systemColor)
            Text("Verbrauch")
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white.opacity(0.6))
    }

    private func reading(size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(watts(power.systemWatts))
                .font(.system(size: size, weight: .light))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: power.systemWatts)
            Text("W").font(.system(size: size * 0.5, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
    }

    private func detail(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1)
            Image(systemName: icon).frame(width: 12)
        }
        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.65))
    }

    // MARK: Am Ladekabel: Ringe und Balken wie das System-Widget

    private func gauge(_ unit: String, _ w: Double, _ c: Color, detail: String) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Ring(value: w / scale, color: c, lineWidth: 7)
                VStack(spacing: 0) {
                    Text(watts(w)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    Text(unit).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(width: 64, height: 64)
            Text(detail).font(.system(size: 10)).minimumScaleFactor(0.8)
                .foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
    }

    private func bar(_ label: String, _ w: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                Spacer()
                Text("\(watts(w)) W").font(.system(size: 11, weight: .semibold)).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(c.opacity(0.22))
                    Capsule().fill(c).frame(width: g.size.width * max(0.02, min(1, w / scale)))
                        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: w)
                }
            }
            .frame(height: 6)
        }
    }
}

/// Verlaufskurve des Verbrauchs über die letzten 60 Minuten (Zeitachse: rechts = jetzt)
struct Sparkline: View {
    let samples: [WattMeterClient.Sample]
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            GeometryReader { geo in
                let now = ctx.date
                let top = max(samples.map(\.system).max() ?? 1, 5) * 1.15
                let pts = samples.map { s -> CGPoint in
                    let age = now.timeIntervalSince(s.t)
                    let x = geo.size.width * CGFloat(1 - age / WattMeterClient.window)
                    return CGPoint(x: max(0, x), y: geo.size.height * (1 - CGFloat(s.system / top)))
                }
                ZStack {
                    // Hilfslinien bei –30 und –60 Minuten
                    Path { p in
                        for f in [0.0, 0.5] {
                            p.move(to: CGPoint(x: geo.size.width * f, y: 0))
                            p.addLine(to: CGPoint(x: geo.size.width * f, y: geo.size.height))
                        }
                    }
                    .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

                    if pts.count > 1 {
                        Path { p in
                            p.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                            pts.forEach { p.addLine(to: $0) }
                            p.addLine(to: CGPoint(x: pts.last!.x, y: geo.size.height))
                            p.closeSubpath()
                        }
                        .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                        Path { p in
                            p.move(to: pts[0])
                            pts.dropFirst().forEach { p.addLine(to: $0) }
                        }
                        .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    }
                    if let last = pts.last {
                        Circle().fill(color).frame(width: 5, height: 5).position(last)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Batterien (wie Apples Widget)

struct BatteriesWidget: View {
    @EnvironmentObject var mac: BatteryMonitor
    @EnvironmentObject var devices: DeviceBatteryMonitor
    let item: WidgetItem

    private var size: WidgetSize { item.size }

    private struct Entry: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let level: Int
        let charging: Bool
        let lastSeen: Date?
    }

    private var entries: [Entry] {
        var list = devices.devices.map {
            Entry(id: $0.id, name: $0.name, symbol: $0.symbol, level: $0.level, charging: $0.charging, lastSeen: $0.lastSeen)
        }
        // Das MacBook kommt zuletzt und lässt sich ausblenden
        if mac.hasBattery && (item.showMac ?? true) {
            list.append(Entry(id: "mac", name: "MacBook", symbol: "laptopcomputer", level: mac.level,
                              charging: mac.charging || mac.pluggedIn, lastSeen: nil))
        }
        return Array(list.prefix(4))
    }

    // Farben wie in Apples Widget
    private static let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    private static let red = Color(red: 1, green: 0.27, blue: 0.23)
    private static let track = Color.white.opacity(0.16)
    private static let surface = Color(white: 0.11)

    var body: some View {
        let items = entries
        content(items)
            .padding(size == .medium ? 14 : 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Self.surface))
    }

    @ViewBuilder private func content(_ items: [Entry]) -> some View {
        if size == .medium {
            // Mittel: vier Ringe nebeneinander, Prozent darunter
            HStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { i in
                    VStack(spacing: 8) {
                        if i < items.count {
                            ring(items[i], diameter: 48)
                            Text("\(items[i].level) %")
                                .font(.system(size: 14, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(items[i].lastSeen == nil ? 1 : 0.45))
                        } else {
                            emptyRing(diameter: 48)
                            Text(" ").font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .help(i < items.count ? tooltip(items[i]) : "")
                }
            }
        } else if items.count <= 1, let e = items.first {
            // Klein mit einem Gerät: großer Ring, Prozent darunter
            VStack(spacing: 8) {
                ring(e, diameter: 66)
                Text("\(e.level) %")
                    .font(.system(size: 20, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(e.lastSeen == nil ? 1 : 0.45))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .help(tooltip(e))
        } else {
            // Klein mit mehreren Geräten: 2 × 2 Ringe mit Abstand
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(0..<2, id: \.self) { row in
                    GridRow {
                        ForEach(0..<2, id: \.self) { col in
                            let i = row * 2 + col
                            if i < items.count {
                                ring(items[i], diameter: 40).help(tooltip(items[i]))
                            } else {
                                emptyRing(diameter: 40)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func tooltip(_ e: Entry) -> String {
        guard let seen = e.lastSeen else { return "\(e.name): \(e.level) %" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = Calendar.current.isDateInToday(seen) ? "HH:mm" : "E HH:mm"
        return "\(e.name): \(e.level) % (zuletzt \(f.string(from: seen)))"
    }

    private func emptyRing(diameter: CGFloat) -> some View {
        Circle()
            .inset(by: diameter * 0.045)
            .stroke(Self.track, lineWidth: diameter * 0.09)
            .frame(width: diameter, height: diameter)
    }

    /// Ring liegt komplett innerhalb seines Rahmens, damit sich nichts überlappt
    private func ring(_ e: Entry, diameter: CGFloat) -> some View {
        let line = diameter * 0.09
        let stale = e.lastSeen != nil
        let color = stale ? Color.white.opacity(0.35) : (e.level <= 20 && !e.charging ? Self.red : Self.green)
        return ZStack {
            Circle().inset(by: line / 2).stroke(Self.track, lineWidth: line)
            Circle()
                .inset(by: line / 2)
                .trim(from: 0, to: max(0.01, min(1, Double(e.level) / 100)))
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: e.symbol)
                .font(.system(size: diameter * 0.36, weight: .regular))
                .foregroundStyle(.white.opacity(stale ? 0.45 : 1))
            if e.charging && !stale {
                // Blitz oben auf dem Ring, ausgestanzt wie bei Apple
                Image(systemName: "bolt.fill")
                    .font(.system(size: diameter * 0.19, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: diameter * 0.3, height: diameter * 0.3)
                    .background(Circle().fill(Self.surface))
                    .offset(y: -diameter / 2 + line / 2)
            }
        }
        .frame(width: diameter, height: diameter)
        .animation(.spring(response: 0.6, dampingFraction: 0.85), value: e.level)
    }
}

// MARK: - System

struct SystemWidget: View {
    @EnvironmentObject var system: SystemMonitor
    let size: WidgetSize

    private func gb(_ bytes: Double) -> String {
        String(format: "%.1f", bytes / 1_073_741_824).replacingOccurrences(of: ".", with: ",")
    }

    var body: some View {
        Card {
            if size == .medium {
                HStack(spacing: 8) {
                    gauge("CPU", system.cpu, cpuColor, detail: "Prozessor")
                    gauge("GPU", system.gpu, gpuColor, detail: "Grafik")
                    gauge("RAM", system.memoryFraction, ramColor,
                          detail: "\(gb(system.memoryUsed))/\(gb(system.memoryTotal)) GB")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text("System").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 0)
                    bar("CPU", system.cpu, cpuColor)
                    bar("GPU", system.gpu, gpuColor)
                    bar("RAM", system.memoryFraction, ramColor)
                }
            }
        }
    }

    private let cpuColor = Color(red: 0.3, green: 0.75, blue: 0.85)
    private let gpuColor = Color(red: 0.55, green: 0.85, blue: 0.35)
    private let ramColor = Color(red: 1, green: 0.62, blue: 0.2)

    private func gauge(_ label: String, _ v: Double, _ c: Color, detail: String) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Ring(value: v, color: c, lineWidth: 7)
                VStack(spacing: 0) {
                    Text("\(Int((v * 100).rounded()))%").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    Text(label).font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(width: 64, height: 64)
            Text(detail).font(.system(size: 10)).minimumScaleFactor(0.8).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
    }

    private func bar(_ label: String, _ v: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                Spacer()
                Text("\(Int((v * 100).rounded())) %").font(.system(size: 11, weight: .semibold)).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(c.opacity(0.22))
                    Capsule().fill(c).frame(width: g.size.width * max(0.02, min(1, v)))
                        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: v)
                }
            }
            .frame(height: 6)
        }
    }
}

// MARK: - Notiz

struct NotesWidget: View {
    let item: WidgetItem

    var body: some View {
        Card(background: [Color(red: 0.2, green: 0.18, blue: 0.1), Color(red: 0.14, green: 0.13, blue: 0.08)]) {
            VStack(alignment: .leading, spacing: 5) {
                if !item.title.isEmpty {
                    Text(item.title).font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(red: 1, green: 0.8, blue: 0.2)).lineLimit(1)
                }
                Text(item.text)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineSpacing(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Apps

struct AppsWidget: View {
    let item: WidgetItem

    var body: some View {
        let columns = item.size == .medium ? 4 : 2
        let maxCount = columns * 2
        Card {
            if item.apps.isEmpty {
                Text("Füge unter „Notch anpassen“ Apps hinzu.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 8) {
                    ForEach(item.apps.prefix(maxCount), id: \.self) { path in
                        AppIconButton(path: path)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct AppIconButton: View {
    let path: String

    var body: some View {
        Button {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
        } label: {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .frame(width: 44, height: 44)
        }
        .buttonStyle(PressButtonStyle())
        .help(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
    }
}

// MARK: - Eigenes Widget

struct CommandWidget: View {
    @EnvironmentObject var runner: CommandRunner
    let item: WidgetItem

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: "terminal.fill").font(.system(size: 9))
                    Text(item.title.isEmpty ? "Eigenes Widget" : item.title).lineLimit(1)
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                Text(runner.output[item.id] ?? "…")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .onTapGesture { runner.run(item) }
            .help("Klicken zum Aktualisieren")
        }
    }
}
