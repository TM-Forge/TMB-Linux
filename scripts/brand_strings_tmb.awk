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
  if (rc < 0) { print "brand: cannot read " path > "/dev/stderr"; exit 2 }
  return text
}
function replace_message(id, needle, body,    at, find_at, end, gt, block, inner, old, before, after, count_matches) {
  gsub(/\$full/, full, body); gsub(/\$short/, short, body); gsub(/\$company/, company, body)
  at = 1; count_matches = 0
  while ((find_at = index(substr(text, at), "<message name=\"" id "\""))) {
    at += find_at - 1
    end = index(substr(text, at), "</message>")
    if (!end) break
    end += at - 1
    block = substr(text, at, end + length("</message>") - at)
    gt = index(block, ">")
    if (!gt) { at = end + 10; continue }
    inner = substr(block, gt + 1, length(block) - gt - length("</message>"))
    old = inner; gsub(/^[[:space:]]+|[[:space:]]+$/, "", old)
    if (index(substr(block, 1, gt), needle) || index(inner, needle) || old == body) {
      count_matches++
      selected_at = at; selected_end = end + length("</message>") - 1
      selected_gt = gt; selected_old = inner
    }
    at = end + length("</message>")
  }
  if (count_matches != 1) { print "brand: " path ": " id " matched " count_matches " messages" > "/dev/stderr"; failed = 1; return }
  old = selected_old; gsub(/^[[:space:]]+|[[:space:]]+$/, "", old)
  if (old == body) return
  before = substr(text, 1, selected_at + selected_gt - 1)
  after = substr(text, selected_end + 1)
  text = before "\n            " body "\n          </message>" after
  changed++
}
BEGIN {
  ids[1] = "IDS_PRODUCT_NAME"; needles[1] = "desc=\"The Chrome application name\""; bodies[1] = short
  ids[2] = "IDS_SHORT_PRODUCT_NAME"; needles[2] = "desc=\"The Chrome application short name.\""; bodies[2] = short
  ids[3] = "IDS_APP_MENU_YOUR_CHROME_HEADER"; needles[3] = "Your Chromium"; bodies[3] = "Your " short
  ids[4] = "IDS_ABOUT_VERSION_COMPANY_NAME"; needles[4] = "The Chromium Authors"; bodies[4] = company
  ids[5] = "IDS_ABOUT_VERSION_COPYRIGHT"; needles[5] = "The Chromium Authors"; bodies[5] = "Copyright <ph name=\"YEAR\">{0,date,y}<ex>2016</ex></ph> " company ". All rights reserved."
  ids[6] = "IDS_PRODUCT_DESCRIPTION"; needles[6] = "Chromium is a web browser"; bodies[6] = full " is a web browser that runs webpages and applications with lightning speed. It\047s fast, stable, and easy to use."
  ids[7] = "IDS_WELCOME_TO_CHROME"; needles[7] = "Welcome to Chromium"; bodies[7] = "Welcome to " short "; new browser window opened"
  n = 7
}
END {
  text = read_text(path)
  for (i = 1; i <= n; i++) replace_message(ids[i], needles[i], bodies[i])
  if (failed) exit 1
  if (changed) {
    tmp = path ".tmb-sed-tmp"; printf "%s", text > tmp; close(tmp)
    if (system("mv -f " shell_quote(tmp) " " shell_quote(path))) { print "brand: cannot replace " path > "/dev/stderr"; exit 1 }
  }
  if (changed) printf "brand: rewrote %d messages in %s\n", changed, path
  else printf "brand: %s already branded\n", path
}
