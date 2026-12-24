#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(process.argv[2] || '');
if (!process.argv[2]) {
  console.error('Usage: remove_redirect_loop_google_link_tmb.cjs CHROMIUM_SRC');
  process.exit(2);
}

const rel = 'components/error_page/common/localized_error.cc';
const filename = path.join(root, rel);
if (!fs.existsSync(filename)) throw new Error(`Missing Chromium error-page source: ${filename}`);
let source = fs.readFileSync(filename, 'utf8');
const marker = 'TMB removes the Google redirect-loop help link.';
if (!source.includes(marker)) {
  const replacements = [
    [
      /static const char kRedirectLoopLearnMoreUrl\[\] =\n    "https:\/\/support\.google\.com\/chrome\?p=rl_error";\n/,
      `// ${marker}\n`,
      'Google redirect-loop URL constant',
    ],
    [/^  SUGGEST_LEARNMORE = 1 << 6,\n/m, '', 'redirect-loop suggestion flag'],
    [
      /(\{net::ERR_TOO_MANY_REDIRECTS,[\s\S]*?\n\s*)SUGGEST_LEARNMORE,/,
      '$1SUGGEST_NONE,',
      'ERR_TOO_MANY_REDIRECTS suggestion mapping',
    ],
    [
      /^void AddLinkedSuggestionToList\(const int error_code,[\s\S]*?^}\n\n(?=\/\/ Check if a suggestion is in the bitmap of suggestions\.)/m,
      '',
      'Google redirect-loop linked-suggestion builder',
    ],
    [
      /^  if \(IsOnlySuggestion\(suggestions, SUGGEST_LEARNMORE\)\) \{[\s\S]*?^  }\n  if \(IsSuggested\(suggestions, SUGGEST_LEARNMORE\)\) \{[\s\S]*?^  }\n/m,
      '',
      'Google redirect-loop suggestion rendering',
    ],
    [/^    options\.suggestions &= ~SUGGEST_LEARNMORE;\n/m, '', 'kiosk redirect-loop suggestion filter'],
  ];

  for (const [pattern, replacement, label] of replacements) {
    const matches = [...source.matchAll(new RegExp(pattern.source, pattern.flags.includes('g') ? pattern.flags : pattern.flags + 'g'))];
    if (matches.length !== 1) throw new Error(`Expected one ${label}; found ${matches.length}`);
    source = source.replace(pattern, replacement);
  }
  fs.writeFileSync(filename, source);
}

source = fs.readFileSync(filename, 'utf8');
for (const forbidden of [
  'https://support.google.com/chrome?p=rl_error',
  'kRedirectLoopLearnMoreUrl',
  'IDS_ERRORPAGES_SUGGESTION_DELETE_COOKIES_SUMMARY',
  'SUGGEST_LEARNMORE',
  'AddLinkedSuggestionToList',
]) {
  if (source.includes(forbidden)) throw new Error(`Redirect-loop Google link patch incomplete: ${forbidden}`);
}
if (!source.includes(marker)) throw new Error('Redirect-loop Google link marker missing after patch');

const stringsRel = 'components/error_page_strings.grdp';
const stringsPath = path.join(root, stringsRel);
if (!fs.existsSync(stringsPath)) throw new Error(`Missing Chromium error-page strings: ${stringsPath}`);
let strings = fs.readFileSync(stringsPath, 'utf8');
const stringsMarker = '<!-- TMB removes the Google redirect-loop cookie suggestion. -->';
if (!strings.includes(stringsMarker)) {
  const pattern = /^[ \t]*<message name="IDS_ERRORPAGES_SUGGESTION_DELETE_COOKIES_SUMMARY"[\s\S]*?^[ \t]*<\/message>[ \t]*\n?/m;
  const matches = [...strings.matchAll(new RegExp(pattern.source, 'gm'))];
  if (matches.length !== 1) throw new Error(`Expected one redirect-loop cookie suggestion string; found ${matches.length}`);
  strings = strings.replace(pattern, `  ${stringsMarker}\n`);
  fs.writeFileSync(stringsPath, strings);
}
strings = fs.readFileSync(stringsPath, 'utf8');
if (strings.includes('Try deleting your cookies')) throw new Error('Redirect-loop cookie suggestion string remains in Chromium resources');

const translationRel = 'components/strings/components_strings_en-GB.xtb';
const translationPath = path.join(root, translationRel);
if (!fs.existsSync(translationPath)) throw new Error(`Missing Chromium error-page translation file: ${translationPath}`);
let translation = fs.readFileSync(translationPath, 'utf8');
const translationMarker = '<!-- TMB removes the unused redirect-loop cookie translation. -->';
if (translation.includes('Try deleting your cookies')) {
  const pattern = /^[ \t]*<translation id="8009460986924589054">[^\n]*Try deleting your cookies[^\n]*<\/translation>[ \t]*\n?/m;
  if (!pattern.test(translation)) throw new Error('Found an unexpected translated redirect-loop cookie string');
  translation = translation.replace(pattern, `  ${translationMarker}\n`);
  fs.writeFileSync(translationPath, translation);
}
translation = fs.readFileSync(translationPath, 'utf8');
if (translation.includes('Try deleting your cookies')) throw new Error('Redirect-loop cookie translation remains');
