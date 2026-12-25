import Foundation
import Testing
@testable import iWorkoutShared

@Suite("Météo des heures et jours à venir")
struct WeatherOutlookTests {
    private let start = Date(timeIntervalSince1970: 1_798_153_200)

    private func outlook(_ hours: [WeatherOutlook.Hour]) -> WeatherOutlook {
        WeatherOutlook(now: WeatherSnapshot(observedAt: start, fetchedAt: start, latitude: 48.9, longitude: 2.4, temperatureCelsius: 10,
                                            apparentTemperatureCelsius: 8, conditionCode: "wmo-3", symbolName: "cloud"), hours: hours, days: [])
    }
    private func hour(_ index: Int, feels: Double = 10, rain: Double = 0, chance: Double = 0, gust: Double = 10, day: Bool = true, code: Int = 1) -> WeatherOutlook.Hour {
        var hour = WeatherOutlook.Hour(date: start.addingTimeInterval(Double(index) * 3_600), temperature: feels, isDay: day)
        hour.feels = feels; hour.rain = rain; hour.rainChance = chance; hour.gustMs = gust / 3.6; hour.code = code
        hour.pressure = 1_020 - Double(index)
        return hour
    }

    @Test("Unités, dates et valeurs absentes de la réponse")
    func parse() throws {
        let json = """
        {"current":{"time":1798156800,"interval":900,"temperature_2m":10.8,"apparent_temperature":8,"relative_humidity_2m":80,"wind_speed_10m":18,"wind_gusts_10m":36,"wind_direction_10m":270,"weather_code":61,"pressure_msl":1027,"precipitation":null},
        "hourly":{"time":[1798153200,1798156800],"temperature_2m":[10.4,null],"weather_code":[3,3],"wind_gusts_10m":[36,20],"uv_index":[null,1],"is_day":[0,1],"cloud_cover":[90,100]},
        "daily":{"time":[1798153200],"weather_code":[80],"temperature_2m_max":[11.6],"temperature_2m_min":[10.4],"sunrise":[1798184578],"sunset":[0]}}
        """
        let result = try #require(WeatherOutlook.parse(Data(json.utf8), latitude: 48.9, longitude: 2.4, fetchedAt: start))
        #expect(result.now.windGustMs == 10 && result.now.windSpeedMs == 5 && result.now.humidity == 0.8 && result.now.condition == .rain)
        #expect(result.now.precipitationIntensityMmH == nil && result.now.observedAt == start.addingTimeInterval(3_600))
        #expect(result.hours.count == 1 && result.hours[0].gustMs == 10 && result.hours[0].uv == nil && !result.hours[0].isDay && result.hours[0].rainChance == nil)
        #expect(result.days.count == 1 && result.days[0].sunset == nil && result.days[0].sunrise == Date(timeIntervalSince1970: 1_798_184_578))
        #expect(WeatherOutlook.parse(Data("{}".utf8), latitude: 0, longitude: 0, fetchedAt: start) == nil)
    }

    @Test("La position envoyée est arrondie au dixième de degré")
    func position() throws {
        let url = try #require(WeatherOutlook.url(latitude: 48.8566, longitude: 2.3522)).absoluteString
        #expect(url.contains("latitude=48.9&longitude=2.4&") && WeatherOutlook.url(latitude: 91, longitude: 0) == nil)
    }

    @Test("Heures à venir, prochaine pluie et tendance de la pression")
    func readings() {
        let result = outlook((0..<30).map { hour($0, rain: $0 == 8 ? 0.6 : 0, chance: $0 == 8 ? 70 : 5) })
        let now = start.addingTimeInterval(5.5 * 3_600)
        #expect(result.upcoming(3, from: now).map(\.date) == [5, 6, 7].map { start.addingTimeInterval($0 * 3_600) })
        #expect(result.nextRain(from: now)?.date == start.addingTimeInterval(8 * 3_600))
        #expect(result.nextDry(from: start.addingTimeInterval(7 * 3_600))?.date == start.addingTimeInterval(9 * 3_600))
        // Ciel de pluie annoncé avec 0 % : la pluie est signalée quand même.
        #expect(outlook([hour(0), hour(1), hour(2, code: 61)]).nextRain(from: start)?.date == start.addingTimeInterval(2 * 3_600))
        #expect(result.pressureTrend(at: now) == -3)
        #expect(result.pressureTrend(at: start) == nil)
    }

    @Test("Le meilleur moment évite la nuit, la pluie, le vent, la chaleur et l’orage")
    func best() {
        let hours = [hour(0), hour(1, day: false), hour(2, chance: 60), hour(3, gust: 60), hour(4, feels: 28), hour(5, code: 95), hour(6, feels: 17)]
        #expect(outlook(hours).bestHour(from: start)?.date == start.addingTimeInterval(6 * 3_600))
        #expect(outlook([hour(0), hour(1, day: false)]).bestHour(from: start) == nil)
    }
}
