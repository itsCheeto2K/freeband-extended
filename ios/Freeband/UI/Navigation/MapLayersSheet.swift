import SwiftUI

/// Google Maps-inspired bottom sheet for choosing MapKit base map styles and supported detail layers.
struct MapLayersSheet: View {
    @ObservedObject var preferences: MapPreferences
    var isLookAroundLoading: Bool = false
    var lookAroundMessage: String?
    var onTapLookAround: () -> Void
    var onClose: () -> Void

    private let styleColumns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)
    private let layerColumns = [GridItem(.adaptive(minimum: 74, maximum: 92), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header with close button
            HStack {
                Text("Loại bản đồ")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(MapSearchTheme.chipText)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(MapSearchTheme.chipText)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(MapLayersTheme.closeButtonFill))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Đóng"))
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 16)

            // Section 1: Base map styles (3-column grid)
            LazyVGrid(columns: styleColumns, spacing: 16) {
                ForEach(MapStyleOption.allCases) { option in
                    let isSelected = preferences.styleOption == option
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            preferences.styleOption = option
                        }
                    } label: {
                        VStack(spacing: 8) {
                            MapStyleThumbnail(option: option)
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? MapLayersTheme.tealAccent : MapSearchTheme.divider,
                                            lineWidth: isSelected ? 2.5 : 1
                                        )
                                )
                            Text(option.title)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? MapLayersTheme.tealAccent : MapSearchTheme.chipText)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)

            Divider()
                .overlay(MapSearchTheme.divider)
                .padding(.horizontal, 20)

            // Section 2: Map details (adaptive 4-column grid on iPhone)
            Text("Chi tiết bản đồ")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(MapSearchTheme.chipText)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 14)

            LazyVGrid(columns: layerColumns, spacing: 16) {
                ForEach(MapLayerOption.allCases) { layer in
                    let isEnabled = preferences.isEnabled(layer)
                    Button {
                        if layer == .lookAround {
                            onTapLookAround()
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                preferences.toggle(layer)
                            }
                        }
                    } label: {
                        VStack(spacing: 8) {
                            ZStack {
                                MapLayerThumbnail(layer: layer, isEnabled: isEnabled)
                                if layer == .lookAround && isLookAroundLoading {
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .fill(Color.black.opacity(0.45))
                                    ProgressView()
                                        .tint(.white)
                                }
                            }
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(
                                        isEnabled ? MapLayersTheme.tealAccent : MapSearchTheme.divider,
                                        lineWidth: isEnabled ? 2.5 : 1
                                    )
                            )
                            Text(layer.title)
                                .font(.system(size: 12.5, weight: isEnabled ? .semibold : .medium))
                                .foregroundStyle(isEnabled ? MapLayersTheme.tealAccent : MapSearchTheme.chipText)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isEnabled ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)

            if let lookAroundMessage {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(MapLayersTheme.tealAccent)
                    Text(lookAroundMessage)
                        .font(.system(size: 12.5))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
            }

            if !preferences.styleOption.supportsTraffic && preferences.showsTraffic {
                HStack(spacing: 8) {
                    Image(systemName: "car.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(MapLayersTheme.tealAccent)
                    Text("Lớp giao thông chỉ hiển thị ở chế độ Mặc định hoặc Kết hợp.")
                        .font(.system(size: 12))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }

            Spacer(minLength: 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(MapLayersTheme.sheetBackground.ignoresSafeArea())
        .presentationDetents([.fraction(0.56), .medium])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .presentationBackground(MapLayersTheme.sheetBackground)
    }
}

// MARK: - Original SwiftUI Mini-Map Thumbnails

private struct MapStyleThumbnail: View {
    let option: MapStyleOption

    var body: some View {
        ZStack {
            switch option {
            case .standard:
                Color(hex: 0x2F3B4A)
                // Park block
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(hex: 0x2E5D47))
                    .frame(width: 24, height: 22)
                    .offset(x: -14, y: 12)
                // Water edge
                Path { p in
                    p.move(to: CGPoint(x: 38, y: 0))
                    p.addQuadCurve(to: CGPoint(x: 64, y: 34), control: CGPoint(x: 42, y: 24))
                    p.addLine(to: CGPoint(x: 64, y: 0))
                    p.closeSubpath()
                }
                .fill(Color(hex: 0x2C5F8A))
                // Roads
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 26))
                    p.addLine(to: CGPoint(x: 64, y: 40))
                    p.move(to: CGPoint(x: 24, y: 0))
                    p.addLine(to: CGPoint(x: 36, y: 64))
                }
                .stroke(Color(hex: 0xD8DEE6).opacity(0.8), lineWidth: 3)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 26))
                    p.addLine(to: CGPoint(x: 64, y: 40))
                }
                .stroke(Color(hex: 0xE6B86A).opacity(0.9), lineWidth: 1.5)

            case .imagery:
                LinearGradient(
                    colors: [Color(hex: 0x1F3B2F), Color(hex: 0x2B4C3D), Color(hex: 0x1A2E28)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(Color(hex: 0x3E6B4F).opacity(0.65))
                    .frame(width: 34, height: 34)
                    .offset(x: -14, y: -10)
                Circle()
                    .fill(Color(hex: 0x193C5C).opacity(0.85))
                    .frame(width: 32, height: 32)
                    .offset(x: 22, y: 18)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(hex: 0x6F7E73).opacity(0.5))
                    .frame(width: 14, height: 10)
                    .rotationEffect(.degrees(18))
                    .offset(x: 10, y: -8)

            case .hybrid:
                LinearGradient(
                    colors: [Color(hex: 0x1F3B2F), Color(hex: 0x1C3A4F)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 22))
                    p.addLine(to: CGPoint(x: 64, y: 38))
                    p.move(to: CGPoint(x: 28, y: 0))
                    p.addLine(to: CGPoint(x: 20, y: 64))
                }
                .stroke(Color(hex: 0xF1C46F), lineWidth: 2.5)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.88))
                    .frame(width: 26, height: 4)
                    .offset(x: 6, y: -12)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.75))
                    .frame(width: 20, height: 3.5)
                    .offset(x: -10, y: 18)
            }
        }
    }
}

private struct MapLayerThumbnail: View {
    let layer: MapLayerOption
    let isEnabled: Bool

    var body: some View {
        ZStack {
            switch layer {
            case .traffic:
                Color(hex: 0x26292E)
                Path { p in
                    p.move(to: CGPoint(x: 8, y: 56))
                    p.addLine(to: CGPoint(x: 34, y: 30))
                }
                .stroke(Color(hex: 0x34C759), lineWidth: 5)
                Path { p in
                    p.move(to: CGPoint(x: 34, y: 30))
                    p.addLine(to: CGPoint(x: 46, y: 18))
                }
                .stroke(Color(hex: 0xFFCC00), lineWidth: 5)
                Path { p in
                    p.move(to: CGPoint(x: 46, y: 18))
                    p.addLine(to: CGPoint(x: 56, y: 8))
                }
                .stroke(Color(hex: 0xFF3B30), lineWidth: 5)
                Image(systemName: "car.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .offset(x: -14, y: -14)

            case .buildings3D:
                LinearGradient(
                    colors: [Color(hex: 0x263241), Color(hex: 0x1D2530)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                HStack(alignment: .bottom, spacing: 3) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(hex: 0x5B7B99))
                        .frame(width: 12, height: 22)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(hex: 0x7BA4C7))
                        .frame(width: 14, height: 34)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(hex: 0x4E6A85))
                        .frame(width: 12, height: 18)
                }
                .offset(y: 6)

            case .pointsOfInterest:
                Color(hex: 0x28323B)
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color(hex: 0xFF8A65))
                    .offset(x: -12, y: -10)
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(hex: 0x4DD0E1))
                    .offset(x: 14, y: 6)
                Image(systemName: "bag.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: 0xA5D6A7))
                    .offset(x: -8, y: 15)

            case .lookAround:
                LinearGradient(
                    colors: [Color(hex: 0x1D3B4A), Color(hex: 0x2B5876)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "binoculars.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.95))
            }
        }
        .opacity(layer == .lookAround || isEnabled ? 1.0 : 0.92)
    }
}
