import SwiftUI

// SLAYER ORIGINS görsel dili:
// keşif/hikâye = DOOM 3 korku terminali (kehribar + fosfor yeşili, karanlık, tarama çizgileri)
// çatışma      = DOOM Eternal kızıl HUD (kızıl-turuncu, daha sert ışıma)

struct OriginsTheme {
    var combat: Bool

    static let background = Color(red: 0.070, green: 0.076, blue: 0.090)
    static let panel = Color(red: 0.115, green: 0.124, blue: 0.145)
    static let panelHigh = Color(red: 0.155, green: 0.165, blue: 0.190)
    static let text = Color(red: 0.97, green: 0.96, blue: 0.94)
    static let dim = Color(red: 0.70, green: 0.71, blue: 0.74)
    static let amber = Color(red: 1.00, green: 0.71, blue: 0.28)
    static let phosphor = Color(red: 0.35, green: 1.00, blue: 0.72)
    static let blood = Color(red: 1.00, green: 0.24, blue: 0.18)
    static let ember = Color(red: 1.00, green: 0.56, blue: 0.16)
    static let gold = Color(red: 1.00, green: 0.84, blue: 0.32)

    var accent: Color { combat ? Self.blood : Self.amber }
    var accent2: Color { combat ? Self.ember : Self.phosphor }

    static func speakerColor(_ name: String) -> Color {
        let n = name.uppercased()
        if n.contains("ELARA") { return Color(red: 0.98, green: 0.50, blue: 0.66) }
        if n.contains("VEGA") { return Color(red: 0.45, green: 0.85, blue: 1.00) }
        if n.contains("RED QUEEN") || n.contains("KIZIL") { return Color(red: 1.00, green: 0.32, blue: 0.30) }
        if n.contains("SLAYER") { return Color(red: 0.52, green: 0.92, blue: 0.40) }
        return phosphor
    }

    static func riskColor(_ risk: String) -> Color {
        switch risk.uppercased() {
        case "YOK", "DÜŞÜK": return phosphor
        case "ORTA": return gold
        case "YÜKSEK": return ember
        default: return blood
        }
    }
}

/// Paneli köşe parantezleri olan bir HUD çerçevesine alır.
struct HUDFrame: ViewModifier {
    var accent: Color
    var fill: Color = OriginsTheme.panel
    var corner: CGFloat = 10
    func body(content: Content) -> some View {
        content
            .background(LinearGradient(colors: [fill.opacity(0.98), fill.opacity(0.88)], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: corner))
            .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(accent.opacity(0.28), lineWidth: 1))
            .overlay(CornerBrackets().stroke(accent.opacity(0.9), lineWidth: 1.5).padding(1))
    }
}

struct CornerBrackets: Shape {
    var length: CGFloat = 12
    func path(in r: CGRect) -> Path {
        var p = Path()
        let l = min(length, r.width / 4, r.height / 4)
        p.move(to: CGPoint(x: r.minX, y: r.minY + l)); p.addLine(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + l, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - l, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + l))
        p.move(to: CGPoint(x: r.maxX, y: r.maxY - l)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX - l, y: r.maxY))
        p.move(to: CGPoint(x: r.minX + l, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - l))
        return p
    }
}

extension View {
    func hudFrame(_ accent: Color, fill: Color = OriginsTheme.panel) -> some View { modifier(HUDFrame(accent: accent, fill: fill)) }
}

/// CRT tarama çizgileri + kenar kararması (dokunuşları engellemez).
struct ScreenAtmosphere: View {
    var combat: Bool
    var body: some View {
        ZStack {
            // Hafif renkli ışık: keşifte sıcak kehribar, çatışmada kızıl.
            RadialGradient(colors: [(combat ? OriginsTheme.blood : OriginsTheme.amber).opacity(0.10), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 900)
            RadialGradient(colors: [(combat ? OriginsTheme.ember : OriginsTheme.phosphor).opacity(0.06), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 900)
            if combat {
                LinearGradient(colors: [OriginsTheme.blood.opacity(0.14), .clear], startPoint: .top, endPoint: .center)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Terminal tarzı küçük düğme.
struct TerminalButtonStyle: ButtonStyle {
    var accent: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 14).padding(.vertical, 9)
            .foregroundStyle(accent)
            .background(accent.opacity(configuration.isPressed ? 0.30 : 0.14), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(accent.opacity(0.5), lineWidth: 1))
    }
}

/// Büyük ana eylem düğmesi (EXECUTE).
struct PrimeButtonStyle: ButtonStyle {
    var theme: OriginsTheme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 18, weight: .heavy))
            .tracking(1.5)
            .foregroundStyle(.black)
            .padding(.vertical, 15).frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [theme.accent, theme.accent2], startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: theme.accent.opacity(configuration.isPressed ? 0.2 : 0.55), radius: 14)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
    }
}

/// Başlık etiketi: küçük, aralıklı, büyük harf.
struct HUDLabel: View {
    var text: String
    var color: Color
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.system(size: 11, weight: .bold)) }
            Text(text).font(.system(size: 12, weight: .bold)).tracking(1.2)
        }
        .foregroundStyle(color)
        .textCase(.uppercase)
    }
}

/// Yanıp sönen terminal imleci.
struct BlinkingCursor: View {
    var color: Color
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { ctx in
            let on = Int(ctx.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
            Text("▌").font(.system(size: 13, design: .monospaced)).foregroundStyle(color.opacity(on ? 1 : 0.1))
        }
    }
}

/// Çatışmada nabız gibi atan kızıl nokta.
struct PulseDot: View {
    var color: Color
    @State private var on = false
    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9)
            .shadow(color: color, radius: on ? 8 : 2)
            .opacity(on ? 1 : 0.45)
            .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { on = true } }
    }
}
