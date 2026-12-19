import Foundation

/// Formatting shared by the menu bar, dropdown and dashboard.
public enum Fmt {
    public static func percent(_ v: Double) -> String {
        "\(Int(v.rounded()))%"
    }

    /// Memory sizes use 1024 like Activity Monitor; disk sizes pass base 1000 like Finder.
    public static func bytes(_ b: Double, base: Double = 1024) -> String {
        let gb = base * base * base
        let mb = base * base
        if b >= 100 * gb { return String(format: "%.0f GB", b / gb) }
        if b >= gb { return String(format: "%.1f GB", b / gb) }
        if b >= mb { return String(format: "%.0f MB", b / mb) }
        if b >= base { return String(format: "%.0f KB", b / base) }
        return String(format: "%.0f B", b)
    }

    public static func bytes(_ b: UInt64, base: Double = 1024) -> String {
        bytes(Double(b), base: base)
    }

    /// Bytes per second. Compact form is for the menu bar: "1.2M", "30K".
    public static func rate(_ bps: Double, compact: Bool = false) -> String {
        let v = max(0, bps)
        if compact {
            if v >= 1e9 { return String(format: "%.1fG", v / 1e9) }
            if v >= 1e7 { return String(format: "%.0fM", v / 1e6) }
            if v >= 1e6 { return String(format: "%.1fM", v / 1e6) }
            return String(format: "%.0fK", v / 1e3)
        }
        if v >= 1e9 { return String(format: "%.1f GB/s", v / 1e9) }
        if v >= 1e6 { return String(format: "%.1f MB/s", v / 1e6) }
        if v >= 1e3 { return String(format: "%.0f KB/s", v / 1e3) }
        return String(format: "%.0f B/s", v)
    }

    public static func temperature(_ celsius: Double, fahrenheit: Bool, compact: Bool = false) -> String {
        let v = fahrenheit ? celsius * 9 / 5 + 32 : celsius
        let n = Int(v.rounded())
        if compact { return "\(n)°" }
        return fahrenheit ? "\(n)°F" : "\(n)°C"
    }

    public static func watts(_ w: Double) -> String {
        w < 10 ? String(format: "%.1f W", w) : String(format: "%.0f W", w)
    }

    public static func rpm(_ r: Double) -> String {
        "\(Int(r.rounded())) rpm"
    }

    public static func duration(minutes: Int) -> String {
        "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }
}
