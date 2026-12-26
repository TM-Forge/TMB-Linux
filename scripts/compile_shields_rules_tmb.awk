# Compile the network-capable subset of ABP-style rules into TMB's native
# tables. This deliberately does not import or execute a blocker implementation.
function type_bit(name) {
  if (name == "other") return 1
  if (name == "document") return 2
  if (name == "subdocument") return 4
  if (name == "script") return 8
  if (name == "image") return 16
  if (name == "stylesheet") return 32
  if (name == "xmlhttprequest") return 64
  if (name == "object" || name == "object-subrequest") return 128
  if (name == "media") return 256
  if (name == "font") return 512
  if (name == "websocket") return 1024
  if (name == "ping") return 2048
  if (name == "popup") return 4096
  return 0
}
function set_bit(value, bit) {
  return int(value / bit) % 2 ? value : value + bit
}
function emit_rule(group_name, source, host, tail, domains, mask, flags) {
  output_kind = source ? "exceptions" : "block"
  printf "%s\t%s\t%s\t%d\t%d\n", host, tail, domains, mask, flags \
      >> (output_dir "/" group_name "_" output_kind)
}
function emit_csp(group_name, source, host, tail, domains, mask, flags, directive) {
  output_kind = source ? "csp_exceptions" : "csp_block"
  printf "%s\t%s\t%s\t%d\t%d\t%s\n", host, tail, domains, mask, flags, directive \
      >> (output_dir "/" group_name "_" output_kind)
}
function valid_host(host) {
  if (host !~ /^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$/ ||
      host ~ /\.\./ || host ~ /(^|\.)-|-(\.|$)/) return 0
  return host != ""
}
BEGIN {
  all_types = 8191
  output_dir = ENVIRON["TMB_RULE_OUTPUT_DIR"]
}
{
  sub(/\r$/, "")
  line = $0
  if (line == "" || line ~ /^!/ || line ~ /^\[/) next

  is_exception = 0
  if (line ~ /^@@/) {
    is_exception = 1
    sub(/^@@/, "", line)
  }

  domain_mode = 0
  if (line ~ /^\|\|/) {
    domain_mode = 1
  } else if (line ~ /^#/ || line ~ /##/ || line ~ /#@#/ || line ~ /#@\?#/ ||
             line ~ /#\?#/ || line ~ /#\$#/ || line ~ /#@\$#/ ||
             line ~ /#%#/ || line ~ /#@%#/) {
    next
  }

  # Options start at '$'. For /regex/ filters the body can contain an end
  # anchor '$' before the closing slash, so find the closing slash first when
  # the line begins with '/'.
  options = ""
  if (substr(line, 1, 1) == "/") {
    regex_close = 0
    esc = 0
    for (ci = 2; ci <= length(line); ci++) {
      c = substr(line, ci, 1)
      if (esc) { esc = 0; continue }
      if (c == "\\") { esc = 1; continue }
      if (c == "/" && (ci == length(line) || substr(line, ci + 1, 1) == "$")) {
        regex_close = ci
        break
      }
    }
    if (regex_close) {
      if (regex_close < length(line)) {
        options = substr(line, regex_close + 2)
        line = substr(line, 1, regex_close)
      }
    } else {
      option_start = index(line, "$")
      if (option_start) {
        options = substr(line, option_start + 1)
        line = substr(line, 1, option_start - 1)
      }
    }
  } else {
    option_start = index(line, "$")
    if (option_start) {
      options = substr(line, option_start + 1)
      line = substr(line, 1, option_start - 1)
    }
  }

  is_regex = 0
  host = ""
  tail = ""
  require_subdomain = 0
  host_pattern = 0
  if (domain_mode) {
    raw = substr(line, 3)
    if (raw ~ /^\*\./) {
      require_subdomain = 1
      sub(/^\*\./, "", raw)
    }
    split_at = match(raw, /[^a-zA-Z0-9.*_-]/)
    if (split_at) {
      host = substr(raw, 1, split_at - 1)
      tail = substr(raw, split_at)
    } else {
      host = raw
      tail = ""
    }
    if (tail ~ /^:/) next
    if (tail ~ /^\?/) tail = "/" tail
    host = tolower(host)
    if (host == "") next
    if (!valid_host(host)) {
      # Wildcard or prefix host such as google.*, filemoon-*, or 142.91.159.
      if (host !~ /^[a-z0-9.*_-]+$/ || host !~ /[a-z0-9*]/) next
      host_pattern = 1
    }
  } else {
    # Generic URL pattern (not host-anchored) or /regex/ filter. An empty
    # pattern with options (e.g. $third-party,domain=...) matches any URL.
    if (substr(line, 1, 1) == "/" && line ~ /^\/.*\/$/) {
      is_regex = 1
      tail = line
    } else if (line == "") {
      tail = "*"
    } else {
      tail = line
    }
    if (tail == "") next
  }

  type_allow = 0
  type_deny = 0
  has_positive_type = 0
  # Tracking rules are limited to cross-site requests by default. Blocking
  # first-party endpoints can make a site look offline or trigger anti-abuse
  # checks. EasyPrivacy can still explicitly opt into either party scope.
  third_party_only = (rule_group == "tracking")
  first_party_only = 0
  match_case = 0
  important = 0
  unsupported = 0
  domains = ""
  has_csp = 0
  csp_directive = ""

  option_count = split(options, option_list, ",")
  for (i = 1; i <= option_count && options != ""; i++) {
    raw_option = option_list[i]
    option = tolower(raw_option)
    negated = 0
    if (option ~ /^~/) {
      negated = 1
      sub(/^~/, "", option)
      sub(/^~/, "", raw_option)
    }

    if (option == "third-party" || option == "3p") {
      third_party_only = 0
      if (negated) first_party_only = 1
      else third_party_only = 1
      continue
    }
    if (option == "match-case" && !negated) {
      match_case = 1
      continue
    }
    if (option == "important" && !negated) {
      important = 1
      continue
    }
    if (option == "domain" || index(option, "domain=") == 1) {
      if (negated || option == "domain") {
        unsupported = 1
        continue
      }
      domain_value = substr(option, 8)
      domain_count = split(domain_value, domain_list, "|")
      for (j = 1; j <= domain_count; j++) {
        domain = domain_list[j]
        if (domain == "" || domain ~ /[*^]/ ||
            domain ~ /[^a-z0-9_.~-]/) {
          unsupported = 1
          continue
        }
        domain = tolower(domain)
        if (domain ~ /^\./) sub(/^\./, "", domain)
        domains = domains "|" domain
      }
      continue
    }
    # TMB implements these as blocking (or the rule's existing action) rather
    # than fetching another third-party scriptlet resource.
    if (option == "rewrite" || index(option, "rewrite=") == 1 ||
        option == "redirect" || index(option, "redirect=") == 1 ||
        option == "redirect-rule" || index(option, "redirect-rule=") == 1) {
      continue
    }
    if (option == "csp" || index(option, "csp=") == 1) {
      if (negated) {
        unsupported = 1
      } else {
        has_csp = 1
        if (index(option, "csp=") == 1) csp_directive = substr(raw_option, 5)
      }
      continue
    }
    if (option == "badfilter" ||
        index(option, "method=") == 1 ||
        option == "generichide" || option == "elemhide" ||
        option == "ghide" || option == "ehide") {
      unsupported = 1
      continue
    }

    bit = type_bit(option)
    if (bit) {
      if (negated) type_deny = set_bit(type_deny, bit)
      else {
        has_positive_type = 1
        type_allow = set_bit(type_allow, bit)
      }
      continue
    }
    if (option == "all" && !negated) {
      has_positive_type = 1
      type_allow = all_types
      continue
    }

    # Modifiers and unknown options are not network block rules in TMB.
    unsupported = 1
  }
  if (unsupported || (third_party_only && first_party_only)) next

  # Untyped tracking rules still catch scripts, pixels, fetches and pings, but
  # leave documents, stylesheets, fonts and media available to the page.
  tracking_default_types = 8 + 16 + 64 + 2048
  if (has_positive_type) type_mask = type_allow
  else if (rule_group == "tracking") type_mask = tracking_default_types
  else type_mask = all_types
  # Remove excluded resource types without relying on non-POSIX awk bit ops.
  for (bit_index = 12; bit_index >= 0; bit_index--) {
    bit = 2 ^ bit_index
    if (int(type_deny / bit) % 2 && int(type_mask / bit) % 2)
      type_mask -= bit
  }
  flags = (third_party_only ? 2 : 0) + (first_party_only ? 4 : 0) \
      + (require_subdomain ? 8 : 0) + (match_case ? 16 : 0) \
      + (important ? 32 : 0) + (is_regex ? 64 : 0) \
      + (host_pattern ? 128 : 0)
  if (has_csp) {
    emit_csp(rule_group, is_exception, host, tail, domains, type_mask, flags, csp_directive)
  } else {
    emit_rule(rule_group, is_exception, host, tail, domains, type_mask, flags)
  }
}
