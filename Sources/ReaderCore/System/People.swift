// Numbers, sizes and dates as people write them. macOS does that by itself, in the way that was chosen there. CoreChecks compares both.

extension Int {
    /// Such as 12,345.
    public var forPeople: String {
        #if canImport(Darwin)
        formatted()
        #else
        plainNumber
        #endif
    }
    /// Such as 1.2 MB.
    public var sizeForPeople: String {
        #if canImport(Darwin)
        ByteCountFormatter.string(fromByteCount: Int64(self), countStyle: .file)
        #else
        plainSize
        #endif
    }

    var plainNumber: String {
        var out = "", digits = String(magnitude)[...]
        while digits.count > 3 { out = "," + digits.suffix(3) + out; digits = digits.dropLast(3) }
        return (self < 0 ? "-" : "") + digits + out
    }
    var plainSize: String {
        if self < 1000 { return self == 0 ? "Zero KB" : self == 1 ? "1 byte" : "\(self) bytes" }
        var size = Double(self), unit = 0
        while size >= 999.5, unit < 4 { size /= 1000; unit += 1 }
        // Large units get up to two digits behind the point.
        let digits = [0, 0, 1, 2, 2][unit], whole = Int((size * [1, 10, 100][digits]).rounded(.toNearestOrEven)), parts = (whole / [1, 10, 100][digits], whole % [1, 10, 100][digits])
        var rest = String(parts.1)
        rest = String(repeating: "0", count: Swift.max(0, digits - rest.count)) + rest
        while rest.hasSuffix("0") { rest.removeLast() }
        return "\(parts.0)" + (digits == 0 || rest.isEmpty ? "" : "." + rest) + " " + ["bytes", "KB", "MB", "GB", "TB"][unit]
    }
}
