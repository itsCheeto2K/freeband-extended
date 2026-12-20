import MapKit
import SwiftUI

/// Full-screen search overlay with auto-focused TextField, saved places, history, and MapKit autocomplete.
struct SearchOverlay: View {
    @ObservedObject var searchModel: MapSearchModel
    var focusOnVoice: Bool = false
    var onClose: () -> Void
    var onSelectResult: (MapPlaceResult?) -> Void

    @FocusState private var isFocused: Bool
    @State private var showVoiceNote = false

    var body: some View {
        VStack(spacing: 0) {
            searchInputBar
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 10)

            if showVoiceNote {
                HStack(spacing: 8) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MapSearchTheme.accent)
                    Text("Nhấn biểu tượng micro trên bàn phím để đọc địa điểm.")
                        .font(.system(size: 13))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
            }

            Divider()
                .overlay(MapSearchTheme.divider)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !searchModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        autocompleteSection
                    } else {
                        savedPlacesSection
                        historySection
                        if searchModel.savedPlaces.isEmpty && searchModel.history.isEmpty {
                            emptyHint
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(MapSearchTheme.overlayBackground.ignoresSafeArea())
        .onAppear {
            showVoiceNote = focusOnVoice
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                isFocused = true
            }
        }
    }

    private var searchInputBar: some View {
        HStack(spacing: 10) {
            Button(action: onClose) {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Quay lại"))

            TextField(
                "",
                text: $searchModel.query,
                prompt: Text("Tìm kiếm ở đây")
                    .foregroundColor(MapSearchTheme.placeholder)
            )
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(MapSearchTheme.chipText)
            .focused($isFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .onSubmit {
                submitQuery()
            }

            if !searchModel.query.isEmpty {
                Button {
                    searchModel.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Xóa"))
            }

            Button {
                showVoiceNote = true
                isFocused = true
            } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(showVoiceNote ? MapSearchTheme.accent : MapSearchTheme.chipText)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Tìm kiếm bằng giọng nói"))
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .background(
            Capsule(style: .continuous)
                .fill(MapSearchTheme.surface)
                .shadow(color: MapSearchTheme.shadow, radius: 8, x: 0, y: 2)
        )
    }

    // MARK: - Sections

    private var autocompleteSection: some View {
        Group {
            if searchModel.completions.isEmpty {
                Button(action: submitQuery) {
                    rowView(
                        icon: "magnifyingglass",
                        title: searchModel.query,
                        subtitle: "Tìm trong khu vực bản đồ hiện tại"
                    )
                }
                .buttonStyle(.plain)
            } else {
                ForEach(Array(searchModel.completions.enumerated()), id: \.offset) { _, item in
                    Button {
                        isFocused = false
                        searchModel.search(completion: item) {
                            onSelectResult(searchModel.selectedPlace)
                            onClose()
                        }
                    } label: {
                        rowView(
                            icon: "mappin.circle.fill",
                            title: item.title,
                            subtitle: item.subtitle
                        )
                    }
                    .buttonStyle(.plain)
                    rowDivider
                }
            }
        }
    }

    private var savedPlacesSection: some View {
        Group {
            if !searchModel.savedPlaces.isEmpty {
                sectionHeader("Địa điểm đã lưu")
                ForEach(searchModel.savedPlaces) { place in
                    Button {
                        isFocused = false
                        searchModel.selectStoredPlace(place)
                        onSelectResult(searchModel.selectedPlace)
                        onClose()
                    } label: {
                        rowView(
                            icon: "bookmark.fill",
                            iconColor: MapSearchTheme.accent,
                            title: place.name,
                            subtitle: place.subtitle
                        )
                    }
                    .buttonStyle(.plain)
                    rowDivider
                }
            }
        }
    }

    private var historySection: some View {
        Group {
            if !searchModel.history.isEmpty {
                HStack {
                    sectionHeader("Lịch sử tìm kiếm")
                    Spacer()
                    Button("Xóa") {
                        searchModel.clearHistory()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MapSearchTheme.accent)
                    .padding(.trailing, 16)
                    .padding(.top, 14)
                }

                ForEach(searchModel.history) { entry in
                    HStack(spacing: 0) {
                        Button {
                            isFocused = false
                            searchModel.query = entry.query
                            searchModel.search(query: entry.query) {
                                onSelectResult(searchModel.selectedPlace)
                                onClose()
                            }
                        } label: {
                            rowView(
                                icon: "clock.arrow.circlepath",
                                title: entry.query,
                                subtitle: entry.subtitle
                            )
                        }
                        .buttonStyle(.plain)

                        Button {
                            searchModel.removeHistory(entry)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(MapSearchTheme.secondaryText)
                                .frame(width: 40, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Xóa mục lịch sử"))
                    }
                    rowDivider
                }
            }
        }
    }

    private var emptyHint: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(MapSearchTheme.secondaryText)
            Text("Chưa có lịch sử tìm kiếm")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(MapSearchTheme.chipText)
            Text("Nhập địa chỉ hoặc tên địa điểm để tìm trên bản đồ.")
                .font(.system(size: 13))
                .foregroundStyle(MapSearchTheme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
        .padding(.horizontal, 32)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(MapSearchTheme.secondaryText)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 6)
    }

    private func rowView(
        icon: String,
        iconColor: Color = MapSearchTheme.secondaryText,
        title: String,
        subtitle: String
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 30, height: 30)
                .background(
                    Circle().fill(MapSearchTheme.surface)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(MapSearchTheme.divider)
            .frame(height: 0.5)
            .padding(.leading, 60)
    }

    private func submitQuery() {
        let trimmed = searchModel.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isFocused = false
        searchModel.search(query: trimmed) {
            onSelectResult(searchModel.selectedPlace)
            onClose()
        }
    }
}
