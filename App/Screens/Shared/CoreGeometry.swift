import CoreGraphics
import MothCore

// Drawing works in CGPoint and CGRect, MothCore in plain numbers so it also builds on Linux.

extension Stroke {
    init(line: [CGPoint], from time: Double) {
        self.init(points: line.map { Point(x: $0.x, y: $0.y) }, from: time)
    }

    var line: [CGPoint] { points.map { CGPoint(x: $0.x, y: $0.y) } }
}

extension Hide {
    init(box: CGRect) { self.init(x: box.minX, y: box.minY, width: box.width, height: box.height) }
    var box: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
