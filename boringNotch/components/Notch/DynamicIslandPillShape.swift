//
//  DynamicIslandPillShape.swift
//  boringNotch
//
//  Inspired by Atoll's DynamicIslandPillShape (GPL-3.0).
//

import SwiftUI

/// A floating pill-shaped (continuous squircle) clip shape used for the
/// Dynamic Island UI on non-built-in (external) displays.
struct DynamicIslandPillShape: InsettableShape {
    var cornerRadius: CGFloat
    var insetAmount: CGFloat = 0

    var animatableData: CGFloat {
        get { cornerRadius }
        set { cornerRadius = newValue }
    }

    func inset(by amount: CGFloat) -> DynamicIslandPillShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let resolvedRadius = max(0, min(cornerRadius - insetAmount, min(insetRect.width, insetRect.height) / 2))
        return Path(roundedRect: insetRect, cornerRadius: resolvedRadius, style: .continuous)
    }
}

#Preview {
    VStack(spacing: 20) {
        DynamicIslandPillShape(cornerRadius: 16)
            .fill(.black)
            .frame(width: 185, height: 32)

        DynamicIslandPillShape(cornerRadius: 24)
            .fill(.black)
            .frame(width: 640, height: 190)
    }
    .padding(20)
}
