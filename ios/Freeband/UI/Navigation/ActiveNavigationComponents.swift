import MapKit
import SwiftUI

/// Top maneuver panel showing turn arrow, distance to turn, instruction, and upcoming step preview.
struct ManeuverPanel: View {
    let instruction: String
    let distanceText: String
    let nextInstruction: String?
    let isRerouting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                Image(systemName: iconForInstruction(instruction))
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.white.opacity(0.16)))

                VStack(alignment: .leading, spacing: 2) {
                    Text(isRerouting ? "Đang tính lại..." : distanceText)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                    Text(instruction.isEmpty ? "Tiếp tục theo lộ trình" : instruction)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(2)
                }

                Spacer(minLength: 4)
            }

            if let nextInstruction, !nextInstruction.isEmpty {
                HStack(spacing: 6) {
                    Text("Sau đó:")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.75))
                    Text(nextInstruction)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .lineLimit(1)
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(PlaceDetailTheme.darkTeal)
                .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 4)
        )
        .padding(.horizontal, 14)
    }

    private func iconForInstruction(_ text: String) -> String {
        let lower = text.lowercased()
        if lower.contains("left") || lower.contains("trái") {
            return "arrow.turn.up.left"
        }
        if lower.contains("right") || lower.contains("phải") {
            return "arrow.turn.up.right"
        }
        if lower.contains("u-turn") || lower.contains("quay đầu") {
            return "arrow.uturn.left"
        }
        return "arrow.up"
    }
}

/// Bottom navigation progress panel with ETA, remaining distance/time, watch status, and Stop button.
struct NavigationProgressPanel: View {
    let remainingTimeText: String
    let remainingDistanceText: String
    let arrivalTimeText: String
    let watchStatus: String?
    let onEnd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(remainingTimeText)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(PlaceDetailTheme.brightTeal)
                    Text("\(remainingDistanceText) · Đến lúc \(arrivalTimeText)")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                }

                Spacer()

                Button(action: onEnd) {
                    Text("Kết thúc")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(height: 38)
                        .background(Capsule(style: .continuous).fill(Color.red.opacity(0.88)))
                }
                .buttonStyle(.plain)
            }

            if let watchStatus {
                HStack(spacing: 6) {
                    Image(systemName: "applewatch")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PlaceDetailTheme.brightTeal)
                    Text(watchStatus)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(PlaceDetailTheme.sheetBackground)
                .shadow(color: Color.black.opacity(0.35), radius: 12, x: 0, y: -3)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }
}

/// Unified Active Navigation overlay used by both Flow A (from Route Preview) and Flow B (Direct Start).
struct ActiveNavigationView: View {
    @ObservedObject var coordinator: NavigationCoordinator
    let onEnd: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if coordinator.mode == .arrived {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(PlaceDetailTheme.brightTeal)
                    Text("Bạn đã đến nơi")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                    if let name = coordinator.destination?.name {
                        Text(name)
                            .font(.system(size: 14.5))
                            .foregroundStyle(Color.white.opacity(0.85))
                    }
                    Button(action: onEnd) {
                        Text("Hoàn tất")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(PlaceDetailTheme.brightTealText)
                            .padding(.horizontal, 24)
                            .frame(height: 38)
                            .background(Capsule(style: .continuous).fill(PlaceDetailTheme.brightTeal))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .padding(.horizontal, 16)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(PlaceDetailTheme.darkTeal)
                        .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 4)
                )
                .padding(.horizontal, 14)
                .padding(.top, 8)
            } else {
                ManeuverPanel(
                    instruction: coordinator.activeManeuver?.rawInstruction ?? coordinator.currentStep?.instructions ?? "",
                    distanceText: NavigationCoordinator.formatDistance(coordinator.distanceToNextTurn),
                    nextInstruction: coordinator.upcomingManeuver?.rawInstruction ?? coordinator.nextStep?.instructions,
                    isRerouting: coordinator.isRerouting
                )
                .padding(.top, 8)
            }

            Spacer()

            if coordinator.mode == .activeNavigation {
                NavigationProgressPanel(
                    remainingTimeText: NavigationCoordinator.formatDuration(coordinator.remainingTime),
                    remainingDistanceText: NavigationCoordinator.formatDistance(coordinator.remainingDistance),
                    arrivalTimeText: NavigationCoordinator.formatArrival(in: coordinator.remainingTime),
                    watchStatus: coordinator.watchNotificationStatus,
                    onEnd: onEnd
                )
            }
        }
    }
}
