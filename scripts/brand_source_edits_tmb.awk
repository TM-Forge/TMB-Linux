function shell_quote(s) { gsub(/'/, "'\\''", s); return "'" s "'" }
function replace_once(old, new, marker,    at, rest) {
  if (marker != "" && index(text, marker)) return 0
  at = index(text, old)
  if (!at || index(substr(text, at + length(old)), old)) { print "brand: " path ": anchor count is not one" > "/dev/stderr"; failed = 1; return 0 }
  text = substr(text, 1, at - 1) new substr(text, at + length(old))
  changed++
  return 1
}
function read_text(    line, rc, value) {
  value = ""
  while ((rc = (getline line < path)) > 0) value = value line "\n"
  close(path)
  if (rc < 0) { print "brand: cannot read " path > "/dev/stderr"; exit 2 }
  return value
}
function apply_pin_service(    head, at, close_at, old, new, guard, replacement) {
  head = "bool TemplateURLService::CanMakeDefault(const TemplateURL* url) const {\n"
  at = index(text, head)
  if (!at) { print "brand: CanMakeDefault not found in " path > "/dev/stderr"; failed = 1; return }
  close_at = index(substr(text, at + length(head)), "\n}")
  if (!close_at) { print "brand: CanMakeDefault closing brace not found in " path > "/dev/stderr"; failed = 1; return }
  close_at += at + length(head) - 1
  old = substr(text, at, close_at + 2 - at)
  new = head "  // TMB pins the default search provider; no engine may be promoted.\n  return false;\n}"
  if (index(old, "TMB pins the default search provider") == 0) { text = substr(text, 1, at - 1) new substr(text, close_at + 2); changed++ }
  guard = "  DCHECK(!url || !IsCreatedByExtension(*url));\n  if (url) {\n    url->set_is_active(TemplateURLData::ActiveStatus::kTrue);\n  }"
  replacement = "  DCHECK(!url || !IsCreatedByExtension(*url));\n  // TMB pins the default search provider to Bing. Every path that can change\n  // it funnels through this function, so drop the request before any state is\n  // written.\n  if (url) {\n    return;\n  }"
  replace_once(guard, replacement, "TMB pins the default search provider to Bing")
}
function apply_pin_editor(    old, new) {
  old = "  return (url->type() == TemplateURL::NORMAL) &&\n         (url != template_url_service_->GetDefaultSearchProvider() ||\n          !template_url_service_->is_default_search_managed()) &&\n         (!url->CreatedByNonDefaultSearchProviderPolicy() ||\n          (url->CanPolicyBeOverridden() && !url->featured_by_policy()));"
  new = "  return (url->type() == TemplateURL::NORMAL) &&\n         // TMB pins the default search provider, so it is not editable.\n         (url != template_url_service_->GetDefaultSearchProvider()) &&\n         (!url->CreatedByNonDefaultSearchProviderPolicy() ||\n          (url->CanPolicyBeOverridden() && !url->featured_by_policy()));"
  replace_once(old, new, "TMB pins the default search provider, so it is not editable.")
}
function apply_proxy_prefs(    old, new) {
  old = "void ChromeCommandLinePrefStore::ApplyProxyMode() {\n  if (command_line()->HasSwitch(switches::kNoProxyServer)) {\n    SetValue(proxy_config::prefs::kProxy,\n             base::Value(ProxyConfigDictionary::CreateDirect()),\n             WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n  } else if (command_line()->HasSwitch(switches::kProxyPacUrl)) {\n    std::string pac_script_url =\n        command_line()->GetSwitchValueASCII(switches::kProxyPacUrl);\n    SetValue(proxy_config::prefs::kProxy,\n             base::Value(\n                 ProxyConfigDictionary::CreatePacScript(pac_script_url, false)),\n             WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n  } else if (command_line()->HasSwitch(switches::kProxyAutoDetect)) {\n    SetValue(proxy_config::prefs::kProxy,\n             base::Value(ProxyConfigDictionary::CreateAutoDetect()),\n             WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n  } else if (command_line()->HasSwitch(switches::kProxyServer)) {\n    std::string proxy_server =\n        command_line()->GetSwitchValueASCII(switches::kProxyServer);\n    std::string bypass_list =\n        command_line()->GetSwitchValueASCII(switches::kProxyBypassList);\n    SetValue(proxy_config::prefs::kProxy,\n             base::Value(ProxyConfigDictionary::CreateFixedServers(\n                 proxy_server, bypass_list)),\n             WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n  }\n}"
  new = "void ChromeCommandLinePrefStore::ApplyProxyMode() {\n  // TMB has no proxy. The command-line switches are parsed but do not alter\n  // the proxy preference; it is DIRECT unconditionally.\n  SetValue(proxy_config::prefs::kProxy,\n           base::Value(ProxyConfigDictionary::CreateDirect()),\n           WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n}"
  replace_once(old, new, "TMB has no proxy.")
}
function apply_proxy_config(    old, new) {
  old = "#if BUILDFLAG(IS_WIN) || BUILDFLAG(IS_APPLE) || BUILDFLAG(IS_LINUX)\nconstexpr net::NetworkTrafficAnnotationTag kSystemProxyConfigTrafficAnnotation ="
  new = "// TMB has no system proxy on any platform, so the annotation for\n// establishing a connection through one is not defined for Linux either.\n#if BUILDFLAG(IS_WIN) || BUILDFLAG(IS_APPLE)\nconstexpr net::NetworkTrafficAnnotationTag kSystemProxyConfigTrafficAnnotation ="
  replace_once(old, new, "TMB has no system proxy on any platform")
  old = "#elif BUILDFLAG(IS_LINUX)\n  std::unique_ptr<ProxyConfigServiceLinux> linux_config_service(\n      std::make_unique<ProxyConfigServiceLinux>());\n\n  // Assume we got called on the thread that runs the default glib\n  // main loop, so the current thread is where we should be running\n  // gsettings calls from.\n  scoped_refptr<base::SingleThreadTaskRunner> glib_thread_task_runner =\n      base::SingleThreadTaskRunner::GetCurrentDefault();\n\n  // Synchronously fetch the current proxy config (since we are running on\n  // glib_default_loop). Additionally register for notifications (delivered in\n  // either |glib_default_loop| or an internal sequenced task runner) to\n  // keep us updated when the proxy config changes.\n  linux_config_service->SetupAndFetchInitialConfig(\n      glib_thread_task_runner, std::move(main_task_runner),\n      kSystemProxyConfigTrafficAnnotation);\n\n  return std::move(linux_config_service);"
  new = "#elif BUILDFLAG(IS_LINUX)\n  // TMB reads no system proxy; Linux gets the same direct configuration\n  // returned by the Fuchsia branch below.\n  return std::make_unique<ProxyConfigServiceDirect>();"
  replace_once(old, new, "TMB reads no system proxy")
}
function apply_proxy_page(    old, new) {
  old = "  <div id=\"proxy\" class=\"cr-row\" @click=\"${this.onProxyClick_}\"\n      ?actionable=\"${this.isProxyDefault_}\">"
  new = "  <!-- TMB has no proxy. The row is hidden rather than removed so the\n       surrounding Polymer template keeps its shape. -->\n  <div id=\"proxy\" class=\"cr-row\" ?hidden=\"true\" @click=\"${this.onProxyClick_}\"\n      ?actionable=\"${this.isProxyDefault_}\">"
  replace_once(old, new, "TMB has no proxy. The row is hidden")
  old = "  <div id=\"proxyMultipleSources\"\n      ?hidden=\"${!this.isProxyEnforcedByMultipleSources_}\">"
  new = "  <div id=\"proxyMultipleSources\" ?hidden=\"true\">"
  replace_once(old, new, "<div id=\"proxyMultipleSources\" ?hidden=\"true\">")
}
END {
  if (system("test -f " shell_quote(path))) { print "brand: no such file " path > "/dev/stderr"; exit 2 }
  text = read_text()
  if (mode == "pin_service") apply_pin_service()
  else if (mode == "pin_editor") apply_pin_editor()
  else if (mode == "proxy_prefs") apply_proxy_prefs()
  else if (mode == "proxy_config") apply_proxy_config()
  else if (mode == "proxy_page") apply_proxy_page()
  else { print "brand: unknown edit mode " mode > "/dev/stderr"; exit 2 }
  if (failed) exit 1
  if (changed) {
    tmp = path ".tmb-sed-tmp"; printf "%s", text > tmp; close(tmp)
    if (system("mv -f " shell_quote(tmp) " " shell_quote(path))) { print "brand: cannot replace " path > "/dev/stderr"; exit 1 }
    print "brand: applied " mode " edits to " path
  } else print "brand: " path " already updated"
}
