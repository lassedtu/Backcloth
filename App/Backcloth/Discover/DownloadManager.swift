import Core
import Foundation
import Observation
import Providers

/// Downloads online wallpapers into the library, three at a time.
@MainActor
@Observable
final class DownloadManager {
    /// The state of a download that has not finished.
    enum State: Equatable {
        case queued
        case downloading(Double)
        case failed(String)

        /// The progress from 0 to 1, or `nil` if the download failed.
        var progress: Double? {
            switch self {
            case .queued: 0
            case .downloading(let value): value
            case .failed: nil
            }
        }
    }

    /// The state of each download that is queued, running or failed, by `RemoteWallpaper.id`.
    private(set) var states: [String: State] = [:]

    /// Adds finished downloads to the library. Replace it when the library folder changes.
    @ObservationIgnored var importer: LibraryImporter
    @ObservationIgnored private var queue: [(item: RemoteWallpaper, completion: ((Wallpaper) -> Void)?)] = []
    @ObservationIgnored private var running = 0
    private let maxConcurrent = 3

    /// Called with the number of wallpapers when a batch of downloads finishes.
    @ObservationIgnored var onBatchFinished: ((_ succeeded: Int, _ failed: Int) -> Void)?
    @ObservationIgnored private var batchSucceeded = 0
    @ObservationIgnored private var batchFailed = 0

    /// Makes a manager that adds files with an importer.
    init(importer: LibraryImporter) {
        self.importer = importer
    }

    /// `true` while downloads are queued or running.
    var isBusy: Bool { running > 0 || !queue.isEmpty }

    /// Adds items to the queue. Items that are queued or running already are skipped.
    ///
    /// - Parameters:
    ///   - items: The wallpapers to download.
    ///   - completion: Called on the main actor with each wallpaper after it is in the library.
    func download(_ items: [RemoteWallpaper], completion: ((Wallpaper) -> Void)? = nil) {
        for item in items {
            switch states[item.id] {
            case .queued?, .downloading?: continue
            case .failed?, nil: break
            }
            states[item.id] = .queued
            queue.append((item, completion))
        }
        startNext()
    }

    /// Removes the failed state of an item, so its tile looks normal again.
    func clearFailure(_ id: String) {
        if case .failed = states[id] { states[id] = nil }
    }

    private func startNext() {
        while running < maxConcurrent, !queue.isEmpty {
            let (item, completion) = queue.removeFirst()
            running += 1
            states[item.id] = .downloading(0)
            Task {
                await run(item, completion: completion)
                running -= 1
                startNext()
                if !isBusy {
                    onBatchFinished?(batchSucceeded, batchFailed)
                    batchSucceeded = 0
                    batchFailed = 0
                }
            }
        }
    }

    private func run(_ item: RemoteWallpaper, completion: ((Wallpaper) -> Void)?) async {
        let id = item.id
        do {
            let file = try await Self.fetch(item.imageURL) { [weak self] fraction in
                Task { @MainActor in
                    guard let self, case .downloading(let old) = self.states[id], fraction - old >= 0.02 || fraction >= 1 else { return }
                    self.states[id] = .downloading(fraction)
                }
            }
            let ext = item.imageURL.pathExtension.isEmpty ? item.fileExtension : item.imageURL.pathExtension
            let source = WallpaperSource(
                wallpaperID: 0,
                provider: item.provider,
                providerItemID: item.itemID,
                pageURL: item.pageURL,
                imageURL: item.imageURL,
                author: item.author,
                authorURL: item.authorURL,
                license: item.license
            )
            let importer = importer
            let wallpaper = try await Task.detached(priority: .userInitiated) {
                try importer.importDownloaded(file: file, fileName: "\(item.provider)-\(item.itemID).\(ext)", source: source)
            }.value
            states[id] = nil
            batchSucceeded += 1
            completion?(wallpaper)
        } catch {
            states[id] = .failed(error.localizedDescription)
            batchFailed += 1
        }
    }

    /// Downloads a URL to a temporary file and reports the progress.
    ///
    /// - Returns: The temporary file. The caller must move or delete it.
    private nonisolated static func fetch(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let delegate = ProgressDelegate(onProgress: progress)
        let (file, response) = try await URLSession.shared.download(for: URLRequest(url: url), delegate: delegate)
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            try? FileManager.default.removeItem(at: file)
            throw ProviderError.badStatus(status)
        }
        let destination = URL.temporaryDirectory.appending(path: "backcloth-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: file, to: destination)
        return destination
    }
}

/// Reports the progress of one URL session task.
private final class ProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    // The session calls the delegate on its own serial queue. The observation does not change after that call.
    private let onProgress: @Sendable (Double) -> Void
    private var observation: NSKeyValueObservation?

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let onProgress = onProgress
        observation = task.progress.observe(\.fractionCompleted) { progress, _ in
            onProgress(progress.fractionCompleted)
        }
    }
}
