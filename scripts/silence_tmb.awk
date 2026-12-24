# Applies four-string records from silence_tmb.manifest using awk and mv.
# AWK, sed, grep, and mv are supplied by supported Linux distributions.
function shell_quote(s,    q) { gsub(/'/, "'\\''", s); return "'" s "'" }
function decode(line,    i, c, n, out, started) {
  out = ""; started = 0
  for (i = 1; i <= length(line); i++) {
    c = substr(line, i, 1)
    if (!started) { if (c == "\"") started = 1; continue }
    if (c == "\"") return out
    if (c == "\\") {
      n = substr(line, ++i, 1)
      if (n == "n") out = out "\n"
      else if (n == "t") out = out "\t"
      else out = out n
    } else out = out c
  }
  return ""
}
function read_text(path,    line, text, rc) {
  text = ""
  while ((rc = (getline line < path)) > 0) text = text line "\n"
  close(path)
  if (rc < 0) { print "silence: cannot read " path > "/dev/stderr"; exit 2 }
  return text
}
function is_empty_replacement(value) {
  return value == "" || value == "\"\""
}
function apply_edit(rel, old, new, marker,    path, text, at, tmp, rc) {
  path = root "/" rel
  if (system("test -f " shell_quote(path)) != 0) {
    print "silence: " rel ": missing file" > "/dev/stderr"
    failed = 1
    return
  }
  # An empty replacement removes the anchor, so it is already idempotent
  # without a marker. Never use `""` itself as a marker: it occurs throughout
  # C++ and would make later edits to the same file look already applied.
  if (marker == "" && !is_empty_replacement(new)) marker = new
  text = read_text(path)
  if (marker != "" && index(text, marker)) return
  at = index(text, old)
  if (is_empty_replacement(new) && !at) return
  if (!at || index(substr(text, at + length(old)), old)) {
    print "silence: " rel ": anchor count is not one" > "/dev/stderr"
    failed = 1
    return
  }
  text = substr(text, 1, at - 1) new substr(text, at + length(old))
  tmp = path ".tmb-sed-tmp"
  printf "%s", text > tmp
  close(tmp)
  rc = system("mv -f " shell_quote(tmp) " " shell_quote(path))
  if (rc != 0) { print "silence: cannot replace " rel > "/dev/stderr"; failed = 1; return }
  changed++
  print "silence: applied " rel
}
function finish_record(    i) {
  if (field_count == 5 && values[5] == "") { delete values[5]; field_count = 4 }
  if (field_count != 4) {
    print "silence: malformed edit record (expected 4 strings, got " field_count ")" > "/dev/stderr"
    malformed = 1
  } else {
    apply_edit(values[1], values[2], values[3], values[4])
  }
  delete values
  field_count = 0
  in_record = 0
}
{
  if ($0 ~ /^\$edits[[:space:]]*=[[:space:]]*\[/) { in_edits = 1; next }
  if (!in_edits) next
  if ($0 ~ /^\];/) {
    if (in_record) { print "silence: unclosed edit record" > "/dev/stderr"; malformed = 1 }
    in_edits = 0
    saw_end = 1
    next
  }
  if ($0 ~ /^[[:space:]]*\[[[:space:]]*$/) {
    if (in_record) { print "silence: nested edit record" > "/dev/stderr"; malformed = 1 }
    in_record = 1
    field_count = 0
    delete values
    next
  }
  if (!in_record) next
  if ($0 ~ /^[[:space:]]*\][,]?[[:space:]]*$/) { finish_record(); next }
  if ($0 ~ /^[[:space:]]*"/) values[++field_count] = decode($0)
}
END {
  if (in_edits || in_record || !saw_end) { print "silence: malformed edit manifest" > "/dev/stderr"; malformed = 1 }
  if (malformed) exit 2
  if (failed) exit 1
  printf "silence: %d edits applied\n", changed
}
