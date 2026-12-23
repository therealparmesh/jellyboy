import SwiftUI

#if os(iOS)
    import UIKit

    struct VLCPlayerSurface: UIViewRepresentable {
        let coordinator: PlaybackCoordinator
        let playerGeneration: Int
        let fillsScreen: Bool

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.backgroundColor = .black
            coordinator.attachVLCDrawable(view)
            coordinator.vlcPlayer?.videoFitMode = fillsScreen ? .larger : .smaller
            return view
        }

        func updateUIView(_ uiView: UIView, context: Context) {
            coordinator.attachVLCDrawable(uiView)
            coordinator.vlcPlayer?.videoFitMode = fillsScreen ? .larger : .smaller
        }
    }
#elseif os(macOS)
    import AppKit

    struct VLCPlayerSurface: NSViewRepresentable {
        let coordinator: PlaybackCoordinator
        let playerGeneration: Int
        let fillsScreen: Bool

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.black.cgColor
            coordinator.attachVLCDrawable(view)
            coordinator.vlcPlayer?.videoFitMode = fillsScreen ? .larger : .smaller
            return view
        }

        func updateNSView(_ nsView: NSView, context: Context) {
            coordinator.attachVLCDrawable(nsView)
            coordinator.vlcPlayer?.videoFitMode = fillsScreen ? .larger : .smaller
        }
    }
#endif
