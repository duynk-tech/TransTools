#!/usr/bin/env python3
"""Time Apple Translate availability, preparation, and synthetic translation calls."""
from pathlib import Path
import os
import subprocess
import tempfile
root = Path(__file__).resolve().parent.parent
source = (root / 'Sources/TransTools/Services.swift').read_text()
language = source[source.index('public enum AppLanguage:'):source.index('// MARK: - Subtitle Display Mode')]
translator = source[source.index('#if canImport(Translation)\n@available(macOS 15.0'):source.index('// MARK: - Specialized Domain')]
code = 'import Foundation\nimport Translation\n' + language + translator + '''
func log(_ message: String) {
 FileHandle.standardOutput.write(Data((message + "\\n").utf8))
}
@main struct Probe {
 @MainActor static func main() async throws {
 for (language, text) in [(AppLanguage.english, "Hello! How are you today?"), (.japanese, "こんにちは。今日は元気ですか。"), (.chinese, "你好，你今天好吗？"), (.korean, "안녕하세요. 오늘 기분이 어때요?")] {
 let statusStart = Date()
 log("STATUS_START \\(language.rawValue)")
 let status = await LanguageAvailability().status(from: Locale.Language(identifier: language.appleLanguageCode), to: Locale.Language(identifier: "vi"))
 log("STATUS_DONE \\(language.rawValue) \\(status) \\(Int(Date().timeIntervalSince(statusStart) * 1000))ms")
 guard status == .installed else { continue }
 let preparing = Date()
 log("PREPARE_START \\(language.rawValue)")
 await AppleNativeTranslator.prepareInstalled(from: language, to: .vietnamese)
 log("PREPARE_DONE \\(language.rawValue) \\(Int(Date().timeIntervalSince(preparing) * 1000))ms")
 for run in 1...2 {
 let start = Date()
 log("TRANSLATE_START \\(language.rawValue) run=\\(run)")
 let reply = try await AppleNativeTranslator.translate(text, from: language, to: .vietnamese)
 precondition(!reply.isEmpty && reply != text)
 log("TRANSLATE_DONE \\(language.rawValue) run=\\(run) \\(Int(Date().timeIntervalSince(start) * 1000))ms chars=\\(reply.count)")
 }
 }
 let same = try await AppleNativeTranslator.translate("Xin chào", from: .vietnamese, to: .vietnamese)
 precondition(same == "Xin chào")
 log("PASS same-language passthrough")
 }
}
'''
with tempfile.TemporaryDirectory(prefix='native-translation-') as directory:
    swift = Path(directory) / 'probe.swift'; swift.write_text(code)
    binary = Path(directory) / 'probe'
    module_cache = Path(directory) / 'module-cache'
    module_cache.mkdir()
    subprocess.run(['swiftc', '-parse-as-library', '-module-cache-path', str(module_cache), str(swift), '-o', str(binary)], check=True)
    timeout = max(1, int(os.environ.get('TRANS_TOOLS_TRANSLATION_PROBE_TIMEOUT', '45')))
    try:
        subprocess.run([str(binary)], check=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        raise SystemExit(f'Apple Translate probe timed out after {timeout}s; the last *_START line identifies the blocked stage.')
