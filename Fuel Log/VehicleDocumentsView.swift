//
//  VehicleDocumentsView.swift
//  Fuel Log
//
//  Settings > Expenses & Documents, per active vehicle: the way into its
//  costs, then insurance, registration, inspection and the other paperwork
//  that runs out on a date. Each document row shows
//  when it expires and flags the ones inside their reminder window or past
//  it; tapping opens the editor, which also holds the photo.
//

import SwiftUI
import CoreData
import FuelLogShared

struct VehicleDocumentsView: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)], predicate: NSPredicate(format: "isArchived == NO"))
    private var vehicles: FetchedResults<Vehicle>
    @State private var editing: DocumentEdit?

    /// Which vehicle's document the sheet is editing; nil document = adding.
    private struct DocumentEdit: Identifiable {
        let vehicle: Vehicle
        let document: VehicleDocument?
        var id: String { "\(vehicle.objectID.uriRepresentation().absoluteString)|\(document?.objectID.uriRepresentation().absoluteString ?? "new")" }
    }

    var body: some View {
        List {
            if vehicles.isEmpty {
                Text("No vehicles yet. Add one from the dashboard first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(vehicles.enumerated()), id: \.element.objectID) { index, vehicle in
                VehicleDocumentsSection(vehicle: vehicle, showsExplanation: index == vehicles.count - 1) { document in
                    editing = DocumentEdit(vehicle: vehicle, document: document)
                }
            }
        }
        .navigationTitle("Expenses & Documents")
        .navigationBarTitleDisplayMode(.inline)
        // On the List, never on a Section (see the family-sharing lessons).
        .sheet(item: $editing) { edit in
            VehicleDocumentEditor(vehicle: edit.vehicle, document: edit.document)
        }
    }
}

/// One vehicle: its documents soonest-expiring first, add and swipe-to-delete.
/// Observes the vehicle so a save or a sync redraws the rows.
private struct VehicleDocumentsSection: View {
    @ObservedObject var vehicle: Vehicle
    let showsExplanation: Bool
    let onEdit: (VehicleDocument?) -> Void

    var body: some View {
        let documents = vehicle.documentsByExpiry
        Section {
            NavigationLink { ExpensesView(vehicle: vehicle) } label: {
                LabeledContent {
                    Text(vehicle.expenseCost(in: ReportPeriod.thisYear.dateInterval()).formatted(.currency(code: vehicle.currencyRaw)))
                        .monospacedDigit()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Expenses")
                            Text("This Year").font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "creditcard.fill").foregroundStyle(.orange)
                    }
                }
            }
            ForEach(documents, id: \.objectID) { document in
                Button { onEdit(document) } label: {
                    HStack {
                        DocumentRow(document: document)
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(.primary)
                .accessibilityHint("Edits this document")
                .macContextMenu {
                    Button(role: .destructive) { VehicleDocumentEditor.delete([document], from: vehicle) } label: { Label("Delete", systemImage: "trash") }
                }
            }
            .onDelete { offsets in
                VehicleDocumentEditor.delete(offsets.map { documents[$0] }, from: vehicle)
            }
            Button { onEdit(nil) } label: { Label("Add Document", systemImage: "plus.circle") }
        } header: {
            Text(vehicle.name)
        } footer: {
            if showsExplanation {
                Text("The dashboard flags a document once it is inside its reminder window, and Maintenance Reminders notify you when the window opens and again on the day it expires.")
            }
        }
    }
}

/// Icon, title and expiry line, with the days left (or "Expired") in the
/// level's colour once the document needs attention. Shared with the
/// dashboard card so the two read the same.
struct DocumentRow: View {
    @ObservedObject var document: VehicleDocument
    var showsPhotoBadge = true

    var body: some View {
        let status = document.status()
        let tint = Self.tint(for: status.level)
        HStack(spacing: 12) {
            Image(systemName: document.kind.icon)
                .foregroundStyle(status.needsAttention ? tint : document.kind.color)
                .font(.body)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(document.title)
                    if showsPhotoBadge, document.pdfData != nil {
                        Image(systemName: "doc.text")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Has a PDF")
                    }
                    if showsPhotoBadge, document.photoData != nil {
                        Image(systemName: "photo")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Has a photo")
                    }
                }
                Text(Self.expiryText(for: document.expiryDate, status: status))
                    .font(.caption)
                    .foregroundStyle(status.needsAttention ? tint : .secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func tint(for level: DocumentStatus.Level) -> Color {
        switch level {
        case .valid: return .green
        case .expiringSoon: return .orange
        case .expired: return .red
        }
    }

    /// "Expires 28 Dec 2026" plain while there is time; "Expires today",
    /// "Expires in 12 days" or "Expired 28 Nov 2026" once it matters.
    static func expiryText(for date: Date, status: DocumentStatus) -> String {
        let day = date.formatted(date: .abbreviated, time: .omitted)
        switch status.level {
        case .valid:
            return String(localized: "Expires \(day)")
        case .expiringSoon:
            switch status.daysLeft {
            case 0: return String(localized: "Expires today")
            case 1: return String(localized: "Expires tomorrow")
            default: return String(localized: "Expires in \(status.daysLeft) days")
            }
        case .expired:
            return String(localized: "Expired \(day)")
        }
    }
}

// MARK: - Dashboard card

/// Dashboard card listing the documents that have expired or are about to,
/// in the same neutral card as the budget. Shown only while there is one.
struct DocumentAlertCard: View {
    @ObservedObject var vehicle: Vehicle

    var body: some View {
        let documents = vehicle.documentsNeedingAttention()
        if !documents.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("DOCUMENTS")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(.secondary)
                ForEach(documents, id: \.objectID) { document in
                    DocumentRow(document: document, showsPhotoBadge: false)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}
