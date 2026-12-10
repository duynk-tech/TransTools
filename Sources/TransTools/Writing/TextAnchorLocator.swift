import AppKit
import ApplicationServices

/// Where the checked text is on screen (data-model TextAnchor). AppKit global coordinates.
struct TextAnchor {
    /// Bounds of the whole selection; nil when the app does not report text positions.
    var selectionBounds: CGRect?
    /// Line rects of each suggestion's text on the original; empty when unknown.
    var issueBounds: [Suggestion.ID: [CGRect]] = [:]
    /// Mouse position when the shortcut was pressed (fallback anchor, FR-009).
    var fallbackPoint: CGPoint
    /// Visible frame of the screen that holds the anchor.
    var screenFrame: CGRect
    /// The focused text element, watched while the popover is open and used for paste-back.
    var element: AXUIElement?
    /// The app's own UTF-16 range of the selection inside the element.
    var selectedRange: NSRange?

    /// The rect the popover points at: the selection, else a small box at the mouse.
    var pointingRect: CGRect {
        selectionBounds ?? CGRect(x: fallbackPoint.x - 2, y: fallbackPoint.y - 10, width: 4, height: 20)
    }

    var drawsOnOriginal: Bool { selectionBounds != nil && !issueBounds.isEmpty }
}

/// The selected text of the frontmost app and where it is.
struct CapturedSelection {
    let text: String
    var anchor: TextAnchor
    let app: NSRunningApplication
    /// True when the text came from Accessibility (offsets match the app's own text).
    let fromAccessibility: Bool
}

enum SelectionCaptureFailure: Error, Equatable {
    case noPermission, secureField, noSelection
}

/// How "Thay vào văn bản" ended (research R6).
enum PasteBackOutcome: Equatable {
    case replaced, pasted, copiedBecauseChanged, copiedBecauseReadOnly
}

/// Reads the selection, its position and puts text back, through Accessibility (research R3, R6).
@MainActor
enum TextAnchorLocator {
    // MARK: Capture

    static func capture(in app: NSRunningApplication) async -> Result<CapturedSelection, SelectionCaptureFailure> {
        guard AXIsProcessTrusted() else { return .failure(.noPermission) }
        let mouse = NSEvent.mouseLocation
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.5)
        let element: AXUIElement? = copy(appElement, kAXFocusedUIElementAttribute)

        if let element {
            if (copy(element, kAXSubroleAttribute) as String?) == (kAXSecureTextFieldSubrole as String) {
                return .failure(.secureField)
            }
            if let text: String = copy(element, kAXSelectedTextAttribute),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let range = selectedRange(of: element)
                let bounds = range.flatMap { boundsRects(for: $0, in: element) }.flatMap(unionRect)
                let anchor = TextAnchor(selectionBounds: bounds, fallbackPoint: mouse,
                                        screenFrame: visibleFrame(containing: bounds ?? CGRect(origin: mouse, size: .zero)),
                                        element: element, selectedRange: range)
                return .success(CapturedSelection(text: text, anchor: anchor, app: app, fromAccessibility: true))
            }
        }

        // Fallback: copy the selection with ⌘C; positions are unknown, so anchor at the mouse.
        guard let text = await GlobalHotkeyManager.shared.captureSelectedText() else { return .failure(.noSelection) }
        let anchor = TextAnchor(selectionBounds: nil, fallbackPoint: mouse,
                                screenFrame: visibleFrame(containing: CGRect(origin: mouse, size: .zero)),
                                element: element, selectedRange: nil)
        return .success(CapturedSelection(text: text, anchor: anchor, app: app, fromAccessibility: false))
    }

    /// What is selected in `app`, read through Accessibility only (never the clipboard), for
    /// the selection button, and whether it sits in an editable field. Nil for no selection,
    /// password fields or apps that do not expose the selection.
    static func peekSelection(in app: NSRunningApplication) -> (text: String, start: CGRect?, end: CGRect?, editable: Bool)? {
        guard AXIsProcessTrusted() else { return nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        guard let element: AXUIElement = copy(appElement, kAXFocusedUIElementAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.25)
        if (copy(element, kAXSubroleAttribute) as String?) == (kAXSecureTextFieldSubrole as String) { return nil }
        guard let text: String = copy(element, kAXSelectedTextAttribute),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var settable = DarwinBoolean(false)
        let editable = (AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success
                        && settable.boolValue) || isEditableRole(element)
        let range = selectedRange(of: element)
        let start = range.flatMap { rawBounds(for: NSRange(location: $0.location, length: 1), in: element) }
        let end = range.flatMap { $0.length > 0 ? rawBounds(for: NSRange(location: NSMaxRange($0) - 1, length: 1), in: element) : nil }
        return (text, start, end, editable)
    }

    /// True when the focused element of `app` is a password field.
    static func isSecureFieldFocused(in app: NSRunningApplication) -> Bool {
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        guard let element: AXUIElement = copy(appElement, kAXFocusedUIElementAttribute) else { return false }
        return (copy(element, kAXSubroleAttribute) as String?) == (kAXSecureTextFieldSubrole as String)
    }

    /// Line rects for each suggestion on the original text, when the app reports them.
    static func locate(_ suggestions: [Suggestion], in anchor: inout TextAnchor) {
        guard let element = anchor.element, let selection = anchor.selectedRange, anchor.selectionBounds != nil else { return }
        for suggestion in suggestions where anchor.issueBounds[suggestion.id] == nil {
            let range = NSRange(location: selection.location + suggestion.range.location, length: suggestion.range.length)
            if let rects = boundsRects(for: range, in: element), !rects.isEmpty {
                anchor.issueBounds[suggestion.id] = rects
            }
        }
    }

    // MARK: Paste-back

    /// Puts `replacement` in place of the checked selection, or copies it when that is not safe.
    static func replace(_ original: String, with replacement: String, selection: CapturedSelection) -> PasteBackOutcome {
        let element = selection.anchor.element
        if let element, selection.fromAccessibility {
            let current: String? = copy(element, kAXSelectedTextAttribute)
            if let current, current != original {
                copyToClipboard(replacement)
                return .copiedBecauseChanged
            }
            var settable = DarwinBoolean(false)
            if AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success, settable.boolValue,
               AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, replacement as CFString) == .success,
               applied(replacement, original: original, at: selection.anchor.selectedRange, in: element) {
                return .replaced
            }
            if isReadOnly(element) {
                copyToClipboard(replacement)
                return .copiedBecauseReadOnly
            }
        }
        if GlobalHotkeyManager.shared.paste(replacement, into: selection.app) { return .pasted }
        copyToClipboard(replacement)
        return .copiedBecauseReadOnly
    }

    /// True when the element now holds `replacement` where the selection was, or no longer holds
    /// the original selection (some apps accept the change but cannot report ranges).
    private static func applied(_ replacement: String, original: String, at range: NSRange?, in element: AXUIElement) -> Bool {
        if let range {
            let written = NSRange(location: range.location, length: (replacement as NSString).length)
            if let text = string(for: written, in: element) { return text == replacement }
        }
        let selected: String? = copy(element, kAXSelectedTextAttribute)
        return selected != original
    }

    /// Whether "Thay vào văn bản" can put text back over this selection: an editable field,
    /// or text copied with ⌘C (unknown, so a paste is tried). False for read-only text.
    static func canReplace(_ selection: CapturedSelection) -> Bool {
        guard selection.fromAccessibility, let element = selection.anchor.element else { return true }
        var settable = DarwinBoolean(false)
        return (AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success
                && settable.boolValue) || isEditableRole(element)
    }

    private static func isEditableRole(_ element: AXUIElement) -> Bool {
        let role: String? = copy(element, kAXRoleAttribute)
        let editable: Set<String> = [kAXTextFieldRole as String, kAXTextAreaRole as String, kAXComboBoxRole as String, "AXSearchField"]
        return role.map(editable.contains) ?? false
    }

    private static func isReadOnly(_ element: AXUIElement) -> Bool {
        let role: String? = copy(element, kAXRoleAttribute)
        let editable: Set<String> = [kAXTextFieldRole as String, kAXTextAreaRole as String, kAXComboBoxRole as String, "AXSearchField"]
        if let role, editable.contains(role) { return false }
        return role == (kAXStaticTextRole as String) || role == "AXWebArea"
    }

    private static func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Whether the element still shows `text` as its selection; nil when it cannot tell.
    static func stillSelected(_ text: String, in anchor: TextAnchor) -> Bool? {
        guard let element = anchor.element, let current: String = copy(element, kAXSelectedTextAttribute) else { return nil }
        return current == text
    }

    // MARK: AX helpers

    private static func copy<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let value else { return nil }
        return value as? T
    }

    private static func selectedRange(of element: AXUIElement) -> NSRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range) else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    private static func string(for range: NSRange, in element: AXUIElement) -> String? {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let parameter = AXValueCreate(.cfRange, &cfRange) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString,
                                                         parameter, &value) == .success else { return nil }
        return value as? String
    }

    private static func rawBounds(for range: NSRange, in element: AXUIElement) -> CGRect? {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let parameter = AXValueCreate(.cfRange, &cfRange) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         parameter, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &rect), rect.width > 0, rect.height > 0,
              rect.height < 2_000, rect.width < 10_000 else { return nil }
        return appKitRect(fromAX: rect)
    }

    /// One rect per line: a range on one line gives its bounds; a taller range is rebuilt word by word.
    private static func boundsRects(for range: NSRange, in element: AXUIElement) -> [CGRect]? {
        guard range.length > 0, let whole = rawBounds(for: range, in: element) else { return nil }
        let lineHeight = rawBounds(for: NSRange(location: range.location, length: 1), in: element)?.height ?? whole.height
        guard whole.height > lineHeight * 1.6, range.length <= 400,
              let text = string(for: range, in: element) else { return [whole] }
        var lines: [CGRect] = []
        let ns = text as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byWords) { _, wordRange, _, _ in
            let absolute = NSRange(location: range.location + wordRange.location, length: wordRange.length)
            guard let rect = rawBounds(for: absolute, in: element) else { return }
            if let index = lines.firstIndex(where: { abs($0.midY - rect.midY) < lineHeight / 2 }) {
                lines[index] = lines[index].union(rect)
            } else {
                lines.append(rect)
            }
        }
        return lines.isEmpty ? [whole] : lines
    }

    private static func unionRect(_ rects: [CGRect]) -> CGRect? {
        rects.dropFirst().reduce(rects.first) { $0?.union($1) }
    }

    /// AX uses a top-left origin on the primary display; AppKit a bottom-left one.
    private static func appKitRect(fromAX rect: CGRect) -> CGRect {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    static func visibleFrame(containing rect: CGRect) -> CGRect {
        let point = CGPoint(x: rect.midX, y: rect.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens.first
        return screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
