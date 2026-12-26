// TMB procedural cosmetic filter engine (EasyList #?#, :has-text, :style, ...)
(function () {
  'use strict';
  if (window.__tmbCosmeticApply) return;
  let started = false;

  function textOf(el) {
    return el && typeof el.textContent === 'string' ? el.textContent : '';
  }

  function matchesText(el, arg) {
    const raw = String(arg || '').trim();
    if (raw.length >= 2 && raw[0] === '/') {
      const match = raw.match(/^\/([\s\S]*)\/([a-z]*)$/i);
      if (match) {
        try { return new RegExp(match[1], match[2]).test(textOf(el)); } catch (e) {}
      }
    }
    return textOf(el).toLowerCase().includes(raw.toLowerCase());
  }

  function findMatchingParen(text, open) {
    let depth = 0;
    let quote = null;
    let bracket = 0;
    for (let i = open; i < text.length; i++) {
      const c = text[i];
      if (quote) {
        if (c === '\\') { i++; continue; }
        if (c === quote) quote = null;
        continue;
      }
      if (c === '"' || c === "'") { quote = c; continue; }
      if (c === '[') { bracket++; continue; }
      if (c === ']') { if (bracket) bracket--; continue; }
      if (bracket > 0) continue;
      if (c === '(') { depth++; continue; }
      if (c === ')') {
        depth--;
        if (depth === 0) return i;
      }
    }
    return -1;
  }

  function findTopLevelPseudo(selector, names) {
    let quote = null;
    let bracket = 0;
    let depth = 0;
    for (let i = 0; i < selector.length; i++) {
      const c = selector[i];
      if (quote) {
        if (c === '\\') { i++; continue; }
        if (c === quote) quote = null;
        continue;
      }
      if (c === '"' || c === "'") { quote = c; continue; }
      if (c === '[') { bracket++; continue; }
      if (c === ']') { if (bracket) bracket--; continue; }
      if (bracket > 0) continue;
      if (c === '(') { depth++; continue; }
      if (c === ')') { if (depth) depth--; continue; }
      if (depth > 0 || c !== ':') continue;
      for (let n = 0; n < names.length; n++) {
        const token = ':' + names[n] + '(';
        if (selector.startsWith(token, i)) {
          const open = i + token.length - 1;
          const close = findMatchingParen(selector, open);
          if (close > open) {
            return {
              name: names[n], start: i, open, close,
              arg: selector.slice(open + 1, close),
            };
          }
        }
      }
    }
    return null;
  }

  function findAll(selector, root) {
    try {
      return Array.prototype.slice.call((root || document).querySelectorAll(selector));
    } catch (e) {
      return [];
    }
  }

  function elementMatches(el, selector) {
    try { return el.matches(selector); } catch (e) { return false; }
  }

  function findProceduralHas(selector) {
    let quote = null;
    let bracket = 0;
    let depth = 0;
    for (let i = 0; i < selector.length; i++) {
      const c = selector[i];
      if (quote) {
        if (c === '\\') { i++; continue; }
        if (c === quote) quote = null;
        continue;
      }
      if (c === '"' || c === "'") { quote = c; continue; }
      if (c === '[') { bracket++; continue; }
      if (c === ']') { if (bracket) bracket--; continue; }
      if (bracket > 0) continue;
      if (c === '(') { depth++; continue; }
      if (c === ')') { if (depth) depth--; continue; }
      if (depth > 0 || c !== ':') continue;
      if (selector.startsWith(':has(', i)) {
        const open = i + 4;
        const close = findMatchingParen(selector, open);
        if (close > open) {
          const inner = selector.slice(open + 1, close);
          const innerProcedural = findTopLevelPseudo(inner, PROCEDURAL_NAMES) ||
              findProceduralHas(inner);
          if (innerProcedural) {
            return { start: i, open, close, inner };
          }
        }
      }
    }
    return null;
  }

  const TEXT_NAMES = ['has-text', 'contains', '-abp-contains'];
  const PROCEDURAL_NAMES = ['has-text', 'contains', '-abp-contains', 'xpath',
      '-abp-properties', 'style', 'upward', 'remove'];

  function stripProcedural(selector) {
    let out = selector;
    for (let guard = 0; guard < 8; guard++) {
      const p = findTopLevelPseudo(out, PROCEDURAL_NAMES);
      if (p) {
        out = out.slice(0, p.start) + out.slice(p.close + 1);
        continue;
      }
      const h = findProceduralHas(out);
      if (h) {
        const innerCss = stripProcedural(h.inner).trim() || '*';
        out = out.slice(0, h.start) + ':has(' + innerCss + ')' + out.slice(h.close + 1);
        continue;
      }
      break;
    }
    out = out.trim();
    return out || '*';
  }

  function innerConditionMatches(candidate, inner) {
    const innerCssRaw = stripProcedural(inner).trim();
    let innerCss = innerCssRaw || '*';
    const textPseudo = findTopLevelPseudo(inner, TEXT_NAMES);
    if (textPseudo) {
      const base = stripProcedural(inner.slice(0, textPseudo.start)).trim();
      let suffix = '';
      const scope = base || '*';
      const candidates = findAll(':scope ' + scope, candidate);
      for (const el of candidates) {
        if (matchesText(el, textPseudo.arg)) return true;
      }
      // Handle nested classes/selectors kept after the text pseudo.
      const rest = inner.slice(textPseudo.close + 1).trim();
      if (rest) {
        for (const el of candidates) {
          if (matchesText(el, textPseudo.arg) &&
              findAll(':scope ' + rest, el).length > 0) return true;
        }
      }
      return false;
    }
    if (innerCss.startsWith('>')) innerCss = ':scope ' + innerCss;
    else innerCss = ':scope ' + innerCss;
    let matched = findAll(innerCss, candidate);
    if (matched.length === 0 && !innerCssRaw.startsWith('>')) {
      matched = findAll(innerCssRaw, candidate);
    }
    if (matched.length === 0) return false;
    // Check any nested procedural condition inside the matched descendant.
    return true;
  }

  function styleMatches(el, pattern) {
    const raw = String(pattern || '').trim();
    if (!raw) return false;
    const inline = (el.getAttribute('style') || '').replace(/\s+/g, ' ').toLowerCase();
    let computed = '';
    try {
      const cs = getComputedStyle(el);
      computed = ['background-image', 'content', 'float', 'width', 'height',
          'margin-top', 'opacity', 'visibility', 'display']
        .map(p => p + ': ' + cs.getPropertyValue(p)).join('; ').replace(/\s+/g, ' ').toLowerCase();
    } catch (e) {}
    const haystack = inline + '; ' + computed;
    if (raw.includes('*')) {
      const parts = raw.toLowerCase().split('*');
      let pos = 0;
      for (const part of parts) {
        if (!part) continue;
        const index = haystack.indexOf(part, pos);
        if (index < 0) return false;
        pos = index + part.length;
      }
      return true;
    }
    const parts = raw.toLowerCase().split(';').map(p => p.trim()).filter(Boolean);
    for (const part of parts) {
      if (!haystack.includes(part)) {
        const pieces = part.split(':');
        if (pieces.length === 2) {
          const prop = pieces[0].trim();
          const val = pieces[1].trim();
          let actual = '';
          try { actual = getComputedStyle(el).getPropertyValue(prop).replace(/\s+/g, ' ').toLowerCase(); } catch (e) {}
          if (!actual.includes(val)) return false;
        } else {
          return false;
        }
      }
    }
    return parts.length > 0;
  }

  function applyStyle(el, cssText) {
    const declarations = String(cssText || '').split(';');
    for (const decl of declarations) {
      const index = decl.indexOf(':');
      if (index < 0) continue;
      const prop = decl.slice(0, index).trim();
      let value = decl.slice(index + 1).trim();
      let priority = '';
      if (/!important\s*$/i.test(value)) {
        priority = 'important';
        value = value.replace(/\s*!important\s*$/i, '').trim();
      }
      if (prop) {
        try { el.style.setProperty(prop, value, priority); } catch (e) {}
      }
    }
  }

  function select(selector, root) {
    selector = String(selector || '').trim();
    if (!selector) return [];

    // Text-based pseudo classes at the end of a compound/nested selector.
    const textPseudo = findTopLevelPseudo(selector, TEXT_NAMES);
    if (textPseudo) {
      const before = selector.slice(0, textPseudo.start).trim();
      const after = selector.slice(textPseudo.close + 1).trim();
      const bases = before ? findAll(before, root) : findAll('*', root);
      const filtered = bases.filter(el => matchesText(el, textPseudo.arg));
      if (!after) return filtered;
      const combinator = after.match(/^([>+~])\s*(.+)$/);
      if (!combinator) return filtered;
      const out = [];
      const comb = combinator[1];
      const suffix = combinator[2];
      for (const el of filtered) {
        if (comb === '+') {
          const sibling = el.nextElementSibling;
          if (sibling && elementMatches(sibling, suffix)) out.push(sibling);
        } else if (comb === '~') {
          let sibling = el.nextElementSibling;
          while (sibling) {
            if (elementMatches(sibling, suffix)) out.push(sibling);
            sibling = sibling.nextElementSibling;
          }
        } else if (comb === '>') {
          for (const child of Array.prototype.slice.call(el.children)) {
            if (elementMatches(child, suffix)) out.push(child);
          }
        }
      }
      return out;
    }

    const propPseudo = findTopLevelPseudo(selector, ['-abp-properties']);
    if (propPseudo) {
      const before = selector.slice(0, propPseudo.start).trim();
      const bases = before ? findAll(before, root) : findAll('*', root);
      return bases.filter(el => styleMatches(el, propPseudo.arg));
    }

    const xpathPseudo = findTopLevelPseudo(selector, ['xpath']);
    if (xpathPseudo) {
      try {
        const result = document.evaluate(xpathPseudo.arg, document, null,
            XPathResult.ORDERED_NODE_SNAPSHOT_TYPE, null);
        const out = [];
        for (let i = 0; i < result.snapshotLength; i++) {
          const node = result.snapshotItem(i);
          if (node && node.nodeType === 1) out.push(node);
        }
        return out;
      } catch (e) { return []; }
    }

    const hasPseudo = findProceduralHas(selector);
    if (hasPseudo) {
      const innerCss = stripProcedural(hasPseudo.inner).trim() || '*';
      const candidatesCss = selector.slice(0, hasPseudo.start) +
          ':has(' + innerCss + ')' + selector.slice(hasPseudo.close + 1);
      let candidates = findAll(candidatesCss, root);
      if (candidates.length === 0) {
        // Fallback for combinators inside :has() that querySelectorAll rejects.
        const outerBase = selector.slice(0, hasPseudo.start).trim() || '*';
        candidates = findAll(outerBase, root);
      }
      return candidates.filter(el => innerConditionMatches(el, hasPseudo.inner));
    }

    return findAll(selector, root);
  }


  const domTasks = [];
  let scriptletsStarted = false;

  function trimArg(value) {
    return String(value == null ? '' : value).trim();
  }

  function splitScriptletArgs(text) {
    const args = [];
    let current = '';
    for (let i = 0; i < text.length; i++) {
      const c = text[i];
      if (c === '\\' && i + 1 < text.length && text[i + 1] === ',') {
        current += ',';
        i++;
        continue;
      }
      if (c === ',') {
        args.push(current);
        current = '';
        continue;
      }
      current += c;
    }
    args.push(current);
    return args.map(trimArg);
  }

  function stripArgQuotes(value) {
    if (value.length >= 2 &&
        ((value[0] === "'" && value[value.length - 1] === "'") ||
         (value[0] === '"' && value[value.length - 1] === '"'))) {
      return value.slice(1, -1);
    }
    return value;
  }

  function makeMatcher(value) {
    const raw = stripArgQuotes(trimArg(value));
    if (raw.length >= 2 && raw[0] === '/') {
      const last = raw.lastIndexOf('/');
      if (last > 0) {
        const body = raw.slice(1, last);
        const flags = raw.slice(last + 1);
        try {
          const re = new RegExp(body, flags);
          return { test: (text) => { try { return re.test(String(text)); } catch (e) { return false; } } };
        } catch (e) {}
      }
    }
    const literal = raw.replace(/\\([,)])/g, '$1');
    return { test: (text) => String(text).includes(literal) };
  }

  function resolveChain(chain) {
    const parts = String(chain || '').split('.').filter(Boolean);
    if (!parts.length) return null;
    let parent = window;
    for (let i = 0; i < parts.length - 1; i++) {
      const key = parts[i];
      let next = null;
      try { next = parent[key]; } catch (e) {}
      if (next == null) {
        try { parent[key] = {}; next = parent[key]; } catch (e) { return null; }
      }
      parent = next;
    }
    return { target: parent, prop: parts[parts.length - 1] };
  }

  function scriptletValue(token) {
    const value = trimArg(token);
    if (value === 'noopFunc') return function () {};
    if (value === 'emptyObj' || value === '{}') return {};
    if (value === 'undefined') return undefined;
    if (value === 'null') return null;
    if (value === 'true') return true;
    if (value === 'false') return false;
    if ((value.startsWith("'") && value.endsWith("'")) ||
        (value.startsWith('"') && value.endsWith('"'))) {
      return value.slice(1, -1);
    }
    return value;
  }

  function defineValue(target, prop, value) {
    try {
      Object.defineProperty(target, prop, {
        configurable: true, enumerable: true,
        get: () => value, set: () => {},
      });
    } catch (e) {
      try { target[prop] = value; } catch (e2) {}
    }
  }

  function scriptletSet(chain, token) {
    const loc = resolveChain(chain);
    if (!loc) return;
    defineValue(loc.target, loc.prop, scriptletValue(token));
  }

  function scriptletSetLocalStorage(key, token) {
    try {
      const value = stripArgQuotes(token);
      if (value === '$remove$') window.localStorage.removeItem(key);
      else window.localStorage.setItem(key, value);
    } catch (e) {}
  }

  function scriptletSetCookie(args, forceReload) {
    const name = args[0];
    if (!name) return;
    const value = args.length > 1 ? args[1] : '';
    const path = args.length > 2 && args[2] ? args[2] : '/';
    try {
      document.cookie = name + '=' + value + '; path=' + path + '; SameSite=Lax';
    } catch (e) {}
    const shouldReload = forceReload || args.includes('reload');
    if (shouldReload) {
      try {
        const marker = '__tmb_cookie_reload_' + name;
        if (!window.sessionStorage.getItem(marker)) {
          window.sessionStorage.setItem(marker, '1');
          window.location.reload();
        }
      } catch (e) {}
    }
  }

  function scriptletCookieRemover(patternArg) {
    const match = makeMatcher(patternArg);
    try {
      const cookies = document.cookie ? document.cookie.split(';') : [];
      for (const item of cookies) {
        const name = item.split('=')[0].trim();
        if (name && match.test(name)) {
          document.cookie = name + '=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/';
        }
      }
    } catch (e) {}
  }

  function scriptletAbortCurrent(chain, needleArg) {
    const loc = resolveChain(chain);
    if (!loc) return;
    const match = makeMatcher(needleArg);
    const contextText = () => {
      let text = '';
      try { text += (document.currentScript && document.currentScript.textContent) || ''; } catch (e) {}
      try { text += ' ' + (new Error().stack || ''); } catch (e) {}
      return text;
    };
    let original;
    try { original = loc.target[loc.prop]; } catch (e) {}
    if (typeof original === 'function') {
      const wrapped = function (...args) {
        const text = contextText() + ' ' + args.map((a) => String(a)).join(' ');
        if (match.test(text)) throw new Error('TMB scriptlet abort');
        return original.apply(this, args);
      };
      try {
        Object.defineProperty(loc.target, loc.prop, {
          configurable: true, writable: true, value: wrapped,
        });
      } catch (e) {
        try { loc.target[loc.prop] = wrapped; } catch (e2) {}
      }
      return;
    }
    let stored = original;
    try {
      Object.defineProperty(loc.target, loc.prop, {
        configurable: true,
        get: () => {
          if (match.test(contextText())) throw new Error('TMB scriptlet abort');
          return stored;
        },
        set: (value) => {
          if (match.test(contextText())) throw new Error('TMB scriptlet abort');
          stored = value;
        },
      });
    } catch (e) {}
  }

  function scriptletAbortOnStack(chain, needleArg) {
    const loc = resolveChain(chain);
    if (!loc) return;
    const match = makeMatcher(needleArg);
    const stackText = () => {
      try { return new Error().stack || ''; } catch (e) { return ''; }
    };
    let original;
    try { original = loc.target[loc.prop]; } catch (e) {}
    if (typeof original === 'function') {
      const wrapped = function (...args) {
        if (match.test(stackText())) throw new Error('TMB scriptlet abort');
        return original.apply(this, args);
      };
      try {
        Object.defineProperty(loc.target, loc.prop, {
          configurable: true, writable: true, value: wrapped,
        });
      } catch (e) {
        try { loc.target[loc.prop] = wrapped; } catch (e2) {}
      }
      return;
    }
    let stored = original;
    try {
      Object.defineProperty(loc.target, loc.prop, {
        configurable: true,
        get: () => {
          if (match.test(stackText())) throw new Error('TMB scriptlet abort');
          return stored;
        },
        set: (value) => {
          if (match.test(stackText())) throw new Error('TMB scriptlet abort');
          stored = value;
        },
      });
    } catch (e) {}
  }

  function scriptletAbortOnPropertyWrite(chain) {
    const loc = resolveChain(chain);
    if (!loc) return;
    let stored;
    try { stored = loc.target[loc.prop]; } catch (e) {}
    try {
      Object.defineProperty(loc.target, loc.prop, {
        configurable: true,
        get: () => stored,
        set: () => { throw new Error('TMB scriptlet blocked write'); },
      });
    } catch (e) {}
  }

  function scriptletAddEventListenerDefuser(typeArg, callbackArg) {
    if (!window.EventTarget || !window.EventTarget.prototype.addEventListener) return;
    const typeMatch = makeMatcher(typeArg);
    const callbackMatch = callbackArg ? makeMatcher(callbackArg) : null;
    const original = window.EventTarget.prototype.addEventListener;
    window.EventTarget.prototype.addEventListener = function (type, listener, options) {
      if (typeMatch.test(String(type))) {
        let source = '';
        try {
          source = typeof listener === 'function'
              ? Function.prototype.toString.call(listener)
              : String(listener);
        } catch (e) {}
        if (!callbackMatch || callbackMatch.test(source)) return;
      }
      return original.call(this, type, listener, options);
    };
  }

  function scriptletPreventInnerHTML(selector, patternArg) {
    if (!window.Element || !window.Element.prototype) return;
    const desc = Object.getOwnPropertyDescriptor(window.Element.prototype, 'innerHTML');
    if (!desc || !desc.set) return;
    const match = makeMatcher(patternArg);
    try {
      Object.defineProperty(window.Element.prototype, 'innerHTML', {
        configurable: true,
        get: desc.get,
        set: function (value) {
          let applies = selector === '*' || selector === '';
          if (!applies) {
            try { applies = this.matches(selector); } catch (e) {}
          }
          if (applies && match.test(String(value))) return;
          return desc.set.call(this, value);
        },
      });
    } catch (e) {}
  }

  function scriptletNoSetTimeout(patternArg) {
    const match = makeMatcher(patternArg);
    const original = window.setTimeout;
    if (typeof original !== 'function') return;
    window.setTimeout = function (handler, delay, ...args) {
      let source = '';
      try {
        source = typeof handler === 'function'
            ? Function.prototype.toString.call(handler) : String(handler);
      } catch (e) {}
      if (match.test(source)) return 0;
      return original.call(window, handler, delay, ...args);
    };
  }

  function scriptletNoFetchIf(patternArg) {
    const match = makeMatcher(patternArg);
    const original = window.fetch;
    if (typeof original !== 'function') return;
    window.fetch = function (input, init) {
      let url = '';
      try { url = typeof input === 'string' ? input : (input && input.url) || String(input); } catch (e) {}
      if (match.test(url)) {
        if (typeof window.Response === 'function') {
          try { return Promise.resolve(new window.Response('', { status: 200 })); } catch (e) {}
        }
        return Promise.resolve({
          ok: true, status: 200, text: () => Promise.resolve(''),
          json: () => Promise.resolve({}),
        });
      }
      return original.apply(this, arguments);
    };
  }

  function scriptletNoXhrIf(patternArg) {
    if (!window.XMLHttpRequest || !window.XMLHttpRequest.prototype) return;
    const match = makeMatcher(patternArg);
    const proto = window.XMLHttpRequest.prototype;
    const originalOpen = proto.open;
    const originalSend = proto.send;
    proto.open = function (method, url) {
      this.__tmbUrl = String(url || '');
      return originalOpen.apply(this, arguments);
    };
    proto.send = function () {
      if (match.test(this.__tmbUrl || '')) {
        const xhr = this;
        setTimeout(() => {
          try {
            Object.defineProperty(xhr, 'readyState', { configurable: true, value: 4 });
            Object.defineProperty(xhr, 'status', { configurable: true, value: 200 });
            if (typeof xhr.onreadystatechange === 'function') xhr.onreadystatechange();
            if (typeof xhr.onload === 'function') xhr.onload();
            xhr.dispatchEvent(new Event('load'));
          } catch (e) {}
        }, 0);
        return;
      }
      return originalSend.apply(this, arguments);
    };
  }

  function scriptletJsonEdit(pathArg) {
    const match = String(pathArg || '').match(/key\s*==\s*["']([^"']+)["']/);
    if (!match) return;
    const targetKey = match[1];
    const original = JSON.parse;
    if (typeof original !== 'function') return;
    const scrub = (value) => {
      if (Array.isArray(value)) {
        const out = [];
        for (const item of value) {
          if (item && typeof item === 'object' && item.key === targetKey) continue;
          out.push(scrub(item));
        }
        return out;
      }
      if (value && typeof value === 'object') {
        for (const key of Object.keys(value)) value[key] = scrub(value[key]);
      }
      return value;
    };
    JSON.parse = function (text, reviver) {
      const parsed = original.call(JSON, text, reviver);
      return scrub(parsed);
    };
  }

  function scriptletRemoveAttribute(attr, selector) {
    if (!attr) return;
    const task = () => {
      for (const el of findAll(selector || '*')) {
        try { el.removeAttribute(attr); } catch (e) {}
      }
    };
    task();
    domTasks.push(task);
  }

  function scriptletRemoveNodeText(selector, patternArg) {
    const match = makeMatcher(patternArg);
    const task = () => {
      for (const el of findAll(selector || '*')) {
        const text = el.textContent || '';
        if (!match.test(text)) continue;
        if (el.tagName === 'SCRIPT' || el.tagName === 'STYLE') {
          try { el.remove(); } catch (e) {}
          continue;
        }
        const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
        const nodes = [];
        let node;
        while ((node = walker.nextNode())) {
          if (match.test(node.nodeValue || '')) nodes.push(node);
        }
        for (const n of nodes) {
          try { if (n.parentNode) n.parentNode.removeChild(n); } catch (e) {}
        }
      }
    };
    task();
    domTasks.push(task);
  }

  function runScriptlet(selector) {
    let spec = String(selector || '').trim();
    if (!spec.startsWith('+js(') || !spec.endsWith(')')) return;
    spec = spec.slice(4, -1);
    const args = splitScriptletArgs(spec);
    if (!args.length) return;
    const name = args[0];
    const rest = args.slice(1);
    try {
      switch (name) {
        case 'set':
        case 'set-constant':
          scriptletSet(rest[0], rest[1]);
          break;
        case 'set-local-storage-item':
          scriptletSetLocalStorage(rest[0], rest[1]);
          break;
        case 'set-cookie':
          scriptletSetCookie(rest, false);
          break;
        case 'set-cookie-reload':
          scriptletSetCookie(rest, true);
          break;
        case 'cookie-remover':
          scriptletCookieRemover(rest[0]);
          break;
        case 'acs':
        case 'acis':
        case 'abort-current-inline-script':
          scriptletAbortCurrent(rest[0], rest[1]);
          break;
        case 'aost':
          scriptletAbortOnStack(rest[0], rest[1]);
          break;
        case 'aopw':
          scriptletAbortOnPropertyWrite(rest[0]);
          break;
        case 'aeld':
          scriptletAddEventListenerDefuser(rest[0], rest[1]);
          break;
        case 'prevent-innerHTML':
          scriptletPreventInnerHTML(stripArgQuotes(rest[0] || '*'), rest[1]);
          break;
        case 'nostif':
          scriptletNoSetTimeout(rest[0]);
          break;
        case 'no-fetch-if':
          scriptletNoFetchIf(rest[0]);
          break;
        case 'no-xhr-if':
          scriptletNoXhrIf(rest[0]);
          break;
        case 'json-edit':
          scriptletJsonEdit(rest[0]);
          break;
        case 'ra':
          scriptletRemoveAttribute(rest[0], rest[1]);
          break;
        case 'rmnt':
          scriptletRemoveNodeText(rest[0], rest[1]);
          break;
        default:
          break;
      }
    } catch (e) { /* scriptlets must never break the page */ }
  }

  function applyRules(rules) {
    if (!scriptletsStarted) {
      scriptletsStarted = true;
      for (const item of rules) {
        const selector = Array.isArray(item) ? item[0] : item;
        const kind = Array.isArray(item) ? item[1] : 4;
        if (kind === 10) runScriptlet(selector);
      }
    }
    for (const item of rules) {
      const selector = Array.isArray(item) ? item[0] : item;
      let kind = Array.isArray(item) ? item[1] : 4;
      if (!selector || kind === 10) continue;
      try {
        const stylePseudo = findTopLevelPseudo(selector, ['style']);
        if (stylePseudo) {
          const before = selector.slice(0, stylePseudo.start).trim();
          const targets = before ? select(before) : findAll('*');
          for (const el of targets) applyStyle(el, stylePseudo.arg);
          continue;
        }
        const targets = select(selector);
        if (kind === 6) continue;
        if (kind === 8) {
          for (const el of targets) {
            try {
              if (el.tagName === 'SCRIPT') el.type = 'javascript/blocked';
              el.remove();
            } catch (e) {}
          }
          continue;
        }
        for (const el of targets) {
          try { el.style.setProperty('display', 'none', 'important'); } catch (e) {}
        }
      } catch (e) { /* keep applying remaining rules */ }
    }
    for (const task of domTasks) {
      try { task(); } catch (e) {}
    }
  }

  function start(rules) {
    if (started) return;
    started = true;
    const run = () => { try { applyRules(rules); } catch (e) {} };
    run();
    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', run, { once: true });
    }
    window.addEventListener('load', run, { once: true });
    let timer = null;
    try {
      const observer = new MutationObserver(() => {
        if (timer) return;
        timer = setTimeout(() => { timer = null; run(); }, 80);
      });
      observer.observe(document.documentElement || document, {
        childList: true, subtree: true, characterData: true,
      });
    } catch (e) {}
    setTimeout(run, 400);
    setTimeout(run, 1200);
    setTimeout(run, 3000);
  }

  window.__tmbCosmeticApply = function (rules) {
    if (!Array.isArray(rules) || rules.length === 0) return;
    start(rules);
  };
})();
