import AppKit
import CryptoKit
import SwiftUI

struct ReleaseManifest: Equatable, Decodable {
  var name: String
  var version: String
  var build: Int
  var sha256 = ""
  var signature = ""
}

enum UpdateError: LocalizedError, Equatable {
  case badManifest
  case network
  case unpack
  case notApp
  case notWritable
  case untrusted

  var errorDescription: String? {
    switch self {
    case .badManifest: return "Не удалось прочитать сведения о новой версии."
    case .network: return "Не удалось связаться с сервером обновлений."
    case .unpack: return "Не удалось распаковать скачанный архив."
    case .notApp: return "Установка доступна только из собранного приложения EasyScreenshot."
    case .notWritable:
      return
        "Нет прав заменить текущую копию EasyScreenshot. Переместите приложение в доступную для записи папку."
    case .untrusted: return "Не удалось подтвердить подлинность обновления."
    }
  }
}

enum AppUpdate {
  static let bundleID = "local.shoot.swift"
  static let manifestURL = URL(string: "https://flyshark.ru/easyscreenshot/dist/manifest.json")!
  static let archiveURL = URL(string: "https://flyshark.ru/easyscreenshot/dist/EasyScreenshot.zip")!
  static let changelogURL = URL(string: "https://flyshark.ru/easyscreenshot/changelog.html")!

  static func signedPayload(name: String, version: String, build: Int, sha256: String) -> Data {
    Data(
      [
        "easyscreenshot-update-v1",
        "name=\(name)",
        "version=\(version)",
        "build=\(build)",
        "sha256=\(sha256)",
        "",
      ].joined(separator: "\n").utf8)
  }

  static func sha256Hex(of url: URL) throws -> String {
    let digest = SHA256.hash(data: try Data(contentsOf: url))
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  static func parseManifest(
    _ data: Data, publicKeyBase64: String = UpdateKey.publicKeyBase64
  ) throws -> ReleaseManifest {
    let decoded: ManifestFields
    do {
      decoded = try JSONDecoder().decode(ManifestFields.self, from: data)
    } catch {
      throw UpdateError.badManifest
    }
    guard let sha256 = decoded.sha256, let signature = decoded.signature, !sha256.isEmpty,
      !signature.isEmpty, isSHA256(sha256)
    else { throw UpdateError.untrusted }
    try verifySignature(
      name: decoded.name, version: decoded.version, build: decoded.build, sha256: sha256,
      signature: signature, publicKeyBase64: publicKeyBase64)
    guard decoded.name == "EasyScreenshot", isVersion(decoded.version), decoded.build >= 0 else {
      throw UpdateError.badManifest
    }
    return ReleaseManifest(
      name: decoded.name, version: decoded.version, build: decoded.build, sha256: sha256,
      signature: signature)
  }

  static func verifyArchive(_ zip: URL, manifest: ReleaseManifest) throws {
    guard try sha256Hex(of: zip) == manifest.sha256 else { throw UpdateError.untrusted }
  }

  static func isNewer(_ remote: ReleaseManifest, than version: String, build: Int) -> Bool {
    let order = compare(remote.version, version)
    if order != .orderedSame { return order == .orderedDescending }
    return remote.build > build
  }

  static func fetchManifest() async throws -> ReleaseManifest {
    let data = try await download(manifestURL, timeout: 20)
    return try parseManifest(data)
  }

  static func downloadArchive() async throws -> URL {
    let request = URLRequest(
      url: archiveURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
    let (temp, response) = try await URLSession.shared.download(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.network }
    let dest = FileManager.default.temporaryDirectory.appending(
      path: "EasyScreenshot-\(UUID().uuidString).zip")
    if FileManager.default.fileExists(atPath: dest.path) {
      try FileManager.default.removeItem(at: dest)
    }
    try FileManager.default.moveItem(at: temp, to: dest)
    return dest
  }

  static func unpackApp(from zip: URL, into directory: URL, manifest: ReleaseManifest) throws -> URL
  {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try run("/usr/bin/ditto", ["-x", "-k", zip.path, directory.path])
    let app = directory.appending(path: "EasyScreenshot/EasyScreenshot.app")
    guard let bundle = Bundle(url: app), bundle.bundleIdentifier == bundleID,
      bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        == manifest.version,
      bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String == String(manifest.build)
    else { throw UpdateError.unpack }
    try run("/usr/bin/codesign", ["--verify", "--strict", "--all-architectures", app.path])
    return app
  }

  static func installedAppURL() -> URL? {
    let url = Bundle.main.bundleURL
    guard url.pathExtension == "app", Bundle.main.bundleIdentifier == bundleID else { return nil }
    return url
  }

  static func replaceAndRelaunch(current: URL, with replacement: URL, stage: URL) throws {
    let parent = current.deletingLastPathComponent()
    guard FileManager.default.isWritableFile(atPath: parent.path) else {
      throw UpdateError.notWritable
    }
    let helper = FileManager.default.temporaryDirectory.appending(
      path: "easyscreenshot-update-\(UUID().uuidString).sh")
    let script = """
      #!/bin/bash
      set -eu
      PID="$1"
      DEST="$2"
      SRC="$3"
      STAGE="$4"
      for _ in $(seq 1 80); do
        if ! kill -0 "$PID" 2>/dev/null; then break; fi
        sleep 0.1
      done
      if kill -0 "$PID" 2>/dev/null; then exit 1; fi
      WORK=$(mktemp -d "$(dirname "$DEST")/.easyscreenshot.XXXXXXXX")
      trap 'rm -rf "$STAGE"; rm -f "$0"' EXIT
      /usr/bin/ditto "$SRC" "$WORK/new.app"
      mv "$DEST" "$WORK/old.app"
      if mv "$WORK/new.app" "$DEST" && /usr/bin/open "$DEST"; then
        rm -rf "$WORK"
      else
        if [ -e "$DEST" ]; then mv "$DEST" "$WORK/failed.app"; fi
        mv "$WORK/old.app" "$DEST"
        /usr/bin/open "$DEST"
      fi
      """
    try script.write(to: helper, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o755], ofItemAtPath: helper.path)
    let process = Process()
    process.executableURL = helper
    process.arguments = [
      String(ProcessInfo.processInfo.processIdentifier), current.path, replacement.path, stage.path,
    ]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
  }

  private static func download(_ url: URL, timeout: TimeInterval) async throws -> Data {
    let request = URLRequest(
      url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.network }
    return data
  }

  private struct ManifestFields: Decodable {
    var name: String
    var version: String
    var build: Int
    var sha256: String?
    var signature: String?
  }

  private static func isVersion(_ value: String) -> Bool {
    value.range(of: #"^[0-9]+\.[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil
  }

  private static func isSHA256(_ value: String) -> Bool {
    value.range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil
  }

  private static func verifySignature(
    name: String, version: String, build: Int, sha256: String, signature: String,
    publicKeyBase64: String
  ) throws {
    guard let keyData = Data(base64Encoded: publicKeyBase64),
      let signatureData = Data(base64Encoded: signature),
      let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
      publicKey.isValidSignature(
        signatureData,
        for: signedPayload(name: name, version: version, build: build, sha256: sha256))
    else { throw UpdateError.untrusted }
  }

  private static func compare(_ left: String, _ right: String) -> ComparisonResult {
    let a = left.split(separator: ".").compactMap { Int($0) }
    let b = right.split(separator: ".").compactMap { Int($0) }
    let count = max(a.count, b.count)
    for i in 0..<count {
      let l = i < a.count ? a[i] : 0
      let r = i < b.count ? b[i] : 0
      if l != r { return l > r ? .orderedDescending : .orderedAscending }
    }
    return .orderedSame
  }

  private static func run(_ tool: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw UpdateError.unpack }
  }
}

struct UpdateSettings: View {
  @State private var checking = false
  @State private var installing = false
  @State private var remote: ReleaseManifest?
  @State private var message = ""
  @State private var failed = false

  private var busy: Bool { checking || installing }
  private var local: (version: String, build: Int)? {
    guard
      let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
        as? String,
      let buildText = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
      let build = Int(buildText)
    else { return nil }
    return (version, build)
  }
  private var updateAvailable: Bool {
    guard let remote, let local else { return false }
    return AppUpdate.isNewer(remote, than: local.version, build: local.build)
  }

  var body: some View {
    Form {
      Section {
        LabeledContent(
          "Установлено", value: local.map { "Версия \($0.version) (\($0.build))" } ?? "—")
        Button("Проверить обновления") { check() }.disabled(busy)
        if checking { ProgressView("Проверка…") }
        if installing { ProgressView("Скачивание и установка…") }
        if !message.isEmpty {
          Text(message).foregroundStyle(failed ? Color.red : Color.secondary)
        }
        if updateAvailable, let remote {
          Text("Доступна версия \(remote.version) (\(remote.build))")
          Button("Скачать и установить") { install() }.disabled(busy)
        }
        Link("Что нового", destination: AppUpdate.changelogURL)
      }
    }.formStyle(.grouped)
  }
  private func check() {
    checking = true
    failed = false
    message = ""
    remote = nil
    Task {
      do {
        let manifest = try await AppUpdate.fetchManifest()
        await MainActor.run {
          remote = manifest
          if local == nil {
            message = "Не удалось определить текущую версию приложения."
            failed = true
          } else if let local, AppUpdate.isNewer(manifest, than: local.version, build: local.build)
          {
            message = "Найдена более новая версия."
          } else {
            message = "Установлена последняя версия."
          }
          checking = false
        }
      } catch {
        await MainActor.run {
          failed = true
          message = error.localizedDescription
          checking = false
        }
      }
    }
  }

  private func install() {
    guard let manifest = remote, updateAvailable, let current = AppUpdate.installedAppURL() else {
      failed = true
      message = UpdateError.notApp.localizedDescription
      return
    }
    installing = true
    failed = false
    message = ""
    Task {
      do {
        let zip = try await AppUpdate.downloadArchive()
        defer { try? FileManager.default.removeItem(at: zip) }
        try AppUpdate.verifyArchive(zip, manifest: manifest)
        let stage = FileManager.default.temporaryDirectory.appending(
          path: "easyscreenshot-update-\(UUID().uuidString)")
        var handedOff = false
        defer { if !handedOff { try? FileManager.default.removeItem(at: stage) } }
        let unpacked = try AppUpdate.unpackApp(from: zip, into: stage, manifest: manifest)
        try AppUpdate.replaceAndRelaunch(current: current, with: unpacked, stage: stage)
        handedOff = true
        await MainActor.run { NSApp.terminate(nil) }
      } catch {
        await MainActor.run {
          failed = true
          message = error.localizedDescription
          installing = false
        }
      }
    }
  }
}
