import AVFoundation
import AnimatorKit
import Foundation

// demo-animator-cli <input.mov|mp4> <output.mp4> [--res 4k|1080p] [--codec hevc|h264] [--seconds N] [--preset NAME] [--aspect A] [--fps N]
var args = Array(CommandLine.arguments.dropFirst())
func take(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}
var options = ExportOptions()
if let r = take("--res") { options.preset = OutputPreset(rawValue: r) ?? .uhd4k }
let codecArg = take("--codec")
if let c = codecArg { options.codec = OutputCodec(rawValue: c) ?? .hevc }
if let s = take("--seconds") { options.maxSeconds = Double(s) }
func float(_ flag: String) -> Float? {
    guard let v = take(flag) else { return nil }
    guard let f = Float(v) else { print("\(flag) needs a number"); exit(2) }
    return f
}
// Edits, in recording seconds: --cut A-B, --clip-speed A-B:X, --freeze T:SECONDS (each may repeat).
var editSpecs: [(String, String)] = []
for flag in ["--cut", "--clip-speed", "--freeze"] {
    while let v = take(flag) { editSpecs.append((flag, v)) }
}
if let v = float("--start") { options.start = Double(v) }
if let v = float("--end") { options.end = Double(v) }
if let v = float("--duration") { options.stillDuration = Double(v) }
if let v = float("--still-time") { options.stillTime = Double(v) }
if let v = float("--gif-fps") { options.gifFPS = Int(v) }
if let v = float("--gif-width") { options.gifWidth = Int(v) }
if let i = args.firstIndex(of: "--ten-bit") { options.tenBit = true; args.remove(at: i) }
if let i = args.firstIndex(of: "--watermark") { options.watermark = true; args.remove(at: i) }
if let i = args.firstIndex(of: "--flat") { options.style.flat = true; args.remove(at: i) }
// --device ID with --device-folder PATH: a model file <id>.glb in that folder, in place of the built-in phone.
let deviceFolder = take("--device-folder")
if let deviceFolder { setDeviceModelFolder(path: deviceFolder) }
// --list-devices: the model files in --device-folder (or the app's own Devices folder), and the
// ids to give --device.
if args.contains("--list-devices") {
    let folder = deviceFolder.map { URL(fileURLWithPath: $0) } ?? DeviceModels.folder
    let families = folder.map(DeviceModels.families(in:)) ?? []
    if families.isEmpty { print("no device models in \(folder?.path ?? "the Devices folder (it doesn't exist)")") }
    for f in families {
        print("\(f.name): " + f.colors.map { DeviceModels.id(family: f.id, color: $0.id) }.joined(separator: ", "))
    }
    exit(0)
}
if let id = take("--device") { options.style.deviceModel = id }
if let v = take("--watch-band") {
    guard let band = WatchBand.named(v) else {
        print("Unknown watch band. Choose " + WatchBand.names.map(\.0).joined(separator: ", "))
        exit(2)
    }
    options.style.watchBand = band
}
if let v = take("--device-color") {
    guard let c = DeviceColor.named(v) else { print("unknown device colour \(v); use silver, black, glacier, burgundy, blue or orange (iPhone Pro), lavender, sage, mist-blue, white or black (iPhone 17), sky-blue, light-gold, cloud-white or space-black (iPhone Air), night-sky or star-white (iPhone Duo), obsidian, porcelain, moonstone or jade (Pixel), black, white, sky-blue, cobalt-violet, silver-shadow or pink-gold (Galaxy), silver or space-black (MacBook Pro), silver (Studio Display / XDR), silver, blue, green, yellow, orange, pink or purple (iMac), jet-black, silver, space-gray or rose-gold (Apple Watch), natural-titanium or black-titanium (Apple Watch Ultra and Ultra 4)"); exit(2) }
    options.style.deviceColor = c
}
// --device-size pro|pro-max|iphone-17|air|duo|android|pixel-xl|galaxy|laptop-oled|laptop-16-oled|laptop|laptop-16|imac|monitor|monitor-xdr|watch|watch-ultra|watch-ultra-4 (android is Pixel 10 Pro; imac is iMac 24; monitor is Studio Display, monitor-xdr Studio Display XDR): which built-in device. Without it the device is
// chosen from the recording's pixel size, as in the app.
var deviceSizeGiven = false
if let v = take("--device-size") {
    guard let s = DeviceSize.named(v) else { print("unknown device \(v); use pro, pro-max, iphone-17, air, duo, android (Pixel 10 Pro), pixel-xl, galaxy, laptop-oled, laptop-16-oled (OLED MacBook Pro 14, 16), laptop, laptop-16 (with the notch), imac (iMac 24), monitor (Studio Display), monitor-xdr, watch, watch-ultra or watch-ultra-4"); exit(2) }
    options.style.deviceSize = s
    deviceSizeGiven = true
}
if let v = take("--duo-pose") {
    guard let p = DuoPose.named(v) else { print("unknown --duo-pose \(v); use open, open-portrait, book, closed, handheld, tabletop or tent"); exit(2) }
    options.style.deviceSize = .duo
    options.style.duoPose = p
    options.style.duoFoldDeg = p.defaultFoldDeg
    deviceSizeGiven = true
}
if let v = float("--duo-fold") {
    options.style.deviceSize = .duo
    options.style.duoFoldDeg = min(180, max(0, v))
    deviceSizeGiven = true
}
if let v = take("--outer-video") {
    options.outerVideo = URL(fileURLWithPath: v)
}
// --duo-folds 9:open,15.3:closed: the foldable changes pose at those seconds of the video.
// (12:open-portrait:turned where the recording was turned with the phone, as Bezelcut records it.)
if let v = take("--duo-folds") {
    options.style.deviceSize = .duo
    deviceSizeGiven = true
    for part in v.split(separator: ",") {
        let bits = part.split(separator: ":")
        guard bits.count == 2 || (bits.count == 3 && bits[2] == "turned"), let at = Double(bits[0]), let pose = DuoPose.named(String(bits[1])) else {
            print("unknown --duo-folds \(part); use SECONDS:POSE, with open, open-portrait, book, closed, handheld, tabletop or tent"); exit(2)
        }
        options.foldMarkers.append(DeviceFold(at: at, pose: pose, turned: bits.count == 3 ? true : nil))
    }
}
// --lid 0:0:0.1,0.4:92:2.5,11:0:2: a laptop's lid keys, SECONDS:DEGREES[:TAKES] (0 shut, 92 open, to 135).
if let v = take("--lid") {
    for part in v.split(separator: ",") {
        let bits = part.split(separator: ":").compactMap { Double($0) }
        guard bits.count == 2 || bits.count == 3 else { print("unknown --lid \(part); use SECONDS:DEGREES[:TAKES], e.g. 0.4:92:2.5 (0 shut, 92 open)"); exit(2) }
        options.foldMarkers.append(DeviceFold(lidAt: bits[0], degrees: Float(bits[1]), duration: bits.count == 3 ? max(0.05, bits[2]) : 1.2))
    }
}
if let i = args.firstIndex(of: "--no-logo") { options.style.deviceLogo = false; args.remove(at: i) }
if let i = args.firstIndex(of: "--clay") { options.style.clay = true; args.remove(at: i) }
if let v = take("--clay-color") { guard let c = Rgb(hex: v) else { print("--clay-color needs #RRGGBB"); exit(2) }; options.style.clayColor = c }
if let v = float("--reflection") { options.style.reflection = v }
if let v = take("--bg-motion") {
    guard let m = BackgroundMotion.names.first(where: { $0.0 == v })?.1 else { print("unknown --bg-motion \(v); use none, aurora, silk, flow, sweep, rays, orbs or horizon"); exit(2) }
    options.style.bgMotion = m
}
if let v = float("--bg-speed") { options.style.bgMotionSpeed = min(3, max(0.25, v)) }
if let v = float("--bg-intensity") { options.style.bgMotionAmount = min(2, max(0.1, v)) }
if let v = take("--gradient-style") {
    guard let g = GradientKind.named(v) else { print("unknown --gradient-style \(v); use linear, radial or mesh"); exit(2) }
    options.style.bgGradient = g
}
if let v = float("--gradient-angle") { options.style.bgGradientAngleDeg = min(180, max(-180, v)) }
if let v = float("--bg-image-blur") { options.style.bgImageBlur = min(1, max(0, v)) }
if let v = float("--bg-image-dim") { options.style.bgImageDim = min(0.9, max(0, v)) }
if let v = take("--bg-blend") {
    guard let b = BackgroundBlend.named(v) else { print("unknown --bg-blend \(v); use none, multiply, screen, overlay, soft-light or color"); exit(2) }
    options.style.bgBlend = b
}
if let v = take("--bg-blend-color") {
    guard let c = Rgb(hex: v) else { print("--bg-blend-color needs #RRGGBB"); exit(2) }
    options.style.bgBlendColor = c
}
if let v = float("--bg-blend-opacity") { options.style.bgBlendOpacity = min(1, max(0, v)) }
if let v = float("--parallax") { options.style.bgParallax = min(1, max(0, v)) }
if let v = float("--grain") { options.style.bgGrain = min(1, max(0, v)) }
if let i = args.firstIndex(of: "--grain-all") { options.style.grainWholeFrame = true; args.remove(at: i) }
// --bg-even: the background as bright at its edges as in the middle (white is pure white all over).
if let i = args.firstIndex(of: "--bg-even") { options.style.bgEven = true; args.remove(at: i) }
if let v = float("--vignette") { options.style.vignette = min(1, max(0, v)) }
if let v = float("--vignette-softness") { options.style.vignetteSoftness = min(1, max(0, v)) }
// --hand fair|light|medium|brown|dark|deep: a hand holds the phone, its thumb playing the taps; --hand-left: the
// left hand (on a laptop the hand opens the lid and works the trackpad; --no-trackpad: the lid only); --no-second-hand: no other hand reaches in for the taps the thumb can't reach.
if let v = take("--hand") {
    guard let skin = Hands.Skin.allCases.first(where: { $0.title.lowercased() == v.lowercased() }) else { print("--hand needs \(Hands.Skin.names)"); exit(2) }
    options.style.hand = skin.rawValue
}
if let i = args.firstIndex(of: "--hand-left") { options.style.handLeft = true; args.remove(at: i) }
// --hand-points: no hand holds it; only a finger reaches in for each tap (--hand-left: the left hand's).
if let i = args.firstIndex(of: "--hand-points") { options.style.handHold = false; args.remove(at: i) }
// --hand-both: an open Duo is in two hands, one on each half.
if let i = args.firstIndex(of: "--hand-both") { options.style.handBoth = true; args.remove(at: i) }
if let i = args.firstIndex(of: "--no-trackpad") { options.style.handPointer = false; args.remove(at: i) }
if let i = args.firstIndex(of: "--no-second-hand") { options.style.handPointer = false; args.remove(at: i) }
// --hand-taps both|thumb|finger: whose fingers press the taps (finger: the other hand presses
// them all); --hand-at A-B (repeatable): the hand reaches in at A seconds of the input and
// leaves at B, in place of holding the phone throughout.
if let v = take("--hand-taps") {
    guard let taps = Hands.Taps(rawValue: v.lowercased()) else { print("--hand-taps needs both, thumb or finger"); exit(2) }
    taps.apply(to: &options.style)
}
// --touch-screen: a laptop's hand touches its screen at the taps, not the trackpad.
if let i = args.firstIndex(of: "--touch-screen") { options.style.handTouchScreen = true; args.remove(at: i) }
// --type SECONDS[:SPEED],TEXT (repeatable): both hands type it on the laptop, SPEED keys a second.
var typed: [TypedText] = []
while let spec = take("--type") {
    let parts = spec.split(separator: ",", maxSplits: 1).map(String.init), when = (parts.first ?? "").split(separator: ":").compactMap { Double($0) }
    guard parts.count == 2, (1...2).contains(when.count) else { print("--type needs SECONDS[:SPEED],TEXT"); exit(2) }
    typed.append(TypedText(text: parts[1], start: when[0], rate: when.count > 1 ? when[1] : TypedText.defaultRate))
}
var handClips: [HandClip] = []
while let spec = take("--hand-at") {
    let span = spec.split(separator: "-").compactMap { Double($0) }
    guard span.count == 2, span[1] - span[0] >= HandClip.shortest else { print("--hand-at needs A-B, at least \(Int(HandClip.shortest)) seconds apart"); exit(2) }
    handClips.append(HandClip(start: span[0], end: span[1]))
}
if let v = float("--speed") { options.style.motionSpeed = v }
if let v = float("--bounce") { options.style.motionBounce = v }
if let v = float("--motion-blur") { options.style.motionBlur = v }
// Resting device: --device-x/--device-y (fractions of the frame), --yaw/--pitch/--roll (degrees).
if let v = take("--pattern") {
    guard let p = BackgroundPattern.named(v) else { print("unknown pattern \(v); use dots, grid, lines, checks, diagonal or waves"); exit(2) }
    options.style.pattern = p
}
if let v = float("--pattern-opacity") { options.style.patternOpacity = v }
if let v = float("--pattern-size") { options.style.patternSize = v }
if let v = float("--device-x") { options.style.deviceX = v }
if let v = float("--device-y") { options.style.deviceY = v }
if let v = float("--yaw") { options.style.deviceYawDeg = v }
if let v = float("--pitch") { options.style.devicePitchDeg = v }
if let v = float("--roll") { options.style.deviceRollDeg = v }
if let v = float("--lens-blur") { options.style.lensBlur = v }
if let v = float("--bloom") { options.style.bloom = v }
if let v = float("--screen-light") { options.style.screenLight = v }
// --key-light 0..1: a laptop's keys lit that brightly (left out, by how dark the scene is).
if let v = float("--key-light") { options.style.keyLight = min(max(v, 0), 1); options.style.keyLightAuto = false }
if let v = take("--studio") {
    guard let s = Studio.named(v) else { print("unknown studio \(v); use soft, strips, ring, rim or bright"); exit(2) }
    options.style.studio = s
}
// --transition KIND: the same transition at every cut made with --cut (slide, flip, tumble, drop, push).
let transitionArg = take("--transition")
// --enter KIND / --leave KIND: the device arrives at the start or leaves at the end.
let enterArg = take("--enter"), leaveArg = take("--leave")
// Camera moves: --camera KIND@A-B[:AMOUNT] or zoom@A-B:X,Y,W,H (output seconds; repeatable).
while let spec = take("--camera") {
    let parts = spec.split(separator: "@", maxSplits: 1).map(String.init)
    let rest = parts.count == 2 ? parts[1].split(separator: ":", maxSplits: 1).map(String.init) : []
    let span = rest.first?.split(separator: "-").compactMap { Double($0) } ?? []
    guard parts.count == 2, span.count == 2, let kind = CameraMoveKind.choices.first(where: { $0.cli == parts[0] })?.kind else {
        print("bad --camera \(spec) (use orbit@2-6, push-in@1-3:0.8 or zoom@3-6:0.1,0.2,0.5,0.3; kinds: \(CameraMoveKind.choices.map(\.cli).joined(separator: ", ")))")
        exit(2)
    }
    var shot = CameraShot(kind: kind, start: span[0], duration: span[1] - span[0])
    if rest.count == 2 {
        let nums = rest[1].split(separator: ",").compactMap { Float($0) }
        if kind == .zoomToArea, nums.count == 4 { shot.rect = nums } else if let a = nums.first { shot.amount = a }
    }
    options.cameraShots.append(shot)
}
if let c = take("--crop") {
    let v = c.split(separator: ",").compactMap { Float($0) }
    guard v.count == 4 else { print("--crop needs TOP,BOTTOM,LEFT,RIGHT fractions"); exit(2) }
    options.crop.top = v[0]; options.crop.bottom = v[1]; options.crop.left = v[2]; options.crop.right = v[3]
}
if let i = args.firstIndex(of: "--hide-status-bar") { options.crop.top = CropSettings.statusBar; args.remove(at: i) }
var manualCensors: [Censor] = []
while let spec = take("--censor") {
    let parts = spec.split(separator: "@").map(String.init)
    let r = parts[0].split(separator: ",").compactMap { Float($0) }
    let span = parts.count > 1 ? parts[1].split(separator: "-").compactMap { Double($0) } : []
    guard r.count == 4 else { print("--censor needs X,Y,W,H[@A-B]"); exit(2) }
    manualCensors.append(Censor(rect: r, start: span.first ?? 0, end: span.last ?? 0, label: "Area", wholeVideo: span.count != 2))
}
var findPrivate = false
if let i = args.firstIndex(of: "--find-private") { findPrivate = true; args.remove(at: i) }
if let text = take("--title") {
    var t = Title()
    t.text = text.replacingOccurrences(of: "\\n", with: "\n")
    if let v = float("--title-start") { t.start = Double(v) }
    if let v = float("--title-duration") { t.duration = Double(v) }
    if let v = float("--title-size") { t.size = v }
    if let v = float("--title-x") { t.x = v }
    switch take("--title-position") ?? "top" {
    case "middle", "center": t.y = 0.5
    case "bottom": t.y = 0.87
    default: t.y = 0.13
    }
    if let a = take("--title-anim"), let found = TextAnim.choices.first(where: { $0.0.lowercased() == a.lowercased() }) {
        t.animIn = found.1
    }
    if let bg = take("--title-bg") { t.background = TitleBackground(rawValue: bg) ?? .none }
    if let d = take("--title-depth") { t.depth = d == "scene" ? .scene : d == "back" ? .back : .front }
    options.titles = [t]
}
let captionsPath = take("--captions")
var autoCaptions = false
if let i = args.firstIndex(of: "--auto-captions") { autoCaptions = true; args.remove(at: i) }
if let styleName = take("--caption-style") {
    guard let preset = CaptionPreset(rawValue: styleName) else {
        print("unknown --caption-style \(styleName); choose \(CaptionPreset.allCases.map(\.rawValue).joined(separator: ", "))")
        exit(2)
    }
    preset.apply(to: &options.captions.style)
}
// The intro plays before the video and the outro after it (the output gets longer by them).
if let name = take("--intro") { options.cards.intro = true; options.cards.name = name }
if let name = take("--outro") { options.cards.outro = true; options.cards.outroName = name }
if let tag = take("--tagline") { options.cards.tagline = tag; options.cards.outroTagline = tag }
if let cta = take("--cta") { options.cards.outroTagline = cta }
if let s = take("--intro-length").flatMap(Double.init) { options.cards.duration = min(max(s, 1.5), 6) }
if let s = take("--outro-length").flatMap(Double.init) { options.cards.outroDuration = min(max(s, 1.5), 6) }
if let logo = take("--logo") { options.cards.logo = URL(fileURLWithPath: logo) }
if let m = take("--music") { options.audio.music = URL(fileURLWithPath: m) }
// --sound PATH@SECONDS[:VOLUME]: a sound-effect clip at an output time (repeatable).
while let spec = take("--sound") {
    let parts = spec.split(separator: "@", maxSplits: 1).map(String.init)
    let timing = parts.count == 2 ? parts[1].split(separator: ":").compactMap { Double($0) } : []
    guard parts.count == 2, let at = timing.first else { print("bad --sound \(spec) (use PATH@SECONDS[:VOLUME])"); exit(2) }
    var clip = AudioClip(url: URL(fileURLWithPath: parts[0]), lane: .effects, start: at)
    if timing.count > 1 { clip.volume = Float(timing[1]) }
    options.audio.clips.append(clip)
}
if let v = float("--music-volume") { options.audio.musicVolume = v }
if let v = float("--music-fade-in") { options.audio.musicFadeIn = Double(v) }
if let v = float("--music-fade-out") { options.audio.musicFadeOut = Double(v) }
if let v = float("--music-offset") { options.audio.musicOffset = Double(v) }
if let v = float("--recording-volume") { options.audio.recordingVolume = v }
if let i = args.firstIndex(of: "--no-duck") { options.audio.duck = false; args.remove(at: i) }
if let v = float("--ripple-size") { options.style.rippleSize = v }
if let v = float("--auto-zoom") { options.style.autoZoom = v }
if let v = float("--zoom-hold") { options.style.zoomHold = v }
if let i = args.firstIndex(of: "--hide-dots") { options.style.hideIndicators = true; args.remove(at: i) }
let tapsLog = take("--taps")
var detectTaps = false
if let i = args.firstIndex(of: "--detect-taps") { detectTaps = true; args.remove(at: i) }
if let v = float("--scale") { options.style.deviceScale = v }
if let v = float("--shadow-soft") { options.style.shadowSoftness = v }
if let v = float("--shadow-opacity") { options.style.shadowOpacity = v }
if let v = float("--light-angle") { options.style.lightAngleDeg = v }
if let v = float("--sharpen") { options.style.screenSharpen = min(max(v, 0), 1) }
if let v = float("--exposure") { options.style.gradeExposure = min(max(v, -2), 2) }
if let v = float("--contrast") { options.style.gradeContrast = min(max(v, 0.5), 1.5) }
if let v = float("--saturation") { options.style.gradeSaturation = min(max(v, 0), 2) }
if let name = take("--light-setup") {
    guard let setup = LightSetup(rawValue: name) else {
        print("--light-setup expects one of: \(LightSetup.allCases.map(\.rawValue).joined(separator: ", "))"); exit(2)
    }
    setup.put(on: &options.style)
}
if let v = float("--room-light") { options.style.roomLight = min(max(v, 0), 1) }
if let i = args.firstIndex(of: "--real-shadows") { options.style.realShadows = true; args.remove(at: i) }
if let hex = take("--custom-color") {
    guard let rgb = Rgb(hex: hex) else { print("--custom-color expects #RRGGBB"); exit(2) }
    options.style.customFinish = true
    options.style.customFinishColor = rgb
    options.style.clay = false
}
if let i = args.firstIndex(of: "--hide-notch") { options.style.hideNotch = true; args.remove(at: i) }
if let sb = take("--status-bar") {
    guard let mode = ScreenChrome.StatusBarStyle(rawValue: sb) else { print("--status-bar expects off|auto|light|dark"); exit(2) }
    options.screenChrome.statusBar = mode
}
if let t = take("--status-bar-time") { options.screenChrome.statusBarTime = t }
if let bf = take("--browser-frame") {
    guard let theme = ScreenChrome.ChromeTheme(rawValue: bf) else { print("--browser-frame expects off|light|dark"); exit(2) }
    options.screenChrome.browserFrame = theme
}
if let u = take("--browser-url") {
    options.screenChrome.browserURL = u
    if options.screenChrome.browserFrame == .off { options.screenChrome.browserFrame = .dark }
}
if let i = args.firstIndex(of: "--menu-bar") { options.screenChrome.menuBar = true; args.remove(at: i) }
if let app = take("--menu-bar-app") { options.screenChrome.menuBarApp = app; options.screenChrome.menuBar = true }
if let i = args.firstIndex(of: "--dock") { options.screenChrome.dock = true; args.remove(at: i) }
if let v = float("--screen-padding") { options.screenChrome.screenPadding = min(max(v, 0), 0.16) }
let bgKind = take("--bg"), bgImage = take("--bg-image")
let color1 = take("--color1").map { Rgb(hex: $0) }, color2 = take("--color2").map { Rgb(hex: $0) }
if color1 == .some(nil) || color2 == .some(nil) { print("colours must be #RRGGBB"); exit(2) }
switch bgKind ?? (bgImage != nil ? "image" : "auto") {
case "auto": options.background = .auto
case "blur": options.background = .blurredVideo
case "transparent": options.background = .transparent
case "video":
    guard let path = take("--bg-video") else { print("--bg video needs --bg-video PATH"); exit(2) }
    options.background = .video(URL(fileURLWithPath: path))
case "solid":
    options.background = .solid((color1 ?? nil) ?? Rgb(r: 0.95, g: 0.95, b: 0.97))
case "gradient":
    options.background = .gradient(top: (color1 ?? nil) ?? Rgb(r: 0.36, g: 0.42, b: 0.98),
                                   bottom: (color2 ?? nil) ?? Rgb(r: 0.09, g: 0.07, b: 0.25))
case "image":
    guard let path = bgImage else { print("--bg image needs --bg-image PATH"); exit(2) }
    options.background = .image(URL(fileURLWithPath: path))
case let other:
    print("unknown --bg \(other); choose auto, gradient, solid, image, video, blur or transparent"); exit(2)
}
var fpsGiven = false
if let f = take("--fps"), let v = Int(f) { options.fps = v; fpsGiven = true }
if let a = take("--aspect") {
    guard let found = OutputAspect(rawValue: a) else {
        print("unknown aspect \(a); choose one of: \(OutputAspect.allCases.map(\.rawValue).joined(separator: ", "))")
        exit(2)
    }
    options.aspect = found
    // App Store previews must be at most 30 fps.
    if found.isAppStore && !fpsGiven { options.fps = 30 }
    // App Store Connect accepts H.264 (or ProRes) previews, not HEVC.
    if found.isAppStore && codecArg == nil { options.codec = .h264 }
}
if let w = take("--width").flatMap(Int.init), let h = take("--height").flatMap(Int.init) {
    options.aspect = .custom
    options.customSize = CustomExportSize(width: w, height: h)
} else if take("--width") != nil || take("--height") != nil {
    print("provide both --width PX and --height PX for a custom export size"); exit(2)
}
if let w = take("--window") {
    let parts = w.split(separator: "-").compactMap { Double($0) }
    guard parts.count == 2, parts[1] > parts[0] else { print("--window expects A-B (output seconds)"); exit(2) }
    options.window = parts[0]...parts[1]
}
// --scene PACK_DIR: play the recording in a pre-rendered scene (a folder scenes/pack_shot.sh makes)
// in place of a 3D device. --scene-also FILE puts another recording on the scene's other screen,
// --scene-screen display|phone names the screen the input goes on (default: the one of its shape),
// --scene-brightness 0..1.5 is how bright the screens are (default 0.9).
var sceneAlso: [URL] = []
while let f = take("--scene-also") { sceneAlso.append(URL(fileURLWithPath: f)) }
let sceneScreen = take("--scene-screen")
let sceneBrightness = take("--scene-brightness").flatMap(Float.init)
if let dir = take("--scene") {
    let folder = URL(fileURLWithPath: dir, isDirectory: true)
    let pack: ScenePack
    do { pack = try ScenePack.load(folder) } catch { print("\(error)"); exit(1) }
    if let sceneScreen, !pack.screens.contains(where: { $0.id == sceneScreen }) {
        print("the scene has no screen \(sceneScreen); it has: \(pack.screens.map(\.id).joined(separator: ", "))"); exit(2)
    }
    options.scene = SceneOptions(pack: folder, brightness: min(max(sceneBrightness ?? 0.9, 0), 1.5), mainScreen: sceneScreen)
    // The scene's own shape and size, unless another was asked for.
    if !CommandLine.arguments.contains("--aspect") { options.aspect = pack.isPortrait ? .portrait : .landscape }
    if !CommandLine.arguments.contains("--res"), min(pack.width, pack.height) <= 1080 { options.preset = .hd1080 }
    // The camera moves at the scene's frame rate: more frames would only repeat its pictures.
    if !fpsGiven { options.fps = pack.fps }
    for url in sceneAlso {
        do {
            let m = try await MediaInput.load(url)
            options.extraTracks.append(DeviceTrack(url: url, duration: m.duration, start: 0))
        } catch { print("can't read \(url.path): \(error)"); exit(1) }
    }
} else if !sceneAlso.isEmpty || sceneScreen != nil || sceneBrightness != nil {
    print("--scene-also, --scene-screen and --scene-brightness go with --scene PACK_DIR"); exit(2)
}
if let m = take("--preset") {
    guard let found = motionPresets.first(where: { $0.name == m }) else {
        print("unknown preset \(m); choose one of: \(motionPresets.map(\.name).joined(separator: ", "))")
        exit(2)
    }
    options.motion = found.preset
}
guard args.count == 2 else {
    print("usage: demo-animator-cli <input> <output.mp4|gif|png> [--res 4k|1080p] [--codec hevc|h264] [--seconds N] [--preset NAME] [--aspect A] [--width PX --height PX] [--window A-B] [--fps N]\n  [--bg auto|gradient|solid|image|blur] [--color1 #RRGGBB] [--color2 #RRGGBB] [--bg-image PATH]\n  [--bg-motion none|aurora|silk|flow|sweep|rays|orbs|horizon] [--bg-speed 0.25..3] [--bg-intensity 0.1..2] [--parallax 0..1] [--grain 0..1] [--hand fair|light|medium|brown|dark|deep] [--hand-left] [--hand-points] [--hand-both] [--no-second-hand] [--no-trackpad] [--touch-screen] [--type SECONDS[:SPEED],TEXT] [--hand-taps both|thumb|finger] [--hand-at A-B] [--grain-all] [--bg-even]\n  [--vignette 0..1] [--vignette-softness 0..1]\n  [--lid SECONDS:DEGREES[:TAKES],...  a laptop's lid: 0 shut, 101 open, to 135]\n  [--scale 0.3..0.95] [--shadow-soft 0..1] [--shadow-opacity 0..1] [--light-angle DEG]\n  [--reflection 0..1] [--flat] [--speed 0.5..2] [--bounce 0..1] [--ten-bit (HEVC Main 10)] [--watermark]\n  [--detect-taps | --taps log.json] [--ripple-size 0..1] [--hide-dots] [--auto-zoom 0..1] [--zoom-hold S]\n  [--music FILE] [--music-volume 0..1] [--music-fade-in S] [--music-fade-out S] [--music-offset S] [--recording-volume 0..1] [--no-duck]\n  [--title TEXT [--title-start S] [--title-duration S] [--title-size 0..0.2] [--title-position top|middle|bottom] [--title-anim fade|rise|pop|slide|focus|reveal] [--title-bg none|pill|box] [--title-depth front|back|scene]]\n  [--intro NAME] [--outro NAME] [--tagline TEXT] [--cta TEXT (outro's line)] [--intro-length S] [--outro-length S] [--logo PNG]\n  [--camera orbit@A-B[:AMOUNT] | push-in | pull-back | sweep | zoom@A-B:X,Y,W,H]   camera moves (repeatable)\n  [--crop T,B,L,R | --hide-status-bar] [--censor X,Y,W,H[@A-B]] [--find-private]   privacy\n  [--cut A-B] [--clip-speed A-B:X] [--freeze T:SECONDS]   edits, in recording seconds (repeatable); --start/--end then apply to the edited video\n  [--scene PACK_DIR [--scene-screen ID] [--scene-also FILE] [--scene-brightness 0..1.5]]   play it in a pre-rendered scene\n  [--start S] [--end S]   trim, in seconds of the input\n  input: video (mov, mp4) or screenshot (png, jpg, heic); --duration S for screenshots (default 6)\n  output: .mp4 video, .gif (--gif-fps 10..30, --gif-width PX, capped at 15 MB) or .png still (--still-time S, default: final pose)\n  aspects: \(OutputAspect.allCases.map(\.rawValue).joined(separator: ", "))\n  presets: \(motionPresets.map(\.name).joined(separator: ", "))")
    exit(2)
}
let input = URL(fileURLWithPath: args[0])
let output = URL(fileURLWithPath: args[1])
guard FileManager.default.fileExists(atPath: input.path) else {
    print("input not found: \(input.path)")
    exit(1)
}
let outSize = options.resolvedSize()
print("exporting \(input.lastPathComponent) -> \(output.path) at \(outSize.width)x\(outSize.height)@\(options.fps) \(options.codec.rawValue), motion \(motionPresets.first { $0.preset == options.motion }!.name), background \(options.background.name)")
do {
    if !editSpecs.isEmpty {
        let sourceDuration = try await AVURLAsset(url: input).load(.duration).seconds
        var edits = EditList(duration: sourceDuration)
        func nums(_ s: String, _ sep: Character) -> [Double] { s.split(separator: sep).compactMap { Double($0) } }
        for (flag, spec) in editSpecs {
            switch flag {
            case "--cut":
                let r = nums(spec, "-")
                guard r.count == 2, let a = edits.editedTime(ofSource: r[0]), let b = edits.editedTime(ofSource: r[1]) else {
                    print("bad --cut \(spec) (use A-B in recording seconds)"); exit(2)
                }
                edits.cut(from: a, to: b)
            case "--clip-speed":
                let parts = spec.split(separator: ":")
                let r = parts.count == 2 ? nums(String(parts[0]), "-") : []
                guard r.count == 2, let x = Double(parts[1]), let a = edits.editedTime(ofSource: r[0]),
                      let b = edits.editedTime(ofSource: r[1]) else {
                    print("bad --clip-speed \(spec) (use A-B:X)"); exit(2)
                }
                edits.split(at: b)
                edits.split(at: a)
                if let i = edits.segmentIndex(at: a + 0.01) { edits.setSpeed(x, segment: i) }
            default:
                let r = nums(spec, ":")
                guard r.count == 2, let t = edits.editedTime(ofSource: r[0]) else { print("bad --freeze \(spec) (use T:SECONDS)"); exit(2) }
                edits.freeze(at: t, seconds: r[1])
            }
        }
        if let k = transitionArg {
            guard let kind = TransitionKind.named(k) else { print("unknown transition \(k)"); exit(2) }
            for i in edits.segments.indices.dropFirst() { edits.segments[i].transition = kind }
        }
        options.edits = edits
        print(String(format: "edits: %d segments, %.2f s -> %.2f s", edits.segments.count, sourceDuration, edits.duration))
    }
    if findPrivate {
        let start = Date()
        let found = try await PrivacyScan.scan(input)
        manualCensors += found
        print(String(format: "private info: %d regions in %.1f s", found.count, Date().timeIntervalSince(start)))
        for c in found {
            print(String(format: "  %@ %.2f-%.2f s  (%.2f, %.2f, %.2f, %.2f)", c.label, c.start, c.end, c.rect[0], c.rect[1], c.rect[2], c.rect[3]))
        }
    }
    if enterArg != nil || leaveArg != nil {
        var e: EditList
        if let existing = options.edits { e = existing } else { e = EditList(duration: try await AVURLAsset(url: input).load(.duration).seconds) }
        if let k = enterArg { guard let kind = TransitionKind.named(k) else { print("unknown --enter \(k)"); exit(2) }; e.segments[0].transition = kind }
        if let k = leaveArg { guard let kind = TransitionKind.named(k) else { print("unknown --leave \(k)"); exit(2) }; e.exit = kind }
        options.edits = e
    }
    options.censors = censorRegions(manualCensors, edits: options.edits)
    options.handSpans = handSpans(handClips, edits: options.edits)
    options.typing = Typing.keys(typed, edits: options.edits)
    if let log = tapsLog {
        // The recording's own size: a log in pixels is in those, not in the poster thumbnail's.
        options.touches = try TouchImport.load(URL(fileURLWithPath: log), videoSize: try await MediaInput.load(input).pixelSize())
        print("taps: \(options.touches.tracks.count) from \(log)")
    } else if detectTaps {
        let start = Date()
        options.touches = try await TouchDetection.detect(input)
        let drags = options.touches.tracks.filter(\.isDrag).count
        print(String(format: "taps: detected %d (%d drags) in %.1f s, indicator radius %.3f",
                     options.touches.tracks.count, drags, Date().timeIntervalSince(start), options.touches.indicatorRadius))
        for tr in options.touches.tracks {
            print(String(format: "  %.2f-%.2f s  (%.2f, %.2f)%@", tr.begin, tr.end, tr.points[0].x, tr.points[0].y, tr.isDrag ? " drag" : ""))
        }
    }
    if let capFile = captionsPath {
        let raw = try String(contentsOf: URL(fileURLWithPath: capFile), encoding: .utf8)
        options.captions.cues = CaptionSRT.parse(raw)
        print("captions: \(options.captions.cues.count) cues from \(capFile)")
    } else if autoCaptions {
        let start = Date()
        options.captions.cues = try await CaptionTranscriber.transcribe(url: input)
        print(String(format: "captions: transcribed %d cues in %.1f s", options.captions.cues.count, Date().timeIntervalSince(start)))
    }
    if !deviceSizeGiven {
        let px = try await MediaInput.load(input).pixelSize()
        options.style.deviceSize = .matching(pixels: px)
        // A foldable's cover screen plays on the closed phone, as in the app.
        if DeviceSize.isDuoOuter(pixels: px) {
            options.style.duoPose = .closed
            options.style.duoFoldDeg = DuoPose.closed.defaultFoldDeg
        }
    if options.style.flat && options.style.deviceSize == .watchUltra4 && options.style.deviceModel.isEmpty {
        options.style.deviceModel = Bezels.ultra4Model(color: options.style.deviceColor)
    }
        // A Mac app or a website shows as the screen alone, as the app does; not when a device
        // is asked for by name (--device).
        options.style.screenOnly = DeviceSize.isComputerScreen(pixels: px) && options.style.deviceModel.isEmpty
    }
    let stats = try await Exporter().export(input: input, output: output, options: options)
    print(stats)
} catch {
    print("export failed: \(error)")
    exit(1)
}
