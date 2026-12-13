import Flutter
import UIKit
import WebKit

final class CareDocumentPreviewCoordinator {
  static let channelName = "com.petcare.qihu/documentPreview"

  private let channel: FlutterMethodChannel
  private weak var activePage: CareDocumentPreviewViewController?

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "open":
      guard let url = validWebURL(arguments["url"]),
            let requestId = nonempty(arguments["requestId"]) else {
        result(FlutterError(code: "invalid_document", message: "页面地址无效", details: nil))
        return
      }
      open(
        url: url,
        title: nonempty(arguments["title"]) ?? "详情",
        requestId: requestId,
        result: result
      )
    case "navigate":
      guard let url = validWebURL(arguments["url"]) else {
        result(FlutterError(code: "invalid_document", message: "页面地址无效", details: nil))
        return
      }
      if let activePage {
        activePage.load(url: url, title: nonempty(arguments["title"]) ?? "详情")
      } else {
        result(false)
        return
      }
      result(true)
    case "close":
      activePage?.requestClose()
      result(nil)
    case "openSystem":
      guard let url = validSystemURL(arguments["url"]) else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func open(
    url: URL,
    title: String,
    requestId: String,
    result: @escaping FlutterResult
  ) {
    if let activePage {
      activePage.load(url: url, title: title)
      result(true)
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self else {
        result(false)
        return
      }
      guard let presenter = self.visibleController() else {
        result(FlutterError(code: "no_presenter", message: "暂时无法显示页面", details: nil))
        return
      }
      let page = CareDocumentPreviewViewController(
        url: url,
        title: title,
        requestId: requestId,
        onMessage: { [weak self] payload in
          self?.channel.invokeMethod(
            "documentMessage",
            arguments: ["requestId": requestId, "payload": payload]
          )
        },
        onClose: { [weak self] in
          self?.activePage = nil
          self?.channel.invokeMethod(
            "documentClosed",
            arguments: ["requestId": requestId]
          )
        }
      )
      page.modalPresentationStyle = .fullScreen
      self.activePage = page
      presenter.present(page, animated: true) {
        result(true)
      }
    }
  }

  private func visibleController() -> UIViewController? {
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first { $0.isKeyWindow }
    var controller = window?.rootViewController
    while let presented = controller?.presentedViewController,
          !presented.isBeingDismissed {
      controller = presented
    }
    if let navigation = controller as? UINavigationController {
      return navigation.visibleViewController
    }
    if let tab = controller as? UITabBarController {
      return tab.selectedViewController
    }
    return controller
  }

  private func validWebURL(_ value: Any?) -> URL? {
    guard let url = validSystemURL(value),
          ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
          url.host?.isEmpty == false else {
      return nil
    }
    return url
  }

  private func validSystemURL(_ value: Any?) -> URL? {
    guard let text = nonempty(value),
          let url = URL(string: text),
          url.scheme?.isEmpty == false else {
      return nil
    }
    return url
  }

  private func nonempty(_ value: Any?) -> String? {
    guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
          !text.isEmpty else {
      return nil
    }
    return text
  }
}

private final class CareDocumentPreviewViewController: UIViewController {
  private let onMessage: (String) -> Void
  private let onClose: () -> Void
  private let configuration = WKWebViewConfiguration()
  private var address: URL
  private var fallbackTitle: String
  private var pageTitle: String
  private let trustedHost: String
  private var didReportClose = false

  private lazy var contentView = WKWebView(frame: .zero, configuration: configuration)
  private let header = UIView()
  private let titleLabel = UILabel()
  private let closeButton = UIButton(type: .system)
  private let backButton = UIButton(type: .system)
  private let progressView = UIProgressView(progressViewStyle: .bar)
  private let activityView = UIActivityIndicatorView(style: .medium)
  private let errorLabel = UILabel()
  private let retryButton = UIButton(type: .system)
  private var progressObservation: NSKeyValueObservation?
  private var titleObservation: NSKeyValueObservation?

  init(
    url: URL,
    title: String,
    requestId: String,
    onMessage: @escaping (String) -> Void,
    onClose: @escaping () -> Void
  ) {
    self.address = url
    self.fallbackTitle = title
    self.pageTitle = title
    self.trustedHost = url.host?.lowercased() ?? ""
    self.onMessage = onMessage
    self.onClose = onClose

    let userContent = WKUserContentController()
    userContent.addUserScript(
      WKUserScript(
        source: Self.bridgeScript(allowedHost: url.host?.lowercased() ?? ""),
        injectionTime: .atDocumentStart,
        forMainFrameOnly: false
      )
    )
    configuration.userContentController = userContent
    configuration.allowsInlineMediaPlayback = true
    configuration.mediaTypesRequiringUserActionForPlayback = []
    configuration.defaultWebpagePreferences.allowsContentJavaScript = true
    super.init(nibName: nil, bundle: nil)
    userContent.add(WeakScriptMessageHandler(self), name: "UniAppBridge")
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    progressObservation?.invalidate()
    titleObservation?.invalidate()
    configuration.userContentController.removeScriptMessageHandler(forName: "UniAppBridge")
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    configureLayout()
    configureNavigation()

    contentView.navigationDelegate = self
    contentView.uiDelegate = self
    contentView.allowsBackForwardNavigationGestures = true
    contentView.scrollView.keyboardDismissMode = .interactive
    #if DEBUG
    if #available(iOS 16.4, *) {
      contentView.isInspectable = true
    }
    #endif
    progressObservation = contentView.observe(\.estimatedProgress, options: [.new]) {
      [weak self] view, _ in
      self?.progressView.progress = Float(view.estimatedProgress)
      self?.progressView.isHidden = view.estimatedProgress >= 1
    }
    titleObservation = contentView.observe(\.title, options: [.new]) {
      [weak self] view, _ in
      self?.applyDocumentTitle(view.title)
    }
    load(url: address, title: pageTitle)
  }

  func load(url: URL, title: String) {
    address = url
    fallbackTitle = title
    pageTitle = title
    titleLabel.text = title
    errorLabel.isHidden = true
    retryButton.isHidden = true
    activityView.startAnimating()
    contentView.stopLoading()
    contentView.load(URLRequest(url: url))
  }

  func requestClose() {
    guard !didReportClose else { return }
    didReportClose = true
    dismiss(animated: true) { [onClose] in onClose() }
  }

  private func configureLayout() {
    header.translatesAutoresizingMaskIntoConstraints = false
    contentView.translatesAutoresizingMaskIntoConstraints = false
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    backButton.translatesAutoresizingMaskIntoConstraints = false
    progressView.translatesAutoresizingMaskIntoConstraints = false
    activityView.translatesAutoresizingMaskIntoConstraints = false
    errorLabel.translatesAutoresizingMaskIntoConstraints = false
    retryButton.translatesAutoresizingMaskIntoConstraints = false

    header.backgroundColor = .systemBackground
    titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
    titleLabel.textAlignment = .center
    titleLabel.textColor = .label
    titleLabel.lineBreakMode = .byTruncatingTail

    closeButton.setTitle("关闭", for: .normal)
    closeButton.setTitleColor(.label, for: .normal)
    closeButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
    closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

    let backImage = UIImage(systemName: "chevron.backward")
    backButton.setImage(backImage, for: .normal)
    backButton.tintColor = .label
    backButton.accessibilityLabel = "返回"
    backButton.addTarget(self, action: #selector(backTapped), for: .touchUpInside)

    progressView.progressTintColor = .systemTeal
    progressView.trackTintColor = .clear
    progressView.isHidden = true
    activityView.color = .secondaryLabel
    errorLabel.font = .systemFont(ofSize: 15)
    errorLabel.textColor = .secondaryLabel
    errorLabel.textAlignment = .center
    errorLabel.numberOfLines = 0
    errorLabel.isHidden = true
    retryButton.setTitle("重新加载", for: .normal)
    retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
    retryButton.isHidden = true

    view.addSubview(header)
    header.addSubview(closeButton)
    header.addSubview(backButton)
    header.addSubview(titleLabel)
    header.addSubview(progressView)
    view.addSubview(contentView)
    view.addSubview(activityView)
    view.addSubview(errorLabel)
    view.addSubview(retryButton)

    let safeArea = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      header.topAnchor.constraint(equalTo: safeArea.topAnchor),
      header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      header.heightAnchor.constraint(equalToConstant: 52),

      closeButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 12),
      closeButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      closeButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 52),
      closeButton.heightAnchor.constraint(equalToConstant: 44),

      backButton.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 2),
      backButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
      backButton.widthAnchor.constraint(equalToConstant: 36),
      backButton.heightAnchor.constraint(equalToConstant: 44),

      titleLabel.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 4),
      titleLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -72),
      titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

      progressView.leadingAnchor.constraint(equalTo: header.leadingAnchor),
      progressView.trailingAnchor.constraint(equalTo: header.trailingAnchor),
      progressView.bottomAnchor.constraint(equalTo: header.bottomAnchor),
      progressView.heightAnchor.constraint(equalToConstant: 2),

      contentView.topAnchor.constraint(equalTo: header.bottomAnchor),
      contentView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      contentView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      contentView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

      activityView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
      activityView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
      errorLabel.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
      errorLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor, constant: -20),
      errorLabel.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 30),
      errorLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -30),
      retryButton.topAnchor.constraint(equalTo: errorLabel.bottomAnchor, constant: 12),
      retryButton.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
    ])
  }

  private func configureNavigation() {
    let edgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeSwiped))
    edgePan.edges = .left
    contentView.addGestureRecognizer(edgePan)
  }

  private func updateBackButton() {
    backButton.isHidden = !contentView.canGoBack
  }

  private func applyDocumentTitle(_ value: String?) {
    let title = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !title.isEmpty else {
      pageTitle = fallbackTitle
      titleLabel.text = fallbackTitle
      return
    }
    pageTitle = title
    titleLabel.text = title
  }

  @objc private func closeTapped() {
    requestClose()
  }

  @objc private func backTapped() {
    if contentView.canGoBack {
      contentView.goBack()
    } else {
      requestClose()
    }
  }

  @objc private func retryTapped() {
    load(url: address, title: pageTitle)
  }

  @objc private func edgeSwiped(_ recognizer: UIScreenEdgePanGestureRecognizer) {
    if recognizer.state == .ended, contentView.canGoBack {
      contentView.goBack()
    }
  }

  private func showLoadError(_ message: String) {
    activityView.stopAnimating()
    errorLabel.text = message
    errorLabel.isHidden = false
    retryButton.isHidden = false
  }

  private func openOutside(_ url: URL) {
    UIApplication.shared.open(url, options: [:], completionHandler: nil)
  }

  private func shouldOpenOutside(_ url: URL) -> Bool {
    let scheme = url.scheme?.lowercased() ?? ""
    if !["http", "https"].contains(scheme) {
      return true
    }
    let value = url.absoluteString.lowercased()
    return value.contains("apps.apple.com")
      || value.contains("open_external=true")
      || value.range(of: #"\.(apk|plist)(?:$|[?#])"#, options: .regularExpression) != nil
  }

  private static func bridgeScript(allowedHost: String) -> String {
    let safeHost = allowedHost.replacingOccurrences(of: "\"", with: "\\\"")
    return #"""
  (function () {
    if (window.__QIHU_DOCUMENT_BRIDGE_INSTALLED__) return;
    window.__QIHU_DOCUMENT_BRIDGE_INSTALLED__ = true;
    if (window.location.hostname.toLowerCase() !== "__ALLOWED_HOST__") return;

    function postNative(value) {
      try {
        window.webkit.messageHandlers.UniAppBridge.postMessage(value);
        return true;
      } catch (_) {
        return false;
      }
    }

    function send(value) {
      try {
        if (window.UniAppBridge &&
            typeof window.UniAppBridge.postMessage === "function") {
          window.UniAppBridge.postMessage(value);
        } else {
          postNative(value);
        }
      } catch (_) {}
    }

    try {
      window.UniAppBridge = {
        postMessage: function (message) {
          postNative(JSON.stringify({
            __uniapp_bridge__: true,
            data: message
          }));
        }
      };
    } catch (_) {}

    function patchUni(target) {
      var uni = target;
      if (uni == null) uni = {};
      if (typeof uni !== "object" && typeof uni !== "function") return uni;
      try {
        uni.postMessage = function (message) { send(message); };
        var nativeView = uni.webview;
        if (nativeView == null || typeof nativeView !== "object") nativeView = {};
        nativeView.postMessage = function (message) { send(message); };
        uni.webview = nativeView;
        uni.getEnv = function (callback) {
          if (typeof callback === "function") {
            callback({
              plus: true,
              app: true,
              appPlus: true,
              nvue: false,
              miniProgram: false,
              h5: false
            });
          }
        };
      } catch (_) {}
      return uni;
    }

    var currentUni = patchUni(window.uni);
    try {
      Object.defineProperty(window, "uni", {
        configurable: true,
        get: function () { return currentUni; },
        set: function (value) { currentUni = patchUni(value); }
      });
    } catch (_) {
      window.uni = currentUni;
    }

    function announce() {
      currentUni = patchUni(window.uni || currentUni);
      try {
        document.dispatchEvent(new Event("plusready"));
        document.dispatchEvent(new Event("UniAppJSBridgeReady"));
      } catch (_) {}
    }

    window.addEventListener("message", function (event) {
      if (event && event.data != null) send(event.data);
    }, false);

    document.addEventListener("DOMContentLoaded", announce);
    window.addEventListener("load", announce);

    var attempts = 0;
    var timer = setInterval(function () {
      currentUni = patchUni(window.uni || currentUni);
      attempts += 1;
      if (attempts >= 40) {
        clearInterval(timer);
        timer = null;
      }
    }, 250);

    setTimeout(announce, 0);
  })();
  """#
      .replacingOccurrences(of: "__ALLOWED_HOST__", with: safeHost)
  }
}

extension CareDocumentPreviewViewController: WKNavigationDelegate {
  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = navigationAction.request.url else {
      decisionHandler(.cancel)
      return
    }
    if shouldOpenOutside(url) {
      openOutside(url)
      decisionHandler(.cancel)
      return
    }
    decisionHandler(.allow)
  }

  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    activityView.startAnimating()
    errorLabel.isHidden = true
    retryButton.isHidden = true
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    activityView.stopAnimating()
    applyDocumentTitle(webView.title)
    updateBackButton()
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    showLoadError("页面加载失败，请检查网络后重试。")
  }

  func webView(
    _ webView: WKWebView,
    didFail navigation: WKNavigation!,
    withError error: Error
  ) {
    showLoadError("页面加载失败，请稍后重试。")
  }
}

extension CareDocumentPreviewViewController: WKUIDelegate {
  func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    guard let url = navigationAction.request.url else { return nil }
    if shouldOpenOutside(url) {
      openOutside(url)
    } else {
      contentView.load(URLRequest(url: url))
    }
    return nil
  }

  func webView(
    _ webView: WKWebView,
    runJavaScriptAlertPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping () -> Void
  ) {
    let alert = UIAlertController(title: pageTitle, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
    present(alert, animated: true)
  }

  func webView(
    _ webView: WKWebView,
    runJavaScriptConfirmPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping (Bool) -> Void
  ) {
    let alert = UIAlertController(title: pageTitle, message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
    alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
    present(alert, animated: true)
  }

  func webView(
    _ webView: WKWebView,
    runJavaScriptTextInputPanelWithPrompt prompt: String,
    defaultText: String?,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping (String?) -> Void
  ) {
    let alert = UIAlertController(title: pageTitle, message: prompt, preferredStyle: .alert)
    alert.addTextField { $0.text = defaultText }
    alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
    alert.addAction(UIAlertAction(title: "确定", style: .default) { [weak alert] _ in
      completionHandler(alert?.textFields?.first?.text)
    })
    present(alert, animated: true)
  }

  func webView(
    _ webView: WKWebView,
    requestMediaCapturePermissionFor origin: WKSecurityOrigin,
    initiatedByFrame frame: WKFrameInfo,
    type: WKMediaCaptureType,
    decisionHandler: @escaping (WKPermissionDecision) -> Void
  ) {
    decisionHandler(.prompt)
  }
}

extension CareDocumentPreviewViewController: WKScriptMessageHandler {
  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    guard message.frameInfo.isMainFrame,
          message.frameInfo.request.url?.host?.lowercased() == trustedHost else {
      return
    }
    if let text = message.body as? String {
      onMessage(text)
      return
    }
    guard JSONSerialization.isValidJSONObject(message.body),
          let data = try? JSONSerialization.data(withJSONObject: message.body),
          let text = String(data: data, encoding: .utf8) else {
      return
    }
    onMessage(text)
  }
}

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
  private weak var target: WKScriptMessageHandler?

  init(_ target: WKScriptMessageHandler) {
    self.target = target
  }

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    target?.userContentController(userContentController, didReceive: message)
  }
}
