import CryptoKit
import Foundation

@main
enum Release {
  static func main() throws {
    let args = CommandLine.arguments
    let dir = URL(fileURLWithPath: args[2], isDirectory: true)
    let file = dir.appending(path: "manifest.json")
    let zip = dir.appending(path: "EasyScreenshot.zip")
    let fields = try String(contentsOfFile: "VERSION", encoding: .utf8).split(
      whereSeparator: \.isWhitespace)
    let version = String(fields[0])
    let build = Int(fields[1])!
    if args[1] == "sign" {
      let path = FileManager.default.homeDirectoryForCurrentUser.appending(
        path: ".config/easyscreenshot/update-ed25519.key")
      let encoded = try String(contentsOf: path, encoding: .utf8).trimmingCharacters(
        in: .whitespacesAndNewlines)
      guard let seed = Data(base64Encoded: encoded) else { throw UpdateError.untrusted }
      let key = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
      let hash = try AppUpdate.sha256Hex(of: zip)
      let payload = AppUpdate.signedPayload(
        name: "EasyScreenshot", version: version, build: build, sha256: hash)
      let signature = try key.signature(for: payload).base64EncodedString()
      let data = try JSONSerialization.data(
        withJSONObject: [
          "name": "EasyScreenshot", "version": version, "build": build,
          "sha256": hash, "signature": signature,
        ], options: [.prettyPrinted, .sortedKeys])
      _ = try AppUpdate.parseManifest(data)
      try data.write(to: file, options: .atomic)
    }
    let manifest = try AppUpdate.parseManifest(Data(contentsOf: file))
    guard manifest.version == version, manifest.build == build else {
      throw UpdateError.badManifest
    }
    try AppUpdate.verifyArchive(zip, manifest: manifest)
    let stage = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: stage) }
    let app = try AppUpdate.unpackApp(from: zip, into: stage, manifest: manifest)
    print("Verified \(version) (\(build)) \(app.lastPathComponent)")
  }
}
