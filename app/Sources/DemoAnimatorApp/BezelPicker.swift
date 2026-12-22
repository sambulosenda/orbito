import AnimatorKit
import SwiftUI

/// The Flat look's device: a device frame (one of Bezelcut's own, or one the user added in
/// Settings › Device Frames), by kind, and its colour; or the simple drawn device. Which way
/// round follows the recording.
struct BezelPicker: View {
    @Environment(AppModel.self) private var model
    let preview: PreviewController
    /// What the drawn device is called for this recording ("Phone", "Tablet", "Computer").
    let drawnName: String
    @State private var devices = Bezels.devices()

    var body: some View {
        let current = Bezels.bezelID(deviceModel: model.style.deviceModel).flatMap { id in
            devices.lazy.flatMap(\.bezels).first { $0.id == id }
        }
        let device = current.flatMap { c in devices.first { $0.name == c.device } }
        let size = preview.videoSize
        let aspect = size.height > 0 ? Double(size.width / size.height) : 0.5
        Group {
            InspectorPicker("Model", selection: Binding(
                get: { device?.name ?? "" },
                set: { name in
                    guard let d = devices.first(where: { $0.name == name }),
                          let b = d.bezel(color: current?.color, aspect: aspect) else {
                        model.style.deviceModel = ""
                        return
                    }
                    use(b)
                })) {
                Text("Simple \(drawnName)").tag("")
                ForEach(Bezels.Category.allCases, id: \.self) { cat in
                    let inCat = devices.filter { $0.category == cat }
                    if !inCat.isEmpty {
                        Section(cat.title) {
                            ForEach(inCat) { Text($0.name).tag($0.name) }
                        }
                    }
                }
            }
            .help("A device frame (the recording is cropped to its screen), or a simple drawn device that takes the recording's shape. Add Apple's own frames in Settings › Device Frames.")
            if let device, let current, device.colors.count > 1 {
                InspectorPicker("Colour", selection: Binding(
                    get: { current.color },
                    set: { color in
                        if let b = device.bezel(color: color, aspect: aspect) { use(b) }
                    })) {
                    ForEach(device.colors, id: \.self) { Text($0).tag($0) }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .bezelsChanged)) { _ in devices = Bezels.devices() }
    }

    /// Shows `b`. A built-in frame picks its matching device and finish for the Realistic look too.
    private func use(_ b: Bezels.Bezel) {
        model.style.deviceModel = Bezels.modelID(b)
        let named: [DeviceSize] = [.iphone17, .air, .android, .pixelXl, .galaxy, .monitor, .monitorXdr, .imac, .watch, .watchUltra, .watchUltra4]
        if let size = named.first(where: { ($0.phoneFrameName ?? $0.displayFrameName ?? $0.watchFrameName) == b.device }) {
            model.style.deviceSize = size
            model.style.deviceColor = size.colors.first { $0.title == b.color } ?? size.fitting(model.style.deviceColor)
        } else if b.device.hasPrefix("iPhone Duo") {
            model.style.deviceSize = .duo
            model.style.deviceColor = DeviceSize.duo.colors.first { $0.title == b.color } ?? DeviceSize.duo.fitting(model.style.deviceColor)
        } else if b.device.hasPrefix("MacBook Pro") {
            let size: DeviceSize = model.style.deviceSize.isLaptop ? model.style.deviceSize : (b.device.contains("OLED") ? .laptopOled : .laptop)
            model.style.deviceSize = size
            model.style.deviceColor = size.colors.first { $0.title == b.color } ?? size.fitting(model.style.deviceColor)
        } else if [.iphone17, .air].contains(model.style.deviceSize), b.isBuiltIn, b.device.hasPrefix("iPhone 18 Pro") {
            let size: DeviceSize = b.device.hasSuffix("Max") ? .proMax : .pro
            model.style.deviceSize = size
            model.style.deviceColor = size.colors.first { $0.title == b.color } ?? size.fitting(model.style.deviceColor)
        }
    }
}
