"""Watson script: `emoji` finds an emoji by name and copies it.

Words: part of a name, such as `heart` or `thumbs`. Add your own to
EMOJI below; Watson shows 50 rows at most, so the keyword and a
space alone lists all of these but no more.
"""
import json
import os
import sys

EMOJI = {
    "grinning face": "😀", "laughing": "😆", "tears of joy": "😂",
    "smiling face": "🙂", "wink": "😉", "heart eyes": "😍",
    "thinking": "🤔", "sad": "😢", "crying": "😭", "angry": "😠",
    "sleeping": "😴", "sunglasses": "😎", "party": "🥳", "thumbs up": "👍",
    "thumbs down": "👎", "clap": "👏", "wave": "👋", "pray": "🙏",
    "muscle": "💪", "eyes": "👀", "red heart": "❤️", "broken heart": "💔",
    "sparkles": "✨", "fire": "🔥", "star": "⭐", "hundred": "💯",
    "check mark": "✅", "cross mark": "❌", "warning": "⚠️",
    "light bulb": "💡", "rocket": "🚀", "tada": "🎉", "gift": "🎁",
    "coffee": "☕", "pizza": "🍕", "cake": "🎂", "sun": "☀️",
    "snowflake": "❄️", "rainbow": "🌈", "dog": "🐶", "cat": "🐱",
    "bug": "🐛", "calendar": "📅", "memo": "📝", "lock": "🔒", "key": "🔑",
    "bell": "🔔", "link": "🔗",
}

words = os.environ.get("WATSON_QUERY", "").strip().lower()
items = [
    {
        "title": f"{emoji}  {name}",
        "subtitle": "Enter copies it",
        "icon": emoji,
        "actions": [{"type": "copy_clipboard", "content": emoji}],
    }
    for name, emoji in EMOJI.items()
    if all(word in name for word in words.split())
]
json.dump({"version": 2, "items": items}, sys.stdout)
