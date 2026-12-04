import AuthenticationServices
import Flutter
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate,
  ASWebAuthenticationPresentationContextProviding {
  private var authSession: ASWebAuthenticationSession?
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    configureCloudChannel("cloud", account: "pcloud", messenger: messenger)
    configureCloudChannel("dropbox", account: "dropbox", messenger: messenger)
  }

  private func configureCloudChannel(
    _ name: String, account: String, messenger: FlutterBinaryMessenger
  ) {
    let keychainItem: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "eu.gantdev.chordprosetlists",
      kSecAttrAccount as String: account
    ]
    let channel = FlutterMethodChannel(
      name: "eu.gantdev.chordprosetlists/\(name)",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "open":
        guard account == "dropbox",
          let address = call.arguments as? String, let url = URL(string: address),
          url.scheme == "https", url.host == "www.dropbox.com"
        else {
          result(FlutterError(code: "auth", message: "Invalid Dropbox sign-in URL.", details: nil))
          return
        }
        UIApplication.shared.open(url) { opened in
          result(opened ? nil : FlutterError(
            code: "auth", message: "Could not open Dropbox sign-in.", details: nil
          ))
        }
      case "authorize":
        guard self.authSession == nil,
          let address = call.arguments as? String, let url = URL(string: address)
        else {
          result(FlutterError(code: "auth", message: "Could not start sign-in.", details: nil))
          return
        }
        let session = ASWebAuthenticationSession(
          url: url, callbackURLScheme: "eu.gantdev.chordprosetlists"
        ) { [weak self] callback, _ in
          DispatchQueue.main.async {
            self?.authSession = nil
            if let callback {
              result(callback.absoluteString)
            } else {
              result(FlutterError(code: "cancelled", message: "Sign-in was cancelled.", details: nil))
            }
          }
        }
        session.presentationContextProvider = self
        self.authSession = session
        if !session.start() {
          self.authSession = nil
          result(FlutterError(code: "auth", message: "Could not start sign-in.", details: nil))
        }
      case "save":
        guard let value = call.arguments as? String else {
          result(FlutterError(code: "storage", message: "Missing cloud credentials.", details: nil))
          return
        }
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(keychainItem as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
          var item = keychainItem.merging(attributes) { _, value in value }
          item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
          status = SecItemAdd(item as CFDictionary, nil)
        }
        self.completeStorage(status, result: result)
      case "read":
        var query = keychainItem
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data {
          result(String(data: data, encoding: .utf8))
        } else {
          self.completeStorage(status, result: result)
        }
      case "disconnect":
        self.completeStorage(SecItemDelete(keychainItem as CFDictionary), result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first(where: { $0.isKeyWindow }) ?? ASPresentationAnchor()
  }

  private func completeStorage(_ status: OSStatus, result: FlutterResult) {
    if status == errSecSuccess || status == errSecItemNotFound {
      result(nil)
    } else {
      result(FlutterError(code: "storage", message: "Could not access cloud credentials.", details: nil))
    }
  }
}
