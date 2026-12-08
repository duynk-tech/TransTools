import SwiftUI

/// Reel timeline: ruler, clips (thumbnails, trim edges, drag to reorder), text and music
/// lanes, and the playhead. Click the ruler to seek.
struct ReelTimelineView: View {
    @ObservedObject var model: ReelEditorModel
    @Binding var zoom: Double
    @State private var trimStart: (id: UUID, inPoint: Double, outPoint: Double)?
    @State private var dragging: (id: UUID, offset: CGFloat)?
    @State private var layerDrag: (id: UUID, start: Double, input: Double, output: Double)?
    @State private var textDrag: (id: UUID, start: Double, duration: Double)?
    @State private var musicDrag: (start: Double, end: Double)?
    @State private var transitionPopoverClipID: UUID?
    @GestureState private var activeTimelineDrag = false

    private let laneInset: CGFloat = 12
    private let clipHeight: CGFloat = 62
    private let laneHeight: CGFloat = 24

    var body: some View {
        GeometryReader { proxy in
            let fit = max(8, (proxy.size.width - laneInset * 2) / max(model.timelineDuration, 1))
            let pps = fit * zoom
            let width = max(proxy.size.width, CGFloat(model.timelineDuration) * pps + laneInset * 2 + 140)
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                ZStack(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 6) {
                        ruler(pps: pps, width: width)
                        clipLane(pps: pps)
                        ForEach(model.project.effectiveOverlays) { layer in
                            timedLayer(id: layer.id, title: layer.clip.displayFileName, start: layer.start,
                                       input: layer.clip.inPoint, output: layer.clip.outPoint, speed: layer.clip.speed, locked: layer.clip.locked, pps: pps, voice: false)
                        }
                        textLane(pps: pps)
                        ForEach(model.project.voiceovers) { layer in
                            timedLayer(id: layer.id, title: (layer.role == .music ? "♫ " : "") + layer.audio.displayTitle, start: layer.start,
                                       input: layer.audio.startOffset, output: layer.audio.endOffset ?? model.duration, speed: 1, locked: layer.audio.locked, pps: pps, voice: true)
                        }
                        musicLane(pps: pps)
                    }
                    .padding(.vertical, 6)
                    playhead(pps: pps)
                }
                .frame(width: width, alignment: .topLeading)
            }
        }
        .background(StudioPalette.panel)
        .onChange(of: activeTimelineDrag) { _, isActive in
            if !isActive {
                trimStart = nil
                dragging = nil
                layerDrag = nil
                textDrag = nil
                musicDrag = nil
                model.endTimelineGesture()
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return !urls.isEmpty
        }
    }

    private func x(_ time: Double, _ pps: CGFloat) -> CGFloat { laneInset + CGFloat(time) * pps }

    // MARK: Ruler

    private func ruler(pps: CGFloat, width: CGFloat) -> some View {
        let step: Double = pps > 60 ? 1 : pps > 25 ? 2 : pps > 10 ? 5 : 10
        let count = Int((Double(width - laneInset) / Double(pps)) / step) + 1
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(0..<max(count, 1), id: \.self) { i in
                let t = Double(i) * step
                VStack(alignment: .leading, spacing: 1) {
                    Rectangle().fill(StudioPalette.secondaryText.opacity(0.5)).frame(width: 1, height: 6)
                    Text(Self.label(t)).font(.system(size: 9, weight: .medium).monospacedDigit()).foregroundStyle(StudioPalette.secondaryText)
                }
                .offset(x: x(t, pps))
            }
        }
        .frame(height: 20)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
            let raw = Double((value.location.x - laneInset) / pps)
            let snapped = snapTime(raw, pps: pps)
            model.seek(to: snapped)
        })
        .help("Bấm hoặc kéo để tua (tự bắt dính)")
    }

    static func label(_ t: Double) -> String {
        let s = Int(t.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Clips

    private func clipLane(pps: CGFloat) -> some View {
        let starts = model.project.clipStarts
        let totalEnd = model.project.clips.isEmpty ? 0 : (starts.last ?? 0) + (model.project.clips.last?.outputDuration ?? 0)
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(height: clipHeight)
            ForEach(Array(model.project.clips.enumerated()), id: \.element.id) { index, clip in
                clipView(clip, index: index, pps: pps)
                    .offset(x: x(starts[index], pps) + (dragging?.id == clip.id ? dragging!.offset : 0))
                    .zIndex(dragging?.id == clip.id ? 2 : model.selectedClip == clip.id ? 1 : 0)
            }
            // Interactive transition buttons between consecutive clips
            ForEach(Array(model.project.clips.enumerated()), id: \.element.id) { index, clip in
                if index > 0 && dragging == nil {
                    transitionButton(clip, index: index)
                        .offset(x: x(starts[index], pps) - 10, y: clipHeight / 2 - 10)
                        .zIndex(3)
                }
            }
            // "+ Thêm ảnh" quick button right after the last clip
            Button {
                model.chooseMedia()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Thêm ảnh")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(StudioPalette.text)
                .frame(width: 96, height: clipHeight)
                .background(StudioPalette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
            }
            .buttonStyle(.plain)
            .offset(x: x(totalEnd, pps) + 6)
            .help("Bấm để thêm ảnh hoặc video vào cuối Reel")
        }
    }

    private func transitionButton(_ clip: ReelClip, index: Int) -> some View {
        let isCut = clip.transition == .cut
        return Button {
            model.selectedClip = clip.id
            model.selectedText = nil
            model.selectedLayer = nil
            transitionPopoverClipID = (transitionPopoverClipID == clip.id) ? nil : clip.id
        } label: {
            Image(systemName: isCut ? "arrow.left.and.right" : clip.transition.icon)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(isCut ? Color.white.opacity(0.85) : Color.black)
                .frame(width: 20, height: 20)
                .background(
                    isCut ? Color.black.opacity(0.72) : StudioPalette.trim,
                    in: Circle()
                )
                .overlay(
                    Circle().strokeBorder(isCut ? Color.white.opacity(0.35) : Color.white, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .help("Chuyển cảnh vào clip #\(index + 1): \(clip.transition.title) — bấm để đổi nhanh")
        .popover(isPresented: Binding(
            get: { transitionPopoverClipID == clip.id },
            set: { if !$0 && transitionPopoverClipID == clip.id { transitionPopoverClipID = nil } }
        )) {
            transitionPopoverContent(for: clip)
        }
    }

    private func transitionPopoverContent(for clip: ReelClip) -> some View {
        let currentClip = model.project.clips.first(where: { $0.id == clip.id }) ?? clip
        let currentDur = currentClip.transitionDuration ?? max(0.25, currentClip.transition.defaultDuration)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Label("Hiệu ứng chuyển cảnh", systemImage: "sparkles.rectangle.stack.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(StudioPalette.text)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 4)
                Button("Phối tự động") {
                    model.applySmartTransitions(mode: "auto")
                }
                .buttonStyle(StudioToolbarButtonStyle())
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .help("Tự động phối chuyển cảnh đa dạng cho toàn bộ Reel")
                Button("Áp cho tất cả") {
                    for other in model.project.clips.dropFirst() {
                        model.update(other.id) {
                            $0.transition = currentClip.transition
                            $0.transitionDuration = currentClip.transitionDuration
                        }
                    }
                    model.exportMessage = "✓ Đã áp dụng chuyển cảnh '\(currentClip.transition.title)' cho toàn bộ clip"
                }
                .buttonStyle(StudioToolbarButtonStyle())
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }

            ForEach(ReelClip.TransitionCategory.allCases) { category in
                VStack(alignment: .leading, spacing: 5) {
                    Text(category.rawValue)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(StudioPalette.secondaryText)
                    let items = ReelClip.Transition.allCases.filter { $0.category == category }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(items) { tr in
                            let active = currentClip.transition == tr
                            Button {
                                model.update(clip.id) {
                                    $0.transition = tr
                                    if $0.transitionDuration == nil && tr != .cut {
                                        $0.transitionDuration = tr.defaultDuration
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: tr.icon)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(active ? StudioPalette.trim : StudioPalette.secondaryText)
                                    Text(tr.title)
                                        .font(.system(size: 10.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? StudioPalette.text : StudioPalette.text.opacity(0.88))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.9)
                                }
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .padding(.horizontal, 5)
                                .background(active ? StudioPalette.trim.opacity(0.24) : StudioPalette.raised, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(active ? StudioPalette.trim : StudioPalette.hairline, lineWidth: active ? 1.2 : 0.7)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if currentClip.transition != .cut {
                Divider().overlay(StudioPalette.hairline)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Thời lượng chuyển cảnh")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(StudioPalette.text)
                        Spacer()
                        Text(String(format: "%.2f s", currentDur))
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(StudioPalette.trim)
                    }
                    Slider(
                        value: Binding(
                            get: { currentDur },
                            set: { val in model.update(clip.id) { $0.transitionDuration = val } }
                        ),
                        in: 0.15...1.20
                    )
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .frame(width: 368)
        .studioPopoverSurface()
    }

    private func clipView(_ clip: ReelClip, index: Int, pps: CGFloat) -> some View {
        let width = max(28, CGFloat(clip.outputDuration) * pps)
        let selected = model.selectedClip == clip.id
        let images = model.thumbnails[clip.id] ?? []
        return ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                ForEach(Array(images.prefix(max(1, Int(width / 44))).enumerated()), id: \.offset) { _, image in
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: width / CGFloat(max(1, min(images.count, Int(width / 44)))), height: clipHeight)
                        .clipped()
                }
            }
            .frame(width: width, height: clipHeight, alignment: .leading)
            .background(StudioPalette.raised)
            .clipped()
            .task {
                if images.isEmpty { model.reloadThumbnail(for: clip) }
            }

            HStack(spacing: 4) {
                Image(systemName: clip.kind == .photo ? "photo" : "film")
                if clip.subjectLock { Image(systemName: "scope").foregroundStyle(StudioPalette.trim) }
                if clip.parallaxDepth { Image(systemName: "cube.transparent.fill").foregroundStyle(.cyan) }
                if clip.speed != 1 { Text(String(format: "%.2g×", clip.speed)) }
                if model.analysing.contains(clip.id) { ProgressView().controlSize(.mini) }
            }
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Color.black.opacity(0.55), in: Capsule())
            .padding(4)
        }
        .frame(width: width, height: clipHeight)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(selected ? StudioPalette.trim : Color.white.opacity(0.12), lineWidth: selected ? 2 : 1)
        )
        .overlay(alignment: .leading) { if selected && clip.kind == .video { trimHandle(clip, leading: true, pps: pps, barWidth: width) } }
        .overlay(alignment: .trailing) { if selected { trimHandle(clip, leading: false, pps: pps, barWidth: width) } }
        .contentShape(Rectangle())
        .onTapGesture { model.selectedClip = clip.id; model.selectedText = nil; model.selectedLayer = nil }
        .gesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .global)
                .updating($activeTimelineDrag) { _, state, _ in state = true }
                .onChanged { value in
                    model.selectedClip = clip.id; model.selectedText = nil
                    guard !clip.locked, model.beginTimelineGesture() else { return }
                    dragging = (clip.id, value.translation.width)
                }
                .onEnded { value in
                    defer { dragging = nil; model.endTimelineGesture() }
                    guard !clip.locked, dragging != nil else { return }
                    let dropX = x(model.project.clipStarts[index], pps) + value.translation.width + width / 2
                    let starts = model.project.clipStarts
                    var target = model.project.clips.indices.filter { x(starts[$0] + model.project.clips[$0].outputDuration / 2, pps) < dropX }.count
                    if target > index { target -= 1 }
                    if target != index { withAnimation(.easeOut(duration: 0.15)) { model.move(clip.id, to: target) } }
                }
        )
        .help(clip.url.lastPathComponent)
    }

    private func trimHandle(_ clip: ReelClip, leading: Bool, pps: CGFloat, barWidth: CGFloat) -> some View {
        let isNarrow = barWidth < 44
        return RoundedRectangle(cornerRadius: 3)
            .fill(StudioPalette.trim)
            .frame(width: isNarrow ? 5 : 7, height: clipHeight - 8)
            .overlay(Capsule().fill(Color.black.opacity(0.5)).frame(width: 1.5, height: 16))
            .padding(.horizontal, isNarrow ? 0 : 1)
            .contentShape(Rectangle().inset(by: isNarrow ? -1 : -3))
            .highPriorityGesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($activeTimelineDrag) { _, state, _ in state = true }
                    .onChanged { value in
                        guard !clip.locked, model.beginTimelineGesture() else { return }
                        if trimStart?.id != clip.id { trimStart = (clip.id, clip.inPoint, clip.outPoint) }
                        guard let base = trimStart else { return }
                        let delta = Double(value.translation.width / pps) * clip.speed
                        let clipIdx = model.project.clips.firstIndex(where: { $0.id == clip.id }) ?? 0
                        let clipStart = model.project.clipStarts.indices.contains(clipIdx) ? model.project.clipStarts[clipIdx] : 0
                        model.update(clip.id) { c in
                            if leading {
                                let targetIn = min(max(0, base.inPoint + delta), c.outPoint - 0.15)
                                c.inPoint = targetIn
                            } else {
                                let limit = c.kind == .photo ? 30 : model.sourceDuration(c) ?? base.outPoint
                                var rawOut = max(c.inPoint + 0.15, min(limit, base.outPoint + delta))
                                // Magnetic Beat Snap on timeline when trimming clip end
                                let timelineEnd = clipStart + (rawOut - c.inPoint) / max(c.speed, 0.1)
                                let snappedEnd = snapTime(timelineEnd, pps: pps)
                                if abs(snappedEnd - timelineEnd) > 0.0001 {
                                    let snappedOut = c.inPoint + (snappedEnd - clipStart) * max(c.speed, 0.1)
                                    rawOut = max(c.inPoint + 0.15, min(limit, snappedOut))
                                }
                                c.outPoint = rawOut
                            }
                        }
                    }
                    .onEnded { _ in trimStart = nil; model.endTimelineGesture() }
            )
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .help(leading ? "Kéo để cắt đầu clip" : "Kéo để cắt cuối clip (tự hít theo nhịp Beat)")
    }

    static func transitionIcon(_ transition: ReelClip.Transition) -> String {
        transition.icon
    }

    // MARK: Text and music

    private func snapTime(_ raw: Double, pps: CGFloat) -> Double {
        guard model.snapping else { return max(0, raw) }
        let threshold = Double(8.0 / max(pps, 1))
        var candidates: [Double] = [0, model.currentTime, model.duration] + model.musicBeats
        let starts = model.project.clipStarts
        for (idx, start) in starts.enumerated() where model.project.clips.indices.contains(idx) {
            candidates.append(start)
            candidates.append(start + model.project.clips[idx].outputDuration)
        }
        for text in model.project.texts {
            candidates.append(text.start)
            candidates.append(text.start + text.duration)
        }
        if let best = candidates.min(by: { abs($0 - raw) < abs($1 - raw) }), abs(best - raw) <= threshold {
            return max(0, best)
        }
        return max(0, raw)
    }

    private func textLaneColor(for text: ReelText) -> Color {
        if text.stickerPath != nil { return Color.pink }
        switch text.template {
        case .hook: return Color.orange
        case .tiktok: return Color(red: 0.996, green: 0.173, blue: 0.333)
        case .label: return Color(red: 0.95, green: 0.72, blue: 0.05)
        case .neon: return Color.cyan
        case .pop3d: return Color.purple
        case .cinema: return Color.indigo
        case .minimal, .caption: return StudioPalette.subtitle
        }
    }

    private func textLane(pps: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            laneBackground(icon: "textformat", empty: model.project.texts.isEmpty ? "Chưa có chữ / nhãn" : nil)
            ForEach(model.project.texts) { text in
                let selected = model.selectedText == text.id
                let width = max(34, CGFloat(text.duration) * pps)
                let isNarrow = width < 48
                let tint = textLaneColor(for: text)
                let labelTitle = text.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (text.stickerPath != nil ? "Sticker ảnh" : (text.iconSymbol ?? "Biểu tượng"))
                    : text.text

                HStack(spacing: 4) {
                    if let sym = text.iconSymbol, !sym.isEmpty {
                        if NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil {
                            Image(systemName: sym).font(.system(size: 9.5, weight: .bold))
                        } else {
                            Text(sym).font(.system(size: 10))
                        }
                    } else if text.stickerPath != nil {
                        Image(systemName: "sparkles").font(.system(size: 9.5, weight: .bold))
                    }
                    Text(labelTitle)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, selected ? 8 : 6)
                .frame(width: width, height: laneHeight, alignment: .leading)
                .background(tint.opacity(selected ? 0.88 : 0.58), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(selected ? Color.white : Color.white.opacity(0.18), lineWidth: selected ? 1.5 : 0.8)
                )
                .overlay(alignment: .leading) {
                    if selected {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.white)
                            .frame(width: 4, height: laneHeight - 6)
                            .padding(.leading, 1)
                            .contentShape(Rectangle().inset(by: isNarrow ? -1 : -3))
                            .highPriorityGesture(
                                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                    .updating($activeTimelineDrag) { _, state, _ in state = true }
                                    .onChanged { value in
                                        guard model.beginTimelineGesture() else { return }
                                        if textDrag?.id != text.id { textDrag = (text.id, text.start, text.duration) }
                                        guard let base = textDrag else { return }
                                        let end = base.start + base.duration
                                        let candidateStart = base.start + Double(value.translation.width / pps)
                                        if candidateStart <= end - 0.4 {
                                            let newStart = max(0, snapTime(candidateStart, pps: pps))
                                            model.updateText(text.id) {
                                                $0.start = newStart
                                                $0.duration = max(0.4, end - newStart)
                                            }
                                        } else if isNarrow {
                                            let newStart = max(0, snapTime(candidateStart, pps: pps))
                                            model.updateText(text.id) { $0.start = newStart }
                                        }
                                    }
                                    .onEnded { _ in textDrag = nil; model.endTimelineGesture() }
                            )
                            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                            .help("Kéo để chỉnh thời điểm bắt đầu")
                    }
                }
                .overlay(alignment: .trailing) {
                    if selected {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.white)
                            .frame(width: 4, height: laneHeight - 6)
                            .padding(.trailing, 1)
                            .contentShape(Rectangle().inset(by: isNarrow ? -1 : -3))
                            .highPriorityGesture(
                                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                                    .updating($activeTimelineDrag) { _, state, _ in state = true }
                                    .onChanged { value in
                                        guard model.beginTimelineGesture() else { return }
                                        if textDrag?.id != text.id { textDrag = (text.id, text.start, text.duration) }
                                        guard let base = textDrag else { return }
                                        let rawEnd = base.start + base.duration + Double(value.translation.width / pps)
                                        let snappedEnd = snapTime(rawEnd, pps: pps)
                                        model.updateText(text.id) { $0.duration = max(0.4, snappedEnd - base.start) }
                                    }
                                    .onEnded { _ in textDrag = nil; model.endTimelineGesture() }
                            )
                            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                            .help("Kéo để chỉnh thời lượng hiển thị")
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { model.selectedText = text.id; model.selectedClip = nil }
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .updating($activeTimelineDrag) { _, state, _ in state = true }
                        .onChanged { value in
                            guard model.beginTimelineGesture() else { return }
                            if textDrag?.id != text.id { textDrag = (text.id, text.start, text.duration) }
                            guard let base = textDrag else { return }
                            model.selectedText = text.id; model.selectedClip = nil
                            let rawStart = max(0, base.start + Double(value.translation.width / pps))
                            model.updateText(text.id) { $0.start = snapTime(rawStart, pps: pps) }
                        }
                        .onEnded { _ in textDrag = nil; model.endTimelineGesture() }
                )
                .padding(.leading, x(text.start, pps))
                .zIndex(selected ? 2 : 1)
            }
        }
    }

    private func timedLayer(id: UUID, title: String, start: Double, input: Double, output: Double, speed: Double, locked: Bool, pps: CGFloat, voice: Bool) -> some View {
        let duration = max(0.15, (output-input)/max(0.1,speed))
        let barWidth = max(36, CGFloat(duration) * pps)
        let isSelected = model.selectedLayer == id
        return ZStack(alignment: .leading) {
            laneBackground(icon: voice ? "mic" : "square.on.square", empty: nil)
            Text((locked ? "🔒 " : "") + title).font(.caption).lineLimit(1)
                .padding(.horizontal, 10).frame(width: barWidth, height: 30, alignment: .leading)
                .background((voice ? Color.orange : Color.cyan).opacity(isSelected ? 0.45 : 0.3), in: RoundedRectangle(cornerRadius: 5))
                .overlay(alignment: .leading) {
                    if isSelected || barWidth >= 48 {
                        timedHandle(id, start: start, input: input, output: output, speed: speed, locked: locked, pps: pps, voice: voice, edge: -1, barWidth: barWidth)
                    }
                }
                .overlay(alignment: .trailing) {
                    if isSelected || barWidth >= 48 {
                        timedHandle(id, start: start, input: input, output: output, speed: speed, locked: locked, pps: pps, voice: voice, edge: 1, barWidth: barWidth)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(isSelected ? Color.white : .clear, lineWidth: 1))
                .contentShape(Rectangle())
                .onTapGesture { model.selectedLayer = id; model.selectedClip = nil; model.selectedText = nil }
                .gesture(timedDrag(id, start: start, input: input, output: output, speed: speed, locked: locked, pps: pps, voice: voice, edge: 0, barWidth: barWidth))
                .padding(.leading, x(start, pps))
        }.frame(height: 30)
    }
    private func timedHandle(_ id: UUID, start: Double, input: Double, output: Double, speed: Double, locked: Bool, pps: CGFloat, voice: Bool, edge: Int, barWidth: CGFloat) -> some View {
        let isNarrow = barWidth < 52
        return Capsule().fill(Color.white).frame(width: isNarrow ? 4 : 6, height: 24)
            .contentShape(Rectangle().inset(by: isNarrow ? -1 : -3))
            .highPriorityGesture(timedDrag(id, start: start, input: input, output: output, speed: speed, locked: locked, pps: pps, voice: voice, edge: edge, barWidth: barWidth))
            .onHover { inside in if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
    }
    private func timedDrag(_ id: UUID, start: Double, input: Double, output: Double, speed: Double, locked: Bool, pps: CGFloat, voice: Bool, edge: Int, barWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($activeTimelineDrag) { _, state, _ in state = true }
            .onChanged { value in
                guard !locked, model.beginTimelineGesture() else { return }
                model.selectedLayer = id; model.selectedClip = nil; model.selectedText = nil
                if layerDrag?.id != id { layerDrag = (id, start, input, output) }
                guard let base = layerDrag else { return }
                let delta = Double(value.translation.width/pps)
                var a = base.input, b = base.output, t = base.start
                let baseDur = max(0.15, (b - a) / max(0.1, speed))
                let maxStart = max(0, voice ? model.duration - 0.15 : model.duration - baseDur)
                if edge == 0 {
                    t = min(maxStart, max(0, snapTime(base.start + delta, pps: pps)))
                } else if edge < 0 {
                    if delta <= baseDur - 0.15 {
                        let shift = min(baseDur - 0.15, max(-t, max(-a / max(0.1, speed), delta)))
                        t += shift; a += shift * max(0.1, speed)
                    } else if barWidth < 52 {
                        t = min(maxStart, max(0, snapTime(base.start + delta, pps: pps)))
                    }
                } else {
                    let sourceLimit: Double
                    if voice, let layer = model.project.voiceovers.first(where: { $0.id == id }) { sourceLimit = model.sourceDurations[layer.audio.path] ?? base.output }
                    else if let layer = model.project.overlays.first(where: { $0.id == id }) { sourceLimit = layer.clip.kind == .photo ? 30 : model.sourceDuration(layer.clip) ?? base.output }
                    else { sourceLimit = base.output }
                    let timelineLimit = voice ? sourceLimit : a + (model.duration-t)*speed
                    if base.output + delta * speed >= a + 0.15 * speed {
                        b = max(a + 0.15 * speed, min(sourceLimit, timelineLimit, base.output + delta * speed))
                    } else if barWidth < 52 {
                        t = min(maxStart, max(0, snapTime(base.start + delta, pps: pps)))
                    } else {
                        b = a + 0.15 * speed
                    }
                }
                if voice, let i = model.project.voiceovers.firstIndex(where: { $0.id == id }) {
                    model.project.voiceovers[i].start = t; model.project.voiceovers[i].audio.startOffset = a; model.project.voiceovers[i].audio.endOffset = b
                } else if let i = model.project.overlays.firstIndex(where: { $0.id == id }) {
                    model.project.overlays[i].anchorClipID = nil; model.project.overlays[i].start = t; model.project.overlays[i].clip.inPoint = a; model.project.overlays[i].clip.outPoint = b
                }
            }
            .onEnded { _ in layerDrag = nil; model.endTimelineGesture() }
    }

    private func musicLane(pps: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            laneBackground(icon: "music.note", empty: model.project.music == nil ? "Chưa có nhạc" : nil)
            if let music = model.project.music {
                let sourceLength = max(0.02, model.sourceDurations[music.path] ?? max(30, music.endOffset ?? 30))
                let range = ReelTimelineEngine.audioRange(start: music.startOffset, end: music.endOffset ?? min(sourceLength, music.startOffset + 30), sourceLength: sourceLength)
                let span = max(0.02, range.upperBound - range.lowerBound)
                let effectiveDuration = model.duration > 0 ? model.duration : span
                // Without looping the music stops at the end of its selection.
                let shown = music.loops ? effectiveDuration : min(effectiveDuration, span)
                let peaks = model.musicWaveform
                let beats = model.musicBeats
                let selected = model.selectedLayer == ReelEditorModel.musicLayerID
                ZStack(alignment: .leading) {
                    Canvas { context, size in
                        if !peaks.isEmpty {
                            let columns = max(1, Int(size.width / 2))
                            for column in 0..<columns {
                                let t = Double(column) / Double(columns) * shown
                                let sourceTime = range.lowerBound + (music.loops ? t.truncatingRemainder(dividingBy: span) : t)
                                let bucket = min(peaks.count - 1, max(0, Int(sourceTime / sourceLength * Double(peaks.count))))
                                let h = max(1.5, CGFloat(peaks[bucket]) * (size.height - 6))
                                context.fill(Path(CGRect(x: CGFloat(column) * 2, y: (size.height - h) / 2, width: 1.2, height: h)),
                                             with: .color(.white.opacity(music.muted ? 0.18 : 0.45)))
                            }
                        }
                        if !beats.isEmpty && shown > 0.1 {
                            for beat in beats where beat >= 0 && beat <= shown {
                                let bx = CGFloat(beat / shown) * size.width
                                let dotRect = CGRect(x: bx - 2.2, y: size.height - 5.2, width: 4.4, height: 4.4)
                                context.fill(Path(ellipseIn: dotRect), with: .color(StudioPalette.trim))
                            }
                        }
                    }
                    HStack(spacing: 4) {
                        Image(systemName: music.muted ? "speaker.slash.fill" : "music.note")
                        if music.locked { Image(systemName: "lock.fill") }
                        if music.loops { Image(systemName: "repeat") }
                        Text(music.displayTitle).lineLimit(1)
                        Text(String(format: "%.1f–%.1f s", range.lowerBound, range.upperBound)).monospacedDigit().opacity(0.82)
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.58), in: Capsule())
                    .padding(.leading, 4)
                }
                .frame(width: max(120, CGFloat(shown) * pps), height: laneHeight, alignment: .leading)
                .background(StudioPalette.waveform.opacity(music.muted ? 0.18 : 0.4), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(selected ? Color.white : .clear, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
                .onTapGesture { model.selectedLayer = ReelEditorModel.musicLayerID; model.selectedClip = nil; model.selectedText = nil }
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .updating($activeTimelineDrag) { _, state, _ in state = true }
                        .onChanged { value in
                            guard !music.locked, model.beginTimelineGesture() else { return }
                            model.selectedLayer = ReelEditorModel.musicLayerID; model.selectedClip = nil; model.selectedText = nil
                            if musicDrag == nil { musicDrag = (range.lowerBound, range.upperBound) }
                            guard let base = musicDrag else { return }
                            let baseSpan = max(0.5, base.end - base.start)
                            let delta = -Double(value.translation.width / max(pps, 1))
                            let newStart = min(max(0, base.start + delta), max(0, sourceLength - baseSpan))
                            model.project.music?.startOffset = newStart
                            model.project.music?.endOffset = min(sourceLength, newStart + baseSpan)
                        }
                        .onEnded { _ in
                            musicDrag = nil
                            model.endTimelineGesture()
                            model.scheduleSave()
                        }
                )
                .padding(.leading, laneInset)
                .help("Nhạc nền: \(music.displayTitle) (\(String(format: "%.1f", span)) s) — bấm để mở mục Nhạc hoặc kéo ngang để trượt đoạn nhạc")
            }
        }
    }

    private func laneBackground(icon: String, empty: String?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            if let empty { Text(empty) }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(StudioPalette.secondaryText.opacity(0.7))
        .padding(.leading, laneInset + 6)
        .frame(maxWidth: .infinity, minHeight: laneHeight, maxHeight: laneHeight, alignment: .leading)
        .background(StudioPalette.well.opacity(0.6))
    }

    private func playhead(pps: CGFloat) -> some View {
        VStack(spacing: 0) {
            Triangle().fill(StudioPalette.text).frame(width: 11, height: 7)
            Rectangle().fill(StudioPalette.text).frame(width: 1.5)
        }
        .frame(width: 11)
        .offset(x: x(model.currentTime, pps) - 5.5, y: 4)
        .allowsHitTesting(false)
    }

    private struct Triangle: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: rect.minX, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                p.closeSubpath()
            }
        }
    }
}
