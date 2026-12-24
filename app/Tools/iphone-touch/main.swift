// iphone-touch: touches the screen of an iPhone or iPad on a cable, through the service Xcode
// itself uses for it (CoreDevice's digitizer). Nothing is installed on the phone; it needs Xcode
// on this Mac, and Developer Mode on the phone.
//
//   iphone-touch list             the devices that can be touched: their CoreDevice identifiers
//   iphone-touch serve <id>       says "ready" (or "error …"), then does each line it's given and
//                                 answers "ok <line>" or "error <line>: why", until its input ends:
//       tap <x> <y>
//       hold <x> <y> <seconds>
//       swipe <x1> <y1> <x2> <y2> <seconds> [flick]
//
// Points are 0-1 of the screen, from its top left. It's a program of its own as the framework is
// Xcode's private one: if that changes, this fails and Bezelcut doesn't.
import CoreDevice
import Foundation

setvbuf(stdout, nil, _IONBF, 0)

/// The devices take a moment to be known after the first ask.
func devices(within seconds: Double) async -> [RemoteDevice] {
    let until = Date().addingTimeInterval(seconds)
    var found: [RemoteDevice] = []
    repeat {
        found = DeviceManager.shared.allDevices().filter { $0.device.supports(CapabilityStaticMember<HIDDeviceCapability>.digitizer) }
        if !found.isEmpty { break }
        try? await Task.sleep(for: .milliseconds(200))
    } while Date() < until
    return found
}

struct Bad: Error { let why: String }

/// The finger's path for a line: seconds after it comes down, and where.
func path(_ words: [String]) throws -> [(after: Double, x: Double, y: Double)] {
    let numbers = words.dropFirst().prefix { $0 != "flick" }.map { Double($0) }
    guard !numbers.contains(where: { $0 == nil || !$0!.isFinite }) else { throw Bad(why: "not numbers") }
    let n = numbers.compactMap { $0 }
    func unit(_ v: Double) -> Double { min(max(v, 0), 1) }
    switch (words.first ?? "", n.count) {
    case ("tap", 2): return [(0, unit(n[0]), unit(n[1])), (0.07, unit(n[0]), unit(n[1]))]
    case ("hold", 3): return [(0, unit(n[0]), unit(n[1])), (min(max(n[2], 0.05), 30), unit(n[0]), unit(n[1]))]
    case ("swipe", 5):
        // As duo-pose draws it: eased to a stop, so a list stays where it's let go; a flick keeps its speed.
        let seconds = min(max(n[4], 0.05), 30), steps = max(2, Int(seconds * 60)), flick = words.last == "flick"
        return (0...steps).map { i in
            let t = Double(i) / Double(steps), e = flick ? t * t : t * t * (3 - 2 * t)
            return (t * seconds, unit(n[0] + (n[2] - n[0]) * e), unit(n[1] + (n[3] - n[1]) * e))
        }
    default: throw Bad(why: "not a touch")
    }
}

func touch(_ digitizer: any HIDDigitizer, _ path: [(after: Double, x: Double, y: Double)]) async throws {
    func send(_ i: Int, _ kind: DigitizerEventType) throws {
        try digitizer.send(pointOne: DigitizerPoint(x: path[i].x, y: path[i].y), pointTwo: nil, eventType: kind, edge: .none, target: .mainScreen)
    }
    let start = ContinuousClock.now
    try send(0, .start)
    do {
        for i in path.indices.dropFirst() {
            try await Task.sleep(until: start + .seconds(path[i].after), clock: .continuous)
            try send(i, .position)
        }
    } catch {
        // Never leave a finger down.
        try? send(path.count - 1, .end)
        throw error
    }
    try send(path.count - 1, .end)
    digitizer.sendBarrier()
}

let args = CommandLine.arguments
switch args.dropFirst().first {
case "list":
    for d in await devices(within: 5) { print(d.id.uuidString) }
case "path" where args.count > 2:
    // What a line would do, touching nothing.
    do { for p in try path(Array(args.dropFirst(2))) { print(String(format: "%.3f %.4f %.4f", p.after, p.x, p.y)) } } catch { print("error \(error)"); exit(1) }
case "serve" where args.count > 2:
    let wanted = UUID(uuidString: args[2])
    guard let device = await devices(within: 8).first(where: { $0.id == wanted }) else {
        print("error not found")
        exit(1)
    }
    let digitizer: any HIDDigitizer
    do { digitizer = try await device.device.getImplementation(for: CapabilityStaticMember<HIDDeviceCapability>.digitizer) } catch {
        print("error \(error)".replacingOccurrences(of: "\n", with: " "))
        exit(1)
    }
    print("ready")
    while let line = readLine() {
        do {
            try await touch(digitizer, try path(line.split(separator: " ").map(String.init)))
            print("ok \(line)")
        } catch { print("error \(line): \(error)".replacingOccurrences(of: "\n", with: " ")) }
    }
default:
    FileHandle.standardError.write(Data("usage: iphone-touch list | serve <device> | path <touch>\n".utf8))
    exit(2)
}
