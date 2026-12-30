import Charts
import SwiftUI
import iWorkoutShared

/// Courbe des trente dernières minutes, axe des valeurs à droite comme dans l'app Exercice. Dessinée par la
/// montre et par son aperçu dans les réglages de l'iPhone.
struct RecentChart: View {
    struct Dot: Identifiable, Equatable { let id: Int; let date: Date; let value: Double; let run: Int }
    let dots: [Dot]
    let color: Color
    /// Écart minimal affiché, pour ne pas transformer un terrain plat en montagne.
    let span: Double
    let unit: String
    let empty: String

    /// Au plus une centaine de points, avec une coupure à chaque interruption de la mesure.
    static func dots(_ samples: [(Date, Double)], now: Date = Date(), gap: TimeInterval = 60) -> [Dot] {
        let recent = samples.filter { $0.0 >= now.addingTimeInterval(-1_800) }, step = max(1, recent.count / 100)
        var result: [Dot] = [], run = 0, last: Date?
        for index in recent.indices where index % step == 0 || index == recent.count - 1 {
            if let last, recent[index].0.timeIntervalSince(last) > gap + Double(step) * 5 { run += 1 }
            last = recent[index].0
            result.append(Dot(id: index, date: recent[index].0, value: recent[index].1, run: run))
        }
        return result
    }

    private static func number(_ value: Double) -> String { Formatters.number_string(value, decimals: 0) }

    var body: some View {
        if dots.count > 1, let low = dots.map(\.value).min(), let high = dots.map(\.value).max() {
            let middle = (low + high) / 2, half = max(span, high - low) * 0.6
            Chart(dots) { dot in
                AreaMark(x: .value(tr("Heure"), dot.date), yStart: .value(tr("Base"), middle - half), yEnd: .value(unit, dot.value),
                         series: .value(tr("Partie"), dot.run))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.55), color.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value(tr("Heure"), dot.date), y: .value(unit, dot.value), series: .value(tr("Partie"), dot.run))
                    .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .chartYScale(domain: (middle - half)...(middle + half))
            .chartXAxis {
                // En dessous de dix minutes, les heures affichées se répéteraient.
                AxisMarks(values: .automatic(desiredCount: dots[dots.count - 1].date.timeIntervalSince(dots[0].date) < 600 ? 0 : 3)) {
                    AxisValueLabel(format: .dateTime.locale(.app).hour().minute()).font(.system(size: 9)).foregroundStyle(.white.opacity(0.7))
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: low == high ? [low] : [low, high]) { mark in
                    AxisGridLine().foregroundStyle(.white.opacity(0.2))
                    AxisValueLabel { if let value = mark.as(Double.self) { Text(Self.number(value)).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.8)) } }
                }
            }
            .accessibilityLabel(tr(grouped: "Trente dernières minutes, de \(Self.number(low)) à \(Self.number(high)) \(unit)"))
        } else {
            Text(empty).font(.system(size: 12)).multilineTextAlignment(.center).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    init(_ samples: [(Date, Double)], color: Color, span: Double, unit: String, empty: String, now: Date = Date()) {
        self.init(dots: Self.dots(samples, now: now), color: color, span: span, unit: unit, empty: empty)
    }

    init(dots: [Dot], color: Color, span: Double, unit: String, empty: String) {
        self.dots = dots
        self.color = color; self.span = span; self.unit = unit; self.empty = empty
    }
}
