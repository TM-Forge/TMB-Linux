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

struct TmbRegexNode {
  enum Type : uint8_t {
    kLiteral, kAny, kClass, kDigit, kWord, kSpace,
    kAnchorStart, kAnchorEnd, kSequence, kAlternation, kRepeat
  };
  Type type = kLiteral;
  char literal = 0;
  bool negated = false;
  std::string cls;
  int min_rep = 1;
  int max_rep = 1;
  std::vector<int> children;
};

struct TmbRegexParser {
  std::string_view pattern;
  size_t pos = 0;
  std::vector<TmbRegexNode> nodes;

  int AddNode(TmbRegexNode::Type type) {
    nodes.emplace_back();
    nodes.back().type = type;
    return static_cast<int>(nodes.size()) - 1;
  }

  int MakeRepeat(int child, int min_rep, int max_rep) {
    int idx = AddNode(TmbRegexNode::kRepeat);
    nodes[idx].children.push_back(child);
    nodes[idx].min_rep = min_rep;
    nodes[idx].max_rep = max_rep;
    return idx;
  }

  bool ParseBraceQuantifier(int* min_rep, int* max_rep) {
    size_t save = pos;
    if (pos >= pattern.size() || pattern[pos] != '{') return false;
    ++pos;
    int low = 0;
    bool has_low = false;
    while (pos < pattern.size() && pattern[pos] >= '0' && pattern[pos] <= '9') {
      has_low = true;
      low = low * 10 + (pattern[pos++] - '0');
      if (low > 100000) { pos = save; return false; }
    }
    if (!has_low) { pos = save; return false; }
    int high = low;
    if (pos < pattern.size() && pattern[pos] == ',') {
      ++pos;
      if (pos < pattern.size() && pattern[pos] == '}') {
        high = -1;
      } else {
        high = 0;
        bool has_high = false;
        while (pos < pattern.size() && pattern[pos] >= '0' &&
               pattern[pos] <= '9') {
          has_high = true;
          high = high * 10 + (pattern[pos++] - '0');
          if (high > 100000) { pos = save; return false; }
        }
        if (!has_high) { pos = save; return false; }
      }
    }
    if (pos >= pattern.size() || pattern[pos] != '}') { pos = save; return false; }
    ++pos;
    *min_rep = low;
    *max_rep = high;
    return true;
  }

  int ParseAtom() {
    if (pos >= pattern.size()) return -1;
    char c = pattern[pos++];
    if (c == '(') {
      if (pos + 1 < pattern.size() && pattern[pos] == '?') {
        if (pattern[pos + 1] == ':') pos += 2;
        else if (pattern[pos + 1] == '=' || pattern[pos + 1] == '!') {
          // Lookarounds are not used by current EasyList/EasyPrivacy filters.
          pos += 2;
        }
      }
      int inner = ParseAlternation();
      if (pos < pattern.size() && pattern[pos] == ')') ++pos;
      return inner;
    }
    if (c == '[') {
      bool negated = false;
      if (pos < pattern.size() && pattern[pos] == '^') {
        negated = true;
        ++pos;
      }
      std::string cls;
      if (pos < pattern.size() && pattern[pos] == ']') {
        cls.push_back(']');
        ++pos;
      }
      while (pos < pattern.size() && pattern[pos] != ']') {
        if (pattern[pos] == '\\' && pos + 1 < pattern.size()) {
          cls.push_back(pattern[pos]);
          cls.push_back(pattern[pos + 1]);
          pos += 2;
        } else {
          cls.push_back(pattern[pos++]);
        }
      }
      if (pos < pattern.size() && pattern[pos] == ']') ++pos;
      int idx = AddNode(TmbRegexNode::kClass);
      nodes[idx].negated = negated;
      nodes[idx].cls = std::move(cls);
      return idx;
    }
    if (c == '.') return AddNode(TmbRegexNode::kAny);
    if (c == '^') return AddNode(TmbRegexNode::kAnchorStart);
    if (c == '$') return AddNode(TmbRegexNode::kAnchorEnd);
    if (c == '\\') {
      if (pos >= pattern.size()) {
        int idx = AddNode(TmbRegexNode::kLiteral);
        nodes[idx].literal = '\\';
        return idx;
      }
      const char e = pattern[pos++];
      if (e == 'd') return AddNode(TmbRegexNode::kDigit);
      if (e == 'w') return AddNode(TmbRegexNode::kWord);
      if (e == 's') return AddNode(TmbRegexNode::kSpace);
      int idx = AddNode(TmbRegexNode::kLiteral);
      nodes[idx].literal = e;
      return idx;
    }
    int idx = AddNode(TmbRegexNode::kLiteral);
    nodes[idx].literal = c;
    return idx;
  }

  int ParseSequence() {
    std::vector<int> items;
    while (pos < pattern.size() && pattern[pos] != ')' && pattern[pos] != '|') {
      int atom = ParseAtom();
      if (atom < 0) break;
      if (pos < pattern.size()) {
        const char q = pattern[pos];
        if (q == '*' || q == '+' || q == '?') {
          ++pos;
          atom = MakeRepeat(atom, q == '+' ? 1 : 0, q == '?' ? 1 : -1);
        } else if (q == '{') {
          int low = 0, high = 0;
          if (ParseBraceQuantifier(&low, &high)) {
            atom = MakeRepeat(atom, low, high);
          }
        }
      }
      items.push_back(atom);
    }
    if (items.size() == 1) return items[0];
    int idx = AddNode(TmbRegexNode::kSequence);
    nodes[idx].children = std::move(items);
    return idx;
  }

  int ParseAlternation() {
    std::vector<int> branches;
    branches.push_back(ParseSequence());
    while (pos < pattern.size() && pattern[pos] == '|') {
      ++pos;
      branches.push_back(ParseSequence());
    }
    if (branches.size() == 1) return branches[0];
    int idx = AddNode(TmbRegexNode::kAlternation);
    nodes[idx].children = std::move(branches);
    return idx;
  }
};

struct TmbRegexMatcher {
  static constexpr size_t kMaxSteps = 300000;
  const std::vector<TmbRegexNode>& nodes;
  std::string_view text;
  bool match_case;
  size_t steps = 0;

  bool CharEqual(char a, char b) const {
    if (match_case) return a == b;
    return TmbLowerAscii(a) == TmbLowerAscii(b);
  }

  bool ClassMatches(const TmbRegexNode& node, char c) const {
    bool matched = false;
    const std::string& cls = node.cls;
    for (size_t i = 0; i < cls.size();) {
      if (cls[i] == '\\' && i + 1 < cls.size()) {
        const char e = cls[i + 1];
        const unsigned char u = static_cast<unsigned char>(c);
        if (e == 'd' && std::isdigit(u)) matched = true;
        else if (e == 'w' && (std::isalnum(u) || c == '_')) matched = true;
        else if (e == 's' && std::isspace(u)) matched = true;
        else if (CharEqual(e, c)) matched = true;
        i += 2;
        continue;
      }
      if (i + 2 < cls.size() && cls[i + 1] == '-') {
        char lo = cls[i];
        char hi = cls[i + 2];
        char value = c;
        if (!match_case) {
          lo = TmbLowerAscii(lo);
          hi = TmbLowerAscii(hi);
          value = TmbLowerAscii(value);
        }
        if (value >= lo && value <= hi) matched = true;
        i += 3;
        continue;
      }
      if (CharEqual(cls[i], c)) matched = true;
      ++i;
    }
    return node.negated ? !matched : matched;
  }

  void MatchNode(int idx, size_t pos, std::vector<size_t>& out) {
    if (++steps > kMaxSteps || idx < 0) return;
    const TmbRegexNode& node = nodes[static_cast<size_t>(idx)];
    switch (node.type) {
      case TmbRegexNode::kLiteral:
        if (pos < text.size() && CharEqual(node.literal, text[pos]))
          out.push_back(pos + 1);
        return;
      case TmbRegexNode::kAny:
        if (pos < text.size()) out.push_back(pos + 1);
        return;
      case TmbRegexNode::kClass:
        if (pos < text.size() && ClassMatches(node, text[pos]))
          out.push_back(pos + 1);
        return;
      case TmbRegexNode::kDigit:
        if (pos < text.size() &&
            std::isdigit(static_cast<unsigned char>(text[pos])))
          out.push_back(pos + 1);
        return;
      case TmbRegexNode::kWord:
        if (pos < text.size() &&
            (std::isalnum(static_cast<unsigned char>(text[pos])) ||
             text[pos] == '_'))
          out.push_back(pos + 1);
        return;
      case TmbRegexNode::kSpace:
        if (pos < text.size() &&
            std::isspace(static_cast<unsigned char>(text[pos])))
          out.push_back(pos + 1);
        return;
      case TmbRegexNode::kAnchorStart:
        if (pos == 0) out.push_back(pos);
        return;
      case TmbRegexNode::kAnchorEnd:
        if (pos == text.size()) out.push_back(pos);
        return;
      case TmbRegexNode::kSequence: {
        std::vector<size_t> current{pos};
        for (int child : node.children) {
          std::vector<size_t> next;
          for (size_t p : current) MatchNode(child, p, next);
          current = std::move(next);
          if (current.empty()) return;
        }
        out.insert(out.end(), current.begin(), current.end());
        return;
      }
      case TmbRegexNode::kAlternation:
        for (int child : node.children) MatchNode(child, pos, out);
        return;
      case TmbRegexNode::kRepeat: {
        const int child = node.children.empty() ? -1 : node.children[0];
        if (child < 0) return;
        std::vector<size_t> current{pos};
        for (int n = 0; n < node.min_rep; ++n) {
          std::vector<size_t> next;
          for (size_t p : current) MatchNode(child, p, next);
          current = std::move(next);
          if (current.empty()) return;
        }
        out.insert(out.end(), current.begin(), current.end());
        int extra_max = node.max_rep < 0 ? static_cast<int>(text.size()) + 1
                                         : node.max_rep - node.min_rep;
        for (int n = 0; n < extra_max; ++n) {
          std::vector<size_t> next;
          for (size_t p : current) {
            std::vector<size_t> one;
            MatchNode(child, p, one);
            for (size_t q : one) {
              if (q != p) next.push_back(q);
            }
          }
          if (next.empty()) break;
          std::sort(next.begin(), next.end());
          next.erase(std::unique(next.begin(), next.end()), next.end());
          out.insert(out.end(), next.begin(), next.end());
          current = std::move(next);
        }
        return;
      }
    }
  }
};

inline bool TmbRegexPatternMatches(std::string_view value,
                                   std::string_view regex,
                                   bool match_case) {
  std::string_view body = regex;
  if (body.size() > 1 && body.front() == '/' && body.back() == '/') {
    body.remove_prefix(1);
    body.remove_suffix(1);
  }
  if (body.empty()) return false;
  TmbRegexParser parser;
  parser.pattern = body;
  const int root = parser.ParseAlternation();
  if (root < 0) return false;
  TmbRegexMatcher matcher{parser.nodes, value, match_case};
  const bool anchored_start = !body.empty() && body.front() == '^';
  const size_t last_start = anchored_start ? 0 : value.size();
  const size_t max_start = value.empty() ? 0 : last_start;
  for (size_t start = 0; start <= max_start; ++start) {
    if (start > value.size()) break;
    std::vector<size_t> ends;
    matcher.MatchNode(root, start, ends);
    if (!ends.empty()) return true;
    if (matcher.steps > TmbRegexMatcher::kMaxSteps) break;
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

inline bool RuleMatchesHostPattern(const Rule& rule, const GURL& url,
                                   std::string_view request_path,
                                   std::string_view initiator,
                                   bool third_party, RequestType type) {
  if (!RuleBaseMatches(rule, initiator, third_party, type)) return false;
  const std::string_view request_host = url.host();
  if ((rule.flags & kRequireSubdomain) && request_host == rule.host)
    return false;
  size_t start = 0;
  while (start <= request_host.size()) {
    const std::string_view candidate = request_host.substr(start);
    if (TmbPatternMatchesFrom(candidate, rule.host, 0, false,
                              rule.flags & kMatchCase) &&
        PathMatches(request_path, rule.path_pattern, rule.flags & kMatchCase))
      return true;
    const size_t dot = request_host.find('.', start);
    if (dot == std::string_view::npos) break;
    start = dot + 1;
  }
  return false;
}

struct TmbMatchSummary {
  bool matched = false;
  bool important = false;
};

inline TmbMatchSummary CollectRuleMatches(
    std::span<const Rule> rules, const GURL& url, std::string_view initiator,
    bool third_party, RequestType type) {
  TmbMatchSummary summary;
  auto it = rules.begin();
  // Generic patterns have an empty host and sort first.
  for (; it != rules.end() && it->host.empty(); ++it) {
    if (RuleMatchesGeneric(*it, url, initiator, third_party, type)) {
      summary.matched = true;
      if (it->flags & kImportant) summary.important = true;
    }
  }
  const std::string request_path = url.PathForRequest();
  // Wildcard/prefix host patterns sort immediately after generic rules.
  auto normal_begin = it;
  for (; normal_begin != rules.end() &&
         (normal_begin->flags & kHostPattern); ++normal_begin) {
    if (RuleMatchesHostPattern(*normal_begin, url, request_path, initiator,
                               third_party, type)) {
      summary.matched = true;
      if (normal_begin->flags & kImportant) summary.important = true;
    }
  }
  std::string_view candidate_host = url.host();
  while (!candidate_host.empty()) {
    for (auto rule = std::lower_bound(
             normal_begin, rules.end(), candidate_host,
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
  bool tracking = false;
};

struct FilterData {
  std::deque<std::string> strings;
  std::vector<Rule> ads_block_rules;
  std::vector<Rule> ads_exception_rules;
  std::vector<Rule> tracking_block_rules;
  std::vector<Rule> tracking_exception_rules;
  std::vector<Rule> ads_csp_rules;
  std::vector<Rule> ads_csp_exceptions;
  std::vector<Rule> tracking_csp_rules;
  std::vector<Rule> tracking_csp_exceptions;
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
      type_mask, flags, std::string_view()};
  if (tracking_group) {
    (is_exception ? data->tracking_exception_rules
                  : data->tracking_block_rules).push_back(rule);
  } else {
    (is_exception ? data->ads_exception_rules : data->ads_block_rules)
        .push_back(rule);
  }
}

inline void TmbEmitCspRule(FilterData* data, bool tracking_group,
                           bool is_exception, std::string host,
                           std::string tail, std::string domains,
                           uint32_t type_mask, uint32_t flags,
                           std::string directive) {
  const Rule rule{
      TmbStore(data, std::move(host)),
      TmbStore(data, std::move(tail)),
      domains.empty() ? std::string_view() : TmbStore(data, std::move(domains)),
      type_mask, flags, TmbStore(data, std::move(directive))};
  if (tracking_group) {
    (is_exception ? data->tracking_csp_exceptions : data->tracking_csp_rules)
        .push_back(rule);
  } else {
    (is_exception ? data->ads_csp_exceptions : data->ads_csp_rules)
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
    if (!line.starts_with("||") &&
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
    bool is_regex = false;
    if (!line.empty() && line.front() == '/') {
      size_t close = std::string_view::npos;
      bool escaped = false;
      for (size_t i = 1; i < line.size(); ++i) {
        const char c = line[i];
        if (escaped) { escaped = false; continue; }
        if (c == '\\') { escaped = true; continue; }
        if (c == '/' && (i + 1 == line.size() || line[i + 1] == '$')) {
          close = i;
          break;
        }
      }
      if (close != std::string_view::npos) {
        if (close + 1 < line.size() && line[close + 1] == '$')
          options = std::string(line.substr(close + 2));
        pattern = line.substr(0, close + 1);
        is_regex = true;
      } else {
        const size_t dollar = line.find('$');
        if (dollar != std::string_view::npos) {
          options = std::string(line.substr(dollar + 1));
          pattern = line.substr(0, dollar);
        }
        is_regex = pattern.size() > 2 && pattern.front() == '/' &&
                   pattern.back() == '/';
      }
    } else {
      const size_t dollar = line.find('$');
      if (dollar != std::string_view::npos) {
        options = std::string(line.substr(dollar + 1));
        pattern = line.substr(0, dollar);
      }
    }
    const bool domain_mode = pattern.starts_with("||");
    bool require_subdomain = false;
    bool host_pattern = false;
    std::string host;
    std::string tail;
    if (domain_mode) {
      std::string_view raw = pattern.substr(2);
      if (raw.starts_with("*.")) {
        require_subdomain = true;
        raw.remove_prefix(2);
      }
      size_t split = 0;
      while (split < raw.size()) {
        const unsigned char c = static_cast<unsigned char>(raw[split]);
        if (!(std::isalnum(c) || raw[split] == '.' || raw[split] == '-' ||
              raw[split] == '*' || raw[split] == '_')) break;
        ++split;
      }
      host = TmbLowerString(raw.substr(0, split));
      tail.assign(raw.substr(split));
      if (!tail.empty() && tail[0] == ':') {
        if (newline == text.size()) break;
        continue;
      }
      if (!tail.empty() && tail[0] == '?') tail.insert(tail.begin(), '/');
      if (host.empty()) {
        if (newline == text.size()) break;
        continue;
      }
      if (!TmbValidHost(host)) {
        bool allowed = false;
        for (char c : host) {
          const unsigned char u = static_cast<unsigned char>(c);
          if (!(std::isalnum(u) || c == '.' || c == '*' || c == '-' ||
                c == '_')) {
            allowed = false;
            break;
          }
          if (std::isalnum(u) || c == '*') allowed = true;
        }
        if (!allowed) {
          if (newline == text.size()) break;
          continue;
        }
        host_pattern = true;
      }
    } else {
      std::string_view raw = pattern;
      if (raw.empty()) {
        raw = "*";
      } else if (raw.size() > 2 && raw.front() == '/' && raw.back() == '/') {
        is_regex = true;
      }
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
    bool has_csp = false;
    std::string csp_directive;
    std::string domains;

    if (!options.empty()) {
      size_t start = 0;
      while (start <= options.size()) {
        size_t comma = options.find(',', start);
        if (comma == std::string::npos) comma = options.size();
        const std::string_view raw_option_view =
            std::string_view(options).substr(start, comma - start);
        std::string option = TmbLowerString(raw_option_view);
        bool negated = false;
        if (!option.empty() && option[0] == '~') {
          negated = true;
          option.erase(0, 1);
        }
        const std::string_view raw_option =
            raw_option_view.size() == option.size()
                ? raw_option_view
                : raw_option_view.substr(raw_option_view.size() - option.size());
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
        } else if (option == "csp" || option.rfind("csp=", 0) == 0) {
          if (negated) {
            unsupported = true;
          } else {
            has_csp = true;
            if (option.rfind("csp=", 0) == 0 && raw_option.size() >= 4)
              csp_directive = std::string(raw_option.substr(4));
          }
        } else if (option == "badfilter" ||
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
        (important ? 32u : 0u) | (is_regex ? 64u : 0u) |
        (host_pattern ? 128u : 0u);
    if (has_csp) {
      TmbEmitCspRule(data, tracking_group, is_exception, std::move(host),
                     std::move(tail), std::move(domains), type_mask, flags,
                     std::move(csp_directive));
    } else {
      TmbEmitRule(data, tracking_group, is_exception, std::move(host),
                  std::move(tail), std::move(domains), type_mask, flags);
    }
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
  if (selector.empty()) return true;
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

inline std::string TmbTrimAscii(std::string_view value) {
  size_t begin = 0;
  size_t end = value.size();
  while (begin < end && (value[begin] == ' ' || value[begin] == '\t')) ++begin;
  while (end > begin && (value[end - 1] == ' ' || value[end - 1] == '\t')) --end;
  return std::string(value.substr(begin, end - begin));
}

inline std::string TmbNormalizeCosmeticHost(std::string_view host) {
  std::string result = TmbTrimAscii(host);
  result = TmbLowerString(result);
  if (!result.empty() && result.back() == '.') result.push_back('*');
  return result;
}

inline bool TmbCosmeticHostAllowed(std::string_view host) {
  if (host.empty()) return false;
  bool meaningful = false;
  for (char c : host) {
    const unsigned char u = static_cast<unsigned char>(c);
    if (!(std::isalnum(u) || c == '.' || c == '*' || c == '-' || c == '_'))
      return false;
    if (std::isalnum(u) || c == '*') meaningful = true;
  }
  return meaningful;
}

inline bool TmbBraceRemoveTrue(std::string_view declarations) {
  const std::string lower = TmbLowerString(declarations);
  size_t start = 0;
  while (start <= lower.size()) {
    size_t semi = lower.find(';', start);
    if (semi == std::string::npos) semi = lower.size();
    std::string_view item = std::string_view(lower).substr(start, semi - start);
    size_t ib = 0, ie = item.size();
    while (ib < ie && (item[ib] == ' ' || item[ib] == '\t')) ++ib;
    while (ie > ib && (item[ie - 1] == ' ' || item[ie - 1] == '\t')) --ie;
    item = item.substr(ib, ie - ib);
    if (item.rfind("remove", 0) == 0) {
      size_t i = 6;
      while (i < item.size() && (item[i] == ' ' || item[i] == '\t')) ++i;
      if (i < item.size() && item[i] == ':') {
        ++i;
        while (i < item.size() && (item[i] == ' ' || item[i] == '\t')) ++i;
        if (item.substr(i).rfind("true", 0) == 0) return true;
      }
    }
    if (semi == lower.size()) break;
    start = semi + 1;
  }
  return false;
}

inline void TmbParseCosmeticRules(FilterData* data, std::string_view text,
                                  bool tracking_group) {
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
    if (line.starts_with("@@")) {
      const std::string_view rest = line.substr(2);
      const size_t dollar = rest.find('$');
      const std::string_view pattern =
          dollar == std::string_view::npos ? rest : rest.substr(0, dollar);
      const std::string_view options =
          dollar == std::string_view::npos ? std::string_view()
                                           : rest.substr(dollar + 1);
      bool generic_hide = false;
      bool element_hide = false;
      std::string domain_scope;
      size_t os = 0;
      while (os <= options.size()) {
        size_t oc = options.find(',', os);
        if (oc == std::string_view::npos) oc = options.size();
        const std::string option =
            TmbLowerString(std::string_view(options).substr(os, oc - os));
        if (option == "generichide" || option == "ghide") {
          generic_hide = true;
        } else if (option == "elemhide" || option == "ehide") {
          element_hide = true;
        } else if (option.rfind("domain=", 0) == 0) {
          const std::string_view list = std::string_view(option).substr(7);
          size_t ds = 0;
          while (ds <= list.size()) {
            size_t de = list.find('|', ds);
            if (de == std::string_view::npos) de = list.size();
            std::string_view entry = list.substr(ds, de - ds);
            if (!entry.empty() && entry[0] != '~') {
              std::string host = TmbNormalizeCosmeticHost(entry);
              if (TmbCosmeticHostAllowed(host)) {
                if (!domain_scope.empty()) domain_scope.push_back(',');
                domain_scope.append(host);
              }
            }
            if (de == list.size()) break;
            ds = de + 1;
          }
        }
        if (oc == options.size()) break;
        os = oc + 1;
      }
      if (generic_hide || element_hide) {
        std::string scope;
        if (!pattern.empty() && !pattern.starts_with("://")) {
          if (pattern.starts_with("||")) {
            std::string_view host = pattern.substr(2);
            if (host.starts_with("*.")) host.remove_prefix(2);
            const size_t stop = host.find_first_of("/^?:");
            if (stop != std::string_view::npos) host = host.substr(0, stop);
            std::string normalized = TmbNormalizeCosmeticHost(host);
            if (TmbCosmeticHostAllowed(normalized)) scope = std::move(normalized);
          }
        } else if (pattern.starts_with("://")) {
          std::string_view host = pattern.substr(3);
          const size_t stop = host.find_first_of("/^?:");
          if (stop != std::string_view::npos) host = host.substr(0, stop);
          std::string normalized = TmbNormalizeCosmeticHost(host);
          if (TmbCosmeticHostAllowed(normalized)) scope = std::move(normalized);
        } else {
          scope = std::move(domain_scope);
        }
        if (!scope.empty()) {
          data->cosmetic_rules.push_back(
              {TmbStore(data, std::move(scope)), std::string_view(),
               generic_hide ? 2 : 3, tracking_group});
        }
      }
      if (newline == text.size()) break;
      continue;
    }
    if (line.starts_with("||")) {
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
    if (!TmbCosmeticScopeAllowed(scope)) {
      if (newline == text.size()) break;
      continue;
    }
    std::string clean(selector);
    bool scriptlet = false;
    bool html_filter = false;
    if (clean.rfind("+js(", 0) == 0) {
      scriptlet = true;
      kind = (kind == 1 ? 11 : 10);
    } else if (!clean.empty() && clean[0] == '^') {
      clean.erase(0, 1);
      html_filter = true;
      kind = (kind == 1 ? 9 : 8);
      if (clean.empty()) {
        if (newline == text.size()) break;
        continue;
      }
    }
    if (!scriptlet && !html_filter &&
        (clean.find('{') != std::string::npos ||
         clean.find('}') != std::string::npos)) {
      size_t end = clean.size();
      while (end > 0 && (clean[end - 1] == ' ' || clean[end - 1] == '\t')) --end;
      bool parsed = false;
      if (end > 0 && clean[end - 1] == '}') {
        const size_t open = clean.rfind('{', end - 1);
        if (open != std::string::npos) {
          bool inner_ok = true;
          for (size_t i = open + 1; i + 1 < end; ++i) {
            if (clean[i] == '{' || clean[i] == '}') { inner_ok = false; break; }
          }
          if (inner_ok) {
            const std::string base = TmbTrimAscii(
                std::string_view(clean).substr(0, open));
            const std::string decl = TmbTrimAscii(
                std::string_view(clean).substr(open + 1, end - open - 2));
            if (!base.empty() && !decl.empty()) {
              if (TmbBraceRemoveTrue(decl)) {
                clean = base;
              } else {
                clean = base + ":style(" + decl + ")";
              }
              parsed = true;
            }
          }
        }
      }
      if (!parsed) {
        if (newline == text.size()) break;
        continue;
      }
    }
    if (!scriptlet && !html_filter && TmbCosmeticSelectorInvalid(clean)) {
      if (newline == text.size()) break;
      continue;
    }
    if (kind == 0 || kind == 1) {
      if (clean.find(":style(") != std::string_view::npos) kind = (kind == 1 ? 5 : 6);
      else if (TmbCosmeticSelectorProcedural(clean))
        kind = (kind == 1 ? 5 : 4);
    }
    for (char& c : clean) {
      if (c == '\t') c = ' ';
    }
    const std::string lower_scope = TmbLowerString(scope);
    const std::string_view stored_scope = TmbStore(data, lower_scope);
    const std::string_view stored_selector =
        TmbStore(data, std::move(clean));
    data->cosmetic_rules.push_back(
        {stored_scope, stored_selector, kind, tracking_group});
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
                                    std::string_view host,
                                    bool block_ads = true,
                                    bool block_tracking = true) {
  bool generic_disabled = false;
  std::set<std::string_view> hidden;
  std::set<std::string_view> exceptions;
  for (const auto& rule : data.cosmetic_rules) {
    if (rule.tracking ? !block_tracking : !block_ads) continue;
    if (!TmbRuntimeScopeApplies(host, rule.scope)) continue;
    if (rule.kind == 3) return {};
    if (rule.kind == 2) generic_disabled = true;
    if (rule.kind == 1 || rule.kind == 5 || rule.kind == 9 || rule.kind == 11)
      exceptions.insert(rule.selector);
  }
  for (const auto& rule : data.cosmetic_rules) {
    if (rule.tracking ? !block_tracking : !block_ads) continue;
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
                                        std::string_view host,
                                        bool block_ads = true,
                                        bool block_tracking = true) {
  bool generic_disabled = false;
  bool hide_all = false;
  std::set<std::string_view> exceptions;
  for (const auto& rule : data.cosmetic_rules) {
    if (rule.tracking ? !block_tracking : !block_ads) continue;
    if (!TmbRuntimeScopeApplies(host, rule.scope)) continue;
    if (rule.kind == 3) { hide_all = true; break; }
    if (rule.kind == 2) generic_disabled = true;
    if (rule.kind == 1 || rule.kind == 5 || rule.kind == 9 || rule.kind == 11)
      exceptions.insert(rule.selector);
  }
  if (hide_all) return {};
  std::string json = "[";
  bool first = true;
  for (const auto& rule : data.cosmetic_rules) {
    if (rule.tracking ? !block_tracking : !block_ads) continue;
    if (rule.kind != 4 && rule.kind != 6 && rule.kind != 8 &&
        rule.kind != 10) continue;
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
  TmbParseCosmeticRules(data.get(), ads_list, false);
  TmbParseCosmeticRules(data.get(), tracking_list, true);
  if (data->ads_block_rules.empty() || data->tracking_block_rules.empty())
    return nullptr;
  const auto rule_rank = [](const Rule& rule) {
    if (rule.host.empty()) return 0;
    return (rule.flags & kHostPattern) ? 1 : 2;
  };
  const auto by_host = [&rule_rank](const Rule& a, const Rule& b) {
    const int ra = rule_rank(a);
    const int rb = rule_rank(b);
    if (ra != rb) return ra < rb;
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

inline bool TmbCspRuleMatches(const Rule& rule, const GURL& url,
                              std::string_view page_host) {
  const std::string_view host =
      page_host.empty() ? std::string_view(url.host()) : page_host;
  if (!DomainScopeMatches(host, rule.domains)) return false;
  if (rule.host.empty()) {
    if (rule.path_pattern.empty()) return false;
    const std::string& spec = url.spec();
    if (rule.flags & kRegexPattern)
      return TmbRegexPatternMatches(spec, rule.path_pattern,
                                    rule.flags & kMatchCase);
    return TmbPatternMatches(spec, rule.path_pattern, rule.flags & kMatchCase);
  }
  const std::string request_path = url.PathForRequest();
  if (rule.flags & kHostPattern) {
    const std::string_view request_host = url.host();
    size_t start = 0;
    while (start <= request_host.size()) {
      const std::string_view candidate = request_host.substr(start);
      if (TmbPatternMatchesFrom(candidate, rule.host, 0, false,
                                rule.flags & kMatchCase) &&
          PathMatches(request_path, rule.path_pattern,
                      rule.flags & kMatchCase))
        return true;
      const size_t dot = request_host.find('.', start);
      if (dot == std::string_view::npos) break;
      start = dot + 1;
    }
    return false;
  }
  if (!DomainMatches(host, rule.host) &&
      !DomainMatches(std::string_view(url.host()), rule.host))
    return false;
  return PathMatches(request_path, rule.path_pattern, rule.flags & kMatchCase);
}

inline std::string BuildCspFromRules(std::span<const Rule> block_rules,
                                     std::span<const Rule> exception_rules,
                                     const GURL& url,
                                     std::string_view page_host) {
  for (const Rule& rule : exception_rules) {
    if (TmbCspRuleMatches(rule, url, page_host)) return {};
  }
  std::string result;
  for (const Rule& rule : block_rules) {
    if (rule.directive.empty()) continue;
    if (!TmbCspRuleMatches(rule, url, page_host)) continue;
    if (!result.empty()) result.push_back('\n');
    result.append(rule.directive);
  }
  return result;
}

inline std::string BuildCSP(const GURL& url, const FilterData* runtime,
                            bool block_ads = true,
                            bool block_tracking = true) {
  const std::string_view page_host = url.host();
  std::string ads;
  std::string tracking;
  if (runtime) {
    if (block_ads)
      ads = BuildCspFromRules(runtime->ads_csp_rules,
                              runtime->ads_csp_exceptions, url, page_host);
    if (block_tracking)
      tracking = BuildCspFromRules(runtime->tracking_csp_rules,
                                   runtime->tracking_csp_exceptions, url,
                                   page_host);
  } else {
    if (block_ads)
      ads = BuildCspFromRules(kAdsCspBlockRules, kAdsCspExceptionsRules, url,
                              page_host);
    if (block_tracking)
      tracking = BuildCspFromRules(kTrackingCspBlockRules,
                                   kTrackingCspExceptionsRules, url, page_host);
  }
  if (!ads.empty() && !tracking.empty()) ads.push_back('\n');
  ads.append(tracking);
  return ads;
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
