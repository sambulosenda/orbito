// Draws the glass "split frame" icon: flat 1024 px PNG plus the layers of an Icon Composer document.
// usage: swiftc -O scripts/app-icon.swift -o /tmp/app-icon && /tmp/app-icon app/Resources
import AppKit
import SwiftUI

let side = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r / 255, g / 255, b / 255, a])!
}
func makeCtx() -> CGContext {
    let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(side)); c.scaleBy(x: 1, y: -1) // y runs down, like the reference
    return c
}
func write(_ ctx: CGContext, _ url: URL) {
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}
func linear(_ ctx: CGContext, _ colors: [CGColor], _ locs: [CGFloat], _ a: CGPoint, _ b: CGPoint) {
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locs)!
    ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
func radial(_ ctx: CGContext, _ colors: [CGColor], _ locs: [CGFloat], _ c: CGPoint, _ r: CGFloat) {
    let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locs)!
    ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
}

// MARK: geometry (measured off the reference, on the macOS icon grid: 824 pt body on 1024)

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = RoundedRectangle(cornerRadius: 186, style: .continuous).path(in: body).cgPath
let centre = CGPoint(x: 512, y: 512)
let tilt = -9.5 * Double.pi / 180
let frameW = 624.0, frameH = 443.0, outerR = 66.0, bar = 50.0, innerR = 26.0
let slash = 60.5 * Double.pi / 180
let along = CGVector(dx: cos(slash), dy: -sin(slash)) // up and to the right
let across = CGVector(dx: sin(slash), dy: cos(slash)) // to the right of the cut
let gap = 42.0, slide = 37.0

struct Half {
    let sign: Double // -1 left of the cut, +1 right
    var offset: CGVector { CGVector(dx: along.dx * slide * -sign, dy: along.dy * slide * -sign) }
    func place(_ extra: CGVector = .zero) -> CGAffineTransform {
        CGAffineTransform(translationX: centre.x + offset.dx + extra.dx, y: centre.y + offset.dy + extra.dy).rotated(by: tilt)
    }
    func rounded(inset: Double, radius: Double, _ extra: CGVector = .zero) -> CGPath {
        var t = place(extra)
        let r = CGRect(x: -frameW / 2 + inset, y: -frameH / 2 + inset, width: frameW - 2 * inset, height: frameH - 2 * inset)
        return CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: &t)
    }
    func outer(_ e: CGVector = .zero) -> CGPath { rounded(inset: 0, radius: outerR, e) }
    func inner(_ e: CGVector = .zero) -> CGPath { rounded(inset: bar, radius: innerR, e) }
    /// The side of the cut this half lives on.
    func side(_ e: CGVector = .zero, grow: Double = 0) -> CGPath {
        let L = 2000.0, g = gap / 2 - grow
        let o = CGPoint(x: centre.x + across.dx * g * sign + e.dx, y: centre.y + across.dy * g * sign + e.dy)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: o.x + along.dx * L, y: o.y + along.dy * L))
        p.addLine(to: CGPoint(x: o.x - along.dx * L, y: o.y - along.dy * L))
        p.addLine(to: CGPoint(x: o.x - along.dx * L + across.dx * L * sign, y: o.y - along.dy * L + across.dy * L * sign))
        p.addLine(to: CGPoint(x: o.x + along.dx * L + across.dx * L * sign, y: o.y + along.dy * L + across.dy * L * sign))
        p.closeSubpath()
        return p
    }
    /// The cut edge as a line.
    var cut: (CGPoint, CGPoint) {
        let g = gap / 2, L = 600.0
        let o = CGPoint(x: centre.x + across.dx * g * sign, y: centre.y + across.dy * g * sign)
        return (CGPoint(x: o.x + along.dx * L, y: o.y + along.dy * L), CGPoint(x: o.x - along.dx * L, y: o.y - along.dy * L))
    }
}
let halves = [Half(sign: -1), Half(sign: 1)]

// MARK: parts

func backdrop(_ ctx: CGContext, in rect: CGRect) {
    linear(ctx, [rgb(36, 106, 208), rgb(46, 70, 192), rgb(58, 42, 164), rgb(76, 22, 140)], [0, 0.38, 0.7, 1],
           CGPoint(x: rect.minX + 60, y: rect.minY + 40), CGPoint(x: rect.maxX - 40, y: rect.maxY - 30))
    // cool light from the upper left, warmth pooling lower right, as in the reference
    radial(ctx, [rgb(60, 140, 235, 0.34), rgb(60, 140, 235, 0)], [0, 1], CGPoint(x: rect.minX + 190, y: rect.minY + 130), 420)
    radial(ctx, [rgb(120, 70, 190, 0.35), rgb(120, 70, 190, 0)], [0, 1], CGPoint(x: rect.maxX - 170, y: rect.maxY - 250), 380)
    radial(ctx, [rgb(96, 130, 235, 0.32), rgb(96, 130, 235, 0)], [0, 1], CGPoint(x: centre.x - 30, y: centre.y - 20), 400)
}

/// Clips to one half of a shape and runs `draw`.
func within(_ ctx: CGContext, _ h: Half, _ shape: CGPath, evenOdd: Bool = false, shift: CGVector = .zero, _ draw: () -> Void) {
    ctx.saveGState()
    ctx.addPath(h.side(shift)); ctx.clip()
    ctx.addPath(shape); ctx.clip(using: evenOdd ? .evenOdd : .winding)
    draw()
    ctx.restoreGState()
}
func ring(_ h: Half, _ e: CGVector = .zero) -> CGPath {
    let p = CGMutablePath(); p.addPath(h.outer(e)); p.addPath(h.inner(e)); return p
}

func shadows(_ ctx: CGContext) {
    // only what falls outside the pieces: the glass itself stays clear
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    for h in halves {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: -8, height: -22), blur: 30, color: rgb(18, 10, 80, 0.8))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.addPath(h.side()); ctx.clip()
        ctx.addPath(h.outer()); ctx.setFillColor(rgb(0, 0, 0, 1)); ctx.fillPath()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
    for h in halves {
        within(ctx, h, h.outer()) {
            ctx.setBlendMode(.clear)
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
    }
    ctx.endTransparencyLayer()
}

/// The thickness of the glass: the same outline a little down and left, darker.
func walls(_ ctx: CGContext) {
    let depth = CGVector(dx: -3.5, dy: 9)
    for h in halves {
        within(ctx, h, ring(h, depth), evenOdd: true, shift: depth) {
            linear(ctx, [rgb(186, 200, 246, 0.62), rgb(150, 136, 208, 0.6)], [0, 1], CGPoint(x: 200, y: 260), CGPoint(x: 840, y: 800))
        }
    }
}

func panes(_ ctx: CGContext, flat: Bool) {
    for h in halves {
        within(ctx, h, h.inner()) {
            linear(ctx, [rgb(236, 240, 255, 0.50), rgb(150, 190, 250, 0.30), rgb(170, 150, 235, 0.30), rgb(236, 170, 215, 0.46)],
                   [0, 0.42, 0.68, 1], CGPoint(x: 250, y: 310), CGPoint(x: 800, y: 730))
            if flat { return }
            // a cyan bloom where the two panes meet, a pink one low on the right
            radial(ctx, [rgb(120, 225, 250, 0.42), rgb(120, 225, 250, 0)], [0, 1], CGPoint(x: 505, y: 520), 150)
            radial(ctx, [rgb(250, 175, 205, 0.34), rgb(250, 175, 205, 0)], [0, 1], CGPoint(x: 720, y: 640), 190)
            radial(ctx, [rgb(255, 250, 240, 0.46), rgb(255, 250, 240, 0)], [0, 1], CGPoint(x: 300, y: 390), 210)
            // a soft sheen band running with the cut
            ctx.saveGState()
            let band = CGMutablePath()
            let o = CGPoint(x: centre.x - across.dx * 120, y: centre.y - across.dy * 120)
            band.move(to: CGPoint(x: o.x + along.dx * 500, y: o.y + along.dy * 500))
            band.addLine(to: CGPoint(x: o.x - along.dx * 500, y: o.y - along.dy * 500))
            band.addLine(to: CGPoint(x: o.x - along.dx * 500 + across.dx * 70, y: o.y - along.dy * 500 + across.dy * 70))
            band.addLine(to: CGPoint(x: o.x + along.dx * 500 + across.dx * 70, y: o.y + along.dy * 500 + across.dy * 70))
            ctx.addPath(band); ctx.clip()
            linear(ctx, [rgb(255, 255, 255, 0), rgb(255, 255, 255, 0.10), rgb(255, 255, 255, 0)], [0, 0.5, 1],
                   o, CGPoint(x: o.x + across.dx * 70, y: o.y + across.dy * 70))
            ctx.restoreGState()
            // the step where the pane sits in the frame
            ctx.saveGState()
            ctx.addPath(h.rounded(inset: bar + 9, radius: innerR - 5))
            ctx.setLineWidth(2.5); ctx.replacePathWithStrokedPath(); ctx.clip()
            linear(ctx, [rgb(255, 255, 255, 0.55), rgb(255, 255, 255, 0.16)], [0, 1], CGPoint(x: 300, y: 300), CGPoint(x: 760, y: 740))
            ctx.restoreGState()
        }
    }
}

func frames(_ ctx: CGContext, flat: Bool) {
    for h in halves {
        within(ctx, h, ring(h), evenOdd: true) {
            linear(ctx, [rgb(250, 251, 255, 0.86), rgb(222, 230, 250, 0.74), rgb(200, 202, 240, 0.68), rgb(214, 196, 232, 0.74)],
                   [0, 0.4, 0.75, 1], CGPoint(x: 200, y: 280), CGPoint(x: 840, y: 780))
            if flat { return }
            // frosted body: a touch of the backdrop's blue low on the left, lilac on the right
            radial(ctx, [rgb(150, 190, 245, 0.30), rgb(150, 190, 245, 0)], [0, 1], CGPoint(x: 800, y: 480), 170)
            radial(ctx, [rgb(255, 255, 255, 0.5), rgb(255, 255, 255, 0)], [0, 1], CGPoint(x: 230, y: 400), 180)
        }
        if flat { continue }
        // bright rims: outer edge, and the inner edge against the pane
        for (path, width, top, low) in [(h.outer(), 6.0, 0.92, 0.40), (h.inner(), 5.0, 0.85, 0.55)] {
            within(ctx, h, ring(h), evenOdd: true) {
                ctx.addPath(path); ctx.setLineWidth(width); ctx.replacePathWithStrokedPath(); ctx.clip()
                linear(ctx, [rgb(255, 255, 255, top), rgb(235, 240, 255, low)], [0, 1], CGPoint(x: 260, y: 260), CGPoint(x: 780, y: 780))
                // warm and cyan glints riding the rims
                radial(ctx, [rgb(255, 214, 140, 0.95), rgb(255, 214, 140, 0)], [0, 1], CGPoint(x: 330, y: 332), 120)
                radial(ctx, [rgb(255, 214, 140, 0.8), rgb(255, 214, 140, 0)], [0, 1], CGPoint(x: 690, y: 735), 120)
                radial(ctx, [rgb(120, 230, 255, 0.85), rgb(120, 230, 255, 0)], [0, 1], CGPoint(x: 560, y: 310), 90)
                radial(ctx, [rgb(120, 230, 255, 0.7), rgb(120, 230, 255, 0)], [0, 1], CGPoint(x: 800, y: 560), 110)
            }
        }
        // the cut face: a hairline of light down each side of the gap, hottest at the middle
        let (a, b) = h.cut
        ctx.saveGState()
        ctx.addPath(h.outer()); ctx.clip()
        let line = CGMutablePath(); line.move(to: a); line.addLine(to: b)
        ctx.addPath(line); ctx.setLineWidth(7); ctx.replacePathWithStrokedPath(); ctx.clip()
        linear(ctx, [rgb(225, 240, 255, 0.55), rgb(140, 225, 255, 0.95), rgb(225, 240, 255, 0.55)], [0, 0.5, 1],
               CGPoint(x: 640, y: 250), CGPoint(x: 380, y: 780))
        radial(ctx, [rgb(255, 244, 220, 1), rgb(255, 214, 150, 0.9), rgb(255, 214, 150, 0)], [0, 0.35, 1], CGPoint(x: 512, y: 512), 120)
        ctx.restoreGState()
        // and the bloom that flare throws onto the glass beside it
        within(ctx, h, h.outer()) {
            ctx.setBlendMode(.plusLighter)
            let o = CGPoint(x: 512 + across.dx * gap / 2 * h.sign, y: 512 + across.dy * gap / 2 * h.sign)
            radial(ctx, [rgb(200, 235, 255, 0.20), rgb(200, 235, 255, 0)], [0, 1], o, 90)
        }
    }
}

// MARK: output

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

// 1. the flat picture
do {
    let ctx = makeCtx()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(30, 20, 110, 0.38))
    ctx.addPath(bodyPath); ctx.setFillColor(rgb(50, 60, 180)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(bodyPath); ctx.clip()
    backdrop(ctx, in: body)
    shadows(ctx); walls(ctx); panes(ctx, flat: false); frames(ctx, flat: false)
    ctx.restoreGState()
    // a rim of light round the body, strongest along the top
    ctx.saveGState()
    ctx.addPath(bodyPath); ctx.clip()
    ctx.addPath(bodyPath); ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
    linear(ctx, [rgb(170, 200, 255, 0.50), rgb(150, 150, 240, 0.22), rgb(150, 120, 220, 0.30)], [0, 0.35, 1],
           CGPoint(x: 0, y: body.minY), CGPoint(x: 0, y: body.maxY))
    ctx.setBlendMode(.plusLighter)
    radial(ctx, [rgb(255, 235, 220, 0.45), rgb(255, 235, 220, 0)], [0, 1], CGPoint(x: 512, y: body.minY), 220)
    ctx.restoreGState()
    write(ctx, out.appendingPathComponent("AppIcon.png"))
}

// 2. layers for the Icon Composer document: flat shapes, the system adds the glass
do {
    let doc = out.appendingPathComponent("AppIcon.icon"), assets = doc.appendingPathComponent("Assets")
    try? FileManager.default.removeItem(at: doc)
    try! FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
    var ctx = grown(); backdrop(ctx, in: body); write(ctx, assets.appendingPathComponent("backdrop.png"))
    // the document's canvas is the icon's body, so the art grows from the 824 pt grid to fill it
    func grown() -> CGContext {
        let c = makeCtx(), k = CGFloat(side) / body.width
        c.translateBy(x: centre.x, y: centre.y); c.scaleBy(x: k, y: k); c.translateBy(x: -centre.x, y: -centre.y)
        return c
    }
    ctx = grown(); panes(ctx, flat: true); write(ctx, assets.appendingPathComponent("pane.png"))
    ctx = grown(); frames(ctx, flat: true); write(ctx, assets.appendingPathComponent("frame.png"))
    let json = """
    {
      "fill-specializations" : [
        { "value" : { "linear-gradient" : [ "srgb:0.15000,0.44000,0.84000,1.00000", "srgb:0.30000,0.10000,0.56000,1.00000" ] } }
      ],
      "groups" : [
        {
          "layers" : [ { "glass" : true, "image-name" : "frame.png", "name" : "frame" } ],
          "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
          "translucency" : { "enabled" : true, "value" : 0.25 }
        },
        {
          "layers" : [ { "glass" : true, "image-name" : "pane.png", "name" : "pane" } ],
          "shadow" : { "kind" : "none", "opacity" : 0.5 },
          "translucency" : { "enabled" : true, "value" : 0.5 }
        },
        {
          "layers" : [ { "glass" : false, "image-name" : "backdrop.png", "name" : "backdrop" } ],
          "shadow" : { "kind" : "none", "opacity" : 0.5 },
          "translucency" : { "enabled" : false, "value" : 0.5 }
        }
      ],
      "supported-platforms" : { "squares" : [ "macOS" ] }
    }
    """
    try! json.write(to: doc.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
}
