//
//  ExpenseEditor.swift
//  Fuel Log
//
//  Add or edit one expense: what it was for, how much, when, and whether it
//  comes back every month or year. Saves straight into the vehicle's context.
//

import SwiftUI
import CoreData
import FuelLogShared

struct ExpenseEditor: View {
    @Environment(\.dismiss) private var dismiss

    let vehicle: Vehicle
    /// nil when adding.
    let expense: VehicleExpense?

    @State private var category: ExpenseCategory
    @State private var name: String
    @State private var amountText: String
    @State private var date: Date
    @State private var repeats: ExpenseRepeat?
    @State private var hasEnd: Bool
    @State private var endDate: Date
    @State private var odometerText: String
    @State private var notes: String
    @State private var attachment: PhotoAttachment
    @State private var confirmingDelete = false
    @State private var askingWhichPayments = false

    init(vehicle: Vehicle, expense: VehicleExpense?) {
        self.vehicle = vehicle
        self.expense = expense
        _category = State(initialValue: expense?.category ?? .parking)
        _name = State(initialValue: expense?.name ?? "")
        _amountText = State(initialValue: expense.map { $0.amount.formatted(.number.grouping(.never).precision(.fractionLength(0...2))) } ?? "")
        _date = State(initialValue: expense?.date ?? .now)
        _repeats = State(initialValue: expense?.repeats)
        _hasEnd = State(initialValue: expense?.repeatEndDate != nil)
        _endDate = State(initialValue: expense?.repeatEndDate ?? (Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now))
        _odometerText = State(initialValue: expense.flatMap { vehicle.dashboardOdometer($0.odometer, on: $0.date) }?.odometerString ?? "")
        _notes = State(initialValue: expense?.notes ?? "")
        _attachment = State(initialValue: PhotoAttachment(data: expense?.receiptData, pdf: expense?.pdfData))
    }

    private var isNew: Bool { expense == nil }
    private var amount: Double? { Double(amountText.decimalNormalized).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $category) {
                        ForEach(ExpenseCategory.allCases) { category in
                            Label(category.displayName, systemImage: category.icon).tag(category)
                        }
                    }
                    TextField("Name", text: $name, prompt: Text(category.displayName))
                        .textInputAutocapitalization(.words)
                    FormTextField(title: "Amount (\(vehicle.currencyRaw))", placeholder: "0.00", text: $amountText, keyboardType: .decimalPad)
                    DatePicker(repeats == nil ? "Date" : "First Payment", selection: $date, displayedComponents: .date)
                } footer: {
                    Text("The name is optional; the type is used when it is blank.")
                }
                Section {
                    Picker("Repeats", selection: $repeats) {
                        Text("Never").tag(nil as ExpenseRepeat?)
                        ForEach(ExpenseRepeat.allCases) { Text($0.displayName).tag($0 as ExpenseRepeat?) }
                    }
                    if repeats != nil {
                        Toggle("Ends", isOn: $hasEnd)
                        if hasEnd {
                            DatePicker("Last Day", selection: $endDate, in: date..., displayedComponents: .date)
                        }
                    }
                } footer: {
                    if repeats != nil {
                        Text("Each payment is counted on its day. Nothing to log again.")
                    }
                }
                Section {
                    FormTextField(title: "Odometer (\(vehicle.odometerUnit.displayName))", placeholder: "Optional", text: $odometerText, keyboardType: .decimalPad)
                }
                PhotoAttachmentSection(
                    attachment: attachment,
                    title: "Receipt",
                    scanTitle: "Scan Receipt",
                    footer: "Stored with the expense and synced with iCloud.",
                    photoLabel: "Receipt photo",
                    recordTitle: name.isEmpty ? category.displayName : name
                )
                Section("Notes") {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
                if !isNew {
                    Section {
                        Button("Delete Expense", role: .destructive) { confirmingDelete = true }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .formTitle(isNew ? Text("New Expense") : Text("Edit Expense"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if changesPastPayments { askingWhichPayments = true } else { save() } }
                        .disabled(amount == nil)
                }
            }
            .confirmationDialog("Delete this expense?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete Expense", role: .destructive) {
                    if let expense { Self.delete([expense], from: vehicle) }
                    dismiss()
                }
            } message: {
                Text(expense?.repeats == nil ? "This cannot be undone." : "All of its payments go with it, past ones too. To stop it instead, turn on Ends.")
            }
            .confirmationDialog("Which payments does the new amount apply to?", isPresented: $askingWhichPayments, titleVisibility: .visible) {
                Button("Future Payments Only") { saveFutureAmount() }
                Button("All Payments") { save() }
            }
            .photoAttachmentPresentations(attachment, title: name.isEmpty ? category.displayName : name)
        }
    }

    // MARK: Saving

    /// A new price on a repeating cost that has already been paid: ask, since
    /// the payments made so far were at the old one.
    private var changesPastPayments: Bool {
        guard let expense, expense.repeats != nil, expense.repeats == repeats, let amount, amount != expense.amount else { return false }
        return expense.nextPayment() != nil && !expense.paymentDates().isEmpty
    }

    /// Ends the old cost before its next payment and starts one at the new
    /// amount from there, so what was already paid keeps its price.
    private func saveFutureAmount() {
        guard let expense, let amount, let context = vehicle.managedObjectContext,
              let next = expense.nextPayment(),
              let lastDay = Calendar.current.date(byAdding: .day, value: -1, to: next) else { return }
        let created = VehicleExpense(date: next, amount: amount, category: category, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                     notes: notes, repeats: repeats, repeatEndDate: hasEnd ? endDate : nil, receiptData: attachment.storedData, vehicle: vehicle)
        created.pdfData = attachment.pdf
        context.insert(created, alongside: vehicle)
        expense.repeatEndDate = lastDay
        Self.commit(context)
        dismiss()
    }

    private func save() {
        guard let context = vehicle.managedObjectContext, let amount else { dismiss(); return }
        let target: VehicleExpense
        if let expense {
            target = expense
        } else {
            target = VehicleExpense(date: date, amount: amount, category: category, vehicle: vehicle)
            context.insert(target, alongside: vehicle)
        }
        target.category = category
        target.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        target.amount = amount
        target.date = date
        target.repeats = repeats
        target.repeatEndDate = repeats != nil && hasEnd ? endDate : nil
        target.odometer = vehicle.totalOdometer(Double(odometerText.odometerNormalized), on: date)
        target.notes = notes
        target.receiptData = attachment.storedData
        target.pdfData = attachment.pdf
        Self.commit(context)
        dismiss()
    }

    /// Removes expenses and saves; shared with the list's swipe-to-delete.
    static func delete(_ expenses: [VehicleExpense], from vehicle: Vehicle) {
        guard let context = vehicle.managedObjectContext else { return }
        for expense in expenses { context.delete(expense) }
        commit(context)
    }

    private static func commit(_ context: NSManagedObjectContext) {
        do { try context.save() } catch { context.rollback() }
    }
}
