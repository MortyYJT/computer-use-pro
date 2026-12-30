import SwiftUI
import AppKit

extension Color {
    init(adaptive light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name:nil) { appearance in
            let code = appearance.bestMatch(from:[.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(code >> 16) / 255,
                           green: CGFloat((code >> 8) & 255) / 255,
                           blue: CGFloat(code & 255) / 255, alpha: 1)
        })
    }
    static let paper = Color(adaptive:0xffffff, dark:0x232425)
    static let rail = Color(adaptive:0xf5f5f5, dark:0x191a1b)
    static let ink = Color(adaptive:0x1a1c1f, dark:0xf2f2f2)
    static let softInk = Color(adaptive:0x64686f, dark:0xb2b5ba)
    static let muted = Color(adaptive:0x70747b, dark:0xa4a8ae)
    static let line = Color.ink.opacity(0.105)
    static let inset = Color.ink.opacity(0.038)
    static let positive = Color(adaptive:0x13775a, dark:0x75d8b1)
    static let caution = Color(adaptive:0xad5813, dark:0xffb468)
    static let danger = Color(adaptive:0xb13934, dark:0xff978c)
    static let routeColors: [Color] = [
        .init(adaptive:0x3468d9, dark:0x7ba7ff), .init(adaptive:0x108876, dark:0x5bd8bd),
        .init(adaptive:0xd37a28, dark:0xffb076), .init(adaptive:0x8754bc, dark:0xc399ff),
        .init(adaptive:0xc04c72, dark:0xff9db6), .init(adaptive:0x347e9f, dark:0x86cfe6)]
}

struct Brand: Shape {
    func path(in rect: CGRect) -> Path {
        let size = min(rect.height, rect.width) / 27
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            .init(x:rect.midX + (x - 14.25) * size, y:rect.midY + (y - 15.5) * size)
        }
        var p = Path()
        p.move(to:pt(3.5,22))
        p.addCurve(to:pt(19.5,12.8),control1:pt(4,10.5),control2:pt(13,5))
        p.move(to:pt(11,22.5))
        p.addLine(to:pt(25,22.5))
        p.addEllipse(in:CGRect(origin: pt(17.4,13.1),size:CGSize(width:6.2*size,height:6.2*size)))
        return p
    }
}

struct Logo: View {
    var size: CGFloat = 28
    var body: some View {
        Brand().stroke(style:StrokeStyle(lineWidth:size/10, lineCap:.round, lineJoin:.round))
            .frame(width:size,height:size).accessibilityHidden(true)
    }
}

struct NativeButton: ButtonStyle {
    enum Kind { case primary, secondary, quiet, stop }
    var kind: Kind = .secondary
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        ActionBody(configuration:configuration, kind:kind, compact:compact)
    }

    private struct ActionBody: View {
        let configuration: ButtonStyle.Configuration
        let kind: Kind
        let compact: Bool
        @Environment(\.isEnabled) var enabled
        @State private var hover = false
        var body: some View {
            let primary = kind == .primary
            configuration.label
                .font(.system(size:compact ? 12 : 13,weight:.medium))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(primary ? Color.paper : kind == .stop ? .danger : .ink)
                .padding(.horizontal, compact ? 10 : 14)
                .frame(height:compact ? 29 : 35)
                .background {
                    RoundedRectangle(cornerRadius:compact ? 7 : 9)
                        .fill(primary ? Color.ink.opacity(hover ? 0.85 : 1) :
                              kind == .stop ? Color.danger.opacity(hover ? 0.14 : 0.07) :
                              hover ? .inset : Color.clear)
                        .overlay(RoundedRectangle(cornerRadius:compact ? 7 : 9)
                            .strokeBorder(kind == .secondary ? Color.ink.opacity(0.15) : Color.clear))
                }
                .opacity(enabled ? (configuration.isPressed ? 0.68 : 1) : 0.42)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

struct RowButton: ButtonStyle {
    var selected = false
    var radius: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View {
        HoverRow(config:configuration, selected:selected, radius:radius)
    }
    struct HoverRow: View {
        let config: ButtonStyle.Configuration
        let selected: Bool
        let radius: CGFloat
        @State private var hover = false
        var body: some View {
            config.label.frame(maxWidth:.infinity,alignment:.leading)
                .background(RoundedRectangle(cornerRadius:radius).fill(Color.ink.opacity(
                    config.isPressed ? 0.12 : selected ? 0.085 : hover ? 0.047 : 0)))
                .contentShape(Rectangle()).onHover { hover = $0 }
        }
    }
}

struct GlyphButton: View {
    let symbol: String
    let hint: String
    var action: () -> Void
    var body: some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:15,weight:.medium))
                .foregroundStyle(Color.softInk).frame(width:28,height:28)
        }
        .buttonStyle(RowButton()).frame(width:28,height:28)
        .accessibilityLabel(hint).help(hint)
    }
}

struct Tag: View {
    let title: String
    var color: Color = .softInk
    var symbol: String? = nil
    var body: some View {
        HStack(spacing:5) {
            if let symbol { Image(systemName:symbol).font(.system(size:10,weight:.semibold)) }
            Text(title).lineLimit(1)
        }.font(.system(size:11.5,weight:.medium)).fixedSize().padding(.horizontal,8).padding(.vertical,4)
            .foregroundStyle(color).background(Capsule().fill(color.opacity(0.09)))
    }
}

struct RouteIcon: View {
    let color: Color
    var size: CGFloat = 32
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:size * 0.28).fill(color.opacity(0.09))
            Image(systemName:"building.columns.fill").font(.system(size:size*0.48,weight:.medium)).foregroundStyle(color)
        }.frame(width:size,height:size)
    }
}

struct Heading: View {
    var title: String
    var hint: String = ""
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Text(title).font(.system(size:26, weight:.semibold)).tracking(-0.45)
            if !hint.isEmpty { Text(hint).font(.system(size:13)).foregroundStyle(Color.softInk).fixedSize(horizontal:false,vertical:true) }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
struct Subtitle: View {
    let title: String
    var body: some View { Text(title).font(.system(size:16,weight:.semibold)) }
}
struct Rule: View {
    var body: some View { Rectangle().fill(Color.line).frame(height:1) }
}
struct Blank: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing:10) {
            Image(systemName:icon).font(.system(size:26,weight:.light)).foregroundStyle(Color.softInk)
            Text(title).font(.system(size:16,weight:.semibold))
            Text(detail).foregroundStyle(Color.softInk).font(.system(size:13)).multilineTextAlignment(.center)
        }.padding(25).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
struct SearchBox: View {
    @Binding var text: String
    var placeholder: String
    var body: some View {
        HStack(spacing:8) {
            Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
            TextField(placeholder,text:$text).textFieldStyle(.plain).font(.system(size:13))
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(Color.muted) }
                    .buttonStyle(.plain).accessibilityLabel("清空搜索")
            }
        }.padding(.horizontal,11).frame(height:35).background(Color.inset,in:RoundedRectangle(cornerRadius:9))
    }
}

extension View {
    func outlined(_ radius: CGFloat = 14) -> some View {
        self.background(Color.paper,in:RoundedRectangle(cornerRadius:radius))
            .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(Color.line).allowsHitTesting(false))
    }
    func sheetBody(width: CGFloat = 480) -> some View {
        self.padding(26).frame(width:width).background(Color.paper).foregroundStyle(Color.ink)
    }
}

extension WorkspaceModel {
    func color(for record: ApplicationRecord) -> Color {
        let number = workspace.records.firstIndex(where: { $0.id == record.id }) ?? 0
        return Color.routeColors[number % Color.routeColors.count]
    }
}
