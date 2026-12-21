import Foundation

extension Movie {
    func draw() {
        moveDragged()
        // The same sprites, with the same contents, give the same picture.
        var key = Hasher()
        key.combine(palette); key.combine(background)
        for c in channels where c.visible && c.d.member != 0 {
            key.combine(c.d); key.combine(c.loopStep)
            if let m = member(.int(c.d.member)) { key.combine(ObjectIdentifier(m)); key.combine(m.version); key.combine(m.regX); key.combine(m.regY); if c.d.ink == 9, let k = cast[m.num + 1] { key.combine(k.regX); key.combine(k.regY) } }
        }
        let now = player.clock.now
        for c in channels where c.visible { if let v = c.video { _ = v.decoder.show(at: v.time(now)); key.combine(ObjectIdentifier(v)); key.combine(v.decoder.shown) } }
        let k = key.finalize()
        if k == drawn, revision == drawnRevision { return }
        defer { drawn = k; drawnRevision = revision }
        let everything = Rect(l: 0, t: 0, r: w, b: h), an = w
        buffer.withUnsafeMutableBufferPointer { b in
            b.update(repeating: background)
            for c in channels where c.visible && c.d.member != 0 {
                if let v = c.video { if cast[v.member]?.directToStage != true { show(v, c.d, b, an, everything) } }
                else { paint(c.d, c.loopStep, b, an, everything, 0, 0, 0) }
            }
            for c in channels where c.visible { if let v = c.video, cast[v.member]?.directToStage == true { show(v, c.d, b, an, everything) } }
        }
    }

    private func show(_ v: VideoState, _ d: SpriteData, _ b: UnsafeMutableBufferPointer<UInt8>, _ an: Int, _ clip: Rect) {
        guard let r = rectOf(d), r.w > 0, r.h > 0, let z = r.intersection(clip) else { return }
        let f = v.decoder.file, t = colors.translation(from: f.colors)
        for y in z.t..<z.b {
            let s = (y - r.t) * f.h / r.h * f.w
            for x in z.l..<z.r { b[y * an + x] = t[Int(v.decoder.px[s + (x - r.l) * f.w / r.w])] }
        }
    }

    private func paint(_ d: SpriteData, _ step: Int, _ b: UnsafeMutableBufferPointer<UInt8>, _ an: Int, _ clip: Rect, _ ox: Int, _ oy: Int, _ level: Int) {
        guard level < 4, let m = member(.int(d.member)), let r0 = rectOf(d) else { return }
        let r = r0.moved(ox, oy)
        guard let z = r.intersection(clip) else { return }
        switch m.kind {
        case .bitmap:
            if d.ink == 9, let k = cast[m.num + 1], k.kind == .bitmap, let q = k.pixmap, q.oneBit, let p = m.pixmap { masked(p, r, z, q, d.x + ox - k.regX, d.y + oy - k.regY, b, an) }
            else if let p = m.pixmap { blit(p, r, z, d.ink, UInt8(d.fg), UInt8(d.bg), b, an) }
        case .shape: shape(m, d, r, z, b, an)
        case .text, .button:
            if let p = rasterizedText(m, r.w, r.h, d) { blit(p, r, z, d.ink == 0 ? 0 : 36, 255, UInt8(d.bg), b, an, text: true) }
        case .filmLoop:
            guard let l = m.loop, !l.frames.isEmpty else { return }
            let loop = m.spec.u32(8) & 32 == 0
            let n = loop ? step % l.frames.count : min(step, l.frames.count - 1)
            for s in l.frames[n].sprites where s.member != 0 {
                paint(s, step, b, an, z, r.l - m.rect.l, r.t - m.rect.t, level + 1)
            }
        default: break
        }
    }

    /// "Mask" ink: the next cast member says which points are seen. Its registration point goes where that of the picture is.
    private func masked(_ p: Pixmap8, _ r: Rect, _ z: Rect, _ k: Pixmap8, _ kx: Int, _ ky: Int, _ b: UnsafeMutableBufferPointer<UInt8>, _ an: Int) {
        guard let z = z.intersection(Rect(l: kx, t: ky, r: kx + k.w, b: ky + k.h)) else { return }
        for y in z.t..<z.b {
            let s = (y - r.t) * p.h / r.h * p.w, q = (y - ky) * k.w - kx
            for x in z.l..<z.r where k.px[q + x] != 0 { b[y * an + x] = p.px[s + (x - r.l) * p.w / r.w] }
        }
    }

    private func blit(_ p: Pixmap8, _ r: Rect, _ z: Rect, _ ink: Int, _ fg: UInt8, _ bg: UInt8, _ b: UnsafeMutableBufferPointer<UInt8>, _ an: Int, text: Bool = false) {
        let matte = ink == 8 || ink == 9 ? p.matte : []
        let columns = (z.l..<z.r).map { ($0 - r.l) * p.w / r.w }
        // The sprite colors only tint 1-bit pictures: some color ones carry a stray foreground color.
        let color = p.oneBit || text
        p.px.withUnsafeBufferPointer { src in
            for y in z.t..<z.b {
                let fs = (y - r.t) * p.h / r.h * p.w, fd = y * an + z.l
                for (i, cx) in columns.enumerated() {
                    let q = fs + cx, raw = src[q]
                    if !matte.isEmpty && matte[q] == 0 { continue }
                    var v = raw
                    if color { if raw == 255 { v = fg } else if raw == 0 { v = bg } }
                    let o = fd + i
                    switch ink {
                    case 0, 8, 9: b[o] = v
                    case 36: if raw != (color ? 0 : bg) { b[o] = v }
                    case 1: if raw != 0 { b[o] = v }
                    case 2: b[o] ^= raw
                    case 3: b[o] &= ~raw
                    case 4: b[o] = ~v
                    case 5: if raw != 255 { b[o] = ~v }
                    case 6: b[o] ^= ~raw
                    case 7: b[o] &= raw
                    case 39: b[o] = darkest(v, b[o])
                    default: if raw != 0 { b[o] = v }
                    }
                }
            }
        }
    }

    /// "Darkest" ink: the darker of the two in each component.
    private func darkest(_ a: UInt8, _ b: UInt8) -> UInt8 {
        if a == b || a == 0 { return b }
        let x = colors.rgb[Int(a)], y = colors.rgb[Int(b)]
        return colors.nearest(Int(min(x.0, y.0)), Int(min(x.1, y.1)), Int(min(x.2, y.2)))
    }

    private func shape(_ m: CastMember, _ d: SpriteData, _ r: Rect, _ z: Rect, _ b: UnsafeMutableBufferPointer<UInt8>, _ an: Int) {
        let kind = m.spec.u16(0), filled = m.spec.u8(14) != 0, thickness = m.spec.u8(15) - 1, c = UInt8(d.fg)
        if kind == 4 {
            guard thickness > 0 else { return }
            let n = max(r.w, r.h, 1), up = m.spec.u8(16) == 6
            for i in 0...n {
                let x = r.l + i * max(0, r.w - 1) / n, dy = i * max(0, r.h - 1) / n, y = up ? r.b - 1 - dy : r.t + dy
                for a in 0..<thickness { for e in 0..<thickness where z.contains(x + a, y + e) { b[(y + e) * an + x + a] = c } }
            }
            return
        }
        guard filled || thickness > 0, !(d.ink == 36 && d.fg == d.bg) else { return }
        for y in z.t..<z.b { for x in z.l..<z.r {
            if kind == 3 {
                let q = { (g: Int) -> Bool in
                    let rx = Double(r.w) / 2 - Double(g), ry = Double(r.h) / 2 - Double(g)
                    guard rx > 0, ry > 0 else { return false }
                    let u = (Double(x - r.l) + 0.5 - Double(r.w) / 2) / rx, v = (Double(y - r.t) + 0.5 - Double(r.h) / 2) / ry
                    return u * u + v * v <= 1
                }
                if q(0) && (filled || !q(thickness)) { b[y * an + x] = c }
            } else if filled || x < r.l + thickness || x >= r.r - thickness || y < r.t + thickness || y >= r.b - thickness { b[y * an + x] = c }
        } }
    }

    /// Text without antialiasing, as palette indexes.
    private func rasterizedText(_ m: CastMember, _ w: Int, _ h: Int, _ d: SpriteData) -> Pixmap8? {
        let cacheKey = "\(m.num)/\(m.version)/\(w)x\(h)/\(ObjectIdentifier(colors))"
        if let x = player.textCache[cacheKey], x.0 === m { return x.1 }
        guard w > 0, h > 0, !m.text.isEmpty else { return nil }
        var size = 12, bold = false, italic = false, color = 255
        if let s = m.style {
            let o = s.u32(0) + s.u32(4)
            if s.u16(o) > 0 {
                size = max(6, s.u16(o + 14)); bold = s.u8(o + 12) & 1 != 0; italic = s.u8(o + 12) & 2 != 0
                let r = s.u8(o + 16), g = s.u8(o + 18), a = s.u8(o + 20)
                if r + g + a > 0 { color = Int(colors.nearest(r, g, a)) }
            }
        }
        if let c = m.textColor { color = c }
        guard let gray = rasterizeText(m.text, w, h, size: size, bold: bold, italic: italic, alignment: m.alignment ?? m.spec.i16(4)) else { return nil }
        let c = UInt8(color == 0 ? 0 : color)
        let pixmap = Pixmap8(w: w, h: h, px: gray, oneBit: true)
        for i in pixmap.px.indices { pixmap.px[i] = gray[i] > 127 ? 255 : 0 }
        let final = colorize(pixmap, c)
        if player.textCache.count > 200 { player.textCache.removeAll() }
        player.textCache[cacheKey] = (m, final)
        return final
    }
    /// Turns the 1-bit mask into an 8-bit pixmap with the color applied.
    private func colorize(_ m: Pixmap8, _ c: UInt8) -> Pixmap8 {
        // White (0) means transparent here, so white text becomes the lightest gray.
        Pixmap8(w: m.w, h: m.h, px: m.px.map { $0 == 255 ? (c == 0 ? 245 : c) : 0 }, oneBit: false)
    }
}
