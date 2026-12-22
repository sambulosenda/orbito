import AnimatorKit
import Foundation

/// A ready-made export: format, shape, size and codec for one destination.
struct ExportPresetSpec: Identifiable {
    let id: String
    let name: String
    let detail: String
    let kind: OutputKind
    let aspect: OutputAspect
    let quality: OutputPreset
    let codec: OutputCodec
    let fps: Int
    var gifWidth = 800

    func apply(to o: inout ExportOptions) {
        o.kind = kind
        o.aspect = aspect
        o.preset = quality
        o.codec = codec
        o.fps = fps
        o.tenBit = false
        o.gifWidth = gifWidth
        o.gifFPS = 20
        o.stillTime = nil
    }

    static let all: [ExportPresetSpec] = [
        .init(id: "youtube-4k", name: "YouTube 4K", detail: "16:9 · 3840×2160 · HEVC · 60 fps",
              kind: .mp4, aspect: .landscape, quality: .uhd4k, codec: .hevc, fps: 60),
        .init(id: "web-1080", name: "Website 1080p", detail: "16:9 · 1920×1080 · H.264 · 30 fps",
              kind: .mp4, aspect: .landscape, quality: .hd1080, codec: .h264, fps: 30),
        .init(id: "reels", name: "Reels & TikTok", detail: "9:16 · 1080×1920 · H.264 · 60 fps",
              kind: .mp4, aspect: .portrait, quality: .hd1080, codec: .h264, fps: 60),
        .init(id: "feed", name: "Instagram Feed", detail: "4:5 · 1080×1350 · H.264 · 30 fps",
              kind: .mp4, aspect: .social, quality: .hd1080, codec: .h264, fps: 30),
        .init(id: "app-store", name: "App Store Preview", detail: "886×1920 · H.264 · 30 fps",
              kind: .mp4, aspect: .appStore886, quality: .hd1080, codec: .h264, fps: 30),
        .init(id: "app-store-landscape", name: "App Store Preview (Landscape)", detail: "1920×886 · H.264 · 30 fps",
              kind: .mp4, aspect: .appStore1920x886, quality: .hd1080, codec: .h264, fps: 30),
        .init(id: "app-store-shot-iphone", name: "App Store iPhone Screenshot", detail: "1290×2796 PNG · final pose",
              kind: .png, aspect: .appStoreIPhone, quality: .uhd4k, codec: .hevc, fps: 60),
        .init(id: "app-store-shot-ipad", name: "App Store iPad Screenshot", detail: "2064×2752 PNG · final pose",
              kind: .png, aspect: .appStoreIPad, quality: .uhd4k, codec: .hevc, fps: 60),
        .init(id: "app-store-shot-mac", name: "App Store Mac Screenshot", detail: "2880×1800 PNG · final pose",
              kind: .png, aspect: .appStoreMac, quality: .uhd4k, codec: .hevc, fps: 60),
        .init(id: "gif", name: "GIF for a README", detail: "16:9 · 800 px · 20 fps",
              kind: .gif, aspect: .landscape, quality: .hd1080, codec: .h264, fps: 20),
        .init(id: "poster", name: "Poster Image", detail: "16:9 · 3840×2160 PNG · final pose",
              kind: .png, aspect: .landscape, quality: .uhd4k, codec: .hevc, fps: 60),
    ]
}
