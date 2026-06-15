//
//  AnkiService.swift
//  Easydict
//
//  Created by Joe on 2026/6/15.
//  Copyright © 2026 izual. All rights reserved.
//

import Alamofire
import Defaults
import Foundation

// MARK: - AnkiService

/// Saves a looked-up word to Anki via the local AnkiConnect HTTP API.
///
/// Card content always comes from the Youdao dictionary (structured phonetics and
/// part-of-speech meanings), regardless of which service the user reads with — LLM
/// services like DeepSeek return prose that is unsuitable for flashcards. The front
/// shows the word, phonetics, and a tap-to-speak button; the back adds meanings and
/// synonyms. Requires Anki running with AnkiConnect on 127.0.0.1:8765.
@objc(EZAnkiService)
@objcMembers
class AnkiService: NSObject {
    // MARK: Internal

    static let shared = AnkiService()

    /// Looks the word up in Youdao for clean dictionary data, builds a card, and adds
    /// it to the configured deck, then toasts the outcome. Safe to call from Obj-C.
    func addResultToAnki(_ result: QueryResult?) {
        guard let result, !result.queryText.isEmpty else {
            showToast(NSLocalizedString("anki_add_no_result", comment: ""))
            return
        }

        Task {
            // Prefer structured Youdao dictionary data; fall back to the shown result.
            let source = await dictionaryResult(for: result.queryModel) ?? result
            guard source.hasTranslatedResult else {
                showToast(NSLocalizedString("anki_add_no_result", comment: ""))
                return
            }

            let fields = Fields(
                word: source.queryText,
                phonetic: phoneticText(for: source),
                definition: definitionHTML(for: source),
                synonyms: synonymsText(for: source)
            )
            await addNote(deck: Defaults[.ankiDeckName], fields: fields)
        }
    }

    // MARK: Private

    /// Card fields stored in Anki, mirroring the note type's `inOrderFields`.
    private struct Fields {
        let word: String
        let phonetic: String
        let definition: String
        let synonyms: String
    }

    /// Dedicated note type, created on demand so the feature never depends on the
    /// user's Anki locale or existing note types.
    private static let modelName = "Easydict 单词"

    private let endpoint = "http://127.0.0.1:8765"

    /// Queries Youdao for structured dictionary data (phonetics, meanings), bypassing
    /// whether the user has the service enabled. Returns nil when the service is
    /// unavailable or yields no dictionary entry, so the caller can fall back to the
    /// originally shown result.
    private func dictionaryResult(for queryModel: QueryModel) async -> QueryResult? {
        // "Youdao" is the ServiceType raw value used by the factory.
        guard let youdao = QueryServiceFactory.shared.service(withTypeId: "Youdao") else {
            return nil
        }
        do {
            let result = try await youdao.startQuery(queryModel)
            return result.wordResult != nil ? result : nil
        } catch {
            return nil
        }
    }

    /// Ensures the deck and note type exist, then adds the note. Maps AnkiConnect
    /// errors and connection failures to user-facing toasts.
    private func addNote(deck: String, fields: Fields) async {
        do {
            try await invoke(action: "createDeck", params: ["deck": deck])
            try await ensureModel()

            let note: [String: Any] = [
                "deckName": deck,
                "modelName": Self.modelName,
                "fields": [
                    "Word": fields.word,
                    "Phonetic": fields.phonetic,
                    "Definition": fields.definition,
                    "Synonyms": fields.synonyms,
                ],
                "options": ["allowDuplicate": false, "duplicateScope": "deck"],
                "tags": ["easydict"],
            ]
            try await invoke(action: "addNote", params: ["note": note])

            showToast(String(format: NSLocalizedString("anki_add_success", comment: ""), fields.word))
        } catch let error as AnkiError {
            switch error {
            case .duplicate:
                showToast(String(format: NSLocalizedString("anki_add_duplicate", comment: ""), fields.word))
            case let .api(message):
                showToast(String(format: NSLocalizedString("anki_add_failed", comment: ""), message))
            }
        } catch {
            // Connection refused etc. means Anki is not running or the add-on is missing.
            showToast(NSLocalizedString("anki_add_unreachable", comment: ""))
        }
    }

    /// Sends one AnkiConnect request and throws when the `error` field is non-empty.
    private func invoke(action: String, params: [String: Any]) async throws {
        let body: [String: Any] = ["action": action, "version": 6, "params": params]

        let response = try await AF.request(
            endpoint,
            method: .post,
            parameters: body,
            encoding: JSONEncoding.default
        )
        .validate()
        .serializingDecodable(AnkiResponse.self)
        .value

        guard let message = response.error, !message.isEmpty else {
            return
        }
        if message.localizedCaseInsensitiveContains("duplicate") {
            throw AnkiError.duplicate
        }
        throw AnkiError.api(message)
    }

    /// Creates the dedicated note type if missing. Idempotent: an "already exists"
    /// error is treated as success. Front shows the word, phonetics, and a
    /// tap-to-speak button (Anki built-in TTS); back adds meanings and synonyms.
    private func ensureModel() async throws {
        let front = """
        <div class='word'>{{Word}}</div>
        <div class='phon'>{{Phonetic}}</div>
        {{tts en_US:Word}}
        """
        let back = """
        {{FrontSide}}
        <hr id='answer'>
        <div class='def'>{{Definition}}</div>
        {{#Synonyms}}<div class='syn'>近义：{{Synonyms}}</div>{{/Synonyms}}
        """
        let css = """
        .card{font-family:-apple-system,sans-serif;text-align:center;color:#1a1a1a;background:#fff}
        .word{font-size:34px;font-weight:600;margin-bottom:4px}
        .phon{font-size:18px;color:#8a8a8a;margin-bottom:8px}
        .def{font-size:19px;line-height:1.7;text-align:left;max-width:90%;margin:0 auto}
        .syn{font-size:15px;color:#1f9d63;text-align:left;max-width:90%;margin:12px auto 0}
        hr#answer{margin:16px 0;border:none;border-top:1px solid #e0e0e0}
        """
        let params: [String: Any] = [
            "modelName": Self.modelName,
            "inOrderFields": ["Word", "Phonetic", "Definition", "Synonyms"],
            "css": css,
            "cardTemplates": [
                ["Name": "Card 1", "Front": front, "Back": back],
            ],
        ]
        do {
            try await invoke(action: "createModel", params: params)
        } catch let AnkiError.api(message) where message.localizedCaseInsensitiveContains("already exists") {
            // Note type was created in a previous run — fine.
        }
    }

    // MARK: Field extraction

    /// "UK /.../  US /..." from the dictionary phonetics, or an empty string.
    private func phoneticText(for result: QueryResult) -> String {
        guard let phonetics = result.wordResult?.phonetics else { return "" }
        return phonetics
            .compactMap { phonetic -> String? in
                guard let value = phonetic.value, !value.isEmpty else { return nil }
                let label = phonetic.name ?? phonetic.accent
                return label.map { "\($0) /\(value)/" } ?? "/\(value)/"
            }
            .joined(separator: "  ")
    }

    /// One line per part of speech ("adj. ...; ..."), as HTML with <br> separators.
    /// Falls back to the plain translation when there is no structured word result.
    private func definitionHTML(for result: QueryResult) -> String {
        var lines: [String] = []
        for part in result.wordResult?.parts ?? [] where !part.means.isEmpty {
            let pos = part.part.map { "\($0) " } ?? ""
            lines.append("\(pos)\(part.means.joined(separator: "; "))")
        }
        if lines.isEmpty, let translation = result.translatedText, !translation.isEmpty {
            lines.append(translation)
        }
        if lines.isEmpty {
            return (result.copiedText ?? "").escapedXMLString()
        }
        return lines.map { $0.escapedXMLString() }.joined(separator: "<br>")
    }

    /// Comma-separated synonyms from the dictionary result, or an empty string.
    private func synonymsText(for result: QueryResult) -> String {
        guard let synonyms = result.wordResult?.synonyms else { return "" }
        return synonyms.flatMap { $0.means }.joined(separator: ", ").escapedXMLString()
    }

    private func showToast(_ message: String) {
        Task { @MainActor in
            EZToast.showText(message)
        }
    }
}

// MARK: - AnkiError

/// Errors surfaced by an AnkiConnect call: a duplicate note, or any other API message.
private enum AnkiError: Error {
    case duplicate
    case api(String)
}

// MARK: - AnkiResponse

/// Minimal AnkiConnect response envelope. `result` varies by action and is ignored;
/// only `error` drives control flow.
private struct AnkiResponse: Decodable {
    let error: String?
}
