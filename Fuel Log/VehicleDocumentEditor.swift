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
    @State private var attachment: PhotoAttachment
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
        _attachment = State(initialValue: PhotoAttachment(data: document?.photoData, pdf: document?.pdfData))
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
                PhotoAttachmentSection(
                    attachment: attachment,
                    title: "Photo or PDF",
                    scanTitle: "Scan Document",
                    footer: "Stored with the document and synced with iCloud, so the policy or certificate is on hand when you need it.",
                    photoLabel: "Document photo",
                    recordTitle: name.isEmpty ? kind.displayName : name
                )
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
            .formTitle(isNew ? Text("New Document") : Text("Edit Document"))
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
            .photoAttachmentPresentations(attachment, title: name.isEmpty ? kind.displayName : name)
        }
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
        let photoData = attachment.storedData
        if let document {
            document.kind = kind
            document.name = trimmedName
            document.expiryDate = expiryDate
            document.reminderDays = Int64(reminderDays)
            document.notes = notes
            document.photoData = photoData
            document.pdfData = attachment.pdf
        } else {
            let created = VehicleDocument(kind: kind, name: trimmedName, expiryDate: expiryDate, notes: notes, reminderDays: reminderDays, photoData: photoData, vehicle: vehicle)
            created.pdfData = attachment.pdf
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
}
