import Foundation

/// Where a Generate request goes on eachlabs: which model id, how that
/// model spells its inputs, and what it costs. `nil` means eachlabs can't
/// do this model at this size, and the request stays on Leonardo.
///
/// Model ids and input names come from each model's `request_schema` at
/// GET https://api.eachlabs.ai/v1/models, prices from each model's page
/// on eachlabs.ai, both read on 2026-12-08. Every model names its inputs
/// differently, which is why this is a table and not one shared body.
/// The Veo 3.1 4K price is from its image-to-video page; the text-to-video
/// page lists no 4K price.
struct EachlabsRoute {
    let slug: String
    /// List price per second of video at this size, with audio on.
    let usdPerSecond: Double

    private let model: LeonardoModel
    private let resolution: LeonardoResolution

    init?(model: LeonardoModel, resolution: LeonardoResolution) {
        switch (model, resolution) {
        case (.seedance25, .fullHD):   slug = "bytedance-seedance-2-5-text-to-video"; usdPerSecond = 0.655
        case (.seedance20, .fullHD):   slug = "bytedance-seedance-2-0-text-to-video"; usdPerSecond = 0.444
        case (.veo31, .fullHD):        slug = "veo3-1-text-to-video";                 usdPerSecond = 0.40
        case (.veo31, .uhd4K):         slug = "veo3-1-text-to-video";                 usdPerSecond = 0.60
        case (.kling30Turbo, .fullHD): slug = "kling-v3-turbo-text-to-video";         usdPerSecond = 0.14
        case (.wan30, .fullHD):        slug = "alibaba-wan-3-0-text-to-video";        usdPerSecond = 0.20
        case (.flux3Video, .fullHD):   slug = "flux-3-text-to-video";                 usdPerSecond = 0.29
        case (.veo31Fast, .fullHD):    slug = "veo3-1-text-to-video-fast";            usdPerSecond = 0.15
        case (.veo31Fast, .uhd4K):     slug = "veo3-1-text-to-video-fast";            usdPerSecond = 0.35
        case (.kling40, .fullHD):      slug = "kling-video-4-0-text-to-video";        usdPerSecond = 0.235
        case (.kling40, .uhd4K):       slug = "kling-video-4-0-text-to-video";        usdPerSecond = 0.549
        // Listed at $0.0725 under a promotion dated to 7 November; $0.29 is
        // the standard rate the same page gives.
        case (.flux3Max, .fullHD):     slug = "flux-3-max-text-to-video";             usdPerSecond = 0.29
        case (.wan30Prime, .fullHD):   slug = "alibaba-wan-3-0-prime-text-to-video";  usdPerSecond = 0.28
        // No Hailuo 03 and no 1440p on eachlabs. Seedance 2.0 text to video
        // stops at 1080p there, so its 4K stays on Leonardo too.
        default: return nil
        }
        self.model = model
        self.resolution = resolution
    }

    /// The `input` object for this model. Always 16:9 with audio on, to
    /// match what the Leonardo path sends.
    func input(prompt: String, duration: Int) -> [String: Any] {
        switch model {
        case .veo31, .veo31Fast:
            // Veo, Kling 4.0 and FLUX 3 Max take duration as a number.
            return ["prompt": prompt,
                    "resolution": resolution == .uhd4K ? "4k" : "1080p",
                    "duration": duration,
                    "aspect_ratio": "16:9",
                    "generate_audio": true]
        case .kling30Turbo:
            return ["prompt": prompt,
                    "resolution": "1080p",
                    "duration": String(duration),
                    "aspect_ratio": "16:9"]
        case .kling40:
            return ["prompt": prompt,
                    "resolution": resolution == .uhd4K ? "4k" : "1080p",
                    "duration": duration,
                    "aspect_ratio": "16:9"]
        case .flux3Max:
            return ["prompt": prompt,
                    "resolution": "1080p",
                    "duration": duration,
                    "aspect_ratio": "16:9",
                    "generate_audio": true]
        case .wan30, .wan30Prime:
            return ["prompt": prompt,
                    "resolution": "1080P",
                    "duration": String(duration),
                    "ratio": "16:9",
                    "audio": true]
        case .flux3Video:
            return ["prompt": prompt,
                    "resolution": "fhd",
                    "duration": String(duration),
                    "aspect_ratio": "16:9",
                    "generate_audio": true]
        default: // Seedance 2.5 and 2.0
            return ["prompt": prompt,
                    "resolution": "1080p",
                    "duration": String(duration),
                    "aspect_ratio": "16:9",
                    "generate_audio": true]
        }
    }
}

/// Why an eachlabs generation didn't produce a video.
struct EachlabsError: LocalizedError {
    let message: String
    /// Whether the same request may be retried on Leonardo. False when the
    /// user cancelled, when eachlabs refused the prompt on safety grounds,
    /// and when the clip may still finish (and be billed) on eachlabs.
    let canFallBack: Bool

    var errorDescription: String? { message }
}

/// Talks to the eachlabs prediction API: start a job, then poll it until
/// it hands back the URL of the finished video or image. The callers own
/// the pipeline around it (`LeonardoService` for video, with phases,
/// download and fallback; `ImageGenerationService` for stills), so this
/// only does the two calls.
final class EachlabsService {

    static let shared = EachlabsService()

    private let baseURL = URL(string: "https://api.eachlabs.ai/v1")!

    private init() {}

    /// False while the eachlabs key in Secrets is empty. Everything then
    /// goes to Leonardo, exactly as before eachlabs was added.
    var isConfigured: Bool { !Secrets.eachlabsAPIKey.isEmpty }

    /// eachlabs requires a stable id for the person behind every request.
    /// LiveWall has no accounts, so this is a random id made once per
    /// install. It carries nothing about the user or the Mac, and lives
    /// outside Preferences so Reset doesn't hand the same person a new one.
    private var installID: String {
        let key = "eachlabsInstallID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    /// POST /v1/prediction. Completion fires on the main queue with the
    /// prediction id.
    func start(slug: String, input: [String: Any],
               completion: @escaping (Result<String, EachlabsError>) -> Void) {
        let body: [String: Any] = [
            "model": slug,
            "version": "1.0.0",
            "input": input,
            "safety_identifier": installID,
        ]
        var req = URLRequest(url: baseURL.appendingPathComponent("prediction"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(Secrets.eachlabsAPIKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 30
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        LeonardoService.debugLog("eachlabs POST /prediction model=\(slug)")

        URLSession.shared.dataTask(with: req) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            LeonardoService.debugLog("eachlabs start HTTP \(status) body=\(text.prefix(500))")
            DispatchQueue.main.async {
                if let error = error {
                    // Only fall back when the request can't have reached
                    // eachlabs. After a timeout or a dropped connection the
                    // clip may be running there, and Leonardo would bill a
                    // second one.
                    let neverSent: Set<URLError.Code> = [
                        .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed,
                    ]
                    let code = (error as? URLError)?.code
                    completion(.failure(EachlabsError(
                        message: error.localizedDescription,
                        canFallBack: code.map(neverSent.contains) ?? false)))
                    return
                }
                let json = Self.json(data)
                if (200..<300).contains(status),
                   let id = (json?["predictionID"] as? String) ?? (json?["id"] as? String) {
                    completion(.success(id))
                    return
                }
                // `details` is a plain string on some errors and an object
                // with a `message` on others.
                let details = (json?["details"] as? String)
                    ?? ((json?["details"] as? [String: Any])?["message"] as? String)
                let said = [json?["error"] as? String, details]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ". ")
                // A 4xx or a 503 is eachlabs saying no before anything ran.
                // Any other answer leaves it unclear whether a clip started.
                let turnedAway = (400..<500).contains(status) || status == 503
                completion(.failure(EachlabsError(
                    message: said.isEmpty ? "eachlabs request failed (HTTP \(status))" : said,
                    canFallBack: turnedAway && !Self.isSafetyRefusal(text))))
            }
        }.resume()
    }

    /// GET /v1/prediction/{id} every 3 seconds until it settles. Completion
    /// fires on the main queue with the finished video's or image's URL.
    /// `timeout` is how long to keep waiting before giving up; long clips
    /// need more than the default.
    func poll(id: String,
              isCancelled: @escaping () -> Bool,
              timeout: TimeInterval = 600,
              startedAt: Date = Date(),
              attempt: Int = 0,
              droppedPolls: Int = 0,
              completion: @escaping (Result<URL, EachlabsError>) -> Void) {
        if isCancelled() {
            cancel(id: id)
            completion(.failure(EachlabsError(message: "Cancelled", canFallBack: false)))
            return
        }
        // Giving up: ask eachlabs to stop the clip so it isn't billed for
        // something nobody will download. It may still finish, so this
        // must not start a second, paid one on Leonardo.
        if Date().timeIntervalSince(startedAt) > timeout {
            cancel(id: id)
            completion(.failure(EachlabsError(message: "Generation timed out", canFallBack: false)))
            return
        }

        var req = URLRequest(url: baseURL.appendingPathComponent("prediction/\(id)"))
        req.setValue("Bearer \(Secrets.eachlabsAPIKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 30

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            let http = (response as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async {
                guard let self = self else { return }
                let again = { (dropped: Int) in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        self.poll(id: id, isCancelled: isCancelled, timeout: timeout,
                                  startedAt: startedAt, attempt: attempt + 1,
                                  droppedPolls: dropped, completion: completion)
                    }
                }
                // Only a 2xx body is a real status report. An error page
                // that happens to carry a "status" field is not.
                guard error == nil, (200..<300).contains(http), let json = Self.json(data),
                      let status = json["status"] as? String else {
                    // One bad poll doesn't mean the clip failed. Ride out a
                    // short network blip before giving up.
                    LeonardoService.debugLog("eachlabs poll attempt=\(attempt) HTTP \(http) unreadable (\(droppedPolls + 1) in a row)")
                    if droppedPolls >= 5 {
                        completion(.failure(EachlabsError(
                            message: "Lost contact with eachlabs while generating", canFallBack: false)))
                    } else {
                        again(droppedPolls + 1)
                    }
                    return
                }
                LeonardoService.debugLog("eachlabs poll attempt=\(attempt) status=\(status)")
                switch status {
                case "success":
                    if let cost = (json["metrics"] as? [String: Any])?["cost"] {
                        LeonardoService.debugLog("eachlabs cost=\(cost)")
                    }
                    if let url = Self.mediaURL(from: json["output"]) {
                        completion(.success(url))
                    } else {
                        // Already billed, so don't pay Leonardo for a second one.
                        completion(.failure(EachlabsError(
                            message: "Generation finished but nothing came back", canFallBack: false)))
                    }
                case "error", "failed", "cancelled":
                    // eachlabs reports a failed clip as "error" and puts
                    // the reason in `output`; older pages say "failed" with
                    // the reason in `logs`. Read both.
                    let envelope = json["output"] as? [String: Any]
                    let code = envelope?["error_code"] as? String ?? ""
                    let reason = (envelope?["error_message"] as? String)
                        ?? (envelope?["error"] as? String)
                        ?? (json["logs"] as? String)
                        ?? (json["error"] as? String)
                        ?? ""
                    LeonardoService.debugLog("eachlabs \(status) code=\(code) reason=\(reason.prefix(500))")
                    completion(.failure(EachlabsError(
                        message: reason.isEmpty ? "Generation failed on eachlabs"
                                                : "Generation failed: \(reason.prefix(200))",
                        canFallBack: !Self.isSafetyRefusal(code + " " + reason))))
                default: // created, starting, processing
                    again(0)
                }
            }
        }.resume()
    }

    /// POST /v1/prediction/{id}/cancel, so a cancelled clip stops costing
    /// money where the provider can stop it. Best effort: eachlabs says
    /// not every provider can, and nothing here waits on the answer.
    private func cancel(id: String) {
        var req = URLRequest(url: baseURL.appendingPathComponent("prediction/\(id)/cancel"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(Secrets.eachlabsAPIKey)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 30
        URLSession.shared.dataTask(with: req) { _, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            LeonardoService.debugLog("eachlabs cancel HTTP \(status)")
        }.resume()
    }

    // MARK: - Helpers

    /// Whether eachlabs turned the request down because of what it asks
    /// for, or who is asking. Those are never retried on another provider.
    /// The list is wide on purpose: a false match only means no retry.
    static func isSafetyRefusal(_ text: String) -> Bool {
        let lower = text.lowercased()
        return ["end_user_blocked", "safety_preflight_blocked",
                "content filter", "content_filter", "content policy", "content_policy",
                "policy violation", "policy_violation", "safety checker", "safety filter", "safety_filter",
                "usage guidelines", "risk control", "moderation", "nsfw", "sensitive", "prohibited"]
            .contains { lower.contains($0) }
    }

    private static func json(_ data: Data?) -> [String: Any]? {
        guard let data = data else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// `output` is documented as a URL string. Some models wrap it in a
    /// list or an object, so accept those shapes too.
    private static func mediaURL(from output: Any?) -> URL? {
        if let s = output as? String { return URL(string: s) }
        if let list = output as? [Any] { return list.lazy.compactMap { mediaURL(from: $0) }.first }
        if let dict = output as? [String: Any] {
            for key in ["video_url", "image_url", "url", "video", "image", "images"] {
                if let url = mediaURL(from: dict[key]) { return url }
            }
        }
        return nil
    }
}
