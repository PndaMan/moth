import CoreGraphics

/// The one place that turns a finger's path into a line. The editor draws with it and the export burns in with it,
/// so the sent video shows exactly what was drawn.
enum StrokeShape {
    /// Line width as a part of the video's width.
    static let width: CGFloat = 0.021

    /// `points` are 0...1 in both axes, `rect` is where the video sits.
    static func path(_ points: [CGPoint], in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        let spots = points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
        guard let first = spots.first else { return path }
        path.move(to: first)
        guard spots.count > 2 else {
            // A tap leaves a dot: a line of almost no length with round ends.
            path.addLine(to: spots.count == 2 ? spots[1] : CGPoint(x: first.x + 0.1, y: first.y))
            return path
        }
        for index in 1..<(spots.count - 1) {
            let here = spots[index], next = spots[index + 1]
            path.addQuadCurve(to: CGPoint(x: (here.x + next.x) / 2, y: (here.y + next.y) / 2), control: here)
        }
        path.addLine(to: spots[spots.count - 1])
        return path
    }
}
