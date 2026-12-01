"""In-process FCC server lifecycle for the embedded iOS runtime."""

from __future__ import annotations

import asyncio
import os
import threading
import traceback
from pathlib import Path
from typing import Any

_SERVER_THREAD: threading.Thread | None = None
_SERVER: Any = None
_SERVER_ERROR: str | None = None
_READY = threading.Event()
_RESTART_REQUESTED = threading.Event()
_LOCK = threading.Lock()


def _prepare_environment() -> None:
    home = Path.home()
    config = home / ".fcc"
    (config / "logs").mkdir(parents=True, exist_ok=True)
    (config / "auth").mkdir(parents=True, exist_ok=True)
    (config / "code").mkdir(parents=True, exist_ok=True)
    os.environ["HOST"] = "127.0.0.1"
    os.environ["FCC_OPEN_BROWSER"] = "0"
    # iOS CPython omits _multiprocessing; avoid Loguru enqueue queues.
    os.environ["FCC_LOGURU_ENQUEUE"] = "0"
    os.environ["LOG_FILE"] = str(config / "logs" / "server.log")
    os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
    # The isolated iOS CPython build has no system CA bundle. Use the
    # bundled certifi roots while keeping normal TLS certificate validation.
    import certifi

    ca_bundle = certifi.where()
    if not Path(ca_bundle).is_file():
        raise RuntimeError(f"certifi CA bundle is missing: {ca_bundle}")
    os.environ["SSL_CERT_FILE"] = ca_bundle
    os.environ["REQUESTS_CA_BUNDLE"] = ca_bundle
    os.environ["CURL_CA_BUNDLE"] = ca_bundle


def _serve() -> None:
    global _SERVER, _SERVER_ERROR

    try:
        _prepare_environment()
        from uvicorn import Config, Server

        from free_claude_code.cli.commands import load_server_settings
        from free_claude_code.runtime.bootstrap import build_asgi_app

        while True:
            _RESTART_REQUESTED.clear()
            settings = load_server_settings().model_copy(
                update={"host": "127.0.0.1", "open_admin_browser": False}
            )
            app = build_asgi_app(settings, restart_callback=_request_restart)

            class IOSServer(Server):
                async def startup(self, sockets=None) -> None:
                    await super().startup(sockets)
                    if self.started and not self.should_exit:
                        app.runtime.http_started()
                        _READY.set()

                async def shutdown(self, sockets=None) -> None:
                    app.runtime.begin_shutdown()
                    await super().shutdown(sockets)

                async def serve(self, sockets=None) -> None:
                    try:
                        await super().serve(sockets)
                    finally:
                        app.runtime.begin_shutdown()
                        await app.runtime.close()

            config = Config(
                app,
                host="127.0.0.1",
                port=settings.port,
                log_config=None,
                access_log=False,
                lifespan="on",
                loop="asyncio",
                http="h11",
                ws="none",
                timeout_graceful_shutdown=5,
            )
            server = IOSServer(config)
            _SERVER = server
            asyncio.run(server.serve())
            if _RESTART_REQUESTED.is_set():
                continue
            if not _READY.is_set() and not _SERVER_ERROR:
                _SERVER_ERROR = "FCCサーバーが起動前に終了しました。"
            break
    except BaseException:
        _SERVER_ERROR = traceback.format_exc()
    finally:
        _READY.set()


def _request_restart() -> None:
    _RESTART_REQUESTED.set()
    server = _SERVER
    if server is not None:
        server.should_exit = True


def start_server(timeout: float = 45.0) -> int:
    """Start FCC once and return its loopback HTTP port after readiness."""
    global _SERVER_THREAD, _SERVER_ERROR

    with _LOCK:
        if _SERVER is not None and _SERVER.started and not _SERVER.should_exit:
            return int(_SERVER.config.port)
        if _SERVER_THREAD is None or not _SERVER_THREAD.is_alive():
            _READY.clear()
            _SERVER_ERROR = None
            _SERVER_THREAD = threading.Thread(
                target=_serve,
                name="fcc-ios-server",
                daemon=True,
            )
            _SERVER_THREAD.start()

    if not _READY.wait(timeout):
        raise RuntimeError("FCCサーバーの起動がタイムアウトしました。")
    if _SERVER_ERROR:
        raise RuntimeError(_SERVER_ERROR)
    if _SERVER is None or not _SERVER.started:
        raise RuntimeError("FCCサーバーが起動状態になりませんでした。")
    return int(_SERVER.config.port)


def stop_server(timeout: float = 6.0) -> None:
    """Request graceful server shutdown when the app is terminating."""
    _RESTART_REQUESTED.clear()
    server = _SERVER
    thread = _SERVER_THREAD
    if server is not None:
        server.should_exit = True
    if thread is not None and thread.is_alive():
        thread.join(timeout)
