import AppKit
import ReaderCore
@testable import ReaderUI

/// The numbers in the README. Run an optimised build: swift build -c release -Xswiftc -enable-testing
func takeNumbers() {
    func memory() -> Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Double(info.phys_footprint) / 1_048_576
    }
    let body = (0..<200).map { "export function part\($0)(name: string) {\n  // step \($0)\n  return `hi ${name}` + \($0)\n}\n" }.joined()
    for i in 0..<20_000 { let d = "\(dir)/pkg\(i / 200)"; if i % 200 == 0 { try! fm.createDirectory(atPath: d, withIntermediateDirectories: true) }; fm.createFile(atPath: "\(d)/file\(i).ts", contents: Data((i % 10 == 0 ? body : "export const a\(i) = \(i)\n").utf8)) }
    write("big.ts", String(repeating: "  const total = rows.reduce((a, b) => a + b, 0) // sum\n", count: 60_000))
    let start = Date(); _ = window; window.layoutIfNeeded(); draw()
    print(String(format: "window made and drawn: %.0f ms", Date().timeIntervalSince(start) * 1000))
    let open = Date(); reader.openFolder(dir); var listed = false; reader.workspace!.files { _, _ in listed = true }; wait(nil) { listed }
    print(String(format: "folder of 20,001 files listed: %.0f ms", Date().timeIntervalSince(open) * 1000))
    spin(2); let file = Date(); openAndWait("pkg0/file0.ts"); draw(); print(String(format: "a file opened and drawn: %.0f ms", Date().timeIntervalSince(file) * 1000))
    spin(1); print(String(format: "memory with that folder and file open: %.0f MB", memory()))
    let big = Date(); openAndWait("big.ts"); draw(); print(String(format: "60,000 lines opened and drawn: %.0f ms", Date().timeIntervalSince(big) * 1000))
    openAndWait("pkg0/file0.ts"); spin(0.5); let edit = Date(); write("pkg0/file0.ts", body + "// new\n"); wait(nil) { code.document.added == 1 }; print(String(format: "an edit on screen after: %.0f ms", Date().timeIntervalSince(edit) * 1000))
    var paths: [String]?; reader.workspace!.files { f, _ in paths = f }; wait(nil) { paths != nil }
    let search = Date(); var done = false; FileSearch().start(root: dir, files: paths!, query: "part199", wholeWord: false) { _, d in done = d }; wait(nil) { done }; print(String(format: "20,001 files searched: %.0f ms", Date().timeIntervalSince(search) * 1000))
    closeProject()
}
