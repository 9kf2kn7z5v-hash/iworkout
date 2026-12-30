import Charts
import SwiftUI
import iWorkoutShared

/// Valeur de VFC à situer, et date de la mesure : l'habitude est celle d'alors, pas celle d'aujourd'hui.
struct VariabilityReading: Equatable {
    let value: Double
    let date: Date
    /// Faux pour une mesure de journée, bien plus basse : elle ne se compare pas aux nuits.
    var isNight = true
}

extension EnvironmentValues { @Entry var variabilityReading: VariabilityReading? }

/// VFC du jour sur une échelle du rouge au vert, avec la plage habituelle de la personne.
struct VariabilityRange: View {
    @Environment(PhoneAppModel.self) private var model
    let reading: VariabilityReading?
    /// Courbe des dernières nuits sous l'échelle.
    var showsNights = false

    /// Du rouge (bas) au vert (haut). Le milieu, ton habitude, est déjà vert clair : une valeur normale ne doit pas alerter.
    private static let ramp: [Color] = [IWTheme.dynamic(light: 0xD23B3B, dark: 0xFF6B6B), IWTheme.dynamic(light: 0xE8791A, dark: 0xFF9A3D),
                                        IWTheme.dynamic(light: 0xE0B400, dark: 0xF7CE46), IWTheme.dynamic(light: 0x8FBF2F, dark: 0xB0DC55),
                                        IWTheme.dynamic(light: 0x55AD3F, dark: 0x74D25A), IWTheme.dynamic(light: 0x1E9E54, dark: 0x3CCB78)]

    private static func color(_ place: Double) -> Color { ramp[min(ramp.count - 1, Int(place * Double(ramp.count)))] }

    private func ms(_ value: Double) -> String { "\(Int(value.rounded()))" }

    var body: some View {
        Group {
            if let athlete = model.digests.athlete { content(athlete.wellness.compactMap { day in day.hrv.map { (day: day.day, value: $0) } }) }
            else { RowsSkeleton(rows: 2, label: tr("Lecture de ta plage habituelle")) }
        }
        .task { await model.refresh_wellness() }
    }

    @ViewBuilder private func content(_ days: [(day: Date, value: Double)]) -> some View {
        let date = reading?.date ?? Date()
        let then = Self.usual(days, date), usual = then ?? Self.usual(days, Date())
        if reading?.isNight == false {
            UnavailableNote(message: tr("Mesurée en journée, cette valeur ne se compare pas à ta plage habituelle, calculée la nuit."), systemImage: "waveform.path.ecg",
                            unlock: tr("porter la montre la nuit."))
        } else if let usual {
            let value = reading?.value ?? usual.recent
            VStack(alignment: .leading, spacing: 12) {
                verdict(usual.level(value), value, usual)
                scale(value, usual)
                // Les nuits lues ne remontent qu'à quatre mois.
                if then == nil { Text(tr("Séance ancienne, comparée à ta plage habituelle d’aujourd’hui.")).font(.caption).foregroundStyle(IWTheme.textSecondary) }
                else if showsNights { nights(days.filter { $0.day <= date }.suffix(30), usual) }
            }
        } else {
            UnavailableNote(message: tr("Ta plage habituelle n’est pas encore connue."), systemImage: "waveform.path.ecg",
                            unlock: tr("14 nuits de référence, dont 3 mesures sur la dernière semaine."))
        }
    }

    private static func usual(_ days: [(day: Date, value: Double)], _ date: Date) -> PersonalBaseline? {
        PersonalBaseline(days, now: date, logarithmic: true, floor: 0.05)
    }

    private func verdict(_ level: PersonalBaseline.Level, _ value: Double, _ usual: PersonalBaseline) -> some View {
        let (title, detail) = switch level {
        case .low: (tr("Sous ta plage habituelle"), reading == nil ? tr("Ta moyenne sur 7 jours est basse : ton corps récupère peut-être encore.") : tr("Ton corps récupère peut-être encore. Une seule nuit ne suffit pas pour conclure."))
        case .usual: (tr("Dans ta plage habituelle"), tr("Rien d’inhabituel : ta récupération suit son cours normal."))
        case .high: (tr("Au-dessus de ta plage habituelle"), tr("C’est en général le signe d’une bonne récupération."))
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Circle().fill(Self.color(usual.place(value))).frame(width: 11, height: 11)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary)
            }
            Text(detail).font(.footnote).foregroundStyle(IWTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("variability-verdict")
    }

    private func scale(_ value: Double, _ usual: PersonalBaseline) -> some View {
        let low = usual.place(usual.band.lowerBound), high = usual.place(usual.band.upperBound), place = usual.place(value)
        return VStack(spacing: 5) {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .topLeading) {
                    // La valeur, au-dessus de son repère, reste dans la largeur.
                    Text(ms(value) + " ms").font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(IWTheme.textPrimary)
                        .fixedSize().position(x: min(width - 26, max(26, width * place)), y: 8)
                    Capsule().fill(LinearGradient(colors: Self.ramp, startPoint: .leading, endPoint: .trailing)).frame(height: 14).offset(y: 24)
                    RoundedRectangle(cornerRadius: 7).strokeBorder(IWTheme.textPrimary, lineWidth: 2)
                        .frame(width: width * (high - low), height: 22).offset(x: width * low, y: 20)
                    Circle().fill(.white).overlay(Circle().strokeBorder(.black.opacity(0.75), lineWidth: 3)).frame(width: 18, height: 18)
                        .position(x: min(width - 9, max(9, width * place)), y: 31)
                    Text(ms(usual.band.lowerBound)).position(x: width * low, y: 52)
                    Text(ms(usual.band.upperBound)).position(x: width * high, y: 52)
                    Text(tr("ton habitude")).position(x: width * (low + high) / 2, y: 52)
                }
                .font(.caption2).monospacedDigit().foregroundStyle(IWTheme.textSecondary)
            }
            .frame(height: 60)
            HStack {
                Label(tr("Moins bien récupéré"), systemImage: "arrow.left").foregroundStyle(Self.ramp[0])
                Spacer()
                HStack(spacing: 4) { Text(tr("Mieux récupéré")); Image(systemName: "arrow.right") }.foregroundStyle(Self.ramp[5])
            }
            .font(.caption.weight(.semibold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr(grouped: "Variabilité cardiaque \(ms(value)) millisecondes. Plage habituelle de \(ms(usual.band.lowerBound)) à \(ms(usual.band.upperBound)). Plus c’est haut, mieux c’est."))
        .accessibilityIdentifier("variability-range")
    }

    /// Un point par nuit, coloré comme l'échelle, sur la bande habituelle.
    @ViewBuilder private func nights(_ days: ArraySlice<(day: Date, value: Double)>, _ usual: PersonalBaseline) -> some View {
        if days.count >= 3 {
            Text(tr("Tes dernières nuits")).font(.subheadline.weight(.semibold)).foregroundStyle(IWTheme.textPrimary).padding(.top, 4)
            Chart {
                RectangleMark(yStart: .value(tr("Bas"), usual.band.lowerBound), yEnd: .value(tr("Haut"), usual.band.upperBound)).foregroundStyle(IWTheme.textSecondary.opacity(0.16))
                ForEach(Array(days), id: \.day) { day in
                    LineMark(x: .value(tr("Nuit"), day.day), y: .value("ms", day.value)).foregroundStyle(IWTheme.textSecondary.opacity(0.35)).interpolationMethod(.monotone)
                    PointMark(x: .value(tr("Nuit"), day.day), y: .value("ms", day.value)).foregroundStyle(Self.color(usual.place(day.value))).symbolSize(42)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisValueLabel(format: .dateTime.locale(.app).day().month(.defaultDigits)).font(.caption2) } }
            .frame(height: 140)
            .accessibilityElement(children: .ignore).accessibilityLabel(tr(grouped: "Variabilité cardiaque sur \(days.count) nuits"))
            Text(tr("Zone grise : ta plage habituelle, calculée sur tes 60 jours précédents.")).font(.caption).foregroundStyle(IWTheme.textSecondary)
        }
    }
}
