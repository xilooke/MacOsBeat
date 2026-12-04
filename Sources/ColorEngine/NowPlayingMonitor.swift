import AppKit
import CMediaRemoteShim
import Foundation
import KreoCore

public struct NowPlayingInfo: Equatable, Sendable {
    public let title: String
    public let artist: String
    public let album: String
    public let isPlaying: Bool
    public let artworkHash: Int
    public let palette: SongPalette?

    public static let empty = NowPlayingInfo(
        title: "",
        artist: "",
        album: "",
        isPlaying: false,
        artworkHash: 0,
        palette: nil
    )

    public var hasTrack: Bool { !title.isEmpty }
}

public final class NowPlayingMonitor: @unchecked Sendable {
    public var onUpdate: ((NowPlayingInfo, NSImage?) -> Void)?

    public private(set) var currentInfo: NowPlayingInfo = .empty
    public private(set) var currentArtwork: NSImage?

    private var didRegisterNotifications = false
    private var pollTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private let scriptQueue = DispatchQueue(label: "com.kreo.beat.nowplaying", qos: .utility)

    private var lastArtworkHash: Int = 0
    private var lastTrackKey: String = ""
    private var isFetchingFallbackArtwork = false
    private var lastFallbackTrackKey: String = ""

    public init() {}

    deinit {
        stop()
    }

    public func start() {
        loadMediaRemoteIfNeeded()
        refreshNow()

        let nc = NotificationCenter.default
        let names = [
            "kMRMediaRemoteNowPlayingInfoDidChangeNotification",
            "kMRMediaRemoteNowPlayingPlaybackQueueDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"
        ]
        for rawName in names {
            let token = nc.addObserver(
                forName: NSNotification.Name(rawName),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshNow()
            }
            observers.append(token)
        }

        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
    }

    public func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
    }

    public func refreshNow() {
        KRGetNowPlayingInfo(DispatchQueue.main) { [weak self] rawDict in
            let dict = (rawDict as? [String: Any]) ?? [:]
            self?.processMediaRemoteDictionary(dict)
        }
    }

    private func loadMediaRemoteIfNeeded() {
        guard !didRegisterNotifications else { return }
        didRegisterNotifications = true
        KRRegisterForNowPlayingNotifications(DispatchQueue.main)
    }

    private func processMediaRemoteDictionary(_ dict: [String: Any]) {
        let title = (dict["kMRMediaRemoteNowPlayingInfoTitle"] as? String) ?? ""
        let artist = (dict["kMRMediaRemoteNowPlayingInfoArtist"] as? String) ?? ""
        let album = (dict["kMRMediaRemoteNowPlayingInfoAlbum"] as? String) ?? ""
        let rate = (dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue ?? 0.0
        let isPlaying = rate > 0.01

        // If MediaRemote is empty or blocked, fall back to Music / Spotify without wiping state
        if title.isEmpty {
            fetchFallbackFromRunningPlayers(existingTrackKey: "")
            return
        }

        let trackKey = "\(title)|\(artist)|\(album)"
        let artworkData = dict["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data

        var imageToEmit = currentArtwork
        var paletteToEmit = currentInfo.palette
        var hashValue = lastArtworkHash

        if let data = artworkData, !data.isEmpty {
            let newHash = data.hashValue
            if newHash != lastArtworkHash || trackKey != lastTrackKey {
                if let img = NSImage(data: data) {
                    imageToEmit = img
                    paletteToEmit = PaletteExtractor.extract(from: img)
                    hashValue = newHash
                }
            }
        } else {
            if trackKey != lastTrackKey {
                imageToEmit = nil
                paletteToEmit = nil
                hashValue = 0
            }
            if imageToEmit == nil {
                fetchFallbackFromRunningPlayers(existingTrackKey: trackKey)
            }
        }

        lastArtworkHash = hashValue
        lastTrackKey = trackKey

        let nextInfo = NowPlayingInfo(
            title: title,
            artist: artist,
            album: album,
            isPlaying: isPlaying,
            artworkHash: hashValue,
            palette: paletteToEmit
        )

        if nextInfo != currentInfo || imageToEmit !== currentArtwork {
            currentInfo = nextInfo
            currentArtwork = imageToEmit
            onUpdate?(nextInfo, imageToEmit)
        }
    }

    private func fetchFallbackFromRunningPlayers(existingTrackKey: String) {
        guard !isFetchingFallbackArtwork else { return }
        if !existingTrackKey.isEmpty && existingTrackKey == lastFallbackTrackKey && currentArtwork != nil {
            return
        }

        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let musicRunning = runningIDs.contains("com.apple.Music")
        let spotifyRunning = runningIDs.contains("com.spotify.client")

        guard musicRunning || spotifyRunning else {
            if currentInfo.hasTrack {
                currentInfo = .empty
                currentArtwork = nil
                lastArtworkHash = 0
                lastTrackKey = ""
                lastFallbackTrackKey = ""
                onUpdate?(.empty, nil)
            }
            return
        }

        isFetchingFallbackArtwork = true
        scriptQueue.async { [weak self] in
            guard let self else { return }
            var fetchedTitle = ""
            var fetchedArtist = ""
            var fetchedAlbum = ""
            var fetchedPlaying = false
            var fetchedImage: NSImage?

            if musicRunning, let result = self.queryMusicApp() {
                fetchedTitle = result.title
                fetchedArtist = result.artist
                fetchedAlbum = result.album
                fetchedPlaying = result.isPlaying
                fetchedImage = result.image
            } else if spotifyRunning, let result = self.querySpotifyApp() {
                fetchedTitle = result.title
                fetchedArtist = result.artist
                fetchedAlbum = result.album
                fetchedPlaying = result.isPlaying
                fetchedImage = result.image
            }

            let palette = fetchedImage.flatMap { PaletteExtractor.extract(from: $0) }
            let artHash = fetchedImage?.tiffRepresentation?.hashValue ?? 0

            DispatchQueue.main.async {
                self.isFetchingFallbackArtwork = false
                let newKey = "\(fetchedTitle)|\(fetchedArtist)|\(fetchedAlbum)"

                if fetchedTitle.isEmpty {
                    if self.currentInfo.hasTrack {
                        self.currentInfo = .empty
                        self.currentArtwork = nil
                        self.lastArtworkHash = 0
                        self.lastTrackKey = ""
                        self.lastFallbackTrackKey = ""
                        self.onUpdate?(.empty, nil)
                    }
                    return
                }

                // Skip re-emitting if track & artwork already match
                if newKey == self.lastFallbackTrackKey && self.currentInfo.title == fetchedTitle && self.currentInfo.isPlaying == fetchedPlaying && self.currentArtwork != nil {
                    return
                }

                self.lastFallbackTrackKey = newKey
                self.lastTrackKey = newKey
                if let fetchedImage, let palette {
                    self.lastArtworkHash = artHash
                    let updated = NowPlayingInfo(
                        title: fetchedTitle,
                        artist: fetchedArtist,
                        album: fetchedAlbum,
                        isPlaying: fetchedPlaying,
                        artworkHash: artHash,
                        palette: palette
                    )
                    self.currentInfo = updated
                    self.currentArtwork = fetchedImage
                    self.onUpdate?(updated, fetchedImage)
                } else {
                    let updated = NowPlayingInfo(
                        title: fetchedTitle,
                        artist: fetchedArtist,
                        album: fetchedAlbum,
                        isPlaying: fetchedPlaying,
                        artworkHash: 0,
                        palette: nil
                    )
                    self.currentInfo = updated
                    self.currentArtwork = nil
                    self.onUpdate?(updated, nil)
                }
            }
        }
    }

    private func queryMusicApp() -> (title: String, artist: String, album: String, isPlaying: Bool, image: NSImage?)? {
        let metaScript = """
        tell application "Music"
            if running then
                set stateText to "stopped"
                if player state is playing then
                    set stateText to "playing"
                else if player state is paused then
                    set stateText to "paused"
                end if
                if stateText is "stopped" then return ""
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                return stateText & "|||" & tName & "|||" & tArtist & "|||" & tAlbum
            end if
        end tell
        """
        var err: NSDictionary?
        guard let s = NSAppleScript(source: metaScript),
              let str = s.executeAndReturnError(&err).stringValue else {
            return nil
        }
        let parts = str.components(separatedBy: "|||")
        guard parts.count == 4 else { return nil }
        let isPlaying = parts[0] == "playing"

        let artScript = """
        tell application "Music"
            if (count of artworks of current track) > 0 then
                return raw data of artwork 1 of current track
            end if
        end tell
        """
        var artErr: NSDictionary?
        var img: NSImage?
        if let asArt = NSAppleScript(source: artScript) {
            let desc = asArt.executeAndReturnError(&artErr)
            if artErr == nil, !desc.data.isEmpty {
                img = NSImage(data: desc.data)
            }
        }
        return (parts[1], parts[2], parts[3], isPlaying, img)
    }

    private func querySpotifyApp() -> (title: String, artist: String, album: String, isPlaying: Bool, image: NSImage?)? {
        let script = """
        tell application "Spotify"
            if running then
                set stateText to "stopped"
                if player state is playing then
                    set stateText to "playing"
                else if player state is paused then
                    set stateText to "paused"
                end if
                if stateText is "stopped" then return ""
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                set artUrl to artwork url of current track
                return stateText & "|||" & tName & "|||" & tArtist & "|||" & tAlbum & "|||" & artUrl
            end if
        end tell
        """
        var err: NSDictionary?
        guard let s = NSAppleScript(source: script),
              let str = s.executeAndReturnError(&err).stringValue else {
            return nil
        }
        let parts = str.components(separatedBy: "|||")
        guard parts.count == 5 else { return nil }
        let isPlaying = parts[0] == "playing"
        var img: NSImage?
        if let url = URL(string: parts[4]), let data = try? Data(contentsOf: url) {
            img = NSImage(data: data)
        }
        return (parts[1], parts[2], parts[3], isPlaying, img)
    }
}
