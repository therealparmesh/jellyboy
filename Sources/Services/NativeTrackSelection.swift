import AVFoundation

func nativeTrackOption(
    for stream: PlaybackMediaStream,
    in group: AVMediaSelectionGroup,
    streams: [PlaybackMediaStream]
) -> AVMediaSelectionOption? {
    let titles = [stream.title, stream.displayTitle].compactMap { $0?.lowercased() }
    let titled = group.options.filter { titles.contains($0.displayName.lowercased()) }
    if titled.count == 1 { return titled.first }

    if group.options.count == streams.count,
        let index = streams.firstIndex(where: { $0.index == stream.index })
    {
        return group.options[index]
    }

    guard let language = stream.language, !language.isEmpty else { return nil }
    let localized = AVMediaSelectionGroup.mediaSelectionOptions(
        from: group.options, with: Locale(identifier: language)
    )
    return localized.count == 1 ? localized.first : nil
}
