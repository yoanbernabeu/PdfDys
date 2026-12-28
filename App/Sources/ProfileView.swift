import PdfDysCore
import SwiftUI

struct ProfileView: View {
    let app: AppModel
    @State private var firstName: String
    @State private var lastName: String
    @State private var className: String
    @FocusState private var isFirstFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(app: AppModel) {
        self.app = app
        _firstName = State(initialValue: app.profile.firstName)
        _lastName = State(initialValue: app.profile.lastName)
        _className = State(initialValue: app.profile.className)
    }

    private var draft: Profile { Profile(firstName: firstName, lastName: lastName, className: className) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Mon profil").font(Theme.font(24, .bold)).foregroundStyle(Theme.ink)
                Text("Pour remplir l'en-tête de tes fiches et nommer les PDF que tu rends. Ces informations restent sur ce Mac.")
                    .font(Theme.font(13)).foregroundStyle(Theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 12) {
                field("Prénom", $firstName).focused($isFirstFocused)
                field("Nom", $lastName)
                field("Classe", $className)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Nom du fichier rendu").font(Theme.font(12)).foregroundStyle(Theme.quiet)
                Text(draft.fileName(title: app.current?.fiche.content.title ?? "Ma fiche", subject: app.current?.fiche.content.subject))
                    .font(Theme.font(13, .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
            }
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Enregistrer") { app.profile = draft; dismiss() }.keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 430)
        .background(Theme.bar)
        .onAppear { isFirstFocused = true }
    }

    private func field(_ title: String, _ value: Binding<String>) -> some View {
        HStack {
            Text(title).font(Theme.font(15)).foregroundStyle(Theme.ink).frame(width: 74, alignment: .leading)
            TextField(title, text: value).labelsHidden().textFieldStyle(.roundedBorder)
                .font(Theme.font(16)).controlSize(.large)
        }
    }
}

/// Propositions pour l'en-tête de la fiche, affichées tant que le texte est vide.
struct ProfileSuggestions: View {
    let app: AppModel
    let model: FicheModel

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(app.profile.suggestions(for: model.field).enumerated()), id: \.element) { index, value in
                chip(value, isFirst: index == 0 && model.field != nil) { model.canvas?.fill(value) }
            }
            if app.profile.isEmpty, model.field != .date {
                chip("Ajouter mon nom et ma classe", isFirst: false) { app.isEditingProfile = true }
            }
        }
        .padding(6)
        .modifier(FloatingBar())
    }

    private func chip(_ title: String, isFirst: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.font(15, .semibold)).lineLimit(1)
                .foregroundStyle(isFirst ? .white : Theme.ink)
                .padding(.horizontal, 16).frame(minWidth: 44, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(isFirst ? Theme.accent : Theme.slot))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .accessibilityLabel("Écrire \(title)")
    }
}
