import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        HostAppReturn.shared.start()
        let window = UIWindow(frame: UIScreen.main.bounds)
        let navigation = UINavigationController(rootViewController: LabViewController())
        navigation.isNavigationBarHidden = true  // the page header shows the name
        window.rootViewController = navigation
        window.overrideUserInterfaceStyle = .light
        window.tintColor = Theme.aqua
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
    func application(_ app: UIApplication, open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        guard url.scheme == "capswriterlab",
              let navigation = window?.rootViewController as? UINavigationController,
              let controller = navigation.viewControllers.first as? LabViewController else { return false }
        switch url.host {
        case "pair": controller.offerPairing(url); return true
        case "renew":
            let reported = VoiceSessionRenewal.returnBundleID(from: url)
                ?? HostAppReturn.sourceBundleID(fromOpenURLOptions: options)
            controller.renewFromKeyboard(returnTo: reported, probe: VoiceSessionRenewal.probeCode(from: url))
            return true
        default: return false
        }
    }
    func applicationWillTerminate(_ application: UIApplication) {
        VoiceIntentCoordinator.shared.session.stop(message: "语音会话已关闭。")
    }
}

final class LabViewController: UIViewController, UITextViewDelegate {
    private let scroll = UIScrollView()
    private let editor = UITextView()
    private let address = UITextField()
    private let token = UITextField()
    private let updateStatus = Theme.label("", size: 14, color: Theme.muted)
    private let bridgeTarget = UISegmentedControl(items: BridgeTarget.allCases.map(\.title))
    private let bridgeSwitchStatus = Theme.label("", size: 14, color: Theme.muted)
    private var profiles: BridgeProfiles?
    private var connectionRequest = UUID()
    private let voice = VoiceIntentCoordinator.shared.session
    private let automaticSession = UISwitch()
    private let recognitionMode = UISegmentedControl(items: ["识别服务", "手机中文", "手机英文"])
    private let duration = UISegmentedControl(items: ["10 分钟", "30 分钟", "60 分钟"])
    private var autoStartPolicy = VoiceSessionAutoStartPolicy()
    private let voiceStatus = Theme.label("语音会话未开启 · 麦克风关闭", size: 14, color: Theme.muted)
    private let status = Theme.label("未连接识别服务 · 基本键盘输入无需联网", size: 14, color: Theme.muted)
    private let autoFallback = UISwitch()
    private let powerURL = UITextField()
    private let powerToken = UITextField()
    private let powerStatus = Theme.label("", size: 14, color: Theme.muted)
    private var routeRequest = UUID()
    /// True while routedPairing is checking home or waiting for AWS to boot.
    private var routing = false
    private var homeWatch: Timer?
    private var homeCheckInFlight = false
    /// Short hints after the keyboard sends the user here. Floats over the
    /// page instead of using the navigation bar prompt, which made the bar
    /// taller and squeezed the top of the page.
    private let notice = Theme.label("", size: 13, color: .white)
    private let noticeBox = UIView()
    private var noticeToken = UUID()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "SayKey Lab"
        UserDefaults.standard.register(defaults: ["voice.autoStart": true])
        startHomeWatch()
        Theme.installBackground(in: view)
        // The page header shows the name, so the empty navigation bar only
        // took 44 pt at the top and clipped the page there, while the bottom
        // stopped above the home indicator. Without it, the page runs edge to
        // edge and the scroll view keeps the safe areas as insets.
        scroll.keyboardDismissMode = .interactive
        scroll.contentInsetAdjustmentBehavior = .always
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        view.keyboardLayoutGuide.usesBottomSafeArea = false
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        // Keep the clock readable when the page scrolls under the status bar.
        let statusBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialLight))
        statusBlur.translatesAutoresizingMaskIntoConstraints = false
        statusBlur.isUserInteractionEnabled = false
        view.addSubview(statusBlur)
        NSLayoutConstraint.activate([
            statusBlur.topAnchor.constraint(equalTo: view.topAnchor),
            statusBlur.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            statusBlur.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBlur.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        let stack = UIStackView()
        stack.axis = .vertical; stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48)
        ])
        installNotice()
        stack.addArrangedSubview(Theme.header(version: Lab.version))
        stack.setCustomSpacing(14, after: stack.arrangedSubviews[0])
        stack.addArrangedSubview(Theme.slogan("你的声音，从这里开始。"))
        stack.addArrangedSubview(Theme.label("免费侧载实验版。手机采集语音，交给你配对的识别服务处理。支持英文输入、离线拼音与三页滑动切换。", size: 15, color: Theme.muted))
        var card = Theme.section(1, "启用键盘", in: stack)
        card.addArrangedSubview(Theme.label("设置 → 通用 → 键盘 → 键盘 → 添加新键盘 → SayKey Lab。\n基础输入无需开启“允许完全访问”。", size: 15, color: Theme.muted))
        card.addArrangedSubview(Theme.primaryButton("打开 App 设置", symbol: "gearshape") {
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        })
        card = Theme.section(2, "在这里试一试", in: stack)
        editor.text = "点击这里，长按地球键切换到 SayKey Lab。\n"
        editor.delegate = self
        editor.font = .systemFont(ofSize: 18)
        editor.textColor = Theme.ink; editor.backgroundColor = Theme.field
        editor.layer.borderWidth = 1.5; editor.layer.borderColor = Theme.fieldBorder.cgColor
        editor.layer.cornerRadius = 14; editor.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
        editor.accessibilityIdentifier = "lab-editor"
        editor.heightAnchor.constraint(equalToConstant: 160).isActive = true
        card.addArrangedSubview(editor)
        card.addArrangedSubview(Theme.button("清空测试区", symbol: "trash") { [weak self] in self?.editor.text = "" })
        card = Theme.section(3, "连接识别服务", in: stack)
        card.addArrangedSubview(Theme.label("家里电脑和 AWS 各保存一份配对，键盘跟随 Lab 的选择。可用下方开机开关启停 AWS。局域网可用 HTTP，公网必须用 HTTPS。", size: 15, color: Theme.muted))
        Theme.style(bridgeTarget); Theme.style(recognitionMode); Theme.style(duration)
        automaticSession.onTintColor = Theme.aquaLight
        bridgeTarget.accessibilityIdentifier = "bridge-target"
        bridgeTarget.addTarget(self, action: #selector(bridgeTargetChanged), for: .valueChanged)
        card.addArrangedSubview(bridgeTarget)
        bridgeSwitchStatus.isHidden = true
        card.addArrangedSubview(bridgeSwitchStatus)
        configure(address, placeholder: "http://局域网IP 或 https://服务器IP")
        address.keyboardType = .URL
        configure(token, placeholder: "识别服务配对码")
        token.isSecureTextEntry = true
        card.addArrangedSubview(address); card.addArrangedSubview(token)
        card.addArrangedSubview(Theme.primaryButton("保存配对并检查连接", symbol: "arrow.triangle.2.circlepath") { [weak self] in self?.connect(correct: false) })
        let legacyCopy = Theme.button("复制旧版键盘配对配置", symbol: "doc.on.doc") { [weak self] in
            guard let self = self else { return }
            guard let pairing = self.savePairing() else { return }
            guard !pairing.isExpired() else { self.status.text = "试验服务器配置已到期，请更新配对配置。"; return }
            var value = ["address": pairing.address, "token": pairing.token]
            if let expiry = pairing.expires { value["expires"] = String(expiry) }
            guard let data = try? JSONSerialization.data(withJSONObject: value),
                  let text = String(data: data, encoding: .utf8) else { return }
            UIPasteboard.general.setItems([["public.utf8-plain-text": "cwlab:v1:" + text]],
                                          options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
            self.status.text = "配对配置已复制，5 分钟后过期。键盘 → 热词 → 齿轮 → 粘贴配对配置。"
            self.beginAutomaticSessionIfNeeded()
        }
        card.addArrangedSubview(legacyCopy)
        loadBridgeProfiles()
        legacyCopy.isHidden = profiles != nil || BridgePairingStore.hasUsedSharedProfiles
        card.addArrangedSubview(Theme.button("用服务规则处理测试区文字", symbol: "text.badge.checkmark") { [weak self] in self?.connect(correct: true) })
        card.addArrangedSubview(status)
        addAWSControls(to: card)
        card = Theme.section(4, "开启语音会话", in: stack)
        card.addArrangedSubview(Theme.label("保存配对配置后，打开 Lab 自动开启 60 分钟语音会话，无需选择时长或再点开启；已有会话沿用原计时。\n开启期间麦克风持续工作，系统显示录音指示；只有键盘主动开始、停止的片段会提交识别，待机声音丢弃。\n回到输入框：点击麦克风 → 看到正在录音后说话 → 停止 → 识别完成后自动上屏。单段最长 5 分钟。", size: 15, color: Theme.muted))
        automaticSession.isOn = UserDefaults.standard.bool(forKey: "voice.autoStart")
        automaticSession.accessibilityIdentifier = "voice-auto-start"
        automaticSession.addTarget(self, action: #selector(automaticSessionChanged), for: .valueChanged)
        let autoRow = UIStackView(arrangedSubviews: [Theme.label("打开 Lab 自动开启 60 分钟", size: 16), automaticSession])
        autoRow.axis = .horizontal; autoRow.spacing = 12; autoRow.alignment = .center
        card.addArrangedSubview(autoRow)
        card.addArrangedSubview(Theme.label("识别方式 · 手机为可撤回实验", size: 16))
        let savedMode = UserDefaults.standard.string(forKey: "voice.recognitionMode") ?? "cloud"
        recognitionMode.selectedSegmentIndex = ["cloud", "phone-zh", "phone-en"].firstIndex(of: savedMode) ?? 0
        recognitionMode.accessibilityIdentifier = "voice-recognition-mode"
        recognitionMode.addTarget(self, action: #selector(recognitionModeChanged), for: .valueChanged)
        card.addArrangedSubview(recognitionMode)
        card.addArrangedSubview(Theme.label("手机模式由 Apple 本地识别，首次需准备语言模型；文字仍交给所选服务应用热词。点“识别服务”可切回服务端识别。", size: 13, color: Theme.muted))
        card.addArrangedSubview(Theme.label("也可手动选择时长并重新开启：", size: 14, color: Theme.muted))
        let savedMinutes = UserDefaults.standard.integer(forKey: "voice.sessionMinutes")
        duration.selectedSegmentIndex = [10, 30, 60].firstIndex(of: savedMinutes) ?? 2
        duration.accessibilityIdentifier = "voice-session-duration"
        card.addArrangedSubview(duration)
        card.addArrangedSubview(Theme.primaryButton("手动开启 / 重新计时", symbol: "mic.fill") { [weak self] in
            guard let self = self else { return }
            self.view.endEditing(true)
            guard let pairing = self.savePairing() else { return }
            self.autoStartPolicy.userStoppedOrStarted()
            let minutes = [10, 30, 60][max(0, min(2, self.duration.selectedSegmentIndex))]
            UserDefaults.standard.set(minutes, forKey: "voice.sessionMinutes")
            if self.voice.active || self.voice.starting { self.voice.stop(message: "正在重新开启语音会话…") }
            guard self.profiles?.autoFallback == true else { self.voice.start(pairing: pairing, sessionMinutes: minutes); return }
            self.routedPairing { routed in
                guard let routed, !routed.isExpired() else { return }
                self.voice.start(pairing: routed, sessionMinutes: minutes)
            }
        })
        card.addArrangedSubview(Theme.button("关闭本次语音会话", symbol: "stop.circle") { [weak self] in
            guard let self = self else { return }
            self.autoStartPolicy.userStoppedOrStarted()
            self.voice.stop(message: self.automaticSession.isOn ? "本次语音会话已关闭。重新打开 Lab 时会自动开启；也可关闭上方自动开关。" : "语音会话已关闭，麦克风已停止。")
        })
        voice.onStatus = { [weak self] text in self?.voiceStatus.text = text }
        card.addArrangedSubview(voiceStatus)
        card = Theme.section(5, "更新与续签", in: stack)
        card.addArrangedSubview(Theme.label("首次用电脑设置 SideStore 后，连 Wi-Fi 和 LocalDevVPN，点下方按钮可安装最新实验版。免费签名仍需每 7 天续签。", size: 15, color: Theme.muted))
        card.addArrangedSubview(Theme.primaryButton("用 SideStore 安装更新", symbol: "arrow.down.app") { [weak self] in self?.openSideStoreUpdate() })
        card.addArrangedSubview(updateStatus)
        stack.addArrangedSubview(Theme.label("隐私：无广告、无统计。仅连接你确认配对的识别服务。公网使用 HTTPS；局域网 HTTP 仅用于可信网络。配对保存在本机，热词仅在你点击保存时写回。", size: 13, color: Theme.muted))
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardLayoutChanged),
            name: UIResponder.keyboardDidShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardLayoutChanged),
            name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appBecameActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appEnteredBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        beginAutomaticSessionIfNeeded()
    }

    @objc private func appBecameActive() { beginAutomaticSessionIfNeeded() }
    @objc private func appEnteredBackground() {
        autoStartPolicy.enteredBackground()
        showNotice(nil)
    }

    private func installNotice() {
        noticeBox.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        noticeBox.layer.cornerRadius = 12
        noticeBox.isHidden = true
        noticeBox.isUserInteractionEnabled = false
        noticeBox.translatesAutoresizingMaskIntoConstraints = false
        notice.numberOfLines = 3
        notice.textAlignment = .center
        notice.translatesAutoresizingMaskIntoConstraints = false
        noticeBox.addSubview(notice)
        view.addSubview(noticeBox)
        NSLayoutConstraint.activate([
            noticeBox.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            noticeBox.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            noticeBox.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            notice.topAnchor.constraint(equalTo: noticeBox.topAnchor, constant: 8),
            notice.bottomAnchor.constraint(equalTo: noticeBox.bottomAnchor, constant: -8),
            notice.leadingAnchor.constraint(equalTo: noticeBox.leadingAnchor, constant: 12),
            notice.trailingAnchor.constraint(equalTo: noticeBox.trailingAnchor, constant: -12)
        ])
    }

    /// Show a hint over the top of the page; nil hides it. It hides itself
    /// after `seconds` unless a newer hint replaced it.
    private func showNotice(_ text: String?, seconds: TimeInterval = 20) {
        let token = UUID(); noticeToken = token
        notice.text = text
        noticeBox.isHidden = text == nil
        guard text != nil else { return }
        view.bringSubviewToFront(noticeBox)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self = self, self.noticeToken == token else { return }
            self.showNotice(nil)
        }
    }

    /// The keyboard found the session lapsed and sent the user here. Start or
    /// extend it to 60 minutes; iOS only lets the user go back themselves,
    /// via the "◀" in the status bar, and the keyboard then starts recording.
    func renewFromKeyboard(returnTo bundleID: String? = nil, probe: String? = nil) {
        view.endEditing(true)
        keyboardProbe = probe
        guard BridgePairingStore.activePairing() != nil else {
            voiceStatus.text = "请先在下方配对识别服务，再回键盘录音。"; return
        }
        routedPairing { [weak self] routed in
            guard let self else { return }
            guard let pairing = routed, !pairing.isExpired() else {
                self.voiceStatus.text = "请先在下方配对识别服务，再回键盘录音。"; return
            }
            self.renewSession(pairing, returnTo: bundleID)
        }
    }

    private func renewSession(_ pairing: BridgePairing, returnTo bundleID: String?) {
        autoStartPolicy.userStoppedOrStarted()
        voice.renew(pairing: pairing, minutes: VoiceSessionRenewal.minutes)
        showNotice("语音会话续到 \(VoiceSessionRenewal.minutes) 分钟 · 点左上角「◀」返回，键盘会自动录音")
        triedSystemReturn = false
        HostAppReturn.shared.attachKeyboardObservers()
        let token = UUID(); returnToken = token
        returnWhenSessionIsUp(reported: bundleID, requestedAt: Date(), attempts: 100, sawActive: false, token: token)
    }

    private var triedSystemReturn = false
    private var keyboardProbe: String?
    private var returnToken = UUID()
    /// Once the microphone is on, go back to the app the keyboard was in.
    /// Lab is still coming to the foreground when the keyboard opens it, and
    /// the host may be learned a moment later, so keep trying until then.
    private func returnWhenSessionIsUp(reported: String?, requestedAt: Date, attempts: Int,
                                       sawActive: Bool, token: UUID) {
        guard token == returnToken, attempts > 0 else { return }
        let state = UIApplication.shared.applicationState
        // Only stop on `.background` after Lab has actually reached the
        // foreground once; right inside `application(_:open:)` the state can
        // still be `.background` while iOS is waking Lab up.
        if sawActive && state == .background { return }
        let nowActive = sawActive || state == .active
        // First choice: the system's own "◀" action. It returns to the app
        // the user came from without Lab having to work out which one that
        // was. If Lab is still in front shortly after, it did not work here
        // and the bundle ID route below takes over.
        if !triedSystemReturn, state == .active, voice.active {
            if HostAppReturn.shared.goBackViaSystem() {
                triedSystemReturn = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.returnWhenSessionIsUp(reported: reported, requestedAt: requestedAt,
                                                attempts: attempts - 1, sawActive: nowActive, token: token)
                }
                return
            }
        }
        // The keyboard state object that carries the host may only appear
        // once Lab is on screen, so keep looking for it while waiting.
        if state == .active, attempts % 5 == 0 { HostAppReturn.shared.attachKeyboardObservers() }
        let found = HostAppReturn.shared.host(reported: reported, requestedAt: requestedAt)
        guard state == .active, voice.active, let host = found else {
            if state == .active, voice.active, !triedSystemReturn, HostAppReturn.shared.openSystemNavigationURL() {
                triedSystemReturn = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.returnWhenSessionIsUp(reported: reported, requestedAt: requestedAt,
                                                attempts: attempts - 1, sawActive: nowActive, token: token)
                }
                return
            }
            if attempts == 75 || attempts == 1 {
                let diag = HostAppReturn.shared.diagnosticSummary(reported: reported, probe: keyboardProbe)
                var source = found.map { "检测到来源：\(HostAppReturn.displayName($0))，正在尝试返回" } ?? "未认出来源 \(diag)"
                if found == nil, attempts == 1 {
                    // Let the user paste the keyboard state layout back to us.
                    UIPasteboard.general.string = HostAppReturn.shared.stateDumpText
                    source += " · 诊断已复制，可粘贴发给 Claude"
                }
                showNotice(voice.active
                    ? "已续上 · \(source) · 点左上角◀返回"
                    : "语音会话还没开启 · \(source)")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.returnWhenSessionIsUp(reported: reported, requestedAt: requestedAt,
                                            attempts: attempts - 1, sawActive: nowActive, token: token)
            }
            return
        }
        let showFallbackHint: () -> Void = { [weak self] in
            self?.showNotice("语音会话已续上 · 检测到来源：\(HostAppReturn.displayName(host))，此 App 暂不支持自动返回 · 请点左上角「◀」")
        }
        // Home Screen web apps run inside a shared web app shell; opening
        // the shell shows a blank temporary page instead of the web app.
        if HostAppReturn.isWebAppShell(host) {
            showNotice("语音会话已续上 · 网页版 App 无法自动返回 · 请点左上角「◀」")
            return
        }
        let openedByScheme = HostAppReturn.shared.open(host) {
            if !Self.openApplication(host) { showFallbackHint() }
        }
        if !openedByScheme && !Self.openApplication(host) {
            showFallbackHint()
        }
    }

    /// iOS has no public "go back" call; this private workspace call works on
    /// some versions for sideloaded builds. Fails quietly when unavailable.
    private static func openApplication(_ bundleID: String) -> Bool {
        guard let type = NSClassFromString("LSApplicationWorkspace") else { return false }
        let shared = NSSelectorFromString("defaultWorkspace")
        let typeObject = type as AnyObject
        guard typeObject.responds(to: shared),
              let workspace = typeObject.perform(shared)?.takeUnretainedValue() as? NSObject else { return false }
        let open = NSSelectorFromString("openApplicationWithBundleID:")
        guard workspace.responds(to: open), let method = workspace.method(for: open) else { return false }
        typealias Open = @convention(c) (AnyObject, Selector, NSString) -> Bool
        return unsafeBitCast(method, to: Open.self)(workspace, open, bundleID as NSString)
    }
    @objc private func recognitionModeChanged() {
        let value = ["cloud", "phone-zh", "phone-en"][max(0, min(2, recognitionMode.selectedSegmentIndex))]
        UserDefaults.standard.set(value, forKey: "voice.recognitionMode")
        voice.stop(message: "识别方式已切换，正在准备新的语音会话…")
        autoStartPolicy.configurationChanged()
        guard let pairing = savePairing() else { return }
        voice.start(pairing: pairing,
                    sessionMinutes: [10, 30, 60][max(0, min(2, duration.selectedSegmentIndex))])
    }
    @objc private func automaticSessionChanged() {
        UserDefaults.standard.set(automaticSession.isOn, forKey: "voice.autoStart")
        if automaticSession.isOn {
            autoStartPolicy.configurationChanged(); beginAutomaticSessionIfNeeded()
        } else {
            autoStartPolicy.userStoppedOrStarted()
            voice.stop(message: "自动开启已关闭，麦克风已停止。需要时可手动开启。")
        }
    }
    private func beginAutomaticSessionIfNeeded() {
        guard let pairing = BridgePairingStore.activePairing(), !pairing.isExpired() else { return }
        let visible = isViewLoaded && view.window != nil && UIApplication.shared.applicationState == .active
        guard autoStartPolicy.shouldStart(enabled: automaticSession.isOn,
            configured: true, foreground: visible,
            busy: voice.active || voice.starting) else { return }
        guard profiles?.autoFallback == true else { voice.start(pairing: pairing, sessionMinutes: 60); return }
        routedPairing { [weak self] routed in
            guard let self, let routed, !routed.isExpired(), !self.voice.active, !self.voice.starting else { return }
            self.voice.start(pairing: routed, sessionMinutes: 60)
        }
    }

    // MARK: AWS power switch and auto-fallback

    private func addAWSControls(to card: UIStackView) {
        card.addArrangedSubview(Theme.label("AWS 开机开关 · 地址和密码来自 AWS 部署结果，App 里不放任何 AWS 账号密钥。", size: 15, color: Theme.muted))
        autoFallback.onTintColor = Theme.aquaLight
        autoFallback.isOn = profiles?.autoFallback == true
        autoFallback.accessibilityIdentifier = "aws-auto-fallback"
        autoFallback.addTarget(self, action: #selector(autoFallbackChanged), for: .valueChanged)
        let row = UIStackView(arrangedSubviews: [Theme.label("家里电脑连不上时自动用 AWS", size: 16), autoFallback])
        row.axis = .horizontal; row.spacing = 12; row.alignment = .center
        card.addArrangedSubview(row)
        configure(powerURL, placeholder: "开机开关地址 https://….on.aws/")
        powerURL.keyboardType = .URL
        configure(powerToken, placeholder: "开机开关密码")
        powerToken.isSecureTextEntry = true
        powerURL.text = profiles?.awsPower?.url
        powerToken.text = profiles?.awsPower?.token
        card.addArrangedSubview(powerURL); card.addArrangedSubview(powerToken)
        let buttons = UIStackView(arrangedSubviews: [
            Theme.button("开机", symbol: "power") { [weak self] in self?.sendPower("start") },
            Theme.button("关机", symbol: "moon.zzz") { [weak self] in self?.sendPower("stop") },
            Theme.button("状态", symbol: "info.circle") { [weak self] in self?.sendPower("status") }])
        buttons.axis = .horizontal; buttons.spacing = 8; buttons.distribution = .fillEqually
        card.addArrangedSubview(buttons)
        card.addArrangedSubview(powerStatus)
        card.addArrangedSubview(Theme.label("没人用 30 分钟会自动关机，最多连续开 4 小时；开机约 3–5 分钟后才能识别。自动切到 AWS 后，家里电脑一恢复就切回并关闭 AWS。", size: 13, color: Theme.muted))
    }

    /// Saves the typed power switch (if changed) and returns it.
    private func savedPowerSwitch() -> AWSPowerSwitch? {
        let url = powerURL.text ?? "", key = powerToken.text ?? ""
        guard let power = AWSPowerSwitch(url: url, token: key) else {
            powerStatus.text = "请填写 AWS 部署结果里的开机开关地址（https://….on.aws/）和密码。"; return nil
        }
        guard var next = profiles else { powerStatus.text = BridgePairingStore.StoreError.unavailable.localizedDescription; return nil }
        if next.awsPower != power {
            next.awsPower = power
            do { try BridgePairingStore.save(next) } catch { powerStatus.text = error.localizedDescription; return nil }
            profiles = next
        }
        return power
    }

    private func sendPower(_ action: String) {
        view.endEditing(true)
        guard let power = savedPowerSwitch() else { return }
        if action == "stop" { AWSFallbackState.inUse = false }
        powerStatus.text = action == "start" ? "正在开机…" : action == "stop" ? "正在关机…" : "正在查询…"
        let request = UUID(); powerRequest = request
        AWSPowerClient.send(power, action: action) { [weak self] result in
            guard let self, self.powerRequest == request else { return }
            switch result {
            case .success(let reply):
                self.showPower(reply, request: request, power: power, starting: action == "start",
                               deadline: Date().addingTimeInterval(600))
            case .failure(let error): self.powerStatus.text = "AWS 开关 · \(error.localizedDescription)"
            }
        }
    }

    private var powerRequest = UUID()

    /// "Running" in EC2 is not "ready to recognize": the speech service needs
    /// another minute or two after boot. Keep refreshing until start/stop has
    /// finished and, when running, until the recognizer answers.
    private func showPower(_ reply: AWSPowerStatus, request: UUID, power: AWSPowerSwitch,
                           starting: Bool, deadline: Date) {
        guard reply.state == "running", let aws = profiles?[.aws] else {
            powerStatus.text = "AWS · \(reply.title)" + (starting && reply.state == "pending" ? " · 约 3–5 分钟后可识别" : "")
            if ["pending", "stopping"].contains(reply.state) {
                followPower(power, request: request, starting: starting, deadline: deadline)
            }
            return
        }
        BridgeClient.call(pairing: aws, path: "/v1/status", timeout: 6) { [weak self] result in
            guard let self, self.powerRequest == request else { return }
            var ready = false
            if case .success(let status) = result { ready = status.asr_ready == true && status.voice_enabled == true }
            self.powerStatus.text = "AWS · \(reply.title) · " + (ready ? "可识别" : "识别服务启动中…")
            if !ready { self.followPower(power, request: request, starting: starting, deadline: deadline) }
        }
    }

    private func followPower(_ power: AWSPowerSwitch, request: UUID, starting: Bool, deadline: Date) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.powerRequest == request, Date() < deadline else { return }
            AWSPowerClient.send(power, action: "status") { [weak self] result in
                guard let self, self.powerRequest == request else { return }
                guard case .success(let reply) = result else {
                    self.followPower(power, request: request, starting: starting, deadline: deadline); return
                }
                self.showPower(reply, request: request, power: power, starting: starting, deadline: deadline)
            }
        }
    }

    @objc private func autoFallbackChanged() {
        guard var next = profiles else { autoFallback.isOn = false; return }
        next.autoFallback = autoFallback.isOn
        do { try BridgePairingStore.save(next) } catch {
            autoFallback.isOn = !autoFallback.isOn; status.text = error.localizedDescription; return
        }
        profiles = next
        if autoFallback.isOn, next[.home] == nil || next[.aws] == nil {
            status.text = "自动切换需要家里电脑和 AWS 都已配对。"
        }
    }

    /// With auto-fallback on: the home computer when it answers, otherwise AWS,
    /// switching AWS on through the power switch and waiting until it is ready.
    private func routedPairing(_ completion: @escaping (BridgePairing?) -> Void) {
        guard let current = profiles, current.autoFallback == true,
              let home = current[.home], let aws = current[.aws] else {
            completion(BridgePairingStore.activePairing()); return
        }
        let request = UUID(); routeRequest = request
        routing = true
        let finish: (BridgePairing?) -> Void = { [weak self] pairing in
            if self?.routeRequest == request { self?.routing = false }
            completion(pairing)
        }
        BridgeClient.call(pairing: home, path: "/v1/status", timeout: 4) { [weak self] result in
            guard let self, self.routeRequest == request else { return }
            var reachable = false
            if case .success(let reply) = result { reachable = reply.asr_ready == true && reply.voice_enabled == true }
            let target = BridgeRoute.target(autoFallback: true, hasHome: true, hasAWS: true,
                                            selected: current.selected, homeReachable: reachable)
            self.select(target)
            if target == .home { self.stopFallbackAWS(); finish(home); return }
            AWSFallbackState.inUse = true
            self.voiceStatus.text = "家里电脑连不上，改用 AWS…"
            self.waitForAWS(aws, power: current.awsPower, request: request,
                            deadline: Date().addingTimeInterval(420), poweredOn: false, completion: finish)
        }
    }

    private func waitForAWS(_ aws: BridgePairing, power: AWSPowerSwitch?, request: UUID, deadline: Date,
                            poweredOn: Bool, completion: @escaping (BridgePairing?) -> Void) {
        BridgeClient.call(pairing: aws, path: "/v1/status", timeout: 6) { [weak self] result in
            guard let self, self.routeRequest == request else { return }
            if case .success(let reply) = result, reply.asr_ready == true { completion(aws); return }
            // Without a power switch there is nothing to wait for; let the session report the error.
            guard let power, Date() < deadline else {
                if power != nil { self.voiceStatus.text = "AWS 等了 7 分钟还没准备好，请稍后再试。" }
                completion(aws); return
            }
            let again = {
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                    self.waitForAWS(aws, power: power, request: request, deadline: deadline,
                                    poweredOn: true, completion: completion)
                }
            }
            guard !poweredOn else { again(); return }
            AWSPowerClient.send(power, action: "start") { result in
                guard self.routeRequest == request else { return }
                switch result {
                case .success: self.voiceStatus.text = "AWS 正在开机（约 3–5 分钟），好了会自动开始…"
                case .failure(let error): self.voiceStatus.text = "AWS 开机失败 · \(error.localizedDescription)"
                }
                self.powerStatus.text = self.voiceStatus.text
                again()
            }
        }
    }

    // MARK: Return home from AWS

    /// While auto-fallback has moved to AWS, check the home computer every
    /// minute. Once it answers again, move back to it and switch AWS off, so
    /// the cloud machine stops costing money right away instead of after the
    /// 30-minute idle guard.
    private func startHomeWatch() {
        homeWatch?.invalidate()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.checkHomeReturn() }
        homeWatch = timer; RunLoop.main.add(timer, forMode: .common)
    }

    private func checkHomeReturn() {
        guard AWSFallbackState.inUse, !routing, !homeCheckInFlight, !voice.starting,
              let current = profiles, current.autoFallback == true, let home = current[.home] else { return }
        // Already home but the earlier switch-off failed: try it again.
        if current.selected == .home { stopFallbackAWS(); return }
        guard current.selected == .aws else { return }
        homeCheckInFlight = true
        BridgeClient.call(pairing: home, path: "/v1/status", timeout: 4) { [weak self] result in
            guard let self else { return }
            self.homeCheckInFlight = false
            guard case .success(let reply) = result, reply.asr_ready == true, reply.voice_enabled == true,
                  !self.routing, self.profiles?.selected == .aws, self.profiles?[.home] == home else { return }
            // A live session moves only between recordings; otherwise try again next minute.
            if self.voice.active, !self.voice.switchPairing(to: home) { return }
            self.select(.home)
            self.stopFallbackAWS()
            self.voiceStatus.text = "家里电脑已恢复，已自动切回，并在关闭 AWS。"
        }
    }

    /// Switch AWS off if auto-fallback is what moved to it. A manual start
    /// from the buttons above is left alone (its own guards still apply).
    private func stopFallbackAWS() {
        guard AWSFallbackState.inUse else { return }
        AWSFallbackState.inUse = false
        guard let power = profiles?.awsPower else { return }
        let request = UUID(); powerRequest = request
        powerStatus.text = "家里电脑已恢复 · 正在关闭 AWS…"
        AWSPowerClient.send(power, action: "stop") { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let reply):
                guard self.powerRequest == request else { return }
                self.showPower(reply, request: request, power: power, starting: false,
                               deadline: Date().addingTimeInterval(600))
            case .failure(let error):
                // Try again on the next check; the idle guard is the backstop.
                AWSFallbackState.inUse = true
                if self.powerRequest == request { self.powerStatus.text = "AWS 自动关机失败 · \(error.localizedDescription)" }
            }
        }
    }

    private func select(_ target: BridgeTarget) {
        guard var next = profiles, next.selected != target else { return }
        next.selected = target
        do { try BridgePairingStore.save(next) } catch { return }
        profiles = next
        bridgeTarget.selectedSegmentIndex = BridgeTarget.allCases.firstIndex(of: target) ?? 0
        showPairing(next.active)
        status.text = "已自动切换到\(target.title)"
    }

    func textViewDidBeginEditing(_ textView: UITextView) { revealEditor() }
    @objc private func keyboardLayoutChanged() { revealEditor() }
    private func revealEditor() {
        guard editor.isFirstResponder else { return }
        view.layoutIfNeeded()
        scroll.scrollRectToVisible(editor.convert(editor.bounds, to: scroll).insetBy(dx: 0, dy: -12), animated: false)
    }

    private func configure(_ field: UITextField, placeholder: String) {
        field.placeholder = placeholder
        Theme.style(field); field.autocorrectionType = .no
        field.autocapitalizationType = .none; field.font = .systemFont(ofSize: 16)
        field.heightAnchor.constraint(equalToConstant: 46).isActive = true
    }
    func offerPairing(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let values = parts.queryItems ?? []
        guard let a = values.first(where: { $0.name == "address" })?.value,
              let t = values.first(where: { $0.name == "token" })?.value,
              t.count >= 24, t.count <= 128, BridgeClient.isValidToken(t),
              let endpoint = BridgeEndpoint(address: a) else { return }
        let expiry = values.first(where: { $0.name == "expires" })?.value
        if let expiry, Double(expiry) == nil { return }
        guard let pairing = BridgePairing(address: endpoint.normalizedAddress, token: t, expires: expiry.flatMap { Double($0) }) else { return }
        // AWS setup links also carry the power switch; they always pair the AWS slot.
        let power = AWSPowerSwitch(url: values.first(where: { $0.name == "power_url" })?.value ?? "",
                                   token: values.first(where: { $0.name == "power_token" })?.value ?? "")
        if let power {
            offerAWSPairing(pairing, power: power); return
        }
        let target = profiles?.selected
        let alert = UIAlertController(title: "配对\(target?.title ?? "识别服务")", message: "服务器：\(pairing.address)\n请确认这是你自己的服务器。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "使用此服务", style: .default) { [weak self] _ in
            guard let self, self.profiles?.selected == target else { return }
            guard !pairing.isExpired() else { self.status.text = "试验服务器配置已到期，请更新配对配置。"; return }
            if self.persist(pairing) { self.checkConnection(pairing, correct: false) }
        })
        present(alert, animated: true)
    }
    private func offerAWSPairing(_ pairing: BridgePairing, power: AWSPowerSwitch) {
        let alert = UIAlertController(title: "配对 AWS 云端", message: "服务器：\(pairing.address)\n同时保存 AWS 开机开关。请确认这是你自己的服务器。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self] _ in
            guard let self, var next = self.profiles else { return }
            next[.aws] = pairing
            next.awsPower = power
            do { try BridgePairingStore.save(next) } catch { self.status.text = error.localizedDescription; return }
            self.profiles = next
            self.powerURL.text = power.url; self.powerToken.text = power.token
            if next.selected == .aws { self.showPairing(pairing) }
            self.status.text = "AWS 云端已配对，开机开关已保存。"
            self.sendPower("status")
        })
        present(alert, animated: true)
    }

    private func connect(correct: Bool) {
        guard let pairing = savePairing() else { return }
        checkConnection(pairing, correct: correct)
    }

    private func checkConnection(_ pairing: BridgePairing, correct: Bool) {
        let request = UUID(); connectionRequest = request
        let title = profiles?.selected.title ?? "识别服务"
        status.text = "正在连接…"
        BridgeClient.request(pairing: pairing, text: correct ? editor.text : nil) { [weak self] result in
            guard let self, self.connectionRequest == request else { return }
            switch result {
            case .success(let reply):
                let ready = reply.voice_enabled == true && reply.asr_ready == true
                self.status.text = "\(title) · \(ready ? "已就绪" : "语音服务未就绪")\n词库：\(reply.version ?? "未知") · 词条：\(reply.terms ?? 0)"
                if correct, let text = reply.text { self.editor.text = text }
                if !correct { self.beginAutomaticSessionIfNeeded() }
            case .failure(let error): self.status.text = "\(title) · \(error.localizedDescription)"
            }
        }
    }
    private func savePairing() -> BridgePairing? {
        let rawAddress = (address.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let t = (token.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let endpoint = BridgeEndpoint(address: rawAddress) else {
            status.text = BridgeError.invalidAddress.localizedDescription; return nil
        }
        let current = BridgePairingStore.activePairing()
        let expiry = current?.address == endpoint.normalizedAddress ? current?.expires : nil
        guard let pairing = BridgePairing(address: endpoint.normalizedAddress, token: t, expires: expiry) else {
            status.text = BridgeError.invalidToken.localizedDescription; return nil
        }
        return persist(pairing) ? pairing : nil
    }

    private func persist(_ pairing: BridgePairing) -> Bool {
        let previous = BridgePairingStore.activePairing()
        do {
            if var next = profiles {
                next[next.selected] = pairing
                try BridgePairingStore.save(next)
                profiles = next
            } else {
                guard !BridgePairingStore.hasUsedSharedProfiles else { throw BridgePairingStore.StoreError.unavailable }
                pairing.saveLegacy()
            }
        } catch { status.text = error.localizedDescription; return false }
        if previous != pairing {
            voice.stop(message: "连接配置已更新，正在准备新的语音会话。")
            autoStartPolicy.configurationChanged()
            connectionRequest = UUID()
        }
        showPairing(pairing)
        return true
    }

    private func loadBridgeProfiles() {
        do {
            if let saved = try BridgePairingStore.load() {
                profiles = saved
            } else {
                let initial = BridgeProfiles(legacy: BridgePairing.legacy())
                try BridgePairingStore.save(initial)
                profiles = initial
            }
            bridgeTarget.selectedSegmentIndex = BridgeTarget.allCases.firstIndex(of: profiles?.selected ?? .aws) ?? 0
            showPairing(profiles?.active)
            if profiles?.active?.isExpired() == true {
                status.text = "试验服务器配置已到期，请更新配对配置。"
            } else if let pairing = profiles?.active, let target = profiles?.selected {
                status.text = "\(target.title) · 已配对 \(pairing.address)"
            }
        } catch {
            bridgeTarget.isEnabled = false
            showPairing(BridgePairingStore.activePairing())
            bridgeSwitchStatus.text = "一键切换不可用。\(error.localizedDescription)"
            bridgeSwitchStatus.isHidden = false
        }
    }

    @objc private func bridgeTargetChanged() {
        let index = bridgeTarget.selectedSegmentIndex
        guard var next = profiles, BridgeTarget.allCases.indices.contains(index) else { return }
        view.endEditing(true)
        let previous = next.selected
        next.selected = BridgeTarget.allCases[index]
        guard BridgePairingStore.keyboardReady else {
            bridgeTarget.selectedSegmentIndex = BridgeTarget.allCases.firstIndex(of: previous) ?? 0
            status.text = "请先开启键盘的完全访问并打开一次 SayKey 键盘。若仍无法切换，请检查签名。"
            return
        }
        do {
            try BridgePairingStore.save(next)
        } catch {
            bridgeTarget.selectedSegmentIndex = BridgeTarget.allCases.firstIndex(of: previous) ?? 0
            status.text = error.localizedDescription
            return
        }
        profiles = next
        connectionRequest = UUID()
        AWSFallbackState.inUse = false
        voice.stop(message: "已选择\(next.selected.title)。")
        autoStartPolicy.configurationChanged()
        showPairing(next.active)
        if let pairing = next.active { checkConnection(pairing, correct: false) }
        else { status.text = "\(next.selected.title)尚未配对。请输入地址和配对码，或扫描配对二维码。" }
    }

    private func showPairing(_ pairing: BridgePairing?) {
        // Nothing saved for the home computer yet: start from its usual address,
        // so only the pairing token has to be typed.
        let selected = profiles?.selected ?? .home
        address.text = pairing?.address ?? (selected == .home ? BridgeTarget.defaultHomeAddress : nil)
        token.text = pairing?.token
    }

    private func openSideStoreUpdate() {
        view.endEditing(true)
        guard let url = SideStoreUpdateLink.make() else {
            updateStatus.text = "无法生成更新链接。"
            return
        }
        UIApplication.shared.open(url) { [weak self] opened in
            self?.updateStatus.text = opened
                ? "已打开 SideStore，请在那里确认安装。"
                : "无法打开 SideStore，请先完成 SideStore 的首次设置。"
        }
    }
}
