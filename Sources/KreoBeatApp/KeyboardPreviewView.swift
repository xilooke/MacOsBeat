import KreoCore
import SwiftUI

struct KeyboardPreviewView: View {
    let frame: [LEDColor]
    let beatEnvelope: Double
    var layout: KeyboardLayout = KreoKeyMatrix.swarm75Layout

    var body: some View {
        GeometryReader { geo in
            let padding: CGFloat = 14
            let maxW = max(200, geo.size.width - padding * 2)
            let maxH = max(120, geo.size.height - padding * 2)
            let unit = min(
                maxW / CGFloat(layout.widthUnits),
                maxH / CGFloat(layout.rows)
            )
            let gap: CGFloat = max(2.0, unit * 0.11)
            let innerW = unit * CGFloat(layout.widthUnits)
            let totalH = unit * CGFloat(layout.rows)

            ZStack(alignment: .center) {
                // Clean matte warm-white keyboard chassis
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.985, green: 0.972, blue: 0.958),
                                Color(red: 0.952, green: 0.930, blue: 0.908)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                Color(red: 0.98, green: 0.62, blue: 0.34).opacity(0.28 + beatEnvelope * 0.32),
                                lineWidth: 1.4
                            )
                    )
                    .shadow(color: Color(red: 0.80, green: 0.48, blue: 0.24).opacity(0.10), radius: 14, y: 6)
                    .frame(width: innerW + padding * 2, height: totalH + padding * 2)

                ZStack(alignment: .topLeading) {
                    ForEach(layout.keys) { key in
                        let rgb = (key.ledIndex >= 0 && key.ledIndex < frame.count) ? frame[key.ledIndex] : .black
                        let ledColor = Color(
                            red: Double(rgb.r) / 255.0,
                            green: Double(rgb.g) / 255.0,
                            blue: Double(rgb.b) / 255.0
                        )
                        let w = max(6, CGFloat(key.width) * unit - gap)
                        let h = max(6, unit - gap)
                        let x = CGFloat(key.x) * unit + gap * 0.5
                        let y = CGFloat(key.y) * unit + gap * 0.5
                        let brightness = max(Double(rgb.r), max(Double(rgb.g), Double(rgb.b))) / 255.0

                        if key.isKnob {
                            ZStack {
                                Circle()
                                    .fill(ledColor.opacity(0.45 * brightness))
                                    .blur(radius: 4)
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white, Color(red: 0.92, green: 0.90, blue: 0.88)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .overlay(
                                        Circle()
                                            .strokeBorder(ledColor.opacity(0.85), lineWidth: 2.2)
                                    )
                                Text("VOL")
                                    .font(.system(size: max(6, unit * 0.22), weight: .bold, design: .rounded))
                                    .foregroundStyle(Color(red: 0.25, green: 0.20, blue: 0.17))
                            }
                            .frame(width: w, height: h)
                            .offset(x: x, y: y)
                        } else {
                            ZStack {
                                // Subtle warm under-cap glow
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(ledColor.opacity(0.42 * brightness))
                                    .blur(radius: 2.8)

                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color.white,
                                                Color(red: 0.975, green: 0.962, blue: 0.948)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(ledColor.opacity(0.30 * brightness))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .strokeBorder(
                                                ledColor.opacity(0.25 + brightness * 0.65),
                                                lineWidth: 1.0
                                            )
                                    )
                                    .shadow(color: Color.black.opacity(0.06), radius: 1, y: 1)

                                Text(key.label)
                                    .font(.system(size: max(7, min(11, unit * 0.27)), weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color(red: 0.22, green: 0.18, blue: 0.15))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)
                                    .padding(.horizontal, 2)
                            }
                            .frame(width: w, height: h)
                            .offset(x: x, y: y)
                        }
                    }
                }
                .frame(width: innerW, height: totalH, alignment: .topLeading)
                .padding(padding)
            }
            .frame(width: geo.size.width, height: totalH + padding * 2, alignment: .center)
        }
        .frame(height: 256)
    }
}
