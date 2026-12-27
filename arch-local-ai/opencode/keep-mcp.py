#!/usr/bin/env python3
"""keep-mcp.py OLD NEW: copy the "mcp" section of an old opencode.jsonc into the new one.

install.sh replaces opencode.jsonc; servers added with `opencode mcp add --global` live in it.
"""
import json
import re
import sys


def parse(text):
    """JSONC: // and /* */ comments outside strings, trailing commas."""
    token = r'"(?:\\.|[^"\\])*"'
    text = re.sub(token + r"|//[^\n]*|/\*.*?\*/", lambda m: m[0] if m[0][0] == '"' else " ", text, flags=re.S)
    text = re.sub(token + r"|,(?=\s*[}\]])", lambda m: m[0] if m[0][0] == '"' else "", text)
    return json.loads(text)


old_path, new_path = sys.argv[1:3]
try:
    mcp = parse(open(old_path, encoding="utf-8").read()).get("mcp")
except (ValueError, AttributeError) as e:
    sys.exit("can't read the old config: %s" % e)
new = open(new_path, encoding="utf-8").read()
if not mcp or "mcp" in parse(new):
    sys.exit(0)
end = new.rstrip().rfind("}")
body = json.dumps(mcp, indent=2, ensure_ascii=False).replace("\n", "\n  ")
out = new[:end].rstrip() + ',\n\n  // kept from your previous config (opencode mcp add --global)\n  "mcp": ' + body + "\n}\n"
if parse(out).get("mcp") != mcp:
    sys.exit("the merged config does not parse")
with open(new_path, "w", encoding="utf-8") as f:
    f.write(out)
names = ", ".join((mcp.get("servers") or {}) if isinstance(mcp, dict) else [])
print("MCP servers kept: " + (names or "settings only"))
