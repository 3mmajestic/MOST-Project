import CryptoKit
import Flutter
import Security
import UIKit

// The native side of MOST on iPhone. The Dart side is the mobile app shared
// with Android (android/app/lib), so the channel keeps its name.
@main
@objc class AppDelegate: FlutterAppDelegate {
  private var channel: FlutterMethodChannel?
  private let worker = DispatchQueue(label: "pl.majestic.most.worker", qos: .userInitiated)
  private let network = DispatchQueue(label: "pl.majestic.most.udp", qos: .utility)
  private var background = UIBackgroundTaskIdentifier.invalid

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    keepReceivedFilesOutOfBackups()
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
      result(["brand": "Apple", "model": UIDevice.current.model])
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

  private func keepReceivedFilesOutOfBackups() {
    guard var documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    else { return }
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? documents.setResourceValues(values)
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
