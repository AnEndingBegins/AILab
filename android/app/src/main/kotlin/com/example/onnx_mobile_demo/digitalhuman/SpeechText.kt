package com.example.onnx_mobile_demo.digitalhuman

/** Speak prose, not Markdown markers. Every bounded prompt ends in punctuation. */
internal object SpeechText {
    fun sentences(raw: String): List<String> {
        val text = raw.replace(Regex("```[\\s\\S]*?```"), "。")
            .replace(Regex("\\[([^]]+)]\\([^)]+\\)"), "$1")
            .replace(Regex("(?m)^\\s*(?:#{1,6}\\s*|[-*+]\\s+|\\d+[.)]\\s+)"), "")
            .replace(Regex("[*_`~]"), "")
            .replace(Regex("[\\r\\n]+"), "。")
            .replace(Regex("[\\t ]+"), " ").trim()
        val result = ArrayList<String>()
        for (sentence in text.split(Regex("(?<=[。！？!?；;])"))) {
            var remaining = sentence.trim()
            while (remaining.length > 40) {
                val boundary = remaining.take(40).indexOfLast { it in "，、,：: " }
                var cut = if (boundary >= 15) boundary + 1 else 40
                if (Character.isHighSurrogate(remaining[cut - 1])) cut--
                result += finish(remaining.take(cut))
                remaining = remaining.drop(cut).trim()
            }
            if (remaining.any { it.isLetterOrDigit() }) result += finish(remaining)
        }
        val merged = ArrayList<String>()
        var pending = ""
        for (part in result) {
            pending += part
            if (pending.length >= 12) { merged += pending; pending = "" }
        }
        if (pending.isNotEmpty()) {
            if (merged.isNotEmpty() && merged.last().length + pending.length <= 48)
                merged[merged.lastIndex] += pending
            else merged += pending
        }
        return merged
    }
    private fun finish(text: String): String {
        val value = text.trim().trimEnd('，', '、', ',', '：', ':')
        return if (value.isNotEmpty() && value.last() in "。！？!?；;.") value else "$value。"
    }
}
