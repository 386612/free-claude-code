# FCC for iOS

This directory contains the native iOS application, embedded Python runtime, and unsigned IPA build configuration.

## Implemented

- SwiftUI application with five tabs: Home, Web, Terminal, Claude, and Codex.
- CPython 3.14.10 embedded in the app bundle.
- iOS arm64 build of the `pydantic-core` native extension.
- Bundled FCC Python sources and available universal pure-Python wheels from `uv.lock`.
- In-process FCC ASGI server using Uvicorn, bound only to `127.0.0.1`.
- FCC Admin UI displayed inside `WKWebView`.
- Persistent embedded-Python console in the Terminal tab.
- Claude tab using FCC's Anthropic Messages-compatible API, with server-sent-event streaming and a stop-generation control.
- Codex tab using FCC's OpenAI Responses-compatible API.
- Separate persistent conversation histories for Claude and Codex, with conversation switching, deletion, automatic titles, and the last-used model restored per conversation.
- Image attachments from the iOS photo library for Claude and Codex, compressed before upload and retained with conversation history.
- Visible tool activity while the agent inspects or updates workspace files.
- Message text copy actions and a dedicated connection-settings sheet.
- Model discovery through FCC's `/v1/models` endpoint.
- Workspace selection through the iOS document picker, retaining security-scoped access while the agent view is active.
- Workspace file tools for listing, reading, and searching text files.
- File creation and replacement require an explicit per-write approval in the app.
- Workspace paths are restricted to the selected folder; symlink escapes and common credential files are blocked.
- Japanese translation layer for common Admin labels, buttons, placeholders, and accessibility labels.
- Server restart callback for FCC configuration changes.
- GitHub Actions workflow for an unsigned device IPA.

## Runtime architecture

1. The native app initializes embedded CPython 3.14.
2. The bundled FCC package and Python dependencies are added to the interpreter search path.
3. The app starts FCC's ASGI application in a background Python thread; it does not spawn a Python executable or open a network listener beyond loopback.
4. The Web tab opens the existing Admin UI at the local server's `/admin` route.
5. Claude and Codex tabs call the local FCC Messages and Responses APIs. They use models configured in FCC and can request workspace file tools.
6. The selected workspace is accessed through an iOS security-scoped folder URL. Each agent file write is shown for approval before it is applied.
7. FCC data and configuration are stored in the app's sandbox under `$HOME/.fcc`.

## iOS limitations and remaining validation

This is not yet a verified full-feature-equivalent port.

- The latest Swift changes have not yet been compiled into the final IPA. The final device IPA build is intentionally deferred until implementation is complete.
- The embedded interpreter, native extension loading, server startup, Admin UI, persistence, and configuration-driven restart still require real-device validation.
- Claude and Codex tabs are FCC API clients with workspace file tools; they are not the official Claude or Codex apps and do not launch Claude Code or Codex CLI.
- Claude chat currently supports image attachments. PDF/document attachments, voice input, projects, artifacts, and full interactive connector/MCP management are not implemented yet.
- Workspace tools currently support listing, reading, searching, and approved file writes. Arbitrary shell commands, process execution, and running project test suites are not available in the iOS agent runtime.
- FCC integrations that depend on external CLI executables or arbitrary subprocesses cannot be assumed to work on iOS.
- Proxy authentication must be disabled in FCC or the configured proxy token must be entered in each agent tab.
- iOS may suspend the app in the background; the local FCC server is not guaranteed to remain available while suspended.
- The Japanese translation layer covers common interface strings; untranslated dynamic or newly added labels may remain in English.

## Build

The **Build iOS IPA** workflow uses a macOS runner, Xcode, XcodeGen, and CPython's iOS framework build. It packages an unsigned IPA for iOS devices. The IPA must be signed before normal installation.

No simulator verification is part of this workflow.
