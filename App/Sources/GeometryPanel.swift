import PdfDysCore
import SwiftUI

/// Figures, constructions et solides.
struct GeometryPanel: View {
    let model: FicheModel

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach([Tool.point, .segment, .line, .ray, .polygon, .circle, .angle], id: \.self) { tile($0) }
                separator
                ForEach([Tool.perpendicular, .parallel, .code], id: \.self) { tile($0) }
                separator
                ForEach([Tool.mirror, .turn], id: \.self) { tile($0) }
            }
            HStack(spacing: 0) {
                ForEach(Solid.allCases, id: \.self) { solid in
                    button(solid.label, action: { model.chooseSolid(solid) }) {
                        SolidIcon(solid: solid).frame(width: 26, height: 24)
                    }
                }
            }
        }
        .padding(8)
        .modifier(FloatingBar())
    }

    private var separator: some View {
        Rectangle().fill(Theme.quiet.opacity(0.25)).frame(width: 1, height: 32).padding(.horizontal, 5)
    }

    private func tile(_ tool: Tool) -> some View {
        button(tool.title, action: { model.choose(tool) }) {
            if let lines = Self.drawings[tool] {
                LineIcon(lines: lines).stroke(Theme.ink, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)).frame(width: 24, height: 20)
            } else {
                Image(systemName: tool.icon).font(.system(size: 17, weight: .medium)).frame(height: 20)
            }
        }
        .help(tool.hint)
    }

    private func button(_ title: String, action: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                icon().frame(height: 24)
                Text(title).font(Theme.font(11)).foregroundStyle(Theme.ink).fixedSize()
            }
            .padding(.horizontal, 7).frame(minWidth: 62, minHeight: 50).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
    }

    /// Petits dessins sur une grille de 24 × 20, pour ce que les icônes de macOS ne montrent pas.
    private static let drawings: [Tool: [[CGPoint]]] = [
        .line: [[p(0, 17), p(24, 3)], [p(5, 11), p(8, 16)], [p(16, 4), p(19, 9)]],
        .ray: [[p(3, 16), p(24, 3)], [p(1, 13), p(5, 19)]],
        .perpendicular: [[p(1, 17), p(23, 17)], [p(12, 1), p(12, 17)], [p(12, 12), p(17, 12), p(17, 17)]],
        .parallel: [[p(1, 13), p(19, 3)], [p(5, 18), p(23, 8)]],
        .code: [[p(1, 10), p(23, 10)], [p(9, 5), p(11, 15)], [p(13, 5), p(15, 15)]],
        .mirror: [[p(12, 0), p(12, 4)], [p(12, 8), p(12, 12)], [p(12, 16), p(12, 20)], [p(1, 16), p(8, 16), p(8, 4), p(1, 16)], [p(23, 16), p(16, 16), p(16, 4), p(23, 16)]],
        .turn: [[p(0, 9), p(9, 9), p(9, 1), p(0, 9)], [p(24, 11), p(15, 11), p(15, 19), p(24, 11)], [p(11, 10), p(13, 10)]],
        .polygon: [[p(3, 18), p(1, 8), p(12, 1), p(22, 7), p(19, 18), p(3, 18)]],
    ]
    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
}

private struct LineIcon: Shape {
    let lines: [[CGPoint]]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for line in lines { path.addLines(line.map { CGPoint(x: rect.minX + $0.x * rect.width / 24, y: rect.minY + $0.y * rect.height / 20) }) }
        return path
    }
}

private struct SolidIcon: View {
    let solid: Solid
    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let width = solid == .cuboid ? geometry.size.width : solid == .cylinder || solid == .cone ? side * 0.8 : side
            let height = solid == .cuboid ? side * 0.8 : side
            let paths = solid.paths(in: CGRect(x: (geometry.size.width - width) / 2, y: (geometry.size.height - height) / 2, width: width, height: height))
            Path(paths.visible).stroke(Theme.ink, lineWidth: 1.4)
            Path(paths.hidden).stroke(Theme.ink.opacity(0.6), style: StrokeStyle(lineWidth: 0.8, dash: [1.5, 1.5]))
        }
    }
}
