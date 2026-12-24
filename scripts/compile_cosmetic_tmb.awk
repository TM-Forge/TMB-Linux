# Plain CSS rules only. Procedural filters and third-party scriptlet code are
# not compiled or executed.
{
  sub(/\r$/, "")
  if ($0 == "" || $0 ~ /^!/) next
  if ($0 ~ /^@@\|\|[a-zA-Z0-9.-]+\^\$(generichide|elemhide)$/) {
    host = $0
    sub(/^@@\|\|/, "", host)
    sub(/\^.*/, "", host)
    kind = $0 ~ /\$elemhide$/ ? 3 : 2
    printf "%s\t\t%d\n", tolower(host), kind
    next
  }
  if ($0 ~ /^(@@)?\|\|/) next
  position = index($0, "#@#")
  if (position) {
    scope = substr($0, 1, position - 1)
    selector = substr($0, position + 3)
    kind = 1
  } else {
    position = index($0, "##")
    if (!position) next
    scope = substr($0, 1, position - 1)
    selector = substr($0, position + 2)
    kind = 0
  }
  if (selector == "" || selector ~ /^\+js\(/ || selector ~ /^\^/ ||
      selector ~ /:(has-text|matches-css|matches-attr|matches-path|xpath|upward|remove|style|watch-attr|others|min-text-length|nth-ancestor|text|contains|if-not|if)\(/ ||
      selector ~ /:-abp-/ || selector ~ /[{}]/) next
  if (scope ~ /[^a-zA-Z0-9.,_~-]/) next
  gsub(/\t/, " ", selector)
  printf "%s\t%s\t%d\n", tolower(scope), selector, kind
}
