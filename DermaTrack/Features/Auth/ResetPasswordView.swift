//
//  ResetPasswordView.swift
//  DermaTrack
//
//  Created by Julia Marek on 29/11/2026.
//


import SwiftUI

struct ResetPasswordView: View {

    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isLoading = false
    @State private var message = ""
    @State private var passwordChanged = false

    var body: some View {
        Form {
            Section {
                SecureField("Nowe hasło", text: $password)
                    .textContentType(.newPassword)

                SecureField("Powtórz nowe hasło", text: $confirmPassword)
                    .textContentType(.newPassword)
            } header: {
                Text("Ustaw nowe hasło")
            } footer: {
                Text("Hasło powinno mieć co najmniej 12 znaków.")
            }

            Section {
                Button {
                    Task {
                        await changePassword()
                    }
                } label: {
                    HStack {
                        if isLoading {
                            ProgressView()
                        }
                        Text("Zapisz nowe hasło")
                    }
                }
                .disabled(
                    isLoading ||
                    passwordChanged ||
                    password.count < 12 ||
                    password != confirmPassword
                )
            }

            if !message.isEmpty {
                Section {
                    Text(message)
                        .foregroundStyle(passwordChanged ? .green : .red)
                }
            }

            if passwordChanged {
                Section {
                    Button("Zamknij") {
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle("Resetowanie hasła")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func changePassword() async {
        isLoading = true
        message = ""
        defer { isLoading = false }

        do {
            try await AuthService.shared.updatePassword(password)
            passwordChanged = true
            message = "Hasło zostało zmienione."
            password = ""
            confirmPassword = ""
        } catch {
            let errorDescription = error.localizedDescription

            print("PASSWORD RESET ERROR: \(errorDescription)")

            message = "Nie udało się zmienić hasła: \(errorDescription)"
        }
    }
}

