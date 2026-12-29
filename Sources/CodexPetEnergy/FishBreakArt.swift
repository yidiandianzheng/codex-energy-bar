import AppKit

/// 以 1000 点为舞台高度。直接绘制关节和轮廓，复用动画预览的造型，不录屏。
@MainActor
struct FishBreakArt {
  var danceStyle: BreakDance = .sway
  typealias F = CGFloat
  let pi = F.pi
  private func sat(_ a: F) -> F { min(1, max(0, a)) }
  private func mix(_ a: F, _ b: F, _ x: F) -> F { a + (b - a) * x }
  private func smooth(_ a: F, _ b: F, _ x: F) -> F {
    let u = sat((x - a) / (b - a))
    return u * u * (3 - 2 * u)
  }
  private typealias P = NSPoint
  let dark = 0x21120b, cream = 0xfff8e9
  private func local(_ x: F, _ y: F, _ rot: F = 0, _ sx: F = 1, _ sy: F = 1, _ f: () -> Void) {
    let c = NSGraphicsContext.current!.cgContext
    c.saveGState()
    c.translateBy(x: x, y: y)
    c.rotate(by: rot)
    c.scaleBy(x: sx, y: sy)
    f()
    c.restoreGState()
  }
  private func path(_ v: [F]) -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: P(x: v[0], y: v[1]))
    var i = 2
    while i + 5 < v.count {
      p.curve(
        to: P(x: v[i + 4], y: v[i + 5]), controlPoint1: P(x: v[i], y: v[i + 1]),
        controlPoint2: P(x: v[i + 2], y: v[i + 3]))
      i += 6
    }
    p.lineJoinStyle = .round
    p.lineCapStyle = .round
    return p
  }
  private func stroke(_ p: NSBezierPath, _ w: F = 2.2, _ c: Int = 0x21120b) {
    p.lineWidth = w
    color(c).setStroke()
    p.stroke()
  }
  private func fill(_ p: NSBezierPath, _ c: Int, _ w: F = 2.2) {
    color(c).setFill()
    p.fill()
    if w > 0 { stroke(p, w) }
  }
  private func grad(_ p: NSBezierPath, _ colors: [Int], _ angle: F = 90, _ w: F = 2.2) {
    NSGradient(colors: colors.map { color($0) })!.draw(in: p, angle: angle)
    if w > 0 { stroke(p, w) }
  }
  private func color(_ i: Int, _ alpha: F = 1) -> NSColor {
    NSColor(
      srgbRed: F(i >> 16) / 255, green: F((i >> 8) & 255) / 255, blue: F(i & 255) / 255,
      alpha: alpha)
  }
  /// 时轴单位为秒，依次探头、入场、主动作、挥鳍和返回。
  private func fish(_ t: F, _ x: F, _ y: F, _ factor: F, _ opacity: F) {
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.saveGState()
    ctx.setAlpha(opacity)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    let intro = 1 - smooth(1.98, 2.58, t)
    let entry = sin(pi * sat((t - 2.05) / 1.25))
    let exit = sin(pi * sat((t - 12.12) / 1.23))
    let fly = entry + exit
    // 髋部先移，尾鳍和围裙稍后跟随。落地靠膝盖缓冲，支撑脚不随身体漂移。
    let dance = smooth(3.5, 4.45, t) * (1 - smooth(8.85, 9.94, t))
    let beat = (t - 3.72) * pi * 2 / (danceStyle == .sway ? 2.18 : 2.75)
    let stretch = danceStyle == .stretch ? smooth(3.9,5.5,t)*(1-smooth(7.82,9.62,t)) : 0
    let groove = sin(beat) * dance
    func pulse(_ a:F, _ b:F, _ c:F) -> F { smooth(a,b,t)*(1-smooth(b,c,t)) }
    func jump(_ start:F, _ length:F) -> F {
      let u = sat((t-start)/length)
      return 4*u*(1-u)
    }
    let hopping = danceStyle == .hop
    let lift = hopping ? jump(4.95,0.8) + 0.68*jump(6.74,0.72) : 0
    let crouch = hopping ? pulse(4.26,4.76,4.97) + pulse(6.12,6.56,6.76) : 0
    let land = pulse(3.07,3.34,3.82) + (hopping ? pulse(5.72,5.91,6.26) + pulse(7.42,7.61,8.12) : 0)
    let wave = smooth(10.02, 10.44, t) * (1 - smooth(11.56, 12.04, t))
    let pump = groove*groove
    let sway = (danceStyle == .sway ? 10 : 4) * groove
    let lean = 0.009*sway - 0.13*intro + 0.08*wave - 0.07*lift
    let turn = 0.32 * sin(beat+0.3)*dance - 0.31*intro + 0.28*exit
    let roll = -0.095*entry+0.09*exit
    let height = -23*lift
    let bob = 1.4*sin(2.5*t) - 2.4*pump - 6*stretch + 7*crouch + 5*land
    let spring = lift + 0.5*stretch
    let kick:F = danceStyle == .sway ? 0.38 : 0
    let finColor = 0xc1c3bc
    let wink = [1.33, 3.38, 4.61, 6.56, 8.54, 10.35, 11.58, 12.24].map { abs(t - $0) }.min()!
    let eye = 0.045 + 0.955 * smooth(0.015, 0.115, wink)
    let flopTail = 0.14*sin(beat-0.6)*dance - 0.16*land
    local(x, y, 0, 2.713 * factor, -2.713 * factor) {
      local(0, height, roll, 1, 1) {
        local(-106, -187) {
          for s: F in [-1, 1] {
            let up = danceStyle == .sway ? pow(max(0, -s * groove), 2) : 0
            let fx = 106 + s * (25 + up * (13 + 16 * kick) + fly * 8 + lift * 10)
            let fy =
              284 - up * (19 + 14 * kick) - fly * (12 + 8 * s) - lift * (6 + 3 * s)
              * (1 + s * sin(t * 8))
            let leg = path([
              106 + s * 24 + sway, 254 + bob, 106 + s * 24 + sway, 274 + bob, fx, fy - 5, fx, fy,
            ])
            stroke(leg, 2.85)
            local(fx, fy, -s * (0.54 * up + 0.3 * fly + 0.25 * spring), s, 1) {
              stroke(path([-7, 1, -4, 0, -2, 0, 0, 0, 2, 0, 8, 2, 12, 3]), 2.78)
              stroke(path([0, 0, 2, 1, 4, 3, 7, 5]), 2.61)
            }
          }
          local(106 + sway, 189 + bob, lean, 1 + 0.03 * land, 1 - 0.035 * land) {
            local(-106, -189) {
              local(158, 246, 0.25 * dance * sin(beat - 0.64) + flopTail - 0.41 * spring) {
                let tail = path([
                  -6, -4, 9, -7, 29, -11, 32, -3, 36, 5, 23, 23, 15, 25, 8, 26, 1, 19, -6, -4,
                ])
                grad(tail, [0xa2a59e, 0xbfc2bc, 0xb5bab6], 0, 2.05)
                stroke(path([4, 1, 10, 1, 16, 3, 23, 5]), 0.86, 0x92978d)
                stroke(path([3, 4, 9, 8, 11, 11, 15, 16]), 0.8, 0x93988e)
              }
              local(132, 109, 0.108 * dance * sin(beat - 0.64) + 0.13 * fly) {
                let top = path([-18, -8, -2, -32, 36, -26, 26, 11, 20, 22, 0, 3, -18, -8])
                grad(top, [0xbfc2bc, 0xacb0ad], 95, 2)
                stroke(path([-1, -8, 7, -12, 15, -14, 20, -14]), 0.82, 0xa4a89f)
              }
              let body = path([
                35, 164, 35, 125, 65, 93, 104, 93, 148, 93, 180, 130, 178, 170, 184, 205, 180, 232,
                166, 248, 153, 263, 132, 271, 106, 271, 76, 271, 51, 260, 42, 244, 31, 226, 30, 193,
                35, 164,
              ])
              grad(body, [0xc1c4be, 0xb5bab6, 0xaeafa8], 69, 0)
              ctx.saveGState()
              body.addClip()
              local(13 * turn, 0) {
                let belly = path([
                  38, 212, 39, 172, 72, 154, 96, 147, 108, 143, 116, 149, 127, 153, 156, 161, 178,
                  198, 167, 247, 160, 278, 108, 281, 65, 268, 38, 256, 35, 239, 38, 212,
                ])
                grad(belly, [0xfff8e9, 0xffeed7], 83, 0)
              }
              ctx.restoreGState()
              stroke(body, 2.15)
              let faceX = 105 + 30 * turn
              let faceY = 140 + 1.1 * cos(beat * 2) * dance + 2.4 * intro
              local(faceX, faceY, turn * 0.045) {
                for s: F in [-1, 1] {
                  local(s * 32.1, 0, 0.012 * s, s * (1 - 0.126 * s * turn), 1) {
                    let e = path([
                      -15.1, 0, -6, -0.1, 3, 0, 15.1, 0, 14, 16 * eye, -13, 16.9 * eye, -15.1, 0,
                    ])
                    fill(e, 0xfffcf3, 1.91)
                    if eye > 0.15 {
                      ctx.saveGState()
                      e.addClip()
                      let look = 2.49 * sin(beat + 0.64) * dance - 1.9 * intro + 2 * exit
                      dot(s * look, 2.58 * eye, 11.36, 9.3 * eye, 0x2c1c0e)
                      ctx.restoreGState()
                    }
                  }
                }
                stroke(path([-10.6, 15.7, -7, 14.6, 4.8, 14.68, 10.2, 15.6]), 2.25)
              }
              let delta = turn * 10
              for s: F in [-1, 1] {
                local(106, 0, 0, s, 1) {
                  let shoulder = path([
                    71, 162, 61, 169, 50, 182, 44 + s * delta, 197, 45 + s * delta, 201,
                    51 + s * delta, 201, 54 + s * delta, 198, 59, 185, 67, 179, 72, 174, 72, 170,
                    72, 165, 71, 162,
                  ])
                  fill(shoulder, 0xb44d31, 1.66)
                  fill(
                    path([
                      53, 220, 61, 218, 69, 214, 73, 213, 74, 216, 74, 220, 72, 222, 66, 226, 58,
                      229, 53, 229, 53, 227, 53, 223, 53, 220,
                    ]), 0xad472d, 1.62)
                }
              }
              local(delta, 0, 0, 1, 1) {
                let pocketSlide = 2.25 * sin(beat - 0.73) * dance
                let apron = path([
                  49, 194, 86, 197, 129, 197, 162, 194, 165, 211, 167, 230, 165 + pocketSlide, 250,
                  137 + pocketSlide, 262, 78 + pocketSlide, 262, 46 + pocketSlide, 250, 44, 229, 45,
                  211, 49, 194,
                ])
                grad(apron, [0x8a9076, 0x858b71, 0x777e64], 54, 2)
                local(pocketSlide, 0, 0.004 * groove) {
                  let pocket = path([
                    122, 217, 132, 218, 143, 218, 153, 217, 153, 225, 154, 233, 152, 236, 148, 244,
                    129, 245, 124, 238, 121, 234, 122, 225, 122, 217,
                  ])
                  fill(pocket, 0x7f866c, 1.7)
                  stroke(path([123, 221, 132, 222, 143, 222, 152, 221]), 0.66, 0x656a52)
                }
              }
              for s: F in [-1, 1] {
                var spread = 0.12 + dance*(0.64 + 0.58*s*sin(beat-0.27))
                if danceStyle == .stretch {
                  spread = 0.12 + stretch*(2.23 + 0.11*s*sin(beat)) + 0.22*dance
                } else if hopping {
                  spread = 0.12 + 0.38*dance + 1.39*lift + 0.38*land - 0.24*crouch
                }
                spread = mix(spread, 1.17 + 0.12*sin(t*7), fly)
                if s > 0 { spread = mix(spread, 1.98 + 0.25*sin(8.6*t), wave) }
                if s < 0 { spread += intro*0.54*smooth(0.9,1.45,t) }
                local(106 + s * 67, 183, -s * spread, s, 1) {
                  let fin = path([
                    4, -10, 16, 0, 24, 29, 17, 42, 10, 54, -6, 48, -12, 14, -13, 5, -3, -6, 4, -10,
                  ])
                  grad(fin, [finColor, 0xb4b9b5, 0xa6aba8], 70, 2.03)
                }
              }
            }
          }
        }
      }
    }
    ctx.endTransparencyLayer()
    ctx.restoreGState()
  }
  private func label(
    _ str: String, _ x: F, _ y: F, _ size: F, _ col: Int = 0xfff8e9, _ alpha: F = 1,
    _ weight: NSFont.Weight = .regular, _ center: Bool = true, _ mono: Bool = false
  ) {
    let f =
      mono
      ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
      : NSFont.systemFont(ofSize: size, weight: weight)
    let a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: color(col, alpha)]
    let s = (str as NSString).size(withAttributes: a)
    (str as NSString).draw(
      at: NSPoint(x: x - (center ? s.width / 2 : 0), y: y - s.height / 2), withAttributes: a)
  }
  private func rect(
    _ x: F, _ y: F, _ w: F, _ h: F, _ rad: F, _ c: Int, _ alpha: F = 1, _ edge: Bool = false
  ) {
    color(c, alpha).set()
    let path = NSBezierPath(
      roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: rad, yRadius: rad)
    if edge { path.stroke() } else { path.fill() }
  }
  private func dot(_ x: F, _ y: F, _ w: F, _ h: F, _ c: Int, _ alpha: F = 1) {
    color(c, alpha).setFill()
    NSBezierPath(ovalIn: NSRect(x: x - w / 2, y: y - h / 2, width: w, height: h)).fill()
  }
  private func glow(_ x: F, _ y: F, _ radius: F, _ rgb: Int, _ alpha: F) {
    let gr = NSGradient(starting: color(rgb, alpha), ending: color(rgb, 0))!
    gr.draw(
      fromCenter: NSPoint(x: x, y: y), radius: 0, toCenter: NSPoint(x: x, y: y), radius: radius,
      options: [])
  }
  private func star(_ x: F, _ y: F, _ d: F, _ rgb: Int, _ a: F) {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: x, y: y + d))
    for j in 1...4 {
      let f = F(j) * pi / 2
      p.curve(
        to: NSPoint(x: x + d * 0.77 * sin(f), y: y + d * cos(f)),
        controlPoint1: NSPoint(
          x: x + d * 0.135 * sin(f - pi / 2), y: y + d * 0.145 * cos(f - pi / 2)),
        controlPoint2: NSPoint(x: x + d * 0.135 * sin(f), y: y + d * 0.145 * cos(f)))
    }
    color(rgb, a).setFill()
    p.fill()
  }

  func draw(
    in bounds: CGRect, origin: CGPoint, time t: CGFloat, motion: CGFloat,
    caption: String, clock: String, tip: BreakTip, preview: Bool, characterOnly: Bool = false
  ) {
    let lines = danceStyle.lines, palette = danceStyle.palette
    let unit = min(bounds.height / 1000, bounds.width / 1000)
    guard unit > 0 else { return }
    let anchor = CGPoint(
      x: 800 + (origin.x - bounds.midX) / unit,
      y: min(830, max(128, 507 + (origin.y - bounds.midY) / unit)))
    let side: CGFloat = anchor.x > 800 ? 1 : -1
    let peekX = anchor.x - side * 96
    let jump = min(86, max(0, 700 - anchor.y))
    let show = smooth(0.34, 1.07, t) * (1 - smooth(13.24, 13.85, t))
    let start = sat((t - 2.05) / 1.25)
    let end = sat((t - 12.12) / 1.23)
    let arrival = smooth(0, 1, start) - smooth(0, 1, end)
    let arc = 4 * (start * (1 - start) + end * (1 - end))
    let scale = 0.222 + 0.778 * arrival
    let x = mix(mix(anchor.x, peekX, show), 800, arrival)
    let y = mix(anchor.y, 507, arrival) + jump * arc + 3 * sin(t * 4) * (1 - arrival)
    let dim = smooth(1.96, 3.6, t) * (1 - smooth(12.08, 13.55, t))
    let base = smooth(3.05, 3.58, t) * (1 - smooth(11.93, 12.35, t))
    let text = smooth(3.05, 3.37, t) * (1 - smooth(11.68, 12.14, t))

    rect(0, 0, bounds.width, bounds.height, 0, palette.0, 0.92 * dim)
    local(bounds.midX - 800 * unit, bounds.midY - 507 * unit, 0, unit, unit) {
      glow(800, 508, 539, palette.1, dim * 0.47)
      glow(800, 514, 449, palette.2, dim * 0.47)
      dot(800, 507, 598 * dim, 598 * dim, palette.2, dim * 0.84)
      dot(800, 507, 582 * dim, 582 * dim, palette.3, dim * 0.72)
      dot(800, 207, 481, 56, 0x061424, base * 0.16)
      for i in 1...21 {
        let u = F(i) / 21
        dot(800, 205, 420 * u, 44 * u, 0x03101c, base * 0.044)
      }
      for i in 0...2 {
        let u = (motion * 0.43 + F(i) / 3).truncatingRemainder(dividingBy: 1)
        let path = NSBezierPath(
          ovalIn: NSRect(
            x: 800 - 208 - 150 * u, y: 208 - 23 - 27 * u, width: 416 + 300 * u, height: 46 + 54 * u)
        )
        color(0x75f4d3, (1 - u) * 0.26 * base).setStroke()
        path.lineWidth = 1.7
        path.stroke()
      }
      for j in 0..<10 {
        let k = F(j)
        let s: F = j % 2 == 0 ? 1 : -1
        let u = (k * 0.381 + motion * 0.081).truncatingRemainder(dividingBy: 1)
        let px = 800 + s * (340 + 137 * (0.5 + 0.5 * sin(7.7 * k)) + 19 * sin(motion * 2 + k))
        let py = 247 + u * 513
        let a = base * sin(pi * u) * (0.75 + 0.19 * cos(motion * 5 + k))
        if j % 5 == 0 {
          label(
            j % 2 == 0 ? "♫" : "♪", px, py, 40 + 7 * cos(k), j % 2 == 0 ? 0xffcb79 : 0x8cebd6, a,
            .bold)
        } else if j % 3 == 0 {
          dot(px, py, 7, 7, 0x98ecdb, a)
        } else {
          star(px, py, 11 + 8 * sin(k * 6 + motion * 4), j % 3 == 2 ? 0xffce85 : 0xe4fff3, a)
        }
      }
      if show > 0 {
        for i in 1...8 {
          let q = F(i) / 8
          if arc > 0.07 {
            star(
              x + (end > 0 ? -1 : 1) * side * 187 * arc * q, y - 21 * q - 53 * q * q,
              12 * arc * (1 - q) + 3, 0xffd18b, arc * (1 - q))
          }
        }
      }
      if show > 0 {
        if danceStyle.bird {
          RestBird.draw(danceStyle,motion,x,y,scale,show)
        } else { fish(t, x, y, scale, show) }
      }

      let intro = smooth(0.86, 1.1, t) * (1 - smooth(1.93, 2.13, t))
      if intro > 0 {
        let cx = min(
          800 + bounds.width / (2 * unit) - 116,
          max(800 - bounds.width / (2 * unit) + 116, peekX - side * 68))
        rect(cx - 108, anchor.y + 78, 216, 49, 23, cream, intro)
        label(lines.0, cx, anchor.y + 103, 18, 0x122d39, intro, .medium)
      }
      if text > 0 && !characterOnly {
        let a = text * (1 - smooth(10.08, 10.39, t))
        let b = text * smooth(10.49, 10.79, t)
        // 预览只有 14 秒，提前展示提示。正式休息在停舞前切换，直至挥鳍退场。
        let start: CGFloat = preview ? 5.62 : 9.35
        let opening = a * (1 - smooth(start, start + 0.2, t))
        label(caption, 800, 937, 22, 0x9ce8d9, opening, .medium)
        label(lines.1, 800, 881, 45, cream, opening * (1 - smooth(3.89, 4.08, t)), .semibold)
        label(lines.2, 800, 881, 45, cream, opening * smooth(4.51, 4.79, t), .semibold)
        let tipAlpha = a * smooth(start + 0.2, start + 0.54, t)
        if tipAlpha > 0 {
          let source = tip.sources.first?.publisher ?? ""
          let badge = [tip.topic, tip.surprising ? "反常识" : "", source].filter { !$0.isEmpty }.joined(separator: "   ·   ")
          label(badge, 800, 957, 20, 0xb6f4e6, tipAlpha, .medium)
          label(tip.title, 800, 908, 40, cream, tipAlpha, .semibold)
          let font = NSFont.systemFont(ofSize: 26, weight: .medium)
          let length = (tip.detail as NSString).size(withAttributes: [.font: font]).width
          let size = 26 * min(1, 930 / max(1, length))
          label(tip.detail, 800, 858, size, cream, tipAlpha, .medium)
        }
        label("休息结束", 800, 937, 22, 0x9ce8d9, b, .medium)
        label(lines.3, 800, 881, 45, cream, b, .semibold)
        label(clock, 800, 129, 49, cream, text, .medium, true, true)
      }
    }
  }
}
