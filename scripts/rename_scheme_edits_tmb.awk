function shell_quote(s) { gsub(/'/, "'\\''", s); return "'" s "'" }
function decode(line,    i, c, n, out, started) {
  out = ""; started = 0
  for (i = 1; i <= length(line); i++) {
    c = substr(line, i, 1)
    if (!started) { if (c == "\"") started = 1; continue }
    if (c == "\"") return out
    if (c == "\\") { n = substr(line, ++i, 1); if (n == "n") out = out "\n"; else if (n == "t") out = out "\t"; else out = out n }
    else out = out c
  }
  return ""
}
function read_text(path,    line, text, rc) {
  text = ""
  while ((rc = (getline line < path)) > 0) text = text line "\n"
  close(path)
  if (rc < 0) { print "scheme: cannot read " path > "/dev/stderr"; exit 2 }
  return text
}
function apply_edit(rel, old, new, marker,    path, text, at, tmp, rc) {
  path = root "/" rel
  if (system("test -f " shell_quote(path)) != 0) { print "scheme: " rel ": no such file" > "/dev/stderr"; failed = 1; return }
  if (marker == "") marker = new
  text = read_text(path)
  if (marker != "" && index(text, marker)) return
  at = index(text, old)
  if (!at || index(substr(text, at + length(old)), old)) { print "scheme: " rel ": anchor count is not one" > "/dev/stderr"; failed = 1; return }
  text = substr(text, 1, at - 1) new substr(text, at + length(old))
  tmp = path ".tmb-sed-tmp"
  printf "%s", text > tmp; close(tmp)
  rc = system("mv -f " shell_quote(tmp) " " shell_quote(path))
  if (rc) { print "scheme: cannot replace " rel > "/dev/stderr"; failed = 1; return }
  changed++
  print "scheme: updated " rel
}
{
  if ($0 ~ /^\$constants[[:space:]]*=/) { in_list = 1; next }
  if (!in_list) next
  if ($0 ~ /^\];/) { in_list = 0; next }
  if ($0 ~ /^[[:space:]]*\[/) { in_edit = 1; count = 0; next }
  if (in_edit && $0 ~ /^[[:space:]]*\],?[[:space:]]*$/) {
    if (count == 3) apply_edit(values[1], values[2], values[3], "")
    else if (count == 4) apply_edit(values[1], values[2], values[3], values[4])
    else { print "scheme: malformed edit record" > "/dev/stderr"; failed = 1 }
    delete values; in_edit = 0; next
  }
  if (in_edit && $0 ~ /^[[:space:]]*"/) values[++count] = decode($0)
}
END {
  if (in_edit || in_list) { print "scheme: malformed edit manifest" > "/dev/stderr"; exit 2 }
  if (failed) exit 1
  printf "scheme: %d constant anchors updated\n", changed
}
