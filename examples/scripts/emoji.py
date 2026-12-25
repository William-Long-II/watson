"""Watson script: `emoji` finds an emoji by name and copies it.

Words: part of a name, such as `heart` or `thumbs`. Add your own to
EMOJI below.
"""
import json
import os
import sys

EMOJI = {
    "grinning face": "😀", "laughing": "😆", "tears of joy": "😂",
    "smiling face": "🙂", "wink": "😉", "heart eyes": "😍",
    "thinking": "🤔", "neutral face": "😐", "eye roll": "🙄",
    "sad": "😢", "crying": "😭", "angry": "😠", "scream": "😱",
    "sleeping": "😴", "sunglasses": "😎", "party": "🥳",
    "thumbs up": "👍", "thumbs down": "👎", "clap": "👏",
    "wave": "👋", "pray": "🙏", "ok hand": "👌", "muscle": "💪",
    "eyes": "👀", "red heart": "❤️", "broken heart": "💔",
    "sparkles": "✨", "fire": "🔥", "star": "⭐", "hundred": "💯",
    "check mark": "✅", "cross mark": "❌", "warning": "⚠️",
    "question": "❓", "light bulb": "💡", "rocket": "🚀",
    "tada": "🎉", "gift": "🎁", "coffee": "☕", "beer": "🍺",
    "pizza": "🍕", "cake": "🎂", "sun": "☀️", "rain": "🌧️",
    "snowflake": "❄️", "rainbow": "🌈", "dog": "🐶", "cat": "🐱",
    "bug": "🐛", "calendar": "📅", "memo": "📝", "lock": "🔒",
    "key": "🔑", "bell": "🔔", "link": "🔗", "hourglass": "⏳",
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
