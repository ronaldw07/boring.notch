//
//  FullScreenSettings.swift
//  boringNotch
//
//  Which full-screen apps turn the notch off.
//

import AppKit
import Defaults
import SwiftUI
import UniformTypeIdentifiers

struct FullScreenSettings: View {
    @Default(.hideNotchOption) var hideNotchOption
    @Default(.fullScreenHiddenApps) var hiddenApps

    var body: some View {
        Section {
            Picker("Full screen behavior", selection: $hideNotchOption) {
                Text("Hide for all apps").tag(HideNotchOption.always)
                Text("Hide for media app only").tag(HideNotchOption.nowPlayingOnly)
                Text("Hide for apps I choose").tag(HideNotchOption.chosenApps)
                Text("Never hide").tag(HideNotchOption.never)
            }
            if hideNotchOption == .chosenApps {
                ForEach(hiddenApps, id: \.self) { bundleID in
                    HStack {
                        appRow(bundleID)
                        Spacer()
                        Button {
                            hiddenApps = hiddenApps.filter { $0 != bundleID }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove")
                    }
                }
                Button("Add App…", action: chooseApp)
            }
        } header: {
            Text("Full screen")
        } footer: {
            if hideNotchOption != .never {
                Text("When an app is full screen, the notch stays shut and won't open on hover, so the top of the screen belongs to the app.")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
        }
    }

    @ViewBuilder
    private func appRow(_ bundleID: String) -> some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 8) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 20, height: 20)
            }
            Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleID)
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        let picked = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        hiddenApps = picked.reduce(hiddenApps) { list, id in
            list.contains(id) ? list : list + [id]
        }
    }
}
