//
//  VehicleDocumentEditor.swift
//  Fuel Log
//
//  Add or edit one vehicle document from Settings > Documents: what it is,
//  when it expires, how far ahead to be reminded, notes, and a photo of the
//  document itself (scanned or picked). Saves straight into the vehicle's
//  context and refreshes the reminders, like the other Settings editors.
//

import SwiftUI
import PhotosUI
import CoreData
import FuelLogShared

struct VehicleDocumentEditor: View {
    @Environment(\.dismiss) private var dismiss

    let vehicle: Vehicle
    /// nil when adding.
    let document: VehicleDocument?

    @State private var kind: DocumentKind
    @State private var name: String
    @State private var expiryDate: Date
    @State private var reminderDays: Int
    @State private var notes: String
    @State private var photo: UIImage?
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var isScanning = false
    @State private var isTargetingDrop = false
    @State private var showingScannerUnavailable = false
    @State private var showingPhoto = false
    @State private var confirmingDelete = false

    /// Reminder windows on offer. A stored value outside this list (an
    /// older build, a synced device) is shown as its own row so it isn't
    /// silently changed.
    static let reminderChoices = [7, 14, 30, 60, 90]

    init(vehicle: Vehicle, document: VehicleDocument?) {
        self.vehicle = vehicle
        self.document = document
        _kind = State(initialValue: document?.kind ?? .insurance)
        _name = State(initialValue: document?.name ?? "")
        // A year out is the common renewal; the picker is right there.
        _expiryDate = State(initialValue: document?.expiryDate ?? (Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now))
        _reminderDays = State(initialValue: document.map { Int($0.reminderDays) } ?? 30)
        _notes = State(initialValue: document?.notes ?? "")
        _photo = State(initialValue: document?.photoData.flatMap(UIImage.init(data:)))
    }

    private var isNew: Bool { document == nil }

    private var reminderOptions: [Int] {
        Self.reminderChoices.contains(reminderDays) ? Self.reminderChoices : (Self.reminderChoices + [reminderDays]).sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(DocumentKind.allCases) { kind in
                            Label(kind.displayName, systemImage: kind.icon).tag(kind)
                        }
                    }
                    TextField("Name", text: $name, prompt: Text(kind.displayName))
                        .textInputAutocapitalization(.words)
                    DatePicker("Expires", selection: $expiryDate, displayedComponents: .date)
                } footer: {
                    Text("The name is optional; the type is used when it is blank.")
                }
                Section {
                    Picker("Remind Me", selection: $reminderDays) {
                        ForEach(reminderOptions, id: \.self) { days in
                            Text(Self.reminderLabel(days)).tag(days)
                        }
                    }
                } footer: {
                    Text("Also marks the document on the dashboard from then on, and again on the day it expires.")
                }
                photoSection
                Section("Notes") {
                    TextField("Policy number, provider, where the original is…", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
                if !isNew {
                    Section {
                        Button("Delete Document", role: .destructive) { confirmingDelete = true }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(isNew ? Text("New Document") : Text("Edit Document"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .confirmationDialog("Delete this document?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete Document", role: .destructive) {
                    if let document { Self.delete([document], from: vehicle) }
                    dismiss()
                }
            } message: {
                Text("Its photo and reminders go with it. This cannot be undone.")
            }
            .fullScreenCover(isPresented: $isScanning) {
                DocumentScanner(scannedImage: $photo)
                    .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showingPhoto) {
                if let photo { DocumentPhotoViewer(image: photo, title: name.isEmpty ? kind.displayName : name) }
            }
            .alert("Scanner Unavailable", isPresented: $showingScannerUnavailable) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Document scanning requires a physical device with a camera. It isn't available in the Simulator.")
            }
            .onChange(of: photoPickerItem) { _, newItem in
                Task {
                    if let data = try? await newItem?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        await MainActor.run { photo = image }
                    }
                    photoPickerItem = nil
                }
            }
        }
    }

    // MARK: Photo

    /// The receipt section's layout: a preview with a remove button once
    /// there is a photo, otherwise scan and pick rows; both take a drop.
    @ViewBuilder private var photoSection: some View {
        Section {
            if let photo {
                ZStack(alignment: .topTrailing) {
                    Button { showingPhoto = true } label: {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Document photo")
                    .accessibilityHint("Shows it full screen")

                    Button { self.photo = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(.red)
                            .background(Color(.systemBackground).clipShape(Circle()))
                            .padding(8)
                    }
                    .accessibilityLabel("Remove Photo")
                }
                .onDrop(of: [.image], isTargeted: $isTargetingDrop) { handleDrop($0) }
            } else {
                VStack(spacing: 12) {
                    Button {
                        #if targetEnvironment(simulator)
                        showingScannerUnavailable = true
                        #else
                        isScanning = true
                        #endif
                    } label: {
                        HStack {
                            Image(systemName: "doc.viewfinder").font(.title2)
                            Text("Scan Document").fontWeight(.semibold)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .iPhoneOnly()
                    Divider().iPhoneOnly()
                    PhotosPicker(selection: $photoPickerItem, matching: .images, photoLibrary: .shared()) {
                        HStack {
                            Image(systemName: "photo.on.rectangle").font(.title2)
                            Text("Choose Photo").fontWeight(.semibold)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onDrop(of: [.image], isTargeted: $isTargetingDrop) { handleDrop($0) }
            }
        } header: {
            Text("Photo")
        } footer: {
            Text("Stored with the document and synced with iCloud, so the policy or certificate is on hand when you need it.")
        }
        .listRowBackground(isTargetingDrop ? Color.accentColor.opacity(0.15) : Color(uiColor: .secondarySystemGroupedBackground))
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first, provider.canLoadObject(ofClass: UIImage.self) else { return false }
        _ = provider.loadObject(ofClass: UIImage.self) { image, _ in
            guard let image = image as? UIImage else { return }
            DispatchQueue.main.async { photo = image }
        }
        return true
    }

    // MARK: Saving

    static func reminderLabel(_ days: Int) -> String {
        switch days {
        case 7: return String(localized: "1 week before")
        case 14: return String(localized: "2 weeks before")
        case 30: return String(localized: "1 month before")
        case 60: return String(localized: "2 months before")
        case 90: return String(localized: "3 months before")
        default: return String(localized: "\(days) days before")
        }
    }

    private func save() {
        guard let context = vehicle.managedObjectContext else { dismiss(); return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Documents are photographed at full camera resolution; a long
        // edge of 1600 px keeps text legible and the CloudKit asset small.
        let photoData = photo.map { Self.downscaled($0, maxDimension: 1600) }?.jpegData(compressionQuality: 0.7)
        if let document {
            document.kind = kind
            document.name = trimmedName
            document.expiryDate = expiryDate
            document.reminderDays = Int64(reminderDays)
            document.notes = notes
            document.photoData = photoData
        } else {
            let created = VehicleDocument(kind: kind, name: trimmedName, expiryDate: expiryDate, notes: notes, reminderDays: reminderDays, photoData: photoData, vehicle: vehicle)
            context.insert(created, alongside: vehicle)
        }
        Self.commit(context, for: vehicle)
        dismiss()
    }

    /// Removes documents and saves; shared with the list's swipe-to-delete.
    static func delete(_ documents: [VehicleDocument], from vehicle: Vehicle) {
        guard let context = vehicle.managedObjectContext else { return }
        for document in documents { context.delete(document) }
        commit(context, for: vehicle)
    }

    private static func commit(_ context: NSManagedObjectContext, for vehicle: Vehicle) {
        do {
            try context.save()
        } catch {
            context.rollback()
            return
        }
        if UserDefaults.standard.bool(forKey: "smartRemindersEnabled") {
            SmartRemindersManager.shared.updateReminders(for: vehicle)
        }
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

/// The document photo on its own, pinch-zoomable, with a Done button.
private struct DocumentPhotoViewer: View {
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
                    .accessibilityLabel("Document photo")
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
