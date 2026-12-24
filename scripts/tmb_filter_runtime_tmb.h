inline bool DomainMatches(std::string_view host, std::string_view domain) {
  if (host == domain) return true;
  return host.size() > domain.size() && host.ends_with(domain) &&
         host[host.size() - domain.size() - 1] == '.';
}
inline bool DomainScopeMatches(std::string_view initiator,
                               std::string_view scope) {
  if (scope.empty()) return true;
  bool has_positive = false;
  bool has_match = false;
  size_t start = 1;
  while (start < scope.size()) {
    size_t end = scope.find('|', start);
    if (end == std::string_view::npos) end = scope.size();
    std::string_view entry = scope.substr(start, end - start);
    bool excluded = entry.starts_with('~');
    if (excluded) entry.remove_prefix(1);
    else has_positive = true;
    if (!initiator.empty() && DomainMatches(initiator, entry)) {
      if (excluded) return false;
      has_match = true;
    }
    start = end + 1;
  }
  return !has_positive || has_match;
}
inline bool IsSeparator(char c) {
  const unsigned char value = static_cast<unsigned char>(c);
  return !std::isalnum(value) && c != '_' && c != '-' && c != '.' && c != '%';
}
inline bool SameChar(char a, char b, bool match_case) {
  if (match_case) return a == b;
  return std::tolower(static_cast<unsigned char>(a)) ==
         std::tolower(static_cast<unsigned char>(b));
}
inline bool PathMatches(std::string_view value, std::string_view pattern,
                        bool match_case) {
  if (pattern.empty()) return true;
  if (pattern.starts_with('|')) pattern.remove_prefix(1);
  bool end_anchored = pattern.ends_with('|');
  if (end_anchored) pattern.remove_suffix(1);
  size_t value_pos = 0;
  size_t pattern_pos = 0;
  size_t last_star = std::string_view::npos;
  size_t retry_pos = 0;
  while (value_pos < value.size()) {
    if (pattern_pos < pattern.size() && pattern[pattern_pos] == '*') {
      last_star = pattern_pos++;
      retry_pos = value_pos;
      continue;
    }
    if (pattern_pos == pattern.size()) {
      if (!end_anchored) return true;
      if (last_star != std::string_view::npos && retry_pos < value.size()) {
        pattern_pos = last_star + 1;
        value_pos = ++retry_pos;
        continue;
      }
      return false;
    }
    const char filter_char = pattern[pattern_pos];
    const char value_char = value[value_pos];
    const bool matches = filter_char == '^' ? IsSeparator(value_char)
                                             : SameChar(filter_char, value_char, match_case);
    if (matches) {
      ++pattern_pos;
      ++value_pos;
      continue;
    }
    if (last_star != std::string_view::npos && retry_pos < value.size()) {
      pattern_pos = last_star + 1;
      value_pos = ++retry_pos;
      continue;
    }
    return false;
  }
  while (pattern_pos < pattern.size() && pattern[pattern_pos] == '*')
    ++pattern_pos;
  return pattern_pos == pattern.size() &&
         (!end_anchored || value_pos == value.size());
}
inline bool RuleMatches(const Rule& rule, const GURL& url,
                        std::string_view request_path,
                        std::string_view initiator, bool third_party,
                        RequestType type) {
  if ((rule.flags & kThirdPartyOnly) && !third_party) return false;
  if ((rule.flags & kFirstPartyOnly) && third_party) return false;
  if (!DomainScopeMatches(initiator, rule.domains)) return false;
  if (type == RequestType::kUnknown) {
    if (rule.type_mask != kAllRequestTypes) return false;
  } else if (!(rule.type_mask & (1u << static_cast<uint8_t>(type)))) {
    return false;
  }
  std::string_view request_host = url.host();
  if ((rule.flags & kRequireSubdomain) && request_host == rule.host)
    return false;
  return PathMatches(request_path, rule.path_pattern, rule.flags & kMatchCase);
}
inline bool GroupBlocks(std::string_view host, const GURL& url,
                        std::string_view initiator, bool third_party,
                        RequestType type, std::span<const Rule> block_rules,
                        std::span<const Rule> exception_rules) {
  const std::string request_path = url.PathForRequest();
  bool ordinary = false;
  bool important = false;
  std::string_view candidate_host = host;
  while (!candidate_host.empty()) {
    for (auto rule = std::lower_bound(
             block_rules.begin(), block_rules.end(), candidate_host,
             [](const Rule& candidate, std::string_view key) {
               return candidate.host < key;
             });
         rule != block_rules.end() && rule->host == candidate_host; ++rule) {
      if (!RuleMatches(*rule, url, request_path, initiator, third_party, type))
        continue;
      if (rule->flags & kImportant) important = true;
      else ordinary = true;
    }
    size_t dot = candidate_host.find('.');
    if (dot == std::string_view::npos) break;
    candidate_host.remove_prefix(dot + 1);
  }
  if (important) return true;
  bool exception = false;
  candidate_host = host;
  while (!candidate_host.empty()) {
    for (auto rule = std::lower_bound(
             exception_rules.begin(), exception_rules.end(), candidate_host,
             [](const Rule& candidate, std::string_view key) {
               return candidate.host < key;
             });
         rule != exception_rules.end() && rule->host == candidate_host; ++rule) {
      if (RuleMatches(*rule, url, request_path, initiator, third_party, type))
        exception = true;
    }
    size_t dot = candidate_host.find('.');
    if (dot == std::string_view::npos) break;
    candidate_host.remove_prefix(dot + 1);
  }
  return ordinary && !exception;
}
inline bool ShouldBlock(const GURL& url, std::string_view initiator,
                        bool third_party, RequestType type,
                        bool block_ads = true, bool block_tracking = true) {
  if (block_ads &&
      GroupBlocks(url.host(), url, initiator, third_party, type,
                  kAdsBlockRules, kAdsExceptionsRules))
    return true;
  return block_tracking &&
      GroupBlocks(url.host(), url, initiator, third_party, type,
                  kTrackingBlockRules, kTrackingExceptionsRules);
}
}  // namespace net::tmb
#endif
