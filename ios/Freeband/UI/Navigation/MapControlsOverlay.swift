import SwiftUI

/// Safe-area-aware floating controls arranged in two right-edge groups matching the prototype:
/// - Top group (below Quick Category Chips): Map Layers + Compass
/// - Bottom group (above Bottom Navigation Bar / Place Detail Card): Saved Places + Recenter GPS
struct MapControlsOverlay: View {
    var topOffset: CGFloat
    var bottomOffset: CGFloat
    var cameraHeading: Double
    var showTopGroup: Bool = true
    var showBottomGroup: Bool = true
    var showLayers: Bool = true
    var onTapLayers: () -> Void
    var onTapCompass: () -> Void
    var onTapSaved: () -> Void
    var onTapRecenter: () -> Void

    var body: some View {
        VStack {
            if showTopGroup {
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        if showLayers {
                            MapLayersButton(action: onTapLayers)
                        }
                        MapCompassButton(heading: cameraHeading, action: onTapCompass)
                    }
                    .padding(.trailing, 16)
                    .padding(.top, topOffset)
                }
            }

            Spacer()

            if showBottomGroup {
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        SavedPlacesButton(action: onTapSaved)
                        RecenterLocationButton(action: onTapRecenter)
                    }
                    .padding(.trailing, 16)
                    .padding(.bottom, bottomOffset)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
