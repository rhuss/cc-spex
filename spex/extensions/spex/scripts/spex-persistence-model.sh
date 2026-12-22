#!/bin/sh
# spex-persistence-model.sh - Read the persistence model from the constitution
#
# Usage:
#   spex-persistence-model.sh [constitution-file]
#
# Prints flow-back, flow-forward, living-spec or not-declared. The default file
# is .specify/memory/constitution.md. Exit code is always 0; a missing file
# means not-declared.
#
# A declaration is a whole line `Persistence model: <value>` outside of code
# blocks. Upper and lower case are the same, and so are a hyphen and a space in
# the value. A leading list marker, emphasis marks and surrounding spaces do not
# count. The first declaration wins. When its value is not one of the three
# models, the model is not declared. More than two words after the colon are
# prose, not a declaration.

FILE="${1:-.specify/memory/constitution.md}"

MODEL=""
if [ -f "$FILE" ] && [ -r "$FILE" ]; then
  MODEL=$(LC_ALL=C awk '
    # Length of the fence (``` or ~~~) that starts the text, 0 without one
    function fence_length(text, char,   n) {
      n = 0
      while (substr(text, n + 1, 1) == char) n++
      return n >= 3 ? n : 0
    }
    {
      sub(/\r$/, "")
      text = $0
      sub(/^[ \t]+/, "", text)
      sub(/[ \t]+$/, "", text)
      indented = ($0 ~ /^(    |\t| \t|  \t|   \t)/)
    }
    # Fenced code blocks. The closing fence has the same character, is at least
    # as long, and has no text after it.
    fence {
      n = fence_length(text, fence_char)
      if (n >= fence && n == length(text)) fence = 0
      blank = 0
      next
    }
    {
      char = substr(text, 1, 1)
      if (char == "`" || char == "~") {
        n = fence_length(text, char)
        # Backticks later in the line make it inline code
        if (n && !(char == "`" && index(substr(text, n + 1), "`"))) { fence = n; fence_char = char; next }
      }
    }
    text == "" { blank = 1; next }
    # Indented code blocks: they follow a blank line and are not part of a list
    indented && !in_list && (blank || in_code) { in_code = 1; blank = 0; next }
    {
      in_code = 0
      is_item = (text ~ /^([-*+]|[0-9]+[.)])[ \t]/)
      if (is_item) in_list = 1
      else if (!indented && $0 !~ /^[ \t]/) in_list = 0
      blank = 0

      if (is_item) sub(/^([-*+]|[0-9]+[.)])[ \t]+/, "", text)
      gsub(/[*_]/, "", text)
      text = tolower(text)
      if (text !~ /^persistence model[ \t]*:/) next
      sub(/^persistence model[ \t]*:[ \t]*/, "", text)
      sub(/[ \t]+$/, "", text)
      if (text ~ /[ \t]/ && text !~ /^[a-z]+[ \t-]+[a-z]+$/) next
      gsub(/[ \t-]+/, "-", text)
      print text
      exit
    }' "$FILE" 2>/dev/null)
fi

case "$MODEL" in
  flow-back|flow-forward|living-spec) echo "$MODEL" ;;
  *) echo "not-declared" ;;
esac
