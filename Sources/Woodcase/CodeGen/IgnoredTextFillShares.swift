//
//  IgnoredTextFillShares.swift
//  Woodcase
//

import Foundation

/// Which texts' ignored `fill_container` an emitter writes as a share of their stack.
///
/// Pen counts a `fill_container` a text's growth ignores as a fill on its parent's main
/// axis: it takes a fill's share from its siblings, and the text is drawn at its own size at
/// the start of it (``PenNode/TextData/ignoredFills``). The share changes another child's
/// rect only where a sibling fills the main axis itself, and takes less for it. Written
/// without one, a share would only push the next siblings past it, where Pen places them
/// right after the text, and pull a `justifyContent` text to the start of it. So the share
/// is written only beside a sibling whose own box fills the main axis; any other such text
/// has its ignored fill dropped before it is emitted, and is written at its own size.
enum IgnoredTextFillShares {
    /// A container's flow children, each text whose ignored main-axis fill has no sibling to
    /// take a share from with that fill dropped.
    ///
    /// - Parameters:
    ///   - children: The container's children, in order.
    ///   - layout: The container's layout; `nil` reads as Pen's default, horizontal.
    /// - Returns: `children`, a text that takes no share without its ignored fill.
    static func children(_ children: [PenNode], layout: PenLayoutDirection?) -> [PenNode] {
        let layout = layout ?? .horizontal
        guard layout != .none else { return children }
        let main: PenNode.TextData.SizeAxis = layout == .horizontal ? .width : .height
        let flow = children.filter { $0.common.enabled?.literalValue != false && $0.common.layoutPosition != .absolute }
        let filled = flow.contains { child in
            let own = main == .width ? PenLayoutEngine.widthSizing(of: child) : PenLayoutEngine.heightSizing(of: child)
            if case .fillContainer = own {
                return true
            }
            return false
        }
        guard !filled else { return children }
        return children.map { child in
            guard case var .text(data) = child.kind, data.ignoredFills.contains(main) else { return child }
            if main == .width {
                data.width = nil
            } else {
                data.height = nil
            }
            var dropped = child
            dropped.kind = .text(data)
            return dropped
        }
    }
}
