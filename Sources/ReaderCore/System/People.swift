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
        var size = 0, parts = 1, whole = 1
        for (name, digits) in [("KB", 1), ("MB", 10), ("GB", 100), ("TB", 100)] {
            // In tenths or hundredths, rounded.
            (whole, parts) = (whole * 1000, digits)
            size = self / whole * parts + (self % whole * parts + whole / 2) / whole
            if size >= 1000 * parts, name != "TB" { continue }
            let rest = size % parts == 0 ? "" : "." + String(size % parts + parts).dropFirst()
            return String(size / parts) + (rest.count == 3 && rest.hasSuffix("0") ? String(rest.dropLast()) : rest) + " " + name
        }
        return ""
    }
}
