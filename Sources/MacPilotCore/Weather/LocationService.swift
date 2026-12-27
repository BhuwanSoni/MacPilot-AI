import CoreLocation
import Foundation

@MainActor
final class LocationService: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var coordinate: CLLocationCoordinate2D?
    @Published private(set) var locationName: String?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLocating = false

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func requestCurrentLocation() {
        errorMessage = nil
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorized, .authorizedAlways:
            isLocating = true
            manager.requestLocation()
        case .denied, .restricted:
            errorMessage = "Location access is disabled. Enable it in System Settings > Privacy & Security > Location Services."
        @unknown default:
            errorMessage = "Location authorization is unavailable."
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        if manager.authorizationStatus == .authorized || manager.authorizationStatus == .authorizedAlways {
            requestCurrentLocation()
        } else if manager.authorizationStatus == .denied {
            errorMessage = "Location access was denied. You can still choose a city manually."
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        coordinate = location.coordinate
        isLocating = false
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, error in
            Task { @MainActor in
                guard let self else { return }
                if let placemark = placemarks?.first {
                    let locality = placemark.locality ?? placemark.subAdministrativeArea ?? placemark.name ?? "Current Location"
                    let region = placemark.administrativeArea
                    self.locationName = region.map { "\(locality), \($0)" } ?? locality
                } else {
                    self.locationName = "Current Location"
                    if let error { self.errorMessage = "Could not resolve a place name: \(error.localizedDescription)" }
                }
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        isLocating = false
        errorMessage = error.localizedDescription
    }
}
