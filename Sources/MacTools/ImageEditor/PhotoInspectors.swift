import SharedCore
import AppKit
import SwiftUI

/// Called by inspectors to change photo edits; edits sharing a key within a second undo together.
typealias PhotoUpdate = (_ key: String?, _ change: (inout PhotoEdits) -> Void) -> Void

// MARK: - Histogram

struct HistogramData: Equatable {
    var red: [Double]
    var green: [Double]
    var blue: [Double]

    /// 64-bin histograms of a downscaled copy, normalised to the tallest bin.
    static func compute(_ image: CGImage) -> HistogramData? {
        let side = 160
        let width = max(1, min(side, image.width)), height = max(1, Int(Double(image.height) * Double(width) / Double(max(image.width, 1))))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var r = [Double](repeating: 0, count: 64), g = r, b = r
        for i in stride(from: 0, to: width * height * 4, by: 4) where pixels[i + 3] > 0 {
            r[Int(pixels[i]) >> 2] += 1; g[Int(pixels[i + 1]) >> 2] += 1; b[Int(pixels[i + 2]) >> 2] += 1
        }
        let peak = max(1, (r + g + b).dropFirst().dropLast().max() ?? 1)
        return HistogramData(red: r.map { min(1, $0 / peak) }, green: g.map { min(1, $0 / peak) }, blue: b.map { min(1, $0 / peak) })
    }
}

struct HistogramView: View {
    let data: HistogramData?

    var body: some View {
        Canvas { context, size in
            guard let data else { return }
            func area(_ bins: [Double], _ color: Color) {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (index, value) in bins.enumerated() {
                    path.addLine(to: CGPoint(x: size.width * CGFloat(index) / CGFloat(bins.count - 1), y: size.height * (1 - CGFloat(value))))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                context.fill(path, with: .color(color.opacity(0.45)))
            }
            area(data.red, .red)
            area(data.green, .green)
            area(data.blue, .blue)
        }
        .frame(height: 64)
        .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityLabel("Histogram")
    }
}

// MARK: - Shared controls

private func label(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(StudioPalette.secondaryText)
}

/// Slider with a centred neutral value; double-click the label to reset.
struct PhotoSlider: View {
    let title: String
    let value: Double
    var range: ClosedRange<Double> = -1...1
    var neutral = 0.0
    var display: (Double) -> String = { String(format: "%+.0f", $0 * 100) }
    let onChange: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioPalette.text)
                    .onTapGesture(count: 2) { onChange(neutral) }
                    .help("Bấm đúp để đặt lại")
                Spacer()
                Text(abs(value) < 0.0005 ? "0" : display(value))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(abs(value - neutral) < 0.0005 ? StudioPalette.secondaryText : StudioPalette.text)
            }
            Slider(value: Binding(get: { value }, set: onChange), in: range)
                .controlSize(.mini)
        }
    }
}

private struct Section<Content: View>: View {
    let title: String
    @State var expanded = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack {
                    label(title)
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(StudioPalette.secondaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded { content() }
        }
    }
}

private struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.white : StudioPalette.text)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(selected ? TransToolsTheme.accent.opacity(0.9) : StudioPalette.fill,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Curves

struct CurvesView: View {
    let values: [Double]
    let tint: Color
    let onChange: ([Double]) -> Void

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Canvas { context, size in
                    var grid = Path()
                    for i in 1..<4 {
                        let t = CGFloat(i) / 4
                        grid.move(to: CGPoint(x: size.width * t, y: 0)); grid.addLine(to: CGPoint(x: size.width * t, y: size.height))
                        grid.move(to: CGPoint(x: 0, y: size.height * t)); grid.addLine(to: CGPoint(x: size.width, y: size.height * t))
                    }
                    context.stroke(grid, with: .color(Color.primary.opacity(0.1)), lineWidth: 0.5)
                    let curve = ColorCube.Curve(values)
                    var path = Path()
                    for step in 0...64 {
                        let x = Double(step) / 64
                        let point = CGPoint(x: size.width * x, y: size.height * (1 - curve.value(x)))
                        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(tint), lineWidth: 1.5)
                }
                ForEach(0..<5, id: \.self) { index in
                    Circle()
                        .fill(Color.white)
                        .overlay(Circle().strokeBorder(tint, lineWidth: 1.5))
                        .frame(width: 11, height: 11)
                        .position(x: size.width * CGFloat(index) / 4, y: size.height * (1 - values[index]))
                        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                            var next = values
                            next[index] = min(max(1 - drag.location.y / size.height, 0), 1)
                            onChange(next)
                        })
                }
            }
        }
        .frame(height: 150)
        .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Adjust tab

struct AdjustInspector: View {
    let photo: PhotoEdits
    let update: PhotoUpdate
    let histogram: HistogramData?
    let presetThumbnails: [String: NSImage]
    let userPresets: [UserPhotoPreset]
    let onSavePreset: () -> Void
    let onApplyUserPreset: (UserPhotoPreset) -> Void
    let onDeleteUserPreset: (UserPhotoPreset) -> Void
    let onReset: () -> Void
    @State private var curveChannel = 0
    @State private var band: HSLColor = .red

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HistogramView(data: histogram)
            presets
            Section(title: "ÁNH SÁNG") {
                slider("Phơi sáng", \.exposure, -3...3) { String(format: "%+.2f", $0) }
                slider("Tương phản", \.contrast)
                slider("Vùng sáng", \.highlights)
                slider("Vùng tối", \.shadows)
                slider("Trắng", \.whites)
                slider("Đen", \.blacks)
            }
            Section(title: "MÀU") {
                slider("Nhiệt độ", \.temperature, -100...100) { String(format: "%+.0f", $0) }
                slider("Tint", \.tint, -100...100) { String(format: "%+.0f", $0) }
                slider("Vibrance", \.vibrance)
                slider("Bão hoà", \.saturation)
            }
            Section(title: "CHI TIẾT") {
                slider("Clarity", \.clarity, 0...1)
                slider("Độ nét", \.sharpness, 0...1)
                slider("Giảm nhiễu", \.noiseReduction, 0...1)
            }
            Section(title: "HIỆU ỨNG") {
                slider("Vignette", \.vignette, 0...1)
                slider("Hạt phim", \.grain, 0...1)
            }
            Section(title: "ĐƯỜNG CONG", expanded: false) { curves }
            Section(title: "HSL THEO MÀU", expanded: false) { hsl }
            Rectangle().fill(StudioPalette.hairline).frame(height: 1)
            HStack(spacing: 6) {
                Menu {
                    if userPresets.isEmpty { Text("Chưa có preset riêng") }
                    ForEach(userPresets) { preset in
                        Menu(preset.name) {
                            Button("Áp dụng") { onApplyUserPreset(preset) }
                            Button("Xoá preset") { onDeleteUserPreset(preset) }
                        }
                    }
                    Divider()
                    Button("Lưu thiết lập hiện tại thành preset…", action: onSavePreset)
                } label: {
                    Label("Preset", systemImage: "star")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.text)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Preset màu của tôi")
                Spacer()
                Button("Đặt lại", action: onReset)
                    .buttonStyle(StudioToolbarButtonStyle())
            }
        }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 8) {
            label("BỘ LỌC")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 8) {
                presetCell(key: nil, title: "Gốc")
                ForEach(PhotoPreset.all) { preset in presetCell(key: preset.key, title: preset.title) }
            }
            if photo.preset != nil {
                PhotoSlider(title: "Cường độ", value: photo.presetAmount, range: 0...1, neutral: 1,
                            display: { String(format: "%.0f%%", $0 * 100) }) { value in
                    update("presetAmount") { $0.presetAmount = value }
                }
            }
        }
    }

    private func presetCell(key: String?, title: String) -> some View {
        let selected = photo.preset == key
        return Button {
            update(nil) { $0.preset = key; $0.presetAmount = 1 }
        } label: {
            VStack(spacing: 3) {
                Group {
                    if let image = presetThumbnails[key ?? "none"] {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        StudioPalette.fill
                    }
                }
                .frame(height: 46)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(selected ? TransToolsTheme.accent : Color.clear, lineWidth: 2))
                Text(title)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? StudioPalette.text : StudioPalette.secondaryText)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func slider(_ title: String, _ key: WritableKeyPath<PhotoAdjust, Double>, _ range: ClosedRange<Double> = -1...1,
                        display: @escaping (Double) -> String = { String(format: "%+.0f", $0 * 100) }) -> some View {
        PhotoSlider(title: title, value: photo.adjust[keyPath: key], range: range, display: display) { value in
            update(title) { $0.adjust[keyPath: key] = value }
        }
    }

    private var curves: some View {
        let channels: [(String, WritableKeyPath<ToneCurves, [Double]>, Color)] =
            [("RGB", \.rgb, .primary), ("R", \.red, .red), ("G", \.green, .green), ("B", \.blue, .blue)]
        let channel = channels[curveChannel]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(channels.indices, id: \.self) { index in
                    Chip(title: channels[index].0, selected: curveChannel == index) { curveChannel = index }
                }
            }
            CurvesView(values: photo.curves[keyPath: channel.1], tint: channel.2) { values in
                update("curve-\(curveChannel)") { $0.curves[keyPath: channel.1] = values }
            }
            HStack {
                Spacer()
                Button("Đặt lại") { update(nil) { $0.curves = ToneCurves() } }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(StudioPalette.secondaryText)
                    .help("Đặt lại đường cong về mặc định")
            }
        }
    }

    private var hsl: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(HSLColor.allCases) { color in
                    Button {
                        band = color
                    } label: {
                        Circle()
                            .fill(Color(hue: color.hue / 360, saturation: 0.8, brightness: 0.9))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(StudioPalette.text, lineWidth: band == color ? 2 : 0))
                            .overlay(alignment: .topTrailing) {
                                if !photo.hsl[color.rawValue].isNeutral {
                                    Circle().fill(StudioPalette.text).frame(width: 5, height: 5)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .help(color.title)
                }
            }
            let current = photo.hsl[band.rawValue]
            PhotoSlider(title: "Sắc độ · \(band.title)", value: current.hue) { value in update("hsl-h-\(band.rawValue)") { $0.hsl[band.rawValue].hue = value } }
            PhotoSlider(title: "Bão hoà", value: current.saturation) { value in update("hsl-s-\(band.rawValue)") { $0.hsl[band.rawValue].saturation = value } }
            PhotoSlider(title: "Độ sáng", value: current.lightness) { value in update("hsl-l-\(band.rawValue)") { $0.hsl[band.rawValue].lightness = value } }
        }
    }
}

// MARK: - Masks tab

struct BrushSettings: Equatable {
    var size = 0.04
    var erase = false
}

struct MaskInspector: View {
    let photo: PhotoEdits
    let update: PhotoUpdate
    @Binding var selected: UUID?
    @Binding var brush: BrushSettings
    var detecting: Bool
    var showOverlay: Binding<Bool>

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Menu {
                ForEach(MaskKind.allCases) { kind in
                    Button {
                        let local = LocalAdjustment(kind: kind)
                        update(nil) { $0.masks.append(local) }
                        selected = local.id
                    } label: {
                        Label(kind.title, systemImage: kind.icon)
                    }
                }
            } label: {
                Label("Thêm vùng", systemImage: "plus.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioPalette.text)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if photo.masks.isEmpty {
                Text("Thêm một vùng để chỉnh riêng: Chủ thể và Người được nhận diện tự động; Cọ, Dải chuyển, Vùng tròn do bạn vẽ trên ảnh.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 2) {
                ForEach(photo.masks) { local in
                    HStack(spacing: 8) {
                        Button {
                            update(nil) { edits in
                                if let i = edits.masks.firstIndex(where: { $0.id == local.id }) { edits.masks[i].enabled.toggle() }
                            }
                        } label: {
                            Image(systemName: local.enabled ? "eye" : "eye.slash")
                                .font(.system(size: 11))
                                .foregroundStyle(StudioPalette.secondaryText)
                        }
                        .buttonStyle(.plain)
                        Image(systemName: local.kind.icon).font(.system(size: 11)).foregroundStyle(TransToolsTheme.accent)
                        Text(local.name)
                            .font(.system(size: 12, weight: selected == local.id ? .semibold : .regular))
                            .foregroundStyle(StudioPalette.text)
                        Spacer()
                        Button {
                            update(nil) { $0.masks.removeAll { $0.id == local.id } }
                            if selected == local.id { selected = nil }
                        } label: {
                            Image(systemName: "trash").font(.system(size: 10.5)).foregroundStyle(StudioPalette.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .help("Xoá vùng")
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(selected == local.id ? TransToolsTheme.accent.opacity(0.18) : StudioPalette.fill.opacity(0.5),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { selected = local.id }
                }
            }

            if let local = photo.masks.first(where: { $0.id == selected }) {
                editor(local)
            }
        }
    }

    private func changer(_ id: UUID) -> (String, @escaping (inout LocalAdjustment) -> Void) -> Void {
        { key, body in
            update("mask-\(key)-\(id)") { edits in
                if let i = edits.masks.firstIndex(where: { $0.id == id }) { body(&edits.masks[i]) }
            }
        }
    }

    @ViewBuilder
    private func editor(_ local: LocalAdjustment) -> some View {
        let change = changer(local.id)
        Rectangle().fill(StudioPalette.hairline).frame(height: 1)
        if local.kind.isSmart && detecting {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Đang nhận diện \(local.kind.title.lowercased())…").font(.system(size: 11.5)).foregroundStyle(StudioPalette.secondaryText)
            }
        }
        switch local.kind {
        case .sky, .faces, .darkAreas:
            Text(local.kind == .darkAreas
                 ? "Những vùng tối nằm ở chỗ mắt nhìn vào (chủ thể, khuôn mặt). Tô thêm hoặc tẩy bớt nếu cần."
                 : local.kind == .sky
                 ? "Bầu trời được ước lượng theo màu và vị trí. Nếu chưa khớp, kéo trên ảnh để tô thêm hoặc chọn Tẩy để bớt."
                 : "Vùng quanh các khuôn mặt nhận diện được. Kéo trên ảnh để tô thêm hoặc bớt.")
                .font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                Chip(title: "Tô thêm", selected: !brush.erase) { brush.erase = false }
                Chip(title: "Tẩy", selected: brush.erase) { brush.erase = true }
            }
            PhotoSlider(title: "Cỡ cọ", value: brush.size, range: 0.005...0.15, neutral: 0.04,
                        display: { String(format: "%.0f", $0 * 1000) }) { brush.size = $0 }
        case .brush:
            HStack(spacing: 4) {
                Chip(title: "Vẽ thêm", selected: !brush.erase) { brush.erase = false }
                Chip(title: "Tẩy", selected: brush.erase) { brush.erase = true }
            }
            PhotoSlider(title: "Cỡ cọ", value: brush.size, range: 0.005...0.15, neutral: 0.04,
                        display: { String(format: "%.0f", $0 * 1000) }) { brush.size = $0 }
            Text("Kéo trên ảnh để tô vùng.").font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
        case .linear:
            Text("Kéo trên ảnh: điểm bắt đầu nhận hiệu ứng đầy đủ, điểm kết thúc không còn hiệu ứng.")
                .font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText).fixedSize(horizontal: false, vertical: true)
        case .radial:
            Text("Kéo trên ảnh từ tâm ra ngoài để đặt vùng tròn.")
                .font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
        default:
            EmptyView()
        }
        HStack {
            Text("Đảo vùng").font(.system(size: 11.5)).foregroundStyle(StudioPalette.text)
            Spacer()
            Toggle("", isOn: Binding(get: { local.invert }, set: { value in change("invert") { $0.invert = value } }))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
        HStack {
            Text("Hiện vùng (lớp đỏ)").font(.system(size: 11.5)).foregroundStyle(StudioPalette.text)
            Spacer()
            Toggle("", isOn: showOverlay).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
        PhotoSlider(title: "Độ mềm viền", value: local.feather, range: 0...1, neutral: 0.3, display: { String(format: "%.0f%%", $0 * 100) }) { value in
            change("feather") { $0.feather = value }
        }
        label("CHỈNH TRONG VÙNG")
        Group {
            localSlider("Phơi sáng", \.exposure, local, -3...3, change) { String(format: "%+.2f", $0) }
            localSlider("Tương phản", \.contrast, local, -1...1, change)
            localSlider("Vùng sáng", \.highlights, local, -1...1, change)
            localSlider("Vùng tối", \.shadows, local, -1...1, change)
            localSlider("Nhiệt độ", \.temperature, local, -100...100, change) { String(format: "%+.0f", $0) }
            localSlider("Bão hoà", \.saturation, local, -1...1, change)
            localSlider("Clarity", \.clarity, local, 0...1, change)
            localSlider("Độ nét", \.sharpness, local, 0...1, change)
        }
    }

    private func localSlider(_ title: String, _ key: WritableKeyPath<PhotoAdjust, Double>, _ local: LocalAdjustment, _ range: ClosedRange<Double>,
                             _ change: @escaping (String, @escaping (inout LocalAdjustment) -> Void) -> Void,
                             display: @escaping (Double) -> String = { String(format: "%+.0f", $0 * 100) }) -> some View {
        PhotoSlider(title: title, value: local.adjust[keyPath: key], range: range, display: display) { value in
            change(title) { $0.adjust[keyPath: key] = value }
        }
    }
}

// MARK: - Cutout tab

struct CutoutInspector: View {
    let photo: PhotoEdits
    let update: PhotoUpdate
    var detecting: Bool
    var foundSubject: Bool?
    @Binding var refining: Bool
    @Binding var brush: BrushSettings
    let onCopySubject: () -> Void

    var body: some View {
        let cutout = photo.cutout
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Xoá phông").font(.system(size: 13, weight: .semibold)).foregroundStyle(StudioPalette.text)
                    Text("Tách chủ thể ngay trên máy, không gửi ảnh đi đâu.")
                        .font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { cutout.enabled }, set: { value in update(nil) { $0.cutout.enabled = value } }))
                    .toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
            if detecting {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Đang nhận diện chủ thể…").font(.system(size: 11.5)).foregroundStyle(StudioPalette.secondaryText)
                }
            } else if cutout.enabled, foundSubject == false {
                Text("Không tìm thấy chủ thể rõ ràng trong ảnh này. Thử ảnh có người, con vật hoặc đồ vật nổi bật.")
                    .font(.system(size: 11.5)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if cutout.enabled {
                label("NỀN MỚI")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 2), spacing: 4) {
                    ForEach(CutoutSettings.Background.allCases) { option in
                        Chip(title: option.title, selected: cutout.background == option) { update(nil) { $0.cutout.background = option } }
                    }
                }
                switch cutout.background {
                case .color:
                    HStack(spacing: 6) {
                        ForEach(["#FFFFFF", "#0F172A", "#F3E8D7", "#DCEBFF", "#E8F5E9", "#FDE2E4"], id: \.self) { hex in
                            Button { update(nil) { $0.cutout.colorHex = hex } } label: {
                                Circle().fill(AnnotationColorPalette.color(from: hex)).frame(width: 20, height: 20)
                                    .overlay(Circle().strokeBorder(cutout.colorHex == hex ? StudioPalette.text : StudioPalette.hairline, lineWidth: cutout.colorHex == hex ? 2 : 1))
                            }
                            .buttonStyle(.plain)
                        }
                        ColorPicker("", selection: Binding(
                            get: { AnnotationColorPalette.color(from: cutout.colorHex) },
                            set: { color in update("cutout-color") { $0.cutout.colorHex = NSColor(color).hexString } }
                        ), supportsOpacity: false)
                        .labelsHidden()
                    }
                case .blur:
                    PhotoSlider(title: "Độ mờ nền", value: cutout.blur, range: 0...1, neutral: 0.5, display: { String(format: "%.0f%%", $0 * 100) }) { value in
                        update("cutout-blur") { $0.cutout.blur = value }
                    }
                case .gradient:
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 6), count: 6), alignment: .leading, spacing: 6) {
                        ForEach(StudioLook.gradients, id: \.key) { gradient in
                            let (a, b) = StudioLook.nsColors(gradient.key)
                            Button { update(nil) { $0.cutout.gradient = gradient.key } } label: {
                                LinearGradient(colors: [Color(nsColor: a), Color(nsColor: b)], startPoint: .bottomLeading, endPoint: .topTrailing)
                                    .frame(width: 26, height: 26)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(StudioPalette.text, lineWidth: cutout.gradient == gradient.key ? 2 : 0))
                            }
                            .buttonStyle(.plain)
                            .help(gradient.title)
                        }
                    }
                case .transparent:
                    Text("Xuất PNG để giữ nền trong suốt.").font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
                }
                HStack {
                    Text("Bóng đổ dưới chủ thể").font(.system(size: 11.5)).foregroundStyle(StudioPalette.text)
                    Spacer()
                    Toggle("", isOn: Binding(get: { cutout.shadow }, set: { value in update(nil) { $0.cutout.shadow = value } }))
                        .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                }
                label("VIỀN")
                PhotoSlider(title: "Độ mềm", value: cutout.feather, range: 0...1, neutral: 0.15, display: { String(format: "%.0f%%", $0 * 100) }) { value in
                    update("cutout-feather") { $0.cutout.feather = value }
                }
                PhotoSlider(title: "Co / giãn", value: cutout.expand) { value in update("cutout-expand") { $0.cutout.expand = value } }
                HStack {
                    Text("Tinh chỉnh bằng cọ").font(.system(size: 11.5)).foregroundStyle(StudioPalette.text)
                    Spacer()
                    Toggle("", isOn: $refining).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                }
                if refining {
                    HStack(spacing: 4) {
                        Chip(title: "Giữ thêm", selected: !brush.erase) { brush.erase = false }
                        Chip(title: "Xoá bớt", selected: brush.erase) { brush.erase = true }
                    }
                    PhotoSlider(title: "Cỡ cọ", value: brush.size, range: 0.005...0.15, neutral: 0.04, display: { String(format: "%.0f", $0 * 1000) }) { brush.size = $0 }
                    if !cutout.strokes.isEmpty {
                        Button("Bỏ nét cọ") { update(nil) { $0.cutout.strokes = [] } }
                            .buttonStyle(StudioToolbarButtonStyle())
                            .help("Bỏ các nét cọ tinh chỉnh viền chủ thể")
                    }
                }
                Button(action: onCopySubject) {
                    Label("Chép chủ thể", systemImage: "doc.on.doc")
                }
                .buttonStyle(StudioToolbarButtonStyle())
                .help("Sao chép chủ thể (PNG trong suốt)")
            }
        }
    }
}

extension NSColor {
    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#FFFFFF" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

// MARK: - Smart suggestions

/// Top of the Điều chỉnh tab: what the photo contains, auto enhance and one-click fixes.
struct SmartSuggestionsPanel: View {
    let photo: PhotoEdits
    let insights: PhotoInsights?
    let analyzing: Bool
    let planning: Bool
    let onSmartEdit: () -> Void
    let onSmartChange: (_ key: String?, _ change: @escaping (inout SmartEditState) -> Void) -> Void
    let onSmartRemove: () -> Void
    let onSuggestion: (SmartSuggestion) -> Void
    /// "Xoá người qua đường (2)" when the photo has distractions to remove.
    var eraseSuggestion: String?
    var onEraseSuggestion: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("THÔNG MINH")
            HStack(alignment: .top, spacing: 6) {
                if analyzing && insights == nil {
                    ProgressView().controlSize(.small)
                    Text("Đang phân tích ảnh…")
                } else {
                    Image(systemName: "eye").foregroundStyle(TransToolsTheme.accent)
                    Text("Nhận diện: " + (insights?.summary ?? "—"))
                }
            }
            .font(.system(size: 11.5))
            .foregroundStyle(StudioPalette.text)
            .fixedSize(horizontal: false, vertical: true)

            if let smart = photo.smartEdit {
                smartCard(smart)
            } else {
                Button(action: onSmartEdit) {
                    HStack(spacing: 6) {
                        if planning { ProgressView().controlSize(.small) } else { Image(systemName: "wand.and.stars") }
                        Text(planning ? "Đang hiểu ảnh…" : "Chỉnh thông minh")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioToolbarButtonStyle(prominent: true))
                .disabled(insights == nil || planning)
                .help("Hiểu ảnh ngay trên máy (Apple Intelligence trên macOS 27 trở lên, nếu không thì Vision), nhận ra vùng tối nào cần sáng, vùng nào giữ chiều sâu, rồi chỉnh màu. Mọi bước đều tắt được.")
            }

            if let eraseSuggestion {
                Button(action: onEraseSuggestion) {
                    HStack(spacing: 6) {
                        Image(systemName: "eraser").font(.system(size: 11, weight: .semibold)).foregroundStyle(StudioPalette.cut)
                        Text(eraseSuggestion).font(.system(size: 11.5, weight: .medium)).foregroundStyle(StudioPalette.text)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(StudioPalette.secondaryText)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .background(StudioPalette.cut.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Mở tab Xoá để xem từng gợi ý và xoá")
            }

            let suggestions = insights.map(SmartSuggestion.suggestions(for:)) ?? []
            if !suggestions.isEmpty {
                let columnCount = suggestions.count == 3 ? 3 : 2
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: columnCount), spacing: 5) {
                    ForEach(suggestions) { suggestion in
                        let applied = suggestion.isApplied(photo)
                        Button { onSuggestion(suggestion) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: applied ? "checkmark.circle.fill" : suggestion.icon)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(applied ? TransToolsTheme.accent : StudioPalette.text)
                                Text(suggestion.title)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(StudioPalette.text)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                            }
                            .padding(.horizontal, 5)
                            .frame(maxWidth: .infinity)
                            .frame(height: 26)
                            .background(applied ? TransToolsTheme.accent.opacity(0.18) : StudioPalette.fill,
                                        in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(suggestion.help + (applied && suggestion.maskName == nil && suggestion.id != "blur-background" ? " · Đã áp dụng (⌘Z để hoàn tác)" : ""))
                    }
                }
            }
            Rectangle().fill(StudioPalette.hairline).frame(height: 1)
        }
    }

    @ViewBuilder
    private func smartCard(_ smart: SmartEditState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: smart.source == .vision ? "cpu" : "apple.intelligence")
                Text(smart.sourceTitle)
                Spacer()
                if planning {
                    ProgressView().controlSize(.mini)
                } else {
                    Button(action: onSmartEdit) { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain)
                        .help("Phân tích và chỉnh lại")
                    Button(action: onSmartRemove) { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .foregroundStyle(StudioPalette.secondaryText)
                        .help("Bỏ chỉnh thông minh (⌘Z để lấy lại)")
                }
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(TransToolsTheme.accent)

            if !smart.summary.isEmpty {
                Text(smart.summary).font(.system(size: 12, weight: .semibold)).foregroundStyle(StudioPalette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !smart.intent.isEmpty {
                Text(smart.intent).font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let before = smart.scoreBefore, let after = smart.scoreAfter {
                Text("Điểm thẩm mỹ \(String(format: "%.2f", before)) → \(String(format: "%.2f", after))")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(after >= before ? Color.green.opacity(0.9) : StudioPalette.secondaryText)
                    .help("Vision chấm điểm ảnh trước và sau khi chỉnh (cao hơn là đẹp hơn)")
            }

            if let alternatives = smart.alternatives, alternatives.count > 1 {
                HStack(spacing: 3) {
                    ForEach(alternatives, id: \.style) { alt in
                        let style = GradeStyle(rawValue: alt.style ?? "")
                        let selected = alt.style == smart.style
                        Button {
                            onSmartChange("style") { state in
                                let keepAlternatives = state.alternatives
                                state = alt
                                state.alternatives = keepAlternatives
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(selected ? Color.white : styleDotColor(style))
                                    .frame(width: 5.5, height: 5.5)
                                Text(style?.title ?? alt.style ?? "")
                                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Color.white : StudioPalette.text)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.80)
                            }
                            .padding(.horizontal, 3)
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                            .background(
                                selected ? TransToolsTheme.accent.opacity(0.92) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(style.map { "\($0.title) · \($0.hint)" } ?? "")
                    }
                }
                .padding(2.5)
                .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            }

            VStack(spacing: 2) {
                ForEach(smart.steps) { step in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(get: { step.enabled }, set: { value in
                            onSmartChange(nil) { state in
                                if let i = state.steps.firstIndex(where: { $0.id == step.id }) { state.steps[i].enabled = value }
                            }
                        }))
                        .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                        VStack(alignment: .leading, spacing: 1) {
                            Text(step.title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(StudioPalette.text)
                            if !step.reason.isEmpty {
                                Text(step.reason).font(.system(size: 10)).foregroundStyle(StudioPalette.secondaryText).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                if smart.steps.isEmpty {
                    Text("Ảnh đã cân bằng, không cần chỉnh thêm.").font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
                }
            }

            PhotoSlider(title: "Mức độ", value: smart.strength, range: 0...1, neutral: 1,
                        display: { String(format: "%.0f%%", $0 * 100) }) { value in
                onSmartChange("strength") { $0.strength = value }
            }
        }
        .padding(10)
        .background(StudioPalette.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func styleDotColor(_ style: GradeStyle?) -> Color {
        switch style {
        case .natural: return Color.green.opacity(0.85)
        case .clean: return Color.cyan.opacity(0.85)
        case .cinematic: return Color.indigo.opacity(0.9)
        case .warm: return Color.orange.opacity(0.9)
        case .none: return StudioPalette.secondaryText
        }
    }
}
