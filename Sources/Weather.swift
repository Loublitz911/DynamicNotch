import AppKit
import CoreLocation
import SwiftUI

// MARK: - Wetter (Open-Meteo, ohne API-Schlüssel)

final class WeatherModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct Hour: Identifiable {
        let id: Date
        let temp: Int
        let code: Int
        let isDay: Bool
    }

    enum Status { case loading, needsLocation, denied, noLocation, failed, ready }

    @Published private(set) var status: Status = .loading
    @Published private(set) var place = ""
    @Published private(set) var temp = 0
    @Published private(set) var code = 0
    @Published private(set) var isDay = true
    @Published private(set) var high = 0
    @Published private(set) var low = 0
    @Published private(set) var hours: [Hour] = []
    /// true, wenn der Ort nur über die IP-Adresse geschätzt wurde
    @Published private(set) var approximate = false

    private let manager = CLLocationManager()
    private var lastFetch: Date?
    private var fetching = false

    private let cityKey = "weatherCity" // [name, lat, lon]

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var manualCity: (name: String, lat: Double, lon: Double)? {
        guard let a = UserDefaults.standard.array(forKey: cityKey), a.count == 3,
              let n = a[0] as? String, let lat = a[1] as? Double, let lon = a[2] as? Double else { return nil }
        return (n, lat, lon)
    }

    /// Lädt neu, wenn die letzten Daten älter als 15 Minuten sind
    func refresh(force: Bool = false) {
        if !force, let last = lastFetch, Date().timeIntervalSince(last) < 15 * 60, status == .ready { return }
        if let city = manualCity {
            approximate = false
            fetch(lat: city.lat, lon: city.lon, name: city.name)
            return
        }
        switch manager.authorizationStatus {
        case .notDetermined:
            if status != .ready { status = .needsLocation }
        case .denied, .restricted:
            if status != .ready { status = .denied }
        default:
            locate()
        }
    }

    func requestLocation() {
        NSApp.activate(ignoringOtherApps: true)
        manager.requestWhenInUseAuthorization()
    }

    func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Ort von Hand

    /// Sucht einen Ort über die Open-Meteo-Ortssuche. Leerer Name = wieder automatisch per Standort.
    func setCity(_ name: String, completion: @escaping (Bool) -> Void) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            UserDefaults.standard.removeObject(forKey: cityKey)
            refresh(force: true)
            completion(true)
            return
        }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: trimmed), .init(name: "count", value: "1"),
                        .init(name: "language", value: "de")]
        URLSession.shared.dataTask(with: c.url!) { [weak self] data, _, _ in
            struct R: Decodable {
                struct P: Decodable { let name: String; let latitude: Double; let longitude: Double }
                let results: [P]?
            }
            let p = data.flatMap { try? JSONDecoder().decode(R.self, from: $0) }?.results?.first
            DispatchQueue.main.async {
                guard let self, let p else { completion(false); return }
                UserDefaults.standard.set([p.name, p.latitude, p.longitude], forKey: self.cityKey)
                self.refresh(force: true)
                completion(true)
            }
        }.resume()
    }

    // MARK: Standort

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        WeatherLog.write("Erlaubnis geändert: \(manager.authorizationStatus.rawValue)")
        guard manualCity == nil else { return }
        switch manager.authorizationStatus {
        case .denied, .restricted: status = .denied
        case .notDetermined: break
        default: locate()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        WeatherLog.write("Standort erhalten: \(locations.count)")
        guard let loc = locations.last else { return }
        stopLocating()
        use(loc)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        WeatherLog.write("Standortfehler: \(error) auth=\(manager.authorizationStatus.rawValue)")
        // Code 0 = "gerade unbekannt": macOS sucht weiter, also einfach warten
        if (error as? CLError)?.code == .locationUnknown { return }
        stopLocating()
        if (error as? CLError)?.code == .denied {
            if status != .ready { status = .denied }
        } else {
            locateByIP()
        }
    }

    // MARK: Ortung

    private var locating = false
    private var locateTimeout: DispatchWorkItem?

    /// Fortlaufende Ortung bis zum ersten brauchbaren Standort (zuverlässiger als requestLocation am Mac)
    private func locate() {
        if let loc = manager.location, Date().timeIntervalSince(loc.timestamp) < 30 * 60 {
            use(loc)
            return
        }
        guard !locating else { return }
        locating = true
        if status != .ready { status = .loading }
        manager.startUpdatingLocation()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.locating else { return }
            WeatherLog.write("Ortung: Zeitüberschreitung")
            self.stopLocating()
            self.locateByIP()
        }
        locateTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: timeout)
    }

    private func stopLocating() {
        locating = false
        locateTimeout?.cancel()
        manager.stopUpdatingLocation()
    }

    /// Ausweichlösung: ungefährer Ort über die IP-Adresse (ipwho.is, ersatzweise ipapi.co)
    private func locateByIP() {
        approximate = true
        let sources: [(String, String, String, String)] = [
            ("https://ipwho.is/", "latitude", "longitude", "city"),
            ("https://ipapi.co/json/", "latitude", "longitude", "city"),
        ]
        func attempt(_ i: Int) {
            guard i < sources.count else {
                DispatchQueue.main.async {
                    WeatherLog.write("IP-Ortung fehlgeschlagen")
                    if self.status != .ready { self.status = .noLocation }
                }
                return
            }
            let src = sources[i]
            var req = URLRequest(url: URL(string: src.0)!)
            req.timeoutInterval = 8
            URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
                guard let self else { return }
                if let data, let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let lat = (d[src.1] as? NSNumber)?.doubleValue, let lon = (d[src.2] as? NSNumber)?.doubleValue {
                    let city = d[src.3] as? String ?? "Ungefährer Ort"
                    WeatherLog.write("IP-Ortung: \(city)")
                    DispatchQueue.main.async { self.fetch(lat: lat, lon: lon, name: city) }
                } else {
                    attempt(i + 1)
                }
            }.resume()
        }
        attempt(0)
    }

    private func use(_ loc: CLLocation) {
        approximate = false
        CLGeocoder().reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "de_DE")) { [weak self] marks, _ in
            let name = marks?.first?.locality ?? marks?.first?.name ?? "Mein Standort"
            self?.fetch(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, name: name)
        }
    }

    // MARK: Abruf

    private func fetch(lat: Double, lon: Double, name: String) {
        guard !fetching else { return }
        fetching = true
        if status != .ready { status = .loading }
        // auf ~1 km gerundet
        let la = (lat * 100).rounded() / 100, lo = (lon * 100).rounded() / 100
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: "\(la)"), .init(name: "longitude", value: "\(lo)"),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            .init(name: "timezone", value: "auto"), .init(name: "timeformat", value: "unixtime"),
            .init(name: "forecast_days", value: "2"),
        ]
        URLSession.shared.dataTask(with: c.url!) { [weak self] data, _, _ in
            let r = data.flatMap { try? JSONDecoder().decode(Response.self, from: $0) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.fetching = false
                guard let r else {
                    WeatherLog.write("Abruf fehlgeschlagen")
                    if self.status != .ready { self.status = .failed }
                    return
                }
                self.place = name
                self.temp = Int(r.current.temperature_2m.rounded())
                self.code = r.current.weather_code
                self.isDay = r.current.is_day == 1
                self.high = Int((r.daily.temperature_2m_max.first ?? 0).rounded())
                self.low = Int((r.daily.temperature_2m_min.first ?? 0).rounded())
                let now = Date().timeIntervalSince1970
                let h = r.hourly
                self.hours = h.time.indices
                    .filter { Double(h.time[$0]) > now - 3600 }
                    .prefix(5)
                    .map { Hour(id: Date(timeIntervalSince1970: Double(h.time[$0])),
                                temp: Int(h.temperature_2m[$0].rounded()),
                                code: h.weather_code[$0], isDay: h.is_day[$0] == 1) }
                self.lastFetch = Date()
                self.status = .ready
            }
        }.resume()
    }

    private struct Response: Decodable {
        struct Current: Decodable { let temperature_2m: Double; let weather_code: Int; let is_day: Int }
        struct Hourly: Decodable { let time: [Int]; let temperature_2m: [Double]; let weather_code: [Int]; let is_day: [Int] }
        struct Daily: Decodable { let temperature_2m_max: [Double]; let temperature_2m_min: [Double] }
        let current: Current
        let hourly: Hourly
        let daily: Daily
    }
}

// MARK: - Wettercodes (WMO)

enum WeatherCode {
    static func text(_ c: Int) -> String {
        switch c {
        case 0: return "Klar"
        case 1: return "Überwiegend klar"
        case 2: return "Teils bewölkt"
        case 3: return "Bewölkt"
        case 45, 48: return "Nebel"
        case 51, 53, 55: return "Nieselregen"
        case 56, 57, 66, 67: return "Eisregen"
        case 61, 63: return "Regen"
        case 65: return "Starker Regen"
        case 71, 73, 75, 77: return "Schnee"
        case 80, 81: return "Schauer"
        case 82: return "Starke Schauer"
        case 85, 86: return "Schneeschauer"
        case 95: return "Gewitter"
        case 96, 99: return "Gewitter, Hagel"
        default: return "–"
        }
    }

    static func symbol(_ c: Int, day: Bool) -> String {
        switch c {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1: return day ? "sun.max.fill" : "moon.fill"
        case 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55: return "cloud.drizzle.fill"
        case 56, 57, 66, 67: return "cloud.sleet.fill"
        case 61, 63: return "cloud.rain.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 80, 81: return day ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    /// Hintergrundverlauf wie im Wetter-Widget
    static func gradient(_ c: Int, day: Bool) -> [Color] {
        if !day { return [Color(red: 0.09, green: 0.13, blue: 0.28), Color(red: 0.20, green: 0.24, blue: 0.42)] }
        switch c {
        case 0, 1: return [Color(red: 0.20, green: 0.47, blue: 0.85), Color(red: 0.40, green: 0.65, blue: 0.95)]
        case 2: return [Color(red: 0.27, green: 0.47, blue: 0.75), Color(red: 0.50, green: 0.64, blue: 0.82)]
        case 95, 96, 99: return [Color(red: 0.22, green: 0.24, blue: 0.32), Color(red: 0.36, green: 0.38, blue: 0.46)]
        default: return [Color(red: 0.35, green: 0.42, blue: 0.52), Color(red: 0.52, green: 0.58, blue: 0.66)]
        }
    }
}

enum WeatherLog {
    static func write(_ text: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DynamicNotch.log")
        let line = "\(Date()) \(text)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
