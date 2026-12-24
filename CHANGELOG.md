# Changelog

All notable changes to `mendix-native` package will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

- We added new File System APIs to get the size of a File (`getFileSize`) and write chunks via offset (`writeChunk`), used in 'resume download' functionality. Base64 string variants of `save` and `writeChunk` are available as `saveBase64` and `writeChunkBase64`. `getFileSize` rejects when the file does not exist or its size cannot be determined. `finalizeChunkedFile(filePath, length, destinationPath)` completes a chunked download: it truncates the file to `length`, moves it to `destinationPath` and applies the same encryption (Android) / file protection (iOS) as `save` when encryption is enabled. `writeChunk` and `writeChunkBase64` reject on write failures and invalid offsets instead of crashing on iOS. They also reject an offset past the current end of the file instead of leaving a zero-filled gap. `saveBase64` and `writeChunkBase64` decode base64 strictly on both platforms (padding required, no whitespace or non-alphabet characters). On Android, `writeChunk` no longer releases the blob, so consecutive slices of one blob can be written, and `save`, `saveBase64` and the chunk APIs reject instead of crashing on encryption/keystore errors or malformed blob refs.

## [v1.0.1] - 2026-12-16

### Fixed

- We fixed an issue on iOS where text inputs were not moved above the on-screen keyboard, so the keyboard could cover the input being edited.

- We fixed an intermittent issue where Make it Native could fail to load the app with an "Unable to load script" error, because the Metro bundler was checked at the emulator default address (`10.0.2.2:8081`) instead of the address of the Mendix app.

## [v1.0.0] - 2026-11-04

- We upgraded the react-native to version 0.88.0 and bumped related dependencies.

## [v0.6.2] - 2026-09-29

- We fixed an issue on iOS where a deep link that cold-started the app was not delivered to React Native, causing `Linking.getInitialURL()` to return `null`.

## [v0.6.1] - 2026-09-22

- We made the MxConfiguration.nativeBinaryVersion property public.

## [v0.6.0] - 2026-07-29

- We replaced deprecated React Native APIs with modern supported APIs.

## [v0.5.2] - 2026-07-23

- We addressed a scenario where, in iOS, an Auth dialogue could continuously popup on app startup due to access of either large keychain blob items or blocked items.

## [v0.5.1] - 2026-06-22

- We fixed an issue that could cause iOS apps to restart repeatedly after an OTA update.

## [v0.5.0] - 2026-05-15

- We updated to React Native v0.84.1 and replaced deprecated APIs with modern equivalents.

## [v0.4.1] - 2026-04-22

- We strengthened Android cookie encryption by migrating from `AES/CBC/PKCS7Padding` to `AES/GCM/NoPadding`.

## [v0.4.0] - 2026-04-17

- We upgraded `@op-engineering/op-sqlite` from v15.0.7 to v15.2.5.
- We upgraded core native stack dependencies, including React Native (v0.78.2 -> v0.83.4), React (v19.0.0 -> v19.2.4), and `@react-native-community/cli` (v18.0.1 -> v20.1.2).
- We updated supporting development tooling dependencies (ESLint, Commitlint, Prettier, Lefthook, TypeScript, Turbo, and Release It).

## [v0.3.2] - 2026-01-16

- We updated the `OPSqlite` with compatibility for ANdroid 16kb page alignment.

## [v0.3.1] - 2026-01-08

- We added `SessionCookieStore` to persist, restore and clear session cookies on iOS.

## [v0.3.0] - 2025-12-09

- We fixed an issue that caused a FileNotFoundException during file deletion operations.
- We updated mendix-native to support react v19 and react native v0.78.2.

## [v0.1.3] - 2025-12-05

- We introduced AndroidNavigationBar module to get navigation bar height and active status.

## [0.1.2] - 2025-11-17

- We upgraded mendix-native to use React Native’s New Architecture to improve performance and future compatibility.
