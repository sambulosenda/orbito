import AppKit
import AVFoundation
import WebKit

/// Plays a code clip's page in a web view no one sees and films it, one frame at a time, on a
/// clock of the page's own: time moves only when the next frame is wanted, so every frame is the
/// same each time it's drawn, however long the drawing takes.
///
/// The page's clock: `performance.now()`, `Date`, `requestAnimationFrame`, `setTimeout` and
/// `setInterval` keep the clip's time; CSS animations and transitions and Web Animations are held
/// at it; `window.render(t, controls)`, when the page has one, is called with it every frame.
///
/// The page may be someone else's (a project they sent is filmed again when its movie is gone), so
/// it has its own folder and nothing more: no network, no other page, nothing kept after it, and
/// it's given up on when it takes too long.
@MainActor
public final class CodeClipRenderer: NSObject, WKNavigationDelegate, WKScriptMessageHandler, WKUIDelegate {
    /// Something the page did wrong, with where in it (1-based lines of the HTML).
    public struct PageError: Error, CustomStringConvertible, Sendable {
        public var messages: [String]
        public var description: String { messages.joined(separator: "\n") }
    }

    public struct Output: Sendable {
        public var movie: URL
        /// What the page logged (console.log, warn, error), first ones first.
        public var log: [String]
        /// Stretches where nothing on the page moves (seconds), at least a second long.
        public var still: [[Double]]
    }

    private let clip: CodeClip
    private let folder: URL
    private var web: WKWebView!
    private var window: NSWindow!
    private var loaded: CheckedContinuation<Void, Error>?
    private var errors: [String] = []
    private var log: [String] = []
    /// The page is in: from then on it goes nowhere else.
    private var opened = false

    /// The longest one frame may take, and the page to load.
    static let patience = 20.0

    private init(_ clip: CodeClip) throws {
        if let problem = clip.problem { throw PageError(messages: [problem]) }
        self.clip = clip
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("orbito-code-clip-\(UUID().uuidString)", isDirectory: true)
        super.init()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    // MARK: What callers use

    /// Films `clip` into its movie (`clip.movieURL`), with the description beside it. A movie
    /// already made for the same clip is used as it is.
    public static func render(_ clip: CodeClip, progress: (@MainActor (Double) -> Void)? = nil) async throws -> Output {
        let out = clip.movieURL
        if FileManager.default.fileExists(atPath: out.path) {
            try? clip.writeSidecar()
            return Output(movie: out, log: [], still: [])
        }
        let r = try CodeClipRenderer(clip)
        defer { r.close() }
        try await r.open()
        try FileManager.default.createDirectory(at: CodeClip.folder, withIntermediateDirectories: true)
        let tmp = CodeClip.folder.appendingPathComponent(".\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let still = try await r.film(to: tmp, progress: progress)
        try r.check()
        // The movie is named by what its pictures show, which must be what was filmed.
        guard clip.movieURL == out else { throw PageError(messages: ["One of its pictures changed while it was being filmed. Try again."]) }
        try? FileManager.default.removeItem(at: out)
        try FileManager.default.moveItem(at: tmp, to: out)
        try clip.writeSidecar()
        return Output(movie: out, log: r.log, still: still)
    }

    /// Pictures of the page at `times` (seconds), for a filmstrip, without making the movie.
    /// Throws when the page fails to load or errs on the way.
    public static func frames(_ clip: CodeClip, at times: [Double]) async throws -> (images: [CGImage], log: [String]) {
        let r = try CodeClipRenderer(clip)
        defer { r.close() }
        try await r.open()
        var images: [CGImage] = []
        // Time only goes forward on the page's clock: walk to each time in frame steps, as filming
        // does, so a timer or an animation started on the way is where it would be in the movie.
        var frame = 0
        for t in times.sorted() {
            let target = min(clip.frameCount - 1, max(0, Int((t * clip.fps).rounded(.down))))
            while frame <= target { try await r.step(to: Double(frame) / clip.fps); frame += 1 }
            images.append(try await r.snapshot())
        }
        try r.check()
        return (images, r.log)
    }

    // MARK: The page

    private func open() async throws {
        // The page, and the pictures it uses, in a folder of its own it may read from.
        let index = folder.appendingPathComponent("index.html")
        try clip.source.write(to: index, atomically: true, encoding: .utf8)
        var controls = clip.resolvedValues.mapValues(\.json)
        for (name, url) in clip.images {
            guard Self.isPicture(url) else { throw PageError(messages: ["images: no picture at \(url.path) (\(name))"]) }
            try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(name))
        }
        for (i, c) in clip.controls.enumerated() where c.type == .image {
            guard let path = clip.value(c.id)?.string, !path.isEmpty else { controls[c.id] = ""; continue }
            let url = URL(fileURLWithPath: path)
            guard Self.isPicture(url) else { throw PageError(messages: ["control \(c.id): no picture at \(path)"]) }
            // (Not a name one of `images` may have: those can't be hidden files.)
            let name = ".control-\(i)" + (CodeClip.isControlID(url.pathExtension) ? ".\(url.pathExtension)" : ".png")
            try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(name))
            controls[c.id] = name
        }
        let values = String(decoding: try JSONSerialization.data(withJSONObject: controls, options: [.sortedKeys]), as: UTF8.self)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let scripts = config.userContentController
        scripts.add(try await Self.offline())
        scripts.addUserScript(WKUserScript(source: Self.offlineScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        scripts.add(self, name: "orbito")
        scripts.addUserScript(WKUserScript(source: Self.clockScript(values: values, duration: clip.duration, fps: clip.fps),
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.suppressesIncrementalRendering = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let points = clip.points
        web = WKWebView(frame: CGRect(origin: .zero, size: points), configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        // A window, never shown, so the page lays out and paints as it would on screen.
        window = NSWindow(contentRect: CGRect(x: -20000, y: -20000, width: points.width, height: points.height),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = web

        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            loaded = c
            web.loadFileURL(index, allowingReadAccessTo: folder)
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(Self.patience))
                if let c = self.loaded { self.loaded = nil; c.resume(throwing: PageError(messages: ["The page didn't load in \(Int(Self.patience)) s."])) }
            }
        }
        opened = true
        // Fonts and pictures in before the first frame.
        try await within { [web] in
            _ = try? await web!.callAsyncJavaScript("""
                await document.fonts.ready;
                await Promise.all([...document.images].map(i => (i.decode ? i.decode() : Promise.resolve()).catch(() => {})));
                return 1;
                """, contentWorld: .page)
        }
        try check()
    }

    private func close() {
        web?.configuration.userContentController.removeAllScriptMessageHandlers()
        web?.stopLoading()
        web?.navigationDelegate = nil
        web?.uiDelegate = nil
        window?.contentView = nil
        window?.close()
        web = nil
    }

    /// Whether there's a picture at `url`: a page someone sent is never handed any other file.
    private static func isPicture(_ url: URL) -> Bool {
        // (What a package may take a copy of, so its owner is asked about all a clip shows.)
        guard url.isFileURL, ProjectPackage.isEmbeddable(url) else { return false }
        if url.pathExtension.lowercased() == "svg" { return true }
        return CGImageSourceCreateWithURL(url as CFURL, nil).map { CGImageSourceGetCount($0) > 0 } ?? false
    }

    /// `work`, or an error once it has taken longer than a page may: one that never ends (a loop
    /// without a way out) would otherwise hold up whoever waits for it.
    private func within<T>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, Error>) in
            var waiting: CheckedContinuation<T, Error>? = c
            let limit = Task { @MainActor in
                guard (try? await Task.sleep(for: .seconds(Self.patience))) != nil else { return }
                waiting?.resume(throwing: PageError(messages: ["The page took over \(Int(Self.patience)) s for one frame."]))
                waiting = nil
            }
            Task { @MainActor in
                let result: Result<T, Error>
                do { result = .success(try await work()) } catch { result = .failure(error) }
                limit.cancel()
                waiting?.resume(with: result)
                waiting = nil
            }
        }
    }

    /// Throws what the page did wrong so far.
    private func check() throws {
        guard errors.isEmpty else { throw PageError(messages: Array(errors.prefix(8))) }
    }

    private func step(to seconds: Double) async throws {
        try await within { [web] in
            _ = try await web!.callAsyncJavaScript("return window.__orbitoStep(ms)", arguments: ["ms": seconds * 1000], contentWorld: .page)
        }
    }

    private func snapshot() async throws -> CGImage {
        let config = WKSnapshotConfiguration()
        let backing = window.backingScaleFactor > 0 ? window.backingScaleFactor : 2
        config.snapshotWidth = NSNumber(value: Double(clip.width) / backing)
        config.afterScreenUpdates = true
        let image = try await within { [web] in try await web!.takeSnapshot(configuration: config) }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw PageError(messages: ["Couldn't take a picture of the page."])
        }
        if cg.width == clip.width && cg.height == clip.height { return cg }
        // Drawn to the clip's exact size (a screen at another scale snapshots a pixel off).
        guard let ctx = CGContext(data: nil, width: clip.width, height: clip.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return cg }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: clip.width, height: clip.height))
        return ctx.makeImage() ?? cg
    }

    // MARK: Filming

    /// Writes every frame. Returns the still stretches (nothing changing for a second or more).
    private func film(to url: URL, progress: (@MainActor (Double) -> Void)?) async throws -> [[Double]] {
        let w = clip.width / 2 * 2, h = clip.height / 2 * 2
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let codec: AVVideoCodecType = max(w, h) > 4096 ? .hevc : .h264
        let bits = min(80_000_000, max(8_000_000, Double(w * h) * clip.fps * 0.25))
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(bits), AVVideoExpectedSourceFrameRateKey: clip.fps],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ])
        writer.add(input)
        guard writer.startWriting() else { throw ExportError.writer(writer.error?.localizedDescription ?? "start failed") }
        writer.startSession(atSourceTime: .zero)

        let n = clip.frameCount
        var still: [[Double]] = []
        var lastPrint: [UInt8] = []
        var stillFrom = 0
        // Each frame is copied and compared with the one before it off the main thread, while the
        // page draws the next: at a laptop's size that takes as long as the drawing does, and the
        // app has its own windows to draw meanwhile.
        var copying: Task<Copy?, Never>?
        func write(_ i: Int) async throws {
            guard let copy = await copying?.value else { throw ExportError.pixelBuffer("couldn't take the page's frame") }
            if Self.differ(copy.print, lastPrint) {
                if i - stillFrom >= Int(clip.fps) { still.append([Double(stillFrom) / clip.fps, Double(i) / clip.fps]) }
                stillFrom = i
                lastPrint = copy.print
            }
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            adaptor.append(copy.buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(clip.fps)))
            progress?(Double(i + 1) / Double(n))
        }
        let began = ContinuousClock.now, limit = Duration.seconds(60 + n)
        for i in 0..<n {
            try Task.checkCancellation()
            if ContinuousClock.now - began > limit { throw PageError(messages: ["The page takes too long to draw."]) }
            try await step(to: Double(i) / clip.fps)
            if i == 0 || i % 30 == 0 { try check() }
            let image = try await snapshot()
            if i > 0 { try await write(i - 1) }
            let pool = Pool(pool: adaptor.pixelBufferPool)
            copying = Task.detached(priority: .userInitiated) {
                Self.buffer(image, width: w, height: h, pool: pool.pool).map { Copy(buffer: $0, print: Self.fingerprint(image)) }
            }
        }
        if n > 0 { try await write(n - 1) }
        if n - stillFrom >= Int(clip.fps) { still.append([Double(stillFrom) / clip.fps, Double(n) / clip.fps]) }
        // The last frame lasts its frame's length, so the movie is the clip's length.
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(clip.fps)))
        await writer.finishWriting()
        guard writer.status == .completed else { throw ExportError.writer(writer.error?.localizedDescription ?? "couldn't write the clip") }
        return still
    }

    /// A frame as the movie takes it, and its fingerprint.
    private struct Copy: @unchecked Sendable {
        let buffer: CVPixelBuffer
        let print: [UInt8]
    }

    /// (A pool may be used from any thread.)
    private struct Pool: @unchecked Sendable { let pool: CVPixelBufferPool? }

    private nonisolated static func buffer(_ image: CGImage, width: Int, height: Int, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) }
        if pb == nil { CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &pb) }
        guard let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        ctx?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pb
    }

    /// A small grey picture of a frame (192 px on its long side), to tell frames that look the same.
    private nonisolated static func fingerprint(_ image: CGImage) -> [UInt8] {
        let long = 192.0, a = Double(image.width) / Double(max(1, image.height))
        let w = max(8, Int(a >= 1 ? long : long * a)), h = max(8, Int(a >= 1 ? long / a : long))
        var px = [UInt8](repeating: 0, count: w * h)
        px.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return px
    }

    /// Whether two fingerprints differ by more than noise: any spot changed by over 8 levels.
    private static func differ(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return true }
        for i in a.indices where abs(Int(a[i]) - Int(b[i])) > 8 { return true }
        return false
    }

    // MARK: Offline

    /// Blocks every address but the page's own files and what it makes itself.
    private static func offline() async throws -> WKContentRuleList {
        let own = ["^file:", "^data:", "^blob:", "^about:"].map { #"{"trigger":{"url-filter":"\#($0)"},"action":{"type":"ignore-previous-rules"}}"# }
        let rules = #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}},"# + own.joined(separator: ",") + "]"
        guard let list = try await WKContentRuleListStore.default()?.compileContentRuleList(forIdentifier: "code-clip-offline", encodedContentRuleList: rules) else {
            throw PageError(messages: ["The page couldn't be kept offline, so it wasn't opened."])
        }
        return list
    }

    /// The ways out that aren't an address the rules see.
    private static let offlineScript = """
        for (const k of ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel', 'WebTransport']) {
          try { Object.defineProperty(window, k, { value: undefined, writable: false, configurable: false }); } catch (_) {}
        }
        """

    // MARK: WKUIDelegate

    public func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                        type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    public func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                        completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        completionHandler(nil)
    }

    // MARK: WKNavigationDelegate, WKScriptMessageHandler

    /// The page itself, once; frames inside it only hold what it writes into them.
    public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let frame = action.targetFrame, !action.shouldPerformDownload else { return decisionHandler(.cancel) }
        let allowed = frame.isMainFrame ? !opened && url.isFileURL : ["about", "data", "blob"].contains(url.scheme ?? "")
        decisionHandler(allowed ? .allow : .cancel)
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        errors.append("The page crashed.")
        loaded?.resume(throwing: PageError(messages: errors))
        loaded = nil
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded?.resume()
        loaded = nil
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: PageError(messages: ["The page didn't load: \(error.localizedDescription)"]))
        loaded = nil
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: PageError(messages: ["The page didn't load: \(error.localizedDescription)"]))
        loaded = nil
    }

    public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
        let text = (body["text"] as? String ?? "").prefix(500)
        switch kind {
        case "error":
            let line = (body["line"] as? NSNumber)?.intValue ?? 0, col = (body["column"] as? NSNumber)?.intValue ?? 0
            let at = line > 0 ? "line \(line)\(col > 0 ? ":\(col)" : ""): " : ""
            let when = (body["t"] as? NSNumber).map { String(format: " (at %.2f s)", $0.doubleValue) } ?? ""
            let entry = "\(at)\(text)\(when)"
            if !errors.contains(entry) { errors.append(entry) }
        default:
            if log.count < 50 { log.append("\(kind): \(text)") }
        }
    }

    // MARK: The clock

    static func clockScript(values: String, duration: Double, fps: Double) -> String {
        """
        (() => {
          const post = (m) => { try { window.webkit.messageHandlers.orbito.postMessage(m); } catch (_) {} };
          let now = 0;
          const born = new WeakMap();
          const raf = new Map(); let rid = 0;
          const timers = new Map(); let tid = 0;
          const RealDate = Date;
          const base = new RealDate(2026, 8, 9, 9, 41, 0).getTime();
          class ClipDate extends RealDate {
            constructor(...a) { if (a.length === 0) super(base + now); else super(...a); }
            static now() { return base + now; }
          }
          window.Date = ClipDate;
          performance.now = () => now;
          window.requestAnimationFrame = (cb) => { raf.set(++rid, cb); return rid; };
          window.cancelAnimationFrame = (id) => { raf.delete(id); };
          window.setTimeout = (cb, ms = 0, ...a) => { timers.set(++tid, { at: now + Math.max(0, +ms || 0), cb, a, every: 0 }); return tid; };
          window.setInterval = (cb, ms = 0, ...a) => { const e = Math.max(1, +ms || 0); timers.set(++tid, { at: now + e, cb, a, every: e }); return tid; };
          window.clearTimeout = window.clearInterval = (id) => { timers.delete(id); };
          const controls = \(values);
          window.bezelcut = window.orbito = { t: 0, duration: \(duration), fps: \(fps), controls,
            progress: 0,
            /// 0 before `from` s, 1 after `to` s, eased between (cubic in-out).
            ease: (from, to, t) => { const x = Math.min(1, Math.max(0, ((t ?? window.orbito.t) - from) / Math.max(1e-6, to - from))); return x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2; },
          };
          window.addEventListener('error', (e) => post({ kind: 'error', text: String(e.message || e), line: e.lineno || 0, column: e.colno || 0, t: now / 1000 }));
          window.addEventListener('unhandledrejection', (e) => post({ kind: 'error', text: 'unhandled rejection: ' + String(e.reason), t: now / 1000 }));
          for (const k of ['log', 'info', 'warn', 'error']) {
            const real = console[k].bind(console);
            console[k] = (...a) => { real(...a); post({ kind: k === 'info' ? 'log' : k, text: a.map(String).join(' ') }); };
          }
          // The controls: CSS variables on the page, and the words and pictures of elements that name one.
          const apply = () => {
            const root = document.documentElement;
            if (!root) return;
            for (const [k, v] of Object.entries(controls)) {
              if (typeof v === 'number') root.style.setProperty('--' + k, String(v));
              else if (typeof v === 'boolean') root.style.setProperty('--' + k, v ? '1' : '0');
              else root.style.setProperty('--' + k, /^#[0-9A-Fa-f]{6}$/.test(v) ? v : JSON.stringify(v));
            }
            for (const el of document.querySelectorAll('[data-control]')) {
              const v = controls[el.dataset.control];
              if (v === undefined) continue;
              if (el.tagName === 'IMG') { if (v) el.src = v; }
              else el.textContent = String(v);
            }
          };
          document.addEventListener('DOMContentLoaded', apply);
          let applied = false;
          window.__orbitoStep = (ms) => {
            if (!applied) { apply(); applied = true; }
            for (;;) {
              let next = null, nid = 0;
              for (const [id, t] of timers) if (t.at <= ms && (!next || t.at < next.at)) { next = t; nid = id; }
              if (!next) break;
              now = next.at;
              if (next.every) next.at += next.every; else timers.delete(nid);
              try { typeof next.cb === 'function' ? next.cb(...next.a) : (0, eval)(String(next.cb)); }
              catch (e) { post({ kind: 'error', text: String(e && e.stack || e), line: e.line || 0, column: e.column || 0, t: now / 1000 }); }
            }
            now = ms;
            window.orbito.t = ms / 1000;
            window.orbito.progress = Math.min(1, ms / 1000 / Math.max(1e-6, window.orbito.duration));
            const q = [...raf.values()]; raf.clear();
            for (const cb of q) {
              try { cb(now); } catch (e) { post({ kind: 'error', text: String(e && e.stack || e), line: e.line || 0, column: e.column || 0, t: now / 1000 }); }
            }
            if (typeof window.render === 'function') {
              try { window.render(ms / 1000, controls); }
              catch (e) { post({ kind: 'error', text: 'render: ' + String(e && e.message || e), line: e.line || 0, column: e.column || 0, t: now / 1000 }); }
            }
            for (const a of document.getAnimations()) {
              if (!born.has(a)) born.set(a, ms);
              try { a.pause(); a.currentTime = ms - born.get(a); } catch (_) {}
            }
            for (const v of document.querySelectorAll('video')) { try { v.pause(); v.currentTime = ms / 1000; } catch (_) {} }
            return document.body ? document.body.offsetHeight : 0;
          };
        })();
        """
    }
}
