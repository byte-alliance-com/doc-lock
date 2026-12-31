// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// What Doc Lock says, in the language it is running in, with no dependency on
// the app's bundle, so it can be tested with made-up translations (see
// Tests/AppTests.swift).

import Foundation

/// The app's words.
///
/// Everything Doc Lock says is written in the code in English, and that
/// English is also what its translation is looked up by. A language's table
/// is a `Localizable.strings` file in Resources, read once as Doc Lock
/// starts. Whatever a table leaves out is said in English.
///
/// Scripts/strings.py checks the tables against the code: it finds the
/// English by looking for `say("…")` and `Words.key("…")`.
enum Words {
    /// The translations, by their English. Empty while Doc Lock runs in
    /// English. Set once, before anything is said.
    static var table: [String: String] = [:]

    /// `english` in the language Doc Lock is running in, with `%1`, `%2` and
    /// so on, up to `%9`, replaced by `parts`. A translation may use them in
    /// any order. One it leaves out is not said, which Scripts/strings.py
    /// takes for a mistake and does not let pass.
    ///
    /// What is put in is not read for more of them, so a display called
    /// "%2" is only ever a name. A number with no part to go with it stays
    /// as it is written.
    static func say(_ english: String, _ parts: [String]) -> String {
        var result = ""
        /// The character before this one was a percent sign.
        var marked = false
        for character in table[english] ?? english {
            if marked {
                marked = false
                if character.isASCII, let number = character.wholeNumberValue, number >= 1, number <= parts.count {
                    result += parts[number - 1]
                    continue
                }
                result.append("%")
            }
            if character == "%" {
                marked = true
            } else {
                result.append(character)
            }
        }
        if marked { result.append("%") }
        return result
    }

    /// Marks English that is said somewhere else than where it is written,
    /// such as the name of a layout that comes with Doc Lock.
    static func key(_ english: String) -> String {
        english
    }

    /// A table as it is read from a file: only the entries that are words
    /// for words, in case the file holds anything else.
    static func table(from contents: Any?) -> [String: String] {
        (contents as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
    }
}

/// Short for `Words.say`.
func say(_ english: String, _ parts: String...) -> String {
    Words.say(english, parts)
}
