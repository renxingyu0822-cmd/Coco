//
//  WeatherCard.swift
//  Coco
//
//  The weather as a picture, shown under Coco's answer:
//
//  ┌──────────────────────────────────┐
//  │ ☁️  Hanover                       │
//  │     Tomorrow, Tue 24             │
//  │     Overcast                     │
//  │  3°        Low -1° · High 3°     │
//  │  💧 0 % rain    💨 8 km/h         │
//  │  Weather data: Open-Meteo.com    │
//  └──────────────────────────────────┘
//
//  The numbers come straight from the weather tool on the server (never from the
//  model's words), sent as a "card" with the reply (server/app/tools/__init__.py).
//  Pictures = Apple's weather symbols (same look as the iPhone Weather app).
//

import SwiftUI

// what the server sends for one weather card (field names = server's JSON)
struct WeatherInfo: Codable, Equatable {
    struct Now: Codable, Equatable {
        let temperature_c: Double
        let feels_like_c: Double
        let weather: String
        let wind_kmh: Double
        let code: Int
        let is_day: Bool
    }
    let city: String
    let country: String
    let day: String              // "tomorrow, Tuesday 24 November"
    let weather: String          // "overcast"
    let code: Int                // weather code -> picture
    let low_c: Double
    let high_c: Double
    let chance_of_rain_percent: Int?
    let max_wind_kmh: Double?
    let now: Now?                // only for today
}

struct WeatherCard: View {
    let info: WeatherInfo
    @AppStorage(ChatService.languageKey) private var language = "en"   // English / 中文 (Lang.swift)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // picture + where/when + what
            // (city big, the day below it: on one line it got cut off, "Today, Mon 23 N…")
            HStack(alignment: .top, spacing: 14) {
                let icon = Self.icon(code: info.now?.code ?? info.code, isDay: info.now?.is_day ?? true)
                Image(systemName: icon.name)
                    .symbolRenderingMode(.palette)          // our own colours (Apple's multicolor = white clouds,
                    .foregroundStyle(icon.colors[0], icon.colors[1], icon.colors[2])  // invisible on the grey card)
                    .font(.system(size: 46))
                    .frame(width: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.city)
                        .font(.title2.bold())
                    Text(dayLabel)
                        .font(.headline)
                    Text(Lang.isChinese ? Self.chineseWords(code: info.now?.code ?? info.code)
                                        : (info.now?.weather ?? info.weather).capitalizedFirst)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }

            // big number: right now (today) or the day's high (other days)
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(degrees(info.now?.temperature_c ?? info.high_c))
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                VStack(alignment: .leading, spacing: 2) {
                    if let now = info.now {
                        Text(tr("Feels like ", "体感 ") + degrees(now.feels_like_c))
                    }
                    Text(tr("Low ", "最低 ") + degrees(info.low_c) + " · " + tr("High ", "最高 ") + degrees(info.high_c))
                }
                .font(.title3)
                .foregroundStyle(.secondary)
            }

            // rain + wind
            HStack(spacing: 22) {
                if let rain = info.chance_of_rain_percent {
                    Label(tr("\(rain) % rain", "降雨 \(rain)%"), systemImage: "drop.fill")
                }
                if let wind = info.now?.wind_kmh ?? info.max_wind_kmh {
                    Label(tr("", "风 ") + "\(Int(wind.rounded())) km/h", systemImage: "wind")
                }
            }
            .font(.title3)

            // the free plan asks us to credit them
            Text(tr("Weather data: Open-Meteo.com", "天气数据：Open-Meteo.com"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
        .accessibilityElement(children: .combine)
    }

    private func degrees(_ c: Double) -> String { "\(Int(c.rounded()))°" }

    // "tomorrow, Tuesday 24 November" -> "Tomorrow, Tue 24"; "Friday 27 November" -> "Fri 27" (no month: short)
    private var dayLabel: String {
        if Lang.isChinese { return chineseDay }
        let months = ["January", "February", "March", "April", "May", "June", "July", "August",
                      "September", "October", "November", "December"]
        let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        return info.day.split(separator: " ").map(String.init)
            .filter { !months.contains($0) }
            .map { weekdays.contains($0) ? String($0.prefix(3)) : $0 }
            .joined(separator: " ").capitalizedFirst
    }

    // "tomorrow, Tuesday 24 November" -> "明天 · 周二 24日"
    private var chineseDay: String {
        let weekdays = ["Monday": "周一", "Tuesday": "周二", "Wednesday": "周三", "Thursday": "周四",
                        "Friday": "周五", "Saturday": "周六", "Sunday": "周日"]
        let words = info.day.replacingOccurrences(of: ",", with: "").split(separator: " ").map(String.init)
        var parts: [String] = []
        if words.first == "today" { parts.append("今天") }
        if words.first == "tomorrow" { parts.append("明天") }
        if let w = words.first(where: { weekdays[$0] != nil }) { parts.append(weekdays[w]!) }
        if let d = words.first(where: { Int($0) != nil }) { parts.append(d + "日") }
        return parts.joined(separator: " · ")
    }

    // weather code (WMO) -> a few Chinese words (the server's words are English)
    static func chineseWords(code: Int) -> String {
        switch code {
        case 0: "晴"
        case 1: "晴，少云"
        case 2: "多云"
        case 3: "阴"
        case 45, 48: "雾"
        case 51...57: "毛毛雨"
        case 61, 80: "小雨"
        case 63, 81: "中雨"
        case 65, 82: "大雨"
        case 66, 67: "冻雨"
        case 71, 85: "小雪"
        case 73: "中雪"
        case 75, 86: "大雪"
        case 77: "雪粒"
        case 95: "雷阵雨"
        case 96, 99: "雷阵雨，有冰雹"
        default: "多云"
        }
    }

    // weather code (WMO, from Open-Meteo) -> Apple weather symbol + colours for its layers
    // (1st = main part, usually the cloud; 2nd = sun / rain / snow / stars; 3rd = extra, e.g. the bolt)
    static func icon(code: Int, isDay: Bool) -> (name: String, colors: [Color]) {
        let cloud = Color(.systemGray), sun = Color.orange, moon = Color.indigo
        let rain = Color.blue, snow = Color.cyan
        switch code {
        case 0, 1:       return isDay ? ("sun.max.fill", [sun, sun, sun]) : ("moon.stars.fill", [moon, .yellow, .yellow])
        case 2:          return isDay ? ("cloud.sun.fill", [cloud, sun, sun]) : ("cloud.moon.fill", [cloud, moon, moon])
        case 3:          return ("cloud.fill", [cloud, cloud, cloud])
        case 45, 48:     return ("cloud.fog.fill", [cloud, Color(.systemGray2), cloud])
        case 51...57:    return ("cloud.drizzle.fill", [cloud, rain, rain])
        case 65, 82:     return ("cloud.heavyrain.fill", [cloud, rain, rain])
        case 61...67, 80...82: return ("cloud.rain.fill", [cloud, rain, rain])
        case 71...77, 85, 86:  return ("cloud.snow.fill", [cloud, snow, snow])
        case 95...99:    return ("cloud.bolt.rain.fill", [cloud, .yellow, rain])
        default:         return ("cloud.fill", [cloud, cloud, cloud])
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

#Preview {
    VStack(spacing: 16) {
        WeatherCard(info: WeatherInfo(city: "Beijing", country: "China", day: "today, Tuesday 24 November",
            weather: "partly cloudy", code: 2, low_c: -1.6, high_c: 5.0, chance_of_rain_percent: 0, max_wind_kmh: 10.2,
            now: .init(temperature_c: -1.5, feels_like_c: -6.3, weather: "clear sky", wind_kmh: 8.4, code: 0, is_day: false)))
        WeatherCard(info: WeatherInfo(city: "Hanover", country: "Germany", day: "tomorrow, Tuesday 24 November",
            weather: "light rain", code: 61, low_c: -1.3, high_c: 2.9, chance_of_rain_percent: 70, max_wind_kmh: 7.9, now: nil))
    }
    .padding()
}
