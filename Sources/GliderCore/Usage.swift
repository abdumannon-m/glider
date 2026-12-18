import Foundation

/// Standard USD rates per million tokens, checked 2026-12-15. Missing usage is unknown, never free.
public enum Pricing {
    public static func usd(model: String, usage: [String: Any]) -> Double? {
        guard let input = usage["input_tokens"] as? Int, let output = usage["output_tokens"] as? Int else {
            return nil
        }
        let details = (usage["input_token_details"] ?? usage["input_tokens_details"]) as? [String: Any] ?? [:]
        let cached = details["cached_tokens"] as? Int ?? 0
        let writes = (details["cache_write_tokens"] ?? details["cache_creation_tokens"]) as? Int ?? 0
        if model == "gpt-6-luna" || model == "gpt-6.1-terra" {
            let luna = model == "gpt-6-luna"
            let rate = luna ? 0.1 : 1.0
            let cost = Double(max(0, input - cached - writes)) * rate + Double(cached) * (luna ? 0.01 : 0.05)
            return (cost + Double(writes) * rate * 1.25 + Double(output) * rate * 5) / 1e6
        }
        let low = model.lowercased()
        if low.contains("claude-haiku") {
            return (Double(max(0, input - cached)) * 0.8 + Double(cached) * 0.08 + Double(output) * 4.0) / 1e6
        }
        if low.contains("claude-sonnet") {
            return (Double(max(0, input - cached)) * 3.0 + Double(cached) * 0.3 + Double(output) * 15.0) / 1e6
        }
        if low.contains("gemini") && low.contains("flash") {
            return (Double(max(0, input - cached)) * 0.15 + Double(cached) * 0.0375 + Double(output) * 0.6) / 1e6
        }
        if low.contains("gemini") && low.contains("pro") {
            return (Double(max(0, input - cached)) * 1.25 + Double(cached) * 0.3125 + Double(output) * 10.0) / 1e6
        }
        guard model == "gpt-realtime-2.1" || model == "gpt-realtime-2.1-mini",
            let out = usage["output_token_details"] as? [String: Any]
        else { return nil }
        let mini = model.hasSuffix("-mini")
        let hit = details["cached_tokens_details"] as? [String: Any] ?? [:]
        let audio = details["audio_tokens"] as? Int ?? 0
        let image = details["image_tokens"] as? Int ?? 0
        let ca = hit["audio_tokens"] as? Int ?? 0
        let ci = hit["image_tokens"] as? Int ?? 0
        let oa = out["audio_tokens"] as? Int ?? 0
        guard !details.isEmpty, cached == 0 || !hit.isEmpty else { return nil }
        var dollars = Double(input - audio - image - cached + ca + ci) * (mini ? 0.6 : 4)
        dollars += Double(audio - ca) * (mini ? 10 : 32) + Double(image - ci) * (mini ? 0.8 : 5)
        dollars += Double(cached - ca - ci) * (mini ? 0.06 : 0.4)
        dollars += Double(ca) * (mini ? 0.3 : 0.4) + Double(ci) * (mini ? 0.08 : 0.5)
        dollars += Double(output - oa) * (mini ? 2.4 : 24) + Double(oa) * (mini ? 20 : 64)
        return dollars / 1e6
    }
}
