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
}
