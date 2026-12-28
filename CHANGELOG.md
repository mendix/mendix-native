# Changelog

All notable changes to `mendix-native` package will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- We fixed an issue on iOS where a deep link or universal link that opened the app while it was already running did not reach the app, so the nanoflow registered with the RegisterDeepLink action did not run and SSO sign-in did not continue. This also affected Make it Native.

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
