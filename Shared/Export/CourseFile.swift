import Foundation

/// Import de parcours uniquement. Aucun échantillon de santé n'est créé.
public final class CourseFile: NSObject, XMLParserDelegate {
    public enum Failure: Error { case unreadable, invalidTrack }
    private var points: [CoursePin] = []
    private var current: CoursePin?
    private var value = ""
    private var tracks = 0

    public static func read(data: Data) throws -> [CoursePin] {
        guard data.count <= 16_000_000, let text = String(data: data, encoding: .utf8),
              !text.localizedCaseInsensitiveContains("<!DOCTYPE") else { throw Failure.unreadable }
        let parser = XMLParser(data: data)
        let delegate = CourseFile()
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        guard parser.parse(), delegate.points.count >= 2, delegate.tracks <= 1 else { throw Failure.invalidTrack }
        return delegate.points
    }
    public func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                       attributes attrs: [String : String] = [:]) {
        value = ""
        switch name {
        case "trkseg", "rte", "Track": tracks += 1
        case "trkpt", "rtept", "Trackpoint":
            current = CoursePin(Double(attrs["lat"] ?? "") ?? .nan, Double(attrs["lon"] ?? "") ?? .nan)
        default: break
        }
    }
    public func parser(_ parser: XMLParser, foundCharacters string: String) { value += string }
    public func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let number = Double(value.trimmingCharacters(in: .whitespacesAndNewlines))
        switch name {
        case "LatitudeDegrees": current?.latitude = number ?? .nan
        case "LongitudeDegrees": current?.longitude = number ?? .nan
        case "ele", "AltitudeMeters": current?.elevation = number
        case "trkpt", "rtept", "Trackpoint":
            guard let pin = current, pin.valid, points.count < 100_000 else { parser.abortParsing(); return }
            points.append(pin)
            current = nil
        default: break
        }
    }
    public static func gpx(_ pins: [CoursePin]) -> String {
        let body = pins.map { pin in
            let elevation = pin.elevation.map { "<ele>\($0)</ele>" } ?? ""
            return "<trkpt lat=\"\(pin.latitude)\" lon=\"\(pin.longitude)\">\(elevation)</trkpt>"
        }.joined()
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="iWorkout" xmlns="http://www.topografix.com/GPX/1/1"><trk><trkseg>\(body)</trkseg></trk></gpx>
        """
    }
    public static func tcx(_ course: CoursePlan) -> String {
        let body = course.pins.enumerated().map { i,pin in
            let altitude = pin.elevation.map { "<AltitudeMeters>\($0)</AltitudeMeters>" } ?? ""
            return "<Trackpoint><Position><LatitudeDegrees>\(pin.latitude)</LatitudeDegrees><LongitudeDegrees>\(pin.longitude)</LongitudeDegrees></Position>\(altitude)<DistanceMeters>\(course.meters[i])</DistanceMeters></Trackpoint>"
        }.joined()
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2"><Courses><Course><Name>iWorkout</Name><Track>\(body)</Track></Course></Courses></TrainingCenterDatabase>
        """
    }
}
