import Foundation

/// The still-image models the Generate pane offers, all through eachlabs.
/// Each is asked for 16:9 at the largest size it makes. Model ids, input
/// names and prices come from GET https://api.eachlabs.ai/v1/models and
/// each model's page on eachlabs.ai, read on 2026-12-08.
enum EachlabsImageModel: String, CaseIterable {
    case flux3Klein    = "flux-3-klein-text-to-image"
    case seedream55    = "bytedance-seedream-v5-5-text-to-image"
    case nanoBananaPro = "nano-banana-pro"

    /// How many images one Generate can make. More than one becomes a set
    /// that rotates as a carousel.
    static let counts = [1, 4, 8]

    var displayName: String {
        switch self {
        case .flux3Klein:    return "FLUX 3 Klein · 4K"
        case .seedream55:    return "Seedream 5.5 · 2K"
        case .nanoBananaPro: return "Nano Banana Pro · 4K"
        }
    }

    var usdPerImage: Double {
        switch self {
        case .flux3Klein:    return 0.036
        case .seedream55:    return 0.035
        case .nanoBananaPro: return 0.30
        }
    }

    func input(prompt: String) -> [String: Any] {
        switch self {
        case .flux3Klein:
            return ["prompt": prompt, "aspect_ratio": "16:9", "resolution": "4k", "output_format": "jpeg"]
        case .seedream55:
            return ["prompt": prompt, "aspect_ratio": "16:9", "resolution": "2K", "output_format": "jpeg"]
        case .nanoBananaPro:
            return ["prompt": prompt, "aspect_ratio": "16:9", "resolution": "4K", "output_format": "jpeg",
                    "num_images": 1]
        }
    }
}

/// Makes one or more still images from a prompt and saves them into the
/// Library. One image lands in Generated/. A set lands in its own folder
/// inside Generated/, so that folder can be rotated as a carousel.
final class ImageGenerationService {

    static let shared = ImageGenerationService()

    private var cancelled = false

    private init() {}

    func cancel() {
        cancelled = true
    }

    /// `progress` fires on the main queue each time an image is saved, with
    /// how many are done. `completion` fires once with the saved files. A
    /// set that only partly succeeds still counts: the images that worked
    /// are returned. A cancel is always a failure, even if some images were
    /// already saved; those stay in the Library.
    func generate(prompt: String,
                  model: EachlabsImageModel,
                  count: Int,
                  progress: @escaping (Int) -> Void,
                  completion: @escaping (Result<[URL], Error>) -> Void) {
        cancelled = false

        // Cutting at 40 characters can land mid-phrase; drop the dangling
        // comma or space so file and folder names read cleanly.
        let safePrompt = String(prompt
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|"))
            .joined(separator: "")
            .prefix(40))
            .trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        let name = safePrompt.isEmpty ? "image" : safePrompt
        let stamp = Int(Date().timeIntervalSince1970)
        let generated = LeonardoService.shared.outputFolder
        // A set keeps its timestamp on the folder; the files inside are
        // numbered so they sort in the order they were asked for.
        let folder = count > 1
            ? generated.appendingPathComponent("\(name)-\(stamp)", isDirectory: true)
            : generated
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var saved: [Int: URL] = [:]
        var firstError: String?
        let group = DispatchGroup()

        for index in 0..<count {
            let dest = count > 1
                ? folder.appendingPathComponent("\(name) \(index + 1).jpg")
                : folder.appendingPathComponent("\(name)-\(stamp).jpg")
            group.enter()
            makeOne(prompt: prompt, model: model, dest: dest) { result in
                switch result {
                case .success(let url):
                    saved[index] = url
                    progress(saved.count)
                case .failure(let error):
                    if firstError == nil { firstError = error.localizedDescription }
                }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            let files = saved.keys.sorted().compactMap { saved[$0] }
            if files.isEmpty || self.cancelled {
                // Don't leave an empty set folder behind.
                if count > 1, files.isEmpty { try? FileManager.default.removeItem(at: folder) }
                let message = self.cancelled ? "Cancelled" : (firstError ?? "No image came back")
                completion(.failure(NSError(domain: "LiveWall.Images", code: 0,
                                            userInfo: [NSLocalizedDescriptionKey: message])))
            } else {
                completion(.success(files))
            }
        }
    }

    /// One image: start, poll, download. Completion on the main queue.
    private func makeOne(prompt: String, model: EachlabsImageModel, dest: URL,
                         completion: @escaping (Result<URL, EachlabsError>) -> Void) {
        let eachlabs = EachlabsService.shared
        eachlabs.start(slug: model.rawValue, input: model.input(prompt: prompt)) { [weak self] started in
            guard let self = self else { return }
            switch started {
            case .failure(let error):
                completion(.failure(error))
            case .success(let id):
                eachlabs.poll(id: id, isCancelled: { [weak self] in self?.cancelled ?? true }) { polled in
                    switch polled {
                    case .failure(let error):
                        completion(.failure(error))
                    case .success(let remote):
                        self.download(remote, to: dest, completion: completion)
                    }
                }
            }
        }
    }

    private func download(_ remote: URL, to dest: URL,
                          completion: @escaping (Result<URL, EachlabsError>) -> Void) {
        URLSession.shared.downloadTask(with: remote) { temp, _, error in
            // Move inside this closure: URLSession deletes the temp file
            // as soon as it returns.
            var failure: String?
            if let temp = temp, error == nil {
                do {
                    try FileManager.default.moveItem(at: temp, to: dest)
                    LeonardoService.debugLog("image saved dest=\(dest.path)")
                } catch {
                    failure = error.localizedDescription
                }
            } else {
                failure = error?.localizedDescription ?? "Download finished with no file"
            }
            DispatchQueue.main.async {
                if let failure = failure {
                    completion(.failure(EachlabsError(message: failure, canFallBack: false)))
                } else {
                    completion(.success(dest))
                }
            }
        }.resume()
    }
}
