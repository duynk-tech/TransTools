import CoreImage
import AppKit

/// Background presets and colour grading shared by the video studio and the image editor.
enum StudioLook {
    /// Gradient backgrounds in display order (key, Vietnamese title).
    static let gradients: [(key: String, title: String)] = [
        ("mint", "Bạc hà"), ("ocean", "Đại dương"), ("sunset", "Hoàng hôn"), ("aurora", "Cực quang"),
        ("royal", "Hoàng gia"), ("rose", "Hồng"), ("emerald", "Lục bảo"), ("sand", "Cát"),
        ("dark", "Tối"), ("obsidian", "Đen")
    ]

    /// Colour filters in display order (key, Vietnamese title).
    static let filters: [(key: String, title: String)] = [
        ("none", "Gốc"), ("vibrant", "Rực"), ("warm", "Ấm"), ("cool", "Lạnh"), ("cinema", "Điện ảnh"), ("mono", "Đơn sắc")
    ]

    /// Start and end colours of a gradient preset (unknown keys fall back to mint).
    static func gradientColors(_ key: String) -> (CIColor, CIColor) {
        switch key {
        case "ocean": return (CIColor(red: 0.11, green: 0.38, blue: 0.68), CIColor(red: 0.44, green: 0.82, blue: 0.94))
        case "sunset": return (CIColor(red: 0.86, green: 0.36, blue: 0.34), CIColor(red: 0.98, green: 0.78, blue: 0.52))
        case "aurora": return (CIColor(red: 0.16, green: 0.18, blue: 0.48), CIColor(red: 0.20, green: 0.78, blue: 0.68))
        case "royal": return (CIColor(red: 0.24, green: 0.16, blue: 0.46), CIColor(red: 0.54, green: 0.36, blue: 0.82))
        case "rose": return (CIColor(red: 0.74, green: 0.26, blue: 0.48), CIColor(red: 0.96, green: 0.68, blue: 0.76))
        case "emerald": return (CIColor(red: 0.07, green: 0.34, blue: 0.28), CIColor(red: 0.24, green: 0.68, blue: 0.54))
        case "obsidian": return (CIColor(red: 0.06, green: 0.07, blue: 0.09), CIColor(red: 0.15, green: 0.18, blue: 0.22))
        case "sand": return (CIColor(red: 0.82, green: 0.75, blue: 0.64), CIColor(red: 0.95, green: 0.92, blue: 0.86))
        case "dark": return (CIColor(red: 0.11, green: 0.14, blue: 0.17), CIColor(red: 0.20, green: 0.26, blue: 0.29))
        default: return (CIColor(red: 0.34, green: 0.66, blue: 0.57), CIColor(red: 0.84, green: 0.94, blue: 0.88))
        }
    }

    static func nsColors(_ key: String) -> (NSColor, NSColor) {
        let (a, b) = gradientColors(key)
        return (NSColor(ciColor: a), NSColor(ciColor: b))
    }

    /// Diagonal gradient (bottom-left to top-right) filling `output`.
    static func gradient(_ key: String, output: CGRect) -> CIImage {
        let colors = gradientColors(key)
        return CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: output.minX, y: output.minY),
            "inputPoint1": CIVector(x: output.maxX, y: output.maxY),
            "inputColor0": colors.0,
            "inputColor1": colors.1
        ])!.outputImage!.cropped(to: output)
    }

    /// Filter preset plus brightness (-1…1, 0 = unchanged), contrast and saturation (1 = unchanged),
    /// temperature shift in kelvin (0 = unchanged) and sharpening (0 = none).
    static func graded(_ image: CIImage, filter: String, brightness: Double, contrast: Double, saturation: Double,
                       temperature: Double = 0, sharpness: Double = 0, frame: CGRect) -> CIImage {
        var result = image
        var b = brightness, c = contrast, s = saturation

        func tinted(_ target: CIVector) {
            if let output = CIFilter(name: "CITemperatureAndTint", parameters: [
                kCIInputImageKey: result, "inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": target
            ])?.outputImage {
                result = output.cropped(to: frame)
            }
        }

        switch filter {
        case "vibrant":
            s *= 1.25
            c *= 1.08
        case "warm":
            tinted(CIVector(x: 5400, y: 10))
            s *= 1.08
        case "cool":
            tinted(CIVector(x: 7800, y: -8))
        case "cinema":
            c *= 1.14
            s *= 0.90
            b -= 0.02
        case "mono":
            s = 0.0
            c *= 1.12
        default:
            break
        }
        if abs(temperature) > 1 {
            // Warmer (positive) lowers the target neutral, like the "warm" preset.
            tinted(CIVector(x: 6500 - temperature, y: 0))
        }
        if abs(b) > 0.002 || abs(c - 1.0) > 0.005 || abs(s - 1.0) > 0.005,
           let controls = CIFilter(name: "CIColorControls", parameters: [
               kCIInputImageKey: result, kCIInputBrightnessKey: b, kCIInputContrastKey: c, kCIInputSaturationKey: s
           ])?.outputImage {
            result = controls.cropped(to: frame)
        }
        if sharpness > 0.01,
           let sharpened = CIFilter(name: "CISharpenLuminance", parameters: [kCIInputImageKey: result, kCIInputSharpnessKey: sharpness])?.outputImage {
            result = sharpened.cropped(to: frame)
        }
        return result
    }
}
