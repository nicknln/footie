# Football Scores

A native macOS app for live football scores, fixtures and tables from the Premier League, Championship, La Liga and Champions League. Built with SwiftUI and no third-party code.

## Install

1. Download the `.pkg` from [Releases](https://github.com/nicknln/footie/releases/latest) and open it.
2. The installer isn't signed by an Apple developer, so macOS blocks it the first time. Go to **System Settings > Privacy & Security**, click **Open Anyway**, then open it again.

It needs macOS 26 or later. Match recaps and some answers use Apple Intelligence, and the app writes simpler ones itself when that's off.

The app looks for a new version each time it opens and once a day after that, and offers it in the sidebar. To check yourself, choose **Football Scores > Check for Updates…**. Updates install themselves from version 1.4 on.

## Build

Open `FootballScores.xcodeproj` in Xcode, or make the installer with:

    Scripts/make-pkg.sh

For a new version, raise `MARKETING_VERSION` in the project, add what changed at the top of `FootballScores/WhatsNew.swift`, make the installer, and attach it to a GitHub release tagged with the version, such as `v1.2`.

Scores come from an unofficial ESPN feed that could change or stop at any time. Club names and crests belong to their owners.
