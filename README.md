# Football Scores

Live football scores for your Mac, in a native app. It covers the **Premier League**, **Championship**, **La Liga** and **Champions League**, and puts the teams you follow first.

[**Download the latest version**](https://github.com/nicknln/footie/releases/latest) (macOS 26 or later, Apple silicon or Intel)

![The timeline of matches, with a summary of the week beside it](docs/timeline.png)

## What it does

- **Timeline:** results, live matches and fixtures in one list that opens at now.
- **Teams you follow:** their matches stand out in club colours, tagged home or away. Each team's page has its results, fixtures and season so far.
- **Alerts:** get told about kick-offs, goals and full time, and mute any match you don't want to hear about.
- **Menu bar:** live scores and today's results take turns, for your teams or every match, without opening the window.
- **This Week:** the biggest win, who climbed or fell, who was sent off, and how the table moved.
- **Ask:** type or say a question, such as "How many points are Arsenal and Man City apart?" or "Who do Leeds play next?"
- **Hide scores:** cover up finished matches until you've watched them, and find out whether one is worth your time without spoilers.
- **Light and dark:** follow your Mac, or choose one.

<img src="docs/match.png" alt="An opened match, with both teams' positions, form, kick-off, ground and competition" width="620">

## Install

1. Download the file ending in `.pkg` from [the latest release](https://github.com/nicknln/footie/releases/latest) and open it.
2. macOS blocks it, because it isn't signed with an Apple Developer account. Click **Done**.
3. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
4. Follow the installer, then open **Football Scores** from Applications.

You only do this once. The app looks for new versions when it opens and once a day after that, and installs them when you click **Update Now**.

## Keyboard shortcuts

| Shortcut | What it does |
|---|---|
| ⌘F | Ask a question |
| ⇧⌘F | Ask out loud |
| ⌘T | Jump to now |
| ⌘1 | Timeline |
| ⌘2 to ⌘5 | League pages |
| ⌘6 | This Week |
| ⇧⌘O | Show only your teams |
| ⇧⌘E | Hide or show scores |
| ⇧⌘D | Switch between light and dark |
| ⌘R | Refresh |

## Privacy

There's no account, no tracking and no ads. The teams you follow are saved only on your Mac. Questions are answered there too, and your voice is turned into text on your Mac without being recorded.

The app connects to ESPN for scores and crests, and to GitHub for updates.

## Apple Intelligence

Match recaps, the weekly summary and some answers use Apple's on-device model. Scores and numbers always come from the score feed, never from the AI. With Apple Intelligence turned off, the app writes simpler sentences itself.

## Build it yourself

You need Xcode 26 or later. There are no other dependencies.

1. Open `FootballScores.xcodeproj`.
2. Choose the **FootballScores** scheme and press ⌘R to run, or ⌘U to test.

| Folder | What's in it |
|---|---|
| `FootballScores` | The app |
| `FootballScoresUpdater` | The helper that installs updates |
| `FootballScoresWidget` | Desktop widgets, which aren't in the released app yet |
| `FootballScoresTests` | Tests |
| `Scripts` | The installer script |

<details>
<summary>Releasing a new version</summary>

1. Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in the project.
2. Add what changed at the top of `FootballScores/WhatsNew.swift`.
3. Run `Scripts/make-pkg.sh`.
4. Create a GitHub release tagged with the version, such as `v1.8`, and attach both the `.pkg` and `latest.json` from `build/pkg`. Without `latest.json`, the app can't find the update.

</details>

## Good to know

Scores come from an unofficial ESPN feed, which could change or stop at any time. This app isn't connected to ESPN, Apple, or any league or club. Club names and crests belong to their owners.
