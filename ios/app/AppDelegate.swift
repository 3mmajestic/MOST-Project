import CryptoKit
import Flutter
import Network
import PhotosUI
import Security
import UIKit
import UniformTypeIdentifiers

// The native side of Flit on iPhone. The Dart side is the mobile app shared
// with Android (android/app/lib), so the channel keeps its name.
@main
@objc class AppDelegate: FlutterAppDelegate, PHPickerViewControllerDelegate, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate
{
  private var channel: FlutterMethodChannel?
  private let worker = DispatchQueue(label: "pl.majestic.most.worker", qos: .userInitiated)
  private let network = DispatchQueue(label: "pl.majestic.most.udp", qos: .utility)
  private var background = UIBackgroundTaskIdentifier.invalid
  private let files = DispatchQueue(label: "pl.majestic.most.files", qos: .userInitiated)
  // The answer that an open picker owes, and whether its files are being copied.
  private var picked: FlutterResult?
  private var copying = false
  private var pickNumber = 0
  // Files from "Open in Flit" that the app has not taken yet.
  private var opened: [[String: Any]] = []
  private var probe: NWConnection?
  private var probed: FlutterResult?

  private static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
  // Copies made for sending.
  private static let outgoing = FileManager.default.temporaryDirectory
    .appendingPathComponent("outgoing", isDirectory: true)

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    prepareFolders()
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "pl.majestic.most/android", binaryMessenger: controller.binaryMessenger)
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else { return result(FlutterMethodNotImplemented) }
        self.handle(call, result)
      }
      self.channel = channel
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "hardwareModel":
      result(["brand": "", "model": Self.machine])
    case "pickFiles":
      pick(photos: args["photos"] as? Bool ?? false, result)
    case "dropCopies":
      let paths = args["paths"] as? [String] ?? []
      files.async {
        paths.forEach { Self.dropCopy($0) }
        DispatchQueue.main.async { result(nil) }
      }
    case "sharedItems":
      result(opened)
      opened = []
    case "shareFiles":
      share(args["paths"] as? [String] ?? [], result)
    case "localNetworkDenied":
      askLocalNetwork(args["host"] as? String ?? "", result)
    case "openSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      result(nil)
    case "freeSpace":
      let url = URL(fileURLWithPath: args["path"] as? String ?? NSTemporaryDirectory())
      let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      result(values?.volumeAvailableCapacityForImportantUsage)
    case "startTransferService":
      // The screen stays on during a session: iOS stops apps in the background.
      let busy = args["busy"] as? Bool ?? false
      let connected = args["connected"] as? Bool ?? false
      UIApplication.shared.isIdleTimerDisabled = busy || connected
      result(nil)
    case "stopTransferService":
      UIApplication.shared.isIdleTimerDisabled = false
      result(nil)
    case "udpSend":
      guard let data = (args["data"] as? FlutterStandardTypedData)?.data,
        let hosts = args["hosts"] as? [String], let port = args["port"] as? Int,
        data.count <= 1024, hosts.count <= 2048, let udpPort = UInt16(exactly: port)
      else { return result(FlutterError(code: "UDP", message: nil, details: nil)) }
      network.async {
        let sent = Self.udpSend(data, hosts, udpPort)
        DispatchQueue.main.async { result(sent) }
      }
    case "sha256File":
      guard let path = args["path"] as? String else {
        return result(FlutterError(code: "HASH", message: nil, details: nil))
      }
      let id = args["id"] as? Int ?? 0
      worker.async { [weak self] in
        let digest = self?.sha256(path, id)
        DispatchQueue.main.async {
          if let digest = digest {
            result(digest)
          } else {
            result(FlutterError(code: "HASH", message: nil, details: nil))
          }
        }
      }
    case "vaultSeal", "vaultOpen":
      guard let data = (args["data"] as? FlutterStandardTypedData)?.data else {
        return result(FlutterError(code: "VAULT_UNAVAILABLE", message: nil, details: nil))
      }
      let seal = call.method == "vaultSeal"
      worker.async {
        let answer: Any?
        do {
          let out = seal ? try Vault.seal(data) : try Vault.open(data)
          answer = out.map { FlutterStandardTypedData(bytes: $0) }
        } catch {
          answer = FlutterError(code: "VAULT_FAILED", message: "\(error)", details: nil)
        }
        DispatchQueue.main.async { result(answer) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // A session gets the short time that iOS gives a leaving app, so a glance
  // at another app does not end it.
  override func applicationDidEnterBackground(_ application: UIApplication) {
    super.applicationDidEnterBackground(application)
    guard background == .invalid else { return }
    background = application.beginBackgroundTask(withName: "MOST") { [weak self] in self?.endBackground() }
  }

  override func applicationWillEnterForeground(_ application: UIApplication) {
    super.applicationWillEnterForeground(application)
    endBackground()
  }

  private func endBackground() {
    guard background != .invalid else { return }
    UIApplication.shared.endBackgroundTask(background)
    background = .invalid
  }

  // Received files and unfinished parts stay out of backups. Copies made for
  // sending are needed only while Flit runs, so the old ones go now.
  private func prepareFolders() {
    let manager = FileManager.default
    files.async { try? manager.removeItem(at: Self.outgoing) }
    let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    for var folder in [Self.documents, support.appendingPathComponent("Parts", isDirectory: true)] {
      try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
      try? folder.setResourceValues(values)
    }
  }

  // "iPhone15,4"; the app knows the names (ios_support.dart).
  private static var machine: String {
    if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
    var system = utsname()
    uname(&system)
    let size = MemoryLayout.size(ofValue: system.machine)
    return withUnsafePointer(to: &system.machine) { pointer in
      pointer.withMemoryRebound(to: CChar.self, capacity: size) { String(cString: $0) }
    }
  }

  private var topController: UIViewController? {
    var top = window?.rootViewController
    while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
    return top
  }

  // Opens a system window over [top] and says whether it is there. iOS refuses
  // silently while another window is still closing. Only the completion is
  // sure: right after present() a window that opens may look like a refused one.
  private func show(_ next: UIViewController, over top: UIViewController, _ answer: @escaping (Bool) -> Void) {
    var waiting = true
    let once: (Bool) -> Void = { shown in
      guard waiting else { return }
      waiting = false
      answer(shown)
    }
    top.present(next, animated: true) { once(true) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { once(next.viewIfLoaded?.window != nil) }
  }

  // The system pickers need no permission: Flit gets only what was chosen.
  private func pick(photos: Bool, _ result: @escaping FlutterResult) {
    guard picked == nil, let top = topController else {
      return result(FlutterError(code: "PICKER_BUSY", message: nil, details: nil))
    }
    let picker: UIViewController
    if photos {
      var options = PHPickerConfiguration()
      options.filter = .any(of: [.images, .videos])
      options.selectionLimit = 0
      options.selection = .ordered
      // HEIC stays HEIC.
      options.preferredAssetRepresentationMode = .current
      let controller = PHPickerViewController(configuration: options)
      controller.delegate = self
      picker = controller
    } else {
      let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
      controller.allowsMultipleSelection = true
      controller.delegate = self
      picker = controller
    }
    picked = result
    copying = false
    pickNumber += 1
    let number = pickNumber
    picker.presentationController?.delegate = self
    show(picker, over: top) { [weak self] shown in
      if !shown { self?.giveUp(number) }
    }
  }

  // That picker closed without a choice, or never opened.
  private func giveUp(_ number: Int) {
    if number == pickNumber && !copying { finishPick(nil) }
  }

  private func finishPick(_ rows: [[String: Any]]?) {
    let answer = picked
    picked = nil
    copying = false
    if let answer = answer {
      answer(rows)
    } else if let rows = rows, !rows.isEmpty {
      // Chosen after the app was told that nothing was: the files wait on the
      // start screen, like those from "Open in Flit".
      opened += rows
      channel?.invokeMethod("shared", arguments: nil)
    }
  }

  // Closed with a swipe; the pickers do not always say so. A choice that is
  // reported a moment later still counts.
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    let number = pickNumber
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.giveUp(number) }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finishPick(nil) }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    copying = true
    files.async {
      // iOS made these copies for Flit, so moving them is enough.
      let rows = urls.map { Self.keepCopy($0, name: $0.lastPathComponent, move: true) }
      DispatchQueue.main.async { [weak self] in self?.finishPick(rows) }
    }
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard !results.isEmpty else { return finishPick(nil) }
    copying = true
    copyPhotos(results.map { $0.itemProvider }, [])
  }

  // One after another: a long video may first come down from iCloud.
  private func copyPhotos(_ rest: [NSItemProvider], _ rows: [[String: Any]]) {
    guard let provider = rest.first else { return finishPick(rows) }
    let later = Array(rest.dropFirst())
    let missing: [String: Any] = [:]
    guard let kind = provider.registeredTypeIdentifiers.first(where: { id in
      guard let type = UTType(id) else { return false }
      return type.conforms(to: .image) || type.conforms(to: .movie)
    }) else { return copyPhotos(later, rows + [missing]) }
    provider.loadFileRepresentation(forTypeIdentifier: kind) { [weak self] url, _ in
      guard let self = self else { return }
      var row = missing
      // The file is there only until this block returns.
      if let url = url {
        let ending = url.pathExtension
        let base = provider.suggestedName ?? url.lastPathComponent
        let whole = ending.isEmpty || base.lowercased().hasSuffix("." + ending.lowercased())
        row = self.files.sync { Self.keepCopy(url, name: whole ? base : base + "." + ending) }
      }
      let next = rows + [row]
      DispatchQueue.main.async { self.copyPhotos(later, next) }
    }
  }

  // A private copy for sending: the original may be readable only now. On
  // the same volume iOS clones it, without time or space. Empty: no file.
  private static func keepCopy(_ url: URL, name: String, move: Bool = false) -> [String: Any] {
    let manager = FileManager.default
    let folder = outgoing.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let target = folder.appendingPathComponent(cleanName(name), isDirectory: false)
    do {
      guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { return [:] }
      try manager.createDirectory(at: folder, withIntermediateDirectories: true)
      if move { try manager.moveItem(at: url, to: target) } else { try manager.copyItem(at: url, to: target) }
      guard let size = try target.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
        throw CocoaError(.fileReadUnknown)
      }
      return ["path": target.path, "name": target.lastPathComponent, "size": size]
    } catch {
      try? manager.removeItem(at: folder)
      return [:]
    }
  }

  // The rules of MainActivity.cleanName: control characters and <>:"/\|?*
  // become _, and at most 160 UTF-16 units stay. The ending is kept.
  private static func cleanName(_ name: String) -> String {
    let forbidden = CharacterSet(charactersIn: "<>:\"/\\|?*")
    let scalars = name.precomposedStringWithCanonicalMapping.unicodeScalars.map { scalar -> Unicode.Scalar in
      scalar.value < 32 || forbidden.contains(scalar) ? "_" : scalar
    }
    var clean = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
    while clean.hasSuffix(".") || clean.hasSuffix(" ") { clean.removeLast() }
    if clean.utf16.count > 160 {
      let ending = (clean as NSString).pathExtension
      let tail = ending.isEmpty || ending.utf16.count > 20 ? "" : "." + ending
      var base = String(clean.dropLast(tail.count))
      while base.utf16.count > 160 - tail.utf16.count || base.hasSuffix(".") || base.hasSuffix(" ") {
        base.removeLast()
      }
      clean = base + tail
    }
    return clean.isEmpty ? "Flit" : clean
  }

  // Deletes only Flit's own copies: tmp/outgoing/<folder>/<file>.
  private static func dropCopy(_ path: String) {
    let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    let folder = file.deletingLastPathComponent()
    guard folder.deletingLastPathComponent().path == outgoing.resolvingSymlinksInPath().path else { return }
    try? FileManager.default.removeItem(at: file)
    rmdir(folder.path)
  }

  // "Open in Flit" in Files or another app: the file waits on the start screen.
  override func application(
    _ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    guard url.isFileURL else { return super.application(app, open: url, options: options) }
    files.async { [weak self] in
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      var row: [String: Any] = [:]
      // Waits for a file that still comes from iCloud.
      NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: nil) { ready in
        row = Self.keepCopy(ready, name: url.lastPathComponent)
      }
      // iOS puts some files into Documents/Inbox first; not needed once there
      // is a copy. Without one the file stays, and Files shows it.
      let inbox = Self.documents.appendingPathComponent("Inbox", isDirectory: true).resolvingSymlinksInPath().path
      if !row.isEmpty && url.deletingLastPathComponent().resolvingSymlinksInPath().path == inbox {
        try? FileManager.default.removeItem(at: url)
      }
      let answer = row
      DispatchQueue.main.async {
        self?.opened.append(answer)
        self?.channel?.invokeMethod("shared", arguments: nil)
      }
    }
    return true
  }

  // Received files go to Photos, AirDrop or other apps through the system
  // menu. Only files from the Flit folder.
  private func share(_ paths: [String], _ result: @escaping FlutterResult) {
    let root = Self.documents.resolvingSymlinksInPath().path + "/"
    let urls = paths.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() }
      .filter { $0.path.hasPrefix(root) && FileManager.default.isReadableFile(atPath: $0.path) }
    guard !urls.isEmpty, let top = topController else { return result(false) }
    let menu = UIActivityViewController(activityItems: urls, applicationActivities: nil)
    // An iPad shows it as a bubble, which needs a place to point at.
    menu.popoverPresentationController?.sourceView = top.view
    menu.popoverPresentationController?.sourceRect = CGRect(
      x: top.view.bounds.midX, y: top.view.bounds.maxY, width: 0, height: 0)
    show(menu, over: top) { result($0) }
  }

  // iOS does not tell apps whether they may use the local network. A
  // connection that has to wait knows the reason (Apple TN3179). Port 9:
  // nobody listens there, so no other Flit is disturbed.
  private func askLocalNetwork(_ host: String, _ result: @escaping FlutterResult) {
    guard probe == nil, let address = IPv4Address(host) else { return result(false) }
    let connection = NWConnection(host: .ipv4(address), port: 9, using: .tcp)
    probe = connection
    probed = result
    connection.stateUpdateHandler = { [weak self] state in
      guard let self = self, self.probe === connection else { return }
      switch state {
      case .waiting: self.finishProbe(connection.currentPath?.unsatisfiedReason == .localNetworkDenied)
      case .ready, .failed, .cancelled: self.finishProbe(false)
      default: break
      }
    }
    connection.start(queue: .main)
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
      if self?.probe === connection { self?.finishProbe(false) }
    }
  }

  private func finishProbe(_ denied: Bool) {
    guard let connection = probe else { return }
    probe = nil
    connection.stateUpdateHandler = nil
    connection.cancel()
    probed?(denied)
    probed = nil
  }

  // One packet to each host, directly. Hosts that are away give errors from
  // the kernel, which a Dart socket would answer by closing itself.
  private static func udpSend(_ data: Data, _ hosts: [String], _ port: UInt16) -> Int {
    let fd = socket(AF_INET, SOCK_DGRAM, 0)
    guard fd >= 0 else { return 0 }
    defer { close(fd) }
    _ = fcntl(fd, F_SETFL, O_NONBLOCK)
    var sent = 0
    for host in hosts {
      var address = sockaddr_in()
      address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      address.sin_family = sa_family_t(AF_INET)
      address.sin_port = port.bigEndian
      guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { continue }
      let count = data.withUnsafeBytes { bytes in
        withUnsafePointer(to: &address) { pointer in
          pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
          }
        }
      }
      if count == data.count { sent += 1 }
      if hosts.count > 8 { usleep(400) }
    }
    return sent
  }

  private func sha256(_ path: String, _ id: Int) -> String? {
    guard let file = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? file.close() }
    var hash = SHA256()
    var done = 0
    var shown = 0
    var failed = false
    var more = true
    while more {
      autoreleasepool {
        do {
          guard let part = try file.read(upToCount: 1 << 20), !part.isEmpty else {
            more = false
            return
          }
          hash.update(data: part)
          done += part.count
        } catch {
          failed = true
          more = false
        }
      }
      if done - shown >= 16 << 20 {
        shown = done
        let progress = done
        DispatchQueue.main.async { [weak self] in
          self?.channel?.invokeMethod("hashProgress", arguments: ["id": id, "done": progress])
        }
      }
    }
    return failed ? nil : Data(hash.finalize()).base64EncodedString()
  }
}

// The identity key, sealed with AES-256-GCM. The wrapping key is in the
// Keychain, only on this device: it is not in backups and does not move to a
// new phone. nil from open: this phone can never open the box. A thrown
// error: not now, and the app must keep the box.
enum Vault {
  struct KeychainError: Error { let status: OSStatus }
  private static let service = "pl.majestic.most"
  private static let account = "most_identity_wrap"
  private static let aad = Data("MOST-identity-v1".utf8)

  private static func key(create: Bool) throws -> SymmetricKey? {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    var read = query
    read[kSecReturnData as String] = true
    var item: CFTypeRef?
    let status = SecItemCopyMatching(read as CFDictionary, &item)
    if status == errSecSuccess, let data = item as? Data, data.count == 32 {
      return SymmetricKey(data: data)
    }
    guard status == errSecItemNotFound else { throw KeychainError(status: status) }
    guard create else { return nil }
    let fresh = SymmetricKey(size: .bits256)
    query[kSecValueData as String] = fresh.withUnsafeBytes { Data($0) }
    query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let added = SecItemAdd(query as CFDictionary, nil)
    guard added == errSecSuccess else { throw KeychainError(status: added) }
    return fresh
  }

  static func seal(_ data: Data) throws -> Data? {
    guard let key = try key(create: true) else { return nil }
    return try AES.GCM.seal(data, using: key, authenticating: aad).combined
  }

  static func open(_ box: Data) throws -> Data? {
    guard let key = try key(create: false) else { return nil }
    guard let sealed = try? AES.GCM.SealedBox(combined: box) else { return nil }
    return try? AES.GCM.open(sealed, using: key, authenticating: aad)
  }
}
