import Foundation

/// Builds the exact scrcpy argument array used by both process launch and the
/// diagnostics copy button. Every element remains separate until Process runs.
func buildScrcpyArguments(
    serial: String,
    config: SessionConfig,
    recordPath: URL?
) -> [String] {
    var arguments = ["-s", serial]

    let appPackage = config.startAppPackage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let launchesApp = !appPackage.isEmpty
    let usesCamera = config.cameraModeEnabled && !launchesApp
    let cameraSize = config.cameraSize.trimmingCharacters(in: .whitespacesAndNewlines)
    // Verified scrcpy 5.0.1: `--start-app` requires control ("Cannot start an
    // Android app if control is disabled"), and `--video-source=camera`
    // implicitly disables control.
    let effectiveNoControl = config.noControlMode && !launchesApp
    let controlDisabled = effectiveNoControl || usesCamera

    // Verified scrcpy 5.0.1: `--max-size` and `--camera-size` are mutually
    // exclusive ("Cannot specify both --camera-size and -m/--max-size").
    if let maxSize = config.maxSize, maxSize > 0, !(usesCamera && !cameraSize.isEmpty) {
        arguments.append("--max-size=\(maxSize)")
    }

    let bitRate = config.videoBitRate.trimmingCharacters(in: .whitespacesAndNewlines)
    if !bitRate.isEmpty {
        arguments.append("--video-bit-rate=\(bitRate)")
    }
    if let maxFPS = config.maxFPS, maxFPS > 0 {
        arguments.append("--max-fps=\(maxFPS)")
    }

    // H.264 is scrcpy's default, so the flag only appears for H.265.
    if config.videoCodec == .h265 {
        arguments.append("--video-codec=h265")
    }
    if config.videoBufferMs > 0 {
        arguments.append("--video-buffer=\(min(200, max(0, config.videoBufferMs)))")
    }

    if !config.audioEnabled {
        arguments.append("--no-audio")
    } else {
        if config.noAudioPlayback {
            arguments.append("--no-audio-playback")
        }
        // Verified scrcpy 5.0.1 values: "output" forwards the whole audio
        // output (and silences the phone), "mic" captures the microphone.
        arguments.append("--audio-source=\(config.audioSource.rawValue)")
    }
    if !config.clipboardAutosyncEnabled && !controlDisabled {
        arguments.append("--no-clipboard-autosync")
    }
    if config.stayAwake && !controlDisabled {
        arguments.append("--stay-awake")
    }
    if config.disableMouseHover && !controlDisabled {
        arguments.append("--no-mouse-hover")
    }

    // Additional scrcpy options (verified against `docs/scrcpy-help.txt` for 5.0.1).
    if effectiveNoControl {
        arguments.append("--no-control")
    }
    if config.alwaysOnTop {
        arguments.append("--always-on-top")
    }
    if config.startFullscreen {
        arguments.append("--fullscreen")
    }
    if config.disableScreensaver {
        arguments.append("--disable-screensaver")
    }
    if config.timeLimitMinutes > 0 {
        arguments.append("--time-limit=\(config.timeLimitMinutes * 60)")
    }

    if usesCamera {
        arguments.append("--video-source=camera")
        let cameraId = config.cameraId.trimmingCharacters(in: .whitespacesAndNewlines)
        if cameraId.isEmpty {
            arguments.append("--camera-facing=\(config.cameraFacing.rawValue)")
        } else {
            arguments.append("--camera-id=\(cameraId)")
        }

        if !cameraSize.isEmpty {
            arguments.append("--camera-size=\(cameraSize)")
        }
        if config.cameraFps > 0 {
            arguments.append("--camera-fps=\(config.cameraFps)")
        }
        if config.cameraTorch {
            arguments.append("--camera-torch")
        }
    } else {
        // --display-id mirrors an existing display; it cannot be combined with
        // --new-display (virtual display / app launch) or camera mode.
        if config.displayId > 0, !launchesApp, !config.virtualDisplayEnabled {
            arguments.append("--display-id=\(config.displayId)")
        }

        // Verified scrcpy 5.0.1: with --no-control these control-only features
        // abort the launch ("Cannot request to turn screen off if control is
        // disabled"), so they are suppressed in view-only mode.
        if config.turnScreenOff && !controlDisabled {
            arguments.append("--turn-screen-off")
        }

        if launchesApp {
            // --new-display accepts an empty value, using the main display's
            // dimensions and DPI. App launches always win over camera mode.
            if let display = config.newDisplayArgument {
                arguments.append("--new-display=\(display)")
            } else {
                arguments.append("--new-display")
            }
            // A '+' prefix is verified scrcpy 5.0.1 syntax for force-stop then
            // start, making repeated shortcut launches deterministic.
            let package = appPackage.hasPrefix("+") ? appPackage : "+\(appPackage)"
            arguments.append("--start-app=\(package)")
        } else if let display = config.newDisplayArgument {
            arguments.append("--new-display=\(display)")
        }

        // Verified scrcpy 5.0.1: --display-orientation accepts 0, 90, 180 and
        // 270 and sets the initial orientation of the (virtual) display.
        // `.auto` emits no flag and keeps the device/app in charge.
        if let orientation = config.displayOrientation.scrcpyValue {
            arguments.append("--display-orientation=\(orientation)")
        }
    }

    if config.hidInputEnabled && !controlDisabled {
        arguments.append("--keyboard=uhid")
        arguments.append("--mouse=uhid")
    }
    if config.printFPS {
        arguments.append("--print-fps")
    }

    if config.recordEnabled, let recordPath {
        arguments.append("--record=\(recordPath.path)")
        arguments.append("--record-format=\(config.recordFormat.rawValue)")
        if config.recordOrientation != .auto {
            arguments.append("--record-orientation=\(config.recordOrientation.rawValue)")
        }
    }

    return arguments
}

enum ScrcpyCommandFormatter {
    /// Produces a POSIX-safe command for Terminal without invoking a shell in
    /// Mirandro itself. Single quotes are escaped using the standard '"'"'
    /// sequence, and the scrcpy executable is included explicitly.
    static func command(executable: String, arguments: [String]) -> String {
        ([executable] + arguments).map(shellQuote).joined(separator: " ")
    }

    private static func shellQuote(_ value: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
        if !value.isEmpty, value.unicodeScalars.allSatisfy({ safe.contains($0) }) {
            return value
        }
        return "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
}
