import CoreLocation
import EmberCore

/// Finds where this Mac is, if asked to, for exact sunrise and sunset times. Without it they are
/// estimated from the time zone. The position is only kept on this Mac, rounded to about a kilometer.
@MainActor
final class LocationFinder: NSObject, CLLocationManagerDelegate {
    enum State { case off, searching, on, denied }

    /// The place is nil while there is only the time zone to go by.
    var changed: ((State, Place?) -> Void)?
    private var state = State.off
    /// Only made when used, so that nothing asks for permission by itself.
    private var manager: CLLocationManager?
    private static let key = "place"

    private var saved: Place? {
        get { UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Place.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key) }
    }

    /// Uses the last known place, and looks again in case the Mac moved.
    func start() {
        guard saved != nil else { return report(state) }
        report(.on)
        search()
    }

    func toggle() {
        if state == .on || state == .searching {
            manager = nil
            saved = nil
            report(.off)
        } else {
            report(.searching)
            search()
        }
    }

    private func report(_ s: State) {
        state = s
        changed?(s, saved)
    }

    private func search() {
        if manager != nil { return proceed() }
        let m = CLLocationManager()
        manager = m
        m.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        m.delegate = self // Answers with the current permission right away.
    }

    private func proceed() {
        guard let m = manager else { return }
        switch m.authorizationStatus {
        case .notDetermined: m.requestWhenInUseAuthorization()
        case .denied, .restricted:
            manager = nil
            saved = nil
            report(.denied)
        default: m.requestLocation()
        }
    }

    private func found(_ latitude: Double, _ longitude: Double) {
        guard manager != nil else { return }
        saved = Place(latitude: (latitude * 100).rounded() / 100, longitude: (longitude * 100).rounded() / 100)
        report(.on)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        MainActor.assumeIsolated { proceed() }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let c = locations.last?.coordinate else { return }
        MainActor.assumeIsolated { found(c.latitude, c.longitude) }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { if state == .searching { report(.off) } }
    }
}
