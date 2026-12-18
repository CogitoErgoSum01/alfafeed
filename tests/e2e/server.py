import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1])
BASE = "http://127.0.0.1:" + str(PORT)
JPEG = b"\xff\xd8\xff\xe0\x00\x10JFIF\x00" + b"\x00" * 64 + b"\xff\xd9"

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


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        routes = {
            "/feed1.xml": (FEED1.encode(), "application/rss+xml"),
            "/feed2.xml": (FEED2.encode(), "application/rss+xml"),
            "/img1.jpg": (JPEG, "image/jpeg"),
        }
        hit = routes.get(self.path)
        if hit is None:
            self.send_response(404)
            self.end_headers()
            return
        body, ctype = hit
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format, *args):
        pass


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
