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

/// Sends the current query result to Anki through the local AnkiConnect HTTP API.
/// The card front holds the queried word; the back holds phonetics, part-of-speech
/// meanings, and the plain translation. Requires Anki running with the AnkiConnect
/// add-on listening on 127.0.0.1:8765.
@objc(EZAnkiService)
@objcMembers
class AnkiService: NSObject {
    // MARK: Internal

    static let shared = AnkiService()

    /// Builds a card from the result and adds it to the configured deck, then shows a
    /// toast describing the outcome. Safe to call from Objective-C; it returns at once
    /// and performs the network work on a detached task.
    func addResultToAnki(_ result: QueryResult?) {
        guard let result, !result.queryText.isEmpty, result.hasTranslatedResult else {
            showToast(NSLocalizedString("anki_add_no_result", comment: ""))
            return
        }

        let deck = Defaults[.ankiDeckName]
        let front = result.queryText
        let back = ankiBackText(for: result)

        Task {
            await addNote(deck: deck, front: front, back: back)
        }
    }

    // MARK: Private

    private let endpoint = "http://127.0.0.1:8765"

    /// Ensures the deck exists, then adds the note. Maps AnkiConnect errors and
    /// connection failures to user-facing toasts.
    private func addNote(deck: String, front: String, back: String) async {
        do {
            try await invoke(action: "createDeck", params: ["deck": deck])

            let note: [String: Any] = [
                "deckName": deck,
                "modelName": "Basic",
                "fields": ["Front": front, "Back": back],
                "options": ["allowDuplicate": false, "duplicateScope": "deck"],
                "tags": ["easydict"],
            ]
            try await invoke(action: "addNote", params: ["note": note])

            showToast(String(format: NSLocalizedString("anki_add_success", comment: ""), front))
        } catch let error as AnkiError {
            switch error {
            case .duplicate:
                showToast(String(format: NSLocalizedString("anki_add_duplicate", comment: ""), front))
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

    /// Assembles the back side: a phonetics line, one line per part of speech, then
    /// the plain translation. Falls back to the copied text for AI/HTML results.
    private func ankiBackText(for result: QueryResult) -> String {
        var lines: [String] = []

        if let word = result.wordResult {
            if let phonetics = word.phonetics {
                let phoneticText = phonetics
                    .compactMap { phonetic -> String? in
                        guard let value = phonetic.value, !value.isEmpty else { return nil }
                        let label = phonetic.name ?? phonetic.accent
                        return label.map { "\($0) /\(value)/" } ?? "/\(value)/"
                    }
                    .joined(separator: "  ")
                if !phoneticText.isEmpty {
                    lines.append(phoneticText)
                }
            }

            for part in word.parts ?? [] where !part.means.isEmpty {
                let pos = part.part.map { "\($0) " } ?? ""
                lines.append("\(pos)\(part.means.joined(separator: "; "))")
            }
        }

        if let translation = result.translatedText, !translation.isEmpty {
            if !lines.isEmpty {
                lines.append("<hr>")
            }
            lines.append(translation)
        }

        if lines.isEmpty {
            return (result.copiedText ?? "").escapedXMLString()
        }
        return lines
            .map { $0 == "<hr>" ? $0 : $0.escapedXMLString() }
            .joined(separator: "<br>")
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

/// Minimal AnkiConnect response envelope. `result` varies by action (note id, deck id)
/// and is ignored; only `error` drives control flow.
private struct AnkiResponse: Decodable {
    let error: String?
}
