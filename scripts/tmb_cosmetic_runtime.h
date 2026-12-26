inline bool TmbWildcardMatch(std::string_view value, std::string_view pattern) {
  size_t vi = 0, pi = 0, star = std::string_view::npos, star_vi = 0;
  while (true) {
    if (pi == pattern.size()) return true;
    if (pattern[pi] == '*') {
      star = pi++;
      star_vi = vi;
      continue;
    }
    if (vi < value.size() && pattern[pi] == value[vi]) {
      ++pi; ++vi;
      continue;
    }
    if (star != std::string_view::npos && star_vi < value.size()) {
      pi = star + 1;
      vi = ++star_vi;
      continue;
    }
    return false;
  }
}
inline bool HostInDomain(std::string_view host, std::string_view domain) {
  if (domain.find('*') != std::string_view::npos)
    return TmbWildcardMatch(host, domain);
  return host == domain ||
      (host.size() > domain.size() && host.ends_with(domain) &&
       host[host.size() - domain.size() - 1] == '.');
}
inline bool ScopeApplies(std::string_view host, std::string_view scope) {
  if (scope.empty()) return true;
  bool positive = false;
  bool matched = false;
  while (!scope.empty()) {
    size_t comma = scope.find(',');
    std::string_view entry = scope.substr(0, comma);
    const bool excluded = entry.starts_with('~');
    if (excluded) entry.remove_prefix(1);
    else positive = true;
    if (HostInDomain(host, entry)) {
      if (excluded) return false;
      matched = true;
    }
    if (comma == std::string_view::npos) break;
    scope.remove_prefix(comma + 1);
  }
  return !positive || matched;
}
inline std::string TmbCosmeticJsonEscape(std::string_view value) {
  std::string out;
  out.reserve(value.size() + 2);
  out.push_back('"');
  for (char c : value) {
    const unsigned char u = static_cast<unsigned char>(c);
    if (c == '"' || c == '\\') { out.push_back('\\'); out.push_back(c); }
    else if (c == '\n') out.append("\\n");
    else if (c == '\r') out.append("\\r");
    else if (c == '\t') out.append("\\t");
    else if (u < 0x20) {
      static constexpr char kHex[] = "0123456789abcdef";
      out.append("\\u00"); out.push_back(kHex[u >> 4]); out.push_back(kHex[u & 15]);
    } else out.push_back(c);
  }
  out.push_back('"');
  return out;
}
inline std::string BuildCSS(std::string_view host,
                            bool block_ads = true,
                            bool block_tracking = true) {
  bool generic_disabled = false;
  std::set<std::string_view> hidden;
  std::set<std::string_view> exceptions;
  for (const auto& rule : kCosmeticRules) {
    if (rule.tracking ? !block_tracking : !block_ads) continue;
    if (!ScopeApplies(host, rule.scope)) continue;
    if (rule.kind == 3) return {};
    if (rule.kind == 2) generic_disabled = true;
    if (rule.kind == 1 || rule.kind == 5 || rule.kind == 9 || rule.kind == 11)
      exceptions.insert(rule.selector);
  }
  for (const auto& rule : kCosmeticRules) {
    if (rule.tracking ? !block_tracking : !block_ads) continue;
    if (rule.kind != 0 || (generic_disabled && rule.scope.empty()) ||
        !ScopeApplies(host, rule.scope) || exceptions.contains(rule.selector))
      continue;
    hidden.insert(rule.selector);
  }
  std::string css;
  for (std::string_view selector : hidden) {
    css.append(selector);
    css.append("{display:none!important;}\n");
  }
  return css;
}
inline std::string BuildProceduralRules(std::string_view host,
                                        bool block_ads = true,
                                        bool block_tracking = true) {
  bool generic_disabled = false;
  bool hide_all = false;
  std::set<std::string_view> exceptions;
  for (const auto& rule : kCosmeticRules) {
    if (rule.tracking ? !block_tracking : !block_ads) continue;
    if (!ScopeApplies(host, rule.scope)) continue;
    if (rule.kind == 3) { hide_all = true; break; }
    if (rule.kind == 2) generic_disabled = true;
    if (rule.kind == 1 || rule.kind == 5 || rule.kind == 9 || rule.kind == 11)
      exceptions.insert(rule.selector);
  }
  if (hide_all) return {};
  std::string json = "[";
  bool first = true;
  for (const auto& rule : kCosmeticRules) {
    if (rule.tracking ? !block_tracking : !block_ads) continue;
    if (rule.kind != 4 && rule.kind != 6 && rule.kind != 8 &&
        rule.kind != 10) continue;
    if ((generic_disabled && rule.scope.empty()) ||
        !ScopeApplies(host, rule.scope) || exceptions.contains(rule.selector))
      continue;
    if (!first) json.push_back(',');
    first = false;
    json.push_back('[');
    json.append(TmbCosmeticJsonEscape(rule.selector));
    json.push_back(',');
    json.append(std::to_string(rule.kind));
    json.push_back(']');
  }
  if (first) return {};
  json.push_back(']');
  return json;
}
inline std::string BuildProceduralScript(std::string_view rules_json) {
  std::string script(kTmbCosmeticEngineScript);
  script.append("\nif (typeof __tmbCosmeticApply === 'function') { __tmbCosmeticApply(");
  script.append(rules_json);
  script.append("); }\n");
  return script;
}
}  // namespace tmb::content_filter
#endif
