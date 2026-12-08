import XCTest
import CoreImage
@testable import MacTools
@testable import SharedCore

final class ReelCreativeBriefTests: XCTestCase {
    func testBriefCompatibilityAndUnicodeLength() throws {
        let brief = try JSONDecoder().decode(ReelCreativeBrief.self, from: Data(#"{"goal":"Kể lại chuyến đi"}"#.utf8))
        XCTAssertTrue(brief.preserveOriginalAudio); XCTAssertTrue(brief.generateCaptions)
        XCTAssertFalse(brief.allowReordering)
        XCTAssertEqual(brief.vibe,.story)
        var edited = brief; edited.goal = "  " + String(repeating: "Đà Lạt 🌱 ",count: 150); edited.style = "invalid"
        XCTAssertEqual(edited.normalized.goal.count,800); XCTAssertEqual(edited.normalized.style,"story")
        let project = try JSONDecoder.notes.decode(ReelProject.self, from: Data(#"{"title":"Dự án cũ"}"#.utf8))
        XCTAssertNil(project.creativeBrief)
        var saved = project; saved.creativeBrief = brief
        let restored = try JSONDecoder.notes.decode(ReelProject.self,from: JSONEncoder.notes.encode(saved))
        XCTAssertEqual(restored.creativeBrief,brief)
    }
    func testStoryReviewUsesOnlyActualTimelineIDsAndPersists() throws {
        var original = ReelProject()
        original.clips = (0..<3).map { ReelClip(kind: .photo, path: "/photo\($0).png") }
        var draft = original
        draft.storyReview = ReelStoryReview.make(draft: draft, original: original)
        XCTAssertEqual(draft.storyReview?.scenes.map(\.section), ["Mở đầu", "Nội dung", "Kết thúc"])
        XCTAssertEqual(draft.storyReview?.usedCount, 3)
        XCTAssertEqual(draft.storyReview?.omittedCount, 0)
        let restored = try JSONDecoder.notes.decode(ReelProject.self, from: JSONEncoder.notes.encode(draft))
        XCTAssertEqual(restored.storyReview, draft.storyReview)
    }
    func testDefaultOrderAndMusicAreHardConstraints() {
        var original = ReelProject()
        original.clips = (0..<3).map { ReelClip(kind: .photo, path: "/\($0).png") }
        original.music = ReelMusic(path: "/chosen.wav", title: "Nhạc đã chọn")
        var candidate = original
        candidate.clips.reverse(); candidate.music = nil
        var brief = ReelCreativeBrief()
        XCTAssertEqual(brief.constrain(candidate, original: original).clips.map(\.id), original.clips.map(\.id))
        XCTAssertEqual(brief.constrain(candidate, original: original).music, original.music)
        brief.allowReordering = true
        XCTAssertEqual(brief.constrain(candidate, original: original).clips.map(\.id), candidate.clips.map(\.id))
    }
    func testAnalysisCacheKeepsFiftySourcesAndEvictsOnlyOldest() async {
        let cache = ReelInsightCache()
        for i in 0..<64 {
            await cache.put(ReelClipInsight(id: UUID(), index: i, kind: .photo, fileName: "\(i)"), key: "\(i)")
        }
        let first = await cache.clip("0")
        XCTAssertNotNil(first)
        await cache.put(ReelClipInsight(id: UUID(), index: 64, kind: .photo, fileName: "64"), key: "64")
        let kept = await cache.clip("0"), evicted = await cache.clip("1"), latest = await cache.clip("64")
        XCTAssertNotNil(kept); XCTAssertNil(evicted); XCTAssertNotNil(latest)
    }
    func testEditorEnforcesAudioCaptionsAndMotionPreferences() {
        var source = ReelProject()
        var clip = ReelClip(kind: .video,path: "/sample.mov"); clip.volume = 0.73; clip.muted = true
        source.clips = [clip]; source.texts = [ReelText(text: "Chữ tự viết")]
        var candidate = source
        candidate.clips[0].volume = 0.1; candidate.clips[0].muted = false
        candidate.clips[0].zoom = 2; candidate.clips[0].transition = .slide
        candidate.texts = [ReelText(text: "AI thay thế")]
        var brief = ReelCreativeBrief(); brief.goal = "Chuyến đi"; brief.motion = .subtle; brief.generateCaptions = false
        let result = brief.constrain(candidate,original: source)
        XCTAssertEqual(result.clips[0].volume,0.73); XCTAssertTrue(result.clips[0].muted)
        XCTAssertEqual(result.texts,source.texts); XCTAssertEqual(result.clips[0].zoom,1.12)
        XCTAssertEqual(result.clips[0].transition,.fade)
        XCTAssertEqual(source.clips[0].zoom,1)
    }
    func testColorLooksResolveToRealRendererPresets() {
        for key in ["warm", "vividPop", "cleanAir", "cinemaTeal", "warmFilm"] {
            XCTAssertNotNil(ReelColorLook.canonical(key))
            XCTAssertNotNil(PhotoPreset.preset(ReelColorLook.canonical(key)))
            var project = ReelProject(); project.colorPreset = key
            let settings = ReelRenderSettings(project:project,size:CGSize(width:100,height:100),orientations:[:],photos:[:])
            XCTAssertEqual(settings.colorEdits?.preset,ReelColorLook.canonical(key))
        }
        XCTAssertNil(ReelColorLook.canonical("natural")); XCTAssertNil(ReelColorLook.canonical("unknown"))
    }
    @MainActor func testBriefFlowsIntoDraftWithoutReplacingTimeline() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder,withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = folder.appendingPathComponent("scene.png")
        try CIContext().writePNGRepresentation(of: CIImage(color:.green).cropped(to: CGRect(x:0,y:0,width:64,height:64)), to: image,format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())
        var source = ReelProject(); source.clips = [ReelClip(kind:.photo,path:image.path)]; source.clips[0].autoReframe = false
        let model = ReelEditorModel(project:source,store:ReelStore(root:folder)) { project, vibe, duration in
            XCTAssertEqual(project.creativeBrief?.goal,"Vlog cuối tuần")
            XCTAssertEqual(vibe,.cinematic); XCTAssertEqual(duration,30)
            var result = project; result.title = "Bản dựng mới"; result.clips[0].zoom = 2
            result.texts = [ReelText(text:"Không được thêm")]
            return result
        }
        var brief = ReelCreativeBrief(); brief.goal = " Vlog cuối tuần "; brief.style = ReelVibe.cinematic.rawValue
        brief.motion = .subtle; brief.generateCaptions = false
        model.buildFromBrief(brief,duration:.seconds30)
        for _ in 0..<60 where model.autoDirecting { try await Task.sleep(for:.milliseconds(30)) }
        XCTAssertFalse(model.autoDirecting)
        XCTAssertEqual(model.project.title,source.title)
        let draft = try XCTUnwrap(model.smartDraft)
        XCTAssertEqual(draft.title,"Bản dựng mới"); XCTAssertTrue(draft.texts.isEmpty)
        XCTAssertEqual(draft.clips[0].zoom,1.12)
        model.applySmartDraft(); XCTAssertEqual(model.project.title,"Bản dựng mới")
        model.undo(); XCTAssertEqual(model.project.title,source.title)
        model.stopBackgroundEditing()
    }
}
