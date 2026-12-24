inline bool HostInDomain(std::string_view host, std::string_view domain) {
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
inline std::string BuildCSS(std::string_view host) {
  bool generic_disabled = false;
  std::set<std::string_view> hidden;
  std::set<std::string_view> exceptions;
  for (const auto& rule : kCosmeticRules) {
    if (!ScopeApplies(host, rule.scope)) continue;
    if (rule.kind == 3) return {};
    if (rule.kind == 2) generic_disabled = true;
    if (rule.kind == 1) exceptions.insert(rule.selector);
  }
  for (const auto& rule : kCosmeticRules) {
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
}  // namespace tmb::content_filter
#endif
