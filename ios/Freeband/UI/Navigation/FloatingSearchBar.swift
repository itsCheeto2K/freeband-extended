import SwiftUI

/// Google Maps iOS Dark Mode-inspired floating capsule search bar placed directly over the map.
struct FloatingSearchBar: View {
    var placeholder: String = "Tìm kiếm ở đây"
    var onTapSearch: () -> Void
    var onTapMic: () -> Void
    var onTapAvatar: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            // App map-pin mark (26pt), original SF Symbol branding
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(MapSearchTheme.accent)
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)

            // Placeholder fills all space between logo and microphone
            Button(action: onTapSearch) {
                Text(placeholder)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(MapSearchTheme.placeholder)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(placeholder))

            // Voice search icon
            Button(action: onTapMic) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Tìm kiếm bằng giọng nói"))

            // Circular user avatar (38pt) with accent border ring
            Button(action: onTapAvatar) {
                ZStack {
                    Circle()
                        .fill(MapSearchTheme.accent.opacity(0.18))
                    Image(systemName: "person.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(MapSearchTheme.chipText)
                }
                .frame(width: 38, height: 38)
                .overlay(
                    Circle()
                        .strokeBorder(MapSearchTheme.accent, lineWidth: 2)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Tài khoản và thiết bị"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: 50)
        .background(
            Capsule(style: .continuous)
                .fill(MapSearchTheme.surface)
                .shadow(color: MapSearchTheme.shadow, radius: 10, x: 0, y: 3)
        )
        .padding(.horizontal, 14)
        .contentShape(Capsule(style: .continuous))
        .onTapGesture(perform: onTapSearch)
    }
}
