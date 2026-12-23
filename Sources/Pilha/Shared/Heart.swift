import SwiftUI

/// Cores do design "Coração do dia" (design/layouts.html).
struct Palette {
    let dark: Bool
    init(_ scheme: ColorScheme) { dark = scheme == .dark }

    private func c(_ d: UInt32, _ l: UInt32) -> Color {
        let v = dark ? d : l
        return Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
    var text: Color { c(0xF1F6F4, 0x12211F) }
    var soft: Color { c(0xA9BBB8, 0x51635F) }
    var steps: Color { c(0x8ED534, 0x4F9A0B) }
    var minutes: Color { c(0x38BDF2, 0x0A84C6) }
    var kcal: Color { c(0xCF7BF2, 0xA23FD0) }
    var sleep: Color { c(0x97A3FF, 0x5561D8) }
    var money: Color { c(0x3FD0B0, 0x0B8A73) }
    var warn: Color { c(0xF5B13D, 0xA86200) }
    var bad: Color { c(0xFF6B61, 0xCF322A) }
    var track: Double { dark ? 0.2 : 0.17 }
    var line: Color { text.opacity(0.14) }
    var background: LinearGradient {
        LinearGradient(colors: [c(0x1A2D2F, 0xFDFEFE), c(0x112022, 0xEFF5F3)], startPoint: .top, endPoint: .bottom)
    }
}

/// Coração contínuo a partir do vão de cima, no sentido do relógio, para `trim` encher como um anel.
/// Os anéis de dentro mudam o raio, não a escala: assim o vão entre eles é igual em toda a volta.
struct HeartRing: Shape {
    /// Distância da borda até o centro do traço, numa caixa de 100.
    var inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 100
        let ox = rect.midX - 50 * k, oy = rect.midY - 50 * k
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: ox + x * k, y: oy + y * k) }
        let a: CGFloat = 11.5, b: CGFloat = 42.25, t: CGFloat = 67
        let R = 38.5 - inset, r = 29.25 - inset
        let side = atan2(t - b, -a) - acos((R - r) / hypot(a, t - b))
        let up = atan2(-sqrt(R * R - a * a), -a)
        var p = Path()
        p.addArc(center: pt(50 + a, b), radius: R * k, startAngle: .radians(up), endAngle: .radians(side), clockwise: false)
        p.addArc(center: pt(50, t), radius: r * k, startAngle: .radians(side), endAngle: .radians(.pi - side), clockwise: false)
        p.addArc(center: pt(50 - a, b), radius: R * k, startAngle: .radians(.pi - side), endAngle: .radians(.pi - up), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Três anéis: passos, minutos e calorias. Sem dado do dia, vira um contorno pontilhado.
struct Heart: View {
    let day: Health.Activity?
    let width: CGFloat
    var small = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette(scheme)
        let line: CGFloat = small ? 7.5 : 8.5, gap: CGFloat = small ? 3 : 2
        ZStack {
            if day == nil, small {
                HeartRing(inset: 4).stroke(p.soft.opacity(0.6), style: .init(lineWidth: 1.1, lineCap: .round, dash: [0.1, 2.7]))
            } else {
                let rings = [(day?.steps, p.steps), (day?.minutes, p.minutes), (day?.kcal, p.kcal)]
                ForEach(0..<3, id: \.self) { i in
                    let shape = HeartRing(inset: line / 2 + CGFloat(i) * (line + gap))
                    let f = Self.fraction(rings[i].0)
                    let style = StrokeStyle(lineWidth: line * width / 100, lineCap: .round, lineJoin: .round)
                    shape.stroke(rings[i].1.opacity(p.track), style: style)
                    if f > 0 { shape.trim(from: 0, to: f).stroke(rings[i].1, style: style) }
                }
                if Self.fraction(day?.steps) >= 1 {
                    // Meta de passos batida: um sinal que não depende de cor.
                    HeartRing(inset: 25.25).fill(p.steps)
                        .scaleEffect(0.46, anchor: .init(x: 0.5, y: 0.53)).offset(y: -0.02 * width)
                }
            }
        }
        .frame(width: width, height: width)
        .padding(.vertical, -0.0375 * width)
        .accessibilityHidden(true)
    }

    static func fraction(_ v: [Int]?) -> Double {
        guard let v, v.count == 2, v[1] > 0 else { return 0 }
        return min(1, Double(v[0]) / Double(v[1]))
    }
}
