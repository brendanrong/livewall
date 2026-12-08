import Cocoa
import AVFoundation

final class VideoWallpaperView: NSView {
    /// Nil while a still image is showing.
    private var player: AVQueuePlayer?
    /// Whatever is on screen: an AVPlayerLayer for video, a plain layer
    /// holding the picture for a still.
    private var contentLayer: CALayer?
    private var looper: AVPlayerLooper?

    /// References to a fade-out that hasn't finished yet. Held so a
    /// follow-up `play()` arriving mid-fade can tear them down instead
    /// of stacking pipelines and stomping the completion handler.
    private var fadingOutLayer: CALayer?
    private var fadingOutPlayer: AVQueuePlayer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        let root = CALayer()
        root.backgroundColor = NSColor.black.cgColor
        layer = root
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    /// Start showing `url`, a video or a still image. If `fade` is true,
    /// the existing layer fades out while the new one fades in (~0.6s),
    /// giving a cross-fade between rotated wallpapers.
    func play(url: URL, muted: Bool, fade: Bool = false) {
        // If a previous cross-fade hasn't completed, snap it to its end state now.
        // Without this, rapid play() calls stack pipelines, stomp each other's
        // completion handlers, and can leak AVPlayer/AVPlayerLooper instances.
        finishPendingFade()

        let oldLayer = contentLayer
        let oldPlayer = player

        let pl: CALayer
        var queuePlayer: AVQueuePlayer?
        var newLooper: AVPlayerLooper?
        if WallpaperMedia.isImage(url) {
            let scale = window?.backingScaleFactor ?? 2
            let still = CALayer()
            still.contents = WallpaperMedia.loadImage(
                at: url, toFill: CGSize(width: bounds.width * scale, height: bounds.height * scale))
            still.contentsGravity = .resizeAspectFill
            still.masksToBounds = true
            pl = still
        } else {
            let item = AVPlayerItem(url: url)
            let videoPlayer = AVQueuePlayer()
            newLooper = AVPlayerLooper(player: videoPlayer, templateItem: item)
            videoPlayer.isMuted = muted
            videoPlayer.actionAtItemEnd = .advance
            let videoLayer = AVPlayerLayer(player: videoPlayer)
            videoLayer.videoGravity = .resizeAspectFill
            pl = videoLayer
            queuePlayer = videoPlayer
        }
        pl.frame = bounds
        pl.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

        if fade, let oldLayer = oldLayer {
            // Cancel any pending animation on the old layer so the fade-out
            // starts from its current presented opacity.
            oldLayer.removeAllAnimations()
            pl.opacity = 0
            layer?.addSublayer(pl)
            queuePlayer?.play()
            self.fadingOutLayer = oldLayer
            self.fadingOutPlayer = oldPlayer
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.6)
            pl.opacity = 1
            oldLayer.opacity = 0
            CATransaction.setCompletionBlock { [weak self] in
                guard let self = self else { return }
                // Only tear down if we're still the active fade. A subsequent
                // play() may have already finalized us via finishPendingFade().
                if self.fadingOutLayer === oldLayer {
                    oldPlayer?.pause()
                    oldLayer.removeFromSuperlayer()
                    self.fadingOutLayer = nil
                    self.fadingOutPlayer = nil
                }
            }
            CATransaction.commit()
        } else {
            // Hard cut.
            oldPlayer?.pause()
            oldLayer?.removeFromSuperlayer()
            layer?.addSublayer(pl)
            queuePlayer?.play()
        }

        self.player = queuePlayer
        self.contentLayer = pl
        self.looper = newLooper
    }

    private func finishPendingFade() {
        guard let l = fadingOutLayer else { return }
        l.removeAllAnimations()
        l.removeFromSuperlayer()
        fadingOutPlayer?.pause()
        fadingOutLayer = nil
        fadingOutPlayer = nil
    }

    func setMuted(_ muted: Bool) {
        player?.isMuted = muted
    }

    /// Macs without a lid sensor: play a short unfold on the wallpaper layer when the display wakes.
    /// Wallpaper layer only, no capture, no permission.
    func playUnfold(duration: CFTimeInterval = 0.9) {
        guard let root = layer, let pl = contentLayer, bounds.width > 0 else { return }
        var perspective = CATransform3DIdentity
        perspective.m34 = -1.0 / (bounds.width * 1.6)
        root.sublayerTransform = perspective
        pl.anchorPoint = CGPoint(x: 0.5, y: 0)           // hinge: bottom edge (layer coords are y-up)
        pl.position = CGPoint(x: bounds.midX, y: 0)
        let unfold = CABasicAnimation(keyPath: "transform.rotation.x")
        unfold.fromValue = -38.0 * Double.pi / 180
        unfold.toValue = 0
        unfold.duration = duration
        unfold.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pl.add(unfold, forKey: "unfold")
    }

    func setPaused(_ paused: Bool) {
        guard let p = player else { return }
        if paused { p.pause() } else { p.play() }
    }

    func togglePaused() {
        guard let p = player else { return }
        if p.rate == 0 { p.play() } else { p.pause() }
    }

    func stop() {
        finishPendingFade()
        player?.pause()
        contentLayer?.removeFromSuperlayer()
        contentLayer = nil
        player = nil
        looper = nil
    }
}
