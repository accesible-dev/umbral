// SPDX-License-Identifier: MIT
import AppKit
import UmbralCore

/// Ventana "Windows – <nombre>": recibe el teclado para Windows y muestra
/// una imagen de la pantalla (actualizada una vez por segundo) para
/// quien pueda verla.
@MainActor
final class ConsoleWindowController: NSWindowController, NSWindowDelegate {
    let machine: MachineController
    let captureView: KeyCaptureView
    private let statusLabel = NSTextField(labelWithString: "")
    /// Botón accesible para capturar el teclado sin depender del atajo
    /// (algunas conexiones remotas o teclados no envían Control-Comando-E).
    private lazy var captureButton = NSButton(title: L10n.tr("console.captureButton"), target: self, action: #selector(captureFromButton))
    private let imageView = NSImageView()
    private var refreshTimer: Timer?
    private let shotURL: URL
    var onClose: (() -> Void)?

    init(machine: MachineController) {
        self.machine = machine
        self.captureView = KeyCaptureView(frame: .zero)
        self.shotURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("umbral-\(machine.id.uuidString.prefix(8)).ppm")

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1024, height: 700),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = L10n.tr("console.title %@", machine.name)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.setFrameAutosaveName("UmbralConsole-\(machine.id.uuidString)")
        super.init(window: window)
        window.delegate = self
        buildContent()
        captureView.machine = machine
        captureView.onCaptureChanged = { [weak self] captured in self?.captureChanged(captured) }
        captureView.onFocusLost = {
            Announcer.shared.say(L10n.tr("console.lostFocus"), kind: .warning)
        }
        captureChanged(false)
        window.initialFirstResponder = captureView
        startRefreshing()
        if Preferences.shared.captureOnConsoleOpen {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.captureView.capture()
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    private var normalTop = NSLayoutConstraint()
    private var fullScreenTop = NSLayoutConstraint()

    /// En pantalla completa la imagen de Windows ocupa toda la pantalla: se
    /// oculta la barra de estado y la imagen se estira hasta los bordes (sin
    /// franjas negras aunque la proporción no coincida exactamente).
    private func setFullScreenLayout(_ full: Bool) {
        statusLabel.isHidden = full
        captureButton.isHidden = full || captureView.isCaptured
        normalTop.isActive = !full
        fullScreenTop.isActive = full
        imageView.imageScaling = full ? .scaleAxesIndependently : .scaleProportionallyUpOrDown
        captureView.fillsWholeView = full
    }

    func windowWillEnterFullScreen(_ notification: Notification) { setFullScreenLayout(true) }
    func windowWillExitFullScreen(_ notification: Notification) { setFullScreenLayout(false) }

    private func buildContent() {
        guard let content = window?.contentView else { return }
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3
        statusLabel.setAccessibilityRole(.staticText)

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.setAccessibilityLabel(L10n.tr("console.image"))
        imageView.setAccessibilityElement(false) // No aporta a VoiceOver; la imagen es para ayuda visual.

        captureView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(statusLabel)
        captureButton.translatesAutoresizingMaskIntoConstraints = false
        captureButton.bezelStyle = .rounded
        captureButton.setAccessibilityHelp(L10n.tr("console.captureButton.help"))
        content.addSubview(captureButton)
        content.addSubview(captureView)
        captureView.addSubview(imageView)

        normalTop = captureView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 8)
        fullScreenTop = captureView.topAnchor.constraint(equalTo: content.topAnchor)
        NSLayoutConstraint.activate([
            statusLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: captureButton.leadingAnchor, constant: -10),
            captureButton.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor),
            captureButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            normalTop,
            captureView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            captureView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            captureView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            imageView.topAnchor.constraint(equalTo: captureView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: captureView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: captureView.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: captureView.bottomAnchor)
        ])
    }

    @objc private func captureFromButton() {
        captureView.capture()
    }

    /// Captura el teclado (desde el menú Máquina o el botón).
    func captureKeyboard() {
        window?.makeKeyAndOrderFront(nil)
        captureView.capture()
    }

    private func captureChanged(_ captured: Bool) {
        captureButton.isHidden = captured
        let prefs = Preferences.shared
        let text: String
        if captured {
            text = L10n.tr("console.status.captured %@", prefs.releaseChord.spokenName)
        } else {
            text = L10n.tr("console.status.released %@", prefs.captureChord.spokenName)
        }
        statusLabel.stringValue = text
        captureView.setAccessibilityValue(captured ? L10n.tr("console.value.captured") : L10n.tr("console.value.released"))
    }

    /// La imagen se pide cada segundo, pero solo se captura según la
    /// preferencia: cada captura detiene QEMU un instante (y el sonido).
    private var lastShot = Date.distantPast

    private func startRefreshing() {
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard let every = Preferences.shared.effectiveScreenRefresh else {
                    if self.imageView.image != nil { self.imageView.image = nil }
                    return
                }
                guard Date().timeIntervalSince(self.lastShot) >= every - 0.1 else { return }
                self.lastShot = Date()
                await self.refreshImage()
            }
        }
    }

    private func refreshImage() async {
        guard let window, window.isVisible, window.occlusionState.contains(.visible),
              machine.isRunning, machine.config.displayMode == .umbralConsole else { return }
        do {
            try await machine.screenshot(to: shotURL)
            let cg = try PPMImage.cgImage(contentsOf: shotURL)
            let size = NSSize(width: cg.width, height: cg.height)
            imageView.image = NSImage(cgImage: cg, size: size)
            captureView.guestScreenSize = size
        } catch {
            // Sin imagen (por ejemplo, durante un reinicio): no es un error para el usuario.
        }
    }

    func machineStopped() {
        captureView.release(announce: false)
        statusLabel.stringValue = L10n.tr("console.status.stopped")
        captureButton.isHidden = true
        imageView.image = nil
    }

    /// La máquina se volvió a encender con la consola ya abierta.
    func machineStarted() {
        captureChanged(captureView.isCaptured)
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        // Otra ventana tomó el teclado: se sueltan todas las teclas para que
        // ninguna quede "pulsada" dentro de Windows.
        if captureView.isCaptured {
            captureView.release(announce: false)
            captureView.releasedByFocusLoss = true
            Announcer.shared.say(L10n.tr("console.lostFocus"), kind: .warning)
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // Al volver a la ventana de Windows, el teclado vuelve a Windows si
        // se perdió sin pedirlo.
        guard captureView.releasedByFocusLoss, Preferences.shared.recaptureOnReturn,
              machine.isRunning else { return }
        // Se espera a que macOS termine de cambiar de ventana.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.window?.isKeyWindow == true, self.captureView.releasedByFocusLoss else { return }
            self.captureView.capture()
        }
    }

    func windowWillClose(_ notification: Notification) {
        captureView.release(announce: false)
        refreshTimer?.invalidate()
        refreshTimer = nil
        try? FileManager.default.removeItem(at: shotURL)
        onClose?()
    }
}
