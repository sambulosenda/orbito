import AnimatorKit
import Foundation

// demo-animator-cli <input.mov|mp4> <output.mp4> [--res 4k|1080p] [--codec hevc|h264] [--seconds N] [--preset NAME]
var args = Array(CommandLine.arguments.dropFirst())
func take(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}
var options = ExportOptions()
if let r = take("--res") { options.preset = OutputPreset(rawValue: r) ?? .uhd4k }
if let c = take("--codec") { options.codec = OutputCodec(rawValue: c) ?? .hevc }
if let s = take("--seconds") { options.maxSeconds = Double(s) }
if let m = take("--preset") {
    guard let found = motionPresets.first(where: { $0.name == m }) else {
        print("unknown preset \(m); choose one of: \(motionPresets.map(\.name).joined(separator: ", "))")
        exit(2)
    }
    options.motion = found.preset
}
guard args.count == 2 else {
    print("usage: demo-animator-cli <input> <output.mp4> [--res 4k|1080p] [--codec hevc|h264] [--seconds N] [--preset NAME]\n  presets: \(motionPresets.map(\.name).joined(separator: ", "))")
    exit(2)
}
let input = URL(fileURLWithPath: args[0])
let output = URL(fileURLWithPath: args[1])
guard FileManager.default.fileExists(atPath: input.path) else {
    print("input not found: \(input.path)")
    exit(1)
}
print("exporting \(input.lastPathComponent) -> \(output.path) at \(options.preset.rawValue)\(options.fps) \(options.codec.rawValue), motion \(motionPresets.first { $0.preset == options.motion }!.name)")
do {
    let stats = try await Exporter().export(input: input, output: output, options: options)
    print(stats)
} catch {
    print("export failed: \(error)")
    exit(1)
}
