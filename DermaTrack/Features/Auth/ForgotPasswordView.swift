//
//  ForgotPasswordView.swift
//  DermaTrack
//
//  Created by Julia Marek on 29/11/2026.
//


import SwiftUI

struct ForgotPasswordView: View {

    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var isLoading = false
    @State private var message = ""
    @State private var emailSent = false

    var body: some View {
        VStack(spacing: 20) {

            Image(systemName: "envelope.badge.shield.half.filled")
                .font(.system(size: 55))
                .foregroundStyle(.blue)

            Text("Resetowanie hasła")
                .font(.title2)
                .bold()

            Text("Podaj adres e-mail przypisany do konta DermaTrack.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            TextField("Adres e-mail", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .disabled(isLoading || emailSent)

            Button("Wyślij link resetujący") {
                Task {
                    await sendResetEmail()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isLoading || emailSent)

            if isLoading {
                ProgressView()
            }

            if !message.isEmpty {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(
                        emailSent ? .green : .red
                    )
                    .multilineTextAlignment(.center)
            }

            Button("Wróć do logowania") {
                dismiss()
            }
            .buttonStyle(.bordered)

            Spacer()
        }
        .padding()
        .navigationTitle("Odzyskiwanie konta")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sendResetEmail() async {
        isLoading = true
        message = ""
        defer { isLoading = false }

        do {
            try await AuthService.shared.sendPasswordReset(
                email: email
            )

            emailSent = true
            message = """
            Jeśli konto istnieje, na podany adres e-mail
            zostanie wysłany link do ustawienia nowego hasła.
            """

        } catch {
            message = "Nie udało się wysłać wiadomości. Spróbuj ponownie później."
        }
    }
}

