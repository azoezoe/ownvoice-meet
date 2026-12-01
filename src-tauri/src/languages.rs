//! Caption languages and the incremental, single-request translation protocol.
use std::collections::BTreeMap;

pub type Translations = BTreeMap<String, String>;
pub const SUPPORTED: [&str; 3] = ["ja", "en", "zh"];

pub fn defaults() -> Vec<String> { SUPPORTED.iter().map(|s| s.to_string()).collect() }

pub fn normalize(input: &[String]) -> Vec<String> {
    let mut result = Vec::new();
    for code in input {
        if SUPPORTED.contains(&code.as_str()) && !result.contains(code) { result.push(code.clone()); }
    }
    result
}

pub fn label(code: &str) -> &str {
    match code { "ja" => "日本語", "en" => "English", "zh" => "繁體中文", _ => "原文" }
}

pub fn source(code: &str) -> &str { code.split(['-', '_']).next().unwrap_or("") }

/// English/Japanese recognition already provides that display line. Chinese is still normalized
/// through translation so that simplified recognition output becomes Taiwanese Traditional Chinese.
pub fn targets(selected: &[String], spoken: &str) -> Vec<String> {
    selected.iter().filter(|code| code.as_str() == "zh" || code.as_str() != source(spoken))
        .cloned().collect()
}

fn json_body(text: &str) -> &str {
    let text = text.trim();
    text.strip_prefix("```json").or_else(|| text.strip_prefix("```"))
        .map(|s| s.trim().trim_end_matches("```").trim()).unwrap_or(text)
}

/// Only publish complete JSON strings, never JSON syntax or a half UTF-8/escape sequence. The
/// JSON deserializer handles escaped quotes, newlines and surrogate pairs even during streaming.
pub fn partial(text: &str, wanted: &[String]) -> Translations {
    let mut out = Translations::new();
    let Some(mut rest) = json_body(text).strip_prefix('{') else { return out };
    loop {
        rest = rest.trim_start();
        let mut key_parser = serde_json::Deserializer::from_str(rest).into_iter::<String>();
        let Some(Ok(key)) = key_parser.next() else { break };
        rest = &rest[key_parser.byte_offset()..];
        let Some(value_text) = rest.trim_start().strip_prefix(':') else { break };
        rest = value_text.trim_start();
        let mut value_parser = serde_json::Deserializer::from_str(rest).into_iter::<String>();
        let Some(Ok(value)) = value_parser.next() else { break };
        rest = &rest[value_parser.byte_offset()..];
        if wanted.contains(&key) && !value.trim().is_empty() { out.insert(key, value.trim().to_string()); }
        let Some(next) = rest.trim_start().strip_prefix(',') else { break };
        rest = next;
    }
    out
}

pub fn complete(text: &str, wanted: &[String]) -> Result<Translations, String> {
    let value: serde_json::Value = serde_json::from_str(json_body(text))
        .map_err(|_| "翻譯服務回傳的格式不完整，請重試".to_string())?;
    let mut out = Translations::new();
    for code in wanted {
        let text = value.get(code).and_then(|v| v.as_str()).map(str::trim)
            .filter(|s| !s.is_empty()).ok_or_else(|| format!("翻譯服務未回傳{}", label(code)))?;
        out.insert(code.clone(), text.to_string());
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn language_choices_are_filtered_deduplicated_and_ordered() {
        assert_eq!(normalize(&["ja".into(), "xx".into(), "zh".into(), "ja".into()]), vec!["ja", "zh"]);
        assert_eq!(targets(&defaults(), "en-US"), vec!["ja", "zh"]);
        assert_eq!(targets(&defaults(), "ja-JP"), vec!["en", "zh"]);
        assert_eq!(targets(&defaults(), ""), defaults());
        assert_eq!(targets(&["en".into()], "en-US"), Vec::<String>::new());
    }
    #[test]
    fn streaming_never_shows_json_or_an_incomplete_translation() {
        let wanted = vec!["ja".into(), "zh".into()];
        let raw = r#"{"ja":"彼は\"はい\"と言いました。","zh":"他說\"好\"。"}"#;
        for (end, _) in raw.char_indices() {
            let map = partial(&raw[..end], &wanted);
            for (code, text) in map { assert_eq!(text, complete(raw, &wanted).unwrap()[&code]); }
        }
        assert_eq!(partial(raw, &wanted), complete(raw, &wanted).unwrap());
        assert_eq!(partial("{\"ja\":\"日本語\",\"zh\":\"未完成", &wanted).len(), 1);
    }
    #[test]
    fn missing_languages_and_invalid_payloads_are_errors() {
        assert!(complete(r#"{"ja":"こんにちは"}"#, &defaults()).is_err());
        assert!(complete("{", &defaults()).is_err());
        assert!(complete(r#"{"ja":123}"#, &["ja".into()]).is_err());
        assert_eq!(complete("```json\n{\"zh\":\"你好\"}\n```", &["zh".into()]).unwrap()["zh"], "你好");
        assert_eq!(partial(r#"{"en":"a\\b\nc\uD83D\uDE00"}"#, &["en".into()]).get("en").unwrap(), "a\\b\nc😀");
    }
}
