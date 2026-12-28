//
//  SplashSyntaxHighlighter+Extension.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 12/03/2024.
//

import MarkdownUI
import SwiftUI
import Splash


final class SplashCodeSyntaxHighlighter: CodeSyntaxHighlighter {
  private static let known = RenderMemo<Text>(count: 200, bytes: 400_000)
  private static let shared = RenderMemo<SplashCodeSyntaxHighlighter>(count: 4, bytes: 4_000, level: 2)
  private let syntaxHighlighter: SyntaxHighlighter<TextOutputFormat>
  private let look: String

  init(theme: Splash.Theme) {
    self.look = Self.look(theme)
    self.syntaxHighlighter = SyntaxHighlighter(format: TextOutputFormat(theme: theme))
  }

  private static func look(_ theme: Splash.Theme) -> String {
    "\(theme.plainTextColor) \(theme.backgroundColor)\n"
  }

  static func with(_ theme: Splash.Theme) -> SplashCodeSyntaxHighlighter {
    shared.value(for: look(theme)) { SplashCodeSyntaxHighlighter(theme: theme) }
  }

  func highlightCode(_ content: String, language: String?) -> Text {
      guard language != nil else {
      return Text(content)
    }

    return Self.known.value(for: look + content) { self.syntaxHighlighter.highlight(content) }
  }
}

extension CodeSyntaxHighlighter where Self == SplashCodeSyntaxHighlighter {
  static func splash(theme: Splash.Theme) -> Self {
    SplashCodeSyntaxHighlighter.with(theme)
  }
}

struct TextOutputFormat: OutputFormat {
    private let theme: Splash.Theme

    init(theme: Splash.Theme) {
    self.theme = theme
  }

  func makeBuilder() -> Builder {
    Builder(theme: self.theme)
  }
}

extension TextOutputFormat {
  struct Builder: OutputBuilder {
      private let theme: Splash.Theme
    private var accumulatedText: AttributedString

      fileprivate init(theme: Splash.Theme) {
      self.theme = theme
      self.accumulatedText = AttributedString()
    }

    mutating func addToken(_ token: String, ofType type: TokenType) {
      let color = self.theme.tokenColors[type] ?? self.theme.plainTextColor
      self.append(token, color: .init(color))
    }

    mutating func addPlainText(_ text: String) {
      self.append(text, color: .init(self.theme.plainTextColor))
    }

    mutating func addWhitespace(_ whitespace: String) {
      self.accumulatedText.append(AttributedString(whitespace))
    }

    func build() -> Text {
      Text(self.accumulatedText)
    }

    private mutating func append(_ text: String, color: SwiftUI.Color) {
      var piece = AttributedString(text)
      piece.swiftUI.foregroundColor = color
      self.accumulatedText.append(piece)
    }
  }
}
