import Foundation
import Observation

@MainActor
@Observable
final class OfflineDownloadStore {
    private struct ActiveEntry {
        let item: MediaItem
        var phase: OfflineDownloadPhase
    }

    private struct ActiveDownload {
        let id: UUID
        let directoryURL: URL
        let task: Task<Void, Never>
    }

    private(set) var records: [OfflineDownload] = []
    private var activeEntries: [String: ActiveEntry] = [:]

    @ObservationIgnored private var activeDownloads: [String: ActiveDownload] = [:]
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored let rootURL: URL

    init(rootURL: URL? = nil, session: URLSession = .shared) {
        self.rootURL = rootURL ?? Self.defaultRootURL
        self.session = session
        prepareRoot()
        loadManifest()
    }

    var phases: [String: OfflineDownloadPhase] {
        activeEntries.mapValues(\.phase)
    }

    var totalByteCount: Int64 {
        records.reduce(0) { $0 + $1.byteCount }
    }

    var listedItems: [MediaItem] {
        let active = activeEntries.values.map(\.item).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        let activeIDs = Set(activeEntries.keys)
        return active + records.lazy.filter { !activeIDs.contains($0.item.id) }.map(\.item)
    }

    var totalSizeText: String {
        ByteCountFormatter.string(fromByteCount: totalByteCount, countStyle: .file).uppercased()
    }

    func record(for itemID: String) -> OfflineDownload? {
        records.first { $0.item.id == itemID }
    }

    func phase(for itemID: String) -> OfflineDownloadPhase? {
        activeEntries[itemID]?.phase
    }

    func mediaURL(for record: OfflineDownload) -> URL {
        record.mediaURL(in: rootURL)
    }

    func subtitleURL(for record: OfflineDownload) -> URL? {
        record.subtitleURL(in: rootURL)
    }

    func posterURL(for record: OfflineDownload) -> URL? {
        record.posterURL(in: rootURL)
    }

    func start(
        item: MediaItem,
        options: OfflineDownloadOptions,
        store: AppStore
    ) {
        guard activeDownloads[item.id] == nil else { return }
        let session = store.session
        activeEntries[item.id] = ActiveEntry(item: item, phase: .preparing)

        let operationID = UUID()
        let directoryURL = rootURL.appendingPathComponent(
            operationID.uuidString,
            isDirectory: true
        )
        let task = Task { @MainActor [weak self] in
            guard let self, self.isCurrent(operationID: operationID, itemID: item.id) else { return }
            guard store.session == session else {
                self.cancel(itemID: item.id)
                return
            }
            await self.performDownload(
                item: item,
                options: options,
                store: store,
                operationID: operationID,
                directoryURL: directoryURL
            )
            self.finish(operationID: operationID, itemID: item.id)
        }
        activeDownloads[item.id] = ActiveDownload(
            id: operationID,
            directoryURL: directoryURL,
            task: task
        )
    }

    func remove(_ record: OfflineDownload) {
        cancel(itemID: record.item.id)
        removeDirectory(record.directoryURL(in: rootURL))
        records.removeAll { $0.id == record.id }
        updateManifest()
    }

    func cancel(itemID: String) {
        activeEntries[itemID] = nil
        guard let download = activeDownloads.removeValue(forKey: itemID) else { return }
        download.task.cancel()
        removeDirectory(download.directoryURL)
    }

    func clearAll() {
        let downloads = Array(activeDownloads.values)
        activeDownloads.removeAll()
        for download in downloads {
            download.task.cancel()
        }
        activeEntries.removeAll()
        for download in downloads {
            removeDirectory(download.directoryURL)
        }
        for record in records {
            removeDirectory(record.directoryURL(in: rootURL))
        }
        records.removeAll()
        updateManifest()
    }

    private func performDownload(
        item: MediaItem,
        options: OfflineDownloadOptions,
        store: AppStore,
        operationID: UUID,
        directoryURL: URL
    ) async {
        do {
            try checkCurrent(operationID: operationID, itemID: item.id)
            let posterRequest = store.imageRequest(for: item, maxWidth: 900)
            let preparation = try await store.offlinePreparation(for: item, options: options)
            try checkCurrent(operationID: operationID, itemID: item.id)
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            activeEntries[item.id]?.phase = .downloading

            let mediaExtension = Self.safeFileExtension(preparation.mediaFileExtension)
            let mediaFilename = "media.\(mediaExtension)"
            let mediaURL = directoryURL.appendingPathComponent(mediaFilename)
            let mediaBytes = try await download(preparation.downloadURL, to: mediaURL)
            try checkCurrent(operationID: operationID, itemID: item.id)

            let subtitleFilename: String?
            let subtitleBytes: Int64
            if let subtitleURL = preparation.subtitleURL {
                subtitleFilename = "subtitle.vtt"
                subtitleBytes = try await download(
                    subtitleURL,
                    to: directoryURL.appendingPathComponent("subtitle.vtt")
                )
            } else {
                subtitleFilename = nil
                subtitleBytes = 0
            }

            let posterFilename: String?
            let posterBytes: Int64
            if let request = posterRequest {
                do {
                    posterBytes = try await download(
                        request,
                        to: directoryURL.appendingPathComponent("poster.img")
                    )
                    posterFilename = "poster.img"
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    posterFilename = nil
                    posterBytes = 0
                }
            } else {
                posterFilename = nil
                posterBytes = 0
            }

            try checkCurrent(operationID: operationID, itemID: item.id)
            let newRecord = OfflineDownload(
                id: operationID,
                item: item,
                quality: preparation.quality,
                source: preparation.source.sanitizedForOfflineStorage,
                engine: preparation.engine,
                selectedAudioIndex: preparation.selectedAudioIndex,
                selectedSubtitleIndex: preparation.selectedSubtitleIndex,
                mediaFilename: mediaFilename,
                subtitleFilename: subtitleFilename,
                posterFilename: posterFilename,
                byteCount: mediaBytes + subtitleBytes + posterBytes,
                createdAt: Date()
            )

            let previousRecords = records
            let previous = record(for: item.id)
            records.removeAll { $0.item.id == item.id }
            records.insert(newRecord, at: 0)
            do {
                try saveManifest()
            } catch {
                records = previousRecords
                throw OfflineDownloadError.persistence
            }
            if let previous {
                removeDirectory(previous.directoryURL(in: rootURL))
            }
            activeEntries[item.id] = nil
        } catch is CancellationError {
            removeDirectory(directoryURL)
            guard isCurrent(operationID: operationID, itemID: item.id) else { return }
            activeEntries[item.id] = nil
        } catch {
            removeDirectory(directoryURL)
            guard isCurrent(operationID: operationID, itemID: item.id) else { return }
            if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                activeEntries[item.id] = nil
            } else {
                activeEntries[item.id]?.phase = .failed(
                    (error as? LocalizedError)?.errorDescription ?? "THE DOWNLOAD FAILED."
                )
            }
        }
    }

    private func checkCurrent(operationID: UUID, itemID: String) throws {
        try Task.checkCancellation()
        guard isCurrent(operationID: operationID, itemID: itemID) else {
            throw CancellationError()
        }
    }

    private func isCurrent(operationID: UUID, itemID: String) -> Bool {
        activeDownloads[itemID]?.id == operationID
    }

    private func finish(operationID: UUID, itemID: String) {
        guard isCurrent(operationID: operationID, itemID: itemID) else { return }
        activeDownloads[itemID] = nil
    }

    private func download(_ url: URL, to destination: URL) async throws -> Int64 {
        try await download(URLRequest(url: url), to: destination)
    }

    private func download(_ request: URLRequest, to destination: URL) async throws -> Int64 {
        let (temporaryURL, response) = try await session.download(for: request)
        return try moveDownloadedFile(temporaryURL, response: response, to: destination)
    }

    private func moveDownloadedFile(
        _ temporaryURL: URL,
        response: URLResponse,
        to destination: URL
    ) throws -> Int64 {
        defer {
            if FileManager.default.fileExists(atPath: temporaryURL.path) {
                try? FileManager.default.removeItem(at: temporaryURL)
            }
        }
        guard let httpResponse = response as? HTTPURLResponse,
            (200..<300).contains(httpResponse.statusCode)
        else {
            throw OfflineDownloadError.invalidResponse
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        let values = try destination.resourceValues(forKeys: [.fileSizeKey])
        let byteCount = Int64(values.fileSize ?? 0)
        guard byteCount > 0 else {
            try? FileManager.default.removeItem(at: destination)
            throw OfflineDownloadError.invalidResponse
        }
        return byteCount
    }

    private func prepareRoot() {
        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableRoot = rootURL
        try? mutableRoot.setResourceValues(values)
    }

    private func loadManifest() {
        let data = try? Data(contentsOf: manifestURL)
        let decoded = data.flatMap { try? JSONDecoder().decode([OfflineDownload].self, from: $0) } ?? []
        var validRecords = decoded.filter {
            FileManager.default.fileExists(atPath: $0.mediaURL(in: rootURL).path)
        }
        for index in validRecords.indices {
            validRecords[index].source = validRecords[index].source.sanitizedForOfflineStorage
        }
        records = validRecords

        let validIDs = Set(validRecords.map { $0.id.uuidString })
        if let contents = try? FileManager.default.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for url in contents where url.lastPathComponent != manifestURL.lastPathComponent {
                guard UUID(uuidString: url.lastPathComponent) != nil,
                    !validIDs.contains(url.lastPathComponent)
                else { continue }
                removeDirectory(url)
            }
        }

        if data != nil, validRecords != decoded || validRecords.isEmpty {
            updateManifest()
        }
    }

    private func saveManifest() throws {
        let data = try JSONEncoder().encode(records)
        try data.write(to: manifestURL, options: .atomic)
    }

    private func updateManifest() {
        if records.isEmpty {
            try? FileManager.default.removeItem(at: manifestURL)
        } else {
            try? saveManifest()
        }
    }

    private func removeDirectory(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    private var manifestURL: URL {
        rootURL.appendingPathComponent("manifest.json")
    }
}

extension OfflineDownloadStore {
    private static var defaultRootURL: URL {
        let applicationSupportURL = URL.applicationSupportDirectory
        let containerURL = applicationSupportURL.appendingPathComponent("jellyboy", isDirectory: true)
        normalizeContainerName(in: applicationSupportURL, to: containerURL)
        return
            containerURL
            .appendingPathComponent("Downloads", isDirectory: true)
    }

    static func normalizeContainerName(in parentURL: URL, to containerURL: URL) {
        let fileManager = FileManager.default
        let targetName = containerURL.lastPathComponent
        let normalizedTargetName = targetName.lowercased()
        guard
            let contents = try? fileManager.contentsOfDirectory(
                at: parentURL,
                includingPropertiesForKeys: nil
            ),
            !contents.contains(where: { $0.lastPathComponent == targetName }),
            let differentlyCasedURL = contents.first(where: {
                $0.lastPathComponent.lowercased() == normalizedTargetName
            })
        else { return }

        let temporaryURL = parentURL.appendingPathComponent(
            ".jellyboy-case-migration-\(UUID().uuidString)",
            isDirectory: true
        )
        do {
            try fileManager.moveItem(at: differentlyCasedURL, to: temporaryURL)
            try fileManager.moveItem(at: temporaryURL, to: containerURL)
        } catch {
            if fileManager.fileExists(atPath: temporaryURL.path) {
                try? fileManager.moveItem(at: temporaryURL, to: differentlyCasedURL)
            }
        }
    }

    private static func safeFileExtension(_ value: String) -> String {
        let first =
            value
            .lowercased()
            .split(separator: ",")
            .first
            .map(String.init) ?? "media"
        let sanitized = first.filter { $0.isLetter || $0.isNumber }
        return sanitized.isEmpty ? "media" : sanitized
    }
}
