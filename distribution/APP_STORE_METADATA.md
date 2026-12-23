# jellyboy App Store metadata

## Identity

- App Store name: jellyboy
- On-device name: jellyboy
- Bundle ID: `com.parmesh.jellyboy`
- Version: 1.0.6
- Build: 14
- Primary category: Entertainment
- Subtitle: Media from your server

The App Store name is subject to availability. Keep the on-device name and all source, target, scheme, documentation, and TestFlight references lowercase.

## Promotional text

A tiny personal media player with direct playback, quality controls, Live TV, downloads, and a focused retro interface.

## Description

jellyboy is a small, independent client for personal Jellyfin media servers.

Connect to your server and keep movies, shows, music, and Live TV together in a focused library. jellyboy tries compatible playback on the device first and asks the server to convert media only when needed or when you choose a lower quality.

Features include:

- Movies, shows, episodes, music, and Live TV
- A library picker matching the signed-in Jellyfin user's named libraries
- Live TV guide with program times, descriptions, and date selection
- Server-synced favorites for movies, shows, episodes, music, and channels
- Direct playback with AVPlayer and VLCKit
- Quality, speed, audio, and subtitle controls
- Jellyfin watch progress, resume, and Next Up episodes
- Authenticated artwork and thumbnails
- Downloads with selectable quality, audio, and subtitles
- In-app AirPlay picker on compatible native streams (iOS and iPadOS)
- Background audio and system media controls (iOS and iPadOS)
- Red and blue version color palettes

A Jellyfin server and account are required for personal media. jellyboy does not provide, host, or sell media.

jellyboy is an independent project and is not affiliated with, endorsed by, or maintained by the Jellyfin project.

## What's new

Improves playback reliability and macOS polish: fixes VLC external subtitle loading and macOS VLC subtitle switching, preserves resume position across buffering, fallbacks, and retries, and detects mid-stream failures with clean teardown. Refines poster framing and responsive detail layouts, polishes macOS menus, buttons, and keyboard shortcuts (including ⌘R library item refresh), and improves Live TV guide stability.

## Keywords

media,server,movies,television,music,stream,offline,player,subtitles,airplay

## Screenshots

Use screenshots captured from the built-in sample library with fictional titles and artwork. Do not submit screenshots from a personal server unless every visible title, image, and account detail is cleared for public use.

Required coverage:

1. Sample Movies library
2. Series and episode list
3. Player controls
4. Live TV library entry
5. Offline or Settings

The images in `Screenshots/` use only the submission-safe built-in sample library. The iPhone and iPad JPEGs match the 6.9-inch iPhone and 13-inch iPad App Store slots; `Screenshots/mac/` contains 16:10 Mac screenshots.

## Pricing and availability

- Price: Free ($0.00)
- Base country or region: United States (USD)
- Distribution: Public App Store
- Release option: Manually release after App Review approval for the first version
- Purchases, subscriptions, in-app purchases, and Apple Pay: None

## URLs required before submission

- Support URL: https://therealparmesh.github.io/jellyboy/support
- Privacy Policy URL: https://therealparmesh.github.io/jellyboy/privacy
- Marketing URL: Optional

Publish `docs/` and verify both required URLs without an authenticated session before submission.

## App privacy answer

**Data Not Collected** is appropriate for the current code because there is no developer backend, analytics, advertising, or tracking. Credentials and media requests go directly to the server selected by the user, and local playback uses Apple frameworks or VLCKit on the device.

Re-evaluate the response before every submission if networking destinations or third-party dependencies change.

## Rights and naming review

- The listing may describe jellyboy as an independent client for Jellyfin servers. Do not use “Jellyfin” as the app name or imply official status.
- Jellyfin's published branding guidance discourages names in the `Jelly[word]` pattern. Confirm permission or select a distinct name before public distribution.
- Because “jellyboy” may also evoke Nintendo's Game Boy brand when paired with the interface, obtain appropriate trademark review before publishing.
- Do not mention Pokémon, Nintendo, Game Freak, Game Boy, or specific game titles in App Store metadata without documented permission.
- Confirm rights to the app name, icon, screenshots, and every other submitted asset before external TestFlight or App Store distribution. The bundled font and frame pixels are original jellyboy constructions, but that does not resolve separate naming or overall trade-dress concerns.
