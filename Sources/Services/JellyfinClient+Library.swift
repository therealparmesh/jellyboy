import Foundation

extension JellyfinClient {
    func libraries(userID: String) async throws -> [MediaLibrary] {
        let request = try makeRequest(
            path: "Users/\(userID)/Views",
            queryItems: [
                URLQueryItem(name: "includeExternalContent", value: "false")
            ]
        )
        let result: MediaLibraryQueryResult = try await perform(request)
        return result.items
    }

    func items(in library: MediaLibrary, userID: String) async throws -> [MediaItem] {
        let request = try makeRequest(
            path: "Items",
            queryItems: [
                URLQueryItem(name: "userId", value: userID),
                URLQueryItem(name: "parentId", value: library.id),
                URLQueryItem(name: "recursive", value: "true"),
                URLQueryItem(name: "includeItemTypes", value: library.includedItemTypes),
                URLQueryItem(name: "fields", value: "Overview,MediaSources"),
                URLQueryItem(name: "sortBy", value: "SortName"),
                URLQueryItem(name: "sortOrder", value: "Ascending"),
                URLQueryItem(name: "enableUserData", value: "true"),
                URLQueryItem(name: "enableImages", value: "true"),
                URLQueryItem(name: "enableImageTypes", value: "Primary"),
                URLQueryItem(name: "imageTypeLimit", value: "1"),
            ]
        )
        let result: ItemQueryResult = try await perform(request)
        return result.items
    }

    func episodes(seriesID: String, userID: String) async throws -> [MediaItem] {
        let request = try makeRequest(
            path: "Shows/\(seriesID)/Episodes",
            queryItems: [
                URLQueryItem(name: "userId", value: userID),
                URLQueryItem(name: "fields", value: "Overview,MediaSources"),
                URLQueryItem(name: "enableUserData", value: "true"),
                URLQueryItem(name: "enableImages", value: "true"),
                URLQueryItem(name: "enableImageTypes", value: "Primary"),
                URLQueryItem(name: "imageTypeLimit", value: "1"),
            ]
        )
        let result: ItemQueryResult = try await perform(request)
        return result.items
    }

    func nextUp(seriesID: String, userID: String) async throws -> MediaItem? {
        let request = try makeRequest(
            path: "Shows/NextUp",
            queryItems: [
                URLQueryItem(name: "userId", value: userID),
                URLQueryItem(name: "seriesId", value: seriesID),
                URLQueryItem(name: "limit", value: "1"),
                URLQueryItem(name: "fields", value: "Overview,MediaSources"),
                URLQueryItem(name: "enableUserData", value: "true"),
                URLQueryItem(name: "enableImages", value: "true"),
                URLQueryItem(name: "enableImageTypes", value: "Primary"),
                URLQueryItem(name: "imageTypeLimit", value: "1"),
                URLQueryItem(name: "enableResumable", value: "true"),
            ]
        )
        let result: ItemQueryResult = try await perform(request)
        return result.items.first
    }

    func item(id: String, userID: String) async throws -> MediaItem {
        let request = try makeRequest(
            path: "Items/\(id)",
            queryItems: [URLQueryItem(name: "userId", value: userID)]
        )
        return try await perform(request)
    }

    func liveTVChannels(userID: String) async throws -> [MediaItem] {
        let request = try makeRequest(
            path: "LiveTv/Channels",
            queryItems: [
                URLQueryItem(name: "userId", value: userID),
                URLQueryItem(name: "addCurrentProgram", value: "true"),
                URLQueryItem(name: "enableFavoriteSorting", value: "true"),
                URLQueryItem(name: "fields", value: "Overview,MediaSources"),
                URLQueryItem(name: "enableUserData", value: "true"),
                URLQueryItem(name: "enableImages", value: "true"),
                URLQueryItem(name: "enableImageTypes", value: "Primary"),
                URLQueryItem(name: "imageTypeLimit", value: "1"),
            ]
        )
        let result: ItemQueryResult = try await perform(request)
        return result.items
    }

    func setFavorite(itemID: String, userID: String, isFavorite: Bool) async throws -> MediaUserData {
        let request = try makeRequest(
            path: "Users/\(userID)/FavoriteItems/\(itemID)",
            method: isFavorite ? "POST" : "DELETE"
        )
        return try await perform(request)
    }

    func programs(channelID: String, userID: String, interval: DateInterval) async throws -> [LiveTVProgram] {
        let request = try makeRequest(
            path: "LiveTv/Programs",
            queryItems: [
                URLQueryItem(name: "userId", value: userID),
                URLQueryItem(name: "channelIds", value: channelID),
                URLQueryItem(name: "minEndDate", value: interval.start.ISO8601Format()),
                URLQueryItem(name: "maxStartDate", value: interval.end.ISO8601Format()),
                URLQueryItem(name: "sortBy", value: "StartDate"),
                URLQueryItem(name: "sortOrder", value: "Ascending"),
                URLQueryItem(name: "fields", value: "Overview"),
                URLQueryItem(name: "enableImages", value: "false"),
                URLQueryItem(name: "enableUserData", value: "false"),
            ]
        )
        let result: LiveTVProgramQueryResult = try await perform(request)
        return result.items.filter { program in
            guard let start = program.start, let end = program.end else { return true }
            return end > start && start < interval.end && end > interval.start
        }
        .sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
    }
}
