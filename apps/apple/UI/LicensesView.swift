import SwiftUI

/// Third-party notices. Verovio is LGPL-3.0 and ships as a separate, replaceable dynamic framework.
struct LicensesView: View {
    @State private var verovioVersion = ""

    var body: some View {
        List {
            SwiftUI.Section("Verovio \(verovioVersion)") {
                Text(
                    """
                    Music notation is engraved by Verovio (https://www.verovio.org), © RISM Digital Center and \
                    contributors, licensed under the GNU Lesser General Public License v3.0.
                    The app links Verovio dynamically as Verovio.framework, built from the unmodified upstream \
                    source. You may replace it with your own build; the source, build script and relinking \
                    instructions are at https://github.com/lingshf/piano-coach/tree/ios-native/apps/apple.
                    """)
                if let url = Bundle.main.url(
                    forResource: "COPYING.LESSER", withExtension: nil, subdirectory: "VerovioData"),
                    let text = try? String(contentsOf: url, encoding: .utf8)
                {
                    DisclosureGroup("GNU LGPL v3.0") {
                        Text(text).font(.caption.monospaced())
                    }
                }
            }
            SwiftUI.Section("Music fonts") {
                Text(
                    """
                    Bravura and Leipzig music fonts, bundled with Verovio, are licensed under the SIL Open Font \
                    License 1.1.
                    """)
            }
            SwiftUI.Section("Piano sound") {
                Text(
                    """
                    Demo sound: "Upright Piano KW" (small, 2019-07-03) from the FreePats project \
                    (https://freepats.zenvoid.org), recorded by Gonzalo and Roberto from a Kawai upright piano. \
                    Dedicated to the public domain under Creative Commons CC0 1.0.
                    """)
                if let url = Bundle.main.url(
                    forResource: "LICENSE-CC0", withExtension: "txt", subdirectory: "PianoSound"),
                    let text = try? String(contentsOf: url, encoding: .utf8)
                {
                    DisclosureGroup("CC0 1.0 Universal") {
                        Text(text).font(.caption.monospaced())
                    }
                }
            }
            SwiftUI.Section("Scores") {
                Text("The built-in pieces are public-domain melodies arranged for this app.")
            }
        }
        .navigationTitle("Licenses")
        .task {
            verovioVersion = (try? await ScoreEngine.shared.version()) ?? ""
        }
    }
}
