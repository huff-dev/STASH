import SwiftUI

/// Horizontal row that advances exactly one item per swipe with a controlled
/// animation, instead of free scrolling.
struct PagedHorizontalRow<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let itemWidth: CGFloat
    let spacing: CGFloat
    let horizontalPadding: CGFloat
    private let content: (Item) -> Content

    @State private var index = 0
    @State private var dragOffset: CGFloat = 0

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

    private var step: CGFloat { itemWidth + spacing }
    private var maxIndex: Int { max(items.count - 1, 0) }

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(items) { item in
                content(item)
                    .frame(width: itemWidth, alignment: .leading)
            }
        }
        .padding(.horizontal, horizontalPadding)
        .offset(x: -CGFloat(index) * step + dragOffset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 10)
                .onChanged { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else {
                        return
                    }
                    dragOffset = clampedOffset(value.translation.width)
                }
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > abs(dy) else {
                        withAnimation(.easeOut(duration: 0.2)) {
                            dragOffset = 0
                        }
                        return
                    }
                    let threshold = max(40, itemWidth * 0.22)
                    var target = index
                    if dx < -threshold {
                        target = min(index + 1, maxIndex)
                    } else if dx > threshold {
                        target = max(index - 1, 0)
                    }
                    withAnimation(.easeInOut(duration: 0.75)) {
                        index = target
                        dragOffset = 0
                    }
                }
        )
        .onChange(of: items.map(\.id)) { _, _ in
            index = 0
            dragOffset = 0
        }
    }

    private func clampedOffset(_ dx: CGFloat) -> CGFloat {
        let minimum: CGFloat = index == maxIndex ? 0 : -step
        let maximum: CGFloat = index == 0 ? 0 : step
        if dx < minimum {
            return minimum + (dx - minimum) * 0.25
        }
        if dx > maximum {
            return maximum + (dx - maximum) * 0.25
        }
        return dx
    }
}
