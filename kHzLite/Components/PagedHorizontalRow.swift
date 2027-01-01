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
                DragGesture(minimumDistance: 10)
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        guard abs(dx) > abs(dy) else { return }
                        let projected = value.predictedEndTranslation.width
                        let flickThreshold = max(48, itemWidth * 0.3)
                        let wantsNext = dx < -28 || (dx < -6 && projected < -flickThreshold)
                        let wantsPrevious = dx > 28 || (dx > 6 && projected > flickThreshold)
                        let target: Int
                        if wantsNext {
                            target = min(index + 1, maxIndex)
                        } else if wantsPrevious {
                            target = max(index - 1, 0)
                        } else {
                            return
                        }
                        guard target != index else { return }
                        index = target
                        withAnimation(.snappy(duration: 0.34, extraBounce: 0.03)) {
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
