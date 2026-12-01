# FCC for iOS

This directory contains the native iOS application, embedded Python runtime, and unsigned IPA build configuration.

## Implemented

- SwiftUI launcher with Japanese status and error messages.
- CPython 3.14.10 embedded in the app bundle.
- iOS arm64 build of the `pydantic-core` native extension.
- Bundled FCC Python sources and available universal pure-Python wheels from `uv.lock`.
- In-process FCC ASGI server using Uvicorn, bound only to `127.0.0.1`.
- FCC Admin UI displayed inside `WKWebView`.
- Japanese translation layer for common Admin labels, buttons, placeholders, and accessibility labels.
- Server restart callback for FCC configuration changes.
- GitHub Actions workflow for an unsigned device IPA.

## Runtime architecture

1. The native app initializes embedded CPython 3.14.
2. The bundled FCC package and Python dependencies are added to the interpreter search path.
3. The app starts FCC's ASGI application in a background Python thread; it does not spawn a Python executable or open a network listener beyond loopback.
4. The existing Admin UI is opened at the local server's `/admin` route.
5. FCC data and configuration are stored in the app's sandbox under `$HOME/.fcc`.

## iOS limitations and remaining validation

This is not yet a verified full-feature-equivalent port.

- The unsigned IPA build must complete successfully after the latest upstream sync and Swift/Objective-C bridge fixes.
- The embedded interpreter, native extension loading, server startup, Admin UI, persistence, and configuration-driven restart still require real-device validation.
- FCC integrations that depend on launching external CLI executables or arbitrary subprocesses cannot be assumed to work on iOS. They need native/in-process replacements or must be clearly marked unavailable.
- Desktop folder selection and filesystem paths need an iOS document-picker/security-scoped URL implementation.
- iOS may suspend the app in the background; the local FCC server is not guaranteed to remain available while suspended.
- The Japanese translation layer covers common interface strings; untranslated dynamic or newly added labels may remain in English.

## Build

The **Build iOS IPA** workflow uses a macOS runner, Xcode, XcodeGen, and CPython's iOS framework build. It packages an unsigned IPA for iOS devices. The IPA must be signed before normal installation.

No simulator verification is part of this workflow.
