# DockKeys 0.1.0 Internal Beta (build 2)

Free. Open an app with a shortcut; press again while it is in front to hide it.

## Build status

Apple Silicon only. The declared development floor is macOS 15.2; runtime testing currently covers macOS 27.2 only. This is an ad-hoc build without Developer ID signing or Apple notarization, not a public distribution package. Gatekeeper may block a downloaded copy on another Mac. Report the message and stop; do not disable system protections or remove quarantine attributes. A signed, notarized build will need a fresh download/install/first-launch test.

manifest.json identifies the version, build, source commit and signing status. An adjacent SHA-256 file checks the archive. No personal configuration or application-access bookmarks are included.

## Install and use

1. Unzip and move DockKeys.app to Applications. Quit other DockKeys copies first.
2. Open it and review Automatic mappings. Global shortcuts start disabled on a new installation.
3. By default, Command + the physical key left of 1 opens the first Dock app; Command + 1 opens the second, continuing through 0. The first key's label depends on your keyboard layout; check the preview.
4. Read the shortcut takeover explanation and enable the switch at the top right. Browser Command + number actions may be replaced; choose Option or other modifiers if preferred.
5. Press a mapped shortcut to open an app, then again to hide it. A brief icon confirms a successful switch.

Uncheck a Dock position to disable its shortcut. Manual supports apps outside the Dock. Pause from the window or menu bar. The gear opens language, menu bar and launch-at-login settings. Check macOS Login Items if approval is requested.

DockKeys needs no Accessibility, Input Monitoring or Screen Recording permission. Manual selection grants read-only app access through the system picker. Automatic mapping reads pinned Dock preferences; the App Store exception remains unreviewed. Automation-tool permissions used during development are separate.

## Update, recovery and removal

- Note the version and build in General, quit, replace the app in the same location, then reopen. The bundle ID stays unchanged to preserve local settings; migration from ad-hoc to a formal signing identity still needs testing.
- Settings: `~/Library/Containers/local.dockkeys.p1/Data/Library/Application Support/DockKeys/configuration.json`. Copy it privately before updating. It contains local access bookmarks; do not publish it.
- Unreadable settings are retained and shortcuts paused. General offers Back Up and Reset Settings.
- To remove: disable Launch at Login, quit DockKeys, then trash the app. Local settings remain for reinstall. After backing up, optionally remove only the DockKeys configuration directory above. Language preferences remain elsewhere in the app container.
- Closing the settings window keeps DockKeys running. Use Quit to stop it completely.

## Feedback

Use TESTING.md and report to the person who invited you: macOS, chip, keyboard layout, version/build, reproduction steps, expected and actual behavior. Never send raw configuration, bookmarks, certificates or account details. Crop screenshots and hide private app names.
