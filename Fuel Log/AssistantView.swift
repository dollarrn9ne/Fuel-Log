//
//  AssistantView.swift
//  Fuel Log
//
//  The Ask Fuel Log screen: a short chat with the on-device assistant
//  (see FuelLogAssistant). Reached from Settings and the vehicle menu.
//

import SwiftUI

@available(iOS 26.0, *)
struct AssistantView: View {
    private var assistant: FuelLogAssistant { FuelLogAssistant.shared }
    @State private var draft = ""
    @State private var showingHistory = false
    @FocusState private var composerFocused: Bool
    @Environment(\.dismiss) private var dismiss
    /// Shows a Done button when presented as a sheet rather than pushed.
    var showsDoneButton = false

    var body: some View {
        Group {
            if let reason = FuelLogAssistant.unavailableMessage {
                ContentUnavailableView {
                    Label("Ask Fuel Log", systemImage: "apple.intelligence")
                } description: {
                    Text(reason)
                }
            } else {
                conversation
            }
        }
        .navigationTitle("Ask Fuel Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Previous Chats", systemImage: "clock.arrow.circlepath") { showingHistory = true }
                    .disabled(assistant.conversations.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Chat", systemImage: "square.and.pencil") { assistant.startNewConversation() }
                    .disabled(assistant.isResponding || assistant.messages.isEmpty)
            }
            if showsDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showingHistory) {
            NavigationStack { ConversationHistoryView() }
        }
        .task { assistant.prewarm() }
    }

    private var conversation: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if assistant.messages.isEmpty {
                            intro
                        }
                        ForEach(assistant.messages) { message in
                            bubble(for: message).id(message.id)
                        }
                    }
                    .padding()
                }
                .onChange(of: assistant.messages.last?.text) {
                    if let last = assistant.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            Divider()
            composer
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Ask about your fuel, charging and service history. Answers come from your own log and stay on this device.", systemImage: "apple.intelligence")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(FuelLogAssistant.suggestedQuestions, id: \.self) { question in
                Button {
                    send(question)
                } label: {
                    Text(question)
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func bubble(for message: FuelLogAssistant.Message) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(.white)
            }
        case .assistant:
            HStack(alignment: .top) {
                if message.text.isEmpty {
                    ProgressView()
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .accessibilityLabel("Fuel Log is thinking")
                } else {
                    Text(message.text)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .textSelection(.enabled)
                }
                Spacer(minLength: 40)
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("Ask a question", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .focused($composerFocused)
                .onSubmit { send(draft) }
            Button {
                send(draft)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
            }
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || assistant.isResponding)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        draft = ""
        Task { await assistant.ask(question) }
    }
}


/// Saved chats, newest first. Tap one to continue it; swipe to delete.
@available(iOS 26.0, *)
struct ConversationHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    private var assistant: FuelLogAssistant { FuelLogAssistant.shared }

    var body: some View {
        Group {
            if assistant.conversations.isEmpty {
                ContentUnavailableView("No previous chats yet.", systemImage: "clock.arrow.circlepath")
            } else {
                List {
                    ForEach(assistant.conversations) { conversation in
                        Button {
                            assistant.open(conversation)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(conversation.title)
                                    .font(.body)
                                    .lineLimit(2)
                                    .foregroundStyle(.primary)
                                Text("\(conversation.updatedAt.formatted(.relative(presentation: .named))) · \(conversation.messages.count / 2) questions")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .macContextMenu {
                            Button(role: .destructive) { assistant.delete(conversation) } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                    .onDelete { offsets in
                        for conversation in offsets.map({ assistant.conversations[$0] }) { assistant.delete(conversation) }
                    }
                }
            }
        }
        .navigationTitle("Previous Chats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }
}
