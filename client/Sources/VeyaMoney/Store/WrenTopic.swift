import Foundation

/// What Wren says about one insight, and what it is asked when you tap it. The card that shows it works the line out
/// from its own numbers, so it's there at once and without a connection; the tap sends the card's figures to Wren with
/// the question, so the answer is about that card and not the month in general.
struct WrenTopic: Hashable, Sendable {
    /// The card it's about: "Pace in December".
    var title: String
    /// Wren's line on the card: one thing the card doesn't already say.
    var take: String
    /// Asked for you when you tap.
    var question: String
    /// The card's figures in words. Real amounts even with Hide amounts on: they go to Wren, not on the screen.
    var facts: String = ""
    /// A story in the weekly magazine, "<week>:<position>". The server reads its own copy.
    var story: String? = nil
}

extension AppStore {
    /// Wren's answer when its server can't be reached: the card's line and figures, saying plainly that's all it is.
    func answerOffline(_ topic: WrenTopic) -> ChatMessage {
        var text = topic.take
        if !topic.facts.isEmpty, !settings.hideAmounts { text += "\n" + topic.facts }
        text += "\nI can\u{2019}t reach my server right now, so that\u{2019}s only what\u{2019}s on this iPhone. Ask me again in a bit."
        return ChatMessage(fromAI: true, text: text, steps: ["Read \(topic.title)", "Couldn\u{2019}t reach Wren\u{2019}s server"])
    }
}
