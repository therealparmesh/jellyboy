# TestFlight notes

## What's new

Build 14 improves playback reliability and macOS polish. It fixes VLC external subtitle loading and macOS VLC subtitle switching, preserves resume position during buffering, fallbacks, and retries, and detects mid-stream failures with clean player teardown. It also refines poster framing and responsive detail layouts, polishes macOS menus, buttons, and keyboard controls (including ⌘R library item refresh), and improves Live TV guide stability.

## What to test

- Sign in over local or remote HTTP and HTTPS hostnames, including a custom port or reverse-proxy path; switch servers and verify recent URLs never display credentials
- Confirm the library picker matches the signed-in user's Jellyfin library names and order
- Confirm a server library named Downloads stays distinct from the Offline destination
- Switch between libraries and confirm each one shows only its own movies, series, music, and authenticated artwork
- Check that long titles and landscape artwork stay inside the vertical card grid without horizontal scrolling
- Compare cards with and without watch progress; their heights should match, and confirmation buttons should align
- Start video in portrait and landscape, tap to reveal controls, and check the four-second fade, pause, menus, AirPlay picker, and fit/fill-screen button
- Close during playback preparation and active playback, then reopen; the player should stay responsive and never restart after closing
- Compare Maximum with the source-appropriate official Jellyfin presets down to 420 Kbps for video and 64 Kbps for audio
- Confirm the player reports Direct, Direct Stream, or Transcode and AV or VLC accurately
- Test audio, subtitle, speed, and quality selectors with multiple tracks; changing quality should preserve pause and an explicit Subtitles Off choice
- Test text subtitles and a bitmap subtitle that requires server conversion
- Play compatible media through AirPlay and verify VLC-only media falls back clearly when conversion is needed
- Lock the device and test background audio, Control Center, seeking, and 10-second skip controls
- Download maximum and reduced-quality media with selected audio and subtitles, find it under Offline, play it without the server, remove one item, and clear all downloads
- Play Live TV through both a direct source and a server-converted HLS source
- Open a channel's TV guide, change dates, and check local times, overnight programs, and the empty-guide state
- Add and remove favorites on movies, shows, episodes, music, and channels; verify the changes in another Jellyfin client and test Favorites Only
- Background the app while a library is loading, return, and confirm it can finish loading without a forced refresh
- Stop and reopen a movie or episode after passing the server's minimum-resume threshold; verify Jellyfin and jellyboy show the saved position and the series page updates Next Up
- Test external subtitles in VLC and switch subtitles on macOS during VLC playback
- Verify resume position is preserved across buffering, engine fallbacks, and playback retries
- Trigger a mid-stream network interruption or playback error and confirm clean failure detection and player teardown
- Check poster framing and responsive detail layouts across iPhone, iPad, and macOS window sizes
- On macOS, test menus, buttons, keyboard shortcuts, and pressing ⌘R to refresh library items
- Open and switch dates in the Live TV guide repeatedly to verify guide stability
- Check both Red and Blue palettes
- Check iPhone and iPad layouts in portrait and landscape with large text and VoiceOver

Include the device model, OS version, Jellyfin server version, selected quality, reported playback method and engine, and relevant media codecs. Never include passwords, access tokens, or a complete private server URL.
