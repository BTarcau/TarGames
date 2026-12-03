"""Package the Bee Kingdom card set (bees/card-gallery.html) as one self-contained page for publishing
as a claude.ai artifact: the CSS and JS it loads are inlined, and the paintings are copied beside it.

    python3 design/build-artifact.py <output folder>

The output folder gets index.html plus art/meadows/*.jpg and art/hives/*.jpg.
"""
import re
import shutil
import sys
from pathlib import Path

BEES = Path(__file__).resolve().parent.parent / "bees"


def main(out):
    out = Path(out)
    html = (BEES / "card-gallery.html").read_text()
    # the artifact wraps the page in its own <head>; drop the tags it already provides
    html = re.sub(r'<meta charset="utf-8">\n', "", html)
    html = re.sub(r'<meta name="viewport"[^>]*>\n', "", html)

    def inline_css(m):
        return "<style>\n" + (BEES / m.group(1)).read_text() + "\n</style>"

    def inline_js(m):
        return "<script>\n" + (BEES / m.group(1)).read_text() + "\n</script>"

    html = re.sub(r'<link rel="stylesheet" href="([\w.-]+\.css)">', inline_css, html)
    html = re.sub(r'<script src="([\w.-]+\.js)"></script>', inline_js, html)
    assert 'href="bees.css"' not in html and 'src="art.js"' not in html, "something was not inlined"

    out.mkdir(parents=True, exist_ok=True)
    (out / "index.html").write_text(html)
    files = []
    for sub in ("meadows", "hives"):
        dest = out / "art" / sub
        if dest.exists():
            shutil.rmtree(dest)
        dest.mkdir(parents=True)
        for f in sorted((BEES / "art" / sub).glob("*.jpg")):
            shutil.copy2(f, dest / f.name)
            files.append(f"art/{sub}/{f.name}")
    print("\n".join(files))


if __name__ == "__main__":
    main(sys.argv[1])
