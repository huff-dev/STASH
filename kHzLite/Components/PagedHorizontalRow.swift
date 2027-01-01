import SwiftUI

/// Horizontal carousel that tracks the finger and advances exactly one item per
/// swipe, without allowing free scrolling.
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
        .containerRelativeFrame(.horizontal, alignment: .leading)
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 10)
                .onChanged { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > abs(dy) else { return }
                    dragOffset = clampedOffset(dx)
                }
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard abs(dx) > abs(dy) else {
                        withAnimation(.snappy(duration: 0.25)) {
                            dragOffset = 0
                        }
                        return
                    }
                    let projected = value.predictedEndTranslation.width
                    let flickThreshold = max(48, itemWidth * 0.3)
                    let wantsNext = dx < -28 || (dx < -6 && projected < -flickThreshold)
                    let wantsPrevious = dx > 28 || (dx > 6 && projected > flickThreshold)
                    var target = index
                    if wantsNext {
                        target = min(index + 1, maxIndex)
                    } else if wantsPrevious {
                        target = max(index - 1, 0)
                    }
                    withAnimation(.snappy(duration: 0.34, extraBounce: 0.03)) {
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
