import { describe, expect, it } from 'vitest';
import { captionLines, selectedLanguages } from '../src/shared/caption-languages.ts';
import type { Segment } from '../src/shared/types.ts';

const caption: Segment = { id: 1, en: 'Any questions?', zh: '有問題嗎？', final: true,
  translations: { ja: '質問はありますか？', zh: '有問題嗎？' } };

describe('selected caption languages', () => {
  it('shows Japanese, English and Traditional Chinese in the chosen order', () => {
    expect(captionLines(caption, ['ja', 'en', 'zh'], 'en-US').map((line) => line.text))
      .toEqual(['質問はありますか？', 'Any questions?', '有問題嗎？']);
  });
  it('can hide a language without discarding its translation', () => {
    expect(captionLines(caption, ['ja', 'zh'], 'en-US').map((line) => line.code)).toEqual(['ja', 'zh']);
    expect(captionLines(caption, ['en'], 'en-US')[0]?.text).toBe('Any questions?');
  });
  it('keeps source speech visible while selected translations are pending', () => {
    const pending = { id: 2, en: 'We will meet tomorrow.', zh: '', final: false };
    const lines = captionLines(pending, ['ja', 'zh'], 'en-US');
    expect(lines[0]).toMatchObject({ code: 'source', text: pending.en });
    expect(lines.slice(1).every((line) => line.pending)).toBe(true);
  });
  it('supports Japanese source audio with translated English', () => {
    const japanese = { ...caption, en: '質問はありますか？', translations: { en: 'Any questions?', zh: '有問題嗎？' } };
    expect(captionLines(japanese, ['ja', 'en', 'zh'], 'ja-JP').map((line) => line.text))
      .toEqual(['質問はありますか？', 'Any questions?', '有問題嗎？']);
  });
  it('does not label auto-detected original text as English before translation', () => {
    expect(captionLines({ id: 2, en: 'こんにちは', zh: '', final: true }, ['en'], '')[0]?.code).toBe('source');
  });
  it('handles stale/unknown settings and legacy Chinese captions', () => {
    expect(selectedLanguages(['ja', 'xx', 'ja', 'zh'])).toEqual(['ja', 'zh']);
    expect(selectedLanguages([])).toEqual(['ja', 'en', 'zh']);
    expect(captionLines({ ...caption, translations: undefined }, ['zh'], 'en-US')[0]?.text).toBe('有問題嗎？');
  });
});
