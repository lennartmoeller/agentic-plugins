#!/bin/sh
# A Windows path separates with backslashes, which JSON escapes as \\.
context='docs[/\\]+context[/\\]'
# Copilot CLI's apply_patch names its files in patch headers instead of a path field; there a path ends at the next \n.
if grep -Eq \
  -e '"(file_path|notebook_path|path)" *: *"([^"]*[/\\])?'"$context" \
  -e '\*\*\* (Add File|Update File|Delete File|Move to): (([^"\\]|\\\\)*(/|\\\\))?'"$context"; then
  echo "Agents write docs/context/ only through sh \"$(cd "$(dirname "$0")/.." && pwd)/skills/context-authoring/scripts/context.sh\", as the ethos:context-authoring skill describes." >&2
  exit 2
fi
