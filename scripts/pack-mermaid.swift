// Packs the Mermaid script that draws diagrams into Resources/mermaid.js.lzma.
// Usage, from the top folder: swift scripts/pack-mermaid.swift <mermaid package>/dist/mermaid.min.js
// The package is "mermaid" on npm. When updating it, bring Resources/Acknowledgements.txt up to date with its LICENSE and THIRD_PARTY_NOTICES.
import Foundation

guard CommandLine.arguments.count == 2, let script = NSData(contentsOfFile: CommandLine.arguments[1]) else { print("Usage: swift scripts/pack-mermaid.swift <mermaid.min.js>"); exit(1) }
let packed = try script.compressed(using: .lzma)
try packed.write(to: URL(fileURLWithPath: "Resources/mermaid.js.lzma"))
print("Packed \(script.length) bytes into \(packed.length)")
