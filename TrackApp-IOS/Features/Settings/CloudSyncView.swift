//
//  CloudSyncView.swift
//  TrackApp-IOS
//
//  Ajustes › Supabase: iniciar sesión, ver la última sincronización y forzarla.
//

import SwiftUI
import SwiftData

struct CloudSyncView: View {
    @Environment(\.modelContext) private var context
    @State private var sync = CloudSync.shared
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                Text("Copia de comidas, piel, suplementos, entrenos, analíticas, peso, medidas, sueño y medicación en tu base de datos de Supabase, para consultarla desde cualquier chat. Se sube sola al abrir y al cerrar la app, y de vez en cuando en segundo plano.")
                    .font(.body(14))
                    .foregroundStyle(Color.mutedForeground)

                if !sync.isConfigured {
                    Pill(text: "Falta Resources/Supabase.json en esta compilación.", color: .destructive)
                } else if sync.isSignedIn {
                    statusSection
                } else {
                    loginSection
                }
                if let message {
                    Pill(text: message, color: failed ? .destructive : .brand)
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .navigationTitle("Supabase")
        .navigationBarTitleDisplayMode(.large)
    }

    // MARK: - Con sesión

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Sincronización")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    statusRow("Cuenta", sync.email ?? "")
                    statusRow("Última", sync.isSyncing ? "Sincronizando…" : sync.lastSyncAt.map(ago) ?? "Nunca")
                    if let error = sync.lastError {
                        Text(error).font(.body(11)).foregroundStyle(Color.destructive)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Button(sync.isSyncing ? "Sincronizando…" : "Forzar sincronización") {
                Task { await sync.sync(context: context, full: true) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(sync.isSyncing)
            Text("Vuelve a subir todo, también lo que ya estaba. Úsalo si cambiaste algo a mano en Supabase.")
                .font(.body(11)).foregroundStyle(Color.mutedForeground)

            Button("Elegir medicamentos de Salud") {
                Task { await sync.chooseMedications(context: context) }
            }
            .buttonStyle(SecondaryButtonStyle())

            Button("Cerrar sesión", role: .destructive) {
                Task { await sync.signOut() }
            }
            .font(.body(14, weight: .medium))
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Sin sesión

    private var loginSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Cuenta de Supabase")
            field(TextField("Correo", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.username))
            field(SecureField("Contraseña", text: $password)
                .textContentType(.password))
            Button(busy ? "Entrando…" : "Entrar") { run { try await sync.signIn(email: email, password: password, context: context) } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy || email.isEmpty || password.isEmpty)
            Button("Crear cuenta") {
                run {
                    try await sync.signUp(email: email, password: password)
                    message = "Cuenta creada. Abre el correo de Supabase y pulsa el enlace (la página que se abre dará error: es normal). Después vuelve y pulsa Entrar."
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(busy || email.isEmpty || password.count < 6)
        }
    }

    private func field(_ content: some View) -> some View {
        content
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .padding(12)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
    }

    private func run(_ action: @escaping () async throws -> Void) {
        busy = true
        message = nil
        Task {
            do {
                try await action()
                failed = false
            } catch {
                message = error.localizedDescription
                failed = true
            }
            busy = false
        }
    }

    private func ago(_ date: Date) -> String {
        Date().timeIntervalSince(date) < 60 ? "Hace un momento" : Fmt.relative(date)
    }

    private func statusRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.body(14)).foregroundStyle(Color.mutedForeground)
            Spacer(minLength: 8)
            Text(value).font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
                .lineLimit(1).truncationMode(.middle)
        }
    }
}
