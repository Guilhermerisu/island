#!/usr/bin/env python3
"""Self-check of sync.py's descriptions: python3 addons/calendar/test_sync.py"""

from sync import DESCRIPTION_MAX, parse_ics, plain_text

assert plain_text("") == ""
assert plain_text("Agenda:\n- one\n- two") == "Agenda:\n- one\n- two"
assert plain_text("<p>Hi&nbsp;all,</p><p>Q&amp;A<br>then <b>lunch</b></p>") == "Hi all,\n\nQ&A\nthen lunch"
assert plain_text("Bring:<ul><li>pen</li><li>paper</li></ul>") == "Bring:\n\n\u2022 pen\n\u2022 paper"
assert plain_text("<html><head><style>p { a: b }</style></head><!-- x --><body>Hi<o:p></o:p></body></html>") == "Hi"
assert plain_text("a<script>alert(1)") == "a"
# Plain text that only looks like HTML.
for text in ("Join <https://example.com/a?b=1&copy=2>", "From <me@example.com>", "1 < 2 > 0"):
    assert plain_text(text) == text, plain_text(text)
# Escaped markup stays text, it isn't read a second time.
assert plain_text("&lt;b&gt;") == "<b>"
assert plain_text("x" * 5000) == "x" * DESCRIPTION_MAX + "\u2026"


def event(*lines: str) -> dict:
    ics = ["BEGIN:VCALENDAR", "BEGIN:VEVENT", "UID:u1", "DTSTART:20270101T100000Z", *lines, "END:VEVENT", "END:VCALENDAR"]
    return parse_ics("\r\n".join(ics), now_ms=1798797600000)[0]


assert event("SUMMARY:One\\nline")["title"] == "One line"
assert event()["description"] == ""
html = event('DESCRIPTION:Hi\\, all<br><a href="https://zoom.us/j/123?pwd=a">Jo', ' in</a>\\nBye')
assert html["description"] == "Hi, all\nJoin\nBye" and html["uid"] == "u1"
# The link without the quote and tag after it.
assert html["meetingUrl"] == "https://zoom.us/j/123?pwd=a"
print("ok")
