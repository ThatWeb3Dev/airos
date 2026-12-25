import SwiftUI

enum Palette {
    static let cyanCG = CGColor(srgbRed: 0.18, green: 0.90, blue: 1.0, alpha: 1)
    static let cyan = Color(cgColor: cyanCG)
    static let void = Color(red: 0.018, green: 0.024, blue: 0.031)
    static let graphite = Color(red: 0.052, green: 0.064, blue: 0.078)
    static let raised = Color(red: 0.082, green: 0.098, blue: 0.118)
    static let line = Color.white.opacity(0.085)
    static let text = Color.white.opacity(0.94)
    static let dim = Color.white.opacity(0.62)
    static let faint = Color.white.opacity(0.42)
    static let amber = Color(red: 1.0, green: 0.74, blue: 0.32)
    static let red = Color(red: 1.0, green: 0.38, blue: 0.40)
}

extension Font {
    static let pageTitle = Font.system(size: 27, weight: .light)
    static let groupTitle = Font.system(size: 14, weight: .semibold)
    static let body13 = Font.system(size: 13)
    static let note = Font.system(size: 12)
    static let readout = Font.system(size: 24, weight: .light).monospacedDigit()
}

/// A quiet graphite surface with a hairline that is brighter at the top, like light on a glass edge.
struct Panel: ViewModifier {
    var padding: CGFloat = 18
    var lit = false
    func body(content: Content) -> some View {
        content.padding(padding)
            .background(Palette.graphite, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
                LinearGradient(colors: lit ? [Palette.cyan.opacity(0.75), Palette.cyan.opacity(0.18)] : [.white.opacity(0.13), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}
extension View {
    func panel(_ padding: CGFloat = 18, lit: Bool = false) -> some View { modifier(Panel(padding: padding, lit: lit)) }
}

struct PrimaryButton: ButtonStyle {
    var danger = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(danger ? Palette.red : Color.black)
            .padding(.horizontal, 16).frame(height: 34)
            .background(danger ? Palette.red.opacity(0.13) : Palette.cyan, in: .rect(cornerRadius: 8))
            .overlay { if danger { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.red.opacity(0.5)) } }
            .opacity(enabled ? (c.isPressed ? 0.7 : 1) : 0.35)
            .contentShape(.rect)
    }
}
struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text)
            .padding(.horizontal, 13).frame(height: 34)
            .background(Color.white.opacity(c.isPressed ? 0.14 : 0.07), in: .rect(cornerRadius: 8))
            .opacity(enabled ? 1 : 0.4)
            .contentShape(.rect)
    }
}

struct Page<Content: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.pageTitle).foregroundStyle(Palette.text)
                    Text(detail).font(.body13).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
                }.padding(.bottom, 6)
                content
            }.frame(maxWidth: 900, alignment: .leading).padding(.horizontal, 30).padding(.top, 34).padding(.bottom, 30)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct Group_<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.groupTitle).foregroundStyle(Palette.text)
                if let note { Text(note).font(.note).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true) }
            }
            content
        }.frame(maxWidth: .infinity, alignment: .leading).panel()
    }
}

struct Row<Control: View>: View {
    let title: String
    var note: String?
    @ViewBuilder var control: Control
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body13).foregroundStyle(Palette.text)
                if let note { Text(note).font(.note).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 12)
            control
        }.frame(minHeight: 26)
    }
}
struct ToggleRow: View {
    let title: String
    var note: String?
    @Binding var isOn: Bool
    var body: some View { Row(title: title, note: note) { Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Palette.cyan) } }
}
struct SliderRow: View {
    let title: String
    var note: String?
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var format: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }
    var body: some View {
        Row(title: title, note: note) {
            Slider(value: $value, in: range) { Text(title) }.labelsHidden().frame(width: 190).tint(Palette.cyan)
            Text(format(value)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.dim).frame(width: 50, alignment: .trailing)
        }
    }
}
struct PickerRow<T: Hashable & Identifiable>: View {
    let title: String
    var note: String?
    @Binding var value: T
    let options: [T]
    let name: (T) -> String
    var body: some View {
        Row(title: title, note: note) {
            Picker(title, selection: $value) { ForEach(options) { Text(name($0)).tag($0) } }.labelsHidden().frame(width: 210)
        }
    }
}
struct Separator: View { var body: some View { Rectangle().fill(Palette.line).frame(height: 1) } }

/// A small drawing of a hand pose, made from the same joints that the recogniser uses.
struct PoseGlyph: View {
    let pose: Pose
    var color = Palette.cyan
    var side = Side.right
    var body: some View {
        Canvas { c, size in
            let h = SyntheticHand.pose(pose).hand(at: .zero, size: 1, side: side)
            let xs = h.points.map(\.x), ys = h.points.map(\.y)
            let w = xs.max()! - xs.min()!, t = ys.max()! - ys.min()!
            let k = min((size.width - 8) / max(w, 1.35), (size.height - 8) / max(t, 1.7))
            func at(_ p: CGPoint) -> CGPoint { CGPoint(x: size.width / 2 + (p.x - (xs.min()! + w / 2)) * k, y: size.height / 2 + (p.y - (ys.min()! + t / 2)) * k) }
            for (a, b) in Joint.bones {
                var p = Path(); p.move(to: at(h[a])); p.addLine(to: at(h[b]))
                c.stroke(p, with: .color(color.opacity(0.55)), style: .init(lineWidth: min(2.6, max(1.4, size.width * 0.03)), lineCap: .round))
            }
            for j in Joint.allCases {
                let r = min(j.isTip ? 4.5 : 2.6, size.width * (j.isTip ? 0.045 : 0.03)), p = at(h[j])
                c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(j.isTip ? .white : color))
            }
        }.accessibilityLabel(pose.title)
    }
}

/// One line of a gesture reference.
struct GestureLine: View {
    let pose: Pose
    let gesture: String
    let result: String
    var body: some View {
        HStack(spacing: 14) {
            PoseGlyph(pose: pose).frame(width: 44, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(result).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.text)
                Text(gesture).font(.note).foregroundStyle(Palette.dim).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
struct GestureList: View {
    let lines: [(Pose, String, String)]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 18, alignment: .leading)], alignment: .leading, spacing: 12) {
            ForEach(lines.indices, id: \.self) { GestureLine(pose: lines[$0].0, gesture: lines[$0].1, result: lines[$0].2) }
        }
    }
}
