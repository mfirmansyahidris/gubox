import AppKit
import Testing
@testable import GuBoxNotch

@MainActor @Suite("Alerts from other apps")
struct AlertLinkTests {
    @Test func readsEveryValue() throws {
        let link = try #require(AlertLink("gubox://alert?title=Build%20finished&text=my-app%2C%203%20min&icon=hammer&app=com.apple.Terminal&level=good"))
        #expect(link.title == "Build finished")
        #expect(link.text == "my-app, 3 min")
        #expect(link.icon == "hammer")
        #expect(link.app == "com.apple.Terminal")
        #expect(link.level == .good)
    }

    @Test func needsATitleAndTheRightLink() {
        #expect(AlertLink("gubox://alert?title=Hi") != nil)
        for link in ["gubox://alert", "gubox://alert?title=", "gubox://alert?title=%20%0A", "gubox://alert?text=Hi",
                     "gubox://open?title=Hi", "https://alert?title=Hi", "gubox:alert?title=Hi", ""] {
            #expect(AlertLink(link) == nil, "\(link)")
        }
    }

    @Test func textStaysShortAndOnOneLine() throws {
        let long = String(repeating: "a", count: 500)
        let link = try #require(AlertLink("gubox://alert?title=\(long)&text=\(long)&level=loud"))
        #expect(link.title.count == AlertLink.maxTitle && link.title.hasSuffix("…"))
        #expect(link.text.count == AlertLink.maxText)
        #expect(link.level == .none)
        #expect(AlertLink("gubox://alert?title=a%0Ab%09%00c%E2%80%AEd")?.title == "a b cd")
        #expect(AlertLink("gubox://alert?title=%F0%9F%91%A9%E2%80%8D%F0%9F%92%BB%20ok")?.title == "👩‍💻 ok")
    }

    @Test func iconThenAppThenSender() throws {
        func alert(_ query: String, sender: pid_t? = nil) throws -> NotchAlert {
            try #require(AlertLink("gubox://alert?title=Hi" + query)).alert(sender: sender)
        }
        let symbol = try alert("&icon=hammer&app=com.apple.finder")
        #expect(symbol.symbol == "hammer" && symbol.image == nil)
        // A name that is no symbol counts as not sent.
        #expect(try alert("&icon=no.such.symbol&app=com.apple.finder").image != nil)
        let finder = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        #expect(try alert("", sender: finder.processIdentifier).image != nil)
        let unknown = try alert("&app=no.such.app")
        #expect(unknown.symbol == "bell.fill" && unknown.image == nil)
    }

    @Test func buttonOpensAWebPageOrTheApp() throws {
        func button(_ query: String) throws -> NotchAlert {
            try #require(AlertLink("gubox://alert?title=Hi" + query)).alert(sender: nil)
        }
        let page = try button("&button=View%20log&open=https%3A%2F%2Fci.example.com%2F42%3Fa%3D1")
        #expect(page.button == .init(title: "View log", action: .page(URL(string: "https://ci.example.com/42?a=1")!)))
        #expect(page.sticky && page.dismissible)
        // Nothing but web pages, and none that passes for another site.
        for open in ["file:///Applications", "shortcuts://run-shortcut?name=x", "javascript:1", "https://", "https://apple.com@bad.example", "x"] {
            let query = open.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
            #expect(try button("&button=Go&open=" + query).button == nil, "\(open)")
        }
        guard case .app(let url)? = try button("&button=Go&app=com.apple.finder").button?.action else { Issue.record("No app"); return }
        #expect(url.lastPathComponent == "Finder.app")
        // No button without a place to go, and no page without a button.
        #expect(try button("&button=Go").button == nil)
        #expect(try button("&open=https%3A%2F%2Fexample.com").button == nil)
    }

    @Test func onlyAFewEachMinute() {
        var limit = AlertLimit()
        let start = Date()
        var allowed = 0
        for second in 0..<30 where limit.allows(at: start.addingTimeInterval(Double(second))) { allowed += 1 }
        let later = limit.allows(at: start.addingTimeInterval(61))
        #expect(allowed == AlertLimit.perMinute && later)
    }
}
