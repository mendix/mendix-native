# Changelog

All notable changes to `mendix-native` package will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).


## [Unreleased]

### Fixed

- We fixed an issue on Android where certain file operations, such as overwriting or moving files, did not consistently preserve file encryption when enabled.

## [v0.3.6] - 2026-12-16

### Fixed

- We fixed an issue on iOS where text inputs were not moved above the on-screen keyboard, so the keyboard could cover the input being edited.

## [v0.3.5] - 2026-09-29

- We fixed an issue on iOS where a deep link that cold-started the app was not delivered to React Native, causing `Linking.getInitialURL()` to return `null`.

## [v0.3.4] - 2026-06-22

- We fixed an issue that could cause iOS apps to restart repeatedly after an OTA update.

## [v0.3.3] - 2026-06-03

- We fixed an issue that could cause Android apps to restart repeatedly after an OTA update.

## [v0.3.2] - Skip

## [v0.3.1] - 2026-01-08

- We added `SessionCookieStore` to persist, restore and clear session cookies on iOS.

## [v0.3.0] - 2025-12-09

- We fixed an issue that caused a FileNotFoundException during file deletion operations.
- We updated mendix-native to support react v19 and react native v0.78.2.

## [v0.1.3] - 2025-12-05

- We introduced AndroidNavigationBar module to get navigation bar height and active status.

## [0.1.2] - 2025-11-17

- We upgraded mendix-native to use React Native’s New Architecture to improve performance and future compatibility.
