import Foundation
import Testing
import iWorkoutShared

@Suite("Formats")
struct FormattersTests {

    @Test("Durée : MM:SS puis H:MM:SS")
    func duration_formats() {
        #expect(Formatters.duration_string(seconds: 599) == "09:59")
        #expect(Formatters.duration_string(seconds: 3661) == "1:01:01")
        #expect(Formatters.duration_string(seconds: -5) == "00:00")
    }

    @Test("Allure : M'SS\"/km et tirets si absente")
    func pace_format() {
        #expect(Formatters.pace_string(sec_per_km: 324) == "5'24\"/km")
        #expect(Formatters.pace_string(sec_per_km: nil) == "--")
        #expect(Formatters.pace_string(sec_per_km: 0) == "--")
    }

    @Test("Distance : mètres puis kilomètres")
    func distance_format() {
        #expect(Formatters.distance_string(meters: 850) == "850 m")
        #expect(Formatters.distance_string(meters: 5420) == "5,4 km")
    }

    @Test("Vitesse : km/h ou tirets")
    func speed_format() {
        #expect(Formatters.speed_string(kmh: 12.34) == "12,3 km/h")
        #expect(Formatters.speed_string(kmh: nil) == "--")
    }

    @Test("Graduation d'axe allure : min:s/km en métrique, min:s/mi en impérial")
    func pace_tick_format() {
        #expect(Formatters.pace_tick_string(secondsPerUnit: 330, unitSystem: .metric) == "5'30\"/km")
        #expect(Formatters.pace_tick_string(secondsPerUnit: 534, unitSystem: .imperial) == "8'54\"/mi")
        #expect(Formatters.pace_tick_string(secondsPerUnit: 59.4, unitSystem: .metric) == "0'59\"/km")
    }

    @Test("Date d'une séance : jour relatif, jour de la semaine, puis année pour les anciennes")
    func session_date_format() throws {
        let calendar = Calendar.current
        func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 36) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
        }
        let now = try day(2026, 12, 26, 18, 0)
        #expect(Formatters.session_date(try day(2026, 12, 26), now: now) == "Aujourd’hui · 09:36")
        #expect(Formatters.session_date(try day(2026, 12, 25, 23, 59), now: now) == "Hier · 23:59")
        #expect(Formatters.session_date(try day(2026, 12, 4), now: now) == "ven. 4 déc. · 09:36")
        #expect(Formatters.session_date(try day(2025, 12, 31), now: try day(2026, 1, 2)) == "31 déc. 2025 · 09:36")
        #expect(Formatters.session_date(try day(2025, 12, 31), now: try day(2026, 1, 1)) == "Hier · 09:36")
    }

    @Test("Axe des durées : graduations rondes, en heures et minutes")
    func duration_axis() {
        #expect(Formatters.hour_ticks(max: 0.8).map(Formatters.short_hours) == ["0", "15 min", "30 min", "45 min"])
        #expect(Formatters.hour_ticks(max: 7.6).map(Formatters.short_hours) == ["0", "2 h", "4 h", "6 h"])
        #expect(Formatters.hour_ticks(max: 0) == [0])
        #expect(Formatters.short_hours(1.5) == "1 h 30")
        #expect(Formatters.short_hours(1.999) == "2 h")
        for most in [0.1, 0.4, 1, 3, 12, 60, 900, 9_000] { #expect((2...6).contains(Formatters.hour_ticks(max: most).count), "\(most)") }
    }

    @Test("Axe étroit : assez de décimales pour ne pas répéter une graduation")
    func axis_precision() {
        #expect(Formatters.axis_decimals(span: 0.2) == 2)
        #expect(Formatters.axis_decimals(span: 1.5) == 1)
        #expect(Formatters.axis_decimals(span: 3.9) == 0)
        #expect(Formatters.axis_decimals(span: 40) == 0)
    }
}
