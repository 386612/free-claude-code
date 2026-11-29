# FCC for iOS

This directory contains the native iOS application and its build configuration.

## Current status

The first milestone adds a SwiftUI application shell and a GitHub Actions workflow that packages an unsigned device IPA. It does not run FCC yet.

## Runtime architecture

FCC is a Python application. iOS does not support installing or running a standalone Python executable or launching arbitrary subprocesses. The intended architecture is:

1. Embed CPython 3.14 in the iOS app.
2. Build every required native Python extension for the iOS arm64 device target and package each extension using the iOS framework layout.
3. Adapt FCC startup so the FastAPI/ASGI server runs in-process, without a subprocess or desktop CLI.
4. Present the existing FCC Admin UI in an in-app web view and bridge app lifecycle and configuration to the embedded runtime.
5. Replace unsupported external CLI integrations with in-process or iOS-native equivalents where possible.

The dependency audit must determine which providers and integrations can be retained. This initial app shell is deliberately explicit that the runtime is not ready; it must not report FCC as running until the embedded server passes a real device test.

## Build

The Build iOS IPA workflow uses a macOS runner, Xcode, and XcodeGen. It creates an unsigned IPA for an iOS device. The IPA requires signing before normal installation.
