import SharedCore
import AppKit
import SwiftUI
import Vision

/// How a drag or tap on the canvas picks what to erase.
enum EraseMode: String, CaseIterable, Identifiable {
    case object = "Vật thể", brush = "Cọ vẽ", lasso = "Khoanh"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .object: return "hand.tap"
        case .brush: return "paintbrush.pointed"
        case .lasso: return "lasso"
        }
    }

    var hint: String {
        switch self {
        case .object: return "Bấm vào người hoặc đồ vật: vùng nhận ra hiện màu đỏ, bấm Xoá (↩) để xoá, Esc để bỏ."
        case .brush: return "Tô lên chỗ cần xoá (dây điện, vết bẩn, chữ). Nhả chuột là xoá."
        case .lasso: return "Vẽ một vòng quanh vật cần xoá. Nhả chuột là xoá."
        }
    }
}

/// What to erase, in the oriented photo (normalised, top-left origin).
enum EraseInput {
    /// Grey mask (white = erase) covering the whole photo, at any size.
    case mask(CGImage)
    /// Brush stroke; `radius` is a fraction of the photo width.
    case stroke([CGPoint], radius: Double)
    case lasso([CGPoint])

    /// The area as an `EraseMask` of `width × height` pixels.
    func render(width: Int, height: Int) -> EraseMask? {
        guard width > 0, height > 0 else { return nil }
        var values = [UInt8](repeating: 0, count: width * height)
        let drawn = values.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            let w = CGFloat(width), h = CGFloat(height)
            switch self {
            case .mask(let image):
                ctx.interpolationQuality = .medium
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            case .stroke(let points, let radius):
                // Points are top-left; flip so row 0 of the buffer is the top of the photo.
                ctx.translateBy(x: 0, y: h)
                ctx.scaleBy(x: 1, y: -1)
                let r = max(1, radius * w)
                let pixels = points.map { CGPoint(x: $0.x * w, y: $0.y * h) }
                ctx.setFillColor(gray: 1, alpha: 1)
                ctx.setStrokeColor(gray: 1, alpha: 1)
                for p in pixels { ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
                if pixels.count > 1 {
                    ctx.setLineWidth(r * 2)
                    ctx.setLineCap(.round)
                    ctx.setLineJoin(.round)
                    ctx.addLines(between: pixels)
                    ctx.strokePath()
                }
            case .lasso(let points):
                guard points.count > 2 else { return false }
                ctx.translateBy(x: 0, y: h)
                ctx.scaleBy(x: 1, y: -1)
                ctx.setFillColor(gray: 1, alpha: 1)
                ctx.addLines(between: points.map { CGPoint(x: $0.x * w, y: $0.y * h) })
                ctx.closePath()
                ctx.fillPath()
            }
            return true
        }
        guard drawn else { return nil }
        return EraseMask(width: width, height: height, values: values)
    }
}

struct EraseJob: @unchecked Sendable {
    let input: EraseInput
    let name: String
}

/// An object picked with a tap, shown in red until the user confirms.
struct PendingErase: @unchecked Sendable {
    let mask: CGImage
    let name: String
}

enum EraseWork {
    /// The person or object under `point` (normalised, top-left) as a grey mask, or nil.
    static func objectMask(at point: CGPoint, in image: CGImage) -> PendingErase? {
        let picture = ImageRenderPipeline.downscaled(image, maxSide: 1024)
        let handler = VNImageRequestHandler(cgImage: picture, options: [:])
        let people = VNGeneratePersonInstanceMaskRequest()
        let objects = VNGenerateForegroundInstanceMaskRequest()
        try? handler.perform([people, objects])

        func pick(_ observation: VNInstanceMaskObservation?) -> CGImage? {
            guard let observation, let label = instance(at: point, in: observation.instanceMask),
                  let buffer = try? observation.generateScaledMaskForImage(forInstances: [label], from: handler) else { return nil }
            return DistractionFinder.cgMask(buffer, picture.width, picture.height)
        }
        let person = pick(people.results?.first)
        guard let mask = person ?? pick(objects.results?.first) else { return nil }
        let place = DistractionFinder.extent(mask).map { " " + DistractionFinder.place($0.0) } ?? ""
        return PendingErase(mask: mask, name: (person != nil ? "Người" : "Vật thể") + place)
    }

    /// The instance label at a normalised point of a Vision instance mask (0 is background).
    private static func instance(at point: CGPoint, in buffer: CVPixelBuffer) -> Int? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let x = min(max(Int(point.x * CGFloat(w)), 0), w - 1), y = min(max(Int(point.y * CGFloat(h)), 0), h - 1)
        let label = base.load(fromByteOffset: y * CVPixelBufferGetBytesPerRow(buffer) + x, as: UInt8.self)
        return label == 0 ? nil : Int(label)
    }

    /// Erases each job in turn on the full-resolution photo (each sees the ones before),
    /// saves the patches and returns the layers to add. Slow: call off the main thread.
    static func run(original: CGImage, look: ImageLook, maskKey: String, jobs: [EraseJob]) throws -> [EraseLayer] {
        var image = ImageRenderPipeline.cleaned(original, look: look, maskKey: maskKey)
        let model = EraserModelStore.isInstalled
        let fill: (CGImage, EraseMask) throws -> CGImage = model
            ? { try LaMaInpainter.shared.inpaint(image: $0, mask: $1.values) }
            : { ObjectEraser.quickFill($0, $1) }
        var layers: [EraseLayer] = []
        for job in jobs {
            guard let mask = job.input.render(width: image.width, height: image.height),
                  let patch = try ObjectEraser.erase(image: image, mask: mask, fill: fill) else { continue }
            let layer = EraseLayer(name: job.name, rect: patch.rect, baseWidth: image.width, orientation: look.orientation, usedModel: model)
            try ErasePatchStore.save(patch.image, key: maskKey, layer: layer.id)
            image = composite(patch, onto: image)
            layers.append(layer)
        }
        return layers
    }

    static func composite(_ patch: ObjectEraser.Patch, onto image: CGImage) -> CGImage {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let r = patch.rect
        ctx.draw(patch.image, in: CGRect(x: r.minX, y: CGFloat(h) - r.maxY, width: r.width, height: r.height))
        return ctx.makeImage() ?? image
    }
}

// MARK: - Inspector

/// The Xoá tab: model status, how to pick, suggested distractions and the list of removals.
struct EraseInspector: View {
    let photo: PhotoEdits
    let update: PhotoUpdate
    @Binding var mode: EraseMode
    @Binding var brushSize: Double
    let distractions: [Distraction]?
    let finding: Bool
    let erasing: Bool
    @Binding var hovered: Int?
    let onErase: (Distraction) -> Void
    let onEraseAll: () -> Void
    let onFind: () -> Void
    @ObservedObject private var model = EraserModelStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Xoá vật thể").font(.system(size: 13, weight: .semibold)).foregroundStyle(StudioPalette.text)
                Text("Xoá người qua đường, đồ vật thừa, chữ… và lấp nền ngay trên máy.")
                    .font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            modelCard

            sectionLabel("CÁCH CHỌN")
            HStack(spacing: 4) {
                ForEach(EraseMode.allCases) { option in
                    Button { mode = option } label: {
                        VStack(spacing: 3) {
                            Image(systemName: option.icon).font(.system(size: 12, weight: .medium))
                            Text(option.rawValue).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(mode == option ? Color.white : StudioPalette.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(mode == option ? TransToolsTheme.accent.opacity(0.85) : StudioPalette.fill,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(mode.hint).font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if mode == .brush {
                PhotoSlider(title: "Cỡ cọ", value: brushSize, range: 0.005...0.12, neutral: 0.03,
                            display: { String(format: "%.0f", $0 * 1000) }) { brushSize = $0 }
            }

            suggestions

            if !photo.erasures.isEmpty {
                sectionLabel("ĐÃ XOÁ (\(photo.erasures.count))")
                VStack(spacing: 2) {
                    ForEach(photo.erasures.reversed()) { layer in
                        layerRow(layer)
                    }
                }
                Button("Bỏ tất cả") { update(nil) { $0.erasures = [] } }
                    .buttonStyle(StudioToolbarButtonStyle())
                    .help("Đưa ảnh về như trước khi xoá (⌘Z để lấy lại)")
            }
        }
    }

    @ViewBuilder
    private var modelCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch model.state {
            case .ready:
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.green.opacity(0.9))
                    Text("Mô hình LaMa sẵn sàng · chạy trên máy").foregroundStyle(StudioPalette.text)
                }
                .font(.system(size: 11, weight: .medium))
            case .notInstalled, .failed:
                Text("Tải mô hình xoá vật thể để lấp nền tự nhiên. Chưa tải vẫn xoá được vết nhỏ bằng cách lấp nhanh.")
                    .font(.system(size: 11)).foregroundStyle(StudioPalette.text)
                    .fixedSize(horizontal: false, vertical: true)
                if case .failed(let message) = model.state {
                    Text(message).font(.system(size: 10.5)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                Button { model.download() } label: {
                    Label("Tải LaMa (~200 MB)", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioToolbarButtonStyle(prominent: true))
                .help("LaMa (Apache-2.0) từ Hugging Face, kiểm tra SHA-256, chỉ tải một lần")
            case .downloading(let progress):
                HStack(spacing: 6) {
                    Text("Đang tải mô hình…").font(.system(size: 11)).foregroundStyle(StudioPalette.text)
                    Spacer()
                    Text(String(format: "%.0f%%", progress * 100))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced)).foregroundStyle(StudioPalette.secondaryText)
                }
                ProgressView(value: progress).progressViewStyle(.linear).tint(TransToolsTheme.accent)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudioPalette.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    @ViewBuilder
    private var suggestions: some View {
        HStack {
            sectionLabel("GỢI Ý XOÁ")
            Spacer()
            if finding {
                ProgressView().controlSize(.mini)
            } else {
                Button(action: onFind) { Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .semibold)) }
                    .buttonStyle(.plain)
                    .foregroundStyle(StudioPalette.secondaryText)
                    .help("Tìm lại vật thể thừa")
            }
        }
        if let distractions {
            if distractions.isEmpty {
                Text(finding ? "Đang tìm…" : "Không thấy người qua đường hay vật thừa nào. Bấm vào vật thể hoặc dùng cọ để tự chọn.")
                    .font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 2) {
                    ForEach(distractions) { item in
                        HStack(spacing: 8) {
                            Image(systemName: item.icon)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(StudioPalette.cut)
                                .frame(width: 18)
                            Text(item.title)
                                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(StudioPalette.text)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Button("Xoá") { onErase(item) }
                                .buttonStyle(StudioToolbarButtonStyle())
                                .disabled(erasing)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(hovered == item.id ? StudioPalette.fillStrong : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .onHover { inside in
                            if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
                        }
                        .help("Rê chuột để xem vùng sẽ xoá trên ảnh")
                    }
                }
                if distractions.count > 1 {
                    Button(action: onEraseAll) {
                        Label("Xoá hết (\(distractions.count))", systemImage: "eraser").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioToolbarButtonStyle(prominent: true))
                    .disabled(erasing)
                    .help("Xoá tất cả vật thể thừa gợi ý cùng lúc")
                }
            }
        } else if finding {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Đang tìm vật thể thừa…").font(.system(size: 11.5)).foregroundStyle(StudioPalette.secondaryText)
            }
        }
    }

    private func layerRow(_ layer: EraseLayer) -> some View {
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(get: { layer.enabled }, set: { value in
                update(nil) { photo in
                    if let i = photo.erasures.firstIndex(where: { $0.id == layer.id }) { photo.erasures[i].enabled = value }
                }
            }))
            .toggleStyle(.switch).controlSize(.mini).labelsHidden()
            VStack(alignment: .leading, spacing: 1) {
                Text(layer.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(StudioPalette.text).lineLimit(1)
                Text(layer.usedModel ? "Lấp bằng LaMa" : "Lấp nhanh")
                    .font(.system(size: 10)).foregroundStyle(StudioPalette.secondaryText)
            }
            Spacer(minLength: 0)
            Button {
                update(nil) { $0.erasures.removeAll { $0.id == layer.id } }
            } label: {
                Image(systemName: "trash").font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(StudioPalette.secondaryText)
            .help("Bỏ lần xoá này (⌘Z để lấy lại)")
        }
        .padding(.vertical, 4)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .bold)).foregroundStyle(StudioPalette.secondaryText)
    }
}
