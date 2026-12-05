import AppKit
import AVFoundation
import RezmithCore

/// Draws an image scaled with nearest-neighbour sampling over a checkerboard.
final class PixelImageView: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }
    var checkerboard = true
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if checkerboard {
            let s: CGFloat = 8
            NSColor(white: 1, alpha: 1).setFill(); bounds.fill()
            NSColor(white: 0.85, alpha: 1).setFill()
            var y: CGFloat = 0
            var row = 0
            while y < bounds.height {
                var x: CGFloat = (row % 2 == 0) ? 0 : s
                while x < bounds.width { NSRect(x: x, y: y, width: s, height: s).intersection(bounds).fill(); x += 2 * s }
                y += s; row += 1
            }
        }
        guard let img = image else { return }
        NSGraphicsContext.current?.imageInterpolation = .none
        img.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSNumber(value: NSImageInterpolation.none.rawValue)])
    }
}

/// Shows one or more images (bitmap, icon group, png ...) with captions, a zoom slider, and animation/media playback.
final class ImageViewer: NSView {
    private let scroll = NSScrollView()
    private let canvas = FlippedView()
    private let slider = NSSlider(value: 1, minValue: 0.25, maxValue: 8, target: nil, action: nil)
    private let zoomLabel = NSTextField(labelWithString: "100%")
    private let playButton = NSButton(title: "Play", target: nil, action: nil)
    private let stopButton = NSButton(title: "Stop", target: nil, action: nil)
    private let infoLabel = NSTextField(labelWithString: "")
    private var images: [DisplayImage] = []
    private var frames: [NSImage] = []
    private var frameDelays: [Double] = []
    private var frameIndex = 0
    private var timer: Timer?
    private var audio: AVAudioPlayer?
    private var midi: AVMIDIPlayer?
    private var mediaData: [UInt8] = []
    private var mediaKind: ImageKind?
    private var animView: PixelImageView?

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = canvas
        scroll.drawsBackground = true
        scroll.backgroundColor = .windowBackgroundColor
        slider.target = self; slider.action = #selector(zoomChanged)
        slider.controlSize = .small
        zoomLabel.font = .systemFont(ofSize: 11)
        playButton.target = self; playButton.action = #selector(play)
        stopButton.target = self; stopButton.action = #selector(stop)
        playButton.bezelStyle = .rounded; stopButton.bezelStyle = .rounded
        infoLabel.font = .systemFont(ofSize: 11)
        infoLabel.textColor = .secondaryLabelColor
        let bar = NSStackView(views: [playButton, stopButton, infoLabel, NSView(), NSTextField(labelWithString: "Scale:"), slider, zoomLabel])
        bar.orientation = .horizontal
        bar.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        for v in [scroll, bar] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.bottomAnchor.constraint(equalTo: bar.topAnchor),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor), bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor), slider.widthAnchor.constraint(equalToConstant: 140),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    var zoom: CGFloat { CGFloat(slider.doubleValue) }

    func clear() {
        stop()
        images = []; frames = []; frameDelays = []; mediaData = []; mediaKind = nil; animView = nil
        canvas.subviews.forEach { $0.removeFromSuperview() }
        playButton.isHidden = true; stopButton.isHidden = true
        infoLabel.stringValue = ""
    }

    func show(images imgs: [DisplayImage], autoZoom: Bool = true) {
        clear()
        images = imgs
        if autoZoom {
            let maxDim = imgs.map { max($0.pixelSize.width, $0.pixelSize.height) }.max() ?? 64
            slider.doubleValue = maxDim <= 32 ? 2 : 1
        }
        if imgs.isEmpty { infoLabel.stringValue = "Unable to display this image" }
        layoutImages()
    }

    func show(animation frames: [NSImage], delays: [Double], caption: String) {
        clear()
        self.frames = frames
        self.frameDelays = delays
        let size = frames.first?.size ?? .zero
        images = [DisplayImage(image: frames[0], caption: caption, pixelSize: size)]
        slider.doubleValue = max(size.width, size.height) <= 32 ? 2 : 1
        layoutImages()
        playButton.isHidden = false; stopButton.isHidden = false
        play()
    }

    func show(media data: [UInt8], kind: ImageKind) {
        clear()
        mediaData = data
        mediaKind = kind
        playButton.isHidden = false; stopButton.isHidden = false
        let note = NSTextField(labelWithString: kind == .wav ? "WAVE audio (\(data.count) bytes)" :
                                    kind == .midi ? "MIDI sequence (\(data.count) bytes)" : "Audio (\(data.count) bytes)")
        note.font = .systemFont(ofSize: 14)
        note.frame = NSRect(x: 20, y: 20, width: 400, height: 24)
        canvas.addSubview(note)
        canvas.frame = NSRect(x: 0, y: 0, width: 500, height: 80)
        let icon = NSImageView(frame: NSRect(x: 20, y: 50, width: 48, height: 48))
        icon.image = NSImage(systemSymbolName: kind == .midi ? "pianokeys" : "waveform", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 40, weight: .regular)
        canvas.addSubview(icon)
        canvas.frame = NSRect(x: 0, y: 0, width: 500, height: 120)
    }

    @objc func zoomChanged() { layoutImages() }

    private func layoutImages() {
        zoomLabel.stringValue = "\(Int(zoom * 100))%"
        canvas.subviews.forEach { $0.removeFromSuperview() }
        var x: CGFloat = 16
        var rowY: CGFloat = 16
        var rowH: CGFloat = 0
        let maxW = max(scroll.contentSize.width, 300)
        var totalW: CGFloat = 0
        for (i, im) in images.enumerated() {
            let w = max(1, im.pixelSize.width * zoom), h = max(1, im.pixelSize.height * zoom)
            if x + w > maxW - 16 && x > 16 { x = 16; rowY += rowH + 30; rowH = 0 }
            let view: NSView
            if im.isAnimatedGIF {
                let iv = NSImageView(frame: NSRect(x: x, y: rowY, width: w, height: h))
                iv.image = im.image
                iv.animates = true
                iv.imageScaling = .scaleProportionallyUpOrDown
                view = iv
            } else {
                let pv = PixelImageView(frame: NSRect(x: x, y: rowY, width: w, height: h))
                pv.image = im.image
                view = pv
                if i == 0 && !frames.isEmpty { animView = pv }
            }
            view.toolTip = im.caption
            canvas.addSubview(view)
            let cap = NSTextField(labelWithString: im.caption)
            cap.font = .systemFont(ofSize: 10)
            cap.textColor = .secondaryLabelColor
            cap.sizeToFit()
            cap.frame.origin = NSPoint(x: x, y: rowY + h + 4)
            canvas.addSubview(cap)
            x += max(w, cap.frame.width) + 24
            rowH = max(rowH, h)
            totalW = max(totalW, x)
        }
        canvas.frame = NSRect(x: 0, y: 0, width: max(totalW + 16, scroll.contentSize.width), height: max(rowY + rowH + 40, scroll.contentSize.height))
    }

    override func layout() {
        super.layout()
        if !images.isEmpty && frames.isEmpty { layoutImages() }
    }

    @objc func play() {
        if !frames.isEmpty {
            timer?.invalidate()
            scheduleNextFrame()
            return
        }
        guard let k = mediaKind else { return }
        do {
            switch k {
            case .midi:
                midi = try AVMIDIPlayer(data: Data(mediaData), soundBankURL: nil)
                midi?.prepareToPlay()
                midi?.play(nil)
            default:
                audio = try AVAudioPlayer(data: Data(mediaData))
                audio?.play()
            }
        } catch {
            UI.alert("Unable to play this resource", info: error.localizedDescription)
        }
    }

    private func scheduleNextFrame() {
        guard !frames.isEmpty else { return }
        let delay = frameIndex < frameDelays.count ? frameDelays[frameIndex] : (frameDelays.first ?? 0.1)
        timer = Timer.scheduledTimer(withTimeInterval: max(0.016, delay), repeats: false) { [weak self] _ in
            guard let self = self, !self.frames.isEmpty else { return }
            self.frameIndex = (self.frameIndex + 1) % self.frames.count
            self.animView?.image = self.frames[self.frameIndex]
            self.scheduleNextFrame()
        }
    }

    @objc func stop() {
        timer?.invalidate(); timer = nil
        audio?.stop(); audio = nil
        midi?.stop(); midi = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() }
    }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }

enum Animations {
    /// Frames for an .ani resource.
    static func ani(_ data: [UInt8]) -> ([NSImage], [Double])? {
        guard let info = ImageUtil.parseANI(data) else { return nil }
        var frameImages: [NSImage] = []
        for f in info.frames {
            if let (isCur, imgs) = try? ImageUtil.parseIconFile(f), let first = imgs.max(by: { $0.width < $1.width }),
               let img = ImageFactory.iconImage(first.data, isCursor: false) {
                _ = isCur
                frameImages.append(img)
            } else if let img = NSImage(data: Data(f)) {
                frameImages.append(img)
            }
        }
        guard !frameImages.isEmpty else { return nil }
        var seq = info.sequence.isEmpty ? Array(0..<frameImages.count) : info.sequence
        seq = seq.filter { $0 < frameImages.count }
        if seq.isEmpty { seq = Array(0..<frameImages.count) }
        let frames = seq.map { frameImages[$0] }
        let delays = seq.indices.map { i -> Double in
            let j = i < info.rates.count ? info.rates[i] : info.defaultRate
            return Double(max(1, j)) / 60.0
        }
        return (frames, delays)
    }

    static func avi(_ data: [UInt8]) -> ([NSImage], [Double], String)? {
        guard let clip = AVIClip.decode(data) else { return nil }
        let frames = clip.frames.compactMap { $0.nsImage }
        guard !frames.isEmpty else { return nil }
        let d = Double(clip.microSecPerFrame) / 1_000_000
        return (frames, Array(repeating: d, count: frames.count), "AVI \(clip.width) x \(clip.height), \(frames.count) frames")
    }
}
