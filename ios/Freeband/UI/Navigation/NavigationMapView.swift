import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Live Apple Maps view centered on the user's current GPS position.
struct NavigationMapView: View {
    @StateObject private var location = NavigationLocationManager()
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        ZStack(alignment: .top) {
            Map(position: $position) {
                UserAnnotation()
            }
            .mapStyle(.standard(elevation: .realistic))
            .mapControls {
                MapUserLocationButton()
                MapCompass()
                MapScaleView()
            }
            .ignoresSafeArea(edges: .top)

            if location.isDenied {
                permissionBanner
                    .padding(.horizontal, FBSpace.gutter)
                    .padding(.top, FBSpace.s)
            }
        }
        .onAppear {
            location.start()
        }
        .onDisappear {
            location.stop()
        }
    }

    private var permissionBanner: some View {
        Card(padding: FBSpace.s) {
            HStack(spacing: FBSpace.s) {
                Image(systemName: "location.slash.fill")
                    .foregroundStyle(.low)
                    .accessibilityHidden(true)
                Text("Location access is off. Enable it in Settings to show your position on the map.")
                    .textStyle(.subhead)
                    .foregroundStyle(.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: FBSpace.xs)
                Button(String(localized: "Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.fbTertiary)
            }
        }
    }
}

/// Manages When-In-Use GPS updates for the Navigation map tab.
@MainActor
private final class NavigationLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus

    private let manager = CLLocationManager()
    private var isActive = false

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        isActive = true
        authorizationStatus = manager.authorizationStatus
        switch authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    func stop() {
        isActive = false
        manager.stopUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            guard self.isActive else { return }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.startUpdatingLocation()
            } else {
                self.manager.stopUpdatingLocation()
            }
        }
    }
}
