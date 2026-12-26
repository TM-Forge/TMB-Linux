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
inline char TmbLowerAscii(char c) {
  const unsigned char value = static_cast<unsigned char>(c);
  return static_cast<char>(std::tolower(value));
}

inline bool TmbPatternMatchesFrom(std::string_view value, std::string_view pattern,
                                   size_t start, bool end_anchored,
                                   bool match_case) {
  size_t vi = start;
  size_t pi = 0;
  size_t star_pi = std::string_view::npos;
  size_t star_vi = 0;
  while (true) {
    if (pi == pattern.size()) {
      if (!end_anchored || vi == value.size()) return true;
      if (star_pi != std::string_view::npos) {
        pi = star_pi + 1;
        vi = ++star_vi;
        continue;
      }
      return false;
    }
    const char pc = pattern[pi];
    if (pc == '*') {
      star_pi = pi++;
      star_vi = vi;
      continue;
    }
    if (vi >= value.size()) {
      while (pi < pattern.size() &&
             (pattern[pi] == '*' || pattern[pi] == '^')) {
        ++pi;
      }
      return pi == pattern.size();
    }
    if (pc == '^') {
      if (IsSeparator(value[vi])) {
        ++pi;
        ++vi;
        continue;
      }
    } else if (SameChar(pc, value[vi], match_case)) {
      ++pi;
      ++vi;
      continue;
    }
    if (star_pi != std::string_view::npos) {
      pi = star_pi + 1;
      vi = ++star_vi;
      continue;
    }
    return false;
  }
}

inline bool TmbPatternMatches(std::string_view value, std::string_view pattern,
                              bool match_case) {
  if (pattern.empty()) return true;
  if (pattern.front() == '|') {
    pattern.remove_prefix(1);
    if (pattern.empty()) return true;
    const bool end_anchored = pattern.back() == '|';
    if (end_anchored) pattern.remove_suffix(1);
    return TmbPatternMatchesFrom(value, pattern, 0, end_anchored, match_case);
  }
  const bool end_anchored = !pattern.empty() && pattern.back() == '|';
  std::string_view pat = pattern;
  if (end_anchored) pat.remove_suffix(1);
  for (size_t start = 0; start <= value.size(); ++start) {
    if (TmbPatternMatchesFrom(value, pat, start, end_anchored, match_case))
      return true;
  }
  return false;
}

inline bool TmbRegexPatternMatches(std::string_view value,
                                   std::string_view regex,
                                   bool match_case) {
  // EasyList's current regex rules use /(https?:\/\/)<literal>\.{N,}/.
  std::string_view body = regex;
  if (body.size() > 1 && body.front() == '/' && body.back() == '/') {
    body.remove_prefix(1);
    body.remove_suffix(1);
  }
  constexpr std::string_view kSchemeGroup = "(https?:\\/\\/)";
  const bool has_scheme_group = body.starts_with(kSchemeGroup);
  std::string_view rest =
      has_scheme_group ? body.substr(kSchemeGroup.size()) : body;
  const size_t quantifier = rest.rfind(".{");
  if (quantifier == std::string_view::npos || rest.back() != '}')
    return false;
  std::string_view minimum_text =
      rest.substr(quantifier + 2, rest.size() - quantifier - 3);
  if (minimum_text.empty()) return false;
  size_t minimum = 0;
  bool seen_comma = false;
  for (char c : minimum_text) {
    if (c == ',' && !seen_comma) {
      seen_comma = true;
      continue;
    }
    if (!std::isdigit(static_cast<unsigned char>(c))) return false;
    if (!seen_comma) {
      minimum = minimum * 10 + static_cast<size_t>(c - '0');
      if (minimum > 4096) return false;
    }
  }
  if (minimum == 0) return false;
  std::string literal;
  const std::string_view literal_part = rest.substr(0, quantifier);
  for (size_t i = 0; i < literal_part.size(); ++i) {
    if (literal_part[i] == '\\' && i + 1 < literal_part.size()) {
      literal.push_back(literal_part[++i]);
    } else {
      literal.push_back(literal_part[i]);
    }
  }
  if (!has_scheme_group) {
    const std::string text(value);
    std::string needle = literal;
    if (!match_case) {
      for (char& c : needle) c = TmbLowerAscii(c);
    }
    size_t pos = 0;
    std::string haystack = text;
    if (!match_case) {
      for (char& c : haystack) c = TmbLowerAscii(c);
    }
    while ((pos = haystack.find(needle, pos)) != std::string::npos) {
      if (haystack.size() - pos - needle.size() >= minimum) return true;
      ++pos;
    }
    return false;
  }
  const std::string_view prefixes[] = {"http://", "https://"};
  for (std::string_view prefix : prefixes) {
    std::string candidate;
    candidate.reserve(prefix.size() + literal.size());
    candidate.append(prefix);
    candidate.append(literal);
    std::string haystack(value);
    std::string needle = candidate;
    if (!match_case) {
      for (char& c : haystack) c = TmbLowerAscii(c);
      for (char& c : needle) c = TmbLowerAscii(c);
    }
    size_t search = 0;
    while ((search = haystack.find(needle, search)) != std::string::npos) {
      if (haystack.size() - search >= needle.size() + minimum) return true;
      ++search;
    }
  }
  return false;
}

inline bool RuleBaseMatches(const Rule& rule, std::string_view initiator,
                            bool third_party, RequestType type) {
  if ((rule.flags & kThirdPartyOnly) && !third_party) return false;
  if ((rule.flags & kFirstPartyOnly) && third_party) return false;
  if (!DomainScopeMatches(initiator, rule.domains)) return false;
  if (type == RequestType::kUnknown) {
    if (rule.type_mask != kAllRequestTypes) return false;
  } else if (!(rule.type_mask & (1u << static_cast<uint8_t>(type)))) {
    return false;
  }
  return true;
}

inline bool RuleMatches(const Rule& rule, const GURL& url,
                        std::string_view request_path,
                        std::string_view initiator, bool third_party,
                        RequestType type) {
  if (!RuleBaseMatches(rule, initiator, third_party, type)) return false;
  std::string_view request_host = url.host();
  if ((rule.flags & kRequireSubdomain) && request_host == rule.host)
    return false;
  return PathMatches(request_path, rule.path_pattern, rule.flags & kMatchCase);
}

inline bool RuleMatchesGeneric(const Rule& rule, const GURL& url,
                               std::string_view initiator, bool third_party,
                               RequestType type) {
  if (rule.path_pattern.empty()) return false;
  if (!RuleBaseMatches(rule, initiator, third_party, type)) return false;
  const std::string& spec = url.spec();
  if (rule.flags & kRegexPattern)
    return TmbRegexPatternMatches(spec, rule.path_pattern,
                                  rule.flags & kMatchCase);
  return TmbPatternMatches(spec, rule.path_pattern, rule.flags & kMatchCase);
}

struct TmbMatchSummary {
  bool matched = false;
  bool important = false;
};

inline TmbMatchSummary CollectRuleMatches(
    std::span<const Rule> rules, const GURL& url, std::string_view initiator,
    bool third_party, RequestType type) {
  TmbMatchSummary summary;
  // Generic patterns have an empty host and sort before host-anchored rules.
  for (const Rule& rule : rules) {
    if (!rule.host.empty()) break;
    if (RuleMatchesGeneric(rule, url, initiator, third_party, type)) {
      summary.matched = true;
      if (rule.flags & kImportant) summary.important = true;
    }
  }
  std::string_view candidate_host = url.host();
  const std::string request_path = url.PathForRequest();
  while (!candidate_host.empty()) {
    for (auto rule = std::lower_bound(
             rules.begin(), rules.end(), candidate_host,
             [](const Rule& candidate, std::string_view key) {
               return candidate.host < key;
             });
         rule != rules.end() && rule->host == candidate_host; ++rule) {
      if (RuleMatches(*rule, url, request_path, initiator, third_party, type)) {
        summary.matched = true;
        if (rule->flags & kImportant) summary.important = true;
      }
    }
    size_t dot = candidate_host.find('.');
    if (dot == std::string_view::npos) break;
    candidate_host.remove_prefix(dot + 1);
  }
  return summary;
}

inline bool GroupBlocks(const GURL& url, std::string_view initiator,
                        bool third_party, RequestType type,
                        std::span<const Rule> block_rules,
                        std::span<const Rule> exception_rules) {
  TmbMatchSummary blocks =
      CollectRuleMatches(block_rules, url, initiator, third_party, type);
  if (!blocks.matched) return false;
  if (blocks.important) return true;
  TmbMatchSummary exceptions =
      CollectRuleMatches(exception_rules, url, initiator, third_party, type);
  return !exceptions.matched;
}

struct TmbRuntimeCosmeticRule {
  std::string_view scope;
  std::string_view selector;
  int kind;
};

struct FilterData {
  std::deque<std::string> strings;
  std::vector<Rule> ads_block_rules;
  std::vector<Rule> ads_exception_rules;
  std::vector<Rule> tracking_block_rules;
  std::vector<Rule> tracking_exception_rules;
  std::vector<TmbRuntimeCosmeticRule> cosmetic_rules;
};

inline std::string TmbLowerString(std::string_view text) {
  std::string out(text);
  for (char& c : out) c = TmbLowerAscii(c);
  return out;
}

inline std::string_view TmbStore(FilterData* data, std::string value) {
  data->strings.push_back(std::move(value));
  return std::string_view(data->strings.back());
}

inline bool TmbValidHost(std::string_view host) {
  if (host.empty() ||
      !std::isalnum(static_cast<unsigned char>(host.front())) ||
      !std::isalnum(static_cast<unsigned char>(host.back())))
    return false;
  for (char c : host) {
    const unsigned char u = static_cast<unsigned char>(c);
    if (!(std::isalnum(u) || c == '.' || c == '-')) return false;
  }
  size_t start = 0;
  while (start <= host.size()) {
    size_t end = host.find('.', start);
    if (end == std::string_view::npos) end = host.size();
    if (end == start) return false;
    if (host[start] == '-' || host[end - 1] == '-') return false;
    start = end + 1;
  }
  return true;
}

inline uint32_t TmbTypeBit(std::string_view name) {
  if (name == "other") return 1u;
  if (name == "document") return 2u;
  if (name == "subdocument") return 4u;
  if (name == "script") return 8u;
  if (name == "image") return 16u;
  if (name == "stylesheet") return 32u;
  if (name == "xmlhttprequest") return 64u;
  if (name == "object" || name == "object-subrequest") return 128u;
  if (name == "media") return 256u;
  if (name == "font") return 512u;
  if (name == "websocket") return 1024u;
  if (name == "ping") return 2048u;
  if (name == "popup") return 4096u;
  return 0u;
}

inline void TmbEmitRule(FilterData* data, bool tracking_group,
                        bool is_exception, std::string host,
                        std::string tail, std::string domains,
                        uint32_t type_mask, uint32_t flags) {
  const Rule rule{
      TmbStore(data, std::move(host)),
      TmbStore(data, std::move(tail)),
      domains.empty() ? std::string_view() : TmbStore(data, std::move(domains)),
      type_mask, flags};
  if (tracking_group) {
    (is_exception ? data->tracking_exception_rules
                  : data->tracking_block_rules).push_back(rule);
  } else {
    (is_exception ? data->ads_exception_rules : data->ads_block_rules)
        .push_back(rule);
  }
}

inline void TmbParseNetworkRules(FilterData* data, std::string_view text,
                                 bool tracking_group) {
  constexpr uint32_t kAllTypes = 8191u;
  constexpr uint32_t kTrackingDefaultTypes = 8u + 16u + 64u + 2048u;
  size_t pos = 0;
  while (pos <= text.size()) {
    size_t newline = text.find('\n', pos);
    if (newline == std::string_view::npos) newline = text.size();
    std::string_view line = text.substr(pos, newline - pos);
    pos = newline + 1;
    if (!line.empty() && line.back() == '\r') line.remove_suffix(1);
    if (line.empty() || line[0] == '!' || line[0] == '[') {
      if (newline == text.size()) break;
      continue;
    }
    bool is_exception = false;
    if (line.starts_with("@@")) {
      is_exception = true;
      line.remove_prefix(2);
    }
    const bool domain_mode = line.starts_with("||");
    if (!domain_mode &&
        (line.starts_with("#") || line.find("##") != std::string_view::npos ||
         line.find("#@#") != std::string_view::npos ||
         line.find("#?#") != std::string_view::npos ||
         line.find("#$#") != std::string_view::npos ||
         line.find("#%#") != std::string_view::npos)) {
      if (newline == text.size()) break;
      continue;
    }
    std::string options;
    std::string_view pattern = line;
    const size_t dollar = line.find('$');
    if (dollar != std::string_view::npos) {
      options = std::string(line.substr(dollar + 1));
      pattern = line.substr(0, dollar);
    }
    bool require_subdomain = false;
    std::string host;
    std::string tail;
    bool is_regex = false;
    if (domain_mode) {
      std::string_view raw = pattern.substr(2);
      if (raw.starts_with("*.")) {
        require_subdomain = true;
        raw.remove_prefix(2);
      }
      size_t split = 0;
      while (split < raw.size()) {
        const unsigned char c = static_cast<unsigned char>(raw[split]);
        if (!(std::isalnum(c) || raw[split] == '.' || raw[split] == '-')) break;
        ++split;
      }
      host = TmbLowerString(raw.substr(0, split));
      tail.assign(raw.substr(split));
      if (!tail.empty() && tail[0] == ':') {
        if (newline == text.size()) break;
        continue;
      }
      if (!tail.empty() && tail[0] == '?') tail.insert(tail.begin(), '/');
      if (!TmbValidHost(host)) {
        if (newline == text.size()) break;
        continue;
      }
    } else {
      std::string_view raw = pattern;
      if (raw.empty()) {
        if (newline == text.size()) break;
        continue;
      }
      if (raw.size() > 2 && raw.front() == '/' && raw.back() == '/')
        is_regex = true;
      tail.assign(raw);
    }

    uint32_t type_allow = 0;
    uint32_t type_deny_mask = 0;
    bool has_positive_type = false;
    bool third_party_only = tracking_group;
    bool first_party_only = false;
    bool match_case = false;
    bool important = false;
    bool unsupported = false;
    std::string domains;

    if (!options.empty()) {
      size_t start = 0;
      while (start <= options.size()) {
        size_t comma = options.find(',', start);
        if (comma == std::string::npos) comma = options.size();
        std::string option = TmbLowerString(
            std::string_view(options).substr(start, comma - start));
        bool negated = false;
        if (!option.empty() && option[0] == '~') {
          negated = true;
          option.erase(0, 1);
        }
        if (option == "third-party" || option == "3p") {
          third_party_only = false;
          if (negated) first_party_only = true;
          else third_party_only = true;
        } else if (option == "match-case" && !negated) {
          match_case = true;
        } else if (option == "important" && !negated) {
          important = true;
        } else if (option == "domain" ||
                   option.rfind("domain=", 0) == 0) {
          if (negated || option == "domain") {
            unsupported = true;
          } else {
            const std::string_view value(option);
            std::string_view list = value.substr(7);
            size_t dstart = 0;
            while (dstart <= list.size()) {
              size_t dend = list.find('|', dstart);
              if (dend == std::string_view::npos) dend = list.size();
              std::string_view entry = list.substr(dstart, dend - dstart);
              bool valid = !entry.empty();
              for (size_t i = 0; valid && i < entry.size(); ++i) {
                const unsigned char c = static_cast<unsigned char>(entry[i]);
                if (!(std::isalnum(c) || entry[i] == '_' || entry[i] == '.' ||
                      entry[i] == '~' || entry[i] == '-')) {
                  valid = false;
                }
              }
              if (!valid || entry.find_first_of("*^") != std::string_view::npos) {
                unsupported = true;
              } else {
                if (entry.front() == '.') entry.remove_prefix(1);
                domains.push_back('|');
                domains.append(entry);
              }
              if (dend == list.size()) break;
              dstart = dend + 1;
            }
          }
        } else if (option == "rewrite" || option.rfind("rewrite=", 0) == 0 ||
                   option == "redirect" || option.rfind("redirect=", 0) == 0 ||
                   option == "redirect-rule" ||
                   option.rfind("redirect-rule=", 0) == 0) {
          // TMB applies the rule by blocking instead of fetching a scriptlet.
        } else if (option == "badfilter" || option == "csp" ||
                   option.rfind("csp=", 0) == 0 ||
                   option.rfind("method=", 0) == 0 ||
                   option == "generichide" || option == "elemhide" ||
                   option == "ghide" || option == "ehide") {
          unsupported = true;
        } else {
          const uint32_t bit = TmbTypeBit(option);
          if (bit) {
            if (negated) {
              type_deny_mask |= bit;
            } else {
              has_positive_type = true;
              type_allow |= bit;
            }
          } else if (option == "all" && !negated) {
            has_positive_type = true;
            type_allow = kAllTypes;
          } else {
            unsupported = true;
          }
        }
        if (comma == options.size()) break;
        start = comma + 1;
      }
    }
    if (unsupported || (third_party_only && first_party_only)) {
      if (newline == text.size()) break;
      continue;
    }
    uint32_t type_mask;
    if (has_positive_type) type_mask = type_allow;
    else if (tracking_group) type_mask = kTrackingDefaultTypes;
    else type_mask = kAllTypes;
    for (uint32_t bit_index = 0; bit_index <= 12; ++bit_index) {
      const uint32_t bit = 1u << bit_index;
      if (type_deny_mask & bit) type_mask &= ~bit;
    }
    const uint32_t flags =
        (third_party_only ? 2u : 0u) | (first_party_only ? 4u : 0u) |
        (require_subdomain ? 8u : 0u) | (match_case ? 16u : 0u) |
        (important ? 32u : 0u) | (is_regex ? 64u : 0u);
    TmbEmitRule(data, tracking_group, is_exception, std::move(host),
                std::move(tail), std::move(domains), type_mask, flags);
    if (newline == text.size()) break;
  }
}

inline bool TmbCosmeticScopeAllowed(std::string_view scope) {
  for (char c : scope) {
    const unsigned char u = static_cast<unsigned char>(c);
    if (!(std::isalnum(u) || c == '.' || c == ',' || c == '_' || c == '~' ||
          c == '-' || c == '*')) return false;
  }
  return true;
}

inline bool TmbCosmeticSelectorInvalid(std::string_view selector) {
  if (selector.empty() || selector.starts_with("+js(") ||
      selector.starts_with("^")) return true;
  for (char c : selector) {
    if (c == '{' || c == '}') return true;
  }
  return selector.find("#@#%#") != std::string_view::npos ||
         selector.find("#%#") != std::string_view::npos;
}

inline bool TmbCosmeticSelectorProcedural(std::string_view selector) {
  static constexpr std::string_view kMarkers[] = {
      ":has-text(", ":contains(", ":-abp-contains(", ":xpath(",
      ":-abp-properties(", ":upward(", ":remove(", ":style(",
      ":matches-css(", ":matches-attr(", ":matches-path(", ":watch-attr(",
      ":others(", ":min-text-length(", ":nth-ancestor(", ":if-not(",
      ":if("};
  for (std::string_view marker : kMarkers) {
    if (selector.find(marker) != std::string_view::npos) return true;
  }
  return false;
}

inline void TmbParseCosmeticRules(FilterData* data, std::string_view text) {
  size_t pos = 0;
  while (pos <= text.size()) {
    size_t newline = text.find('\n', pos);
    if (newline == std::string_view::npos) newline = text.size();
    std::string_view line = text.substr(pos, newline - pos);
    pos = newline + 1;
    if (!line.empty() && line.back() == '\r') line.remove_suffix(1);
    if (line.empty() || line[0] == '!') {
      if (newline == text.size()) break;
      continue;
    }
    if (line.starts_with("@@||")) {
      const std::string_view rest = line.substr(4);
      const size_t caret = rest.find('^');
      if (caret != std::string_view::npos) {
        const std::string_view suffix = rest.substr(caret);
        int kind = -1;
        if (suffix == "^$generichide") kind = 2;
        else if (suffix == "^$elemhide") kind = 3;
        if (kind >= 0) {
          const std::string_view host = rest.substr(0, caret);
          bool valid = !host.empty();
          for (size_t i = 0; valid && i < host.size(); ++i) {
            const unsigned char c = static_cast<unsigned char>(host[i]);
            if (!(std::isalnum(c) || host[i] == '.' || host[i] == '-' ||
                  host[i] == '*'))
              valid = false;
          }
          if (valid) {
            data->cosmetic_rules.push_back(
                {TmbStore(data, TmbLowerString(host)), std::string_view(), kind});
          }
        }
      }
      if (newline == text.size()) break;
      continue;
    }
    if (line.starts_with("@@||") || line.starts_with("||")) {
      if (newline == text.size()) break;
      continue;
    }
    size_t attr = std::string_view::npos;
    size_t marker_len = 0;
    int kind = 0;
    if ((attr = line.find("#@?#")) != std::string_view::npos) {
      marker_len = 4; kind = 5;
    } else if ((attr = line.find("#?#")) != std::string_view::npos) {
      marker_len = 3; kind = 4;
    } else if ((attr = line.find("#@#")) != std::string_view::npos) {
      marker_len = 3; kind = 1;
    } else if ((attr = line.find("##")) != std::string_view::npos) {
      marker_len = 2; kind = 0;
    }
    if (attr == std::string_view::npos) {
      if (newline == text.size()) break;
      continue;
    }
    const std::string_view scope = line.substr(0, attr);
    const std::string_view selector = line.substr(attr + marker_len);
    if (!TmbCosmeticScopeAllowed(scope) ||
        TmbCosmeticSelectorInvalid(selector)) {
      if (newline == text.size()) break;
      continue;
    }
    if (kind == 0 || kind == 1) {
      if (selector.find(":style(") != std::string_view::npos) kind = 6;
      else if (TmbCosmeticSelectorProcedural(selector))
        kind = (kind == 1 ? 5 : 4);
    }
    std::string clean(selector);
    for (char& c : clean) {
      if (c == '\t') c = ' ';
    }
    const std::string lower_scope = TmbLowerString(scope);
    const std::string_view stored_scope = TmbStore(data, lower_scope);
    const std::string_view stored_selector =
        TmbStore(data, std::move(clean));
    data->cosmetic_rules.push_back({stored_scope, stored_selector, kind});
    if (newline == text.size()) break;
  }
}

inline bool TmbRuntimeWildcardHost(std::string_view host,
                                   std::string_view pattern) {
  std::string anchored;
  anchored.reserve(pattern.size() + 2);
  anchored.push_back('|');
  anchored.append(pattern);
  anchored.push_back('|');
  return TmbPatternMatches(host, anchored, true);
}

inline bool TmbRuntimeHostInDomain(std::string_view host,
                                   std::string_view domain) {
  if (domain.find('*') != std::string_view::npos)
    return TmbRuntimeWildcardHost(host, domain);
  return host == domain ||
         (host.size() > domain.size() && host.ends_with(domain) &&
          host[host.size() - domain.size() - 1] == '.');
}

inline bool TmbRuntimeScopeApplies(std::string_view host,
                                   std::string_view scope) {
  if (scope.empty()) return true;
  bool positive = false;
  bool matched = false;
  while (!scope.empty()) {
    const size_t comma = scope.find(',');
    std::string_view entry = scope.substr(0, comma);
    const bool excluded = entry.starts_with('~');
    if (excluded) entry.remove_prefix(1);
    else positive = true;
    if (TmbRuntimeHostInDomain(host, entry)) {
      if (excluded) return false;
      matched = true;
    }
    if (comma == std::string_view::npos) break;
    scope.remove_prefix(comma + 1);
  }
  return !positive || matched;
}

inline std::string TmbJsonEscape(std::string_view value) {
  std::string out;
  out.reserve(value.size() + 2);
  out.push_back('"');
  for (char c : value) {
    const unsigned char u = static_cast<unsigned char>(c);
    if (c == '"' || c == '\\') {
      out.push_back('\\'); out.push_back(c);
    } else if (c == '\n') {
      out.append("\\n");
    } else if (c == '\r') {
      out.append("\\r");
    } else if (c == '\t') {
      out.append("\\t");
    } else if (u < 0x20) {
      static constexpr char kHex[] = "0123456789abcdef";
      out.append("\\u00");
      out.push_back(kHex[u >> 4]);
      out.push_back(kHex[u & 15]);
    } else {
      out.push_back(c);
    }
  }
  out.push_back('"');
  return out;
}

inline std::string BuildCosmeticCSS(const FilterData& data,
                                    std::string_view host) {
  bool generic_disabled = false;
  std::set<std::string_view> hidden;
  std::set<std::string_view> exceptions;
  for (const auto& rule : data.cosmetic_rules) {
    if (!TmbRuntimeScopeApplies(host, rule.scope)) continue;
    if (rule.kind == 3) return {};
    if (rule.kind == 2) generic_disabled = true;
    if (rule.kind == 1 || rule.kind == 5) exceptions.insert(rule.selector);
  }
  for (const auto& rule : data.cosmetic_rules) {
    if (rule.kind != 0 || (generic_disabled && rule.scope.empty()) ||
        !TmbRuntimeScopeApplies(host, rule.scope) ||
        exceptions.contains(rule.selector)) {
      continue;
    }
    hidden.insert(rule.selector);
  }
  std::string css;
  for (std::string_view selector : hidden) {
    css.append(selector);
    css.append("{display:none!important;}\n");
  }
  return css;
}

inline std::string BuildProceduralRules(const FilterData& data,
                                        std::string_view host) {
  bool generic_disabled = false;
  bool hide_all = false;
  std::set<std::string_view> exceptions;
  for (const auto& rule : data.cosmetic_rules) {
    if (!TmbRuntimeScopeApplies(host, rule.scope)) continue;
    if (rule.kind == 3) { hide_all = true; break; }
    if (rule.kind == 2) generic_disabled = true;
    if (rule.kind == 1 || rule.kind == 5) exceptions.insert(rule.selector);
  }
  if (hide_all) return {};
  std::string json = "[";
  bool first = true;
  for (const auto& rule : data.cosmetic_rules) {
    if (rule.kind != 4 && rule.kind != 6) continue;
    if ((generic_disabled && rule.scope.empty()) ||
        !TmbRuntimeScopeApplies(host, rule.scope) ||
        exceptions.contains(rule.selector)) continue;
    if (!first) json.push_back(',');
    first = false;
    json.push_back('[');
    json.append(TmbJsonEscape(rule.selector));
    json.push_back(',');
    json.append(std::to_string(rule.kind));
    json.push_back(']');
  }
  if (first) return {};
  json.push_back(']');
  return json;
}

inline std::shared_ptr<const FilterData> ParseFilterData(
    std::string_view ads_list, std::string_view tracking_list) {
  if (ads_list.empty() || tracking_list.empty()) return nullptr;
  auto data = std::make_shared<FilterData>();
  TmbParseNetworkRules(data.get(), ads_list, false);
  TmbParseNetworkRules(data.get(), tracking_list, true);
  TmbParseCosmeticRules(data.get(), ads_list);
  TmbParseCosmeticRules(data.get(), tracking_list);
  if (data->ads_block_rules.empty() || data->tracking_block_rules.empty())
    return nullptr;
  const auto by_host = [](const Rule& a, const Rule& b) {
    return a.host < b.host;
  };
  std::sort(data->ads_block_rules.begin(), data->ads_block_rules.end(), by_host);
  std::sort(data->ads_exception_rules.begin(), data->ads_exception_rules.end(),
            by_host);
  std::sort(data->tracking_block_rules.begin(),
            data->tracking_block_rules.end(), by_host);
  std::sort(data->tracking_exception_rules.begin(),
            data->tracking_exception_rules.end(), by_host);
  return data;
}

inline bool ShouldBlock(const GURL& url, std::string_view initiator,
                        bool third_party, RequestType type,
                        bool block_ads = true, bool block_tracking = true,
                        const FilterData* runtime = nullptr) {
  if (runtime && (block_ads || block_tracking)) {
    if (block_ads &&
        GroupBlocks(url, initiator, third_party, type,
                    runtime->ads_block_rules, runtime->ads_exception_rules))
      return true;
    return block_tracking &&
           GroupBlocks(url, initiator, third_party, type,
                       runtime->tracking_block_rules,
                       runtime->tracking_exception_rules);
  }
  if (block_ads &&
      GroupBlocks(url, initiator, third_party, type,
                  kAdsBlockRules, kAdsExceptionsRules))
    return true;
  return block_tracking &&
      GroupBlocks(url, initiator, third_party, type,
                  kTrackingBlockRules, kTrackingExceptionsRules);
}
}  // namespace net::tmb
#endif
