import AppKit

enum Installation {
  static let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
  static let destination = applications.appendingPathComponent(
    "EasyScreenshot.app", isDirectory: true)

  static func shouldOffer(_ source: URL) -> Bool {
    guard source.pathExtension == "app" else { return false }
    let path = source.resolvingSymlinksInPath().standardizedFileURL.pathComponents
    let userApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Applications")
    return ![applications, userApps].contains {
      path.starts(with: $0.resolvingSymlinksInPath().standardizedFileURL.pathComponents)
    }
  }

  static func install(from source: URL, to target: URL, replacing: Bool, copyOnly: Bool) throws {
    let fm = FileManager.default
    var backup: NSURL?
    if replacing {
      guard (try target.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true,
        Bundle(url: target)?.bundleIdentifier == Bundle.main.bundleIdentifier
      else {
        throw CocoaError(.fileWriteFileExists)
      }
      try fm.trashItem(at: target, resultingItemURL: &backup)
    }
    do {
      if copyOnly {
        try fm.copyItem(at: source, to: target)
      } else {
        try fm.moveItem(at: source, to: target)
      }
    } catch {
      if let backup, !fm.fileExists(atPath: target.path) {
        try fm.moveItem(at: backup as URL, to: target)
      }
      throw error
    }
  }

  @MainActor static func offer() async -> Bool {
    let source = Bundle.main.bundleURL
    guard shouldOffer(source) else { return false }
    let fm = FileManager.default
    let replacing = fm.fileExists(atPath: destination.path)
    let copyOnly = !fm.isWritableFile(atPath: source.deletingLastPathComponent().path)
    let verb = copyOnly ? "Скопировать" : "Переместить"
    let prompt = NSAlert()
    prompt.messageText = "\(verb) EasyScreenshot в папку «Программы»?"
    prompt.informativeText =
      (replacing
        ? "В «Программах» уже есть EasyScreenshot. При замене прежняя копия отправится в Корзину. "
        : "") + "Приложение перезапустится из папки «Программы»."
    prompt.addButton(withTitle: replacing ? "Заменить и перезапустить" : verb)
    prompt.addButton(withTitle: "Не сейчас").keyEquivalent = "\u{1b}"
    NSApp.activate(ignoringOtherApps: true)
    guard prompt.runModal() == .alertFirstButtonReturn else { return false }
    if NSWorkspace.shared.runningApplications.contains(where: {
      $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        && $0.bundleURL?.standardizedFileURL.path == destination.path
    }) {
      warn(
        "Сначала закройте EasyScreenshot из папки «Программы». Текущая версия продолжит работу без переноса."
      )
      return false
    }
    do {
      try install(from: source, to: destination, replacing: replacing, copyOnly: copyOnly)
    } catch {
      warn("Не удалось установить EasyScreenshot в «Программы».\n" + error.localizedDescription)
      return false
    }
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    do {
      _ = try await NSWorkspace.shared.openApplication(at: destination, configuration: config)
    } catch {
      warn(
        "EasyScreenshot установлен. Откройте приложение из папки «Программы».\n"
          + error.localizedDescription)
    }
    return true
  }
}
