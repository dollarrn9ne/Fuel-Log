//
//  PhotoAttachment.swift
//  Fuel Log
//
//  One photo and one PDF kept with a record: scanned, picked or dropped,
//  shown full screen, and removed. Shared by the document and expense editors.
//

import SwiftUI
import PhotosUI

@MainActor @Observable
final class PhotoAttachment {
    var photo: UIImage?
    var pdf: Data?
    var pickerItem: PhotosPickerItem?
    var isScanning = false
    var isTargetingDrop = false
    var showingScannerUnavailable = false
    var showingPhoto = false

    init(data: Data?, pdf: Data?) {
        self.pdf = pdf
        photo = data.flatMap(UIImage.init(data:))
    }

    /// Photos arrive at full camera resolution; a long edge of 1600 px keeps
    /// text legible and the CloudKit asset small.
    var storedData: Data? {
        photo.map { Self.downscaled($0, maxDimension: 1600) }?.jpegData(compressionQuality: 0.7)
    }

    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first, provider.canLoadObject(ofClass: UIImage.self) else { return false }
        _ = provider.loadObject(ofClass: UIImage.self) { image, _ in
            guard let image = image as? UIImage else { return }
            DispatchQueue.main.async { self.photo = image }
        }
        return true
    }

    /// Scales the image down so its longer side is at most `maxDimension`
    /// points; smaller images come back unchanged.
    static func downscaled(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let scale = maxDimension / longest
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// A form section: the photo with a remove button once there is one,
/// otherwise scan and pick rows; both take a drop. Pair it with
/// `photoAttachmentPresentations` on the form around it - a presentation on
/// a `Section` is copied onto every row.
struct PhotoAttachmentSection: View {
    @Bindable var attachment: PhotoAttachment
    let title: LocalizedStringKey
    let scanTitle: LocalizedStringKey
    let footer: LocalizedStringKey
    let photoLabel: LocalizedStringKey
    let recordTitle: String

    var body: some View {
        Section {
            if let photo = attachment.photo {
                ZStack(alignment: .topTrailing) {
                    Button { attachment.showingPhoto = true } label: {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(photoLabel)
                    .accessibilityHint("Shows it full screen")

                    Button { attachment.photo = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(.red)
                            .background(Color(.systemBackground).clipShape(Circle()))
                            .padding(8)
                    }
                    .accessibilityLabel("Remove Photo")
                }
                .onDrop(of: [.image], isTargeted: $attachment.isTargetingDrop) { attachment.handleDrop($0) }
            } else {
                VStack(spacing: 12) {
                    Button {
                        #if targetEnvironment(simulator)
                        attachment.showingScannerUnavailable = true
                        #else
                        attachment.isScanning = true
                        #endif
                    } label: {
                        row(scanTitle, icon: "doc.viewfinder")
                    }
                    .buttonStyle(.plain)
                    .iPhoneOnly()
                    Divider().iPhoneOnly()
                    PhotosPicker(selection: $attachment.pickerItem, matching: .images, photoLibrary: .shared()) {
                        row("Choose Photo", icon: "photo.on.rectangle")
                    }
                    .buttonStyle(.plain)
                }
                .onDrop(of: [.image], isTargeted: $attachment.isTargetingDrop) { attachment.handleDrop($0) }
            }
            PDFAttachmentRow(pdf: $attachment.pdf, title: recordTitle)
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
        .listRowBackground(attachment.isTargetingDrop ? Color.accentColor.opacity(0.15) : Color(uiColor: .secondarySystemGroupedBackground))
    }

    private func row(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack {
            Image(systemName: icon).font(.title2).attachmentIconColumn()
            Text(title).fontWeight(.semibold)
            Spacer()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

extension View {
    /// The scanner, the full-screen photo and the picker's result, for a form
    /// holding a `PhotoAttachmentSection`.
    func photoAttachmentPresentations(_ attachment: PhotoAttachment, title: String) -> some View {
        modifier(PhotoAttachmentPresentations(attachment: attachment, title: title))
    }
}

private struct PhotoAttachmentPresentations: ViewModifier {
    @Bindable var attachment: PhotoAttachment
    let title: String

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $attachment.isScanning) {
                DocumentScanner(scannedImage: $attachment.photo)
                    .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $attachment.showingPhoto) {
                if let photo = attachment.photo { AttachedPhotoViewer(image: photo, title: title) }
            }
            .alert("Scanner Unavailable", isPresented: $attachment.showingScannerUnavailable) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Document scanning requires a physical device with a camera. It isn't available in the Simulator.")
            }
            .onChange(of: attachment.pickerItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        attachment.photo = image
                    }
                    attachment.pickerItem = nil
                }
            }
    }
}

/// The photo on its own, with a Done button.
private struct AttachedPhotoViewer: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    let title: String

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .containerRelativeFrame([.horizontal, .vertical])
                    .accessibilityLabel(Text(verbatim: title))
            }
            .background(Color(.systemBackground))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
