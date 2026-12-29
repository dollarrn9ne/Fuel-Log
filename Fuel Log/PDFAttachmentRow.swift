//
//  PDFAttachmentRow.swift
//  Fuel Log
//
//  A form row that keeps one PDF with a record: an emailed invoice, a
//  policy. Opens in the system's own viewer, which can share and print it.
//

import SwiftUI
import PDFKit
import QuickLook
import UniformTypeIdentifiers

struct PDFAttachmentRow: View {
    @Binding var pdf: Data?
    /// Used as the file's name in the viewer and when it is shared.
    let title: String
    var isEditable = true

    @State private var isImporting = false
    @State private var previewURL: URL?
    @State private var problem: Problem?

    private enum Problem: Identifiable {
        case unreadable, tooLarge
        var id: Self { self }
    }

    /// Every record travels through iCloud; a scan far beyond this is a
    /// whole manual, not a receipt.
    private static let maximumBytes = 15_000_000

    var body: some View {
        HStack(spacing: 12) {
            if let pdf {
                Button { open(pdf) } label: {
                    HStack(spacing: 12) {
                        PDFThumbnail(data: pdf)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("PDF").fontWeight(.semibold)
                            Text(ByteCountFormatStyle(style: .file).format(Int64(pdf.count)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the PDF")
                if isEditable {
                    Button { self.pdf = nil } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.red)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove PDF")
                }
            } else {
                Button { isImporting = true } label: {
                    HStack {
                        Image(systemName: "doc.badge.plus").font(.title2).attachmentIconColumn()
                        Text("Attach PDF").fontWeight(.semibold)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.pdf]) { load($0) }
        .quickLookPreview($previewURL)
        .alert("Couldn't Attach the PDF", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }), presenting: problem) { _ in
            Button("OK", role: .cancel) {}
        } message: { problem in
            switch problem {
            case .unreadable: Text("The file couldn't be read.")
            case .tooLarge: Text("Choose a file smaller than 15 MB.")
            }
        }
    }

    private func load(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), PDFDocument(data: data) != nil else { problem = .unreadable; return }
        guard data.count <= Self.maximumBytes else { problem = .tooLarge; return }
        pdf = data
    }

    /// The viewer opens files, not data, so it gets a temporary copy.
    private func open(_ data: Data) {
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name.isEmpty ? "Receipt" : name).appendingPathExtension("pdf")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            previewURL = url
        } catch {
            problem = .unreadable
        }
    }
}

extension View {
    /// One width for the scan, photo and PDF icons, so their labels line up.
    func attachmentIconColumn() -> some View { modifier(AttachmentIconColumn()) }
}

private struct AttachmentIconColumn: ViewModifier {
    @ScaledMetric(relativeTo: .title2) private var width: CGFloat = 32
    func body(content: Content) -> some View { content.frame(width: width) }
}

/// The first page, small.
private struct PDFThumbnail: View {
    let data: Data
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "doc.richtext").font(.title2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 40, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .accessibilityHidden(true)
        .task(id: data) {
            image = PDFDocument(data: data)?.page(at: 0)?.thumbnail(of: CGSize(width: 120, height: 156), for: .cropBox)
        }
    }
}
