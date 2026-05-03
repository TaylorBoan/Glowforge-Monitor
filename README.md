# Glowforge Status

Glowforge Status is a small macOS menu bar app for checking Glowforge machine status without keeping the Glowforge web app open.

The app signs in through Glowforge's website, reads the authenticated machine API, and shows machine state, active print name, remaining print time, and progress from the menu bar.

## Features

- macOS menu bar popover
- Glowforge web sign-in using an embedded `WKWebView`
- Authenticated machine status refresh
- Live countdown for active prints
- Progress bar for print jobs
- 30-second background polling while signed in
- Sign out by clearing local web session data

## Requirements

- macOS
- Xcode with SwiftUI support
- A Glowforge account

## Run

1. Open `Glowforge Status.xcodeproj` in Xcode.
2. Select the `Glowforge Status` scheme.
3. Build and run the app.
4. Click the menu bar rays icon.
5. Sign in with your Glowforge account.

## Project Structure

- `Glowforge Status/Glowforge_StatusApp.swift` - app entry point and menu bar setup
- `Glowforge Status/ContentView.swift` - menu bar popover UI
- `Glowforge Status/LoginView.swift` - sign-in panel and web view
- `Glowforge Status/GlowforgeService.swift` - authentication, polling, and machine API access
- `Glowforge Status/Models.swift` - decoded API models and UI helpers

## Notes

This project uses Glowforge's authenticated web session cookies to call `https://app.glowforge.com/api/users/machines`. The endpoint is not documented here as a public API, so changes on Glowforge's side may require updates to the app.
