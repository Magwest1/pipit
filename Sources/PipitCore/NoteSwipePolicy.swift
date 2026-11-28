import Foundation

public enum NoteSwipeDestination: Equatable { case closed, actions, archive, dismiss }

public enum NoteSwipePolicy {
    public static func menuWidth(cardWidth: CGFloat) -> CGFloat { cardWidth * 0.2 }
    public static func destination(offset: CGFloat, cardWidth: CGFloat, draft: Bool) -> NoteSwipeDestination {
        if draft {
            if offset >= menuWidth(cardWidth: cardWidth) * 0.5 { return .actions }
            return offset <= -44 ? .dismiss : .closed
        }
        if offset >= max(88, cardWidth * 0.28) { return .archive }
        if offset <= -menuWidth(cardWidth: cardWidth) * 0.5 { return .actions }
        return .closed
    }
    public static func constrained(_ offset: CGFloat, cardWidth: CGFloat, draft: Bool) -> CGFloat {
        if draft, offset > menuWidth(cardWidth: cardWidth) {
            let upper = menuWidth(cardWidth: cardWidth)
            return upper + (offset - upper) * 0.18
        }
        let lower = draft ? -cardWidth : -menuWidth(cardWidth: cardWidth)
        if offset < lower { return lower + (offset - lower) * 0.18 }
        return min(offset, cardWidth)
    }
}
