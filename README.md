# Garnet Game Center

Apple Game Center (`GameKit.framework`) and iCloud (`NSUbiquitousKeyValueStore`) platform services provider implementing `Garnet::Services::Backend` for macOS and iOS.

## Features

- **Objective-C GameKit Bridge (`native/game_center.m`)**: compiles cleanly with ARC against `-framework GameKit -framework Foundation`, wrapping `GKLocalPlayer`, `GKAchievement`, `GKLeaderboard`, `GKAccessPoint`, and `NSUbiquitousKeyValueStore`.
- **Unified `Garnet::Services::Backend` (`provider_name == "game_center"`)**:
  - Local player authentication & display name.
  - Native 0–100% achievement progress & unlocks.
  - Leaderboard score submission & scoped queries (`Global`, `Friends`).
  - iCloud key-value cloud saves (`cloud_write`, `cloud_read`, `cloud_delete`, `cloud_list`).
- **Game Center-specific APIs**: `AccessPointLocation`, `show_access_point`, `hide_access_point`, `present_dashboard`, `icloud_available?`, `underage?`.
