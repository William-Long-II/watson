"""Watson script: `pw` lists new random passwords to copy.

Words: how long (8 to 64); none gives 20. Everything is done in Python
itself, with no other program started, so it is quick on every system.
"""
import json
import os
import secrets
import string
import sys

# Letters, digits and a few signs that need no escaping anywhere.
CHARACTERS = string.ascii_letters + string.digits + "!#%+=?@_-"

words = os.environ.get("WATSON_QUERY", "").strip()
length = int(words) if words.isdecimal() and len(words) <= 3 else 20
length = max(8, min(length, 64))

items = []
for _ in range(5):
    password = "".join(secrets.choice(CHARACTERS) for _ in range(length))
    items.append({
        "title": password,
        "subtitle": f"{length} characters: Enter copies it",
        "icon": "🔑",
        "actions": [{"type": "copy_clipboard", "content": password}],
    })
json.dump({"version": 2, "items": items}, sys.stdout)
