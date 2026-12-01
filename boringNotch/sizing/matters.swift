//
//  sizeMatters.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 05/08/24.
//

import Defaults
import Foundation
import SwiftUI

let downloadSneakSize: CGSize = .init(width: 65, height: 1)
let batterySneakSize: CGSize = .init(width: 160, height: 1)

let shadowPadding: CGFloat = 20
let openNotchSize: CGSize = .init(width: 640, height: 190)
/// The open notch grows to this height while Claude Code requests wait, so they fit unscrolled.
let claudeRequestNotchHeight: CGFloat = 300
let windowSize: CGSize = .init(width: openNotchSize.width, height: max(openNotchSize.height, claudeRequestNotchHeight) + shadowPadding)
let cornerRadiusInsets: (opened: (top: CGFloat, bottom: CGFloat), closed: (top: CGFloat, bottom: CGFloat)) = (opened: (top: 19, bottom: 24), closed: (top: 6, bottom: 14))

/// Corner radius values for the floating Dynamic Island pill UI.
let dynamicIslandPillCornerRadiusInsets: (opened: CGFloat, closedExpanded: CGFloat, closed: CGFloat) = (
    opened: 24,
    closedExpanded: 20,
    closed: 16
)

/// Extra padding outside the floating pill so its drop shadow is not clipped.
let dynamicIslandShadowInset: CGFloat = 14

/// Vertical offset from the top screen edge for the floating Dynamic Island pill.
var dynamicIslandTopOffset: CGFloat {
    max(0, Defaults[.dynamicIslandTopMargin])
}

/// Whether the given display should render the floating Dynamic Island pill UI.
/// Only applies when enabled in Settings and the screen is a non-built-in display
/// without a physical hardware notch.
@MainActor func shouldUseDynamicIslandMode(for screenUUID: String?) -> Bool {
    guard Defaults[.externalDisplayStyle] == .dynamicIsland else {
        return false
    }

    let selectedScreen: NSScreen? = if let uuid = screenUUID, !uuid.isEmpty {
        NSScreen.screen(withUUID: uuid)
    } else {
        NSScreen.main
    }

    guard let screen = selectedScreen else {
        return false
    }

    return !screen.isBuiltInDisplay && !screen.hasPhysicalNotch
}

/// Window dimensions for a specific screen, leaving room for top margin and
/// drop shadow when Dynamic Island mode is active.
@MainActor func notchWindowSize(for screenUUID: String?) -> CGSize {
    guard shouldUseDynamicIslandMode(for: screenUUID) else {
        return windowSize
    }
    let maxNotchHeight = max(openNotchSize.height, claudeRequestNotchHeight)
    return CGSize(
        width: openNotchSize.width + dynamicIslandShadowInset * 2,
        height: maxNotchHeight + dynamicIslandTopOffset + dynamicIslandShadowInset * 2
    )
}

enum MusicPlayerImageSizes {
    static let cornerRadiusInset: (opened: CGFloat, closed: CGFloat) = (opened: 13.0, closed: 4.0)
    static let size = (opened: CGSize(width: 90, height: 90), closed: CGSize(width: 20, height: 20))
}

@MainActor func getScreenFrame(_ screenUUID: String? = nil) -> CGRect? {
    var selectedScreen = NSScreen.main

    if let uuid = screenUUID {
        selectedScreen = NSScreen.screen(withUUID: uuid)
    }
    
    if let screen = selectedScreen {
        return screen.frame
    }
    
    return nil
}

@MainActor func getClosedNotchSize(screenUUID: String? = nil) -> CGSize {
    // Default notch size, to avoid using optionals
    var notchHeight: CGFloat = Defaults[.nonNotchHeight]
    var notchWidth: CGFloat = 185

    var selectedScreen = NSScreen.main

    if let uuid = screenUUID {
        selectedScreen = NSScreen.screen(withUUID: uuid)
    }

    // Check if the screen is available
    if let screen = selectedScreen {
        // Calculate and set the exact width of the notch
        if let topLeftNotchpadding: CGFloat = screen.auxiliaryTopLeftArea?.width,
           let topRightNotchpadding: CGFloat = screen.auxiliaryTopRightArea?.width
        {
            notchWidth = screen.frame.width - topLeftNotchpadding - topRightNotchpadding + 4
        }

        // Check if the Mac has a notch
        if screen.safeAreaInsets.top > 0 {
            // This is a display WITH a notch - use notch height settings
            notchHeight = Defaults[.notchHeight]
            if Defaults[.notchHeightMode] == .matchRealNotchSize {
                notchHeight = screen.safeAreaInsets.top
            } else if Defaults[.notchHeightMode] == .matchMenuBar {
                notchHeight = screen.frame.maxY - screen.visibleFrame.maxY
            }
        } else {
            // This is a display WITHOUT a notch - use non-notch height settings
            notchHeight = Defaults[.nonNotchHeight]
            if Defaults[.nonNotchHeightMode] == .matchMenuBar {
                notchHeight = screen.frame.maxY - screen.visibleFrame.maxY
            }
        }
    }

    return .init(width: notchWidth, height: notchHeight)
}
