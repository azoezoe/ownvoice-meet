import type { Segment } from './types.ts';

export const LANGUAGE_LABELS = { ja: '日本語', en: 'English', zh: '繁體中文' } as const;
export type DisplayLanguage = keyof typeof LANGUAGE_LABELS;
export const DEFAULT_LANGUAGES: DisplayLanguage[] = ['ja', 'en', 'zh'];

export function selectedLanguages(value: readonly string[]): DisplayLanguage[] {
  const unique = [...new Set(value)].filter((c): c is DisplayLanguage => Object.hasOwn(LANGUAGE_LABELS, c));
  return unique.length ? unique : [...DEFAULT_LANGUAGES];
}

export interface CaptionLine { code: string; label: string; text: string; pending: boolean }

/** Reuse recognized source text only when its language is known. Keep a source fallback while
 * waiting so hiding English never makes a newly spoken line disappear. */
export function captionLines(seg: Segment, selected: readonly string[], spoken: string): CaptionLine[] {
  const source = spoken.split(/[-_]/)[0] ?? '';
  const lines = selectedLanguages(selected).map((code): CaptionLine => {
    const translated = seg.translations?.[code] || (code === 'zh' ? seg.zh : '');
    const text = code === source && code !== 'zh' ? seg.en : translated || '';
    return { code, label: LANGUAGE_LABELS[code], text, pending: !text };
  });
  if (!lines.some((line) => line.text) && seg.en) {
    lines.unshift({ code: 'source', label: '原文', text: seg.en, pending: false });
  }
  return lines;
}
