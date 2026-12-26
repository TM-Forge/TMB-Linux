# Plain CSS and procedural cosmetic rules. Scriptlets, HTML filters and
# unsupported injection syntax are not compiled.
function is_procedural(selector) {
  return selector ~ /:(has-text|contains|-abp-contains|xpath|-abp-properties|upward|remove|style|matches-css|matches-attr|matches-path|watch-attr|others|min-text-length|nth-ancestor|if-not|if)\(/
}
BEGIN {
  # markers: #?# extended hide, #@?# exception, #@# exception, ## hide.
}
{
  sub(/\r$/, "")
  if ($0 == "" || $0 ~ /^!/) next
  if ($0 ~ /^@@\|\|[a-zA-Z0-9.*_-]+\^\$(generichide|elemhide)$/) {
    host = $0
    sub(/^@@\|\|/, "", host)
    sub(/\^.*/, "", host)
    kind = $0 ~ /\$elemhide$/ ? 3 : 2
    printf "%s\t\t%d\n", tolower(host), kind
    next
  }
  if ($0 ~ /^(@@)?\|\|/) next
  marker_len = 0
  kind = 0
  if ((pos = index($0, "#@?#")) > 0) {
    scope = substr($0, 1, pos - 1)
    selector = substr($0, pos + 4)
    kind = 5
  } else if ((pos = index($0, "#?#")) > 0) {
    scope = substr($0, 1, pos - 1)
    selector = substr($0, pos + 3)
    kind = 4
  } else if ((pos = index($0, "#@#")) > 0) {
    scope = substr($0, 1, pos - 1)
    selector = substr($0, pos + 3)
    kind = 1
  } else if ((pos = index($0, "##")) > 0) {
    scope = substr($0, 1, pos - 1)
    selector = substr($0, pos + 2)
    kind = 0
  } else {
    next
  }
  if (selector == "") next
  if (selector ~ /^\+js\(/ || selector ~ /^\^/) next
  if (selector ~ /[{}]/) next
  if (selector ~ /#@#%#|#%#/) next
  if (kind == 0 || kind == 1) {
    if (selector ~ /:style\(/) {
      kind = (kind == 1 ? 6 : 6)
    } else if (is_procedural(selector)) {
      kind = (kind == 1 ? 5 : 4)
    }
  }
  if (scope !~ /^[a-zA-Z0-9.,_~*-]*$/) next
  gsub(/\t/, " ", selector)
  printf "%s\t%s\t%d\n", tolower(scope), selector, kind
}
