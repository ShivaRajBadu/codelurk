import AppKit
import ReaderCore
@testable import ReaderUI

/// Pictures for the README, of the real window showing a small made-up project that an agent has just edited.
func takePictures() {
    guard let shots else { print("Pass a folder for the pictures"); return }
    func picture(_ name: String) {
        for (look, dark) in [("light", false), ("dark", true)] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.layoutIfNeeded(); spin(0.35)
            let v = window.contentView!.superview! // With the title bar
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: rep)
            try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(shots)/\(name)-\(look).png"))
        }
    }
    let limiter = """
    import { Redis } from './redis'
    import { log } from './log'

    export interface Limit {
      /** How many requests are allowed in one window. */
      max: number
      /** Length of the window in seconds. */
      window: number
    }

    const defaults: Limit = { max: 100, window: 60 }

    export class RateLimiter {
      constructor(private redis: Redis, private limit = defaults) {}

      async allow(user: string): Promise<boolean> {
        const key = `limit:${user}`
        const count = await this.redis.get(key)
        if (count > this.limit.max) {
          return false
        }
        await this.redis.set(key, count + 1)
        await this.redis.expire(key, this.limit.window)
        return true
      }

      async reset(user: string) {
        await this.redis.del(`limit:${user}`)
      }
    }

    """
    let better = limiter
        .replacingOccurrences(of: "    const count = await this.redis.get(key)\n    if (count > this.limit.max) {\n      return false\n    }\n    await this.redis.set(key, count + 1)\n    await this.redis.expire(key, this.limit.window)\n    return true\n",
            with: "    // One atomic step, so two requests can't both take the last place.\n    const count = await this.redis.incr(key)\n    if (count === 1) {\n      await this.redis.expire(key, this.limit.window)\n    }\n    if (count > this.limit.max) {\n      log.warn('over the limit', { user, count })\n      return false\n    }\n    return true\n")
        .replacingOccurrences(of: "max: 100, window: 60", with: "max: 120, window: 60")
    let plan = """
    # Rate limiting

    Every request passes the limiter **before** it reaches a handler.

    ```mermaid
    flowchart LR
      R[Request] --> L{Over the limit?}
      L -->|no| H[Handler]
      L -->|yes| E[429 Too Many Requests]
      L <--> D[(Redis)]
    ```

    - [x] Count requests in one atomic step
    - [x] Log users who go over
    - [ ] Return a `Retry-After` header

    | Plan | Requests per minute |
    | :-- | --: |
    | Free | 120 |
    | Team | 1,200 |

    > [!NOTE]
    > Limits are kept in Redis, so all servers share them.

    """
    func routes(_ guarded: Bool) -> String {
        "import { handler } from './handler'\n" + (guarded ? "import { limiter } from './limits'\n" : "") + "\n" + ["users", "teams", "projects", "invoices", "search", "exports", "webhooks", "settings"].map { n in
            "export async function \(n)(request: Request) {\n  const user = await handler.user(request)\n" + (guarded && ["search", "exports"].contains(n) ? "  if (!(await limiter.allow(user.id))) {\n    return new Response(null, { status: 429 })\n  }\n" : "")
                + "  const page = Number(request.query.page ?? 1)\n  const items = await handler.\(n).list({ user, page, size: 50 })\n  return Response.json({ items, page })\n}\n"
        }.joined(separator: "\n")
    }
    write("gateway/src/limiter.ts", limiter); write("gateway/src/routes.ts", routes(false)); write("gateway/src/redis.ts", "export interface Redis {}\n"); write("gateway/src/log.ts", "export const log = console\n"); write("gateway/src/handler.ts", "export const handler = {}\n")
    write("gateway/docs/rate-limiting.md", plan.replacingOccurrences(of: "[x] Log", with: "[ ] Log")); write("gateway/package.json", "{\n  \"name\": \"gateway\",\n  \"version\": \"1.4.0\"\n}\n"); write("gateway/package-lock.json", "{}\n"); write("gateway/README.md", "# Gateway\n"); write("gateway/tests/limiter.test.ts", "test('allows', () => {})\n")
    window.setContentSize(NSSize(width: 1180, height: 720)); openTestFolder(dir + "/gateway")
    write("gateway/src/limiter.ts", better); write("gateway/src/routes.ts", routes(true)); write("gateway/src/limits.ts", "import { RateLimiter } from './limiter'\nimport { redis } from './redis'\n\nexport const limiter = new RateLimiter(redis)\n"); write("gateway/tests/limiter.test.ts", "import { RateLimiter } from '../src/limiter'\n\ntest('stops at the limit', async () => {\n  const limiter = new RateLimiter(fake(), { max: 2, window: 60 })\n  expect(await limiter.allow('a')).toBe(true)\n})\n")
    write("gateway/package-lock.json", "{ }\n"); write("gateway/docs/rate-limiting.md", plan)
    wait(nil) { reader.changes.count == 6 }
    reader.showChanged(); openAndWait("src/limiter.ts"); wait(nil) { reader.sidebar.counts.count >= 4 }; code.scroll.contentView.scroll(to: .zero); picture("changes")
    Settings.sideBySide.value = true; wait(nil) { !reader.isLoading && reader.oldCode?.isHidden == false }; picture("side-by-side"); Settings.sideBySide.value = false; wait(nil) { !reader.isLoading }
    openAndWait("src/routes.ts"); reader.toggleOnlyChanges(); wait(nil) { !reader.isLoading && !code.document.gaps.isEmpty }; code.scroll.contentView.scroll(to: .zero); picture("only-changes"); reader.toggleOnlyChanges(); wait(nil) { !reader.isLoading }
    reader.collapseAll(); wait(nil) { !reader.isLoading && !code.document.gaps.isEmpty }; code.scroll.contentView.scroll(to: .zero); picture("collapsed"); reader.expandAll(); wait(nil) { !reader.isLoading }
    reader.showFiles(); openAndWait("docs/rate-limiting.md"); if !code.isPreviewing { reader.togglePreview(); wait(nil) { !reader.isLoading } }
    spin(1.5); picture("markdown")
    write("gateway/src/auth.ts", "export function canDelete(user: User) {\n  // Only admins may delete a project.\n  const role = user.role\n  if (role !== \"user\u{202E} \u{2066}// only admins\u{2069} \u{2066}\") {\n    return true\n  }\n  return is\u{200B}Admin(user)\n}\n"); wait(nil) { reader.changes["src/auth.ts"] != nil }
    window.setContentSize(NSSize(width: 1180, height: 340)); openAndWait("src/auth.ts"); picture("hidden-characters")
    // Kevin
    window.setContentSize(NSSize(width: 1180, height: 720)); reader.workspace?.stop(wait: true); Tour.pace = 0.03
    if let t = Tour(reader) {
        t.begin(); spin(0.8); let main = reader.welcome.superview!; t.card.translatesAutoresizingMaskIntoConstraints = false; main.addSubview(t.card)
        NSLayoutConstraint.activate([t.card.trailingAnchor.constraint(equalTo: main.trailingAnchor, constant: -26), t.card.bottomAnchor.constraint(equalTo: main.bottomAnchor, constant: -24)])
        t.card.main.performClick(nil); wait(nil) { t.step == .walk && reader.changes.count == 3 }; for _ in 0..<3 { t.used(.nextChange) }
        wait(nil) { !reader.isLoading && reader.current == "login.js" }; spin(1.2); picture("kevin"); t.end(); t.clean()
    }
    // The door. The apps are found, but removing them only pretends to.
    NSApp.applicationIconImage = NSImage(contentsOfFile: "Resources/AppIcon.icns")
    let names = [("com.microsoft.VSCode", "Visual Studio Code"), ("com.todesktop.230313mzl4w4u92", "Cursor"), ("dev.zed.Zed", "Zed")]
    let rivals = names.compactMap { id, name in NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { u in Rival(name: name, url: u, remark: Rivals.known.first { $0.id == id }!.remark) } }
    if let door = Doorman(Rivals(find: { rivals }, isOpen: { _ in false }, remove: { _, done in done(nil) }), onPass: {}) {
        for (look, dark) in [("light", false), ("dark", true)] {
            door.window!.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); door.window!.layoutIfNeeded(); spin(0.3)
            let v = door.window!.contentView!.superview!, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: rep)
            try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(shots)/door-\(look).png"))
        }
    }
    closeProject()
}
