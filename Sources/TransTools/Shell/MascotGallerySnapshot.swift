import AppKit
import SwiftUI

/// Developer check of the drawn mascots: launched with `TRANS_TOOLS_MASCOT_SNAPSHOT_DIR=<folder>`,
/// the app writes one sheet per species (each pose, on light and dark) into that folder, and a
/// sheet of the tool wheel in open space, at screen edges and in corners.
@MainActor
enum MascotGallerySnapshot {
    static func runIfRequested(model: MeetingModel?) {
        guard let dir = ProcessInfo.processInfo.environment["TRANS_TOOLS_MASCOT_SNAPSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for species in MascotSpecies.allCases where species.isDrawn {
            let renderer = ImageRenderer(content: sheet(species))
            renderer.scale = 2
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: folder.appendingPathComponent("mascot-\(species.rawValue).png"))
        }
        if let model {
            let renderer = ImageRenderer(content: wheelSheet(model))
            renderer.scale = 2
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: folder.appendingPathComponent("wheel-layouts.png"))
            }
        }
        try? Data("done".utf8).write(to: folder.appendingPathComponent("done.txt"))
    }

    private static let poses: [(String, CritterPose, Double)] = [
        ("Đứng yên", CritterPose(), 0),
        ("Đứng yên 2", CritterPose(), 1.35),
        ("Đang nghe", CritterPose(working: true), 0.55),
        ("Đi sang phải", CritterPose(walking: true, towardRight: true), 0.4),
        ("Ngủ", CritterPose(sleeping: true), 0),
        ("Uống trà", CritterPose(activity: .sippingTea), 0.2),
        ("Ghi chép", CritterPose(activity: .writing), 0.8),
        ("Hái hoa", CritterPose(activity: .pickingFlowers), 0.3),
    ]

    private static func sheet(_ species: MascotSpecies) -> some View {
        VStack(spacing: 0) {
            ForEach([false, true], id: \.self) { dark in
                HStack(spacing: 16) {
                    ForEach(poses.indices, id: \.self) { i in
                        VStack(spacing: 6) {
                            CritterMascotView(species: species, size: 150, pose: poses[i].1, time: poses[i].2)
                            Text(poses[i].0).font(.system(size: 12)).foregroundStyle(dark ? .white : .black)
                        }
                    }
                    VStack {
                        CritterMascotView(species: species, size: 70, time: 0)
                        CritterMascotView(species: species, size: 32, time: 0)
                    }
                }
                .padding(20)
                .background(dark ? Color(red: 0.07, green: 0.1, blue: 0.16) : Color(red: 0.95, green: 0.96, blue: 0.98))
            }
        }
    }

    /// A 1440×900 screen with the Dock at the bottom.
    private static let screen = CGRect(x: 0, y: 70, width: 1440, height: 805)

    private static let wheelCases: [(String, CGPoint)] = [
        ("Giữa màn hình", CGPoint(x: 720, y: 450)),
        ("Mép dưới (Dock)", CGPoint(x: 720, y: 126)),
        ("Mép trái", CGPoint(x: 103, y: 450)),
        ("Góc dưới trái", CGPoint(x: 103, y: 126)),
        ("Góc trên phải", CGPoint(x: 1337, y: 780)),
    ]

    private static func wheelSheet(_ model: MeetingModel) -> some View {
        HStack(alignment: .top, spacing: 18) {
            ForEach(wheelCases.indices, id: \.self) { i in
                let center = wheelCases[i].1
                let layout = MascotWheelLayout.make(groups: MascotFeatureWheel.groups, center: center, screen: screen)
                let size = layout.canvasSize
                // The usable screen area in the canvas's own coordinates.
                let area = CGRect(x: screen.minX - (center.x - size / 2), y: (center.y + size / 2) - screen.maxY,
                                  width: screen.width, height: screen.height)
                VStack(spacing: 8) {
                    ZStack {
                        Color(white: 0.55)
                        Rectangle().fill(Color(red: 0.86, green: 0.9, blue: 0.96))
                            .frame(width: area.width, height: area.height)
                            .position(x: area.midX, y: area.midY)
                        CritterMascotView(species: .cat, size: 84, time: 0).offset(y: -4)
                        MascotFeatureWheel(model: model, isPresented: .constant(true), layout: layout, startsExpanded: true)
                    }
                    .frame(width: size, height: size)
                    .clipped()
                    Text("\(wheelCases[i].0) · \(layout.isFullRing ? "vòng tròn" : "hình quạt")\(layout.needsClamp ? " · đẩy vào" : "")")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
        }
        .padding(20)
        .background(Color.white)
    }
}
