import SwiftUI

/// Keeps the last cards readable once the bottom of the stack is reached.
struct BottomFadingScrollView<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var coordinateSpace = UUID()
    @State private var contentBottom: CGFloat = 0

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.vertical) {
                content
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: ScrollContentBottomKey.self,
                                value: geometry.frame(in: .named(coordinateSpace)).maxY)
                        }
                    }
            }
            .scrollIndicators(.hidden)
            .coordinateSpace(name: coordinateSpace)
            .onPreferenceChange(ScrollContentBottomKey.self) { contentBottom = $0 }
            .contentShape(Rectangle())
            .mask(alignment: .bottom) {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: min(40, viewport.size.height))
                }
                .overlay {
                    if contentBottom <= viewport.size.height + 1 { Rectangle() }
                }
            }
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.01))
        }
    }
}

private struct ScrollContentBottomKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
