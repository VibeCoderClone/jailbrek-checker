import SwiftUI

/// Full-screen preferences.
struct OptionsSheet: View {
    @ObservedObject var engine: ScanEngine
    let close: () -> Void

    var body: some View {
        ZStack {
            FogBackgroundView().ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark").font(.title3).frame(width: 48, height: 48)
                    }
                    .accessibilityLabel("Close preferences")
                    .inspectable("Close button", ["type": "Button", "symbol": "xmark"])
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Preferences").font(.title2.bold()).padding(.vertical, 12)
                            .inspectable("Preferences title", ["type": "Text", "font": "title2 bold"])
                        row("scope", "Deep scan", "Sweeps more of the filesystem. Re-checks tripwires if they are on.", $engine.options.deepScan)
                        row("doc.plaintext", "Verbose log", "Shows detailed output from each check.", $engine.options.verboseLogs)
                        Label("Experimental", systemImage: "testtube.2")
                            .font(.footnote.bold()).foregroundColor(AppTheme.stateWarn).padding(.top, 20)
                        row("link", "Hook tripwires", "Looks for patched functions. Legitimate code can trigger it.", $engine.options.tripwireChecks)
                        row("waveform.path.ecg", "Exception-port audit", "Looks for exception handlers. Not yet validated on hardware.", $engine.options.exceptionPortChecks)
                    }
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: AppTheme.contentMaxWidth)
        }
    }

    private func row(_ icon: String, _ title: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).frame(width: 24).accessibilityHidden(true)
            Toggle(isOn: isOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.caption).foregroundColor(AppTheme.textBody)
                }
            }
            .tint(AppTheme.stateOk)
        }
        .padding(.vertical, 14)
        .inspectable(title, ["type": "Toggle row", "value": isOn.wrappedValue ? "on" : "off",
                             "symbol": icon])
    }
}
