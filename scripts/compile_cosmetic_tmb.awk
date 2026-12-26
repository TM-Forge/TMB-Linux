# Plain CSS, procedural, HTML-filter and scriptlet cosmetic rules. Unsupported
# scriptlet-injection syntax is not compiled.
function is_procedural(selector) {
  return selector ~ /:(has-text|contains|-abp-contains|xpath|-abp-properties|upward|remove|style|matches-css|matches-attr|matches-path|watch-attr|others|min-text-length|nth-ancestor|if-not|if)\(/
}
function trim(s) {
  sub(/^[ \t]+/, "", s)
  sub(/[ \t]+$/, "", s)
  return s
}
function valid_scope_host(host) {
  return host ~ /^[a-z0-9.*_-]+$/ && host ~ /[a-z0-9*]/
}
function normalize_host(host) {
  host = tolower(host)
  if (host ~ /\.$/) host = host "*"
  return host
}
BEGIN {
  # markers: #?# extended hide, #@?# exception, #@# exception, ## hide.
  tracking_group = (rule_group == "tracking" ? 1 : 0)
}
{
  sub(/\r$/, "")
  if ($0 == "" || $0 ~ /^!/) next
  if ($0 ~ /^@@/) {
    # Cosmetic-disable exceptions: @@||host^$generichide, @@||host$elemhide,
    # @@://host.$generichide, and @@$generichide,domain=a|b.
    rest = substr($0, 3)
    opt = ""
    pat = rest
    pos = index(rest, "$")
    if (pos > 0) {
      pat = substr(rest, 1, pos - 1)
      opt = substr(rest, pos + 1)
    }
    kind = 0
    if (opt == "generichide" || index(opt, "generichide,") == 1) kind = 2
    else if (opt == "elemhide" || index(opt, "elemhide,") == 1) kind = 3
    if (kind > 0) {
      scope = ""
      if (pat == "" || pat ~ /^\/\//) {
        # domain= option carries the site scope
        n = split(opt, parts, ",")
        for (i = 1; i <= n; i++) {
          if (index(parts[i], "domain=") == 1) {
            dval = substr(parts[i], 8)
            dc = split(dval, dl, "|")
            for (j = 1; j <= dc; j++) {
              d = dl[j]
              if (d == "" || d ~ /^~/) continue
              d = normalize_host(d)
              if (!valid_scope_host(d)) continue
              if (scope != "") scope = scope ","
              scope = scope d
            }
          }
        }
      } else if (pat ~ /^\|\|/) {
        d = substr(pat, 3)
        sub(/^\*\./, "", d)
        sub(/[\/^?:].*$/, "", d)
        d = normalize_host(d)
        if (valid_scope_host(d)) scope = d
      } else if (pat ~ /^:\/\//) {
        d = substr(pat, 4)
        sub(/[\/^?:].*$/, "", d)
        d = normalize_host(d)
        if (valid_scope_host(d)) scope = d
      }
      if (scope != "") {
        printf "%s\t\t%d\t%d\n", scope, kind, tracking_group
        next
      }
    }
    if (pat ~ /^(@@)?\|\|/ || $0 ~ /^@@\|\|/) next
  }
  if ($0 ~ /^\|\|/) next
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
  if (selector ~ /^\+js\(/) {
    kind = (kind == 1 ? 11 : 10)
  } else if (selector ~ /^\^/) {
    selector = substr(selector, 2)
    if (selector == "") next
    kind = (kind == 1 ? 9 : 8)
  } else if (selector ~ /[{}]/) {
    if (selector ~ /\{[^{}]*\}[ \t]*$/) {
      brace_pos = match(selector, /\{[^{}]*\}[ \t]*$/)
      inside = substr(selector, brace_pos + 1)
      sub(/[ \t]*\}[ \t]*$/, "", inside)
      inside = trim(inside)
      base = trim(substr(selector, 1, brace_pos - 1))
      if (base == "" || inside == "") next
      if (tolower(inside) ~ /(^|;)[ \t]*remove[ \t]*:[ \t]*true/) {
        selector = base
      } else {
        selector = base ":style(" inside ")"
      }
    } else {
      next
    }
  }
  if (selector ~ /#@#%#|#%#/) next
  if (kind == 0 || kind == 1) {
    if (selector ~ /:style\(/) {
      kind = (kind == 1 ? 5 : 6)
    } else if (is_procedural(selector)) {
      kind = (kind == 1 ? 5 : 4)
    }
  }
  # kinds 8/9 = HTML filter block/exception, 10/11 = scriptlet block/exception.
  if (scope !~ /^[a-zA-Z0-9.,_~*-]*$/) next
  gsub(/\t/, " ", selector)
  printf "%s\t%s\t%d\t%d\n", tolower(scope), selector, kind, tracking_group
}
