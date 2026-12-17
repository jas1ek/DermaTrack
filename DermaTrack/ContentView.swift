
//
//  ContentView.swift
//  DermaTrack
//
//  Created by Jan Bobrzyk and Julia Marek on 09/10/2026.
//

import SwiftUI

struct ContentView: View {

    // MARK: - Dane aplikacji

    @StateObject private var lesionService = LesionService()

    @EnvironmentObject private var privacyGate: AppPrivacyGate
    @Environment(\.scenePhase) private var scenePhase

    // MARK: - Deep linki

    @State private var hasLoadedLesions = false
    @State private var pendingLesionID: UUID?
    @State private var presentedLesion: LinkedLesion?
    @State private var showLinkError = false
    @State private var linkErrorMessage = ""

    var body: some View {
        mainTabView
            .environmentObject(lesionService)
            .task {
                await lesionService.refresh()
                hasLoadedLesions = true
                openPendingLesionIfAllowed()
            }
            .onDisappear { lesionService.clearSession() }
            .onOpenURL { url in handleDeepLink(url) }
            .onChange(of: privacyGate.isBlocked) { _, blocked in
                if !blocked { openPendingLesionIfAllowed() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { openPendingLesionIfAllowed() }
            }
            .onChange(of: lesionService.isLoading) { _, loading in
                if !loading { openPendingLesionIfAllowed() }
            }
            .sheet(item: $presentedLesion) { linkedLesion in
                NavigationStack {
                    LesionDetailView(lesionID: linkedLesion.id)
                        .environmentObject(lesionService)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Zamknij") { presentedLesion = nil }
                            }
                        }
                }
            }
            .alert("Nie można otworzyć linku", isPresented: $showLinkError) {
                Button("OK", role: .cancel) {}
            } message: { Text(linkErrorMessage) }
    }

    // MARK: - Zakładki

    private var mainTabView: some View {
        TabView {

            HomeView()
                .tabItem {
                    Label("Start", systemImage: "house")
                }

            LesionsListView()
                .tabItem {
                    Label("Znamiona", systemImage: "list.bullet")
                }

            BodyMapView()
                .tabItem {
                    Label("Mapa ciała", systemImage: "figure.stand")
                }

            NavigationStack {
                ClinicsMapView()
            }
            .tabItem {
                Label("Gabinety", systemImage: "cross.case")
            }

            SettingsView()
                .tabItem {
                    Label("Ustawienia", systemImage: "gearshape")
                }
        }
        .tint(.teal)
    }

    // MARK: - Obsługa deep linków

    private func handleDeepLink(_ url: URL) {
        if url.scheme?.lowercased() == "dermatrack",
           url.host?.lowercased() == "reset-password" { return }
        guard let destination = DeepLinkRouter.parse(url) else {
            pendingLesionID = nil
            showLinkError = true
            linkErrorMessage = "Nieprawidłowy adres linku."
            return
        }

        switch destination {
        case .lesion(let id):
            pendingLesionID = id
            openPendingLesionIfAllowed()
        }
    }

    private func openPendingLesionIfAllowed() {

        // Nie pokazujemy danych przy aktywnej blokadzie.
        guard !privacyGate.isBlocked, scenePhase == .active,
              hasLoadedLesions, !lesionService.isLoading else {
            return
        }

        guard let id = pendingLesionID else {
            return
        }

        // Wersja lokalna: sprawdzamy, czy znamię
        // istnieje w bieżącej dokumentacji.
        guard lesionService.lesions.contains(
            where: { $0.id == id }
        ) else {
            pendingLesionID = nil
            showLinkError = true
            linkErrorMessage =
                "Nie znaleziono wskazanego znamienia."
            return
        }

        pendingLesionID = nil
        presentedLesion = LinkedLesion(id: id)
    }
}

// MARK: - Identyfikator prezentowanego znamienia

private struct LinkedLesion: Identifiable {
    let id: UUID
}

#Preview {
    ContentView().environmentObject(AppPrivacyGate())
}
