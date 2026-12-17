import AuthenticationServices
import Security
import AVFoundation
import Flutter
import Speech
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CookModeAwake") {
      CookModeAwake.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "KitchenFeedback") {
      KitchenFeedback.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PersonalChatGPT") {
      PersonalChatGPT.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "KitchenVoice") {
      KitchenVoice.register(with: registrar)
    }
  }
}

private final class KitchenVoice: NSObject, FlutterPlugin {
  private let synthesizer = AVSpeechSynthesizer()
  private var engine: AVAudioEngine?
  private var audioRequest: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var recognizer: SFSpeechRecognizer?
  private var pending: FlutterResult?
  private var captureID: UUID?
  private var lastText = ""
  private var finishing = false
  private var tapInstalled = false
  private var audioSessionActive = false
  private var timeout: DispatchWorkItem?
  private var finalization: DispatchWorkItem?
  private var observers: [NSObjectProtocol] = []

  override init() {
    super.init()
    synthesizer.usesApplicationAudioSession = false
    for name in [UIApplication.didEnterBackgroundNotification, UIScene.didEnterBackgroundNotification] {
      observers.append(NotificationCenter.default.addObserver(
        forName: name, object: nil, queue: .main
      ) { [weak self] _ in
        self?.cancelCapture()
        self?.synthesizer.stopSpeaking(at: .immediate)
      })
    }
    observers.append(NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { [weak self] notification in
      if notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ==
          AVAudioSession.InterruptionType.began.rawValue {
        self?.cancelCapture()
      }
    })
  }

  deinit {
    observers.forEach(NotificationCenter.default.removeObserver)
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.dimych.what_to_eat/kitchen_voice", binaryMessenger: registrar.messenger()
    )
    let instance = KitchenVoice()
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.publish(instance)
  }

  func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    // Drop the reply before releasing the recorder: its messenger is detaching.
    pending = nil
    cancelCapture()
    synthesizer.stopSpeaking(at: .immediate)
    observers.forEach(NotificationCenter.default.removeObserver)
    observers.removeAll()
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "recognize":
      recognize(result)
    case "finish":
      finishCapture()
      result(nil)
    case "cancel":
      cancelCapture()
      result(nil)
    case "voices":
      let list = russianVoices()
      result([
        "selected": selectedVoice(in: list)?.identifier ?? "",
        "voices": list.map { ["id": $0.identifier, "name": $0.name, "quality": quality($0)] },
      ])
    case "previewVoice":
      guard let id = call.arguments as? String, let voice = russianVoices().first(where: { $0.identifier == id }) else {
        return result(failure("unavailable", "Этот голос больше не установлен."))
      }
      play("В этом рецепте сливки можно заменить сметаной. Добавьте её в конце, когда соус уже не кипит.", voice: voice, result: result)
    case "selectVoice":
      guard let id = call.arguments as? String, russianVoices().contains(where: { $0.identifier == id }) else {
        return result(failure("unavailable", "Этот голос больше не установлен."))
      }
      UserDefaults.standard.set(id, forKey: "kitchenRussianVoice")
      result(nil)
    case "speak":
      guard let string = call.arguments as? String else {
        return result(failure("invalidArgument", "Для озвучки нужен текст."))
      }
      guard let voice = selectedVoice(in: russianVoices()) else {
        return result(failure("unavailable", "На устройстве нет русского голоса."))
      }
      play(string, voice: voice, result: result)
    case "stopSpeaking":
      synthesizer.stopSpeaking(at: .immediate)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func quality(_ voice: AVSpeechSynthesisVoice) -> Int {
    if #available(iOS 16.0, *), voice.quality == .premium { return 2 }
    return voice.quality == .enhanced ? 1 : 0
  }

  private func russianVoices() -> [AVSpeechSynthesisVoice] {
    var voices = AVSpeechSynthesisVoice.speechVoices().filter {
      Locale(identifier: $0.language).languageCode == "ru"
    }
    if voices.isEmpty, let fallback = AVSpeechSynthesisVoice(language: "ru-RU") {
      voices = [fallback]
    }
    return voices.sorted {
      if quality($0) != quality($1) { return quality($0) > quality($1) }
      if $0.name != $1.name { return $0.name.localizedCompare($1.name) == .orderedAscending }
      return $0.identifier < $1.identifier
    }
  }

  private func selectedVoice(in voices: [AVSpeechSynthesisVoice]) -> AVSpeechSynthesisVoice? {
    let savedID = UserDefaults.standard.string(forKey: "kitchenRussianVoice")
    return voices.first(where: { $0.identifier == savedID }) ?? voices.first
  }

  private func play(_ raw: String, voice: AVSpeechSynthesisVoice, result: @escaping FlutterResult) {
    guard pending == nil else {
      return result(failure("busy", "Сначала завершите голосовой ввод."))
    }
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return result(nil) }
    synthesizer.stopSpeaking(at: .immediate)
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.97
    utterance.postUtteranceDelay = 0.06
    synthesizer.speak(utterance)
    result(nil)
  }

  private func recognize(_ result: @escaping FlutterResult) {
    guard pending == nil else {
      result(failure("busy", "Голосовой ввод уже запущен."))
      return
    }
    guard let speech = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU")),
          speech.supportsOnDeviceRecognition else {
      result(failure("unavailable", "На устройстве нет локального распознавания русского языка."))
      return
    }
    let id = UUID()
    captureID = id
    pending = result
    recognizer = speech
    lastText = ""
    synthesizer.stopSpeaking(at: .immediate)
    switch SFSpeechRecognizer.authorizationStatus() {
    case .notDetermined:
      SFSpeechRecognizer.requestAuthorization { [weak self] status in
        DispatchQueue.main.async { self?.checkSpeechPermission(status, id: id) }
      }
    case let status:
      checkSpeechPermission(status, id: id)
    }
  }

  private func checkSpeechPermission(_ status: SFSpeechRecognizerAuthorizationStatus, id: UUID) {
    guard captureID == id else { return }
    guard status == .authorized else {
      resolve(failure("denied", "Разрешите распознавание речи в настройках iPhone."))
      return
    }
    let permission: (Bool) -> Void = { [weak self] allowed in
      DispatchQueue.main.async {
        guard let self, self.captureID == id else { return }
        guard allowed else {
          self.resolve(self.failure("denied", "Разрешите доступ к микрофону в настройках iPhone."))
          return
        }
        self.startCapture(id: id)
      }
    }
    if #available(iOS 17.0, *) {
      AVAudioApplication.requestRecordPermission(completionHandler: permission)
    } else {
      AVAudioSession.sharedInstance().requestRecordPermission(permission)
    }
  }

  private func startCapture(id: UUID) {
    guard UIApplication.shared.applicationState != .background else {
      cancelCapture()
      return
    }
    guard let recognizer, recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
      resolve(failure("unavailable", "Локальное распознавание сейчас недоступно."))
      return
    }
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.record, mode: .measurement, options: [])
      try session.setActive(true)
      audioSessionActive = true
      let engine = AVAudioEngine()
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else {
        resolve(failure("unavailable", "Нет доступного микрофона."))
        return
      }
      let request = SFSpeechAudioBufferRecognitionRequest()
      request.requiresOnDeviceRecognition = true
      request.shouldReportPartialResults = true
      request.taskHint = .search
      self.engine = engine
      audioRequest = request
      task = recognizer.recognitionTask(with: request) { [weak self] recognition, error in
        DispatchQueue.main.async {
          guard let self, self.captureID == id else { return }
          if let recognition {
            let text = recognition.bestTranscription.formattedString
              .trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { self.lastText = text }
            if recognition.isFinal {
              self.resolveText()
              return
            }
          }
          if error != nil {
            if self.finishing || !self.lastText.isEmpty {
              self.resolveText()
            } else {
              self.resolve(self.failure("unavailable", "Локальное распознавание не запустилось."))
            }
          }
        }
      }
      input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
        request.append(buffer)
      }
      tapInstalled = true
      engine.prepare()
      try engine.start()
      let timeout = DispatchWorkItem { [weak self] in
        guard let self, self.captureID == id else { return }
        self.finishCapture()
      }
      self.timeout = timeout
      DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: timeout)
    } catch {
      resolve(failure("unavailable", "Не удалось запустить микрофон."))
    }
  }

  private func finishCapture() {
    guard let id = captureID, !finishing else { return }
    guard let request = audioRequest else {
      cancelCapture()
      return
    }
    finishing = true
    timeout?.cancel()
    stopMicrophone()
    request.endAudio()
    let finalization = DispatchWorkItem { [weak self] in
      guard let self, self.captureID == id else { return }
      self.resolveText()
    }
    self.finalization = finalization
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: finalization)
  }

  private func cancelCapture() {
    guard captureID != nil else { return }
    resolve(nil)
  }

  private func resolveText() {
    if lastText.isEmpty {
      resolve(failure("noSpeech", "Не удалось разобрать речь. Попробуйте ещё раз."))
    } else {
      resolve(lastText)
    }
  }

  private func stopMicrophone() {
    if let engine {
      engine.stop()
      if tapInstalled {
        engine.inputNode.removeTap(onBus: 0)
      }
      self.engine = nil
    }
    tapInstalled = false
    if audioSessionActive {
      audioSessionActive = false
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }

  private func resolve(_ value: Any?) {
    let reply = pending
    pending = nil
    captureID = nil
    timeout?.cancel()
    timeout = nil
    finalization?.cancel()
    finalization = nil
    stopMicrophone()
    if !finishing { audioRequest?.endAudio() }
    audioRequest = nil
    task?.cancel()
    task = nil
    recognizer = nil
    lastText = ""
    finishing = false
    reply?(value)
  }

  private func failure(_ code: String, _ message: String) -> FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }
}


final class PersonalChatGPT: NSObject, FlutterPlugin, ASWebAuthenticationPresentationContextProviding {
  private var browser: ASWebAuthenticationSession?
  private var generation = UUID()
  private var browserReply: FlutterResult?
  private let service = "com.dimych.whatToEat.personal.session"

  static func register(with registrar: FlutterPluginRegistrar) {
    let adapter = PersonalChatGPT()
    let channel = FlutterMethodChannel(name: "stasya/personal_chatgpt", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(adapter, channel: channel)
    registrar.publish(adapter)
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? UIWindow()
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "browser":
      guard let url = (call.arguments as? String).flatMap(URL.init(string:)),
            url.scheme == "https", url.host == "auth.openai.com", url.path == "/api/accounts/authorize",
            browser == nil else {
        return result(FlutterError(code: "browser", message: nil, details: nil))
      }
      let attempt = UUID()
      generation = attempt
      let session = ASWebAuthenticationSession(url: url, callbackURLScheme: nil) { [weak self] _, _ in
        DispatchQueue.main.async {
          guard self?.generation == attempt else { return }
          self?.browser = nil
          let reply = self?.browserReply
          self?.browserReply = nil
          reply?(false)
        }
      }
      session.presentationContextProvider = self
      browser = session
      browserReply = result
      if !session.start() {
        generation = UUID()
        browser = nil
        browserReply = nil
        result(FlutterError(code: "browser", message: nil, details: nil))
      }
    case "dismiss":
      generation = UUID()
      browser?.cancel()
      browser = nil
      let reply = browserReply
      browserReply = nil
      reply?(false)
      result(nil)
    case "read", "write":
      let key = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "profiles"] as [CFString: Any]
      if call.method == "read" {
        var query = key
        query[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return result(nil) }
        guard status == errSecSuccess, let data = item as? Data else {
          return result(FlutterError(code: "storage", message: nil, details: nil))
        }
        result(String(data: data, encoding: .utf8))
      } else {
        guard let value = call.arguments as? String else {
          return result(FlutterError(code: "storage", message: nil, details: nil))
        }
        let data = Data(value.utf8)
        let updated = SecItemUpdate(key as CFDictionary, [kSecValueData: data] as CFDictionary)
        var status = updated
        if updated == errSecItemNotFound {
          var insert = key
          insert[kSecValueData] = data
          insert[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
          status = SecItemAdd(insert as CFDictionary, nil)
        }
        if status == errSecSuccess { result(nil) } else {
          result(FlutterError(code: "storage", message: nil, details: nil))
        }
      }
    case "verify":
      guard let args = call.arguments as? [String: FlutterStandardTypedData],
            let publicKey = args["key"]?.data, let message = args["message"]?.data,
            let signature = args["signature"]?.data,
            let key = SecKeyCreateWithData(publicKey as CFData, [
              kSecAttrKeyType: kSecAttrKeyTypeRSA,
              kSecAttrKeyClass: kSecAttrKeyClassPublic
            ] as CFDictionary, nil) else { return result(false) }
      result(SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, signature as CFData, nil))
    default: result(FlutterMethodNotImplemented)
    }
  }
}

private final class KitchenFeedback: NSObject, FlutterPlugin, URLSessionTaskDelegate {
  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = KitchenFeedback()
    let channel = FlutterMethodChannel(name: "stasya/feedback", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.publish(instance)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "relay" else { return result(FlutterMethodNotImplemented) }
    guard let args = call.arguments as? [String: String],
          let raw = args["url"], let url = URL(string: raw),
          url.scheme == "https", url.host == "script.google.com",
          url.port == nil, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
          url.path.hasPrefix("/macros/s/"), url.path.hasSuffix("/exec"),
          let body = args["body"]?.data(using: .utf8), body.count < 15000 else {
      return result("failed")
    }
    var request = URLRequest(url: url, timeoutInterval: 30)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = body
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpShouldSetCookies = false
    configuration.urlCache = nil
    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    session.dataTask(with: request) { data, response, error in
      defer { session.finishTasksAndInvalidate() }
      var status = "network"
      if error == nil, let http = response as? HTTPURLResponse {
        status = "failed"
        if http.statusCode == 200, let data, data.count < 10000,
           let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
          if payload["ok"] as? Bool == true && payload["status"] as? String == "queued" {
            status = "queued"
          } else if let code = payload["code"] as? String,
                    ["invalid", "unauthorized", "unconfigured", "limit", "busy", "failed"].contains(code) {
            status = code
          }
        }
      }
      let final = status
      DispatchQueue.main.async { result(final) }
    }.resume()
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
    // Apps Script serves its JSON output via a one-off Google GET redirect.
    // Never forward the original request body or its access code.
    guard let url = request.url, url.scheme == "https",
          url.host == "script.googleusercontent.com" else {
      return completionHandler(nil)
    }
    var safe = URLRequest(url: url, timeoutInterval: 30)
    safe.httpMethod = "GET"
    completionHandler(safe)
  }
}

private final class CookModeAwake: NSObject, FlutterPlugin {
  private var previousIdleState: Bool?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "stasya/cook_mode", binaryMessenger: registrar.messenger())
    let plugin = CookModeAwake()
    registrar.addMethodCallDelegate(plugin, channel: channel)
    registrar.publish(plugin)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "setAwake", let enabled = call.arguments as? Bool else {
      return result(FlutterMethodNotImplemented)
    }
    if enabled {
      guard UIApplication.shared.applicationState == .active else { return result(nil) }
      if previousIdleState == nil { previousIdleState = UIApplication.shared.isIdleTimerDisabled }
      UIApplication.shared.isIdleTimerDisabled = true
    } else {
      restoreIdleState()
    }
    result(nil)
  }

  func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    restoreIdleState()
  }

  private func restoreIdleState() {
    if let previous = previousIdleState {
      UIApplication.shared.isIdleTimerDisabled = previous
      previousIdleState = nil
    }
  }
}
