//
//  MarkdownText.swift
//  TrackApp-IOS
//
//  Render de Markdown GFM básico (§11.1): párrafos, encabezados ## y listas con
//  viñetas; inline (negritas, código, enlaces) vía AttributedString. Sin dependencias
//  externas.
//

import SwiftUI

struct MarkdownText: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                block.view
            }
        }
    }

    private enum Block {
        case heading(String)
        case bullet(String)
        case paragraph(String)

        @ViewBuilder var view: some View {
            switch self {
            case .heading(let s):
                MarkdownText.inline(s).font(.body(15, weight: .semibold))
            case .bullet(let s):
                HStack(alignment: .top, spacing: 6) {
                    Text("•").foregroundStyle(Color.mutedForeground)
                    MarkdownText.inline(s).font(.body(15))
                }
            case .paragraph(let s):
                MarkdownText.inline(s).font(.body(15))
            }
        }
    }

    private var blocks: [Block] {
        markdown
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { line in
                if line.hasPrefix("## ") { return .heading(String(line.dropFirst(3))) }
                if line.hasPrefix("# ") { return .heading(String(line.dropFirst(2))) }
                if line.hasPrefix("- ") || line.hasPrefix("* ") { return .bullet(String(line.dropFirst(2))) }
                return .paragraph(line)
            }
    }

    /// Render inline preservando negritas/código/enlaces; fallback a texto plano.
    static func inline(_ s: String) -> Text {
        if let attr = try? AttributedString(
            markdown: s,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attr)
        }
        return Text(s)
    }
}
