import AVKit
import SwiftUI
import UIKit

/// Native AirPlay route picker styled to match the Now Playing icon row.
struct AirPlayRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.backgroundColor = .clear
        picker.tintColor = .white
        picker.activeTintColor = UIColor(Theme.accent)
        picker.prioritizesVideoDevices = false
        picker.isUserInteractionEnabled = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = .white
        uiView.activeTintColor = UIColor(Theme.accent)
        uiView.isUserInteractionEnabled = true
    }
}
