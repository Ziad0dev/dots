"""HTTP request handler for hello-page."""

from __future__ import annotations

import json
import os
import re
import sys
from collections.abc import Callable
from datetime import date
from http.server import BaseHTTPRequestHandler

from hello_page.auth import (
    ADMIN_SESSION_TTL, admin_auth_enabled, auth_blocked, check_password, cookie_value,
    guest_gate_on, make_admin_token, record_auth_failure, record_auth_success,
    same_secret, verify_admin_token,
)
from hello_page.config import (
    STATIC, JsonDict, JsonValue, as_bool, as_dict, as_str, get_cfg,
    her_today, load_json, refresh_config, str_field,
)
from hello_page.content import payload_archive, payload_today, push, send_heart, verse_state
from hello_page.db import (
    admin_snapshot, insert_heart, insert_her_message, insert_him_reply,
    mark_her_read, record_visit, seen_map, thread, touch_seen, upsert_note,
)
from hello_page.live import payload_live
from hello_page.me import payload_me
from hello_page.static_files import serve_static_file

AUDIO_RE = re.compile(r"/audio/[A-Za-z0-9._-]+\.(mp3|m4a|ogg|opus|wav|flac)")
ASSET_RE = re.compile(r"/[A-Za-z0-9._-]+\.(css|js|svg|png|ico|webmanifest|woff2)")


class Handler(BaseHTTPRequestHandler):
    server_version = "quiet/1.0"
    timeout = 30

    def log_message(self, format: str, *args: object) -> None:
        if get_cfg().get("access_log"):
            sys.stderr.write(f"{self.address_string()} {format % args}\n")

    def send_json(
        self,
        obj: JsonDict,
        status: int = 200,
        extra_headers: list[tuple[str, str]] | None = None,
    ) -> None:
        body = json.dumps(obj).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Robots-Tag", "noindex, nofollow")
        for name, value in extra_headers or ():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(body)

    def read_json(self) -> JsonDict:
        try:
            length = int(self.headers.get("Content-Length", 0))
            if length < 0 or length > 65536:
                return {}
            parsed: JsonValue = json.loads(self.rfile.read(length) or b"{}")
            return as_dict(parsed)
        except (OSError, ValueError):
            return {}

    def cookie(self, wanted: str) -> str:
        for part in self.headers.get("Cookie", "").split(";"):
            name, _, value = part.strip().partition("=")
            if name == wanted:
                return value
        return ""

    def invited(self) -> bool:
        val = self.cookie("invited")
        return bool(val) and same_secret(val, cookie_value())

    def is_https(self) -> bool:
        return as_bool(get_cfg().get("https"), True) or (
            self.headers.get("X-Forwarded-Proto", "").lower() == "https"
        )

    def client_ip(self) -> str:
        peer = str(self.client_address[0])
        if peer in ("127.0.0.1", "::1", "::ffff:127.0.0.1"):
            hops = [h.strip() for h in self.headers.get("X-Forwarded-For", "").split(",") if h.strip()]
            if hops:
                return hops[-1]
        return peer

    def _verify_admin_password(self, data: JsonDict) -> bool:
        ip = self.client_ip()
        if auth_blocked(ip):
            self.send_json({"ok": False, "error": "too many attempts, try again shortly"}, 429)
            return False
        pw = data.get("password")
        if isinstance(pw, str) and pw and check_password(pw):
            record_auth_success(ip)
            return True
        if pw is not None:
            record_auth_failure(ip)
        self.send_json({"ok": False, "error": "wrong password"}, 403)
        return False

    def require_admin(self, data: JsonDict) -> bool:
        if not admin_auth_enabled():
            self.send_json({"ok": False, "error": "admin password not configured"}, 403)
            return False
        if verify_admin_token(self.cookie("admin_session")):
            return True
        return self._verify_admin_password(data)

    def _check_guest_gate(self, path: str) -> bool:
        if not guest_gate_on():
            return True
        cfg = get_cfg()
        token = as_str(cfg.get("guest_token")).strip()
        if same_secret(path, "/k/" + token):
            secure = "; Secure" if as_bool(cfg.get("https"), True) else ""
            self.send_response(302)
            self.send_header("Location", "/")
            self.send_header(
                "Set-Cookie",
                f"invited={cookie_value()}; Path=/; Max-Age=63072000; HttpOnly; SameSite=Lax{secure}",
            )
            self.end_headers()
            return False
        admin_path = "/" + as_str(cfg.get("admin_path")).strip("/")
        if not self.invited() and path != admin_path:
            self.send_error(404)
            return False
        return True

    def _send_robots(self) -> None:
        body = b"User-agent: *\nDisallow: /\n"
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _serve_index(self) -> None:
        record_visit(her_today().isoformat())
        touch_seen("her")
        serve_static_file(self, os.path.join(STATIC, "index.html"), cache=False)

    def _serve_game(self) -> None:
        if as_bool(get_cfg().get("game_enabled"), True):
            serve_static_file(self, os.path.join(STATIC, "game.html"), cache=False)
        else:
            self.send_error(404)

    def _handle_get_page(self, path: str) -> bool:
        admin_path = "/" + as_str(get_cfg().get("admin_path")).strip("/")
        pages: dict[str, Callable[[], None]] = {
            "/": self._serve_index,
            "/me": lambda: serve_static_file(self, os.path.join(STATIC, "me.html"), cache=False),
            "/game": self._serve_game,
            admin_path: lambda: serve_static_file(self, os.path.join(STATIC, "admin.html"), cache=False),
            "/robots.txt": self._send_robots,
        }
        fn = pages.get(path)
        if fn is None:
            return False
        fn()
        return True

    def _handle_get_api(self, path: str) -> bool:
        routes: dict[str, Callable[[], JsonDict]] = {
            "/api/today": payload_today,
            "/api/archive": payload_archive,
            "/api/thread": lambda: {"messages": thread(), "seen": seen_map()},
            "/api/poems": lambda: {"poems": load_json("poems.json", [])},
            "/api/live": payload_live,
            "/api/me": payload_me,
        }
        fn = routes.get(path)
        if fn is None:
            return False
        self.send_json(fn())
        return True

    def do_GET(self) -> None:
        refresh_config()
        path = self.path.split("?")[0].rstrip("/") or "/"
        if not self._check_guest_gate(path):
            return
        if self._handle_get_page(path) or self._handle_get_api(path):
            return
        if AUDIO_RE.fullmatch(path):
            serve_static_file(self, os.path.join(STATIC, "audio", os.path.basename(path)))
        elif ASSET_RE.fullmatch(path):
            serve_static_file(self, os.path.join(STATIC, path.lstrip("/")))
        else:
            self.send_error(404)

    def do_HEAD(self) -> None:
        self.do_GET()

    def _post_message(self, data: JsonDict) -> None:
        body = str_field(data, "body")
        if not body:
            self.send_json({"ok": False, "error": "nothing to send"}, 400)
            return
        if not insert_her_message(body):
            self.send_json({"ok": False, "error": "slow down a moment"}, 429)
            return
        touch_seen("her")
        push(body[:400], tags="love_letter", title=as_str(get_cfg().get("her_name")))
        self.send_json({"ok": True, "messages": thread(), "seen": seen_map()})

    def _post_heart(self, _data: JsonDict) -> None:
        if not insert_heart():
            self.send_json({"ok": True, "throttled": True})
            return
        self.send_json({"ok": send_heart()})

    def _post_admin_login(self, data: JsonDict) -> None:
        if not admin_auth_enabled():
            self.send_json({"ok": False, "error": "admin password not configured"}, 403)
            return
        ip = self.client_ip()
        if auth_blocked(ip):
            self.send_json({"ok": False, "error": "too many attempts, try again shortly"}, 429)
            return
        if not check_password(data.get("password")):
            record_auth_failure(ip)
            self.send_json({"ok": False, "error": "wrong password"}, 403)
            return
        record_auth_success(ip)
        secure = "; Secure" if self.is_https() else ""
        cookie = (
            f"admin_session={make_admin_token()}; Path=/api/admin; "
            f"Max-Age={ADMIN_SESSION_TTL}; HttpOnly; SameSite=Strict{secure}"
        )
        self.send_json({"ok": True}, extra_headers=[("Set-Cookie", cookie)])

    def _post_admin_logout(self, _data: JsonDict) -> None:
        secure = "; Secure" if self.is_https() else ""
        cookie = f"admin_session=; Path=/api/admin; Max-Age=0; HttpOnly; SameSite=Strict{secure}"
        self.send_json({"ok": True}, extra_headers=[("Set-Cookie", cookie)])

    def _post_admin_note(self, data: JsonDict) -> None:
        if not self.require_admin(data):
            return
        body = str_field(data, "body")
        day = str_field(data, "day", her_today().isoformat())
        if body is None or day is None:
            self.send_json({"ok": False, "error": "bad input"}, 400)
            return
        day = day or her_today().isoformat()
        try:
            date.fromisoformat(day)
        except ValueError:
            self.send_json({"ok": False, "error": "bad date"}, 400)
            return
        upsert_note(day, body)
        self.send_json({"ok": True})

    def _post_admin_reply(self, data: JsonDict) -> None:
        if not self.require_admin(data):
            return
        body = str_field(data, "body")
        if not body:
            self.send_json({"ok": False, "error": "nothing to send"}, 400)
            return
        insert_him_reply(body)
        touch_seen("him")
        self.send_json({"ok": True, "messages": thread()})

    def _post_admin_read(self, data: JsonDict) -> None:
        if self.require_admin(data):
            mark_her_read()
            self.send_json({"ok": True})

    def _post_admin_state(self, data: JsonDict) -> None:
        if not self.require_admin(data):
            return
        notes, hearts, last_visit = admin_snapshot()
        touch_seen("him")
        self.send_json({
            "ok": True,
            "messages": thread(),
            "seen": seen_map(),
            "today": her_today().isoformat(),
            "notes": notes,
            "hearts": hearts,
            "last_visit": last_visit,
            "verse": verse_state(),
        })

    def do_POST(self) -> None:
        refresh_config()
        path = self.path.split("?")[0].rstrip("/")
        ctype = (self.headers.get("Content-Type") or "").split(";", 1)[0].strip().lower()
        if ctype != "application/json":
            self.send_json({"ok": False, "error": "Content-Type must be application/json"}, 415)
            return
        data = self.read_json()
        if guest_gate_on() and not path.startswith("/api/admin/") and not self.invited():
            self.send_error(404)
            return
        routes: dict[str, Callable[[JsonDict], None]] = {
            "/api/message": self._post_message,
            "/api/heart": self._post_heart,
            "/api/admin/login": self._post_admin_login,
            "/api/admin/logout": self._post_admin_logout,
            "/api/admin/note": self._post_admin_note,
            "/api/admin/reply": self._post_admin_reply,
            "/api/admin/read": self._post_admin_read,
            "/api/admin/state": self._post_admin_state,
        }
        fn = routes.get(path)
        if fn is None:
            self.send_error(404)
            return
        fn(data)
