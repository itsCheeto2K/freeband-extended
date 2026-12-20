import CoreLocation
import SwiftUI

/// Bottom sheet showing saved places: search filter, pinned Home/Work, favorites, real GPS distance,
/// edit/delete actions, and direct selection/navigation.
struct SavedPlacesSheet: View {
    @ObservedObject var searchModel: MapSearchModel
    var userLocation: CLLocation?
    var onSelectPlace: (StoredPlace) -> Void
    var onNavigateToPlace: (StoredPlace) -> Void
    var onClose: () -> Void

    @State private var filterText = ""
    @State private var editingPlace: StoredPlace?

    private var filteredPlaces: [StoredPlace] {
        let trimmed = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return searchModel.savedPlaces }
        return searchModel.savedPlaces.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed) ||
            $0.subtitle.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private var pinnedPlaces: [StoredPlace] {
        filteredPlaces
            .filter { $0.label == .home || $0.label == .work }
            .sorted { $0.label.rawValue < $1.label.rawValue }
    }

    private var favoritePlaces: [StoredPlace] {
        filteredPlaces.filter { $0.label == .favorite }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Text("Đã lưu")
                    .font(.system(size: 20, weight: .semibold))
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
            .padding(.bottom, 12)

            if !searchModel.savedPlaces.isEmpty {
                searchField
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }

            Divider()
                .overlay(MapSearchTheme.divider)

            if searchModel.savedPlaces.isEmpty {
                emptyState
            } else if filteredPlaces.isEmpty {
                noMatchesState
            } else {
                List {
                    if !pinnedPlaces.isEmpty {
                        Section {
                            ForEach(pinnedPlaces) { place in
                                placeRow(place)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            }
                        } header: {
                            sectionTitle("Đã ghim")
                        }
                    }

                    if !favoritePlaces.isEmpty {
                        Section {
                            ForEach(favoritePlaces) { place in
                                placeRow(place)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            }
                        } header: {
                            sectionTitle("Địa điểm yêu thích")
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(MapLayersTheme.sheetBackground.ignoresSafeArea())
        .presentationDetents([.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .presentationBackground(MapLayersTheme.sheetBackground)
        .sheet(item: $editingPlace) { place in
            EditSavedPlaceSheet(place: place) { newName, newLabel in
                searchModel.updateSavedPlace(id: place.id, name: newName, label: newLabel)
            } onDelete: {
                searchModel.removeSavedPlace(id: place.id)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(MapSearchTheme.secondaryText)
            TextField(
                "",
                text: $filterText,
                prompt: Text("Tìm trong địa điểm đã lưu").foregroundColor(MapSearchTheme.placeholder)
            )
            .font(.system(size: 15.5))
            .foregroundStyle(MapSearchTheme.chipText)
            if !filterText.isEmpty {
                Button {
                    filterText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Xóa"))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(
            Capsule(style: .continuous)
                .fill(MapSearchTheme.surface)
        )
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(MapSearchTheme.secondaryText)
            .textCase(nil)
    }

    private func placeRow(_ place: StoredPlace) -> some View {
        HStack(spacing: 12) {
            Button {
                onSelectPlace(place)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: place.label.systemImage)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(place.label == .favorite ? MapLayersTheme.tealAccent : MapSearchTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(MapSearchTheme.surface))

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(place.name)
                                .font(.system(size: 15.5, weight: .medium))
                                .foregroundStyle(MapSearchTheme.chipText)
                                .lineLimit(1)
                            if place.label != .favorite {
                                Text(place.label.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(MapSearchTheme.accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(MapSearchTheme.accent.opacity(0.16))
                                    )
                            }
                        }

                        if !place.subtitle.isEmpty {
                            Text(place.subtitle)
                                .font(.system(size: 13))
                                .foregroundStyle(MapSearchTheme.secondaryText)
                                .lineLimit(1)
                        }

                        if let distance = formattedDistance(to: place) {
                            Text(distance)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(MapLayersTheme.tealAccent)
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                onNavigateToPlace(place)
            } label: {
                Image(systemName: "arrow.triangle.turn.up.right.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(MapSearchTheme.accent)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Điều hướng đến \(place.name)"))
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                searchModel.removeSavedPlace(id: place.id)
            } label: {
                Label("Xóa", systemImage: "trash")
            }
            Button {
                editingPlace = place
            } label: {
                Label("Sửa", systemImage: "pencil")
            }
            .tint(MapSearchTheme.accent)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bookmark")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(MapSearchTheme.secondaryText)
            Text("Chưa có địa điểm đã lưu")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(MapSearchTheme.chipText)
            Text("Tìm một địa điểm trên bản đồ rồi nhấn biểu tượng lưu để thêm Nhà, Nơi làm việc hoặc địa điểm yêu thích.")
                .font(.system(size: 13.5))
                .foregroundStyle(MapSearchTheme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 36)
    }

    private var noMatchesState: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(MapSearchTheme.secondaryText)
            Text("Không tìm thấy địa điểm khớp")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(MapSearchTheme.chipText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 32)
    }

    private func formattedDistance(to place: StoredPlace) -> String? {
        guard let userLocation else { return nil }
        let target = CLLocation(latitude: place.latitude, longitude: place.longitude)
        let meters = userLocation.distance(from: target)
        if meters < 1000 {
            return String(format: "%.0f m", meters)
        } else {
            return String(format: "%.1f km", meters / 1000)
        }
    }
}

private struct EditSavedPlaceSheet: View {
    let place: StoredPlace
    var onSave: (String, SavedPlaceLabel) -> Void
    var onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var label: SavedPlaceLabel

    init(
        place: StoredPlace,
        onSave: @escaping (String, SavedPlaceLabel) -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.place = place
        self.onSave = onSave
        self.onDelete = onDelete
        _name = State(initialValue: place.name)
        _label = State(initialValue: place.label)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tên địa điểm") {
                    TextField("Tên hiển thị", text: $name)
                }
                Section("Phân loại") {
                    Picker("Nhãn", selection: $label) {
                        ForEach(SavedPlaceLabel.allCases) { item in
                            Label(item.title, systemImage: item.systemImage)
                                .tag(item)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        Label("Xóa địa điểm đã lưu", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Chỉnh sửa địa điểm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        onSave(name, label)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
