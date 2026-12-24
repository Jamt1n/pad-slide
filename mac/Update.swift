// Looks for a newer release, and puts it in the place of this copy when the user asks for it.
import Cocoa
import Security

final class Updater {
    enum State: Equatable { case none, found(Release), loading(Release) }
    struct Failure: Error { let why: String }
    private static let releases = URL(string: "https://github.com/Jamt1n/pad-slide/releases")!
    static let latest = releases.appendingPathComponent("latest")

    let version = Updater.version(of: Bundle.main.bundleURL)
    private(set) var state = State.none { didSet { changed() } }
    private let changed: () -> Void
    private let session = URLSession(configuration: .ephemeral, delegate: nil, delegateQueue: .main)   // keeps no cookies
    private var checked = -Double.infinity

    init(changed: @escaping () -> Void) { self.changed = changed }

    /// Call every hour. One answer a day is enough; without one, for example offline, the next hour asks again.
    func daily(_ now: Double) { if now - checked > 86000 { check { if $0 { self.checked = now } } } }

    /// `answered` is false if there was no usable answer.
    func check(_ done: @escaping (_ answered: Bool) -> Void) {
        var question = URLRequest(url: Self.latest); question.httpMethod = "HEAD"   // only where it leads; GitHub's API refuses more than 60 questions an hour from one network
        session.dataTask(with: question) { [self] _, reply, error in
            guard Self.ok(reply), let r = reply?.url.flatMap(Release.init) else { log("update check: no answer, \(error?.localizedDescription ?? "status \((reply as? HTTPURLResponse)?.statusCode ?? 0)")"); return done(false) }
            log("update check: this is \(version), the latest is \(r.version)")
            if case .loading = state {} else { state = Release.newer(r.version, than: version) ? .found(r) : .none }
            done(true)
        }.resume()
    }

    /// Without its own certificate, or in a folder the user cannot change, this copy cannot be replaced.
    var canInstall: Bool {
        var text: CFString?
        guard let rule = Self.rule, SecRequirementCopyString(rule, [], &text) == errSecSuccess, (text! as String).contains("certificate") else { return false }
        return FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
    }

    /// Downloads and checks the new version and puts it in place. The caller restarts.
    func install(_ done: @escaping (Failure?) -> Void) {
        guard case let .found(release) = state else { return }
        state = .loading(release); log("update: downloading \(release.version)")
        let end = { [self] (error: Error?) in
            let failure = error.map { ($0 as? Failure) ?? Failure(why: $0.localizedDescription) }
            log("update: \(failure?.why ?? "\(release.version) is in place")")
            if failure != nil { state = .found(release) }
            done(failure)
        }
        session.downloadTask(with: Self.releases.appendingPathComponent("download/v\(release.version)/PadSlide-\(release.version)-mac.dmg")) { file, reply, error in
            guard let file, Self.ok(reply) else { return end(error ?? Failure(why: "the download failed")) }
            do {
                let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: Bundle.main.bundleURL, create: true)
                let image = folder.appendingPathComponent("update.dmg")
                try FileManager.default.moveItem(at: file, to: image)      // the download disappears when this closure returns
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result { try Self.replace(with: image, in: folder, version: release.version) }
                    try? FileManager.default.removeItem(at: folder)
                    DispatchQueue.main.async { if case let .failure(e) = result { end(e) } else { end(nil) } }
                }
            } catch { end(error) }
        }.resume()
    }

    private static func replace(with image: URL, in folder: URL, version: String) throws {
        let here = Bundle.main.bundleURL, disk = folder.appendingPathComponent("disk"), new = folder.appendingPathComponent(here.lastPathComponent)
        try run("/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", disk.path, image.path)
        defer { try? run("/usr/bin/hdiutil", "detach", "-quiet", "-force", disk.path) }
        try FileManager.default.copyItem(at: disk.appendingPathComponent("PadSlide.app"), to: new)
        // The copy is checked, not the disk image, so nothing can change in between.
        guard signedLikeThis(new) else { throw Failure(why: "the new version is not signed like this one") }
        guard self.version(of: new) == version else { throw Failure(why: "the file holds another version") }
        _ = try FileManager.default.replaceItemAt(here, withItemAt: new)
    }

    /// Starts the copy that is now in place, once this one has gone. macOS refuses to open an app that has only just quit, so it tries again.
    static func restart() {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while kill -0 $0 2>/dev/null; do sleep 0.2; done; for i in 1 2 3 4 5; do /usr/bin/open \"$1\" && break; sleep 1; done", "\(getpid())", Bundle.main.bundlePath]
        try? p.run(); NSApp.terminate(nil)
    }

    // MARK: - Signature

    /// What macOS remembers this app by, permissions included.
    private static let rule: SecRequirement? = {
        var me: SecCode?, copy: SecStaticCode?, rule: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, SecCodeCopyStaticCode(me!, [], &copy) == errSecSuccess, SecCodeCopyDesignatedRequirement(copy!, [], &rule) == errSecSuccess else { return nil }
        return rule
    }()
    private static func signedLikeThis(_ app: URL) -> Bool {
        var code: SecStaticCode?
        guard let rule, SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess else { return false }
        return SecStaticCodeCheckValidity(code!, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), rule) == errSecSuccess
    }
    private static func version(of app: URL) -> String {
        (NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String) ?? "0"
    }

    private static func ok(_ r: URLResponse?) -> Bool { (r as? HTTPURLResponse)?.statusCode == 200 }
    private static func run(_ tool: String, _ arguments: String...) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Failure(why: "\(tool) \(arguments[0]) failed (\(p.terminationStatus))") }
    }
}
