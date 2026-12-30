import Cocoa

// MARK: - 配置
let carW: CGFloat = 1920
let carH: CGFloat = 1200

func findPython() -> String? {
    let candidates = [
        "/usr/bin/python3",
        "/Library/Frameworks/Python.framework/Versions/3.10/bin/python3",
        "/Library/Frameworks/Python.framework/Versions/3.9/bin/python3",
        "/opt/homebrew/bin/python3",
        "/usr/local/bin/python3",
    ]
    for c in candidates where FileManager.default.isExecutableFile(atPath: c) { return c }
    return nil
}

// MARK: - 画面视图（等比显示 + 点击/滑动）
final class ScreenView: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }
    var onTap: ((Int, Int) -> Void)?
    var onSwipe: ((Int, Int, Int, Int) -> Void)?
    private var downPoint: NSPoint?
    private var lastAction = Date.distantPast
    private var rippleAt: NSPoint?
    private var rippleTime = Date.distantPast
    private var swipeFrom: NSPoint?
    private var swipeTo: NSPoint?
    private var swipeTime = Date.distantPast
    var statusText: String = "" { didSet { needsDisplay = true } }
    var connected: Bool = false { didSet { needsDisplay = true } }
    private var cursorPoint: NSPoint?
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }
    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        cursorPoint = imageRect().contains(p) ? p : nil
        needsDisplay = true
    }
    override func mouseExited(with event: NSEvent) { cursorPoint = nil; needsDisplay = true }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }

    private func imageRect() -> NSRect {
        let b = bounds
        guard b.width > 0 && b.height > 0 else { return .zero }
        let r = carW / carH
        var w = b.width
        var h = w / r
        if h > b.height { h = b.height; w = h * r }
        return NSRect(x: (b.width - w) / 2, y: (b.height - h) / 2, width: w, height: h)
    }

    private func carPoint(_ p: NSPoint) -> (Int, Int, NSPoint) {
        let r = imageRect()
        let nx = max(0, min(1, (p.x - r.minX) / r.width))
        let ny = max(0, min(1, (p.y - r.minY) / r.height))
        let cx = Int((nx * carW).rounded())
        let cy = Int((ny * carH).rounded())
        let sp = NSPoint(x: r.minX + nx * r.width, y: r.minY + ny * r.height)
        return (max(0, min(1919, cx)), max(0, min(1199, cy)), sp)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedRed: 0.02, green: 0.025, blue: 0.035, alpha: 1).setFill()
        bounds.fill()
        let r = imageRect()
        if r.width > 4 {
            let path = NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14)
            NSColor.black.setFill()
            path.fill()
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            if let img = image {
                img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            } else {
                // 空画面：提示
                let title = NSAttributedString(string: statusText.isEmpty ? "正在连接车机屏幕…" : statusText, attributes: [
                    .font: NSFont.systemFont(ofSize: 17, weight: .semibold),
                    .foregroundColor: NSColor(calibratedWhite: 0.88, alpha: 1),
                ])
                let sz = title.size()
                title.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2))
            }
            NSGraphicsContext.restoreGraphicsState()
            NSColor(calibratedWhite: 0.16, alpha: 1).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        // 滑动轨迹
        if let a = swipeFrom, let b = swipeTo, Date().timeIntervalSince(swipeTime) < 0.45 {
            let p = NSBezierPath()
            p.move(to: a); p.line(to: b)
            NSColor(calibratedRed: 0.91, green: 0.13, blue: 0.15, alpha: 0.85).setStroke()
            p.lineWidth = 3
            p.lineCapStyle = .round
            p.stroke()
        }
        // 点击涟漪
        if let c = rippleAt, Date().timeIntervalSince(rippleTime) < 0.45 {
            let t = CGFloat(Date().timeIntervalSince(rippleTime) / 0.45)
            let rad = 8 + t * 26
            let p = NSBezierPath(ovalIn: NSRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2))
            NSColor(calibratedWhite: 1, alpha: 0.8 * (1 - t)).setStroke()
            p.lineWidth = 2
            p.stroke()
        }
        // 左下角操作提示
        if image != nil {
            let hint = NSAttributedString(string: "  单击 = 点击车机    ·    按住拖动 = 滑动  ", attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: NSColor(calibratedWhite: 0.85, alpha: 1),
            ])
            let hs = hint.size()
            let hr = NSRect(x: r.minX + 12, y: r.maxY - hs.height - 22, width: hs.width + 4, height: hs.height + 6)
            NSColor(calibratedWhite: 0.03, alpha: 0.62).setFill()
            NSBezierPath(roundedRect: hr, xRadius: 9, yRadius: 9).fill()
            hint.draw(at: NSPoint(x: hr.minX + 2, y: hr.minY + 3))
        }
        // 虚拟鼠标指针（软件光标，显示当前指向车机的落点）
        if let cp = cursorPoint, image != nil {
            let ring = NSBezierPath(ovalIn: NSRect(x: cp.x - 7, y: cp.y - 7, width: 14, height: 14))
            NSColor(calibratedWhite: 0, alpha: 0.55).setFill(); ring.fill()
            NSColor(calibratedWhite: 1, alpha: 0.95).setStroke(); ring.lineWidth = 1.6; ring.stroke()
            let dot = NSBezierPath(ovalIn: NSRect(x: cp.x - 2, y: cp.y - 2, width: 4, height: 4))
            NSColor(calibratedRed: 0.91, green: 0.13, blue: 0.15, alpha: 1).setFill(); dot.fill()
        }
        // 定时重绘动画
        if rippleAt != nil || swipeFrom != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.needsDisplay = true }
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        if imageRect().contains(p) { downPoint = p }
    }

    override func mouseUp(with event: NSEvent) {
        guard let d = downPoint else { return }
        downPoint = nil
        let up = convert(event.locationInWindow, from: nil)
        let r = imageRect()
        if !r.contains(up) && !r.contains(d) { return }
        let (cx, cy, sp) = carPoint(up)
        let (dx, dy, dp) = carPoint(d)
        let dist = hypot(sp.x - dp.x, sp.y - dp.y)
        let now = Date()
        if dist > 16 {
            swipeFrom = dp; swipeTo = sp; swipeTime = now
            onSwipe?(dx, dy, cx, cy)
        } else {
            rippleAt = sp; rippleTime = now
            onTap?(cx, cy)
        }
        needsDisplay = true
    }
}

// MARK: - 主控制器
final class AppController: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var screenView: ScreenView!
    var statusDot: NSView!
    var statusLabel: NSTextField!
    var wakeBtn: NSButton!
    var refreshBtn: NSButton!
    var fullBtn: NSButton!
    var settingsBtn: NSButton!
    var proc: Process?
    var baseURL: String = ""
    var token: String = ""
    var host: String = ""
    var polling = false
    var timer: Timer?
    var failCount = 0
    var curWidth = 1024

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupUI()
        startServer()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        proc?.terminate()
    }

    // ---- UI ----
    func makeButton(_ title: String, _ action: Selector, accent: Bool = false, symbol: String = "") -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        b.isBordered = true
        if accent {
            b.bezelColor = NSColor(calibratedRed: 0.88, green: 0.13, blue: 0.16, alpha: 1)
            b.contentTintColor = .white
        }
        if #available(macOS 11.0, *), !symbol.isEmpty, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            b.image = img
            b.imagePosition = .imageLeading
        }
        b.font = NSFont.systemFont(ofSize: 13, weight: accent ? .semibold : .regular)
        return b
    }

    func setupUI() {
        let size = NSSize(width: 1220, height: 860)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Tesla 远程控制"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 860, height: 620)
        window.backgroundColor = NSColor(calibratedRed: 0.035, green: 0.045, blue: 0.06, alpha: 1)
        window.isMovableByWindowBackground = true
        window.center()

        let root = NSView(frame: NSRect(origin: .zero, size: size))
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(calibratedRed: 0.035, green: 0.045, blue: 0.06, alpha: 1).cgColor

        // 顶部栏
        statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.layer?.backgroundColor = NSColor(calibratedRed: 1, green: 0.69, blue: 0.13, alpha: 1).cgColor

        statusLabel = NSTextField(labelWithString: "正在连接车机…")
        statusLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        statusLabel.textColor = NSColor(calibratedWhite: 0.66, alpha: 1)
        statusLabel.lineBreakMode = .byTruncatingTail

        wakeBtn = makeButton("点亮屏幕", #selector(onWake), accent: true, symbol: "sun.max")
        refreshBtn = makeButton("刷新", #selector(onRefresh), symbol: "arrow.clockwise")
        fullBtn = makeButton("全屏", #selector(onFullScreen), symbol: "arrow.up.left.and.arrow.down.right")
        settingsBtn = makeButton("设置", #selector(onSettings), symbol: "gearshape")

        for v in [statusDot!, statusLabel!, wakeBtn!, refreshBtn!, fullBtn!, settingsBtn!] { root.addSubview(v) }
        _ = root

        // 自定义布局容器
        let container = LayoutView(frame: NSRect(origin: .zero, size: size))
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        container.onLayout = { [weak self] in self?.layout(in: $0) }
        window.contentView = container
        container.addSubview(statusDot)
        container.addSubview(statusLabel)
        container.addSubview(wakeBtn)
        container.addSubview(refreshBtn)
        container.addSubview(fullBtn)
        container.addSubview(settingsBtn)

        screenView = ScreenView(frame: .zero)
        container.addSubview(screenView)
        screenView.onTap = { [weak self] x, y in self?.tap(x: x, y: y, x2: nil, y2: nil) }
        screenView.onSwipe = { [weak self] x1, y1, x2, y2 in self?.tap(x: x1, y: y1, x2: x2, y2: y2) }

        window.contentView = container
        container.onLayout?(container)
        window.acceptsMouseMovedEvents = true
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func layout(in root: NSView) {
        let W = root.bounds.width, H = root.bounds.height
        let topY = root.isFlipped ? 12.0 : H - 40.0
        _ = topY
        // 使用非翻转坐标：顶栏位于 y = H - 48 .. H-10
        let barY = H - 46
        var x: CGFloat = 18
        statusDot.frame = NSRect(x: x, y: barY + 14, width: 8, height: 8)
        x += 16
        let bw = settingsBtn.intrinsicContentSize.width + 20
        let fw = fullBtn.intrinsicContentSize.width + 20
        let rw = refreshBtn.intrinsicContentSize.width + 20
        let ww = wakeBtn.intrinsicContentSize.width + 22
        let rightEdge = W - 18
        settingsBtn.frame = NSRect(x: rightEdge - bw, y: barY, width: bw, height: 30)
        fullBtn.frame = NSRect(x: settingsBtn.frame.minX - 8 - fw, y: barY, width: fw, height: 30)
        refreshBtn.frame = NSRect(x: fullBtn.frame.minX - 8 - rw, y: barY, width: rw, height: 30)
        wakeBtn.frame = NSRect(x: refreshBtn.frame.minX - 10 - ww, y: barY, width: ww, height: 30)
        let labelW = max(80, wakeBtn.frame.minX - 10 - x)
        statusLabel.frame = NSRect(x: x, y: barY + 6, width: labelW, height: 18)

        let topPad: CGFloat = 58
        let bottomPad: CGFloat = 34
        screenView.frame = NSRect(x: 18, y: bottomPad, width: W - 36, height: max(100, H - topPad - bottomPad))

        let hint = NSTextField(labelWithString: "单击 = 点击车机屏幕    ·    按住拖动 = 滑动    ·    黑屏时点「点亮屏幕」")
        hint.font = NSFont.systemFont(ofSize: 11.5)
        hint.textColor = NSColor(calibratedWhite: 0.5, alpha: 1)
        hint.alignment = .center
        hint.tag = 991
        if let old = root.viewWithTag(991) { old.removeFromSuperview() }
        hint.frame = NSRect(x: 18, y: 8, width: W - 36, height: 16)
        hint.autoresizingMask = [.width]
        root.addSubview(hint)
    }

    func setStatus(_ text: String, color: NSColor) {
        statusLabel.stringValue = text
        statusDot.layer?.backgroundColor = color.cgColor
    }

    // ---- 本地服务 ----
    func startServer() {
        guard let py = findPython() else {
            setStatus("未找到 Python 3", color: .systemRed)
            return
        }
        guard let res = Bundle.main.resourcePath else { return }
        let appDir = res + "/app"
        let script = appDir + "/server.py"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: py)
        p.arguments = ["-u", script, "--no-browser"]
        p.currentDirectoryURL = URL(fileURLWithPath: appDir)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        env["PYTHONUNBUFFERED"] = "1"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        var buf = ""
        pipe.fileHandleForReading.readabilityHandler = { [weak self] fh in
            let d = fh.availableData
            if d.isEmpty { return }
            if let s = String(data: d, encoding: .utf8) {
                buf += s
                if let r = buf.range(of: "http://127.0.0.1:[0-9]+", options: .regularExpression),
                   let self = self, self.baseURL.isEmpty {
                    let url = String(buf[r])
                    DispatchQueue.main.async {
                        self.baseURL = url
                        self.connect()
                    }
                }
            }
        }
        do {
            try p.run()
            proc = p
        } catch {
            setStatus("本地服务启动失败", color: .systemRed)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self = self else { return }
            if self.baseURL.isEmpty { self.setStatus("本地服务未响应", color: .systemRed) }
        }
    }

    func connect() {
        getStatus { ok in
            if ok {
                DispatchQueue.main.async {
                    self.screenView.connected = true
                    self.wake(silent: true)
                    self.fetchFrame()
                    self.timer = Timer.scheduledTimer(withTimeInterval: 6, repeats: true) { [weak self] _ in self?.refreshStatusOnly() }
                }
            } else {
                self.setStatus("连接失败，正在重试…", color: .systemOrange)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.connect() }
            }
        }
    }

    func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, completion: @escaping (Data?, Int) -> Void) {
        guard let url = URL(string: baseURL + path), !baseURL.isEmpty else { completion(nil, 0); return }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = 25
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: "X-Tesla-Remote-Token") }
        if let b = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: b)
        }
        URLSession.shared.dataTask(with: req) { data, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            completion(err == nil ? data : nil, code)
        }.resume()
    }

    func getStatus(_ completion: @escaping (Bool) -> Void) {
        request("/api/status") { data, code in
            guard let data = data, code == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(false); return
            }
            let ok = (obj["connected"] as? Bool) ?? false
            let h = (obj["host"] as? String) ?? ""
            let t = (obj["token"] as? String) ?? ""
            let w = (obj["width"] as? Int) ?? 1024
            DispatchQueue.main.async {
                self.host = h
                self.token = t
                self.curWidth = w
                if ok {
                    self.setStatus("已连接 · " + h, color: NSColor(calibratedRed: 0.18, green: 0.83, blue: 0.65, alpha: 1))
                } else {
                    self.setStatus("车机离线 · " + h, color: NSColor(calibratedRed: 1, green: 0.25, blue: 0.28, alpha: 1))
                }
            }
            completion(ok)
        }
    }

    func refreshStatusOnly() {
        getStatus { _ in }
    }

    func fetchFrame() {
        if polling || baseURL.isEmpty { return }
        polling = true
        request("/api/screen") { data, code in
            DispatchQueue.main.async {
                self.polling = false
                if code == 200, let data = data, let img = NSImage(data: data) {
                    self.failCount = 0
                    self.screenView.statusText = ""
                    self.screenView.image = img
                    self.setStatus("已连接 · " + (self.host.isEmpty ? "车机" : self.host), color: NSColor(calibratedRed: 0.18, green: 0.83, blue: 0.65, alpha: 1))
                } else {
                    self.failCount += 1
                    if self.failCount <= 2 || self.failCount % 10 == 0 {
                        var msg = "暂时拿不到车机画面"
                        if let d = data, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let e = j["error"] as? String { msg = e }
                        self.setStatus(msg, color: NSColor(calibratedRed: 1, green: 0.69, blue: 0.13, alpha: 1))
                        if self.screenView.image == nil { self.screenView.statusText = msg }
                        if self.failCount == 2 { self.refreshStatusOnly() }
                    }
                }
                self.scheduleNext()
            }
        }
    }

    func scheduleNext() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            guard let self = self, self.window.isVisible else { return }
            self.fetchFrame()
        }
    }

    // ---- 操作 ----
    @objc func onWake() { wake(silent: false) }
    func wake(silent: Bool) {
        request("/api/wake", method: "POST", body: [:]) { data, code in
            DispatchQueue.main.async {
                if code == 200 {
                    if !silent { self.setStatus("已点亮屏幕", color: NSColor(calibratedRed: 0.18, green: 0.83, blue: 0.65, alpha: 1)) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.fetchFrame() }
                } else if !silent {
                    var msg = "点亮失败"
                    if let d = data, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let e = j["error"] as? String { msg = e }
                    self.setStatus(msg, color: NSColor(calibratedRed: 1, green: 0.25, blue: 0.28, alpha: 1))
                }
            }
        }
    }

    @objc func onRefresh() { fetchFrame() }

    @objc func onFullScreen() {
        if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) } else { window.toggleFullScreen(nil) }
    }

    func tap(x: Int, y: Int, x2: Int?, y2: Int?) {
        var body: [String: Any] = ["x": x, "y": y]
        if let x2 = x2, let y2 = y2 { body["x2"] = x2; body["y2"] = y2 }
        request("/api/tap", method: "POST", body: body) { data, code in
            DispatchQueue.main.async {
                if code != 200 {
                    var msg = "操作失败"
                    if let d = data, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let e = j["error"] as? String { msg = e }
                    self.setStatus(msg, color: NSColor(calibratedRed: 1, green: 0.25, blue: 0.28, alpha: 1))
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) { self.fetchFrame() }
            }
        }
    }

    @objc func onSettings() {
        let alert = NSAlert()
        alert.messageText = "连接与画面设置"
        alert.informativeText = "通过 Tailscale SSH 连接车机（root 用户）。车机地址留空 = 自动查找在线车机节点。\n车机若通过中继（DERP）连接，分辨率越高画面越清晰但帧率越低。"
        alert.addButton(withTitle: "保存并应用")
        alert.addButton(withTitle: "取消")
        let acc = NSView(frame: NSRect(x: 0, y: 0, width: 330, height: 104))
        let hl = NSTextField(labelWithString: "车机地址（Tailscale IP，留空自动检测）")
        hl.frame = NSRect(x: 0, y: 84, width: 330, height: 16); hl.font = NSFont.systemFont(ofSize: 11.5); hl.textColor = .secondaryLabelColor
        let field = NSTextField(frame: NSRect(x: 0, y: 58, width: 330, height: 24))
        field.stringValue = host
        field.placeholderString = "例如 100.119.94.63"
        let rl = NSTextField(labelWithString: "画面分辨率")
        rl.frame = NSRect(x: 0, y: 34, width: 330, height: 16); rl.font = NSFont.systemFont(ofSize: 11.5); rl.textColor = .secondaryLabelColor
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 2, width: 330, height: 26), pullsDown: false)
        let opts: [(String, Int)] = [("流畅 · 960×600", 960), ("标准 · 1024×640（推荐）", 1024), ("清晰 · 1152×720", 1152), ("高清 · 1280×800", 1280), ("超清 · 1600×1000", 1600), ("原画 · 1920×1200", 1920)]
        for (title, w) in opts { popup.addItem(withTitle: title); popup.lastItem?.tag = w }
        if let idx = opts.firstIndex(where: { $0.1 == curWidth }) { popup.selectItem(at: idx) }
        else { popup.selectItem(at: 1) }
        acc.addSubview(hl); acc.addSubview(field); acc.addSubview(rl); acc.addSubview(popup)
        alert.accessoryView = acc
        alert.window.initialFirstResponder = field
        let resp = alert.runModal()
        if resp == .alertFirstButtonReturn {
            let h = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let w = popup.selectedItem?.tag ?? 1024
            request("/api/config", method: "POST", body: ["host": h, "width": w]) { _, _ in
                DispatchQueue.main.async {
                    self.failCount = 0
                    self.curWidth = w
                    self.connect()
                }
            }
        }
    }
}

// MARK: - 布局容器
final class LayoutView: NSView {
    var onLayout: ((NSView) -> Void)?
    override func layout() {
        super.layout()
        onLayout?(self)
    }
}

// MARK: - 启动
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let mainMenu = NSMenu()
let appItem = NSMenuItem()
mainMenu.addItem(appItem)
let appMenu = NSMenu()
appMenu.addItem(NSMenuItem(title: "关于 Tesla 远程控制", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""))
appMenu.addItem(NSMenuItem.separator())
appMenu.addItem(NSMenuItem(title: "退出 Tesla 远程控制", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
appItem.submenu = appMenu
app.mainMenu = mainMenu
let controller = AppController()
app.delegate = controller
app.run()
