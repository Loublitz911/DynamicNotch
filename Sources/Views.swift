import SwiftUI
import UniformTypeIdentifiers

// MARK: - Form

/// Notch-Form: oben nach außen gebogene Ecken, unten weich abgerundet
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = topRadius
        let b = min(bottomRadius, (r.height - t) / 1.0, (r.width - 2 * t) / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY),
                   control1: CGPoint(x: r.minX + t, y: r.maxY - b * 0.45),
                   control2: CGPoint(x: r.minX + t + b * 0.45, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b),
                   control1: CGPoint(x: r.maxX - t - b * 0.45, y: r.maxY),
                   control2: CGPoint(x: r.maxX - t, y: r.maxY - b * 0.45))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Wurzel

struct NotchRootView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var shelf: ShelfStore

    var body: some View {
        let shape = NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)
        let size = model.shapeSize

        ZStack(alignment: .top) {
            shape.fill(Color.black)

            if model.isOpen {
                OpenView()
                    .padding(.horizontal, model.topRadius)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top))
                            .animation(.spring(response: 0.4, dampingFraction: 0.85).delay(0.06)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
            } else if model.activity != .none {
                ActivityView()
                    .padding(.horizontal, model.topRadius)
                    .transition(.opacity.animation(.easeInOut(duration: 0.2)))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .contentShape(shape)
        .shadow(color: .black.opacity(model.isOpen ? 0.45 : 0), radius: 18, y: 8)
        .onTapGesture { if !model.isOpen { model.requestOpen() } }
        .onDrop(of: [.fileURL], isTargeted: $model.dropTargeted) { providers in
            model.tab = .shelf
            shelf.add(providers)
            return true
        }
        .onChange(of: model.dropTargeted) { _, targeted in
            if targeted { withAnimation(.snappy) { model.tab = .shelf } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Live-Aktivität (geschlossener Zustand)

struct ActivityView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var media: NowPlayingController
    @EnvironmentObject var store: WidgetStore

    private var state: MediaState? {
        store.hasNowPlaying ? media.current : media.podcast
    }

    var body: some View {
        HStack(spacing: 0) {
            ArtworkView(state: state, size: 21, corner: 5, badge: false, podcastMode: !store.hasNowPlaying)
                .frame(width: model.activityWing)
            Spacer(minLength: 0)
            MusicBars(color: state?.accent ?? .white, playing: state?.playing ?? false)
                .frame(width: 16, height: 13)
                .frame(width: model.activityWing)
        }
        .frame(height: min(model.notchSize.height, model.shapeSize.height))
    }
}

// MARK: - Geöffneter Zustand

struct OpenView: View {
    @EnvironmentObject var model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            HeaderView()
                .frame(height: model.notchSize.height)
            ZStack {
                switch model.tab {
                case .home: HomeView().transition(.blurReplace)
                case .shelf: ShelfView().transition(.blurReplace)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
        .foregroundStyle(.white)
    }
}

struct HeaderView: View {
    @EnvironmentObject var model: NotchModel
    @EnvironmentObject var shelf: ShelfStore
    @Namespace private var tabNS

    var body: some View {
        HStack(spacing: 6) {
            tabButton(.home, icon: "house.fill", label: "Start")
            tabButton(.shelf, icon: "tray.full.fill", label: "Ablage")
                .overlay(alignment: .topTrailing) {
                    if !shelf.items.isEmpty {
                        Text("\(shelf.items.count)")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(minWidth: 12, minHeight: 12)
                            .background(Circle().fill(.white))
                            .offset(x: 3, y: -1)
                    }
                }

            Spacer(minLength: model.notchSize.width + 16)

            Button { model.showMenu() } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 26, height: 22)
            }
            .buttonStyle(HoverButtonStyle())
            .help("Einstellungen")
        }
        .padding(.horizontal, 18)
        .padding(.top, 2)
    }

    private func tabButton(_ tab: NotchModel.Tab, icon: String, label: String) -> some View {
        let selected = model.tab == tab
        return Button {
            withAnimation(.snappy(duration: 0.28)) { model.tab = tab }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(selected ? 1 : 0.5))
                .frame(width: 34, height: 22)
                .background {
                    if selected {
                        Capsule().fill(Color.white.opacity(0.16))
                            .matchedGeometryEffect(id: "tab", in: tabNS)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(label)
    }
}

// MARK: - Ablage

struct ShelfView: View {
    @EnvironmentObject var shelf: ShelfStore
    @EnvironmentObject var model: NotchModel

    var body: some View {
        Group {
            if shelf.items.isEmpty {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white.opacity(model.dropTargeted ? 0.1 : 0.04))
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        .foregroundStyle(.white.opacity(model.dropTargeted ? 0.6 : 0.2))
                    VStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(.white.opacity(model.dropTargeted ? 0.95 : 0.55))
                            .symbolEffect(.bounce, value: model.dropTargeted)
                        Text("Dateien hier ablegen")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Zieh Dateien auf den Notch, um sie griffbereit zu halten.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(shelf.items, id: \.self) { url in
                                ShelfItemView(url: url)
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.white.opacity(model.dropTargeted ? 0.12 : 0.07))
                    )

                    VStack(spacing: 8) {
                        actionButton("AirDrop", icon: "dot.radiowaves.up.forward") { shelf.airDrop() }
                        actionButton("Leeren", icon: "trash") { withAnimation(.snappy) { shelf.clear() } }
                    }
                    .frame(width: 92)
                }
            }
        }
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium))
                Text(title).font(.system(size: 11, weight: .medium))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(PressButtonStyle())
    }
}

struct ShelfItemView: View {
    @EnvironmentObject var shelf: ShelfStore
    let url: URL
    @StateObject private var hoverState = HoverState()

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 46, height: 46)
            Text(url.lastPathComponent)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(width: 72, height: 26, alignment: .top)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(hoverState.on ? 0.1 : 0)))
        .overlay(alignment: .topTrailing) {
            if hoverState.on {
                Button { withAnimation(.snappy) { shelf.remove(url) } } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white.opacity(0.85))
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .offset(x: 2, y: -2)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hoverState.on = h } }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .help(url.path)
    }
}

// MARK: - Bausteine

struct HoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration)
    }

    private struct HoverBody: View {
        let configuration: Configuration
        @StateObject private var hoverState = HoverState()
        var body: some View {
            configuration.label
                .foregroundStyle(.white.opacity(hoverState.on ? 1 : 0.85))
                .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.2 : (hoverState.on ? 0.1 : 0))))
                .scaleEffect(configuration.isPressed ? 0.9 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
                .onHover { hoverState.on = $0 }
                .contentShape(Capsule())
        }
    }
}

struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.25 : 0.15)))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
    }
}

struct PressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension NSImage {
    /// Helle, gesättigte Durchschnittsfarbe für die Pegelbalken
    var accentColor: Color? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let c = NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.usingColorSpace(.deviceRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: h, saturation: min(1, s * 1.2), brightness: max(0.75, b))
    }
}

/// Ersatz für @State (die Command Line Tools haben kein SwiftUI-Makro-Plugin)
final class HoverState: ObservableObject {
    @Published var on = false
}
