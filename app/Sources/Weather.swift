// The weather for one city, from Open-Meteo (open-meteo.com, CC BY 4.0): free and without an account.
// Only the city's name (when searching) and its rounded position are sent.
import Foundation

struct City: Codable, Equatable {
    var name = "", region = "", latitude = 0.0, longitude = 0.0
    var full: String { region.isEmpty ? name : "\(name), \(region)" }

    static func list(json: Data) -> [City]? {
        guard let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any], o["error"] == nil else { return nil }
        return (o["results"] as? [[String: Any]] ?? []).compactMap { r in
            guard let n = r["name"] as? String, !n.isEmpty, let a = r["latitude"] as? Double, let b = r["longitude"] as? Double, abs(a) <= 90, abs(b) <= 180 else { return nil }
            var region = [String](); for k in ["admin1", "country"] { if let s = r[k] as? String, s != n, !region.contains(s) { region.append(s) } }
            return City(name: n, region: region.joined(separator: ", "), latitude: a, longitude: b)
        }
    }
}

struct Weather: Equatable {
    var city = "", temperature = 0.0, high = 0.0, low = 0.0, code = 0, day = true, at = 0.0     // `at`: when it was measured
    var rainAt: Double?, snow = false                          // when it starts to rain or snow, if it is dry now and that is within two hours
    static let keep = 7200.0                                   // seconds after which it is too old to show
    func fresh(_ now: Double) -> Bool { now - at < Self.keep }
    /// "in 20 min" when rain or snow starts within the hour. The forecast comes in steps of 15 minutes, so this is rounded to 5.
    func wet(_ now: Double) -> String? { guard let t = rainAt, t > now, t - now <= 3600 else { return nil }; return "in \(max(5, Int(((t - now) / 300).rounded()) * 5)) min" }

    init(city: String, temperature: Double, high: Double, low: Double, code: Int, day: Bool, at: Double) {
        self.city = city; self.temperature = temperature; self.high = high; self.low = low; self.code = code; self.day = day; self.at = at }
    init?(json: Data, city: String) {
        guard let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any], let c = o["current"] as? [String: Any], let d = o["daily"] as? [String: Any],
              let t = c["temperature_2m"] as? Double, let at = c["time"] as? Double, let code = c["weather_code"] as? Int, let day = c["is_day"] as? Int,
              let h = (d["temperature_2m_max"] as? [Any])?.first as? Double, let l = (d["temperature_2m_min"] as? [Any])?.first as? Double,
              [t, h, l].allSatisfy({ abs($0) < 200 }) else { return nil }
        self.init(city: city, temperature: t, high: max(h, t), low: min(l, t), code: code, day: day == 1, at: at)
        // Each amount is what falls in the 15 minutes before its time. Without this part there is just no warning.
        guard let q = o["minutely_15"] as? [String: Any], let times = q["time"] as? [Any], let mm = q["precipitation"] as? [Any], let codes = q["weather_code"] as? [Any], times.count == mm.count, times.count == codes.count,
              let i = mm.indices.first(where: { (mm[$0] as? Double ?? 0) >= 0.1 && (times[$0] as? Double ?? 0) > at }), let t = times[i] as? Double, t - 900 > at, code < 51 else { return }
        rainAt = t - 900; snow = (codes[i] as? Int).map { (71...77).contains($0) || $0 == 85 || $0 == 86 } ?? false
    }
}

/// Asks for the weather every 15 minutes, and a minute after a failure.
final class WeatherReader {
    private let onChange: (Weather?, _ failed: Bool) -> Void, queue = DispatchQueue(label: "weather"), timer: DispatchSourceTimer
    private var city: City?, next = 0.0, turn = 0
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 15; c.httpAdditionalHeaders = ["User-Agent": "weather-client/1.0", "Accept-Language": "en"]; return URLSession(configuration: c)     // says nothing about this Mac
    }()
    init(onChange: @escaping (Weather?, Bool) -> Void) {
        self.onChange = onChange; timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 5, leeway: .seconds(1)); timer.setEventHandler { [weak self] in self?.look() }; timer.resume()
    }
    /// nil stops asking. With a new city, the old weather stays until the new one is there.
    func follow(_ c: City?) { queue.async { if c == self.city { return }; self.city = c; self.turn += 1; self.next = 0; if c == nil { self.onChange(nil, false) } else { self.look() } } }
    private func look() {
        let now = Date().timeIntervalSince1970; if next - now > 900 { next = now }       // the clock was set back
        guard let c = city, now >= next else { return }
        next = now + 900; turn += 1; let mine = turn
        let unit = UnitTemperature(forLocale: .current) == .fahrenheit ? "fahrenheit" : "celsius"
        Self.get("https://api.open-meteo.com/v1/forecast", ["latitude": String(format: "%.2f", c.latitude), "longitude": String(format: "%.2f", c.longitude), "current": "temperature_2m,weather_code,is_day",
            "daily": "temperature_2m_max,temperature_2m_min", "minutely_15": "precipitation,weather_code", "forecast_minutely_15": "9", "temperature_unit": unit, "timezone": "auto", "forecast_days": "1", "timeformat": "unixtime"]) { d in self.queue.async {
                guard mine == self.turn else { return }
                if let d, let w = Weather(json: d, city: c.name) { self.onChange(w, false) } else { self.next = Date().timeIntervalSince1970 + 60; self.onChange(nil, true) }
        } }
    }
    /// nil means the service could not be reached.
    static func search(_ name: String, _ done: @escaping ([City]?) -> Void) {
        get("https://geocoding-api.open-meteo.com/v1/search", ["name": name, "count": "8", "language": "en", "format": "json"]) { d in done(d.flatMap(City.list)) }
    }
    private static func get(_ url: String, _ q: [String: String], _ done: @escaping (Data?) -> Void) {
        var u = URLComponents(string: url)!; u.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        u.percentEncodedQuery = u.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        session.dataTask(with: u.url!) { d, r, _ in done((r as? HTTPURLResponse)?.statusCode == 200 ? d : nil) }.resume()
    }
}
