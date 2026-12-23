# App Review notes

jellyboy is an independent client for user-selected Jellyfin media servers. It does not provide, host, sell, or bundle media. A user normally signs in to a server they control or are authorized to use.

## Review access

The built-in sample library is available without an account:

1. Launch jellyboy.
2. Tap **Open Sample Library**.
3. Browse the sample Movies, TV Shows, and Music libraries, plus Live TV and Offline.
4. Open a series to view episodes.
5. Open a movie, episode, audio item, or channel. Tap the player to reveal its controls and selectors; video controls fade away after four idle seconds.
6. Open a Live TV channel to preview its fictional daily guide. Hearts and Favorites Only can also be tried in sample mode without contacting a server.

Sample mode uses fictional local metadata and previews the player without streaming video. To review server authentication, real playback, transcoding, Live TV, or downloads, provide a temporary, remotely reachable HTTPS Jellyfin review account in App Store Connect's private Review Information. Do not commit reviewer credentials to this repository or TestFlight notes.

## Network and local servers

The app accepts a server address chosen by the user. It supports HTTPS and also plain HTTP because personal Jellyfin servers may be available only over HTTP, so App Transport Security allows arbitrary user-selected HTTP loads. The connection screen and Settings warn users to use HTTPS outside a trusted network. Local-network permission is used only when the selected server is on the local network; the macOS sandbox permits outbound client connections only.

## Playback and downloads

jellyboy requests Jellyfin playback information for every online item. It uses Apple's AVPlayer for compatible media and the open-source VLCKit engine for additional direct-play formats. If local playback fails, or if the user selects a lower quality, the app can ask the selected server to remux or transcode.

The app supports user-selected audio, subtitles, speed, quality, Live TV channels and program guides, server-side favorites, iOS/iPadOS background audio, system media controls, and in-app AirPlay routing on compatible streams, plus app-private offline downloads. Guide listings depend on the selected server. It does not include DVR controls, Live TV recording, or Live TV downloads.

During online playback, jellyboy sends Jellyfin's standard started, progress, and stopped session reports to the selected server. These reports include the item, playback method, selected tracks, and position so Jellyfin can provide resume and Next Up state.

## Accounts, payments, and privacy

There is no jellyboy developer account, subscription, purchase, in-app purchase, paywall, advertising, analytics, tracking, or Apple Pay integration. The user's Jellyfin access token is stored in Keychain and sent only to the selected server. Download records omit credentials and sensitive server paths.

The privacy policy is available in Settings and at https://therealparmesh.github.io/jellyboy/privacy.

## Third-party software

VLCKit is dynamically embedded under LGPL 2.1-or-later. Notices and relinking information are provided in `THIRD_PARTY_NOTICES.md` in the source repository.
