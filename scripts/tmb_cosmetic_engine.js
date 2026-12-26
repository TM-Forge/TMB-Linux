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

  function applyRules(rules) {
    for (const item of rules) {
      const selector = Array.isArray(item) ? item[0] : item;
      let kind = Array.isArray(item) ? item[1] : 4;
      if (!selector) continue;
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
        for (const el of targets) {
          try { el.style.setProperty('display', 'none', 'important'); } catch (e) {}
        }
      } catch (e) { /* keep applying remaining rules */ }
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
