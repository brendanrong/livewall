import Foundation

// MARK: - Models / resolutions exposed in the UI

/// One of the six video models the user can pick in the Generate pane.
/// Each carries its own duration list and supported resolutions because
/// the underlying Leonardo models all have different constraints.
/// All go through the v2 unified generations endpoint with the same body
/// shape (prompt, duration, width, height, motion_has_audio, guidances).
enum LeonardoModel: String, CaseIterable {
    case hailuo03    = "hailuo-03"                 // MiniMax Hailuo 03: native 1440p, best motion
    case seedance25  = "bytedance/seedance-2.5"    // up to 30 s, free width/height
    case veo31       = "veo-3.1-generate-001"      // Google, 4K, polished
    case kling30Turbo = "kling-3.0-turbo"          // Kling 3.0 look, up to 20x faster
    case wan30       = "alibaba/wan-3.0"           // up to 30 s at 1080p
    case flux3Video  = "bfl/flux-3-video"          // up to 20 s, strong prompt adherence
    case seedance20  = "seedance-2.0"              // the 4K Seedance; expensive at 4K
    // eachlabs only. These ids never reach Leonardo: text prompts only, no
    // fallback, and hidden from the picker while there is no eachlabs key.
    case veo31Fast   = "eachlabs/veo-3.1-fast"     // cheapest 1080p and 4K
    case kling40     = "eachlabs/kling-4.0"        // newest Kling, real 4K, up to 30 s
    case flux3Max    = "eachlabs/flux-3-max"       // FLUX flagship
    case wan30Prime  = "eachlabs/wan-3.0-prime"    // higher-quality Wan, up to 30 s

    var displayName: String {
        switch self {
        case .hailuo03:     return "Hailuo 03"
        case .seedance25:   return "Seedance 2.5"
        case .veo31:        return "Veo 3.1"
        case .kling30Turbo: return "Kling 3.0 Turbo"
        case .wan30:        return "Wan 3.0"
        case .flux3Video:   return "FLUX 3 Video"
        case .seedance20:   return "Seedance 2.0"
        case .veo31Fast:    return "Veo 3.1 Fast"
        case .kling40:      return "Kling 4.0"
        case .flux3Max:     return "FLUX 3 Max"
        case .wan30Prime:   return "Wan 3.0 Prime"
        }
    }

    /// True for models that only eachlabs serves.
    var isEachlabsOnly: Bool {
        switch self {
        case .veo31Fast, .kling40, .flux3Max, .wan30Prime: return true
        default: return false
        }
    }

    /// The models the Generate pane offers right now.
    static var available: [LeonardoModel] {
        allCases.filter { !$0.isEachlabsOnly || EachlabsService.shared.isConfigured }
    }

    /// Allowed durations in seconds, ordered as we want them to appear.
    /// Models that accept any whole second are thinned to sensible steps.
    var durations: [Int] {
        switch self {
        case .hailuo03:     return [5, 6, 8, 10, 12, 15]                  // docs: 5 to 15
        case .seedance25:   return [4, 5, 6, 8, 10, 12, 15, 20, 25, 30]   // docs: 4 to 30
        case .veo31:        return [4, 6, 8]                              // docs: 4, 6, 8
        case .kling30Turbo: return [3, 5, 7, 10, 15]                      // docs: 3 to 15
        case .wan30:        return [3, 5, 8, 10, 15, 20, 25, 30]          // docs: 2 to 30
        case .flux3Video:   return [5, 6, 8, 10, 12, 15, 20]              // docs: 5 to 20
        case .seedance20:   return [4, 5, 6, 8, 10, 12, 15]               // docs: 4 to 15
        case .veo31Fast:    return [4, 6, 8]                              // eachlabs: 4, 6, 8
        case .kling40:      return [3, 5, 8, 10, 15, 20, 25, 30]          // eachlabs: 3 to 30
        case .flux3Max:     return [5, 6, 8, 10, 12, 15, 20]              // eachlabs: 5 to 20
        case .wan30Prime:   return [3, 5, 8, 10, 15, 20, 25, 30]          // eachlabs: 2 to 30
        }
    }

    var defaultDuration: Int {
        switch self {
        case .veo31:        return 8
        case .kling30Turbo, .kling40: return 5
        default:            return 8
        }
    }

    /// Resolutions the model supports. Order = order shown in the dropdown.
    /// Verified against the live API on 2026-09-15: Hailuo 03 renders
    /// 2560x1440 and 3840x2160 (both need quality STANDARD); Seedance 2.5
    /// rejects anything above 1920x1080 despite Leonardo's blog saying 4K;
    /// Veo 3.1 documents 1080p and 4K. The rest cap at 1080p.
    var resolutions: [LeonardoResolution] {
        switch self {
        case .hailuo03:     return [.qhd1440, .uhd4K]
        case .seedance25:   return [.fullHD]
        case .veo31:        return [.fullHD, .uhd4K]
        case .kling30Turbo: return [.fullHD]
        case .wan30:        return [.fullHD]
        case .flux3Video:   return [.fullHD]
        case .seedance20:   return [.fullHD, .uhd4K]    // 3840x2160 verified live (with mode RESOLUTION_2160)
        case .veo31Fast:    return [.fullHD, .uhd4K]
        case .kling40:      return [.fullHD, .uhd4K]
        case .flux3Max:     return [.fullHD]
        case .wan30Prime:   return [.fullHD]
        }
    }

    var defaultResolution: LeonardoResolution {
        switch self {
        case .hailuo03: return .qhd1440
        default:        return .fullHD
        }
    }

    /// Extra parameters a model needs beyond the shared body.
    var extraParameters: [String: Any] {
        switch self {
        case .hailuo03: return ["quality": "STANDARD"]   // the default TURBO tier rejects 1440p and 4K
        default:        return [:]
        }
    }

    /// Seedance 2.0 still keys its tier off the deprecated `mode` field; send it alongside width/height.
    func extraParameters(for resolution: LeonardoResolution) -> [String: Any] {
        var out = extraParameters
        if self == .seedance20 { out["mode"] = resolution.rawValue }
        return out
    }

    /// Whether this model supports an optional start-frame image.
    var supportsStartFrame: Bool {
        // Every Leonardo model documents guidances.start_frame.
        return !isEachlabsOnly
    }

    /// Whether this model supports an optional end frame (transition video).
    /// End frame requires start frame to also be set.
    var supportsEndFrame: Bool {
        switch self {
        case .kling30Turbo: return false   // docs list start_frame only
        default:            return !isEachlabsOnly
        }
    }

    /// Rough wall-clock time we expect a generation to take, in seconds.
    /// Used by the progress bar to give the user a sense of pacing.
    /// Estimates; Leonardo publishes no timings for the new models.
    func expectedSeconds(forClipDuration duration: Int) -> TimeInterval {
        let base: TimeInterval
        switch self {
        case .hailuo03:     base = 150
        case .seedance25:   base = 120
        case .veo31:        base = 180
        case .kling30Turbo: base = 60    // Leonardo: up to 20x faster than Kling 3.0
        case .wan30:        base = 120
        case .flux3Video:   base = 150
        case .seedance20:   base = 150
        case .veo31Fast:    base = 90
        case .kling40:      base = 120
        case .flux3Max:     base = 150
        case .wan30Prime:   base = 150
        }
        let scale = 1.0 + Double(max(duration, 1) - 5) * 0.04
        return base * scale
    }

    /// Leonardo bills in API credits; this is the approximate USD value of
    /// one credit on PAYG. Leonardo does not publish the rate, so the UI
    /// always shows the result with a "~".
    static let usdPerCredit: Double = 0.0025

    /// API credits per second of video at a resolution we have measured,
    /// from real `cost.amount` values returned on 2026-09-15 (text to video).
    /// nil means unmeasured; the estimate then scales the default by pixels.
    func measuredCreditsPerSecond(at resolution: LeonardoResolution) -> Double? {
        switch (self, resolution) {
        case (.hailuo03, .uhd4K): return 152   // 760 credits for 5 s at 3840x2160
        case (.seedance20, .uhd4K): return 1904 // 7616 credits for 4 s at 3840x2160
        default: return resolution == defaultResolution ? creditsPerSecondAtDefaultResolution : nil
        }
    }

    var creditsPerSecondAtDefaultResolution: Double {
        switch self {
        case .hailuo03:     return 120   // 600 credits for 5 s at 2560x1440
        case .seedance25:   return 539   // 2156 credits for 4 s at 1080p
        case .veo31:        return 400   // 1600 credits for 4 s at 1080p
        case .kling30Turbo: return 160   // 480 credits for 3 s at 1080p
        case .wan30:        return 190   // 380 credits for 2 s at 1080p
        case .flux3Video:   return 275   // 1375 credits for 5 s at 1080p
        case .seedance20:   return 476   // estimated: 4K measured at 1904, scaled by pixels
        case .veo31Fast, .kling40, .flux3Max, .wan30Prime: return 0   // never billed through Leonardo
        }
    }

    /// Rough cost estimate in USD for the given parameters. Always shown
    /// to the user with a "~" prefix because these are estimates, not
    /// contracts. Resolutions other than the measured default scale by
    /// pixel count; frames add a small premium.
    func estimatedCostUSD(resolution: LeonardoResolution,
                          duration: Int,
                          hasStartFrame: Bool,
                          hasEndFrame: Bool) -> Double {
        // Same test `generate` uses to send a request to eachlabs, whose
        // prices are per second and published.
        let goesToEachlabs = isEachlabsOnly
            || (!hasStartFrame && !hasEndFrame && EachlabsService.shared.isConfigured)
        if goesToEachlabs, let route = EachlabsRoute(model: self, resolution: resolution) {
            return route.usdPerSecond * Double(duration)
        }
        let perSecond: Double
        if let measured = measuredCreditsPerSecond(at: resolution) {
            perSecond = measured
        } else {
            let measuredPixels = Double(defaultResolution.width * defaultResolution.height)
            let wantedPixels = Double(resolution.width * resolution.height)
            perSecond = creditsPerSecondAtDefaultResolution * min(wantedPixels / measuredPixels, 3.5)
        }
        let frameMultiplier = (hasStartFrame || hasEndFrame) ? 1.10 : 1.0
        return perSecond * Double(duration) * frameMultiplier * Self.usdPerCredit
    }
}

/// 16:9 video output sizes we expose.
enum LeonardoResolution: String, CaseIterable {
    case fullHD  = "RESOLUTION_1080" // 1920x1080
    case qhd1440 = "RESOLUTION_1440" // 2560x1440
    case uhd4K   = "RESOLUTION_2160" // 3840x2160

    var displayName: String {
        switch self {
        case .fullHD:  return "1080p"
        case .qhd1440: return "1440p"
        case .uhd4K:   return "4K"
        }
    }

    var width: Int {
        switch self {
        case .fullHD:  return 1920
        case .qhd1440: return 2560
        case .uhd4K:   return 3840
        }
    }

    var height: Int {
        switch self {
        case .fullHD:  return 1080
        case .qhd1440: return 1440
        case .uhd4K:   return 2160
        }
    }
}

/// Reference to an image already uploaded to Leonardo via the presigned-URL
/// init-image flow. Pass instances of these into `LeonardoService.generate`
/// as the `startFrame` and/or `endFrame` parameters.
struct LeonardoImageRef: Equatable {
    /// The init-image ID returned by Leonardo. Used as `image.id` in
    /// guidances.start_frame / end_frame.
    let id: String
    /// Always "UPLOADED" for user-supplied init images. The other valid
    /// value is "GENERATED" (when chaining off a previously generated
    /// image), which we don't currently produce.
    let type: String

    static func uploaded(id: String) -> LeonardoImageRef {
        LeonardoImageRef(id: id, type: "UPLOADED")
    }
}

// MARK: - Service

/// Runs a generation from prompt to a saved .mp4. Text-only requests go to
/// eachlabs when it offers the model (see `EachlabsRoute`), and fall back
/// to Leonardo if that fails. Requests with a start or end frame, Hailuo 03
/// and anything eachlabs can't do go straight to Leonardo's v2 endpoint:
///   1. POST /v2/generations with model + parameters
///   2. Poll /v1/generations/{id} until COMPLETE
///   3. Download the .mp4 to ~/Movies/LiveWall/Generated/
/// The class and its model types keep the Leonardo name because the
/// Generate pane is written against them.
final class LeonardoService {

    static let shared = LeonardoService()

    enum Phase: Equatable {
        case idle
        case starting
        case generating
        case downloading
        case complete(URL)
        case failed(String)

        var label: String {
            switch self {
            case .idle:            return ""
            case .starting:        return "Starting…"
            case .generating:      return "Generating video…"
            case .downloading:     return "Downloading video…"
            case .complete:        return "Done"
            case .failed(let msg): return "Failed: \(msg)"
            }
        }
    }

    static let phaseChangedNotification = Notification.Name("LiveWall.leonardoPhaseChanged")

    private let v2BaseURL = URL(string: "https://cloud.leonardo.ai/api/rest/v2")!
    private let v1BaseURL = URL(string: "https://cloud.leonardo.ai/api/rest/v1")!
    private var cancelled = false

    private(set) var phase: Phase = .idle {
        didSet {
            NotificationCenter.default.post(name: Self.phaseChangedNotification, object: nil)
        }
    }

    private init() {}

    /// Output folder for generated clips. Sits inside the Library folder
    /// so the scanner picks them up automatically and tags them with the
    /// "Generated" category.
    var outputFolder: URL {
        LibraryService.shared.rootFolder
            .appendingPathComponent("Generated", isDirectory: true)
    }

    /// Cancel an in-flight generation. The next poll will fail and the
    /// pipeline finishes with `.failed("Cancelled")`.
    func cancel() {
        cancelled = true
    }

    /// Run the full text → video → download pipeline for the given model.
    /// `completion` fires once on the main queue with the local file URL
    /// of the finished clip, or an error.
    ///
    /// Optional `startFrame` / `endFrame` make this an image-to-video
    /// generation. End frame requires start frame; if you violate that
    /// constraint Leonardo will reject the request.
    func generate(prompt: String,
                  model: LeonardoModel,
                  resolution: LeonardoResolution,
                  duration: Int,
                  startFrame: LeonardoImageRef? = nil,
                  endFrame: LeonardoImageRef? = nil,
                  completion: @escaping (Result<URL, Error>) -> Void) {
        cancelled = false
        phase = .starting
        try? FileManager.default.createDirectory(
            at: outputFolder, withIntermediateDirectories: true)

        let onLeonardo = { [weak self] in
            self?.generateOnLeonardo(prompt: prompt, model: model,
                                     resolution: resolution, duration: duration,
                                     startFrame: startFrame, endFrame: endFrame,
                                     completion: completion)
        }

        // Text-only requests go to eachlabs when it has the model at this
        // size: same models, roughly half the price. Frames stay on
        // Leonardo because eachlabs only takes image URLs and has nowhere
        // to upload one.
        guard startFrame == nil, endFrame == nil,
              EachlabsService.shared.isConfigured,
              let route = EachlabsRoute(model: model, resolution: resolution) else {
            guard model.isEachlabsOnly else { onLeonardo(); return }
            let why = (startFrame != nil || endFrame != nil)
                ? "\(model.displayName) can't start from an image. Remove the image or pick another model."
                : "\(model.displayName) isn't available right now."
            DispatchQueue.main.async { self.fail(why, completion) }
            return
        }

        // If eachlabs can't make the clip, the same request runs on
        // Leonardo instead. Not after a cancel or a safety refusal, and not
        // when the eachlabs clip may still finish and be billed.
        let fallBack = { [weak self] (error: EachlabsError) in
            guard let self = self else { return }
            if self.cancelled { self.fail("Cancelled", completion); return }
            guard error.canFallBack, !model.isEachlabsOnly else { self.fail(error.message, completion); return }
            Self.debugLog("eachlabs failed (\(error.message)), retrying on Leonardo")
            self.phase = .starting
            onLeonardo()
        }

        EachlabsService.shared.start(slug: route.slug,
                                     input: route.input(prompt: prompt, duration: duration)) { [weak self] started in
            guard let self = self else { return }
            // A cancel that landed while this was starting is picked up by
            // the first poll, which also tells eachlabs to stop the clip.
            switch started {
            case .failure(let error):
                fallBack(error)
            case .success(let id):
                self.phase = .generating
                // Rendering time grows with clip length: a 5 s clip has
                // taken about 4 minutes, so allow a minute per second.
                EachlabsService.shared.poll(id: id, isCancelled: { [weak self] in self?.cancelled ?? true },
                                            timeout: max(600, TimeInterval(duration) * 60)) { [weak self] polled in
                    guard let self = self else { return }
                    switch polled {
                    case .failure(let error):
                        fallBack(error)
                    case .success(let videoURL):
                        if self.cancelled { self.fail("Cancelled", completion); return }
                        self.phase = .downloading
                        self.downloadVideo(remote: videoURL, prompt: prompt,
                                           completion: completion)
                    }
                }
            }
        }
    }

    /// The Leonardo pipeline: start, poll, download.
    private func generateOnLeonardo(prompt: String,
                                    model: LeonardoModel,
                                    resolution: LeonardoResolution,
                                    duration: Int,
                                    startFrame: LeonardoImageRef?,
                                    endFrame: LeonardoImageRef?,
                                    completion: @escaping (Result<URL, Error>) -> Void) {
        startGeneration(prompt: prompt, model: model,
                        resolution: resolution, duration: duration,
                        startFrame: startFrame, endFrame: endFrame) { [weak self] result in
            guard let self = self else { return }
            if self.cancelled { self.fail("Cancelled", completion); return }
            switch result {
            case .failure(let e):
                self.fail(e.localizedDescription, completion)
            case .success(let id):
                self.phase = .generating
                self.pollGeneration(id: id) { [weak self] poll in
                    guard let self = self else { return }
                    if self.cancelled { self.fail("Cancelled", completion); return }
                    switch poll {
                    case .failure(let e):
                        self.fail(e.localizedDescription, completion)
                    case .success(let videoURL):
                        self.phase = .downloading
                        self.downloadVideo(remote: videoURL, prompt: prompt,
                                           completion: completion)
                    }
                }
            }
        }
    }

    // MARK: - Pipeline steps

    private func startGeneration(prompt: String,
                                 model: LeonardoModel,
                                 resolution: LeonardoResolution,
                                 duration: Int,
                                 startFrame: LeonardoImageRef?,
                                 endFrame: LeonardoImageRef?,
                                 completion: @escaping (Result<String, Error>) -> Void) {

        // All models use the v2 unified generations endpoint.
        let url = v2BaseURL.appendingPathComponent("generations")
        let body: [String: Any]

        var guidances: [String: Any] = [:]
        if let sf = startFrame {
            guidances["start_frame"] = [["image": ["id": sf.id, "type": sf.type]]]
        }
        if let ef = endFrame {
            guidances["end_frame"] = [["image": ["id": ef.id, "type": ef.type]]]
        }

        // One body shape for all six models (per each model's Leonardo doc
        // page): explicit width/height, duration, audio flag, quantity. No
        // `mode`: Kling 3.0 Turbo deprecates it and the others never had it.
        var params: [String: Any] = [
            "prompt": prompt,
            "duration": duration,
            "width": resolution.width,
            "height": resolution.height,
            "motion_has_audio": true,
            "quantity": 1,
        ]
        for (k, v) in model.extraParameters(for: resolution) { params[k] = v }
        if !guidances.isEmpty { params["guidances"] = guidances }
        body = [
            "model": model.rawValue,
            "public": false,
            "parameters": params,
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(Secrets.leonardoAPIKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 30

        let bodyData = try? JSONSerialization.data(withJSONObject: body)
        req.httpBody = bodyData
        let bodyString = bodyData.flatMap { String(data: $0, encoding: .utf8) } ?? "<nil>"
        Self.debugLog("POST \(url.path) model=\(model.rawValue) res=\(resolution.rawValue) duration=\(duration) startFrame=\(startFrame?.id ?? "-") endFrame=\(endFrame?.id ?? "-")")
        Self.debugLog("  body=\(bodyString)")

        URLSession.shared.dataTask(with: req) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let respBody = data.flatMap { String(data: $0, encoding: .utf8) } ?? "<nil>"
            Self.debugLog("start response HTTP \(status) body=\(respBody)")
            DispatchQueue.main.async {
                if let error = error { completion(.failure(error)); return }
                guard let id = Self.extractGenerationId(data: data) else {
                    Self.debugLog("start FAILED to extract generationId")
                    completion(.failure(Self.parseError(data: data, response: response,
                                                         requestBody: bodyString,
                                                         fallback: "Failed to start generation")))
                    return
                }
                Self.debugLog("start ok generationId=\(id)")
                completion(.success(id))
            }
        }.resume()
    }

    private func pollGeneration(id: String, attempt: Int = 0,
                                completion: @escaping (Result<URL, Error>) -> Void) {
        if cancelled { completion(.failure(Self.error("Cancelled"))); return }
        if attempt > 120 { // ~6 minutes at 3s intervals
            completion(.failure(Self.error("Generation timed out")))
            return
        }

        var req = URLRequest(url: v1BaseURL.appendingPathComponent("generations/\(id)"))
        req.setValue("Bearer \(Secrets.leonardoAPIKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 30

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            let httpStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
            let respBody = data.flatMap { String(data: $0, encoding: .utf8) } ?? "<nil>"
            DispatchQueue.main.async {
                if let error = error { completion(.failure(error)); return }
                guard let json = Self.json(data) else {
                    Self.debugLog("poll bad response HTTP \(httpStatus) body=\(respBody)")
                    completion(.failure(Self.error("Bad response while polling: \(respBody.prefix(300))")))
                    return
                }
                let gen = (json["generations_by_pk"] as? [String: Any]) ?? [:]
                let status = (gen["status"] as? String) ?? "PENDING"
                Self.debugLog("poll attempt=\(attempt) HTTP \(httpStatus) status=\(status)")
                if status == "COMPLETE" {
                    if let url = Self.extractVideoURL(from: gen) {
                        completion(.success(url))
                    } else {
                        completion(.failure(Self.error("Generation complete but no video URL returned")))
                    }
                    return
                }
                if status == "FAILED" {
                    // Try to surface a specific reason if the response
                    // gave us one. Otherwise show a generic message and
                    // log the full gen object for diagnostics.
                    let reason = (gen["failureReason"] as? String)
                        ?? (gen["errorMessage"] as? String)
                        ?? (gen["error"] as? String)
                    Self.debugLog("poll FAILED gen=\(gen)")
                    if let reason = reason, !reason.isEmpty {
                        completion(.failure(Self.error("Generation failed: \(reason)")))
                    } else {
                        completion(.failure(Self.error("Generation failed on the server")))
                    }
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    self.pollGeneration(id: id, attempt: attempt + 1, completion: completion)
                }
            }
        }.resume()
    }

    private func downloadVideo(remote: URL, prompt: String,
                               completion: @escaping (Result<URL, Error>) -> Void) {
        let safePrompt = prompt
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|"))
            .joined(separator: "")
            .prefix(40)
        let stamp = Int(Date().timeIntervalSince1970)
        let dest = outputFolder.appendingPathComponent("\(safePrompt)-\(stamp).mp4")

        URLSession.shared.downloadTask(with: remote) { [weak self] tempURL, _, error in
            guard let self = self else { return }
            // CRITICAL: do the file move synchronously inside this closure.
            // URLSession deletes the temp file the instant the closure
            // returns, so dispatching to main first would leave us trying
            // to move a file that no longer exists.
            if let error = error {
                DispatchQueue.main.async { self.fail(error.localizedDescription, completion) }
                return
            }
            guard let tempURL = tempURL else {
                DispatchQueue.main.async { self.fail("Download finished with no file", completion) }
                return
            }
            // Make sure the Generated/ folder exists in case it was wiped
            // between when generate() created it and now.
            try? FileManager.default.createDirectory(
                at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try FileManager.default.moveItem(at: tempURL, to: dest)
                Self.debugLog("download complete dest=\(dest.path)")
                DispatchQueue.main.async {
                    self.phase = .complete(dest)
                    completion(.success(dest))
                }
            } catch {
                Self.debugLog("download move failed: \(error.localizedDescription)")
                DispatchQueue.main.async { self.fail(error.localizedDescription, completion) }
            }
        }.resume()
    }

    // MARK: - Helpers

    private func fail(_ message: String,
                      _ completion: @escaping (Result<URL, Error>) -> Void) {
        phase = .failed(message)
        completion(.failure(Self.error(message)))
    }

    private static func error(_ msg: String) -> Error {
        NSError(domain: "LiveWall.Leonardo", code: 0,
                userInfo: [NSLocalizedDescriptionKey: msg])
    }

    /// Append a line to ~/Movies/LiveWall/livewall.log so we have a
    /// single source of truth that's not affected by NSLog's flakiness.
    /// Run `tail -f ~/Movies/LiveWall/livewall.log` to watch live.
    static func debugLog(_ msg: String) {
        NSLog("[LiveWall.Leonardo] \(msg)")
        print("[LiveWall.Leonardo] \(msg)")
        let logURL = (FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies"))
            .appendingPathComponent("LiveWall", isDirectory: true)
            .appendingPathComponent("livewall.log")
        try? FileManager.default.createDirectory(
            at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "\(stamp) \(msg)\n"
        guard let data = line.data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: logURL.path) {
            if let h = try? FileHandle(forWritingTo: logURL) {
                h.seekToEndOfFile()
                h.write(data)
                try? h.close()
            }
        } else {
            try? data.write(to: logURL)
        }
    }

    private static func json(_ data: Data?) -> [String: Any]? {
        guard let data = data else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// The v2 video-generation response envelope varies by model. Try
    /// every shape we've seen so the caller doesn't have to care.
    /// Confirmed shape from real Leonardo responses:
    ///   { "generate": { "generationId": "...", "cost": {...} } }
    private static func extractGenerationId(data: Data?) -> String? {
        guard let json = Self.json(data) else { return nil }
        // v2 video models (Kling, Seedance, Veo) use this envelope.
        if let obj = json["generate"] as? [String: Any],
           let id = obj["generationId"] as? String { return id }
        // Top-level fallbacks.
        if let id = json["generationId"] as? String { return id }
        if let id = json["id"] as? String { return id }
        // Legacy image / motion endpoints.
        if let obj = json["sdGenerationJob"] as? [String: Any],
           let id = obj["generationId"] as? String { return id }
        if let obj = json["motionSvdGenerationJob"] as? [String: Any],
           let id = obj["generationId"] as? String { return id }
        if let obj = json["motionVideoGenerationJob"] as? [String: Any],
           let id = obj["generationId"] as? String { return id }
        if let obj = json["generations_image_to_video"] as? [String: Any],
           let id = obj["generationId"] as? String { return id }
        return nil
    }

    /// Pull the finished video URL out of a `generations_by_pk` object.
    /// Different models put the URL in different fields.
    private static func extractVideoURL(from gen: [String: Any]) -> URL? {
        if let videos = gen["generated_videos"] as? [[String: Any]],
           let first = videos.first {
            if let s = first["url"] as? String, let u = URL(string: s) { return u }
            if let s = first["motionMP4URL"] as? String, let u = URL(string: s) { return u }
        }
        if let images = gen["generated_images"] as? [[String: Any]],
           let first = images.first {
            if let s = first["motionMP4URL"] as? String, let u = URL(string: s) { return u }
            if let s = first["url"] as? String, let u = URL(string: s) { return u }
        }
        return nil
    }

    private static func parseError(data: Data?, response: URLResponse?,
                                   requestBody: String = "",
                                   fallback: String) -> Error {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        // Always log full detail to the file so we can debug. UI gets a
        // clean short message.
        debugLog("parseError status=\(status) body=\(body.prefix(800))")
        if !requestBody.isEmpty { debugLog("  request body=\(requestBody.prefix(800))") }

        // Try to pull a human-friendly message out of common error shapes.
        if let json = Self.json(data) {
            if let msg = json["error"] as? String { return Self.error(msg) }
            if let msg = json["message"] as? String { return Self.error(msg) }
            // GraphQL-style: { extensions: { details: { errors: [{ message }] } } }
            if let arr = json["errors"] as? [[String: Any]],
               let inner = (arr.first?["extensions"] as? [String: Any])?["details"] as? [String: Any],
               let errs = inner["errors"] as? [[String: Any]],
               let msg = errs.first?["message"] as? String {
                return Self.error(msg)
            }
            if let arr = json["errors"] as? [[String: Any]],
               let msg = arr.first?["message"] as? String {
                return Self.error(msg)
            }
        }
        return Self.error("\(fallback) (HTTP \(status))")
    }
}
