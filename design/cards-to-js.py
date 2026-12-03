"""Make bees/cards.js from bees/cards.json, the one source of Bee Kingdom's card data.

The iPhone app reads cards.json directly. The web pages need a plain script, so this writes
cards.js with the same data as window.BeeCards (MEADOWS, MISSIONS, … as before). It also
rewrites cards.json tidily, one card per line, so it stays easy to edit by hand.

    python3 design/cards-to-js.py
"""
import json
from pathlib import Path

BEES = Path(__file__).resolve().parent.parent / "bees"
SRC, OUT = BEES / "cards.json", BEES / "cards.js"

# cards.json key -> name the web pages use
NAMES = {
    "meadows": "MEADOWS", "missions": "MISSIONS", "dice": "DICE", "terms": "TERMS", "hives": "HIVES",
    "start": "START", "paperNest": "PAPER_NEST", "levels": "LEVELS", "maxResource": "MAX_RESOURCE",
    "target": "TARGET", "diceTotal": "DICE_TOTAL", "awards": "AWARDS",
}


def one_line(v):
    return json.dumps(v, ensure_ascii=False, separators=(", ", ": "))


def tidy(data):
    """JSON with each list item on its own line."""
    parts = []
    for k, v in data.items():
        if isinstance(v, list):
            body = ",\n".join("  " + one_line(x) for x in v)
            parts.append(f' "{k}": [\n{body}\n ]')
        else:
            parts.append(f' "{k}": {one_line(v)}')
    return "{\n" + ",\n".join(parts) + "\n}\n"


def main():
    data = json.loads(SRC.read_text())
    SRC.write_text(tidy(data))
    lines = [
        "/* Bee Kingdom card data for the web pages, made from cards.json by design/cards-to-js.py.",
        "   Don't edit this file: edit bees/cards.json and run the script. */",
        "(function (root) {",
        "'use strict';",
        "const D = " + tidy({k: v for k, v in data.items() if k != "about"}).rstrip() + ";",
        "root.BeeCards = {",
    ]
    lines += [f"  {js}: D.{key}," for key, js in NAMES.items()]
    lines += ["};", "})(window);", ""]
    OUT.write_text("\n".join(lines))
    print(f"wrote {OUT.relative_to(BEES.parent)} and tidied {SRC.relative_to(BEES.parent)}")


if __name__ == "__main__":
    main()
