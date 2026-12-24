function shell_quote(s) { gsub(/'/, "'\\''", s); return "'" s "'" }
function read_text(    line, text, rc) {
  text = ""
  while ((rc = (getline line < path)) > 0) text = text line "\n"
  close(path)
  if (rc < 0) { print "brand: cannot read " path > "/dev/stderr"; exit 2 }
  return text
}
END {
  if (system("test -f " shell_quote(path))) { print "brand: no such file " path > "/dev/stderr"; exit 2 }
  text = read_text()
  if (mode == "collectors") {
    key = "const char* const kGoogleStandardCollectors[] = {"
    at = index(text, key)
    if (index(text, "const char* const kGoogleStandardCollectors[] = {};")) exit
    if (!at) { print "brand: kGoogleStandardCollectors not found in " path > "/dev/stderr"; exit 1 }
    end = index(substr(text, at), "\n};")
    if (!end) { print "brand: kGoogleStandardCollectors closing brace not found" > "/dev/stderr"; exit 1 }
    end += at + 1
    text = substr(text, 1, at - 1) "const char* const kGoogleStandardCollectors[] = {};" substr(text, end + 1)
  } else if (mode == "json") {
    at = index(text, "\"collectors\"")
    if (!at) { print "brand: collectors key not found in " path > "/dev/stderr"; exit 1 }
    open_at = index(substr(text, at), "[")
    if (!open_at) { print "brand: collectors array not found in " path > "/dev/stderr"; exit 1 }
    open_at += at - 1
    i = open_at + 1; while (i <= length(text) && substr(text, i, 1) ~ /[[:space:]]/) i++
    if (substr(text, i, 1) == "]") exit
    depth = 0; quoted = 0; escaped = 0; close_at = 0
    for (i = open_at; i <= length(text); i++) {
      c = substr(text, i, 1)
      if (quoted) {
        if (escaped) escaped = 0
        else if (c == "\\") escaped = 1
        else if (c == "\"") quoted = 0
        continue
      }
      if (c == "\"") quoted = 1
      else if (c == "[") depth++
      else if (c == "]" && --depth == 0) { close_at = i; break }
    }
    if (!close_at) { print "brand: collectors array has no closing bracket in " path > "/dev/stderr"; exit 1 }
    text = substr(text, 1, open_at - 1) "[]" substr(text, close_at + 1)
  } else { print "brand: unknown outbound extra mode" > "/dev/stderr"; exit 2 }
  tmp = path ".tmb-sed-tmp"; printf "%s", text > tmp; close(tmp)
  if (system("mv -f " shell_quote(tmp) " " shell_quote(path))) { print "brand: cannot replace " path > "/dev/stderr"; exit 1 }
  print "brand: updated " path
}
