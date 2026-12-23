#if os(iOS)
    import AVKit
    import SwiftUI

    struct AirPlayRouteButton: UIViewRepresentable {
        let color: Color
        @Binding var isPresented: Bool

        func makeCoordinator() -> Coordinator {
            Coordinator(isPresented: $isPresented)
        }

        func makeUIView(context: Context) -> AVRoutePickerView {
            let picker = AVRoutePickerView()
            picker.prioritizesVideoDevices = true
            picker.tintColor = UIColor(color)
            picker.activeTintColor = UIColor(color)
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
            uiView.tintColor = UIColor(color)
            uiView.activeTintColor = UIColor(color)
        }

        static func dismantleUIView(_ uiView: AVRoutePickerView, coordinator: Coordinator) {
            uiView.delegate = nil
            if coordinator.isPresented {
                Task { @MainActor in
                    coordinator.isPresented = false
                }
            }
        }

        final class Coordinator: NSObject, AVRoutePickerViewDelegate {
            @Binding var isPresented: Bool

            init(isPresented: Binding<Bool>) {
                _isPresented = isPresented
            }

            func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
                isPresented = true
            }

            func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
                isPresented = false
            }
        }
    }
#endif
