// Writes the layers of the app icon as SVG files for Icon Composer.
// Run from the repository root: swift scripts/make-icon-layers.swift
//
// Each layer fills the full 1024 × 1024 canvas. Icon Composer adds the
// rounded shape, the shadows and the glass, so the layers have none.
// The shapes are the same as in scripts/make-icon.swift.
import Foundation

let output = URL(filePath: "design/icon-layers")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

/// Converts a point of make-icon.swift (body from 100 to 924, y up) to the canvas (0 to 1024, y down).
func canvas(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
    let scale = 1024.0 / 824.0
    return ((x - 100) * scale, 1024 - (y - 100) * scale)
}

func svg(_ body: String) -> String {
    """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
    \(body)
    </svg>

    """
}

func write(_ name: String, _ body: String) throws {
    try svg(body).write(to: output.appending(path: name), atomically: true, encoding: .utf8)
}

func number(_ value: Double) -> String { String(format: "%.1f", value) }

try write("1-sky.svg", """
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#FF9A6B"/>
      <stop offset="0.3" stop-color="#E0508F"/>
      <stop offset="0.68" stop-color="#5B3FB8"/>
      <stop offset="1" stop-color="#22266B"/>
    </linearGradient>
  </defs>
  <rect width="1024" height="1024" fill="url(#sky)"/>
""")

let sun = canvas(650, 640)
try write("2-sun.svg", """
  <defs>
    <radialGradient id="sun" cx="\(number(sun.x))" cy="\(number(sun.y))" r="236" gradientUnits="userSpaceOnUse">
      <stop offset="0.35" stop-color="#FFF1C9"/>
      <stop offset="1" stop-color="#FFC57A" stop-opacity="0"/>
    </radialGradient>
  </defs>
  <circle cx="\(number(sun.x))" cy="\(number(sun.y))" r="236" fill="url(#sun)"/>
""")

let folds: [(base: Double, amplitude: Double, phase: Double, top: String, bottom: String)] = [
    (560, 46, 0.2, "#8A5BD6", "#4B3A9E"),
    (440, 58, 1.9, "#5E49C4", "#2D2C7E"),
    (320, 52, 3.6, "#3A3A9A", "#1C1E56"),
]
for (index, fold) in folds.enumerated() {
    var points: [String] = []
    for step in 0...64 {
        let x = 100 + 824 * Double(step) / 64
        let t = Double(step) / 64 * .pi * 2
        let point = canvas(x, fold.base + fold.amplitude * sin(t * 1.15 + fold.phase))
        points.append("\(number(point.x)),\(number(point.y))")
    }
    let top = canvas(0, fold.base + fold.amplitude).y
    let bottom = canvas(0, fold.base - 200).y
    try write("\(index + 3)-fold-\(index + 1).svg", """
      <defs>
        <linearGradient id="fold" x1="0" y1="\(number(top))" x2="0" y2="\(number(bottom))" gradientUnits="userSpaceOnUse">
          <stop offset="0" stop-color="\(fold.top)"/>
          <stop offset="1" stop-color="\(fold.bottom)"/>
        </linearGradient>
      </defs>
      <path d="M0,1024 L\(points.joined(separator: " L")) L1024,1024 Z" fill="url(#fold)"/>
    """)
}
print("Wrote the layers to \(output.path)")
