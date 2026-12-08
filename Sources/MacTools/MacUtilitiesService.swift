import SharedCore
import Foundation
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ApplicationServices

// MARK: - Core Enums & Models for Mac Utilities

/// One entry of the utilities tool list. Replaces the old six tabs plus nested tabs.
public enum MacUtilityTool: String, CaseIterable, Identifiable {
    case rename, archive, dropTray, diskUsage, duplicates, images, pdf, media, controls, quickNotes, activity

    public enum Group: String, CaseIterable, Identifiable {
        case files = "FILE"
        case disk = "Ổ ĐĨA"
        case imagesAndPDF = "ẢNH & PDF"
        case media = "MEDIA"
        case system = "HỆ THỐNG"
        public var id: String { rawValue }
    }

    public var id: String { rawValue }

    public var group: Group {
        switch self {
        case .rename, .archive, .dropTray: return .files
        case .diskUsage, .duplicates: return .disk
        case .images, .pdf: return .imagesAndPDF
        case .media: return .media
        case .controls, .quickNotes, .activity: return .system
        }
    }

    public var title: String {
        switch self {
        case .rename: return "Đổi tên hàng loạt"
        case .archive: return "Nén & giải nén"
        case .dropTray: return "Khay gom file"
        case .diskUsage: return "Dung lượng thư mục"
        case .duplicates: return "File trùng lặp"
        case .images: return "Xử lý ảnh"
        case .pdf: return "Công cụ PDF"
        case .media: return "Video & Audio"
        case .controls: return "Điều khiển nhanh"
        case .quickNotes: return "Tất cả ghi chú"
        case .activity: return "Hoạt động"
        }
    }

    public var subtitle: String {
        switch self {
        case .rename: return "Đổi tên nhiều file theo mẫu, đánh số và kiểu chữ; hoàn tác được."
        case .archive: return "Xem bên trong và giải nén .zip, .7z, .rar, .tar; nén file đang chọn trong Finder."
        case .dropTray: return "Gom file từ nhiều thư mục rồi kéo từng file sang ứng dụng khác hoặc xử lý hàng loạt."
        case .diskUsage: return "Tìm thư mục và file đang chiếm nhiều dung lượng nhất."
        case .duplicates: return "Quét file trùng nội dung (SHA-256) và chuyển bản thừa vào Thùng rác."
        case .images: return "Chuyển định dạng, nén, đổi kích thước, đóng dấu và ghép ảnh."
        case .pdf: return "Ghép, tách trang, giảm dung lượng và đóng dấu PDF ngay trên máy."
        case .media: return "Cắt video/audio, tách nhạc, đổi sang MP4 và tạo ảnh GIF."
        case .controls: return "Chống ngủ máy, chia nhanh cửa sổ và thông tin hệ thống."
        case .quickNotes: return "Ghi chú, checklist và ghi chú dán ở cạnh màn hình."
        case .activity: return "Các thao tác trên file gần đây: mở lại kết quả hoặc hoàn tác."
        }
    }

    public var icon: String {
        switch self {
        case .rename: return "character.cursor.ibeam"
        case .archive: return "doc.zipper"
        case .dropTray: return "tray.and.arrow.down.fill"
        case .diskUsage: return "chart.pie.fill"
        case .duplicates: return "square.on.square"
        case .images: return "photo.on.rectangle.angled"
        case .pdf: return "doc.richtext"
        case .media: return "film.stack"
        case .controls: return "slider.horizontal.3"
        case .quickNotes: return "note.text"
        case .activity: return "clock.arrow.circlepath"
        }
    }

    var featureColor: FeatureColor {
        switch self {
        case .rename: return .translate
        case .archive: return .indigo
        case .dropTray: return .orange
        case .diskUsage: return .yellow
        case .duplicates: return .orange
        case .images: return .reader
        case .pdf: return .record
        case .media: return .videoEdit
        case .controls: return .utilities
        case .quickNotes: return .notebook
        case .activity: return .mint
        }
    }

    public var tint: Color { featureColor.tint }

    /// Finder-centric tools show the Finder bar.
    public var usesFinder: Bool { group == .files }

    /// The legacy section that contains this tool.
    public var section: MacUtilitySection {
        switch self {
        case .rename, .archive: return .finderRename
        case .diskUsage, .duplicates: return .diskAndDuplicates
        case .images: return .imageTools
        case .pdf: return .pdfTools
        case .media: return .mediaTools
        case .dropTray, .controls, .quickNotes, .activity: return .dropAndControl
        }
    }

    /// Where a request to open a legacy section lands.
    public static func tool(for section: MacUtilitySection) -> MacUtilityTool {
        switch section {
        case .finderRename: return .rename
        case .diskAndDuplicates: return .diskUsage
        case .imageTools: return .images
        case .pdfTools: return .pdf
        case .mediaTools: return .media
        case .dropAndControl: return .dropTray
        }
    }
}

public enum MacUtilitySection: String, CaseIterable, Identifiable {
    case finderRename = "finder"
    case diskAndDuplicates = "disk"
    case imageTools = "image"
    case pdfTools = "pdf"
    case mediaTools = "media"
    case dropAndControl = "control"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .finderRename: return "Finder & Nén File"
        case .diskAndDuplicates: return "Dung lượng & File Trùng"
        case .imageTools: return "Công cụ Ảnh"
        case .pdfTools: return "Công cụ PDF"
        case .mediaTools: return "Video & Audio"
        case .dropAndControl: return "Khay thả & Điều khiển"
        }
    }

    public var shortTitle: String {
        switch self {
        case .finderRename: return "Finder & Nén"
        case .diskAndDuplicates: return "Dọn đĩa & Trùng"
        case .imageTools: return "Ảnh"
        case .pdfTools: return "PDF"
        case .mediaTools: return "Media"
        case .dropAndControl: return "Điều khiển"
        }
    }

    public var icon: String {
        switch self {
        case .finderRename: return "folder.badge.gearshape"
        case .diskAndDuplicates: return "chart.pie.fill"
        case .imageTools: return "photo.on.rectangle.angled"
        case .pdfTools: return "doc.richtext"
        case .mediaTools: return "film.stack"
        case .dropAndControl: return "slider.horizontal.2.square.on.square"
        }
    }

    public var subtitle: String {
        switch self {
        case .finderRename: return "Tạo file mới, copy đường dẫn, mở Terminal/Editor, nén & giải nén (.zip, .7z, .rar, .tar) và đổi tên hàng loạt"
        case .diskAndDuplicates: return "Phân tích thư mục ngốn nhiều GB nhất, quét tìm và dọn sạch file trùng lặp (SHA-256) an toàn"
        case .imageTools: return "Nén dung lượng, chuyển đổi định dạng HEIC/WebP/PNG/JPG, đổi kích thước và đóng dấu ảnh"
        case .pdfTools: return "Ghép nhiều file PDF, tách trang, giảm dung lượng và xuất trang PDF thành ảnh"
        case .mediaTools: return "Cắt ngắn video/audio, tách nhạc MP3/M4A từ video, đổi sang MP4 và tạo ảnh động GIF"
        case .dropAndControl: return "Khay giữ file nổi (Drop Tray), chống ngủ máy, chia nhanh cửa sổ và điều khiển hệ thống"
        }
    }
}

public enum NewFileTemplate: String, CaseIterable, Identifiable {
    case docx = "docx"
    case xlsx = "xlsx"
    case pptx = "pptx"
    case txt = "txt"
    case markdown = "md"
    case json = "json"
    case csv = "csv"
    case html = "html"
    case python = "py"
    case shell = "sh"
    case swift = "swift"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .docx: return "Tài liệu Word (.docx)"
        case .xlsx: return "Bảng tính Excel (.xlsx)"
        case .pptx: return "Bản trình chiếu (.pptx)"
        case .txt: return "Văn bản (.txt)"
        case .markdown: return "Markdown (.md)"
        case .json: return "JSON (.json)"
        case .csv: return "Bảng tính CSV (.csv)"
        case .html: return "Trang HTML (.html)"
        case .python: return "Python Script (.py)"
        case .shell: return "Shell Script (.sh)"
        case .swift: return "Swift File (.swift)"
        }
    }

    public var icon: String {
        switch self {
        case .docx: return "doc.text.fill"
        case .xlsx: return "tablecells.fill"
        case .pptx: return "rectangle.inset.filled.and.person.filled"
        case .txt: return "doc.text"
        case .markdown: return "text.quote"
        case .json: return "curlybraces"
        case .csv: return "tablecells"
        case .html: return "globe"
        case .python: return "terminal"
        case .shell: return "apple.terminal"
        case .swift: return "swift"
        }
    }

    public var defaultBaseName: String {
        switch self {
        case .docx: return "TaiLieu"
        case .xlsx: return "BangTinh"
        case .pptx: return "TrinhChieu"
        case .txt: return "Ghi chú mới"
        case .markdown: return "README"
        case .json: return "data"
        case .csv: return "danh-sach"
        case .html: return "index"
        case .python: return "main"
        case .shell: return "script"
        case .swift: return "NewFile"
        }
    }

    public var initialContent: String {
        switch self {
        case .docx, .xlsx, .pptx:
            return ""
        case .txt:
            return ""
        case .markdown:
            return "# Tiêu đề\n\n"
        case .json:
            return "{\n  \"name\": \"example\"\n}\n"
        case .csv:
            return "STT,Tên,Ghi chú\n1,Mẫu,\n"
        case .html:
            return "<!DOCTYPE html>\n<html lang=\"vi\">\n<head>\n  <meta charset=\"UTF-8\">\n  <title>Document</title>\n</head>\n<body>\n  \n</body>\n</html>\n"
        case .python:
            return "#!/usr/bin/env python3\n# -*- coding: utf-8 -*-\n\ndef main():\n    pass\n\nif __name__ == \"__main__\":\n    main()\n"
        case .shell:
            return "#!/bin/zsh\nset -euo pipefail\n\n"
        case .swift:
            return "import Foundation\n\n"
        }
    }

    public var templateData: Data {
        switch self {
        case .docx:
            let b64 = "UEsDBBQAAAAIAEO2Wl15bjPX6AAAAK0BAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbH1QyU7DMBD9FWuuKHHggBCK0wPLETiUDxjZk8SqN3nc0v49Tlt6QIXjzFv1+tXeO7GjzDYGBbdtB4KCjsaGScHn+rV5AMEFg0EXAyk4EMNq6NeHRCyqNrCCuZT0KCXrmTxyGxOFiowxeyz1zJNMqDc4kbzrunupYygUSlMWDxj6Zxpx64p42df3qUcmxyCeTsQlSwGm5KzGUnG5C+ZXSnNOaKvyyOHZJr6pBJBXExbk74Cz7r0Ok60h8YG5vKGvLPkVs5Em6q2vyvZ/mys94zhaTRf94pZy1MRcF/euvSAebfjpL49zD99QSwMEFAAAAAgAQ7ZaXZv9N+qtAAAAKQEAAAsAAABfcmVscy8ucmVsc43POw7CMAwG4KtE3mlaBoRQ0y4IqSsqB7ASN61oHkrCo7cnAwNFDIy2f3+W6/ZpZnanECdnBVRFCYysdGqyWsClP232wGJCq3B2lgQsFKFt6jPNmPJKHCcfWTZsFDCm5A+cRzmSwVg4TzZPBhcMplwGzT3KK2ri27Lc8fBpwNpknRIQOlUB6xdP/9huGCZJRydvhmz6ceIrkWUMmpKAhwuKq3e7yCzwpuarF5sXUEsDBBQAAAAIAEO2Wl2ZCVxZiwAAAK4AAAARAAAAd29yZC9kb2N1bWVudC54bWxFjUEOgjAQRa9CZi+DLowhFHaeQA9Q2xFI6EzTqSK3tyyMq5+Xn7zXDZ+wVG9KOgsbONYNVMRO/MyjgfvterhApdmyt4swGdhIYei7tfXiXoE4V0XA2q4Gppxji6huomC1lkhcvqekYHPBNOIqycckjlSLPyx4apozBjsz7MqH+G3fiH2HP8R/qv8CUEsBAhQDFAAAAAgAQ7ZaXXluM9foAAAArQEAABMAAAAAAAAAAAAAAIABAAAAAFtDb250ZW50X1R5cGVzXS54bWxQSwECFAMUAAAACABDtlpdm/036q0AAAApAQAACwAAAAAAAAAAAAAAgAEZAQAAX3JlbHMvLnJlbHNQSwECFAMUAAAACABDtlpdmQlcWYsAAACuAAAAEQAAAAAAAAAAAAAAgAHvAQAAd29yZC9kb2N1bWVudC54bWxQSwUGAAAAAAMAAwC5AAAAqQIAAAAA"
            return Data(base64Encoded: b64) ?? Data()
        case .xlsx:
            let b64 = "UEsDBBQAAAAIAEO2Wl1uYbgN/gAAAC0CAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbK2RzU7DMBCEX8XytYqdckAIJe2BnyNwKA+w2JvEiv/kdUv69jhp4YAKXDit7JnZb2Q328lZdsBEJviWr0XNGXoVtPF9y193j9UNZ5TBa7DBY8uPSHy7aXbHiMRK1lPLh5zjrZSkBnRAIkT0RelCcpDLMfUyghqhR3lV19dSBZ/R5yrPO/imuccO9jazh6lcn3oktMTZ3ck4s1oOMVqjIBddHrz+RqnOBFGSi4cGE2lVDFxeJMzKz4Bz7rk8TDIa2Quk/ASuuORk5XtI41sIo/h9yYWWoeuMQh3U3pWIoJgQNA2I2VmxTOHA+NXf/MVMchnrfy7ytf+zh1y+e/MBUEsDBBQAAAAIAEO2Wl2Y2uuLrgAAACcBAAALAAAAX3JlbHMvLnJlbHONz8EOgjAMBuBXWXqXgQdjDIOLMeFq8AHmVgYB1mWbCm/vjmI8eGz69/vTsl7miT3Rh4GsgCLLgaFVpAdrBNzay+4ILERptZzIooAVA9RVecVJxnQS+sEFlgwbBPQxuhPnQfU4y5CRQ5s2HflZxjR6w51UozTI93l+4P7TgK3JGi3AN7oA1q4O/7Gp6waFZ1KPGW38UfGVSLL0BqOAZeIv8uOdaMwSCrwq+ebB6g1QSwMEFAAAAAgAQ7ZaXZ1sQ725AAAAGwEAAA8AAAB4bC93b3JrYm9vay54bWyNT0uuwjAMvErkPaRlgZ6qtmwQEmvgAKFxaURjV3b4vNsTfntWM9ZoxjP16h5Hc0XRwNRAOS/AIHXsA50aOOw3sz8wmhx5NzJhA/+osGrrG8v5yHw22U7awJDSVFmr3YDR6ZwnpKz0LNGlfMrJ6iTovA6IKY52URRLG10geCdU8ksG933ocM3dJSKld4jg6FIur0OYFNr69UE/aMjFXHr35GUe8sStzzvBSBUyka0vwba1/drsd1n7AFBLAwQUAAAACABDtlpdWv2Ca7EAAAAoAQAAGgAAAHhsL19yZWxzL3dvcmtib29rLnhtbC5yZWxzjc/JCsJADAbgVxlyt2k9iEinXkToVeoDDNN0oZ2Fybj07R08iAUPnkLyky+kPD7NLO4UeHRWQpHlIMhq1462l3Btzps9CI7Ktmp2liQsxHCsygvNKqYVHkbPIhmWJQwx+gMi64GM4sx5sinpXDAqpjb06JWeVE+4zfMdhm8D1qaoWwmhbgsQzeLpH9t13ajp5PTNkI0/TuDDhYkHophQFXqKEj4jxncpsqQCViWuPqxeUEsDBBQAAAAIAEO2Wl2ejKhOggAAAJwAAAAYAAAAeGwvd29ya3NoZWV0cy9zaGVldDEueG1sPYxLDsIwDAWvEnlPHVgghJJ0gzgBHMBqTFvROFUc8bk9URcs34zmuf6TFvPionMWD/vOgmEZcpxl9HC/XXcnMFpJIi1Z2MOXFfrg3rk8dWKupvWiHqZa1zOiDhMn0i6vLM08cklU2ywj6lqY4halBQ/WHjHRLBDcxi5UCYPD/3P4AVBLAQIUAxQAAAAIAEO2Wl1uYbgN/gAAAC0CAAATAAAAAAAAAAAAAACAAQAAAABbQ29udGVudF9UeXBlc10ueG1sUEsBAhQDFAAAAAgAQ7ZaXZja64uuAAAAJwEAAAsAAAAAAAAAAAAAAIABLwEAAF9yZWxzLy5yZWxzUEsBAhQDFAAAAAgAQ7ZaXZ1sQ725AAAAGwEAAA8AAAAAAAAAAAAAAIABBgIAAHhsL3dvcmtib29rLnhtbFBLAQIUAxQAAAAIAEO2Wl1a/YJrsQAAACgBAAAaAAAAAAAAAAAAAACAAewCAAB4bC9fcmVscy93b3JrYm9vay54bWwucmVsc1BLAQIUAxQAAAAIAEO2Wl2ejKhOggAAAJwAAAAYAAAAAAAAAAAAAACAAdUDAAB4bC93b3Jrc2hlZXRzL3NoZWV0MS54bWxQSwUGAAAAAAUABQBFAQAAjQQAAAAA"
            return Data(base64Encoded: b64) ?? Data()
        case .pptx:
            let b64 = "UEsDBBQAAAAIAEO2Wl2e0ypc6QAAALIBAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbH2QzU7DMBCEX8XyFcUOHBBCcXrg5wgcygOsnE1i4T95t1X79jhpkQAVjuv5Zma93eYQvNhjIZeikdeqlQKjTYOLk5Hv2+fmTgpiiAP4FNHII5Lc9N32mJFE9UYycmbO91qTnTEAqZQxVmVMJQDXsUw6g/2ACfVN295qmyJj5IaXDNl3jzjCzrN4OtTn0x4FPUnxcAKXLiMhZ+8scNX1Pg6/Wppzg6rOlaHZZbqqgNQXGxbl74Kz77UeprgBxRsUfoFQKZ0z61yQqm9l1f9JF1ZN4+gsDsnuQrWo72HB/xhVABe/PqHXm/efUEsDBBQAAAAIAEO2Wl0byrjurgAAACwBAAALAAAAX3JlbHMvLnJlbHONz80KwjAMB/BXKbm7Tg8ism4XEXaV+QClzbri+kFTxb29xZMTDx6T/PMLabqnm9kDE9ngBWyrGhh6FbT1RsB1OG8OwChLr+UcPApYkKBrmwvOMpcVmmwkVgxPAqac45FzUhM6SVWI6MtkDMnJXMpkeJTqJg3yXV3vefo0YG2yXgtIvd4CG5aI/9hhHK3CU1B3hz7/OPGVKLJMBrOAGDOPCak03+mqyMDbhq++bF9QSwMEFAAAAAgAQ7ZaXR9BM7yEAAAAqgAAABQAAABwcHQvcHJlc2VudGF0aW9uLnhtbFWNQQrCMBBFrxJmb6e6EAlNuxMEl3qA0IxtIZmEzCB6e+NOl5/He3+YXimaJ1XZMjvYdz0Y4jmHjRcH99t5dwIj6jn4mJkcvElgGodiSyUhVq9NNC3CYouDVbVYRJlXSl66XIgbe+SavLZZF/z1UsRD3x8x+Y3hG5UYLuEqiuOA/xfjB1BLAQIUAxQAAAAIAEO2Wl2e0ypc6QAAALIBAAATAAAAAAAAAAAAAACAAQAAAABbQ29udGVudF9UeXBlc10ueG1sUEsBAhQDFAAAAAgAQ7ZaXRvKuO6uAAAALAEAAAsAAAAAAAAAAAAAAIABGgEAAF9yZWxzLy5yZWxzUEsBAhQDFAAAAAgAQ7ZaXR9BM7yEAAAAqgAAABQAAAAAAAAAAAAAAIAB8QEAAHBwdC9wcmVzZW50YXRpb24ueG1sUEsFBgAAAAADAAMAvAAAAKcCAAAAAA=="
            return Data(base64Encoded: b64) ?? Data()
        default:
            return initialContent.data(using: .utf8) ?? Data()
        }
    }
}

public enum CopyPathStyle: String, CaseIterable, Identifiable {
    case posix = "posix"
    case terminalEscaped = "escaped"
    case fileNameOnly = "filename"
    case fileURL = "url"

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .posix: return "Đường dẫn đầy đủ (/Users/...)"
        case .terminalEscaped: return "Đường dẫn Terminal (escape khoảng trắng)"
        case .fileNameOnly: return "Chỉ tên file"
        case .fileURL: return "File URL (file://...)"
        }
    }
}

public enum BatchRenameMode: String, CaseIterable, Identifiable {
    case pattern = "pattern"
    case findReplace = "findReplace"
    case prefixSuffix = "prefixSuffix"
    case caseAndClean = "caseAndClean"

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .pattern: return "Theo mẫu ({name}_{###})"
        case .findReplace: return "Tìm & Thay thế"
        case .prefixSuffix: return "Thêm Tiền tố / Hậu tố"
        case .caseAndClean: return "Kiểu chữ & Bỏ dấu"
        }
    }
}

public enum BatchRenameCaseStyle: String, CaseIterable, Identifiable {
    case keep = "keep"
    case lower = "lower"
    case upper = "upper"
    case title = "title"
    case noVietnameseAccent = "noAccent"
    case kebabSlug = "slug"

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .keep: return "Giữ nguyên chữ hoa/thường"
        case .lower: return "chữ thường (lowercase)"
        case .upper: return "CHỮ IN HOA (UPPERCASE)"
        case .title: return "Chữ Hoa Đầu Từ (Title Case)"
        case .noVietnameseAccent: return "Bỏ dấu tiếng Việt (Khong dau)"
        case .kebabSlug: return "Slug chuẩn web (khong-dau-gach-ngang)"
        }
    }
}

public struct BatchRenamePreviewItem: Identifiable, Equatable {
    public let id: URL
    public let originalURL: URL
    public let originalName: String
    public let proposedName: String
    public let hasConflict: Bool

    public var willChange: Bool {
        originalName != proposedName && !proposedName.isEmpty
    }
}

public struct FileMovePair: Equatable {
    public let from: URL
    public let to: URL
}

public enum KeepAwakeDuration: String, CaseIterable, Identifiable {
    case indefinite = "indefinite"
    case minutes30 = "30m"
    case hour1 = "1h"
    case hours2 = "2h"

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .indefinite: return "Luôn bật"
        case .minutes30: return "Trong 30 phút"
        case .hour1: return "Trong 1 giờ"
        case .hours2: return "Trong 2 giờ"
        }
    }
    public var seconds: Int? {
        switch self {
        case .indefinite: return nil
        case .minutes30: return 1800
        case .hour1: return 3600
        case .hours2: return 7200
        }
    }
}

public enum WindowSnapPreset: String, CaseIterable, Identifiable {
    case leftHalf = "leftHalf"
    case rightHalf = "rightHalf"
    case topHalf = "topHalf"
    case bottomHalf = "bottomHalf"
    case leftThird = "leftThird"
    case centerThird = "centerThird"
    case rightThird = "rightThird"
    case topLeft = "topLeft"
    case topRight = "topRight"
    case bottomLeft = "bottomLeft"
    case bottomRight = "bottomRight"
    case center80 = "center80"
    case maximize = "maximize"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .leftHalf: return "Nửa Trái"
        case .rightHalf: return "Nửa Phải"
        case .topHalf: return "Nửa Trên"
        case .bottomHalf: return "Nửa Dưới"
        case .leftThird: return "1/3 Trái"
        case .centerThird: return "1/3 Giữa"
        case .rightThird: return "1/3 Phải"
        case .topLeft: return "Góc Trên Trái"
        case .topRight: return "Góc Trên Phải"
        case .bottomLeft: return "Góc Dưới Trái"
        case .bottomRight: return "Góc Dưới Phải"
        case .center80: return "Căn Giữa (80%)"
        case .maximize: return "Toàn màn hình"
        }
    }

    public var icon: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.inset.filled"
        case .rightHalf: return "rectangle.righthalf.inset.filled"
        case .topHalf: return "rectangle.tophalf.inset.filled"
        case .bottomHalf: return "rectangle.bottomhalf.inset.filled"
        case .leftThird: return "rectangle.split.3x1"
        case .centerThird: return "rectangle.center.inset.filled"
        case .rightThird: return "rectangle.split.3x1.fill"
        case .topLeft: return "uiwindow.split.2x1"
        case .topRight: return "macwindow"
        case .bottomLeft: return "rectangle.bottomhalf.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .center80: return "arrow.up.left.and.arrow.down.right.rectangle"
        case .maximize: return "arrow.up.left.and.arrow.down.right"
        }
    }

    /// Computes target frame in CGWindow / Accessibility coordinates (origin at top-left of main screen).
    public func targetFrame(in visibleScreen: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        // Convert NSScreen visibleFrame (bottom-left origin) to Accessibility screen coordinates (top-left origin)
        let axMinX = visibleScreen.minX
        let axMinY = primaryScreenHeight - visibleScreen.maxY
        let w = visibleScreen.width
        let h = visibleScreen.height

        switch self {
        case .leftHalf:
            return CGRect(x: axMinX, y: axMinY, width: floor(w / 2), height: h)
        case .rightHalf:
            return CGRect(x: axMinX + floor(w / 2), y: axMinY, width: ceil(w / 2), height: h)
        case .topHalf:
            return CGRect(x: axMinX, y: axMinY, width: w, height: floor(h / 2))
        case .bottomHalf:
            return CGRect(x: axMinX, y: axMinY + floor(h / 2), width: w, height: ceil(h / 2))
        case .leftThird:
            return CGRect(x: axMinX, y: axMinY, width: floor(w / 3), height: h)
        case .centerThird:
            return CGRect(x: axMinX + floor(w / 3), y: axMinY, width: floor(w / 3), height: h)
        case .rightThird:
            return CGRect(x: axMinX + floor(w * 2 / 3), y: axMinY, width: ceil(w / 3), height: h)
        case .topLeft:
            return CGRect(x: axMinX, y: axMinY, width: floor(w / 2), height: floor(h / 2))
        case .topRight:
            return CGRect(x: axMinX + floor(w / 2), y: axMinY, width: ceil(w / 2), height: floor(h / 2))
        case .bottomLeft:
            return CGRect(x: axMinX, y: axMinY + floor(h / 2), width: floor(w / 2), height: ceil(h / 2))
        case .bottomRight:
            return CGRect(x: axMinX + floor(w / 2), y: axMinY + floor(h / 2), width: ceil(w / 2), height: ceil(h / 2))
        case .center80:
            let cw = round(w * 0.82)
            let ch = round(h * 0.84)
            return CGRect(x: axMinX + round((w - cw) / 2), y: axMinY + round((h - ch) / 2), width: cw, height: ch)
        case .maximize:
            return CGRect(x: axMinX, y: axMinY, width: w, height: h)
        }
    }
}

public struct QuickChecklistItem: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var title: String
    public var isDone: Bool = false

    public init(id: UUID = UUID(), title: String, isDone: Bool = false) {
        self.id = id
        self.title = title
        self.isDone = isDone
    }
}

public enum StickyColorTheme: String, Codable, CaseIterable, Identifiable {
    case yellow
    case sand
    case lavender
    case sky
    case mint
    case rose
    case charcoal
    case glass

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .yellow: return "Vàng Gold"
        case .sand: return "Cát Be"
        case .lavender: return "Tím Lavender"
        case .sky: return "Xanh Biển"
        case .mint: return "Xanh Mint"
        case .rose: return "Hồng San hô"
        case .charcoal: return "Than Chì"
        case .glass: return "Xám Khói"
        }
    }

    /// Display order matching the 8 color dots in the SideNotes/MFinder footer:
    /// Yellow, Sand/Orange, Lavender, Sky, Mint, Rose, Charcoal, Gray
    public static var palette: [StickyColorTheme] { [.yellow, .sand, .lavender, .sky, .mint, .rose, .charcoal, .glass] }

    /// Suggests the first palette colour not yet used so neighbouring dock tabs stay distinguishable.
    public static func suggested(excluding used: [StickyColorTheme]) -> StickyColorTheme {
        palette.first(where: { !used.contains($0) }) ?? palette[used.count % palette.count]
    }

    /// Light/dark sRGB pairs tuned to the authentic pastel palette.
    private var rgb: (light: (Double, Double, Double), dark: (Double, Double, Double)) {
        switch self {
        case .yellow: return ((184, 128, 20), (246, 194, 78))
        case .sand: return ((168, 122, 78), (228, 196, 158))
        case .lavender: return ((104, 82, 170), (180, 160, 242))
        case .sky: return ((34, 104, 160), (112, 182, 238))
        case .mint: return ((40, 138, 88), (118, 214, 156))
        case .rose: return ((182, 68, 94), (242, 146, 166))
        case .charcoal: return ((45, 52, 60), (120, 130, 142))
        case .glass: return ((34, 118, 104), (106, 212, 188))
        }
    }

    private func adaptive(_ build: @escaping (_ isDark: Bool, _ tint: NSColor) -> NSColor) -> Color {
        let pair = rgb
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? pair.dark : pair.light
            let tint = NSColor(srgbRed: c.0 / 255, green: c.1 / 255, blue: c.2 / 255, alpha: 1)
            return build(isDark, tint)
        })
    }

    /// Theme tint (icons, stripes, progress, focus rings).
    public var accentColor: Color {
        adaptive { _, tint in tint }
    }

    /// Authentic solid pastel surface matching the SideNotes / MFinder reference card.
    public var cardPastelBackground: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            switch self {
            case .lavender:
                return isDark
                    ? NSColor(srgbRed: 52/255, green: 42/255, blue: 70/255, alpha: 1)
                    : NSColor(srgbRed: 217/255, green: 196/255, blue: 248/255, alpha: 1)
            case .yellow:
                return isDark
                    ? NSColor(srgbRed: 66/255, green: 56/255, blue: 30/255, alpha: 1)
                    : NSColor(srgbRed: 254/255, green: 232/255, blue: 157/255, alpha: 1)
            case .sky:
                return isDark
                    ? NSColor(srgbRed: 30/255, green: 50/255, blue: 72/255, alpha: 1)
                    : NSColor(srgbRed: 194/255, green: 226/255, blue: 254/255, alpha: 1)
            case .sand:
                return isDark
                    ? NSColor(srgbRed: 60/255, green: 50/255, blue: 40/255, alpha: 1)
                    : NSColor(srgbRed: 233/255, green: 213/255, blue: 185/255, alpha: 1)
            case .mint:
                return isDark
                    ? NSColor(srgbRed: 30/255, green: 56/255, blue: 44/255, alpha: 1)
                    : NSColor(srgbRed: 197/255, green: 242/255, blue: 219/255, alpha: 1)
            case .rose:
                return isDark
                    ? NSColor(srgbRed: 64/255, green: 34/255, blue: 42/255, alpha: 1)
                    : NSColor(srgbRed: 253/255, green: 202/255, blue: 213/255, alpha: 1)
            case .charcoal:
                return isDark
                    ? NSColor(srgbRed: 44/255, green: 48/255, blue: 54/255, alpha: 1)
                    : NSColor(srgbRed: 220/255, green: 224/255, blue: 228/255, alpha: 1)
            case .glass:
                return isDark
                    ? NSColor(srgbRed: 28/255, green: 54/255, blue: 50/255, alpha: 1)
                    : NSColor(srgbRed: 198/255, green: 236/255, blue: 229/255, alpha: 1)
            }
        })
    }

    /// High contrast text & icon color on top of the pastel background.
    public var tabTextColor: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if isDark {
                return NSColor.white.withAlphaComponent(0.92)
            }
            switch self {
            case .lavender: return NSColor(srgbRed: 78/255, green: 50/255, blue: 124/255, alpha: 1)
            case .yellow: return NSColor(srgbRed: 110/255, green: 80/255, blue: 14/255, alpha: 1)
            case .sky: return NSColor(srgbRed: 20/255, green: 70/255, blue: 118/255, alpha: 1)
            case .sand: return NSColor(srgbRed: 98/255, green: 72/255, blue: 46/255, alpha: 1)
            case .mint: return NSColor(srgbRed: 22/255, green: 90/255, blue: 56/255, alpha: 1)
            case .rose: return NSColor(srgbRed: 130/255, green: 42/255, blue: 64/255, alpha: 1)
            case .charcoal: return NSColor(srgbRed: 48/255, green: 54/255, blue: 62/255, alpha: 1)
            case .glass: return NSColor(srgbRed: 22/255, green: 80/255, blue: 72/255, alpha: 1)
            }
        })
    }

    /// Deeper stop for prominent gradients (white text stays legible in both appearances).
    public var accentDeep: Color {
        let pair = rgb
        return Color(nsColor: NSColor(name: nil) { _ in
            let c = pair.light
            return NSColor(srgbRed: c.0 / 255 * 0.78, green: c.1 / 255 * 0.78, blue: c.2 / 255 * 0.82, alpha: 1)
        })
    }

    /// Prominent fill matching `TransToolsActionButtonStyle(prominent: true)`.
    public var prominentGradient: LinearGradient {
        let pair = rgb
        let top = Color(red: pair.light.0 / 255 * 1.06, green: pair.light.1 / 255 * 1.06, blue: pair.light.2 / 255 * 1.06)
        return LinearGradient(colors: [top, accentDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Note body surface: uses cardPastelBackground for authentic sticky notes look.
    public var backgroundColor: Color {
        cardPastelBackground
    }

    /// Header / toolbar wash.
    public var headerBackground: Color {
        cardPastelBackground
    }

    public var borderColor: Color {
        accentColor.opacity(0.30)
    }
}

public enum StickyDockEdge: String, Codable {
    case none
    case left
    case right
}

public struct StickyNoteItem: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var title: String
    public var content: String
    public var checklist: [QuickChecklistItem]
    public var colorTheme: StickyColorTheme
    public var isPinned: Bool
    public var opacity: Double
    public var isCollapsed: Bool
    public var dockEdge: StickyDockEdge
    public var isDetached: Bool = false
    public var detachedX: CGFloat? = nil
    public var detachedY: CGFloat? = nil
    public var detachedWidth: CGFloat? = nil
    public var detachedHeight: CGFloat? = nil
    public var fontSize: Double? = 13.0
    public var createdAt: Date
    public var updatedAt: Date

    public var resolvedFontSize: CGFloat {
        CGFloat(fontSize ?? 13.0)
    }

    public init(
        id: UUID = UUID(),
        title: String = "",
        content: String = "",
        checklist: [QuickChecklistItem] = [],
        colorTheme: StickyColorTheme = .yellow,
        isPinned: Bool = true,
        opacity: Double = 1.0,
        isCollapsed: Bool = false,
        dockEdge: StickyDockEdge = .none,
        isDetached: Bool = false,
        detachedX: CGFloat? = nil,
        detachedY: CGFloat? = nil,
        detachedWidth: CGFloat? = nil,
        detachedHeight: CGFloat? = nil,
        fontSize: Double? = 13.0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.checklist = checklist
        self.colorTheme = colorTheme
        self.isPinned = isPinned
        self.opacity = opacity
        self.isCollapsed = isCollapsed
        self.dockEdge = dockEdge
        self.isDetached = isDetached
        self.detachedX = detachedX
        self.detachedY = detachedY
        self.detachedWidth = detachedWidth
        self.detachedHeight = detachedHeight
        self.fontSize = fontSize
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, content, checklist, colorTheme, isPinned, opacity, isCollapsed, dockEdge
        case isDetached, detachedX, detachedY, detachedWidth, detachedHeight, fontSize
        case createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
        self.checklist = try container.decodeIfPresent([QuickChecklistItem].self, forKey: .checklist) ?? []
        self.colorTheme = try container.decodeIfPresent(StickyColorTheme.self, forKey: .colorTheme) ?? .yellow
        self.isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? true
        self.opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
        self.isCollapsed = try container.decodeIfPresent(Bool.self, forKey: .isCollapsed) ?? false
        self.dockEdge = try container.decodeIfPresent(StickyDockEdge.self, forKey: .dockEdge) ?? .none
        self.isDetached = try container.decodeIfPresent(Bool.self, forKey: .isDetached) ?? false
        self.detachedX = try container.decodeIfPresent(CGFloat.self, forKey: .detachedX)
        self.detachedY = try container.decodeIfPresent(CGFloat.self, forKey: .detachedY)
        self.detachedWidth = try container.decodeIfPresent(CGFloat.self, forKey: .detachedWidth)
        self.detachedHeight = try container.decodeIfPresent(CGFloat.self, forKey: .detachedHeight)
        self.fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? 13.0
        self.createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
}

public enum MacQuickControlTab: String, CaseIterable, Identifiable {
    case controls = "controls"
    case keepAwake = "keepAwake"
    case system = "system"
    case battery = "battery"
    case windowSnap = "windowSnap"
    case capture = "capture"

    // Backward compatibility cases
    case cpuMemory = "cpuMemory"
    case network = "network"
    case disks = "disks"

    public static var allCases: [MacQuickControlTab] {
        // Capture lives in the popover's quick action strip now.
        [.controls, .keepAwake, .system, .battery, .windowSnap]
    }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .controls: return "Điều khiển"
        case .keepAwake: return "Chống ngủ"
        case .system, .cpuMemory, .network, .disks: return "Hệ thống"
        case .battery: return "Pin"
        case .windowSnap: return "Cửa sổ"
        case .capture: return "Chụp & Quay"
        }
    }

    public var icon: String {
        switch self {
        case .controls: return "slider.horizontal.3"
        case .keepAwake: return "moon.zzz"
        case .system, .cpuMemory: return "cpu"
        case .network: return "network"
        case .disks: return "externaldrive"
        case .battery: return "battery.100"
        case .windowSnap: return "macwindow"
        case .capture: return "viewfinder"
        }
    }
}

/// How hot the Mac is, from macOS's own thermal pressure (available on every Mac).
enum ThermalStatus {
    case nominal, fair, serious, critical

    static var current: ThermalStatus { ThermalStatus(ProcessInfo.processInfo.thermalState) }

    init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        default: self = .nominal
        }
    }

    var title: String {
        switch self {
        case .nominal: return "Mát"
        case .fair: return "Ấm"
        case .serious: return "Nóng"
        case .critical: return "Rất nóng"
        }
    }
}

public struct MacOperationHistoryItem: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var title: String
    public var timestamp: Date = Date()
    public var filePath: String?

    public init(id: UUID = UUID(), title: String, timestamp: Date = Date(), filePath: String? = nil) {
        self.id = id
        self.title = title
        self.timestamp = timestamp
        self.filePath = filePath
    }
}

public struct MacSystemSnapshot: Equatable {
    public var diskFreeBytes: Int64 = 0
    public var diskTotalBytes: Int64 = 0
    public var physicalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    public var memoryUsedBytes: Int64 = 0
    public var cpuUsagePercent: Double = 12.0
    public var cpuCoreCount: Int = ProcessInfo.processInfo.activeProcessorCount
    public var uptimeSeconds: TimeInterval = ProcessInfo.processInfo.systemUptime
    public var localIPAddress: String = "—"
    public var gatewayIPAddress: String = "—"
    public var networkInterfaceName: String = "en0"
    public var hostName: String = Host.current().localizedName ?? "Mac"
    public var osVersionString: String = ProcessInfo.processInfo.operatingSystemVersionString
    public var showHiddenFiles: Bool = false
    public var showDesktopIcons: Bool = true
    public var isDarkMode: Bool = false
    public var isMuted: Bool = false

    // Battery & Power Telemetry (100% Unlocked)
    public var hasBattery: Bool = true
    public var batteryPercent: Int = 100
    public var isCharging: Bool = false
    public var isACPowered: Bool = true
    public var batteryTimeRemaining: String = "Đã sạc đầy"
    public var batteryCycleCount: Int = 0
    public var batteryMaxCapacityPercent: Int = 100
    /// Capacity lost versus the factory design (độ chai pin), 0–100.
    public var batteryWearPercent: Int { max(0, 100 - batteryMaxCapacityPercent) }
    /// Factory design capacity and today's full-charge capacity in mAh (nil if unreported).
    public var batteryDesignCapacityMAh: Int?
    public var batteryFullChargeCapacityMAh: Int?
    /// Cycles the battery is rated for (e.g. 1000 on Apple silicon MacBooks).
    public var batteryDesignCycleCount: Int?
    /// nil when macOS does not report a battery temperature (no made-up value).
    public var batteryTemperatureC: Double?
    /// Hottest chip die in °C; nil where the sensors are not readable.
    public var chipTemperatureC: Double?
    public var batteryCondition: String = "Bình thường"

    // External / Mounted Volumes
    public var externalVolumes: [URL] = []

    public var diskUsageFraction: Double {
        guard diskTotalBytes > 0 else { return 0 }
        let used = max(0, diskTotalBytes - diskFreeBytes)
        return Double(used) / Double(diskTotalBytes)
    }

    public var diskSummaryText: String {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        let freeStr = fmt.string(fromByteCount: diskFreeBytes)
        let totalStr = fmt.string(fromByteCount: diskTotalBytes)
        return "Trống \(freeStr) / \(totalStr)"
    }

    public var memoryUsageFraction: Double {
        let total = Int64(physicalMemoryBytes)
        guard total > 0 else { return 0 }
        return min(1.0, max(0, Double(memoryUsedBytes) / Double(total)))
    }

    public var memorySummaryText: String {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .memory
        let usedStr = fmt.string(fromByteCount: memoryUsedBytes)
        let totalStr = fmt.string(fromByteCount: Int64(physicalMemoryBytes))
        return "\(usedStr) / \(totalStr)"
    }

    public var uptimeSummaryText: String {
        let total = Int(max(0, uptimeSeconds))
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let mins = (total % 3600) / 60
        if days > 0 {
            return "\(days) ngày \(hours) giờ"
        }
        return "\(hours) giờ \(mins) phút"
    }
}

// MARK: - String Vietnamese Accent & Case Helpers

extension String {
    public func removingVietnameseAccents() -> String {
        let mutable = NSMutableString(string: self) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        let decomposed = (mutable as String)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
        return decomposed
    }

    public func toKebabSlug() -> String {
        let clean = self.removingVietnameseAccents().lowercased()
        let allowed = clean.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) {
                return Character(scalar)
            }
            return "-"
        }
        let raw = String(allowed)
        let parts = raw.split(separator: "-").filter { !$0.isEmpty }
        return parts.joined(separator: "-")
    }

    public var shellEscapedPath: String {
        if rangeOfCharacter(from: CharacterSet(charactersIn: " \t\"'\\()$!&|;<>?*[]{}~`")) == nil {
            return self
        }
        return "'" + replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

// MARK: - Notes at Screen Edge Position
public enum NotesDockPosition: String, Codable, CaseIterable {
    case right = "right"
    case left = "left"

    public var title: String {
        switch self {
        case .right: return "Cạnh phải màn hình (Mặc định)"
        case .left: return "Cạnh trái màn hình"
        }
    }
}

// MARK: - MacUtilitiesManager

@MainActor
public final class MacUtilitiesManager: ObservableObject {
    public static let shared = MacUtilitiesManager()

    /// Legacy entry point kept for callers that open a section (popover, Finder toolbar,
    /// mascot); it follows `selectedTool` and setting it selects that section's main tool.
    @Published public var selectedSection: MacUtilitySection = .finderRename {
        didSet {
            if selectedTool.section != selectedSection { selectedTool = .tool(for: selectedSection) }
        }
    }
    @Published public var selectedTool: MacUtilityTool = MacUtilityTool(rawValue: UserDefaults.standard.string(forKey: "TransTools_UtilityTool") ?? "") ?? .rename {
        didSet {
            UserDefaults.standard.set(selectedTool.rawValue, forKey: "TransTools_UtilityTool")
            if selectedSection != selectedTool.section { selectedSection = selectedTool.section }
        }
    }
    @Published public var statusMessage: String = ""
    @Published public var isStatusError: Bool = false

    // 1. Finder Context State
    @Published public var currentFinderFolder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    @Published public var currentFinderSelection: [URL] = []
    @Published public var selectedNewFileTemplate: NewFileTemplate = .txt
    @Published public var customNewFileName: String = ""
    @Published public var copyPathStyle: CopyPathStyle = .posix

    // 2. Batch Rename State
    @Published public var renameFiles: [URL] = []
    @Published public var renameMode: BatchRenameMode = .pattern
    @Published public var renamePattern: String = "{name}_{###}"
    @Published public var renameStartNumber: Int = 1
    @Published public var renameNumberPadding: Int = 3
    @Published public var renameFindText: String = ""
    @Published public var renameReplaceText: String = ""
    @Published public var renameUseRegex: Bool = false
    @Published public var renamePrefix: String = ""
    @Published public var renameSuffix: String = ""
    @Published public var renameCaseStyle: BatchRenameCaseStyle = .keep
    @Published public var renameCustomExtension: String = ""
    @Published public var lastRenameUndoStack: [FileMovePair] = []
    @Published public var lastOrganizeUndoStack: [FileMovePair] = []

    // 3. Drop Tray (Khay giữ file tạm) State
    @Published public var dropTrayItems: [URL] = []
    @Published public var isFloatingDropTrayVisible: Bool = false

    // 4. System Control & Window Snap State
    @Published public var selectedControlTab: MacQuickControlTab = .battery
    @Published public var isKeepAwakeActive: Bool = false
    @Published public var keepAwakeDuration: KeepAwakeDuration = .indefinite
    @Published public var systemSnapshot = MacSystemSnapshot()
    @Published public var lastActiveExternalApp: NSRunningApplication?

    // 5. Quick Sticky Notes, Checklist, Archive Inspector & Cull Photo Rating
    @Published public var stickyNotes: [StickyNoteItem] = [] {
        didSet {
            persistNotes()
            noteTextChanged(from: oldValue)
        }
    }
    /// Notes folder (file, history, trash). Swapped for a temporary folder in tests.
    var noteLocation = NoteStorageLocation.standard
    /// Deleted notes kept 30 days ("Thùng rác ghi chú").
    @Published var deletedNotes: [DeletedNote] = []
    @Published var archivedNotes: [StickyNoteItem] = []
    var dirtyNoteIDs: Set<UUID> = []
    var noteHistoryTimer: Timer?
    @Published public var activeStickyNoteIndex: Int = 0 {
        didSet {
            UserDefaults.standard.set(activeStickyNoteIndex, forKey: "TransTools_ActiveStickyNoteIndex")
        }
    }
    @Published public var isDockedSlideOut: Bool = false
    @Published public var isRightDockHandleVisible: Bool = false
    @Published public var isRightDockDrawerOpen: Bool = false
    @Published public var activeFlyoutNoteId: UUID? = nil
    @Published public var hoveredDockNoteId: UUID? = nil
    @Published public var pinnedOpenNoteId: UUID? = nil
    @Published public var isDockTabsPeeking: Bool = false
    /// Set once the user types into the open card; keeps it open after the pointer leaves.
    @Published public var editingNoteId: UUID? = nil
    private var exitHoverTimer: Timer?
    private var hoverDwellTimer: Timer?
    private var hoverCandidateNoteId: UUID?
    private var isPeekCardHovered = false

    // Restoring persisted values must not re-enter the shared manager through a panel.
    private var isRestoringPreferences = true

    // Notes at the screen edge settings (Chuẩn MFinder)
    @Published public var notesDockPosition: NotesDockPosition = .right {
        didSet {
            guard !isRestoringPreferences else { return }
            UserDefaults.standard.set(notesDockPosition.rawValue, forKey: "TransTools_NotesDockPosition")
            QuickNotePanelController.shared.updateHandlePosition()
        }
    }
    @Published public var notesEdgeEnabled: Bool = true {
        didSet {
            guard !isRestoringPreferences else { return }
            UserDefaults.standard.set(notesEdgeEnabled, forKey: "TransTools_NotesEdgeEnabled")
            if notesEdgeEnabled {
                QuickNotePanelController.shared.showHandle()
            } else {
                QuickNotePanelController.shared.hideHandle()
            }
        }
    }
    @Published public var notesHoverDelay: Double = 0.20 {
        didSet {
            UserDefaults.standard.set(notesHoverDelay, forKey: "TransTools_NotesHoverDelay")
        }
    }
    @Published public var quickStickyNoteText: String = "" {
        didSet {
            UserDefaults.standard.set(quickStickyNoteText, forKey: "TransTools_QuickStickyNoteText")
            if !stickyNotes.isEmpty {
                let idx = min(max(0, activeStickyNoteIndex), stickyNotes.count - 1)
                if stickyNotes[idx].content != quickStickyNoteText {
                    stickyNotes[idx].content = quickStickyNoteText
                }
            }
        }
    }
    @Published public var quickChecklistItems: [QuickChecklistItem] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(quickChecklistItems) {
                UserDefaults.standard.set(data, forKey: "TransTools_QuickChecklistItems")
            }
        }
    }
    @Published public var isFloatingQuickNoteVisible: Bool = false
    @Published public var isFloatingFinderToolbarVisible: Bool = false
    @Published public var archiveFormat: ArchiveFormat = .zip
    @Published public var archiveCustomName: String = ""
    @Published public var archiveCleanJunk: Bool = true
    @Published public var inspectedArchiveURL: URL?
    @Published public var inspectedArchiveEntries: [String] = []
    @Published public var photoRatings: [String: Int] = [:] {
        didSet { UserDefaults.standard.set(photoRatings, forKey: "TransTools_PhotoRatings") }
    }
    /// "Hoạt động gần đây": real file operations only, newest first (see ActivityLog.swift).
    @Published var activity: [MacOperationRecord] = []
    var activityStore = ActivityLogStore()
    @Published public var spotlightSearchQuery: String = ""
    @Published public var spotlightSearchResults: [URL] = []

    // 6. Menu Bar Panel Dimensions & Dynamic Arrow Anchor
    @Published public var menuBarPanelWidth: CGFloat = {
        let saved = UserDefaults.standard.double(forKey: "transTools.menuBarPanelWidth")
        if saved == 395 || saved == 415 || saved <= 0 {
            return 360
        }
        return (saved >= 330 && saved <= 560) ? CGFloat(saved) : 360
    }() {
        didSet { UserDefaults.standard.set(Double(menuBarPanelWidth), forKey: "transTools.menuBarPanelWidth") }
    }

    @Published public var menuBarPanelHeight: CGFloat = {
        let saved = UserDefaults.standard.double(forKey: "transTools.menuBarPanelHeight")
        if saved == 520 || saved == 525 || saved == 540 || saved <= 0 {
            return 530
        }
        return (saved >= 400 && saved <= 750) ? CGFloat(saved) : 530
    }() {
        didSet { UserDefaults.standard.set(Double(menuBarPanelHeight), forKey: "transTools.menuBarPanelHeight") }
    }

    @Published public var panelArrowX: CGFloat = 180

    public func setMenuBarPanelSize(width: CGFloat, height: CGFloat) {
        menuBarPanelWidth = max(330, min(560, width))
        menuBarPanelHeight = max(360, min(750, height))
    }

    private var caffeinateProcess: Process?
    private var workspaceObserver: NSObjectProtocol?

    private init() {
        quickStickyNoteText = UserDefaults.standard.string(forKey: "TransTools_QuickStickyNoteText") ?? ""
        if let data = UserDefaults.standard.data(forKey: "TransTools_QuickChecklistItems"),
           let items = try? JSONDecoder().decode([QuickChecklistItem].self, from: data) {
            quickChecklistItems = items
        }

        // Initialize or Migrate Sticky Notes
        if let notes = NoteStore(location: noteLocation).load(), !notes.isEmpty {
            stickyNotes = notes
            let savedIndex = UserDefaults.standard.integer(forKey: "TransTools_ActiveStickyNoteIndex")
            activeStickyNoteIndex = min(max(0, savedIndex), notes.count - 1)
        } else if let data = UserDefaults.standard.data(forKey: "TransTools_StickyNotes_V2"),
           let notes = try? JSONDecoder().decode([StickyNoteItem].self, from: data), !notes.isEmpty {
            // First launch with the file store: move the notes over (the old key is kept as is).
            stickyNotes = notes
            persistNotes()
            let savedIndex = UserDefaults.standard.integer(forKey: "TransTools_ActiveStickyNoteIndex")
            activeStickyNoteIndex = min(max(0, savedIndex), notes.count - 1)
        } else {
            let initialNote = StickyNoteItem(
                title: "Ghi chú nhanh",
                content: quickStickyNoteText,
                checklist: quickChecklistItems,
                colorTheme: .yellow
            )
            stickyNotes = [initialNote]
            activeStickyNoteIndex = 0
        }

        if let savedRatings = UserDefaults.standard.dictionary(forKey: "TransTools_PhotoRatings") as? [String: Int] {
            photoRatings = savedRatings
        }
        // The old "Lịch sử thao tác" only held status messages, so it is not carried over.
        activity = activityStore.load()
        deletedNotes = NoteTrashStore(location: noteLocation).load()
        archivedNotes = NoteArchiveStore(location: noteLocation).load()
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MacUtilitiesManager.shared.flushNoteHistory() }
        }

        // Notes at Screen Edge settings restoration
        if let posRaw = UserDefaults.standard.string(forKey: "TransTools_NotesDockPosition"),
           let pos = NotesDockPosition(rawValue: posRaw) {
            notesDockPosition = pos
        }
        if UserDefaults.standard.object(forKey: "TransTools_NotesEdgeEnabled") != nil {
            notesEdgeEnabled = UserDefaults.standard.bool(forKey: "TransTools_NotesEdgeEnabled")
        }
        let delay = UserDefaults.standard.double(forKey: "TransTools_NotesHoverDelay")
        if delay > 0 {
            notesHoverDelay = delay
        }

        isRestoringPreferences = false
        observeActiveExternalApp()
        refreshSystemSnapshot()
        // Tests share this singleton; never start caffeinate from a test run.
        if NSClassFromString("XCTestCase") == nil {
            restoreKeepAwake()
        }
    }

    private func observeActiveExternalApp() {
        let myBundleID = Bundle.main.bundleIdentifier ?? "local.mactools.transtools"
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != myBundleID {
            lastActiveExternalApp = front
        }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let currentID = Bundle.main.bundleIdentifier ?? "local.mactools.transtools"
            if app.bundleIdentifier != currentID {
                Task { @MainActor [weak self] in
                    self?.lastActiveExternalApp = app
                }
            }
        }
    }

    /// Shows a status message. File operations are recorded separately with `recordOperation`.
    public func notify(_ message: String, isError: Bool = false) {
        statusMessage = message
        isStatusError = isError
    }

    // MARK: - Finder Integration (Sync Selection & Active Folder)

    /// Reads the current Finder folder and selected items via AppleScript, falling back to Desktop/Home if Finder has no window.
    private nonisolated static let finderScriptQueue = DispatchQueue(label: "com.transtools.finder.applescript", qos: .utility)

    private nonisolated static let finderSyncScriptSource = """
    tell application "Finder"
        set targetFolderPosix to ""
        try
            set targetFolder to (insertion location as alias)
            set targetFolderPosix to POSIX path of targetFolder
        on error
            try
                set targetFolder to ( target of front Finder window as alias )
                set targetFolderPosix to POSIX path of targetFolder
            end try
        end try
        set selectedPosixList to {}
        try
            set sel to selection
            repeat with itemRef in sel
                set end of selectedPosixList to POSIX path of (itemRef as alias)
            end repeat
        end try
        set AppleScript's text item delimiters to linefeed
        return targetFolderPosix & linefeed & (selectedPosixList as text)
    end tell
    """

    nonisolated static func parseFinderScriptOutput(_ output: String) -> (folderURL: URL?, selectedURLs: [URL]) {
        var folderURL: URL?
        // Line 1 is the folder (possibly empty); the rest is the selection.
        // Filtering empties before splitting would treat the first selected
        // item as the folder when Finder reports none.
        let lines = output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let first = lines.first, !first.isEmpty {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: first, isDirectory: &isDir) {
                folderURL = isDir.boolValue ? URL(fileURLWithPath: first) : URL(fileURLWithPath: first).deletingLastPathComponent()
            }
        }
        let selectedURLs = lines.dropFirst().compactMap { path -> URL? in
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
            return URL(fileURLWithPath: path)
        }
        return (folderURL, selectedURLs)
    }

    private nonisolated static func executeFinderSyncScript() -> (folderURL: URL?, selectedURLs: [URL]) {
        guard let script = NSAppleScript(source: finderSyncScriptSource) else {
            return (nil, [])
        }
        var errorDict: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorDict)
        guard errorDict == nil, let output = descriptor.stringValue else {
            return (nil, [])
        }
        return parseFinderScriptOutput(output)
    }

    private func applyFinderSyncResult(
        folderURL: URL?,
        selectedURLs: [URL],
        loadIntoRename: Bool,
        announce: Bool
    ) {
        // Assign only real changes: every write re-renders views observing the manager.
        var newFolder: URL?
        if let folderURL {
            newFolder = folderURL
        } else if let firstSel = selectedURLs.first {
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: firstSel.path, isDirectory: &isDir)
            newFolder = isDir.boolValue ? firstSel : firstSel.deletingLastPathComponent()
        }
        if let newFolder, newFolder != currentFinderFolder { currentFinderFolder = newFolder }
        if selectedURLs != currentFinderSelection { currentFinderSelection = selectedURLs }
        guard announce || loadIntoRename else { return }
        if loadIntoRename, !selectedURLs.isEmpty {
            renameFiles = selectedURLs
            notify("Đã nạp \(selectedURLs.count) mục đang chọn từ Finder.")
        } else if !selectedURLs.isEmpty {
            notify("Finder: Đang chọn \(selectedURLs.count) mục tại \(currentFinderFolder.lastPathComponent).")
        } else {
            notify("Thư mục Finder hiện tại: \(currentFinderFolder.path)")
        }
    }

    /// Runs Finder AppleScript off `@MainActor` on a utility serial queue so background toolbar polling never stalls the UI.
    public func syncFromFinderAsync(loadIntoRename: Bool = false, announce: Bool = false) async {
        let parsed: (folderURL: URL?, selectedURLs: [URL]) = await withCheckedContinuation { continuation in
            Self.finderScriptQueue.async {
                continuation.resume(returning: Self.executeFinderSyncScript())
            }
        }
        applyFinderSyncResult(
            folderURL: parsed.folderURL,
            selectedURLs: parsed.selectedURLs,
            loadIntoRename: loadIntoRename,
            announce: announce
        )
    }

    /// `announce: false` refreshes silently (background polling must not overwrite the
    /// status of the last real action or flood the history).
    public func syncFromFinder(loadIntoRename: Bool = false, announce: Bool = true) {
        let parsed = Self.executeFinderSyncScript()
        applyFinderSyncResult(
            folderURL: parsed.folderURL,
            selectedURLs: parsed.selectedURLs,
            loadIntoRename: loadIntoRename,
            announce: announce
        )
    }

    public func chooseTargetFolderPanel() {
        let panel = NSOpenPanel()
        panel.title = "Chọn thư mục làm việc"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = currentFinderFolder
        if panel.runModal() == .OK, let url = panel.url {
            currentFinderFolder = url
            notify("Đã chọn thư mục: \(url.path)")
        }
    }

    // MARK: - 1. Finder Essentials: New File, Copy Path, Open Terminal/Editor, Hidden Files, Organize

    @discardableResult
    public func createNewFile(template: NewFileTemplate? = nil, customName: String? = nil, in directory: URL? = nil, revealInFinder: Bool = true) -> URL? {
        let tpl = template ?? selectedNewFileTemplate
        let folder = directory ?? currentFinderFolder
        let rawName = (customName ?? customNewFileName).trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName: String
        if rawName.isEmpty {
            baseName = tpl.defaultBaseName
        } else if rawName.lowercased().hasSuffix(".\(tpl.rawValue)") {
            baseName = String(rawName.dropLast(tpl.rawValue.count + 1))
        } else {
            baseName = rawName
        }

        let fm = FileManager.default
        var candidateURL = folder.appendingPathComponent("\(baseName).\(tpl.rawValue)")
        var index = 2
        while fm.fileExists(atPath: candidateURL.path) {
            candidateURL = folder.appendingPathComponent("\(baseName) \(index).\(tpl.rawValue)")
            index += 1
        }

        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try tpl.templateData.write(to: candidateURL, options: .atomic)
            if tpl == .shell || tpl == .python {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: candidateURL.path)
            }
            if revealInFinder {
                NSWorkspace.shared.activateFileViewerSelecting([candidateURL])
            }
            recordOperation(.createFile, title: "Tạo \(candidateURL.lastPathComponent)", urls: [candidateURL])
            notify("Đã tạo file mới: \(candidateURL.lastPathComponent)")
            return candidateURL
        } catch {
            notify("Không thể tạo file: \(error.localizedDescription)", isError: true)
            return nil
        }
    }

    public func copyFinderPaths(urls: [URL]? = nil, style: CopyPathStyle? = nil) {
        let chosenStyle = style ?? copyPathStyle
        var targets = urls ?? []
        if targets.isEmpty {
            syncFromFinder(announce: false)
            targets = currentFinderSelection.isEmpty ? [currentFinderFolder] : currentFinderSelection
        }
        let formatted = targets.map { url -> String in
            switch chosenStyle {
            case .posix:
                return url.path
            case .terminalEscaped:
                return url.path.shellEscapedPath
            case .fileNameOnly:
                return url.lastPathComponent
            case .fileURL:
                return url.absoluteString
            }
        }.joined(separator: "\n")

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(formatted, forType: .string)
        notify("Đã sao chép \(targets.count) đường dẫn (\(chosenStyle.title)).")
    }

    public func openTerminal(at directory: URL? = nil, preferredApp: String = "Terminal") {
        let targetDir = directory ?? currentFinderFolder
        let appCandidates: [String]
        if preferredApp == "iTerm" {
            appCandidates = ["/Applications/iTerm.app", "/System/Applications/Utilities/Terminal.app"]
        } else {
            appCandidates = ["/System/Applications/Utilities/Terminal.app", "/Applications/iTerm.app"]
        }
        guard let appPath = appCandidates.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            notify("Không tìm thấy ứng dụng Terminal.", isError: true)
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([targetDir], withApplicationAt: URL(fileURLWithPath: appPath), configuration: config) { [weak self] _, error in
            Task { @MainActor in
                if let error {
                    self?.notify("Lỗi mở Terminal: \(error.localizedDescription)", isError: true)
                } else {
                    self?.notify("Đã mở Terminal tại \(targetDir.lastPathComponent)")
                }
            }
        }
    }

    public func openVSCode(at directory: URL? = nil, selectedURLs: [URL] = []) {
        let targets = !selectedURLs.isEmpty ? selectedURLs : [directory ?? currentFinderFolder]

        // 1. Try bundle identifier com.microsoft.VSCode
        var appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode")

        // 2. Candidate app paths
        if appURL == nil {
            let candidates = [
                "/Applications/Visual Studio Code.app",
                "\(FileManager.default.homeDirectoryForCurrentUser.path)/Applications/Visual Studio Code.app"
            ]
            if let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
                appURL = URL(fileURLWithPath: path)
            }
        }

        if let appURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open(targets, withApplicationAt: appURL, configuration: config) { [weak self] _, error in
                Task { @MainActor in
                    if let error {
                        self?.notify("Lỗi mở VS Code: \(error.localizedDescription)", isError: true)
                    } else {
                        let name = targets.count == 1 ? targets[0].lastPathComponent : "\(targets.count) mục"
                        self?.notify("Đã mở VS Code tại '\(name)'")
                    }
                }
            }
            return
        }

        // 3. Fallback: try CLI `code`
        let codeCLICandidates = [
            "/usr/local/bin/code",
            "/opt/homebrew/bin/code",
            "\(FileManager.default.homeDirectoryForCurrentUser.path)/bin/code"
        ]
        if let codeCLI = codeCLICandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: codeCLI)
            proc.arguments = targets.map(\.path)
            do {
                try proc.run()
                let name = targets.count == 1 ? targets[0].lastPathComponent : "\(targets.count) mục"
                notify("Đã mở VS Code (CLI) tại '\(name)'")
                return
            } catch {
                // fall through
            }
        }

        // 4. Fallback to general code editors
        openCodeEditor(at: directory, selectedURLs: selectedURLs)
    }

    public func openCodeEditor(at directory: URL? = nil, selectedURLs: [URL] = []) {
        let targets = !selectedURLs.isEmpty ? selectedURLs : [directory ?? currentFinderFolder]
        let editorPaths = [
            "/Applications/Visual Studio Code.app",
            "\(FileManager.default.homeDirectoryForCurrentUser.path)/Applications/Visual Studio Code.app",
            "/Applications/Cursor.app",
            "/Applications/Zed.app",
            "/Applications/Sublime Text.app",
            "/Applications/Xcode.app",
            "/Applications/Antigravity.app"
        ]
        if let appPath = editorPaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            let appURL = URL(fileURLWithPath: appPath)
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open(targets, withApplicationAt: appURL, configuration: config)
            notify("Đã mở \(appURL.deletingPathExtension().lastPathComponent) tại \(targets.first?.lastPathComponent ?? "")")
        } else {
            if let first = targets.first {
                NSWorkspace.shared.open(first)
            }
            notify("Không tìm thấy Code Editor. Đã mở trong Finder.")
        }
    }

    public func toggleHiddenFiles() {
        let nextState = !systemSnapshot.showHiddenFiles
        let value = nextState ? "TRUE" : "FALSE"
        Task.detached {
            let defaultsProc = Process()
            defaultsProc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            defaultsProc.arguments = ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", value]
            try? defaultsProc.run()
            defaultsProc.waitUntilExit()

            let killProc = Process()
            killProc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            killProc.arguments = ["Finder"]
            try? killProc.run()
            killProc.waitUntilExit()

            await MainActor.run {
                self.systemSnapshot.showHiddenFiles = nextState
                self.notify(nextState ? "Đã HIỆN các file ẩn (.*) trong Finder." : "Đã ẨN các file ẩn trong Finder.")
            }
        }
    }

    // MARK: - 2. Batch Rename Engine & Undo

    public var batchRenamePreviews: [BatchRenamePreviewItem] {
        Self.computeRenamePreviews(
            files: renameFiles,
            mode: renameMode,
            pattern: renamePattern,
            startNumber: renameStartNumber,
            numberPadding: renameNumberPadding,
            findText: renameFindText,
            replaceText: renameReplaceText,
            useRegex: renameUseRegex,
            prefix: renamePrefix,
            suffix: renameSuffix,
            caseStyle: renameCaseStyle,
            customExtension: renameCustomExtension
        )
    }

    public nonisolated static func computeRenamePreviews(
        files: [URL],
        mode: BatchRenameMode,
        pattern: String,
        startNumber: Int,
        numberPadding: Int,
        findText: String,
        replaceText: String,
        useRegex: Bool,
        prefix: String,
        suffix: String,
        caseStyle: BatchRenameCaseStyle,
        customExtension: String
    ) -> [BatchRenamePreviewItem] {
        var results: [BatchRenamePreviewItem] = []
        let cleanExtOverride = customExtension
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let todayString = dateFormatter.string(from: Date())

        // Destinations that are themselves batch sources get vacated by the two-phase
        // rename, so they are not disk conflicts (re-numbering a folder in place).
        let sourceKeys = Set(files.map { $0.path.lowercased() })
        var proposals: [(url: URL, originalName: String, proposedName: String, destination: URL, emptyStem: Bool)] = []

        for (idx, url) in files.enumerated() {
            let originalName = url.lastPathComponent
            let ext = url.pathExtension
            let stem = ext.isEmpty ? originalName : String(originalName.dropLast(ext.count + 1))
            let number = max(0, startNumber + idx)

            var newStem = stem
            switch mode {
            case .pattern:
                let tpl = pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "{name}_{###}" : pattern
                var working = tpl
                    .replacingOccurrences(of: "{name}", with: stem)
                    .replacingOccurrences(of: "{date}", with: todayString)
                // Support {###}, {##}, {#}, or {n}
                if let hashRange = working.range(of: #"\{#+\}"#, options: .regularExpression) {
                    let hashCount = working[hashRange].count - 2
                    let formattedNum = String(format: "%0\(max(1, hashCount))d", number)
                    working.replaceSubrange(hashRange, with: formattedNum)
                } else if working.contains("{n}") {
                    let formattedNum = String(format: "%0\(max(1, numberPadding))d", number)
                    working = working.replacingOccurrences(of: "{n}", with: formattedNum)
                }
                newStem = working

            case .findReplace:
                if !findText.isEmpty {
                    if useRegex {
                        if let regex = try? NSRegularExpression(pattern: findText) {
                            let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
                            newStem = regex.stringByReplacingMatches(in: stem, range: range, withTemplate: replaceText)
                        }
                    } else {
                        newStem = stem.replacingOccurrences(of: findText, with: replaceText)
                    }
                }

            case .prefixSuffix:
                newStem = prefix + stem + suffix

            case .caseAndClean:
                break
            }

            // Apply case / accent transformation
            switch caseStyle {
            case .keep:
                break
            case .lower:
                newStem = newStem.lowercased()
            case .upper:
                newStem = newStem.uppercased()
            case .title:
                newStem = newStem.localizedCapitalized
            case .noVietnameseAccent:
                newStem = newStem.removingVietnameseAccents()
            case .kebabSlug:
                newStem = newStem.toKebabSlug()
            }

            let finalExt = cleanExtOverride.isEmpty ? ext : cleanExtOverride
            let proposedName = finalExt.isEmpty ? newStem : "\(newStem).\(finalExt)"
            let destinationURL = url.deletingLastPathComponent().appendingPathComponent(proposedName)
            proposals.append((url, originalName, proposedName, destinationURL, newStem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        }

        var destinationCounts: [String: Int] = [:]
        for p in proposals { destinationCounts[p.destination.path.lowercased(), default: 0] += 1 }

        for p in proposals {
            let key = p.destination.path.lowercased()
            let conflictWithBatch = (destinationCounts[key] ?? 0) > 1
            // Case-insensitive volumes report the file itself for a case-only rename.
            let conflictWithDisk = key != p.url.path.lowercased()
                && !sourceKeys.contains(key)
                && FileManager.default.fileExists(atPath: p.destination.path)

            results.append(
                BatchRenamePreviewItem(
                    id: p.url,
                    originalURL: p.url,
                    originalName: p.originalName,
                    proposedName: p.proposedName,
                    hasConflict: conflictWithBatch || conflictWithDisk || p.emptyStem
                )
            )
        }
        return results
    }

    public func applyBatchRename() {
        let previews = batchRenamePreviews.filter { $0.willChange && !$0.hasConflict }
        guard !previews.isEmpty else {
            notify("Không có file nào hợp lệ cần đổi tên.", isError: true)
            return
        }

        let fm = FileManager.default
        var undoPairs: [FileMovePair] = []
        var updatedFiles = renameFiles

        // Two-phase rename via temporary UUID names to avoid collisions when re-indexing files in the same folder
        var stagingPairs: [(original: URL, temp: URL, final: URL)] = []
        for item in previews {
            let folder = item.originalURL.deletingLastPathComponent()
            let tempURL = folder.appendingPathComponent(".transtools_rename_\(UUID().uuidString)_\(item.proposedName)")
            let finalURL = folder.appendingPathComponent(item.proposedName)
            stagingPairs.append((item.originalURL, tempURL, finalURL))
        }

        var stagedCount = 0
        do {
            for stage in stagingPairs {
                try fm.moveItem(at: stage.original, to: stage.temp)
                stagedCount += 1
            }
            for stage in stagingPairs {
                try fm.moveItem(at: stage.temp, to: stage.final)
                undoPairs.append(FileMovePair(from: stage.final, to: stage.original))
                if let idx = updatedFiles.firstIndex(of: stage.original) {
                    updatedFiles[idx] = stage.final
                }
            }
            lastRenameUndoStack = undoPairs
            renameFiles = updatedFiles
            recordOperation(.rename, title: "Đổi tên \(undoPairs.count) file", urls: undoPairs.map(\.from))
            notify("Đã đổi tên thành công \(undoPairs.count) file. Bạn có thể bấm Hoàn tác nếu cần.")
        } catch {
            // Never leave files behind under their hidden staging names: put every
            // file that did not reach its final name back where it was.
            let finalized = Set(undoPairs.map(\.to))
            for stage in stagingPairs.prefix(stagedCount) where !finalized.contains(stage.original) {
                try? fm.moveItem(at: stage.temp, to: stage.original)
            }
            lastRenameUndoStack = undoPairs
            renameFiles = updatedFiles
            if !undoPairs.isEmpty {
                recordOperation(.rename, title: "Đổi tên \(undoPairs.count) file (một phần)", urls: undoPairs.map(\.from))
            }
            notify("Lỗi khi đổi tên file: \(error.localizedDescription). Đã đổi \(undoPairs.count) file, các file còn lại giữ tên cũ.", isError: true)
        }
    }

    public func undoLastBatchRename() {
        guard !lastRenameUndoStack.isEmpty else { return }
        let fm = FileManager.default
        var restoredCount = 0
        var updatedFiles = renameFiles
        // Two phases, like the forward rename: re-numbered files ("1→2, 2→3") and
        // case-only renames would otherwise block each other.
        var staged: [(pair: FileMovePair, temp: URL)] = []
        for pair in lastRenameUndoStack where fm.fileExists(atPath: pair.from.path) {
            let temp = pair.from.deletingLastPathComponent().appendingPathComponent(".transtools_undo_\(UUID().uuidString)")
            if (try? fm.moveItem(at: pair.from, to: temp)) != nil {
                staged.append((pair, temp))
            }
        }
        for item in staged {
            if !fm.fileExists(atPath: item.pair.to.path), (try? fm.moveItem(at: item.temp, to: item.pair.to)) != nil {
                restoredCount += 1
                if let idx = updatedFiles.firstIndex(of: item.pair.from) {
                    updatedFiles[idx] = item.pair.to
                }
            } else {
                try? fm.moveItem(at: item.temp, to: item.pair.from)
            }
        }
        renameFiles = updatedFiles
        lastRenameUndoStack.removeAll()
        notify("Đã hoàn tác tên gốc cho \(restoredCount) file.")
    }

    // MARK: - 3. Organize Folder / Group Selected Files

    /// Automatically categorizes top-level files in `directory` into tidy Vietnamese folders (Hình ảnh, Tài liệu & PDF, Video, Âm thanh, File nén, Mã nguồn).
    public func organizeFolderByCategory(in directory: URL? = nil) {
        let folder = directory ?? currentFinderFolder
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            notify("Không đọc được thư mục \(folder.lastPathComponent).", isError: true)
            return
        }

        var movePairs: [FileMovePair] = []
        for fileURL in contents {
            guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let ext = fileURL.pathExtension.lowercased()
            guard let categoryName = Self.categoryFolderName(forExtension: ext) else { continue }
            let categoryDir = folder.appendingPathComponent(categoryName, isDirectory: true)
            try? fm.createDirectory(at: categoryDir, withIntermediateDirectories: true)

            var destURL = categoryDir.appendingPathComponent(fileURL.lastPathComponent)
            var counter = 2
            while fm.fileExists(atPath: destURL.path) {
                let stem = fileURL.deletingPathExtension().lastPathComponent
                destURL = categoryDir.appendingPathComponent("\(stem) \(counter).\(fileURL.pathExtension)")
                counter += 1
            }
            if (try? fm.moveItem(at: fileURL, to: destURL)) != nil {
                movePairs.append(FileMovePair(from: destURL, to: fileURL))
            }
        }

        if movePairs.isEmpty {
            notify("Không có file lẻ nào cần sắp xếp trong \(folder.lastPathComponent).")
        } else {
            lastOrganizeUndoStack = movePairs
            recordOperation(.organize, title: "Phân loại \(movePairs.count) file trong \(folder.lastPathComponent)", urls: movePairs.map(\.from))
            notify("Đã tự động phân loại \(movePairs.count) file trong \(folder.lastPathComponent) vào các thư mục gọn gàng!")
        }
    }

    /// Groups all currently selected files into a new subfolder.
    public func groupSelectedFilesIntoFolder(named folderName: String = "Thư mục gom nhóm") {
        let targets = !currentFinderSelection.isEmpty ? currentFinderSelection : renameFiles
        guard let first = targets.first else {
            notify("Hãy chọn các file trong Finder hoặc danh sách trước khi gom thư mục.", isError: true)
            return
        }
        let parent = first.deletingLastPathComponent()
        let fm = FileManager.default
        var targetFolder = parent.appendingPathComponent(folderName.isEmpty ? "Thư mục gom nhóm" : folderName)
        var idx = 2
        while fm.fileExists(atPath: targetFolder.path) {
            targetFolder = parent.appendingPathComponent("\(folderName) \(idx)")
            idx += 1
        }

        do {
            try fm.createDirectory(at: targetFolder, withIntermediateDirectories: true)
            var moves: [FileMovePair] = []
            for url in targets where url != targetFolder {
                let dst = targetFolder.appendingPathComponent(url.lastPathComponent)
                if (try? fm.moveItem(at: url, to: dst)) != nil {
                    moves.append(FileMovePair(from: dst, to: url))
                }
            }
            lastOrganizeUndoStack = moves
            recordOperation(.group, title: "Gom \(moves.count) mục vào \(targetFolder.lastPathComponent)", urls: [targetFolder], count: moves.count)
            NSWorkspace.shared.activateFileViewerSelecting([targetFolder])
            notify("Đã gom \(moves.count) mục vào thư mục '\(targetFolder.lastPathComponent)'.")
        } catch {
            notify("Không thể gom file: \(error.localizedDescription)", isError: true)
        }
    }

    public func undoLastOrganize() {
        guard !lastOrganizeUndoStack.isEmpty else { return }
        let fm = FileManager.default
        var restored = 0
        for pair in lastOrganizeUndoStack.reversed() {
            if fm.fileExists(atPath: pair.from.path) && !fm.fileExists(atPath: pair.to.path) {
                try? fm.moveItem(at: pair.from, to: pair.to)
                restored += 1
            }
        }
        lastOrganizeUndoStack.removeAll()
        notify("Đã hoàn tác di chuyển \(restored) file về vị trí cũ.")
    }

    public nonisolated static func categoryFolderName(forExtension ext: String) -> String? {
        switch ext {
        case "jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "svg", "bmp", "tiff", "psd", "raw", "cr2", "nef", "arw":
            return "Hình ảnh"
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "rtf", "csv", "pages", "numbers", "key":
            return "Tài liệu & PDF"
        case "mp4", "mov", "mkv", "avi", "webm", "m4v":
            return "Video"
        case "mp3", "wav", "m4a", "flac", "aac", "ogg":
            return "Âm thanh"
        case "zip", "rar", "7z", "tar", "gz", "bz2", "dmg", "pkg", "iso":
            return "File nén & Bộ cài"
        case "swift", "py", "js", "ts", "json", "html", "css", "sh", "sql", "yaml", "yml", "xml":
            return "Mã nguồn & Dữ liệu"
        default:
            return nil
        }
    }

    // MARK: - 4. Drop Tray (Khay gom file nổi)

    public func addDropTrayItems(_ urls: [URL]) {
        var added = 0
        for url in urls where FileManager.default.fileExists(atPath: url.path) {
            if !dropTrayItems.contains(url) {
                dropTrayItems.append(url)
                added += 1
            }
        }
        if added > 0 {
            notify("Đã thêm \(added) mục vào Khay thả (\(dropTrayItems.count) mục).")
        }
    }

    public func removeDropTrayItem(_ url: URL) {
        dropTrayItems.removeAll { $0 == url }
    }

    public func clearDropTray() {
        dropTrayItems.removeAll()
        notify("Đã dọn sạch Khay thả.")
    }

    public func zipDropTrayItems() {
        guard !dropTrayItems.isEmpty else {
            notify("Khay thả đang trống.", isError: true)
            return
        }
        let savePanel = NSSavePanel()
        savePanel.title = "Lưu file nén ZIP từ Khay thả"
        savePanel.nameFieldStringValue = "Archive_\(Int(Date().timeIntervalSince1970)).zip"
        savePanel.allowedContentTypes = [.zip]
        guard savePanel.runModal() == .OK, let destinationURL = savePanel.url else { return }

        let items = dropTrayItems
        Task.detached(priority: .userInitiated) {
            let tempStaging = FileManager.default.temporaryDirectory.appendingPathComponent("TransTools_Zip_\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: tempStaging, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempStaging) }

            for item in items {
                let dst = tempStaging.appendingPathComponent(item.lastPathComponent)
                try? FileManager.default.copyItem(at: item, to: dst)
            }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            proc.arguments = ["-c", "-k", "--sequesterRsrc", tempStaging.path, destinationURL.path]
            do {
                try proc.run()
                proc.waitUntilExit()
                await MainActor.run {
                    if proc.terminationStatus == 0 {
                        NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
                        self.recordOperation(.compress, title: "Nén \(items.count) mục thành \(destinationURL.lastPathComponent)",
                                             urls: [destinationURL], count: items.count)
                        self.notify("Đã nén \(items.count) mục thành \(destinationURL.lastPathComponent)")
                    } else {
                        self.notify("Không thể tạo file ZIP.", isError: true)
                    }
                }
            } catch {
                await MainActor.run {
                    self.notify("Lỗi nén ZIP: \(error.localizedDescription)", isError: true)
                }
            }
        }
    }

    public func toggleFloatingDropTray() {
        DropTrayPanelController.shared.toggle()
    }

    // MARK: - 5. Quick System Controls (Keep Awake, Dark Mode, Mute, Desktop Icons, System Stats)

    public func toggleKeepAwake(duration: KeepAwakeDuration? = nil) {
        if isKeepAwakeActive {
            stopKeepAwake()
        } else {
            startKeepAwake(duration: duration ?? keepAwakeDuration)
        }
    }

    /// Keep-awake survives relaunches and restarts: the choice (and, for a timed
    /// one, its end time) is saved and resumed by `restoreKeepAwake()` at launch.
    static let keepAwakeEnabledKey = "TransTools_KeepAwakeEnabled"
    static let keepAwakeDurationKey = "TransTools_KeepAwakeDuration"
    static let keepAwakeUntilKey = "TransTools_KeepAwakeUntil"

    /// `remainingSeconds` resumes a timed keep-awake where it left off.
    public func startKeepAwake(duration: KeepAwakeDuration = .indefinite, remainingSeconds: Int? = nil) {
        stopKeepAwake(silent: true)
        keepAwakeDuration = duration
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        // -w ties caffeinate to this app, so it never outlives a quit or crash.
        let owner = ["-w", "\(ProcessInfo.processInfo.processIdentifier)"]
        if let secs = remainingSeconds ?? duration.seconds {
            proc.arguments = ["-d", "-i", "-t", "\(secs)"] + owner
        } else {
            proc.arguments = ["-d", "-i"] + owner
        }
        proc.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                // A process stopped while switching duration must not clear the new one.
                guard let self, self.caffeinateProcess === finished else { return }
                self.isKeepAwakeActive = false
                self.caffeinateProcess = nil
                // A timed keep-awake ran out: nothing to resume next launch.
                self.persistKeepAwake(enabled: false)
            }
        }
        do {
            try proc.run()
            caffeinateProcess = proc
            isKeepAwakeActive = true
            let secs = remainingSeconds ?? duration.seconds
            persistKeepAwake(enabled: true, until: secs.map { Date().addingTimeInterval(TimeInterval($0)) })
            notify("Đã BẬT Chống ngủ máy (\(duration.title)).")
        } catch {
            notify("Không thể bật Chống ngủ: \(error.localizedDescription)", isError: true)
        }
    }

    public func stopKeepAwake(silent: Bool = false) {
        if let proc = caffeinateProcess, proc.isRunning {
            proc.terminate()
        }
        caffeinateProcess = nil
        isKeepAwakeActive = false
        persistKeepAwake(enabled: false)
        if !silent {
            notify("Đã TẮT chế độ Chống ngủ máy.")
        }
    }

    private func persistKeepAwake(enabled: Bool, until: Date? = nil) {
        let defaults = UserDefaults.standard
        defaults.set(enabled, forKey: Self.keepAwakeEnabledKey)
        defaults.set(keepAwakeDuration.rawValue, forKey: Self.keepAwakeDurationKey)
        defaults.set(until?.timeIntervalSince1970 ?? 0, forKey: Self.keepAwakeUntilKey)
    }

    /// Turns keep-awake back on after a relaunch or restart if it was on when the app
    /// last ran. A timed one resumes with the time it had left, or stays off if expired.
    public func restoreKeepAwake(defaults: UserDefaults = .standard, now: Date = Date()) {
        guard defaults.bool(forKey: Self.keepAwakeEnabledKey) else { return }
        let duration = defaults.string(forKey: Self.keepAwakeDurationKey).flatMap(KeepAwakeDuration.init(rawValue:)) ?? .indefinite
        let until = defaults.double(forKey: Self.keepAwakeUntilKey)
        if duration.seconds == nil {
            startKeepAwake(duration: .indefinite)
        } else if until > 0, until - now.timeIntervalSince1970 >= 30 {
            startKeepAwake(duration: duration, remainingSeconds: Int(until - now.timeIntervalSince1970))
        } else {
            defaults.set(false, forKey: Self.keepAwakeEnabledKey)
        }
    }

    public func toggleSystemDarkMode() {
        let script = """
        tell application "System Events"
            tell appearance preferences
                set dark mode to not dark mode
                return dark mode
            end tell
        end tell
        """
        if let appleScript = NSAppleScript(source: script) {
            var err: NSDictionary?
            let res = appleScript.executeAndReturnError(&err)
            if err == nil {
                systemSnapshot.isDarkMode = res.booleanValue
                notify(systemSnapshot.isDarkMode ? "Đã chuyển sang Chế độ Tối (Dark Mode)." : "Đã chuyển sang Chế độ Sáng (Light Mode).")
                return
            }
        }
        notify("Cần cấp quyền Điều khiển System Events để chuyển Dark Mode.", isError: true)
    }

    public func toggleSystemMute() {
        let nextMute = !systemSnapshot.isMuted
        let script = "set volume \(nextMute ? "with" : "without") output muted"
        if let appleScript = NSAppleScript(source: script) {
            var err: NSDictionary?
            appleScript.executeAndReturnError(&err)
            if err == nil {
                systemSnapshot.isMuted = nextMute
                notify(nextMute ? "Đã tắt tiếng hệ thống (Muted)." : "Đã bật lại âm thanh hệ thống.")
            }
        }
    }

    public func toggleDesktopIcons() {
        let nextShow = !systemSnapshot.showDesktopIcons
        let val = nextShow ? "true" : "false"
        Task.detached {
            let p1 = Process()
            p1.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            p1.arguments = ["write", "com.apple.finder", "CreateDesktop", "-bool", val]
            try? p1.run(); p1.waitUntilExit()

            let p2 = Process()
            p2.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            p2.arguments = ["Finder"]
            try? p2.run(); p2.waitUntilExit()

            await MainActor.run {
                self.systemSnapshot.showDesktopIcons = nextShow
                self.notify(nextShow ? "Đã HIỆN các biểu tượng ngoài Desktop." : "Đã ẨN biểu tượng Desktop (chế độ thuyết trình gọn gàng).")
            }
        }
    }

    public func refreshSystemSnapshot() {
        var snap = systemSnapshot
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            snap.diskFreeBytes = values.volumeAvailableCapacityForImportantUsage ?? 0
            snap.diskTotalBytes = Int64(values.volumeTotalCapacity ?? 0)
        }
        snap.isDarkMode = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        snap.localIPAddress = Self.detectLocalIPv4() ?? "127.0.0.1"
        snap.uptimeSeconds = ProcessInfo.processInfo.systemUptime
        snap.cpuCoreCount = ProcessInfo.processInfo.activeProcessorCount

        let (memUsed, cpuPct) = Self.readMemoryAndCPULoad()
        snap.memoryUsedBytes = memUsed
        snap.cpuUsagePercent = cpuPct

        let finderDefaults = UserDefaults(suiteName: "com.apple.finder")
        snap.showHiddenFiles = finderDefaults?.bool(forKey: "AppleShowAllFiles") ?? false
        if let createDesktop = finderDefaults?.object(forKey: "CreateDesktop") as? Bool {
            snap.showDesktopIcons = createDesktop
        }

        // Mounted External Volumes
        if let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeNameKey], options: [.skipHiddenVolumes]) {
            snap.externalVolumes = mounted.filter { url in
                guard url.path != "/" && url.path.hasPrefix("/Volumes/") else { return false }
                let vals = try? url.resourceValues(forKeys: [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey])
                return (vals?.volumeIsRemovable == true) || (vals?.volumeIsEjectable == true) || (vals?.volumeIsInternal == false)
            }
        }

        systemSnapshot = snap

        // Async Battery & Network Gateway fetch so UI stays 100% responsive
        Task.detached(priority: .utility) {
            let batt = Self.readBatteryDetails()
            let gateway = Self.readDefaultGateway()
            let sensors = TemperatureSensors.read()
            await MainActor.run {
                var updated = self.systemSnapshot
                updated.hasBattery = batt.hasBattery
                updated.batteryPercent = batt.percent
                updated.isCharging = batt.isCharging
                updated.isACPowered = batt.isACPowered
                updated.batteryTimeRemaining = batt.timeRemaining
                updated.batteryCycleCount = batt.cycleCount
                updated.batteryMaxCapacityPercent = batt.maxCapacityPercent
                updated.batteryDesignCapacityMAh = batt.health.designCapacityMAh
                updated.batteryFullChargeCapacityMAh = batt.health.fullChargeCapacityMAh
                updated.batteryDesignCycleCount = batt.health.designCycleCount
                updated.batteryTemperatureC = batt.temperatureC ?? sensors.batteryC
                updated.chipTemperatureC = sensors.chipC
                updated.batteryCondition = batt.condition
                updated.gatewayIPAddress = gateway
                self.systemSnapshot = updated
            }
        }
    }

    public func ejectVolume(_ url: URL) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: url)
            notify("Đã đẩy ổ đĩa an toàn: \(url.lastPathComponent)")
            refreshSystemSnapshot()
        } catch {
            notify("Không thể đẩy ổ đĩa \(url.lastPathComponent): \(error.localizedDescription)", isError: true)
        }
    }

    public func ejectAllExternalVolumes() {
        let vols = systemSnapshot.externalVolumes
        guard !vols.isEmpty else {
            notify("Không có ổ đĩa ngoài hoặc USB nào cần đẩy.")
            return
        }
        var count = 0
        for v in vols {
            if (try? NSWorkspace.shared.unmountAndEjectDevice(at: v)) != nil {
                count += 1
            }
        }
        refreshSystemSnapshot()
        notify("Đã đẩy an toàn \(count)/\(vols.count) ổ đĩa ngoài.")
    }

    public func emptySystemTrash() {
        // Emptying the Trash cannot be undone: always ask first.
        let alert = NSAlert()
        alert.messageText = "Dọn sạch Thùng rác?"
        alert.informativeText = "Mọi mục trong Thùng rác sẽ bị xoá vĩnh viễn và không thể khôi phục."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Dọn sạch")
        alert.addButton(withTitle: "Huỷ")
        alert.buttons.first?.hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let script = """
        tell application "Finder"
            empty the trash
        end tell
        """
        if let appleScript = NSAppleScript(source: script) {
            var err: NSDictionary?
            appleScript.executeAndReturnError(&err)
            if err == nil {
                notify("Đã dọn sạch Thùng rác (Trash).")
                refreshSystemSnapshot()
                return
            }
        }
        notify("Không thể dọn Thùng rác (Cần cấp quyền Finder).", isError: true)
    }

    public func lockMacScreen() {
        let script = """
        tell application "System Events" to keystroke "q" using {control down, command down}
        """
        if let appleScript = NSAppleScript(source: script) {
            var err: NSDictionary?
            appleScript.executeAndReturnError(&err)
        }
    }

    public func performSpotlightSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            spotlightSearchResults = []
            return
        }
        Task.detached(priority: .userInitiated) {
            let proc = Process()
            let pipe = Pipe()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
            proc.arguments = ["-name", trimmed]
            proc.standardOutput = pipe
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let text = String(data: data, encoding: .utf8) ?? ""
            let urls = text
                .components(separatedBy: .newlines)
                .prefix(40)
                .compactMap { line -> URL? in
                    let p = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !p.isEmpty, FileManager.default.fileExists(atPath: p) else { return nil }
                    return URL(fileURLWithPath: p)
                }
            await MainActor.run {
                self.spotlightSearchResults = urls
            }
        }
    }

    private nonisolated static func readMemoryAndCPULoad() -> (Int64, Double) {
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let hostPort = mach_host_self()
        let result = withUnsafeMutablePointer(to: &vmStats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
            }
        }
        let pageSize = Int64(vm_kernel_page_size)
        var usedMem: Int64 = 0
        if result == KERN_SUCCESS {
            let active = Int64(vmStats.active_count) * pageSize
            let wired = Int64(vmStats.wire_count) * pageSize
            let compressed = Int64(vmStats.compressor_page_count) * pageSize
            usedMem = active + wired + compressed
        } else {
            usedMem = Int64(Double(ProcessInfo.processInfo.physicalMemory) * 0.52)
        }

        var loadAvg = [Double](repeating: 0, count: 3)
        getloadavg(&loadAvg, 3)
        let cores = max(1, Double(ProcessInfo.processInfo.activeProcessorCount))
        let cpuPct = min(100.0, max(2.0, (loadAvg[0] / cores) * 100.0))
        return (usedMem, cpuPct)
    }

    private nonisolated static func readBatteryDetails() -> (
        hasBattery: Bool,
        percent: Int,
        isCharging: Bool,
        isACPowered: Bool,
        timeRemaining: String,
        cycleCount: Int,
        maxCapacityPercent: Int,
        temperatureC: Double?,
        condition: String,
        health: BatteryHealth
    ) {
        var hasBattery = false
        var percent = 100
        var isCharging = false
        var isACPowered = true
        var timeRemaining = "Đang dùng nguồn điện AC"
        var cycleCount = 0
        var maxCapPct = 100
        var tempC: Double?
        var condition = "Tốt (Normal)"
        var health = BatteryHealth()

        // 1. Parse pmset -g batt
        let pmProc = Process()
        let pmPipe = Pipe()
        pmProc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        pmProc.arguments = ["-g", "batt"]
        pmProc.standardOutput = pmPipe
        pmProc.standardError = FileHandle.nullDevice
        if (try? pmProc.run()) != nil {
            let data = pmPipe.fileHandleForReading.readDataToEndOfFile()
            pmProc.waitUntilExit()
            let out = String(data: data, encoding: .utf8) ?? ""
            isACPowered = out.contains("AC Power")
            if out.contains("InternalBattery") {
                hasBattery = true
                if let pctMatch = out.range(of: #"\d+%"#, options: .regularExpression) {
                    let numStr = out[pctMatch].dropLast()
                    percent = Int(numStr) ?? 100
                }
                isCharging = out.contains("; charging;")
                if out.contains("; charged;") {
                    timeRemaining = "Đã sạc đầy (100%)"
                } else if let remMatch = out.range(of: #"\d+:\d+ remaining"#, options: .regularExpression) {
                    let hm = String(out[remMatch]).replacingOccurrences(of: " remaining", with: "")
                    timeRemaining = isCharging ? "Còn \(hm) đầy pin" : "Còn khoảng \(hm)"
                } else {
                    timeRemaining = isCharging ? "Đang sạc pin…" : (isACPowered ? "Đang cắm nguồn AC" : "Đang dùng Pin")
                }
            }
        }

        // 2. Parse ioreg -rc AppleSmartBattery for CycleCount, MaxCapacity, Temperature
        let ioProc = Process()
        let ioPipe = Pipe()
        ioProc.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        ioProc.arguments = ["-rc", "AppleSmartBattery", "-w0"]
        ioProc.standardOutput = ioPipe
        ioProc.standardError = FileHandle.nullDevice
        if (try? ioProc.run()) != nil {
            let data = ioPipe.fileHandleForReading.readDataToEndOfFile()
            ioProc.waitUntilExit()
            let out = String(data: data, encoding: .utf8) ?? ""
            if !out.isEmpty {
                hasBattery = true
                health = Self.batteryHealth(fromIORegistry: out, profilerJSON: Self.cachedPowerProfilerJSON())
                cycleCount = health.cycleCount ?? 0
                maxCapPct = health.maxCapacityPercent ?? 100
                condition = health.condition
                tempC = Self.batteryTemperature(fromIORegistry: out)
            }
        }

        return (hasBattery, percent, isCharging, isACPowered, timeRemaining, cycleCount, maxCapPct, tempC, condition, health)
    }

    /// Battery wear figures. Apple's own "Maximum Capacity" (System Settings › Battery) wins;
    /// otherwise it is derived from the raw registry capacities.
    public struct BatteryHealth: Equatable, Sendable {
        public var maxCapacityPercent: Int?
        public var designCapacityMAh: Int?
        public var fullChargeCapacityMAh: Int?
        public var cycleCount: Int?
        public var designCycleCount: Int?
        public var condition: String = "Tốt (Normal)"
    }

    nonisolated static func batteryHealth(fromIORegistry ioreg: String, profilerJSON: Data?) -> BatteryHealth {
        func int(_ key: String) -> Int? {
            guard let range = ioreg.range(of: "\"\(key)\"\\s*=\\s*(\\d+)", options: .regularExpression) else { return nil }
            // Digits after "=" only: key names such as DesignCycleCount9C contain digits too.
            let value = ioreg[range].split(separator: "=").last.map { Int($0.trimmingCharacters(in: .whitespaces)) } ?? nil
            return (value ?? 0) > 0 ? value : nil
        }
        var health = BatteryHealth()
        health.designCapacityMAh = int("DesignCapacity")
        // Apple silicon reports AppleRawMaxCapacity on older macOS and only the
        // BatteryData capacities on newer ones; Nominal is what Settings is based on.
        health.fullChargeCapacityMAh = int("AppleRawMaxCapacity") ?? int("NominalChargeCapacity") ?? int("FullChargeCapacity")
        health.cycleCount = int("CycleCount")
        health.designCycleCount = int("DesignCycleCount9C") ?? int("DesignCycleCount")
        if let design = health.designCapacityMAh, let full = health.fullChargeCapacityMAh {
            health.maxCapacityPercent = min(100, Int((Double(full) / Double(design) * 100).rounded()))
        }

        var appleHealth: String?
        if let profilerJSON,
           let root = try? JSONSerialization.jsonObject(with: profilerJSON) as? [String: Any],
           let items = root["SPPowerDataType"] as? [[String: Any]],
           let info = items.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first {
            if let text = info["sppower_battery_health_maximum_capacity"] as? String,
               let pct = Int(text.filter(\.isNumber)), (1...100).contains(pct) {
                health.maxCapacityPercent = pct
            }
            if let cycles = info["sppower_battery_cycle_count"] as? Int { health.cycleCount = cycles }
            appleHealth = info["sppower_battery_health"] as? String
        }

        switch appleHealth?.lowercased() {
        case "good", "normal": health.condition = "Tốt"
        case "fair": health.condition = "Khá – pin đã chai"
        case .some(let s) where s.contains("service") || s.contains("poor") || s.contains("replace") || s.contains("check"):
            health.condition = "Nên thay pin"
        default:
            if let pct = health.maxCapacityPercent, pct < 80 {
                health.condition = "Nên thay pin (<80%)"
            } else {
                health.condition = "Tốt"
            }
        }
        return health
    }

    /// `system_profiler SPPowerDataType` costs ~0.15 s and battery health changes over weeks,
    /// so it is read at most every 10 minutes.
    private nonisolated(unsafe) static var powerProfilerCache: (date: Date, data: Data?)?
    private nonisolated static let powerProfilerLock = NSLock()

    private nonisolated static func cachedPowerProfilerJSON() -> Data? {
        powerProfilerLock.lock()
        defer { powerProfilerLock.unlock() }
        if let cache = powerProfilerCache, Date().timeIntervalSince(cache.date) < 600 { return cache.data }
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        proc.arguments = ["SPPowerDataType", "-json"]
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        var data: Data?
        if (try? proc.run()) != nil {
            data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
        }
        powerProfilerCache = (Date(), data)
        return data
    }

    /// Battery temperature in °C from `ioreg -rc AppleSmartBattery` output, or nil when the
    /// Mac does not report one. Newer macOS versions drop "Temperature" and leave the
    /// "Average…Temp" keys at 0, so zero and implausible values count as missing.
    nonisolated static func batteryTemperature(fromIORegistry output: String) -> Double? {
        for key in ["Temperature", "VirtualTemperature", "AverageBattVirtualTemp", "AverageBattSkinTemp"] {
            guard let range = output.range(of: "\"\(key)\"\\s*=\\s*(\\d+)", options: .regularExpression),
                  let raw = Double(output[range].components(separatedBy: CharacterSet.decimalDigits.inverted).joined()),
                  raw > 0 else { continue }
            // The registry reports hundredths of a degree.
            let celsius = raw >= 200 ? raw / 100 : raw
            if (5...80).contains(celsius) { return (celsius * 10).rounded() / 10 }
        }
        return nil
    }

    private nonisolated static func readDefaultGateway() -> String {
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: "/sbin/route")
        proc.arguments = ["-n", "get", "default"]
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        if (try? proc.run()) != nil {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let out = String(data: data, encoding: .utf8) ?? ""
            for line in out.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("gateway:") {
                    return trimmed.replacingOccurrences(of: "gateway:", with: "").trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return "—"
    }

    private nonisolated static func detectLocalIPv4() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            guard let ifaAddr = interface.ifa_addr else { continue }
            let addrFamily = ifaAddr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(ifaAddr, socklen_t(ifaAddr.pointee.sa_len),
                                &hostname, socklen_t(hostname.count),
                                nil, socklen_t(0), NI_NUMERICHOST)
                    address = String(cString: hostname)
                    if name == "en0" { break }
                }
            }
        }
        return address
    }

    // MARK: - 6. Window Snap (Chia nhanh cửa sổ)

    public func snapActiveWindow(_ preset: WindowSnapPreset) {
        let trusted = AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        )
        guard trusted else {
            notify("Hãy cấp quyền Trợ năng (Accessibility) cho TransTools để chia và sắp xếp cửa sổ.", isError: true)
            return
        }

        let targetApp = lastActiveExternalApp ?? NSWorkspace.shared.frontmostApplication
        guard let app = targetApp else {
            notify("Không tìm thấy cửa sổ ứng dụng để căn chỉnh.", isError: true)
            return
        }

        let screens = NSScreen.screens
        let primaryHeight = screens.first?.frame.height ?? 900
        let activeScreen = NSScreen.main ?? screens.first
        guard let visibleFrame = activeScreen?.visibleFrame else { return }

        let targetRect = preset.targetFrame(in: visibleFrame, primaryScreenHeight: primaryHeight)
        let appElement = AXUIElementCreateApplication(app.processIdentifier)

        var focusedWindow: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWindow)
        guard result == .success, let windowRef = focusedWindow else {
            notify("Ứng dụng \(app.localizedName ?? "") không có cửa sổ nào đang mở để chia.", isError: true)
            return
        }
        let axWindow = windowRef as! AXUIElement

        var origin = CGPoint(x: targetRect.origin.x, y: targetRect.origin.y)
        var size = CGSize(width: targetRect.size.width, height: targetRect.size.height)

        if let posVal = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(axWindow, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(axWindow, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(axWindow, kAXPositionAttribute as CFString, posVal)
        }

        app.activate()
        notify("Đã xếp cửa sổ \(app.localizedName ?? "") → \(preset.title)")
    }

    // MARK: - 7. Quick Sticky Notes, Checklist, Archive Inspector & Cull Photo Rating

    public var currentStickyNote: StickyNoteItem {
        guard !stickyNotes.isEmpty else {
            let note = StickyNoteItem(title: "Ghi chú 1", colorTheme: .yellow)
            stickyNotes = [note]
            activeStickyNoteIndex = 0
            return note
        }
        let clamped = min(max(0, activeStickyNoteIndex), stickyNotes.count - 1)
        return stickyNotes[clamped]
    }

    public func createNewStickyNote(colorTheme: StickyColorTheme = .glass) {
        let newTitle = "Ghi chú \(stickyNotes.count + 1)"
        let newNote = StickyNoteItem(
            title: newTitle,
            content: "",
            checklist: [],
            colorTheme: colorTheme
        )
        stickyNotes.append(newNote)
        activeStickyNoteIndex = stickyNotes.count - 1
        syncLegacyQuickNoteState()
        QuickNotePanelController.shared.updateHandlePosition()
    }

    /// Creates a note in the next unused palette colour and opens it, unpinned, for typing.
    /// It stays open while being edited and closes like any other card; the user can pin it.
    @discardableResult
    public func createNoteFromDock() -> UUID? {
        createNewStickyNote(colorTheme: StickyColorTheme.suggested(excluding: stickyNotes.map(\.colorTheme)))
        guard let id = stickyNotes.last?.id else { return nil }
        pinnedOpenNoteId = nil
        hoveredDockNoteId = id
        lockOpen(noteId: id)
        QuickNotePanelController.shared.adjustDockClusterForFlyout(isOpen: true)
        return id
    }

    public func deleteStickyNote(id: UUID) {
        if let note = stickyNotes.first(where: { $0.id == id }), !moveToNoteTrash(note) { return }
        removeFromDock(id: id)
    }

    /// Takes a note off the dock (closing its card or window). The last note is cleared
    /// instead, so the dock always has one.
    func removeFromDock(id: UUID) {
        QuickNotePanelController.shared.closeDetachedWindow(for: id)
        if pinnedOpenNoteId == id || hoveredDockNoteId == id || activeFlyoutNoteId == id {
            closeActiveCard()
        }
        guard stickyNotes.count > 1 else {
            if let idx = stickyNotes.firstIndex(where: { $0.id == id }) {
                stickyNotes[idx].content = ""
                stickyNotes[idx].title = "Ghi chú 1"
                stickyNotes[idx].checklist = []
                stickyNotes[idx].colorTheme = .glass
                stickyNotes[idx].isDetached = false
                syncLegacyQuickNoteState()
            }
            return
        }
        stickyNotes.removeAll { $0.id == id }
        activeStickyNoteIndex = min(activeStickyNoteIndex, stickyNotes.count - 1)
        syncLegacyQuickNoteState()
        QuickNotePanelController.shared.updateHandlePosition()
    }

    public func detachNote(id: UUID) {
        if let idx = stickyNotes.firstIndex(where: { $0.id == id }) {
            stickyNotes[idx].isDetached = true
            stickyNotes[idx].updatedAt = Date()
            QuickNotePanelController.shared.showDetachedWindow(for: stickyNotes[idx])
        }
    }

    public func dockNote(id: UUID) {
        if let idx = stickyNotes.firstIndex(where: { $0.id == id }) {
            stickyNotes[idx].isDetached = false
            stickyNotes[idx].updatedAt = Date()
            QuickNotePanelController.shared.closeDetachedWindow(for: id)
        }
    }

    public func updateNoteFrame(id: UUID, frame: CGRect) {
        if let idx = stickyNotes.firstIndex(where: { $0.id == id }) {
            stickyNotes[idx].detachedX = frame.origin.x
            stickyNotes[idx].detachedY = frame.origin.y
            stickyNotes[idx].detachedWidth = frame.size.width
            stickyNotes[idx].detachedHeight = frame.size.height
        }
    }

    public func updateNote(id: UUID, mutate: (inout StickyNoteItem) -> Void) {
        if let idx = stickyNotes.firstIndex(where: { $0.id == id }) {
            mutate(&stickyNotes[idx])
            stickyNotes[idx].updatedAt = Date()
            syncLegacyQuickNoteState()
        }
    }

    public func addChecklistItem(toNoteId id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = stickyNotes.firstIndex(where: { $0.id == id }) {
            stickyNotes[idx].checklist.append(QuickChecklistItem(title: trimmed))
            stickyNotes[idx].updatedAt = Date()
            syncLegacyQuickNoteState()
        }
    }

    public func toggleChecklistItem(noteId: UUID, itemId: UUID) {
        if let noteIdx = stickyNotes.firstIndex(where: { $0.id == noteId }) {
            if let itemIdx = stickyNotes[noteIdx].checklist.firstIndex(where: { $0.id == itemId }) {
                stickyNotes[noteIdx].checklist[itemIdx].isDone.toggle()
                stickyNotes[noteIdx].updatedAt = Date()
                syncLegacyQuickNoteState()
            }
        }
    }

    public func deleteChecklistItem(noteId: UUID, itemId: UUID) {
        if let noteIdx = stickyNotes.firstIndex(where: { $0.id == noteId }) {
            stickyNotes[noteIdx].checklist.removeAll { $0.id == itemId }
            stickyNotes[noteIdx].updatedAt = Date()
            syncLegacyQuickNoteState()
        }
    }

    public var activeFlyoutNote: StickyNoteItem? {
        activeVisibleNote
    }

    public var activeVisibleNote: StickyNoteItem? {
        if let openId = activeFlyoutNoteId ?? pinnedOpenNoteId,
           let note = stickyNotes.first(where: { $0.id == openId }) {
            return note
        }
        return nil
    }

    /// Locks the visible card open (e.g. when the user focuses a field inside it); never toggles.
    public func lockOpen(noteId: UUID) {
        exitHoverTimer?.invalidate()
        exitHoverTimer = nil
        if hoveredDockNoteId != nil && hoveredDockNoteId != noteId { hoveredDockNoteId = noteId }
        if activeFlyoutNoteId != noteId { activeFlyoutNoteId = noteId }
        if editingNoteId != noteId { editingNoteId = noteId }
    }

    public func setDockPeeking(_ peeking: Bool) {
        guard isDockTabsPeeking != peeking else { return }
        isDockTabsPeeking = peeking
        QuickNotePanelController.shared.adjustDockCluster(
            isOpen: activeVisibleNote != nil,
            isPeeking: peeking,
            isPeekCardActive: activeVisibleNote == nil && hoveredDockNoteId != nil
        )
    }

    public func adjustFontSize(for noteId: UUID, delta: Double) {
        updateNote(id: noteId) { item in
            let current = item.fontSize ?? 13.0
            let updated = min(22.0, max(10.0, current + delta))
            item.fontSize = updated
        }
    }

    public func handleTabHover(noteId: UUID, isHovered: Bool) {
        // A late exit from the old tab must not cancel the new tab's dwell.
        if !isHovered && hoverCandidateNoteId != noteId { return }
        hoverDwellTimer?.invalidate()
        hoverDwellTimer = nil

        if isHovered {
            hoverCandidateNoteId = noteId
            exitHoverTimer?.invalidate()
            exitHoverTimer = nil

            // NotesEdgeHoverPolicy: Dwell rule (chuột đứng yên mới nở ra, cuộn/lướt nhanh không mở)
            let delay = max(0.22, notesHoverDelay)
            hoverDwellTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.hoverCandidateNoteId == noteId else { return }
                    self.isPeekCardHovered = false
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                        self.hoveredDockNoteId = noteId
                        self.isDockTabsPeeking = true
                    }
                    QuickNotePanelController.shared.adjustDockCluster(
                        isOpen: self.activeVisibleNote != nil,
                        isPeeking: true,
                        isPeekCardActive: self.activeVisibleNote == nil
                    )
                }
            }
        } else {
            hoverCandidateNoteId = nil
            scheduleExitHoverCheck()
        }
    }

    /// The pointer moved inside the tab: the dwell only counts while it rests still.
    public func restartHoverDwell(noteId: UUID) {
        guard hoverCandidateNoteId == noteId, hoveredDockNoteId != noteId else { return }
        handleTabHover(noteId: noteId, isHovered: true)
    }

    /// The pointer moving between a tab and its peek card keeps the card open;
    /// leaving both (even inside the panel) lets it close.
    public func handlePeekCardHover(_ hovered: Bool) {
        isPeekCardHovered = hovered
        if hovered {
            exitHoverTimer?.invalidate()
            exitHoverTimer = nil
        } else {
            scheduleExitHoverCheck()
        }
    }

    /// Scrolling or dragging a tab must never open (or keep) a peek card.
    public func cancelHoverPeek() {
        hoverDwellTimer?.invalidate()
        hoverDwellTimer = nil
        hoverCandidateNoteId = nil
        guard hoveredDockNoteId != nil, activeVisibleNote == nil else { return }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            hoveredDockNoteId = nil
        }
        QuickNotePanelController.shared.updateHandlePosition()
    }

    public func selectTab(noteId: UUID) {
        exitHoverTimer?.invalidate()
        exitHoverTimer = nil
        withAnimation(.easeInOut(duration: 0.26)) {
            if activeFlyoutNoteId == noteId {
                closeActiveCard()
            } else {
                editingNoteId = nil
                activeFlyoutNoteId = noteId
                hoveredDockNoteId = noteId
                pinnedOpenNoteId = nil
                isDockTabsPeeking = true
                QuickNotePanelController.shared.adjustDockCluster(isOpen: true, isPeeking: true, isPeekCardActive: false)
            }
        }
    }

    public func moveStickyNote(from sourceIndex: Int, to destinationIndex: Int) {
        guard sourceIndex != destinationIndex,
              stickyNotes.indices.contains(sourceIndex),
              stickyNotes.indices.contains(destinationIndex) else { return }
        let item = stickyNotes.remove(at: sourceIndex)
        stickyNotes.insert(item, at: destinationIndex)
        activeStickyNoteIndex = min(activeStickyNoteIndex, stickyNotes.count - 1)
        syncLegacyQuickNoteState()
    }

    public func moveStickyNoteUp(id: UUID) {
        guard let idx = stickyNotes.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            moveStickyNote(from: idx, to: idx - 1)
        }
    }

    public func moveStickyNoteDown(id: UUID) {
        guard let idx = stickyNotes.firstIndex(where: { $0.id == id }), idx < stickyNotes.count - 1 else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            moveStickyNote(from: idx, to: idx + 1)
        }
    }

    public func toggleDockPosition() {
        notesDockPosition = (notesDockPosition == .right) ? .left : .right
    }

    public func handleCardHover(isHovered: Bool) {
        if isHovered {
            exitHoverTimer?.invalidate()
            exitHoverTimer = nil
        } else {
            scheduleExitHoverCheck()
        }
    }

    public func scheduleExitHoverCheck() {
        exitHoverTimer?.invalidate()
        // A pinned note, or one the user has typed into, stays open after the pointer leaves.
        guard pinnedOpenNoteId == nil, editingNoteId == nil else { return }

        // Grace period before collapsing:
        // When card is open: 0.8s for comfortable mouse movement
        // When only tabs are peeking (no card open): 0.35s
        let delay: TimeInterval = activeFlyoutNoteId != nil ? 0.8 : 0.35
        exitHoverTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard self.pinnedOpenNoteId == nil, self.editingNoteId == nil else { return }
                // Still inside the panel: keep the tabs (the cluster's own hover exit
                // schedules the check again later), but drop a peek card the pointer
                // has left for an empty part of the panel.
                if let panel = QuickNotePanelController.shared.handlePanel,
                   panel.isVisible, panel.frame.contains(NSEvent.mouseLocation) {
                    if self.activeFlyoutNoteId == nil, self.hoverCandidateNoteId == nil,
                       !self.isPeekCardHovered, self.hoveredDockNoteId != nil {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                            self.hoveredDockNoteId = nil
                        }
                        QuickNotePanelController.shared.updateHandlePosition()
                    }
                    return
                }
                self.isPeekCardHovered = false
                withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                    self.hoveredDockNoteId = nil
                    self.activeFlyoutNoteId = nil
                    self.isDockTabsPeeking = false
                }
                QuickNotePanelController.shared.adjustDockCluster(isOpen: false, isPeeking: false, isPeekCardActive: false)
            }
        }
    }

    public func pinOpen(noteId: UUID) {
        if pinnedOpenNoteId == noteId {
            // Unpin but keep the card on screen while the cursor is still over it;
            // leaving the card afterwards collapses it through the normal hover path.
            pinnedOpenNoteId = nil
            hoveredDockNoteId = noteId
            activeFlyoutNoteId = noteId
        } else {
            if editingNoteId != noteId { editingNoteId = nil }
            pinnedOpenNoteId = noteId
            hoveredDockNoteId = noteId
            activeFlyoutNoteId = noteId
            QuickNotePanelController.shared.adjustDockClusterForFlyout(isOpen: true)
        }
    }

    public func closeActiveCard() {
        exitHoverTimer?.invalidate()
        exitHoverTimer = nil
        pinnedOpenNoteId = nil
        editingNoteId = nil
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            hoveredDockNoteId = nil
            activeFlyoutNoteId = nil
        }
        QuickNotePanelController.shared.adjustDockClusterForFlyout(isOpen: false)
    }

    public func toggleFlyout(for noteId: UUID) {
        if pinnedOpenNoteId == noteId || activeFlyoutNoteId == noteId || hoveredDockNoteId == noteId {
            closeActiveCard()
        } else {
            pinOpen(noteId: noteId)
        }
    }

    public func openFlyout(for noteId: UUID) {
        pinOpen(noteId: noteId)
    }

    public func closeFlyout() {
        closeActiveCard()
    }

    public func updateCurrentNote(mutate: (inout StickyNoteItem) -> Void) {
        guard !stickyNotes.isEmpty else { return }
        let idx = min(max(0, activeStickyNoteIndex), stickyNotes.count - 1)
        mutate(&stickyNotes[idx])
        stickyNotes[idx].updatedAt = Date()
        syncLegacyQuickNoteState()
    }

    /// The legacy quick-note fields mirror the active note, the same note their setters and
    /// updateCurrentNote write to. Reading the first note here while writing the active one
    /// copied the first note over the active note on every edit, so typing was undone and
    /// other notes could be overwritten.
    public func syncLegacyQuickNoteState() {
        guard !stickyNotes.isEmpty else { return }
        let current = stickyNotes[min(max(0, activeStickyNoteIndex), stickyNotes.count - 1)]
        if quickStickyNoteText != current.content { quickStickyNoteText = current.content }
        if quickChecklistItems != current.checklist { quickChecklistItems = current.checklist }
    }

    public func addChecklistItem(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let newItem = QuickChecklistItem(title: trimmed)
        quickChecklistItems.append(newItem)
        updateCurrentNote { $0.checklist.append(newItem) }
    }

    public func toggleChecklistItem(_ id: UUID) {
        if let idx = quickChecklistItems.firstIndex(where: { $0.id == id }) {
            quickChecklistItems[idx].isDone.toggle()
        }
        updateCurrentNote { note in
            if let idx = note.checklist.firstIndex(where: { $0.id == id }) {
                note.checklist[idx].isDone.toggle()
            }
        }
    }

    public func removeChecklistItem(_ id: UUID) {
        quickChecklistItems.removeAll { $0.id == id }
        updateCurrentNote { $0.checklist.removeAll { $0.id == id } }
    }

    public func clearCompletedChecklistItems() {
        quickChecklistItems.removeAll { $0.isDone }
        updateCurrentNote { $0.checklist.removeAll { $0.isDone } }
    }

    public func inspectArchiveFile(url: URL) {
        let ext = url.pathExtension.lowercased()
        let path = url.path
        let proc = Process()
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        if ext == "zip" {
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            proc.arguments = ["-l", path]
        } else if ["tar", "gz", "tgz", "bz2", "xz"].contains(ext) {
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            proc.arguments = ["-tvf", path]
        } else {
            notify("Chỉ hỗ trợ xem trước cấu trúc file nén .zip, .tar, .gz, .tgz", isError: true)
            return
        }

        do {
            try proc.run()
            // Drain the pipe before waiting: a large listing fills it and blocks the tool.
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            let lines = output
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("Archive:") && !$0.hasPrefix("Length") && !$0.hasPrefix("----") }
            inspectedArchiveURL = url
            inspectedArchiveEntries = Array(lines.prefix(200))
            notify("Đã đọc danh sách \(inspectedArchiveEntries.count) mục trong \(url.lastPathComponent)")
        } catch {
            notify("Không thể đọc file nén: \(error.localizedDescription)", isError: true)
        }
    }

    public func photoRating(for url: URL) -> Int {
        photoRatings[url.path] ?? 0
    }

    public func setPhotoRating(for url: URL, stars: Int) {
        let clamped = max(0, min(5, stars))
        photoRatings[url.path] = clamped
        let nsURL = url as NSURL
        let tagNames: [String]
        switch clamped {
        case 5: tagNames = ["5★ Pick", "Green"]
        case 4: tagNames = ["4★", "Blue"]
        case 3: tagNames = ["3★", "Yellow"]
        case 2: tagNames = ["2★", "Orange"]
        case 1: tagNames = ["1★", "Red"]
        default: tagNames = []
        }
        try? nsURL.setResourceValue(tagNames, forKey: .tagNamesKey)
        notify(clamped > 0 ? "Đã đánh dấu \(clamped)★ cho \(url.lastPathComponent)" : "Đã xoá đánh giá sao của \(url.lastPathComponent)")
    }

    public func toggleFloatingFinderToolbar() {
        AppHostBridge.suppressReopen(for: 2.5)
        FloatingFinderToolbarController.shared.toggle()
        isFloatingFinderToolbarVisible = FloatingFinderToolbarController.shared.isVisible
    }
}

// MARK: - Floating Quick Sticky Note & Checklist Panel Controller (3-Tier Right-Edge Dock, Slide-Out Drawer & Multi-Window Detached Stickies)

final class StickyDockPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
public final class QuickNotePanelController: NSObject {
    public static let shared = QuickNotePanelController()

    // 1. Right-edge Dock Handle Panel (Small tab pill ~34×84pt hugging right screen edge)
    public var handlePanel: NSPanel?

    // 2. Slide-out Shelf Drawer Panel (~350pt wide)
    public var drawerPanel: NSPanel?

    // 3. Multi-window detached floating sticky note panels
    public var detachedPanels: [UUID: NSPanel] = [:]
    private var windowObservers: [UUID: [NSObjectProtocol]] = [:]
    private var outsideClickMonitors: [Any] = []
    private var pendingShrinkGeneration = 0
    private var screenObserver: NSObjectProtocol?

    private func installOutsideClickMonitors() {
        guard outsideClickMonitors.isEmpty else { return }
        let collapse: () -> Void = { [weak self] in
            guard let self, let panel = self.handlePanel, panel.isVisible else { return }
            let manager = MacUtilitiesManager.shared
            guard manager.pinnedOpenNoteId == nil, !panel.frame.contains(NSEvent.mouseLocation) else { return }
            manager.closeActiveCard()
            manager.setDockPeeking(false)
        }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in
            Task { @MainActor in collapse() }
        }) { outsideClickMonitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { event in
            collapse()
            return event
        }) { outsideClickMonitors.append(monitor) }
        // Scrolling over a tab is not a dwell: it must not open the peek card.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel], handler: { [weak self] event in
            if let panel = self?.handlePanel, event.window === panel {
                MacUtilitiesManager.shared.cancelHoverPeek()
            }
            return event
        }) { outsideClickMonitors.append(monitor) }
    }

    // Backward compatibility property
    public var panel: NSPanel? {
        get { drawerPanel ?? handlePanel }
        set { drawerPanel = newValue }
    }

    public func toggle() {
        // The edge shelf is the primary notes surface, not the legacy all-notes drawer.
        if handlePanel?.isVisible == true && MacUtilitiesManager.shared.isDockTabsPeeking {
            MacUtilitiesManager.shared.closeActiveCard()
            MacUtilitiesManager.shared.setDockPeeking(false)
        } else {
            show()
        }
    }

    public func show() {
        closeDrawer()
        let manager = MacUtilitiesManager.shared
        manager.notesEdgeEnabled = true
        showHandle()
        manager.setDockPeeking(true)
        restoreDetachedWindows()
    }

    public func hide() {
        closeDrawer()
        hideHandle()
    }

    // MARK: - Right-Edge Dock Handle

    public func showHandle() {
        guard MacUtilitiesManager.shared.notesEdgeEnabled else { return }
        if handlePanel == nil {
            createHandlePanel()
        }
        guard let handlePanel else { return }
        updateHandlePosition()
        handlePanel.orderFront(nil)
        MacUtilitiesManager.shared.isRightDockHandleVisible = true
        MacUtilitiesManager.shared.isFloatingQuickNoteVisible = true
    }

    public func hideHandle() {
        handlePanel?.orderOut(nil)
        MacUtilitiesManager.shared.isRightDockHandleVisible = false
        checkGlobalVisibility()
    }

    public func toggleHandle() {
        if handlePanel?.isVisible == true {
            hideHandle()
        } else {
            showHandle()
        }
    }

    public func updateHandlePosition() {
        let mgr = MacUtilitiesManager.shared
        adjustDockCluster(
            isOpen: mgr.activeVisibleNote != nil,
            isPeeking: mgr.isDockTabsPeeking,
            isPeekCardActive: mgr.activeVisibleNote == nil && mgr.hoveredDockNoteId != nil && mgr.isDockTabsPeeking
        )
    }

    public func calculateClusterHeight(isPeeking: Bool) -> CGFloat {
        let count = max(1, MacUtilitiesManager.shared.stickyNotes.count)
        if isPeeking {
            return min(800, max(360, CGFloat(count * 88 + 140)))
        }
        return min(500, max(120, CGFloat(count * 30 + 24)))
    }

    /// Dynamic edge frame:
    /// - Collapsed: 14pt slim indicator pills hugging the screen border.
    /// - Peeking: 34pt showing vertical tabs with titles.
    /// - Peek card active: 250pt showing hovered tab pulled out with preview.
    /// - Card open: 390pt showing the full pastel card sliding to the left of the tabs.
    private func dockFrame(isOpen: Bool, isPeeking: Bool, isPeekCardActive: Bool = false, on screen: CGRect) -> CGRect {
        StickyDockGeometry.frame(screen: screen, count: MacUtilitiesManager.shared.stickyNotes.count,
                                 expanded: isPeeking, preview: isPeekCardActive, editor: isOpen,
                                 left: MacUtilitiesManager.shared.notesDockPosition == .left)
    }

    public func adjustDockCluster(isOpen: Bool, isPeeking: Bool, isPeekCardActive: Bool = false) {
        guard let handlePanel else { return }
        let screen = Self.dockScreen.visibleFrame
        let targetFrame = dockFrame(isOpen: isOpen, isPeeking: isPeeking, isPeekCardActive: isPeekCardActive, on: screen)
        pendingShrinkGeneration &+= 1
        guard handlePanel.frame != targetFrame else { return }
        // Resize the transparent host synchronously. Animating the NSPanel while
        // SwiftUI inserts a 220pt card makes layout and mouse tracking use different
        // widths for several frames. Only the card content animates.
        guard targetFrame.width < handlePanel.frame.width else {
            applyDockFrame(targetFrame, to: handlePanel)
            return
        }
        // Shrinking waits for the card's exit animation, then resizes once.
        let generation = pendingShrinkGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self, weak handlePanel] in
            guard let self, let handlePanel, self.pendingShrinkGeneration == generation else { return }
            self.applyDockFrame(targetFrame, to: handlePanel)
        }
    }

    /// The dock grows toward the screen centre, so its origin moves with the width. Lay the
    /// SwiftUI content out at the new size before the window is shown again; otherwise the
    /// old layout is drawn for a frame at the old origin and the tabs jump away from the
    /// screen edge, leaving a gap before the peek card appears.
    private func applyDockFrame(_ frame: CGRect, to panel: NSPanel) {
        panel.disableScreenUpdatesUntilFlush()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrame(frame, display: false)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        CATransaction.commit()
    }

    public func adjustDockClusterForFlyout(isOpen: Bool) {
        adjustDockCluster(isOpen: isOpen, isPeeking: MacUtilitiesManager.shared.isDockTabsPeeking, isPeekCardActive: false)
    }

    static let dockDisplayKey = "TransTools_NotesDockDisplay"

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    /// The screen the notes dock lives on: the one the user picked if it is connected,
    /// otherwise the screen with the menu bar (not whichever screen had focus at launch).
    static var dockScreen: NSScreen {
        let saved = UserDefaults.standard.object(forKey: dockDisplayKey) as? UInt32
        if let saved, let match = NSScreen.screens.first(where: { displayID(of: $0) == saved }) { return match }
        return NSScreen.screens.first ?? NSScreen.main ?? NSScreen()
    }

    /// Re-places the dock when displays are plugged in, removed or rearranged.
    private func observeScreenChanges() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { QuickNotePanelController.shared.updateHandlePosition() }
        }
    }

    private func createHandlePanel() {
        observeScreenChanges()
        let screen = Self.dockScreen.visibleFrame
        let frame = dockFrame(isOpen: false, isPeeking: false, on: screen)
        let p = StickyDockPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.title = "Ghi chú Dock"
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = false
        p.isReleasedWhenClosed = false
        p.backgroundColor = NSColor.clear
        p.isOpaque = false
        p.hasShadow = false
        p.contentView = NSHostingView(rootView: StickyDockClusterView())
        handlePanel = p
        installOutsideClickMonitors()
    }

    // MARK: - Slide-Out Shelf Drawer

    /// The note views draw their own header controls; hide AppKit's traffic lights so they
    /// never overlap the custom header.
    private func hideStandardButtons(_ p: NSPanel) {
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            p.standardWindowButton(kind)?.isHidden = true
        }
    }

    public func openDrawer() {
        showHandle()
        if drawerPanel == nil {
            createDrawerPanel()
        }
        guard let drawerPanel else { return }
        AppHostBridge.closeMenuBarPanelHandler?()

        let screen = PopupPresentation.screen()?.visibleFrame ?? CGRect(x: 100, y: 100, width: 1200, height: 800)
        let width: CGFloat = 350
        let height: CGFloat = min(740, max(460, screen.height - 80))
        let targetX = screen.maxX - width - 10
        let targetY = max(screen.minY + 40, screen.midY - (height / 2))
        let targetFrame = CGRect(x: targetX, y: targetY, width: width, height: height)

        if !drawerPanel.isVisible {
            let startFrame = CGRect(x: screen.maxX + 10, y: targetY, width: width, height: height)
            drawerPanel.setFrame(startFrame, display: false)
            drawerPanel.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                drawerPanel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            drawerPanel.makeKeyAndOrderFront(nil)
        }

        MacUtilitiesManager.shared.isRightDockDrawerOpen = true
        MacUtilitiesManager.shared.isFloatingQuickNoteVisible = true
    }

    public func closeDrawer() {
        guard let drawerPanel, drawerPanel.isVisible else {
            MacUtilitiesManager.shared.isRightDockDrawerOpen = false
            checkGlobalVisibility()
            return
        }
        let screen = PopupPresentation.screen(for: drawerPanel.frame)?.visibleFrame ?? drawerPanel.frame
        var endFrame = drawerPanel.frame
        endFrame.origin.x = screen.maxX + 10

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            drawerPanel.animator().setFrame(endFrame, display: true)
        }, completionHandler: { [weak self] in
            self?.drawerPanel?.orderOut(nil)
            MacUtilitiesManager.shared.isRightDockDrawerOpen = false
            self?.checkGlobalVisibility()
        })
    }

    public func toggleDrawer() {
        if drawerPanel?.isVisible == true {
            closeDrawer()
        } else {
            openDrawer()
        }
    }

    private func createDrawerPanel() {
        let screen = PopupPresentation.screen()?.visibleFrame ?? CGRect(x: 100, y: 100, width: 1200, height: 800)
        let width: CGFloat = 350
        let height: CGFloat = min(740, max(460, screen.height - 80))
        let frame = CGRect(
            x: screen.maxX - width - 10,
            y: max(screen.minY + 40, screen.midY - (height / 2)),
            width: width,
            height: height
        )
        let p = NSPanel(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.title = "Ghi chú & Sổ tay · TransTools"
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        hideStandardButtons(p)
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = false
        p.isReleasedWhenClosed = false
        p.backgroundColor = NSColor.clear
        p.isOpaque = false
        p.hasShadow = true
        p.minSize = NSSize(width: 320, height: 380)
        p.maxSize = NSSize(width: 520, height: 950)
        p.contentView = NSHostingView(rootView: StickyNotesDrawerView())
        drawerPanel = p
    }

    // MARK: - Multi-Window Detached Floating Stickies

    public func showDetachedWindow(for note: StickyNoteItem) {
        if let existing = detachedPanels[note.id] {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let screen = PopupPresentation.screen()?.visibleFrame ?? CGRect(x: 100, y: 100, width: 1200, height: 800)
        let width: CGFloat = note.detachedWidth ?? 310
        let height: CGFloat = note.detachedHeight ?? 330
        let offsetStep = CGFloat((detachedPanels.count % 5) * 28)
        let originX: CGFloat = note.detachedX ?? max(screen.minX + 40, screen.midX - (width / 2) + offsetStep)
        let originY: CGFloat = note.detachedY ?? max(screen.minY + 40, screen.midY - (height / 2) - offsetStep)

        let frame = CGRect(x: originX, y: originY, width: width, height: height)
        let p = NSPanel(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.title = note.title.isEmpty ? "Ghi chú nổi" : note.title
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        hideStandardButtons(p)
        p.isFloatingPanel = true
        p.level = note.isPinned ? .floating : .normal
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isMovableByWindowBackground = true
        p.isReleasedWhenClosed = false
        p.backgroundColor = NSColor.clear
        p.isOpaque = false
        p.hasShadow = true
        p.minSize = NSSize(width: 250, height: 180)
        p.maxSize = NSSize(width: 700, height: 900)
        p.contentView = NSHostingView(rootView: SingleFloatingStickyNoteView(noteId: note.id))

        let noteId = note.id
        let moveObs = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: p,
            queue: .main
        ) { [weak p] _ in
            MainActor.assumeIsolated {
                guard let p else { return }
                MacUtilitiesManager.shared.updateNoteFrame(id: noteId, frame: p.frame)
            }
        }

        let resizeObs = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: p,
            queue: .main
        ) { [weak p] _ in
            MainActor.assumeIsolated {
                guard let p else { return }
                MacUtilitiesManager.shared.updateNoteFrame(id: noteId, frame: p.frame)
            }
        }

        windowObservers[note.id] = [moveObs, resizeObs]
        detachedPanels[note.id] = p
        p.makeKeyAndOrderFront(nil)
        MacUtilitiesManager.shared.isFloatingQuickNoteVisible = true
    }

    public func closeDetachedWindow(for noteId: UUID) {
        if let p = detachedPanels.removeValue(forKey: noteId) {
            p.orderOut(nil)
        }
        if let observers = windowObservers.removeValue(forKey: noteId) {
            for obs in observers {
                NotificationCenter.default.removeObserver(obs)
            }
        }
        checkGlobalVisibility()
    }

    public func setDetachedWindowPinned(noteId: UUID, isPinned: Bool) {
        if let p = detachedPanels[noteId] {
            p.level = isPinned ? .floating : .normal
        }
    }

    public func focusDetachedWindow(for noteId: UUID) {
        if let p = detachedPanels[noteId] {
            p.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                p.animator().alphaValue = 0.5
            } completionHandler: {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.14
                    p.animator().alphaValue = 1.0
                }
            }
        } else {
            if let note = MacUtilitiesManager.shared.stickyNotes.first(where: { $0.id == noteId }) {
                showDetachedWindow(for: note)
            }
        }
    }

    public func restoreDetachedWindows() {
        let detached = MacUtilitiesManager.shared.stickyNotes.filter { $0.isDetached }
        for note in detached {
            showDetachedWindow(for: note)
        }
    }

    public func checkGlobalVisibility() {
        let hasHandle = handlePanel?.isVisible == true
        let hasDrawer = drawerPanel?.isVisible == true
        let hasDetached = !detachedPanels.isEmpty
        MacUtilitiesManager.shared.isFloatingQuickNoteVisible = (hasHandle || hasDrawer || hasDetached)
    }

    // MARK: - Backward Compatibility Methods

    public func dock(to edge: StickyDockEdge) {
        guard let p = drawerPanel ?? handlePanel, let screen = PopupPresentation.screen(for: p.frame) else { return }
        let vf = screen.visibleFrame
        let w = p.frame.width
        let h = p.frame.height
        let targetX: CGFloat = (edge == .left) ? vf.minX + 8 : (vf.maxX - w - 8)
        let targetFrame = CGRect(x: targetX, y: max(vf.minY + 20, min(vf.maxY - h - 20, p.frame.origin.y)), width: w, height: h)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            p.animator().setFrame(targetFrame, display: true)
        }
        MacUtilitiesManager.shared.updateCurrentNote { $0.dockEdge = edge }
    }

    public func undock() {
        MacUtilitiesManager.shared.updateCurrentNote { $0.dockEdge = .none }
    }

    public func toggleCollapse() {
        toggleDrawer()
    }
}

// MARK: - Floating Drop Tray Panel Controller

@MainActor
public final class DropTrayPanelController {
    public static let shared = DropTrayPanelController()
    private var panel: NSPanel?

    public func toggle() {
        if panel?.isVisible == true {
            hide()
        } else {
            show()
        }
    }

    public func show() {
        let manager = MacUtilitiesManager.shared
        if panel == nil {
            let screen = PopupPresentation.screen()?.visibleFrame ?? CGRect(x: 100, y: 100, width: 1200, height: 800)
            let width: CGFloat = 340
            let height: CGFloat = 290
            let frame = CGRect(
                x: screen.maxX - width - 20,
                y: screen.midY - height / 2,
                width: width,
                height: height
            )
            let p = NSPanel(
                contentRect: frame,
                styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            p.title = "Khay thả file · TransTools"
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isFloatingPanel = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isMovableByWindowBackground = true
            p.isReleasedWhenClosed = false
            p.minSize = NSSize(width: 300, height: 240)
            p.contentView = NSHostingView(rootView: FloatingDropTrayView())
            panel = p
        }
        AppHostBridge.closeMenuBarPanelHandler?()
        if let panel { PopupPresentation.constrain(panel, avoidOthers: true) }
        panel?.makeKeyAndOrderFront(nil)
        manager.isFloatingDropTrayVisible = true
    }

    public func hide() {
        panel?.orderOut(nil)
        MacUtilitiesManager.shared.isFloatingDropTrayVisible = false
    }
}

// MARK: - Finder Right-Click Services Provider (NSServices)

@MainActor
public final class MacFinderServicesProvider: NSObject {
    public static let shared = MacFinderServicesProvider()

    private func extractURLs(from pboard: NSPasteboard) -> [URL] {
        if let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return urls
        }
        return []
    }

    @objc public func openInDropTray(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = extractURLs(from: pboard)
        guard !urls.isEmpty else { return }
        MacUtilitiesManager.shared.addDropTrayItems(urls)
        DropTrayPanelController.shared.show()
    }

    @objc public func openInBatchRename(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = extractURLs(from: pboard)
        guard !urls.isEmpty else { return }
        let manager = MacUtilitiesManager.shared
        manager.renameFiles = urls
        manager.selectedSection = .finderRename
        let appState = MacToolsAppState.shared
        appState.selectedDashboardTab = 7
        appState.showMainWindow()
    }

    @objc public func openInMacTools(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = extractURLs(from: pboard)
        guard !urls.isEmpty else { return }
        let manager = MacUtilitiesManager.shared
        let firstExt = urls.first?.pathExtension.lowercased() ?? ""
        if firstExt == "pdf" {
            MacMediaAndPDFProcessor.shared.pdfInputURLs = urls
            manager.selectedSection = .pdfTools
        } else if ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "bmp"].contains(firstExt) {
            MacMediaAndPDFProcessor.shared.imageInputURLs = urls
            manager.selectedSection = .imageTools
        } else if ["mp4", "mov", "mkv", "m4v", "mp3", "wav", "m4a"].contains(firstExt) {
            MacMediaAndPDFProcessor.shared.mediaInputURL = urls.first
            manager.selectedSection = .mediaTools
        } else {
            manager.renameFiles = urls
            manager.selectedSection = .finderRename
        }
        let appState = MacToolsAppState.shared
        appState.selectedDashboardTab = 7
        appState.showMainWindow()
    }

    @objc public func copyFilePathsService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = extractURLs(from: pboard)
        guard !urls.isEmpty else { return }
        MacUtilitiesManager.shared.copyFinderPaths(urls: urls, style: .posix)
    }
}
