#if os(iOS)
    import CoreAudioKit
    import SwiftUI

    /// The system Bluetooth MIDI pairing screen (`CABTMIDICentralViewController`). Paired devices
    /// appear as ordinary CoreMIDI sources; the player still picks one explicitly.
    /// Host it inside a `NavigationStack`, which also provides the Done button.
    struct BluetoothMIDIPairingView: UIViewControllerRepresentable {
        func makeUIViewController(context: Context) -> CABTMIDICentralViewController {
            CABTMIDICentralViewController()
        }

        func updateUIViewController(_ controller: CABTMIDICentralViewController, context: Context) {}
    }
#endif
