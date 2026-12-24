#ifndef TMA_BROWSER_TMA_TITLE_PARSER_H_
#define TMA_BROWSER_TMA_TITLE_PARSER_H_

#include <limits>
#include <initializer_list>
#include <string_view>

namespace tma {
// Parse signed decimal digits without pointer arithmetic or C formatted I/O.
inline bool ParseTitleInteger(std::string_view token, int* value) {
  if (!value || token.empty()) return false;
  const bool negative = token.front() == '-';
  if (negative) token.remove_prefix(1);
  if (token.empty()) return false;
  const unsigned max = static_cast<unsigned>(std::numeric_limits<int>::max());
  const unsigned limit = max + (negative ? 1u : 0u);
  unsigned parsed = 0;
  for (char ch : token) {
    if (ch < '0' || ch > '9') return false;
    const unsigned digit = static_cast<unsigned>(ch - '0');
    if (parsed > (limit - digit) / 10u) return false;
    parsed = parsed * 10u + digit;
  }
  *value = negative && parsed == max + 1u ? std::numeric_limits<int>::min()
           : negative ? -static_cast<int>(parsed) : static_cast<int>(parsed);
  return true;
}
// Exact, bounded decimal parsing for the local UI geometry channel. No C
// formatted input, ignored suffixes, missing fields or integer overflow.
inline bool ParseTmsTitle(std::string_view text, std::string_view prefix,
                          std::initializer_list<int*> fields) {
  if (text.substr(0, prefix.size()) != prefix) return false;
  text.remove_prefix(prefix.size());
  size_t remaining = fields.size();
  for (int* value : fields) {
    if (!value || text.empty()) return false;
    const size_t comma = text.find(',');
    const auto token = text.substr(0, comma);
    if (!ParseTitleInteger(token, value)) return false;
    --remaining;
    if (!remaining) return comma == std::string_view::npos;
    if (comma == std::string_view::npos) return false;
    text.remove_prefix(comma + 1);
  }
  return text.empty();
}
}  // namespace tma
#endif
