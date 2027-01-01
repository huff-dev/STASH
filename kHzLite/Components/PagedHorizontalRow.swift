import SwiftUI

/// Horizontal carousel that advances exactly one item per swipe with a controlled
/// animation, without allowing free scrolling.
struct PagedHorizontalRow<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let itemWidth: CGFloat
    let spacing: CGFloat
    let horizontalPadding: CGFloat
    private let content: (Item) -> Content

    @State private var index = 0

    init(
        items: [Item],
        itemWidth: CGFloat,
        spacing: CGFloat = 14,
        horizontalPadding: CGFloat = Theme.horizontalPadding,
        @ViewBuilder content: @escaping (Item) -> Content
    ) {
        self.items = items
        self.itemWidth = itemWidth
        self.spacing = spacing
        self.horizontalPadding = horizontalPadding
        self.content = content
    }

    private var maxIndex: Int { max(items.count - 1, 0) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: spacing) {
                    ForEach(items) { item in
                        content(item)
                            .frame(width: itemWidth, alignment: .leading)
                            .id(item.id)
                    }
                }
            }
            .contentMargins(.horizontal, horizontalPadding, for: .scrollContent)
            .scrollDisabled(true)
            .simultaneousGesture(
                DragGesture(minimumDistance: 15)
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard abs(dx) > abs(dy), abs(dx) > 32 else { return }
                        let target = dx < 0
                            ? min(index + 1, maxIndex)
                            : max(index - 1, 0)
                        guard target != index else { return }
                        index = target
                        withAnimation(.easeInOut(duration: 0.75)) {
                            proxy.scrollTo(items[target].id, anchor: .leading)
                        }
                    }
            )
            .onChange(of: items.map(\.id)) { _, _ in
                index = 0
                if let firstID = items.first?.id {
                    proxy.scrollTo(firstID, anchor: .leading)
                }
            }
        }
    }
}
