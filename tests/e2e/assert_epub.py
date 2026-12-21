import sys
import zipfile
from pathlib import Path
from xml.etree import ElementTree

news_dir = Path(sys.argv[1])
results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))


def parse_xhtml(raw):
    return ElementTree.fromstring(raw.decode("utf-8", "replace"))


epubs = {}
for path in sorted(news_dir.rglob("*.epub")):
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        chapter = archive.read("OEBPS/c1.xhtml").decode("utf-8", "replace")
        opf = archive.read("OEBPS/content.opf").decode("utf-8", "replace")
    title = chapter.split("<title>", 1)[1].split("</title>", 1)[0]
    epubs[title] = {"path": path, "names": names, "chapter": chapter, "opf": opf}

mode = sys.argv[2] if len(sys.argv) > 2 else "kept"
if mode == "complete":
    later = epubs.get("Later Article")
    check("later_epub_exists", later is not None)
    if later is not None:
        try:
            parse_xhtml(later["chapter"].encode())
            check("later_xhtml_wellformed", True)
        except ElementTree.ParseError as error:
            check("later_xhtml_wellformed", False, str(error))
else:
    check("later_source_absent", not any("E2ELater" in str(p) for p in news_dir.rglob("*.epub")))

image = epubs.get("Image Article")
check("image_epub_exists", image is not None)
if image is not None:
    check("image_file_embedded", "OEBPS/images/0.jpg" in image["names"], ",".join(image["names"]))
    check("image_manifest_item", "images/0.jpg" in image["opf"])
    check("image_chapter_ref", 'src="images/0.jpg"' in image["chapter"])
    try:
        parse_xhtml(image["chapter"].encode())
        check("image_xhtml_wellformed", True)
    except ElementTree.ParseError as error:
        check("image_xhtml_wellformed", False, str(error))

summary = epubs.get("Summary Article")
check("summary_epub_exists", summary is not None)
if summary is not None:
    try:
        root = parse_xhtml(summary["chapter"].encode())
        check("summary_xhtml_wellformed", True)
        text = "".join(root.itertext())
        check("summary_text_preserved", "Fish & chips" in text and "<3" in text, text.strip()[:80])
    except ElementTree.ParseError as error:
        check("summary_xhtml_wellformed", False, str(error))
        check("summary_text_preserved", False, str(error))

passed = 0
for name, ok, detail in results:
    print(("PASS " if ok else "FAIL ") + name + ((" :: " + detail) if detail and not ok else ""))
    passed += 1 if ok else 0
print("asserts_passed=%d asserts_failed=%d" % (passed, len(results) - passed))
sys.exit(0 if passed == len(results) else 1)
