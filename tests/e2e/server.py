import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

PORT = int(sys.argv[1])
STATE_PATH = sys.argv[2] if len(sys.argv) > 2 else None
BASE = "http://127.0.0.1:" + str(PORT)
JPEG = b"\xff\xd8\xff\xe0\x00\x10JFIF\x00" + b"\x00" * 64 + b"\xff\xd9"
AUTH_TOKEN = "fixture-auth"
FIXTURE_USER = "fixture@example.com"
FIXTURE_PASS = "fixture-pass"

FEED1 = (
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">'
    "<channel><title>E2EFeed</title>"
    "<item><title>Image Article</title>"
    "<link>" + BASE + "/a1</link>"
    "<description>Image article summary.</description>"
    "<content:encoded>&lt;p&gt;Before image.&lt;/p&gt;"
    "&lt;img src=\"" + BASE + "/img1.jpg\" alt=\"Fixture pic\" /&gt;"
    "&lt;p&gt;After image.&lt;/p&gt;</content:encoded></item>"
    "<item><title>Summary Article</title>"
    "<link>" + BASE + "/a2</link>"
    "<description>Fish &amp; chips &lt;3</description></item>"
    "</channel></rss>"
)

FEED2 = (
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">'
    "<channel><title>E2ELater</title>"
    "<item><title>Later Article</title>"
    "<link>" + BASE + "/b1</link>"
    "<description>Later summary.</description>"
    "<content:encoded>&lt;p&gt;Never fetched.&lt;/p&gt;</content:encoded></item>"
    "</channel></rss>"
)


def greader_item(item_id, title, href, summary, content, published, read=False):
    categories = ["user/-/state/com.google/read"] if read else []
    return {
        "id": item_id,
        "title": title,
        "canonical": [{"href": href}],
        "summary": {"content": summary},
        "content": {"content": content},
        "author": "Fixture",
        "published": published,
        "categories": categories,
    }


FEED1_ID = "feed/" + BASE + "/feed1.xml"
FEED2_ID = "feed/" + BASE + "/feed2.xml"

STREAM_ITEMS = {
    FEED1_ID: [
        greader_item(
            "tag:google.com,2005:reader/item/fixture1",
            "Fixture One",
            BASE + "/a1",
            "First unread summary.",
            "<p>First unread body.</p>",
            1704067200,
        ),
        greader_item(
            "tag:google.com,2005:reader/item/fixture2",
            "Fixture Two",
            BASE + "/a2",
            "Second unread summary.",
            "<p>Second unread body.</p>",
            1704153600,
        ),
        greader_item(
            "tag:google.com,2005:reader/item/fixture-read",
            "Read Fixture Article",
            BASE + "/a3",
            "Already read summary.",
            "<p>Already read body.</p>",
            1703980800,
            read=True,
        ),
    ],
    FEED2_ID: [
        greader_item(
            "tag:google.com,2005:reader/item/fixture3",
            "Fixture Three",
            BASE + "/b1",
            "Third feed summary.",
            "<p>Third feed body.</p>",
            1704240000,
        ),
    ],
}

SUBSCRIPTIONS = {
    "subscriptions": [
        {
            "id": FEED1_ID,
            "title": "Fixture One",
            "htmlUrl": BASE + "/feed1.xml",
            "categories": [{"id": "user/-/label/Tech", "label": "Tech"}],
        },
        {
            "id": FEED2_ID,
            "title": "Fixture Two",
            "htmlUrl": BASE + "/feed2.xml",
            "categories": [],
        },
    ]
}


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body, ctype="application/json"):
        if isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _authed(self):
        return self.headers.get("Authorization") == "GoogleLogin auth=" + AUTH_TOKEN

    def _read_form(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length).decode() if length else ""
        return parse_qs(raw)

    def do_GET(self):
        split = urlsplit(self.path)
        path = split.path
        routes = {
            "/feed1.xml": (FEED1.encode(), "application/rss+xml"),
            "/feed2.xml": (FEED2.encode(), "application/rss+xml"),
            "/img1.jpg": (JPEG, "image/jpeg"),
        }
        if path in routes:
            body, ctype = routes[path]
            self._send(200, body, ctype)
            return
        if path.startswith("/api/greader.php/"):
            if not self._authed():
                self._send(401, "Unauthorized", "text/plain")
                return
            query = parse_qs(split.query)
            if path.endswith("/subscription/list"):
                self._send(200, json.dumps(SUBSCRIPTIONS))
                return
            if path.endswith("/stream/items/contents") or "/stream/contents/" in path:
                stream = query.get("s", [""])[0]
                if not stream and "/stream/contents/" in path:
                    from urllib.parse import unquote

                    stream = unquote(path.split("/stream/contents/", 1)[1])
                items = list(STREAM_ITEMS.get(stream, []))
                exclude = query.get("xt", [""])[0]
                if "com.google/read" in exclude:
                    items = [
                        item
                        for item in items
                        if "user/-/state/com.google/read" not in item["categories"]
                    ]
                try:
                    count = int(query.get("n", ["20"])[0])
                except ValueError:
                    count = 20
                try:
                    start = int(query.get("c", ["0"])[0] or 0)
                except ValueError:
                    start = 0
                page = items[start : start + count]
                payload = {"id": stream, "items": page}
                if start + count < len(items):
                    payload["continuation"] = str(start + count)
                self._send(200, json.dumps(payload))
                return
            if path.endswith("/reader/api/0/token"):
                self._send(200, "fixture-token", "text/plain")
                return
        self._send(404, "not found", "text/plain")

    def do_POST(self):
        split = urlsplit(self.path)
        path = split.path
        if path.endswith("/accounts/ClientLogin"):
            form = self._read_form()
            email = form.get("Email", [""])[0]
            passwd = form.get("Passwd", [""])[0]
            if email == FIXTURE_USER and passwd == FIXTURE_PASS:
                self._send(
                    200,
                    json.dumps(
                        {"SID": "fixture-sid", "LSID": "fixture-lsid", "Auth": AUTH_TOKEN}
                    ),
                )
            else:
                self._send(401, "Unauthorized", "text/plain")
            return
        if path.endswith("/reader/api/0/edit-tag"):
            if not self._authed():
                self._send(401, "Unauthorized", "text/plain")
                return
            form = self._read_form()
            marks = form.get("i", [])
            action = form.get("a", [""])[0]
            if STATE_PATH:
                with open(STATE_PATH, "a") as fh:
                    fh.write(json.dumps({"marks": marks, "a": action}) + "\n")
            self._send(200, "OK", "text/plain")
            return
        self._send(404, "not found", "text/plain")

    def log_message(self, format, *args):
        pass


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
