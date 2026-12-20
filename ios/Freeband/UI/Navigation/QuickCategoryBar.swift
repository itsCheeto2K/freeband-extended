import SwiftUI

/// Single floating capsule category chip (35pt height, SF Symbol + semibold label).
struct CategoryChip: View {
    let category: MapQuickCategory
    var isSelected: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: category.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? MapSearchTheme.accent : MapSearchTheme.chipText)
                Text(category.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isSelected ? MapSearchTheme.accent : MapSearchTheme.chipText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 13)
            .frame(height: 35)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? MapSearchTheme.selectedChipSurface : MapSearchTheme.surface)
                    .shadow(color: MapSearchTheme.shadow, radius: 6, x: 0, y: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Horizontal scrolling bar of quick category chips directly below the floating search bar.
/// No enclosing background container — the map stays visible behind the gaps.
struct QuickCategoryBar: View {
    let categories: [MapQuickCategory] = MapQuickCategory.allCases
    let selectedCategory: MapQuickCategory?
    let onSelect: (MapQuickCategory) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories) { category in
                    CategoryChip(
                        category: category,
                        isSelected: selectedCategory == category
                    ) {
                        onSelect(category)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4) // room for soft chip shadow
        }
    }
}
