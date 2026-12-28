import Foundation
import SmoothCore

@MainActor
final class WeatherService: ObservableObject {
    @Published var forecast: WeatherForecast? = nil

    private var timer: Timer?
    private var config: WeatherConfig

    init(config: WeatherConfig) {
        self.config = config
        if config.enabled {
            refresh()
        }
        let t = Timer.scheduledTimer(withTimeInterval: 1800.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        t.tolerance = 120.0
        timer = t
    }

    deinit {
        timer?.invalidate()
    }

    func updateConfig(_ config: WeatherConfig) {
        self.config = config
        if config.enabled {
            refresh()
        } else {
            forecast = nil
        }
    }

    func refresh() {
        guard config.enabled else { return }
        let cfg = config
        Task.detached(priority: .utility) {
            let urlStr = "https://api.open-meteo.com/v1/forecast?latitude=\(cfg.latitude)&longitude=\(cfg.longitude)&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=5"
            guard let url = URL(string: urlStr),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = obj["current"] as? [String: Any]
            else { return }

            let temp = (current["temperature_2m"] as? Double) ?? 0
            let feels = (current["apparent_temperature"] as? Double) ?? temp
            let wind = (current["wind_speed_10m"] as? Double) ?? 0
            let humidity = (current["relative_humidity_2m"] as? Int) ?? 0
            let code = (current["weather_code"] as? Int) ?? 0
            let isDay = ((current["is_day"] as? Int) ?? 1) == 1

            var dailyItems: [WeatherForecast.DailyForecast] = []
            if let daily = obj["daily"] as? [String: Any],
               let times = daily["time"] as? [String],
               let maxs = daily["temperature_2m_max"] as? [Double],
               let mins = daily["temperature_2m_min"] as? [Double],
               let codes = daily["weather_code"] as? [Int] {
                let inFmt = DateFormatter()
                inFmt.locale = Locale(identifier: "en_US_POSIX")
                inFmt.dateFormat = "yyyy-MM-dd"
                let outFmt = DateFormatter()
                outFmt.dateFormat = "EEEE"

                let count = min(times.count, min(maxs.count, min(mins.count, codes.count)))
                for i in 0..<count {
                    let dayLabel: String
                    if i == 0 {
                        dayLabel = "Today"
                    } else if let dt = inFmt.date(from: times[i]) {
                        dayLabel = outFmt.string(from: dt)
                    } else {
                        dayLabel = times[i]
                    }
                    dailyItems.append(.init(dayName: dayLabel, minC: mins[i], maxC: maxs[i], weatherCode: codes[i]))
                }
            }

            let result = WeatherForecast(
                city: cfg.cityName,
                temperatureC: temp,
                feelsLikeC: feels,
                windKmh: wind,
                humidity: humidity,
                weatherCode: code,
                isDay: isDay,
                daily: dailyItems
            )
            await MainActor.run { [weak self] in
                self?.forecast = result
            }
        }
    }

    func lookupCity(_ query: String, completion: @escaping (String, Double, Double) -> Void) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let urlStr = "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=1&language=en&format=json"
        Task.detached {
            guard let url = URL(string: urlStr),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = obj["results"] as? [[String: Any]],
                  let first = results.first,
                  let name = first["name"] as? String,
                  let lat = first["latitude"] as? Double,
                  let lon = first["longitude"] as? Double
            else { return }
            await MainActor.run {
                completion(name, lat, lon)
            }
        }
    }
}
