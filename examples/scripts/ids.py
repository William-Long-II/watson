"""Watson script: `id` lists new random IDs (UUIDs) to copy.

Words: how many (1 to 20); none gives 5.
"""
import json
import os
import sys
import uuid

words = os.environ.get("WATSON_QUERY", "").strip()
count = int(words) if words.isdecimal() else 5
count = max(1, min(count, 20))

items = []
for _ in range(count):
    value = str(uuid.uuid4())
    items.append({
        "title": value,
        "subtitle": "Enter copies it",
        "icon": "🆔",
        "actions": [
            {"type": "copy_clipboard", "content": value},
            {"type": "copy_clipboard", "content": value.upper(),
             "label": "Copy in capitals"},
        ],
    })
json.dump({"version": 2, "items": items}, sys.stdout)
