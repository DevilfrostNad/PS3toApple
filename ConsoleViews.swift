import SwiftUI

let frost = Color(red: 0.59, green: 0.81, blue: 1)
let secondaryInk = Color.white.opacity(0.73)
let consoleBase = Color(red: 0.033, green: 0.055, blue: 0.095)

struct ConsolePress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct FocusEdge: ViewModifier {
    let active: Bool
    var radius: CGFloat
    func body(content: Content) -> some View {
        content.overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(active ? Color.white.opacity(0.96) : Color.white.opacity(0.15), lineWidth: active ? 2 : 1))
    }
}
extension View {
    func focusEdge(_ active: Bool = false, radius: CGFloat = 14) -> some View { modifier(FocusEdge(active: active, radius: radius)) }
}

struct IconAction: View {
    var symbol: String
    var name: String
    var active = false
    var perform: () -> Void
    var body: some View {
        Button(action: perform) {
            Image(systemName: symbol).font(.system(size: 19, weight: .medium))
                .frame(width: 42, height: 42)
                .foregroundStyle(active ? consoleBase : .white)
                .background(active ? Color.white : .white.opacity(0.10), in: Circle())
        }.help(name).accessibilityLabel(name)
    }
}

struct GameBackdrop: View {
    let image: NSImage?
    let home: Bool
    var body: some View {
        GeometryReader { geo in
            ZStack {
                consoleBase
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                } else {
                    RadialGradient(colors: [Color(red: 0.18, green: 0.32, blue: 0.55), consoleBase],
                                   center: .topTrailing, startRadius: 10, endRadius: geo.size.width)
                }
                LinearGradient(stops: [.init(color: .black.opacity(0.46), location: 0),
                                       .init(color: .clear, location: 0.24),
                                       .init(color: consoleBase.opacity(0.05), location: 0.40),
                                       .init(color: consoleBase.opacity(0.84), location: 0.77),
                                       .init(color: consoleBase, location: 1)], startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [consoleBase.opacity(0.68), .clear, .clear], startPoint: .leading, endPoint: .trailing)
                if !home { consoleBase.opacity(0.90) }
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct ActionRow: View {
    let symbol: String
    let title: String
    var detail = ""
    var active = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(frost).frame(width: 24)
                Text(title).font(.system(size: 15, weight: .medium))
                Spacer()
                if !detail.isEmpty { Text(detail).font(.system(size: 13)).foregroundStyle(secondaryInk).lineLimit(1) }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(secondaryInk)
            }.padding(.horizontal, 17).frame(height: 51)
                .background(.white.opacity(active ? 0.14 : 0.055), in: RoundedRectangle(cornerRadius: 12))
                .focusEdge(active, radius: 12)
        }
    }
}

struct ControlCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let active: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack { Image(systemName: icon).font(.system(size: 21, weight: .light)).foregroundStyle(frost)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.6)) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(secondaryInk).lineLimit(1)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(15)
                .background(LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.045)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 14))
                .focusEdge(active)
        }
    }
}

struct CoverTile: View {
    let game: Game
    let selected: Bool
    let active: Bool
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.20, green: 0.39, blue: 0.62), consoleBase], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let cover = game.artwork(background: false) {
                Image(nsImage: cover).resizable().scaledToFill().accessibilityHidden(true)
            } else { Image(systemName: "opticaldisc").font(.largeTitle).foregroundStyle(frost) }
            if game.isDemo {
                VStack { Spacer(); Text("BASIC\nWATER").italic().font(.system(size: selected ? 13 : 10, weight: .black))
                    .tracking(0.6).lineSpacing(-4).multilineTextAlignment(.center).shadow(radius: 3) }.padding(.bottom, 6)
            }
        }.frame(width: selected ? 84 : 65, height: selected ? 84 : 65).clipped()
            .clipShape(RoundedRectangle(cornerRadius: 11)).padding(3)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? (active ? .white : frost) : .clear, lineWidth: 2))
    }
}

struct StickScope: View {
    let title: String
    let x: Float, y: Float
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(.black.opacity(0.40))
                Circle().strokeBorder(.white.opacity(0.18))
                Rectangle().fill(.white.opacity(0.10)).frame(width: 1)
                Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
                Circle().fill(frost).frame(width: 11, height: 11).offset(x: CGFloat(x)*22, y: -CGFloat(y)*22)
            }.frame(width: 58, height: 58).clipShape(Circle())
            Text(title).font(.caption2).foregroundStyle(secondaryInk)
        }
    }
}

struct PadPanel: View {
    @ObservedObject var pads: Pads
    let language: InterfaceLanguage
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack { Image(systemName: "gamecontroller.fill").foregroundStyle(frost)
                Text(pads.name(in: language)).font(.headline); Spacer()
                Circle().fill(pads.devices.isEmpty ? .gray : .green).frame(width: 7, height: 7) }
            Divider()
            HStack(spacing: 15) {
                StickScope(title: language.text("Левый стик"), x: pads.state.lx, y: pads.state.ly)
                StickScope(title: language.text("Правый стик"), x: pads.state.rx, y: pads.state.ry)
                Spacer()
                VStack { key("△"); HStack(spacing: 15) { key("□"); key("○") }; key("×") }.font(.headline)
            }
            HStack { trigger("L2", pads.state.lt); trigger("R2", pads.state.rt) }
            Text(pads.state.buttons.isEmpty ? language.text("Кнопки отпущены") : pads.state.buttons.sorted().joined(separator: "   "))
                .font(.caption).foregroundStyle(secondaryInk).lineLimit(2)
        }.padding(20).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16)).focusEdge(false, radius: 16)
    }
    private func key(_ name: String) -> some View {
        Text(name).frame(width: 27, height: 27).foregroundStyle(pads.state.buttons.contains(name) ? consoleBase : frost)
            .background(pads.state.buttons.contains(name) ? frost : Color.white.opacity(0.09), in: Circle())
    }
    private func trigger(_ name: String, _ amount: Float) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption2)
            ProgressView(value: Double(amount)).tint(frost)
        }
    }
}
