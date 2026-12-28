// Draws the app icon (a keycap with an M) and writes Resources/AppIcon.icns.
// Run from the repository root:
//   swiftc -parse-as-library scripts/make-icon.swift -o build/make-icon && build/make-icon
import AppKit
import SwiftUI

private func rgb(_ hex: UInt32) -> Color {
    Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
}

private struct AppIcon: View {
    private let plate = RoundedRectangle(cornerRadius: 186, style: .continuous)
    private let key = RoundedRectangle(cornerRadius: 120, style: .continuous)

    var body: some View {
        ZStack {
            plate
                .fill(LinearGradient(colors: [rgb(0x343A46), rgb(0x14171E)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.28), radius: 14, y: 10)
            key.fill(rgb(0xB9862A)).frame(width: 560, height: 560).offset(y: 34)
            key
                .fill(LinearGradient(colors: [rgb(0xFFE07A), rgb(0xFFC533)], startPoint: .top, endPoint: .bottom))
                .frame(width: 560, height: 530)
                .offset(y: -22)
            Text("M")
                .font(.system(size: 390, weight: .heavy, design: .rounded))
                .foregroundStyle(rgb(0x1B1E26))
                .offset(y: -22)
            plate.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                lineWidth: 5
            )
        }
        .frame(width: 824, height: 824)
        .frame(width: 1024, height: 1024)
    }
}

@main
struct MakeIcon {
    @MainActor
    static func main() throws {
        let iconset = URL(fileURLWithPath: "build/AppIcon.iconset")
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let renderer = ImageRenderer(content: AppIcon())
                renderer.scale = CGFloat(points * scale) / 1024
                guard let image = renderer.cgImage,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { fatalError("Could not render \(points)@\(scale)x") }
                let suffix = scale == 2 ? "@2x" : ""
                try png.write(to: iconset.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
            }
        }
        let iconutil = try Process.run(
            URL(fileURLWithPath: "/usr/bin/iconutil"),
            arguments: ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
        )
        iconutil.waitUntilExit()
        exit(iconutil.terminationStatus)
    }
}
