import SwiftUI
import iWorkoutShared

enum StoryTemplate: Int, CaseIterable, Identifiable {
    case classic, strama, morning, target, race, redTrack, orangeEvent, terracotta, cycling, whiteTrack
    var id: Int { rawValue }
    var name: String {
        switch self {
        case .classic: "iWorkout"
        case .strama: "Parcours sombre"
        case .morning: "Morning Run"
        case .target: "Objectif néon"
        case .race: "Running Race"
        case .redTrack: "Piste rouge"
        case .orangeEvent: "Run Event"
        case .terracotta: "Terracotta"
        case .cycling: "Parcours vert"
        case .whiteTrack: "Running blanc"
        }
    }
}

struct InstagramStoryArtwork: View {
    let session: RunningSession
    let template: StoryTemplate
    private let white = Color.white
    private let lime = Color(red: 0.72, green: 1, blue: 0)
    private let yellow = Color(red: 1, green: 0.91, blue: 0.24)
    private let orange = Color(red: 1, green: 0.40, blue: 0.035)

    private var distance: String { Formatters.number_string(session.distanceMeters / 1000, decimals: 2) }
    private var duration: String { Formatters.duration_string(seconds: session.activeDuration) }
    private var pace: String {
        guard let value = session.avgPaceSecPerKm, value > 0 else { return "—" }
        let seconds = Int(value.rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    private var calories: String { session.activeEnergyKcal.map { Formatters.number_string($0, decimals: 0) } ?? "—" }
    private var steps: String { session.totalSteps.map { Formatters.number_string($0, decimals: 0) } ?? "—" }
    private var date: String { session.startDate.formatted(.dateTime.day().month(.wide).year()) }
    private var time: String { session.startDate.formatted(date: .omitted, time: .shortened) }
    private var year: String { session.startDate.formatted(.dateTime.year()) }
    private var activity: String {
        let type = session.activityTypeName.lowercased()
        if type.contains("vélo") || type.contains("cycl") { return "RIDE" }
        if type.contains("marche") || type.contains("walk") { return "WALK" }
        return "RUN"
    }
    private var title: String {
        switch activity {
        case "RIDE": "CYCLING"
        case "WALK": "WALKING"
        default: "RUNNING"
        }
    }
    private var weather: WeatherSnapshot? { session.weather.first }
    private var temperature: String { weather.map { "\(Formatters.number_string($0.apparentTemperatureCelsius, decimals: 0))°C" } ?? "—" }
    private var humidity: String { weather?.humidity.map { "\(Formatters.number_string($0 * 100, decimals: 0)) %" } ?? "—" }
    private var wind: String { weather?.windSpeedMs.map { "\(Formatters.number_string($0 * 3.6, decimals: 0)) km/h" } ?? "—" }
    private var city: String {
        let name = session.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? session.activityTypeName : name
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if template == .classic {
                LinearGradient(colors: [Color(red: 0.03, green: 0.08, blue: 0.16),
                                        Color(red: 0.08, green: 0.25, blue: 0.34)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                Image("StoryPlate\(template.rawValue)")
                    .resizable().scaledToFill().frame(width: 1080, height: 1920).clipped()
            }
            decorations
            switch template {
            case .classic: classic
            case .strama: strama
            case .morning: morning
            case .target: target
            case .race: race
            case .redTrack: redTrack
            case .orangeEvent: orangeEvent
            case .terracotta: terracotta
            case .cycling: cycling
            case .whiteTrack: whiteTrack
            }
        }
        .frame(width: 1080, height: 1920)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    private func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
                      _ size: CGFloat, _ color: Color = .white, _ weight: Font.Weight = .regular,
                      condensed: Bool = false, leading: Bool = false) -> some View {
        Text(value)
            .font(condensed ? .system(size: size, weight: weight).width(.condensed) : .system(size: size, weight: weight))
            .foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.40)
            .frame(width: width, alignment: leading ? .leading : .center)
            .position(x: x, y: y)
    }

    private func metric(_ label: String, _ value: String, x: CGFloat, y: CGFloat,
                        width: CGFloat, color: Color = .white, size: CGFloat = 58,
                        leading: Bool = false) -> some View {
        ZStack {
            text(label, x, y, width, 31, .white, .medium, leading: leading)
            text(value, x, y + 52, width, size, color, .bold, leading: leading)
        }
    }

    private func route(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                       color: Color, dotted: Bool = false) -> some View {
        StoryRoute(points: session.gpsPoints, color: color, dotted: dotted)
            .frame(width: w, height: h).position(x: x, y: y)
    }

    private var decorations: some View {
        Canvas { context, _ in
            func line(_ points: [CGPoint], _ color: Color, _ width: CGFloat = 2) {
                guard let first = points.first else { return }
                var path = Path()
                path.move(to: first)
                path.addLines(Array(points.dropFirst()))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func ring(_ rect: CGRect, _ color: Color, _ width: CGFloat) {
                context.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: width)
            }
            func chevrons(_ x: CGFloat, _ y: CGFloat, _ direction: CGFloat) {
                for n in 0..<3 {
                    let top = y + CGFloat(n) * 40 * direction
                    line([CGPoint(x: x-30, y: top), CGPoint(x: x, y: top+30*direction),
                          CGPoint(x: x+30, y: top)], .white, 13)
                }
            }
            switch template {
            case .strama:
                context.fill(Path(roundedRect: CGRect(x: 108, y: 315, width: 864, height: 1290), cornerRadius: 58),
                             with: .color(.black.opacity(0.60)))
                context.fill(Path(ellipseIn: CGRect(x: 300, y: 390, width: 78, height: 78)), with: .color(.white.opacity(0.85)))
            case .morning:
                line([CGPoint(x: 121,y: 617),CGPoint(x: 121,y: 771)], .white)
                context.stroke(Path(CGRect(x: 732,y: 897,width: 240,height: 225)), with: .color(.white), lineWidth: 3)
            case .target:
                chevrons(972, 97, 1)
                chevrons(108, 1823, -1)
                line([CGPoint(x:540,y:235),CGPoint(x:540,y:418)], .white, 4)
                line([CGPoint(x:540,y:1510),CGPoint(x:540,y:1690)], .white, 4)
                for p in [CGPoint(x:228,y:335), CGPoint(x:854,y:1615)] {
                    line([CGPoint(x:p.x-16,y:p.y-16),CGPoint(x:p.x+16,y:p.y+16)], lime, 12)
                    line([CGPoint(x:p.x+16,y:p.y-16),CGPoint(x:p.x-16,y:p.y+16)], lime, 12)
                }
            case .race:
                context.stroke(Path(CGRect(x:50,y:50,width:980,height:1820)), with: .color(lime), lineWidth: 2)
                for y: CGFloat in [208, 1013, 1155] {
                    line([CGPoint(x:50,y:y),CGPoint(x:1030,y:y)], lime)
                }
                line([CGPoint(x:540,y:1155),CGPoint(x:540,y:1870)], lime)
                for n in 0..<4 {
                    ring(CGRect(x:108,y:1575+CGFloat(n)*47,width:75,height:75), lime, 2)
                }
            case .redTrack:
                for rect in [CGRect(x:-250,y:-245,width:475,height:475),CGRect(x:910,y:260,width:475,height:475),
                             CGRect(x:-300,y:1230,width:480,height:480),CGRect(x:855,y:1620,width:480,height:480)] {
                    ring(rect, .white, 145)
                }
            case .orangeEvent:
                line([CGPoint(x:900,y:375),CGPoint(x:968,y:375)], orange)
                line([CGPoint(x:934,y:341),CGPoint(x:934,y:409)], orange)
                for n in 0..<6 {
                    let inset = CGFloat(n) * 9
                    context.stroke(Path(roundedRect: CGRect(x:465+inset,y:905+inset,width:180-inset*2,height:320-inset*2), cornerRadius: 85),
                                   with: .color(orange), lineWidth: 2)
                }
            default: break
            }
        }
        .frame(width: 1080, height: 1920)
    }

    private var classic: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "figure.run").font(.system(size: 30, weight: .bold))
                Spacer()
                Text("iWorkout").font(.system(size: 17, weight: .semibold))
            }
            Spacer()
            Text(session.activityTypeName).font(.system(size: 24, weight: .semibold))
            Text(Formatters.distance_string(meters: session.distanceMeters))
                .font(.system(size: 47, weight: .bold, design: .rounded)).foregroundStyle(.cyan)
            Text(session.startDate.formatted(date: .abbreviated, time: .omitted)).font(.system(size: 15))
            Divider().overlay(.white.opacity(0.5))
            HStack(alignment: .top) {
                VStack(alignment: .leading) {
                    Text("Durée").font(.caption)
                    Text(duration).font(.title3.bold())
                }
                Spacer()
                VStack(alignment: .leading) {
                    Text("Allure").font(.caption)
                    Text(Formatters.pace_string(sec_per_km: session.avgPaceSecPerKm)).font(.title3.bold())
                }
            }
            if let hr = session.avgHeartRate {
                Text("\(Formatters.number_string(hr, decimals: 0)) bpm").font(.title3.bold())
            }
            Spacer()
        }
        .padding(28).frame(width: 360, height: 640).foregroundStyle(.white)
        .scaleEffect(3, anchor: .topLeading)
        .frame(width: 1080, height: 1920, alignment: .topLeading)
    }

    private var strama: some View {
        ZStack {
            Image(systemName: "person.crop.circle.fill").font(.system(size: 66)).foregroundStyle(.gray).position(x:339,y:429)
            text("iWorkout", 575, 431, 400, 48, white, .medium)
            text("iWORKOUT", 540, 582, 780, 94, white, .heavy)
            metric("Distance", distance + " km", x: 347, y: 734, width: 385)
            metric("Allure", pace + " /km", x: 739, y: 734, width: 385)
            metric("Calories", calories + " kcal", x: 347, y: 899, width: 385)
            metric("Pas", steps, x: 739, y: 899, width: 385)
            metric("Durée", duration, x: 540, y: 1039, width: 690, size: 78)
            route(540, 1355, 610, 300, color: orange)
        }
    }

    private var morning: some View {
        ZStack {
            text((Calendar.current.component(.hour, from: session.startDate) < 12 ? "MORNING" : "TRAINING"),
                 425, 370, 650, 112, white, .heavy, condensed: true)
            text(activity + " SESSION", 425, 511, 650, 108, white, .heavy, condensed: true)
            text(date, 365, 657, 500, 41, white, .regular, leading: true)
            text(city, 365, 724, 500, 40, white, .regular, leading: true)
            route(222, 1135, 230, 470, color: white, dotted: true)
            metric("Distance", distance + " km", x: 500, y: 914, width: 255, size: 44, leading: true)
            metric("Durée", duration, x: 500, y: 1039, width: 255, size: 44, leading: true)
            metric("Allure moyenne", pace + " /km", x: 500, y: 1164, width: 255, size: 43, leading: true)
            metric("Calories", calories + " kcal", x: 500, y: 1288, width: 255, size: 43, leading: true)
            text("Météo", 850, 944, 210, 31)
            text(temperature, 850, 1015, 220, 48, white, .bold)
            metric("Humidité", humidity, x: 850, y: 1164, width: 220, size: 40)
            metric("Vent", wind, x: 850, y: 1288, width: 220, size: 40)
            text("iWorkout · " + time, 540, 1575, 800, 38, white, .medium)
        }
    }

    private var target: some View {
        ZStack {
            text("iWorkout", 540, 135, 760, 43, lime, .bold)
            metric("Distance", distance + " km", x: 540, y: 515, width: 840, color: lime, size: 92)
            metric("Durée", duration, x: 540, y: 755, width: 840, color: lime, size: 92)
            metric("Allure", pace + "/km", x: 540, y: 995, width: 840, color: lime, size: 92)
            text("Parcours", 540, 1240, 600, 36)
            route(540, 1365, 440, 150, color: lime, dotted: true)
            text(date, 540, 1790, 800, 40, lime, .bold)
        }
    }

    private var race: some View {
        ZStack {
            text("iWORKOUT", 220, 130, 300, 30, lime, .medium)
            text("SESSION", 920, 130, 200, 30, lime, .medium)
            text(title, 435, 385, 650, 185, lime, .heavy, condensed: true)
            text("RACE–", 310, 602, 420, 180, lime, .heavy, condensed: true)
            text(year, 790, 831, 420, 170, lime, .heavy, condensed: true)
            text(date.uppercased(), 540, 1085, 900, 50, lime, .bold)
            text("DÉPART", 280, 1255, 350, 38, lime, .bold)
            text(time, 280, 1308, 350, 44, lime, .bold)
            text(city.uppercased(), 285, 1460, 365, 37, lime, .bold, leading: true)
            text("DISTANCE", 780, 1510, 360, 32, lime)
            text(distance + " km", 780, 1570, 400, 65, lime, .heavy, condensed: true)
            text(pace + " /km", 780, 1690, 380, 45, lime, .bold)
        }
    }

    private var redTrack: some View {
        ZStack {
            metric("Distance", distance + " km", x: 540, y: 500, width: 800, color: yellow, size: 58)
            metric("Durée", duration, x: 540, y: 665, width: 800, color: yellow, size: 58)
            metric("Allure", pace + "/km", x: 540, y: 840, width: 800, color: yellow, size: 58)
            text("Parcours", 540, 1060, 700, 32)
            route(540, 1245, 330, 300, color: yellow)
            text("iWorkout", 540, 1605, 700, 36)
        }
    }

    private var orangeEvent: some View {
        ZStack {
            text("iWORKOUT RUN CLUB", 300, 172, 440, 27, orange, .medium)
            text("RUN EVENT", 425, 385, 730, 108, orange, .heavy)
            text(year, 250, 560, 350, 100, orange, .heavy)
            text(activity + " SESSION", 530, 560, 270, 36, orange, .bold)
            text(date.uppercased(), 260, 1000, 360, 40, orange, .medium)
            text(time, 260, 1070, 340, 37, orange)
            text(city.uppercased(), 855, 1000, 350, 36, orange, .medium)
            text(distance + " km", 260, 1240, 370, 56, orange, .bold)
            text("Distance", 260, 1300, 350, 27, orange)
            text(duration, 285, 1610, 390, 58, orange, .bold)
            text("Durée", 285, 1550, 390, 29, orange)
            text(calories + " kcal", 830, 1690, 390, 56, orange, .bold)
            text("Énergie", 830, 1625, 390, 29, orange)
        }
    }

    private var terracotta: some View {
        ZStack {
            text(distance + "KM", 540, 315, 930, 240, yellow, .heavy, condensed: true)
            metric("TEMPS", duration, x: 245, y: 540, width: 360, color: yellow, size: 59)
            metric("CALORIES", calories, x: 865, y: 540, width: 330, color: yellow, size: 59)
        }
    }

    private var cycling: some View {
        ZStack {
            text("DÉPART", 490, 190, 250, 40, lime)
            route(740, 775, 420, 1150, color: lime)
            metric("DISTANCE", distance + " KM", x: 300, y: 1130, width: 420, color: lime, size: 65, leading: true)
            metric("TEMPS", duration, x: 300, y: 1410, width: 420, color: lime, size: 65, leading: true)
            metric("CALORIES", calories, x: 300, y: 1680, width: 420, color: lime, size: 65, leading: true)
            Image(systemName: "flag.fill").font(.system(size: 44)).foregroundStyle(lime).position(x:945,y:1350)
        }
    }

    private var whiteTrack: some View {
        ZStack {
            Image(systemName: "figure.run").font(.system(size: 75, weight: .bold)).foregroundStyle(white).position(x:540,y:120)
            text(city.uppercased(), 540, 200, 840, 43, white, .medium)
            text(title, 540, 460, 960, 205, white, .heavy, condensed: true)
            text("STRONGER WITH EVERY STEP", 540, 611, 930, 42, white, .medium)
            text(distance, 230, 1510, 310, 105, white, .heavy, condensed: true)
            text(pace, 540, 1510, 300, 105, white, .heavy, condensed: true)
            text(duration, 850, 1510, 330, 90, white, .heavy, condensed: true)
            text("KM", 230, 1640, 280, 42)
            text("ALLURE", 540, 1640, 280, 42)
            text("TEMPS", 850, 1640, 280, 42)
        }
    }
}

private struct StoryRoute: View {
    let points: [GPSSample]
    let color: Color
    var dotted = false

    var body: some View {
        Canvas { context, size in
            let valid = points.filter { $0.latitude.isFinite && $0.longitude.isFinite && abs($0.latitude) <= 90 && abs($0.longitude) <= 180 }
            guard valid.count >= 2 else { return }
            let factor = max(0.01, cos(valid[0].latitude * .pi / 180))
            let xs = valid.map { $0.longitude * factor }
            let ys = valid.map(\.latitude)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
            let dx = max(0.000001, maxX-minX), dy = max(0.000001, maxY-minY)
            let scale = min((size.width-14)/dx, (size.height-14)/dy)
            guard scale > 0 else { return }
            let ox = (size.width-dx*scale)/2, oy = (size.height-dy*scale)/2
            var path = Path()
            for index in valid.indices {
                let p = CGPoint(x: ox+(xs[index]-minX)*scale, y: oy+(maxY-ys[index])*scale)
                if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: dotted ? 6 : 8,
                lineCap: .round, lineJoin: .round, dash: dotted ? [1, 13] : []))
        }
    }
}
