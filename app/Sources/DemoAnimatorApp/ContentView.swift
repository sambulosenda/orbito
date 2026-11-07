import AnimatorKit
import SwiftUI

/// The toolbar's primary action: glass-prominent on macOS 26+, bordered-prominent before.
struct ProminentToolbarButton: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            PresetSidebar()
                .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 320)
        } detail: {
            CanvasView(preview: model.preview)
                .inspector(isPresented: $model.showInspector) {
                    InspectorView(preview: model.preview)
                        .inspectorColumnWidth(min: 280, ideal: 300, max: 380)
                }
        }
        .navigationTitle(model.fileName)
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.showExport = true
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                        .labelStyle(.titleAndIcon)
                }
                .modifier(ProminentToolbarButton())
                .disabled(model.input == nil)
                .help("Export video (⌘E)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.showInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.trailing")
                }
                .help(model.showInspector ? "Hide inspector" : "Show inspector")
            }
        }
        .sheet(isPresented: $model.showExport) {
            ExportSheet().environmentObject(model)
        }
        .task {
            if let path = CommandLine.arguments.dropFirst().first(where: { !$0.hasPrefix("-") }),
               ProcessInfo.processInfo.environment["DEMO_ANIMATOR_SHOTS"] == nil {
                model.open(URL(fileURLWithPath: path))
            }
            await ShotScript.runIfRequested(model)
        }
    }

    private var subtitle: String {
        guard model.input != nil else { return "No video" }
        return model.videoSummary.isEmpty ? "Loading…" : model.videoSummary
    }
}
