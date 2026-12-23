import Foundation

/// Importe une activité de l'app Santé comme séance iWorkout complète.
/// Seules les données réellement présentes dans HealthKit sont utilisées ;
/// les champs absents restent nil ou vides (jamais inventés).
/// L'identifiant de la séance est celui de l'échantillon HealthKit :
/// l'import est donc idempotent (une même activité n'est jamais importée deux fois).
public enum HealthWorkoutImporter {

    /// Valeur de `sourceDevice` des séances importées (affichée dans le détail).
    public static let sourceDevice = "healthkit-import"

    /// Version de l'importateur :
    /// - 1 (IW-UI-01-C02) : séries complètes + métadonnées ;
    /// - 2 (IW-UI-01-C04) : statistiques de puissance réelles, cadence fenêtrée
    ///   et clés météo officielles HealthKit (base du backfill historique).
    public static let importerVersion = 5

    /// Renvoie nil si l'activité ne contient rien d'exploitable
    /// (ni distance, ni tracé GPS, ni identifiant valide).
    public static func session(from workout: HealthWorkout, zones: HeartRateZones) -> RunningSession? {
        var result: RunningSession?
        let hasContent = (workout.distanceMeters ?? 0) > 0 || workout.routePoints.count >= 2
        if hasContent, let id = UUID(uuidString: workout.id) {
            let endDate = workout.endDate
            var session = RunningSession(id: id, startDate: workout.startDate, endDate: endDate, sourceDevice: Self.sourceDevice)
            session.totalDuration = workout.elapsedDuration
            session.activeDuration = workout.duration
            session.pauses = workout.pauseIntervals ?? []
            session.distanceMeters = workout.distanceMeters ?? 0
            session.gpsPoints = workout.routePoints
            session.heartRateSamples = workout.heartRateSamples
            session.avgHeartRate = workout.avgHeartRate
            session.maxHeartRate = workout.maxHeartRate
            session.minHeartRate = workout.minHeartRate
            session.activeEnergyIntervals = workout.activeEnergyIntervals
            session.activeEnergyKcal = workout.activeEnergyKcal
            session.totalEnergyKcal = workout.totalEnergyKcal
            session.activityTypeName = workout.activityTypeName
            session.heartRateZones = zones
            session.zoneSeconds = ZoneCalculator.accumulate_zone_seconds(
                heart_rate_samples: workout.heartRateSamples,
                zones: zones,
                end: endDate,
                start: workout.startDate,
                pauses: session.pauses
            )
            session.dataSource = "healthkit-import"
            session.name = "Importée depuis \(workout.sourceName)"
            // Allure instantanée dérivée de la vitesse GPS du tracé (points aberrants écartés).
            if workout.routePoints.count >= 2 || workout.distanceSamples.count >= 2 {
                let distance = workout.distanceSamples.count >= 2 ? workout.distanceSamples : TrackSeries.cumulative_distance_samples(from: workout.routePoints)
                session.paceSamples = TrackSeries.distance_pace_samples(distance, pauses: session.pauses)
            }
            // VO2max calculé par la source pour cette activité (mesure réelle, horodatée à la fin de l'effort).
            if let vo2max = workout.vo2maxMlPerKgMin, let date = workout.vo2maxSampleDate {
                session.vo2maxAtDate = VO2maxInfo(valueMlPerKgMin: vo2max, sampleDate: date, source: "healthkit")
            }
            // IW-UI-01-C02 : séries HealthKit réellement lues (vides si non fournies).
            session.runningSpeedSamples = workout.runningSpeedSamples
            session.powerSamples = workout.powerSamples
            session.strideLengthSamples = workout.strideLengthSamples
            session.groundContactTimeMsSamples = workout.groundContactTimeMsSamples
            session.verticalOscillationCmSamples = workout.verticalOscillationCmSamples
            session.hkElevationAscendedMeters = workout.elevationGainMeters
            session.hkElevationDescendedMeters = workout.elevationLossMeters
            session.distanceSamples = workout.distanceSamples
            session.importerVersion = Self.importerVersion
            // Statistiques de puissance RÉELLES depuis la série runningPower
            // (IW-UI-01-C04 §7) ; jamais inventées si la série est vide.
            if !workout.powerSamples.isEmpty {
                session.avgPower = RunningMath.covered_statistics(samples: workout.powerSamples, start: session.startDate,
                    end: session.endDate, pauses: session.pauses).mean
                    ?? RunningMath.mean(workout.powerSamples.map(\.value).filter { $0.isFinite && $0 >= 0 })
                session.maxPower = workout.powerSamples.map(\.value).filter { $0.isFinite && $0 >= 0 }.max()
            }
            // Pas cumulés réels + statistiques ; cadence DÉRIVÉE par fenêtres de
            // 60 s (IW-UI-01-C04 §8 : pas/minute réels, aucun pic sur intervalle
            // court), jamais présentée comme une mesure directe.
            session.stepCountSamples = workout.stepCountSamples
            if !workout.stepCountSamples.isEmpty { session.stepCountSource = .healthKit }
            session.totalSteps = workout.totalSteps ?? workout.stepCountSamples.last?.value
            session.avgCadence = CadenceCalculator.average_spm(totalSteps: session.totalSteps, activeSeconds: session.activeDuration)
            let cadence = SampleSeriesMath.cadence_series_windowed(workout.stepCountSamples, sessionStart: workout.startDate, pauses: session.pauses)
            if !cadence.isEmpty {
                session.cadenceSamples = cadence
                let cadenceValues = cadence.map(\.value)
                session.avgCadence = CadenceCalculator.average_spm(totalSteps: session.totalSteps, activeSeconds: session.activeDuration) ?? RunningMath.mean(cadenceValues)
                session.maxCadence = cadenceValues.max()
                session.minCadence = cadenceValues.min()
            }
            if !workout.strideLengthSamples.isEmpty {
                session.avgStepLengthMeters = RunningMath.mean(workout.strideLengthSamples.map(\.value))
            }
            // Météo déclarée par la source : utilisée s'il n'y a aucune observation enregistrée.
            if session.weather.isEmpty, let weatherMetadata = workout.weatherMetadata {
                session.weather = [weatherMetadata]
            }
            // Nom et commentaire déclarés par la source (remplacent le nom générique).
            if let name = workout.name {
                session.name = name
            }
            if let comment = workout.comment {
                session.comment = comment
            }
            result = session
        }
        return result
    }

    /// Les statistiques de course ne doivent dépendre ni du scroll ni des
    /// autres sports. La séance locale détaillée prime sur un résumé Santé.
    /// Les résumés temporaires ne sont JAMAIS écrits dans SessionStore.
    public static func statistics_sessions(local: [RunningSession], summaries: [HealthWorkout]) -> [RunningSession] {
        func isRun(_ name: String) -> Bool {
            name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("course")
        }
        var result: [RunningSession] = []
        var ids: Set<UUID> = []
        let summariesByID = Dictionary(summaries.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        for session in local.sorted(by: {
            // Si une séance iWorkout et sa copie importée coexistent, iWorkout prime.
            let leftImported = $0.sourceDevice == sourceDevice
            let rightImported = $1.sourceDevice == sourceDevice
            if leftImported != rightImported { return !leftImported }
            return $0.revision > $1.revision
        }) where isRun(session.activityTypeName) {
            let healthID = session.healthKitUUID.flatMap { UUID(uuidString: $0) }
            guard !ids.contains(session.id), healthID.map({ !ids.contains($0) }) ?? true else { continue }
            ids.insert(session.id)
            if let healthID { ids.insert(healthID) }
            var enriched = session
            if enriched.vo2maxAtDate == nil,
               let summary = summariesByID[(session.healthKitUUID ?? session.id.uuidString).lowercased()],
               let value = summary.vo2maxMlPerKgMin, let date = summary.vo2maxSampleDate {
                enriched.vo2maxAtDate = VO2maxInfo(valueMlPerKgMin: value, sampleDate: date, source: "healthkit")
            }
            result.append(enriched)
        }
        for workout in summaries where isRun(workout.activityTypeName) {
            guard let id = UUID(uuidString: workout.id), ids.insert(id).inserted,
                  workout.duration.isFinite, workout.duration > 0 else { continue }
            var summary = RunningSession(id: id, startDate: workout.startDate, endDate: workout.endDate, sourceDevice: sourceDevice)
            summary.activityTypeName = workout.activityTypeName
            summary.activeDuration = workout.duration
            summary.distanceMeters = workout.distanceMeters.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? 0
            summary.avgHeartRate = workout.avgHeartRate
            summary.maxHeartRate = workout.maxHeartRate
            summary.minHeartRate = workout.minHeartRate
            summary.activeEnergyKcal = workout.activeEnergyKcal
            if let value = workout.vo2maxMlPerKgMin, let date = workout.vo2maxSampleDate {
                summary.vo2maxAtDate = VO2maxInfo(valueMlPerKgMin: value, sampleDate: date, source: "healthkit")
            }
            summary.dataSource = "healthkit-summary"
            result.append(summary)
        }
        return result.sorted { $0.startDate > $1.startDate }
    }

    /// Enrichissement de consultation des anciens imports. Ne modifie pas le
    /// stockage et conserve les données existantes si Santé ne fournit rien.
    public static func detailed_preview(_ session: RunningSession, workout: HealthWorkout) -> RunningSession {
        guard session.sourceDevice == sourceDevice, session.id.uuidString.caseInsensitiveCompare(workout.id) == .orderedSame else { return session }
        var copy = session
        if workout.heartRateSamples.count > copy.heartRateSamples.count { copy.heartRateSamples = workout.heartRateSamples }
        if workout.runningSpeedSamples.count > copy.runningSpeedSamples.count { copy.runningSpeedSamples = workout.runningSpeedSamples }
        if workout.powerSamples.count > copy.powerSamples.count {
            copy.powerSamples = workout.powerSamples
            copy.avgPower = RunningMath.covered_statistics(samples: copy.powerSamples, start: copy.startDate, end: copy.endDate, pauses: copy.pauses).mean
            copy.maxPower = copy.powerSamples.map(\.value).filter { $0.isFinite && $0 >= 0 }.max()
        }
        if workout.strideLengthSamples.count > copy.strideLengthSamples.count {
            copy.strideLengthSamples = workout.strideLengthSamples
            copy.avgStepLengthMeters = RunningMath.mean(copy.strideLengthSamples.map(\.value))
        }
        if workout.groundContactTimeMsSamples.count > copy.groundContactTimeMsSamples.count { copy.groundContactTimeMsSamples = workout.groundContactTimeMsSamples }
        if workout.verticalOscillationCmSamples.count > copy.verticalOscillationCmSamples.count { copy.verticalOscillationCmSamples = workout.verticalOscillationCmSamples }
        if workout.distanceSamples.count > copy.distanceSamples.count {
            copy.distanceSamples = workout.distanceSamples
            copy.paceSamples = TrackSeries.distance_pace_samples(copy.distanceSamples, pauses: copy.pauses)
        }
        if workout.stepCountSamples.count >= copy.stepCountSamples.count && !workout.stepCountSamples.isEmpty {
            copy.stepCountSamples = workout.stepCountSamples
            copy.stepCountSource = .healthKit
            copy.totalSteps = copy.stepCountSamples.last?.value
        }
        if let total = workout.totalSteps, total.isFinite, total >= 0 {
            copy.totalSteps = total
        }
        // Les anciens imports peuvent porter une cadence estimée depuis la
        // longueur de pas. Ne pas la présenter comme une mesure HealthKit.
        copy.cadenceSamples = SampleSeriesMath.cadence_series_windowed(copy.stepCountSamples, sessionStart: copy.startDate, pauses: copy.pauses)
        copy.avgCadence = CadenceCalculator.average_spm(totalSteps: copy.totalSteps, activeSeconds: copy.activeDuration) ?? RunningMath.mean(copy.cadenceSamples.map(\.value))
        copy.minCadence = copy.cadenceSamples.map(\.value).min()
        copy.maxCadence = copy.cadenceSamples.map(\.value).max()
        return copy
    }

    /// Enrichissement d'une séance importée EXISTANTE depuis l'activité HealthKit
    /// relue (backfill historique, IW-UI-01-C04 §7/§8/§10/§12). Règles :
    /// - les champs déjà renseignés ne sont JAMAIS écrasés ;
    /// - la cadence est re-dérivée par fenêtres de 60 s quand les pas cumulés existent ;
    /// - les statistiques de puissance sont recalculées sur la série réelle ;
    /// - v3 : dates/pauses réelles et métadonnées typées ; les données existantes
    ///   ne sont remplacées que lorsque la source fournit une valeur autoritaire.
    public static func apply_enrichment(workout: HealthWorkout, to session: inout RunningSession) {
        if let intervals = workout.activeEnergyIntervals, !intervals.isEmpty { session.activeEnergyIntervals = intervals }
        if let total = workout.totalEnergyKcal { session.totalEnergyKcal = total }
        if let active = workout.activeEnergyKcal { session.activeEnergyKcal = active }
        if workout.recordedEndDate != nil {
            session.endDate = workout.endDate
            session.totalDuration = workout.elapsedDuration
            session.activeDuration = workout.duration
        }
        if let pauses = workout.pauseIntervals {
            session.pauses = pauses
        }
        if let value = workout.vo2maxMlPerKgMin, let date = workout.vo2maxSampleDate {
            session.vo2maxAtDate = VO2maxInfo(valueMlPerKgMin: value, sampleDate: date, source: "healthkit")
        }
        if !session.heartRateSamples.isEmpty {
            session.zoneSeconds = ZoneCalculator.accumulate_zone_seconds(
                heart_rate_samples: session.heartRateSamples, zones: session.heartRateZones,
                end: session.endDate, start: session.startDate, pauses: session.pauses
            )
        }
        // Dénivelé déclaré par la source (priorité absolue dans l'analyse).
        if session.hkElevationAscendedMeters == nil {
            session.hkElevationAscendedMeters = workout.elevationGainMeters
        }
        if session.hkElevationDescendedMeters == nil {
            session.hkElevationDescendedMeters = workout.elevationLossMeters
        }
        // Séries réellement lues dans HealthKit (complétion des vides).
        if session.powerSamples.isEmpty, !workout.powerSamples.isEmpty {
            session.powerSamples = workout.powerSamples
        }
        if session.runningSpeedSamples.isEmpty, !workout.runningSpeedSamples.isEmpty {
            session.runningSpeedSamples = workout.runningSpeedSamples
        }
        if session.strideLengthSamples.isEmpty, !workout.strideLengthSamples.isEmpty {
            session.strideLengthSamples = workout.strideLengthSamples
        }
        if session.groundContactTimeMsSamples.isEmpty, !workout.groundContactTimeMsSamples.isEmpty {
            session.groundContactTimeMsSamples = workout.groundContactTimeMsSamples
        }
        if session.verticalOscillationCmSamples.isEmpty, !workout.verticalOscillationCmSamples.isEmpty {
            session.verticalOscillationCmSamples = workout.verticalOscillationCmSamples
        }
        if !workout.stepCountSamples.isEmpty {
            session.stepCountSamples = workout.stepCountSamples
            session.stepCountSource = .healthKit
        }
        if let total = workout.totalSteps, total.isFinite, total > 0 {
            session.totalSteps = total
        } else if let lastStep = session.stepCountSamples.last {
            session.totalSteps = lastStep.value
        }
        // Statistiques de puissance RÉELLES (jamais inventées si la série est vide).
        if !session.powerSamples.isEmpty {
            session.avgPower = RunningMath.covered_statistics(samples: session.powerSamples, start: session.startDate,
                    end: session.endDate, pauses: session.pauses).mean
                    ?? RunningMath.mean(session.powerSamples.map(\.value).filter { $0.isFinite && $0 >= 0 })
            session.maxPower = session.powerSamples.map(\.value).filter { $0.isFinite && $0 >= 0 }.max()
        }
        session.avgCadence = CadenceCalculator.average_spm(totalSteps: session.totalSteps, activeSeconds: session.activeDuration) ?? session.avgCadence
        // Cadence fenêtrée (pas/minute réels) : remplace la dérivation par intervalles.
        if session.stepCountSamples.count >= 2 {
            let cadence = SampleSeriesMath.cadence_series_windowed(session.stepCountSamples, sessionStart: session.startDate, pauses: session.pauses)
            if !cadence.isEmpty {
                session.cadenceSamples = cadence
                let cadenceValues = cadence.map(\.value)
                session.avgCadence = CadenceCalculator.average_spm(totalSteps: session.totalSteps, activeSeconds: session.activeDuration) ?? RunningMath.mean(cadenceValues)
                session.maxCadence = cadenceValues.max()
                session.minCadence = cadenceValues.min()
            }
        }
        // Humidité : complétion champ par champ depuis les métadonnées officielles.
        if session.weather.isEmpty, let weather = workout.weatherMetadata {
            session.weather = [weather]
        }
        if session.weather.count > 0, let firstWeather = session.weather.first {
            if firstWeather.humidity == nil, let humidity = workout.weatherMetadata?.humidity {
                session.weather[0] = firstWeather.with_humidity(humidity)
            }
        }
        session.importerVersion = Self.importerVersion
    }
}
