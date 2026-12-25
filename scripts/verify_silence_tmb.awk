BEGIN { count = split(forbidden, terms, /\|/) }
{
  line = $0; trimmed = line; sub(/^[[:space:]]+/, "", trimmed)
  if (trimmed ~ /^(\/\/|\*|\/\*|#)/) next
  # Traffic-annotation metadata names the historical service; it is not a URL
  # that the browser connects to. Actual endpoint constants are checked below.
  if (trimmed ~ /^(api_service_name|legacy_api_url):/) next
  for (i = 1; i <= count; i++) {
    at = index(line, terms[i]); if (!at) continue
    before = substr(line, 1, at - 1)
    if (substr(before, length(before) - 3) == "\"\"") continue
    printf "%s:%d: endpoint remains: %s\n", FILENAME, FNR, terms[i] > "/dev/stderr"
    failed = 1
  }
}
END { if (failed) exit 1 }
