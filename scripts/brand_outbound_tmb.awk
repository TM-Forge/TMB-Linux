function shell_quote(s) { gsub(/'/, "'\\''", s); return "'" s "'" }
function read_text(path,    line, text, rc) {
  text = ""
  while ((rc = (getline line < path)) > 0) text = text line "\n"
  close(path)
  if (rc < 0) { print "brand: cannot read " path > "/dev/stderr"; exit 2 }
  return text
}
function apply_edit(rel, old, new,    path, text, at, tmp, rc) {
  path = root "/" rel; text = read_text(path)
  if (index(text, new)) return
  at = index(text, old)
  if (!at || index(substr(text, at + length(old)), old)) {
    print "brand: " rel ": anchor count is not one" > "/dev/stderr"; failed = 1; return
  }
  text = substr(text, 1, at - 1) new substr(text, at + length(old))
  tmp = path ".tmb-sed-tmp"; printf "%s", text > tmp; close(tmp)
  rc = system("mv -f " shell_quote(tmp) " " shell_quote(path))
  if (rc) { print "brand: cannot replace " rel > "/dev/stderr"; failed = 1; return }
  changed++
  print "brand: emptied the Google endpoints in " rel
}
{
  if (match($0, /^ *\['[^']+'/)) {
    path = substr($0, RSTART, RLENGTH); sub(/^ *\['/, "", path); sub(/'$/, "", path); next
  }
  if ($0 ~ /\[<<'OLD', <<'NEW'\]/) { mode = "old"; old = ""; new = ""; next }
  if (mode == "old") { if ($0 == "OLD") mode = "new"; else old = old $0 "\n"; next }
  if (mode == "new") { if ($0 == "NEW") { apply_edit(path, old, new); mode = "" } else new = new $0 "\n"; next }
}
END {
  if (mode != "") { print "brand: malformed outbound edit manifest" > "/dev/stderr"; exit 2 }
  if (failed) exit 1
  printf "brand: %d outbound endpoint edits applied\n", changed
}
