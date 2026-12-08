import Foundation
let text = "Hôm nay chúng ta học cách đọc tiếng Việt rõ ràng, sau đó luyện phát âm từng câu và kiểm tra lại nội dung để giữ nguyên các ngày 05/10/2026 cùng tỷ lệ 3,5 phần trăm."
let parts = VieNeuReadingPolicy.chunks(text, limit: 85)
precondition(parts.count > 1)
precondition(parts.joined(separator: " ") == text)
precondition(parts.first!.hasSuffix(","))
precondition(VieNeuReadingPolicy.chunks("Xin chào") == ["Xin chào"])
precondition(VieNeuReadingPolicy.suspicious(samples: [], text: text))
precondition(VieNeuReadingPolicy.suspicious(samples: [.nan], text: text))
precondition(VieNeuReadingPolicy.suspicious(samples: Array(repeating: 0.1, count: 4800), text: text))
precondition(!VieNeuReadingPolicy.suspicious(samples: Array(repeating: 0.1, count: 24000), text: "Xin chào"))
precondition(!VieNeuReadingPolicy.suspicious(samples: Array(repeating: 0.1, count: 240000), text: text))
print("PASS: semantic boundaries, input preservation, brief vocabulary, invalid/truncated audio")
