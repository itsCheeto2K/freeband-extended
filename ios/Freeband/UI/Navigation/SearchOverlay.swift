import MapKit
import SwiftUI
import UIKit

/// Full-screen search overlay with auto-focused TextField, manual Google Maps link import,
/// saved places, history, and MapKit autocomplete.
struct SearchOverlay: View {
    @ObservedObject var searchModel: MapSearchModel
    var focusOnVoice: Bool = false
    var onClose: () -> Void
    var onSelectResult: (MapPlaceResult?) -> Void
    var onSelectCategory: ((MapQuickCategory) -> Void)? = nil
    var onImportGoogleMaps: ((ExternalLocationImport) -> Void)? = nil
    var onSelectCurrentLocation: (() -> Void)? = nil

    @FocusState private var isFocused: Bool
    @StateObject private var voice = VoiceSearchController()
    @State private var isResolvingLink = false
    @State private var linkImportError: String?

    private let urlResolver = GoogleMapsURLResolver()

    var body: some View {
        VStack(spacing: 0) {
            searchInputBar
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 10)

            if voice.isListening {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                    Text("Đang nghe tiếng Việt... nhấn micro để dừng.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(MapSearchTheme.chipText)
                    Spacer()
                    Button("Dừng") { voice.stop() }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PlaceDetailTheme.brightTeal)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
            } else if let voiceErr = voice.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "mic.slash.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.low)
                    Text(voiceErr)
                        .font(.system(size: 13))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
            }

            Divider()
                .overlay(MapSearchTheme.divider)

            // Manual Google Maps link paste button (never reads clipboard in background)
            if onImportGoogleMaps != nil && searchModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pasteLinkRow
                Divider()
                    .overlay(MapSearchTheme.divider)
            }

            if let linkImportError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.low)
                    Text(linkImportError)
                        .font(.system(size: 13))
                        .foregroundStyle(MapSearchTheme.chipText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider()
                    .overlay(MapSearchTheme.divider)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let onSelectCurrentLocation,
                       searchModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(action: onSelectCurrentLocation) {
                            HStack(spacing: 12) {
                                Image(systemName: "location.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Color(hex: 0x4285F4))
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(Color(hex: 0x4285F4).opacity(0.16)))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Vị trí của bạn")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(MapSearchTheme.chipText)
                                    Text("Sử dụng vị trí GPS hiện tại")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(MapSearchTheme.secondaryText)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Divider()
                            .overlay(MapSearchTheme.divider)
                    }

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
            if focusOnVoice {
                voice.start { transcript in
                    searchModel.query = transcript
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    isFocused = true
                }
            }
        }
        .onDisappear {
            voice.stop()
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
                isFocused = false
                voice.toggle { transcript in
                    searchModel.query = transcript
                }
            } label: {
                Image(systemName: voice.isListening ? "stop.circle.fill" : "mic.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(voice.isListening ? Color.red : MapSearchTheme.chipText)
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

    private var pasteLinkRow: some View {
        Button {
            pasteAndImportGoogleMapsLink()
        } label: {
            HStack(spacing: 14) {
                Group {
                    if isResolvingLink {
                        ProgressView()
                            .scaleEffect(0.85)
                            .tint(PlaceDetailTheme.brightTeal)
                    } else {
                        Image(systemName: "link.badge.plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PlaceDetailTheme.brightTeal)
                    }
                }
                .frame(width: 30, height: 30)
                .background(Circle().fill(MapSearchTheme.surface))

                VStack(alignment: .leading, spacing: 2) {
                    Text(isResolvingLink ? "Đang phân tích liên kết..." : "Dán liên kết Google Maps")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(MapSearchTheme.chipText)
                    Text("Nhập địa điểm hoặc tuyến đường từ clipboard")
                        .font(.system(size: 12.5))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isResolvingLink)
    }

    private func pasteAndImportGoogleMapsLink() {
        guard !isResolvingLink else { return }
        linkImportError = nil
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            linkImportError = "Clipboard đang trống. Hãy sao chép liên kết từ Google Maps trước."
            return
        }
        isFocused = false
        isResolvingLink = true
        let region = searchModel.currentRegion
        Task {
            let result = await urlResolver.resolve(input: raw, near: region)
            await MainActor.run {
                isResolvingLink = false
                if result.status == .resolved {
                    ExternalImportQueue.shared.enqueue(result)
                    _ = ExternalImportQueue.shared.dequeueAll()
                    onImportGoogleMaps?(result)
                } else {
                    linkImportError = result.errorMessage ?? "Không thể nhận diện liên kết Google Maps này."
                }
            }
        }
    }

    private func submitQuery() {
        let trimmed = searchModel.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        voice.stop()
        isFocused = false

        // Unified SearchInputRouter priority: 1. URL -> 2. Plus Code -> 3. Coordinates -> 4. Normal Search
        switch SearchInputRouter.classify(trimmed) {
        case .googleMapsURL:
            isResolvingLink = true
            linkImportError = nil
            let region = searchModel.currentRegion
            Task {
                let result = await urlResolver.resolve(input: trimmed, near: region)
                await MainActor.run {
                    isResolvingLink = false
                    if result.status == .resolved, let onImportGoogleMaps {
                        onImportGoogleMaps(result)
                    } else {
                        linkImportError = result.errorMessage ?? "Không thể nhập liên kết Google Maps này."
                    }
                }
            }

        case .plusCode(let plusCodeInput):
            isResolvingLink = true
            linkImportError = nil
            let region = searchModel.currentRegion
            Task {
                let result = await urlResolver.resolvePlusCode(
                    plusCodeInput,
                    original: trimmed,
                    resolvedURL: nil,
                    near: region
                )
                await MainActor.run {
                    isResolvingLink = false
                    if result.status == .resolved, let onImportGoogleMaps {
                        onImportGoogleMaps(result)
                    } else if result.status == .resolved, let place = result.asCustomMapPlace {
                        onSelectResult(place)
                        onClose()
                    } else {
                        linkImportError = result.errorMessage ?? "Không thể giải mã Plus Code này."
                    }
                }
            }

        case .coordinates(let coordPlace):
            linkImportError = nil
            onSelectResult(coordPlace)
            onClose()

        case .invalidCoordinate(let message):
            // Cancel any pending search and clear stale results — never fall back to normal search (BUG-022)
            searchModel.clearSearch()
            linkImportError = message

        case .category(let category):
            linkImportError = nil
            if let onSelectCategory {
                onSelectCategory(category)
                onClose()
            } else {
                searchModel.toggleCategory(category, userLocation: nil, isFollowingUser: false)
                onClose()
            }

        case .textQuery(let query):
            linkImportError = nil
            searchModel.search(query: query) {
                onSelectResult(searchModel.selectedPlace)
                onClose()
            }
        }
    }
}
