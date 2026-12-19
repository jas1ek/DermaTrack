import SwiftUI
import SafariServices

struct EducationView: View {
    @State private var article: EducationArticle?

    var body: some View {
        List {
            Section("Obserwacja zmian") {
                Text("Zwracaj uwagę na nowe znamiona i zmiany w istniejących. Jeśli coś budzi niepokój, skonsultuj się z lekarzem.")
                Text("DermaTrack służy do dokumentowania zmian, nie do stawiania diagnozy.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                ForEach(EducationArticle.allCases) { item in
                    Button { article = item } label: {
                        Label(item.title, systemImage: "book")
                    }
                }
            } header: {
                Text("Materiały zewnętrzne")
            } footer: {
                Text("Źródło: pacjent.gov.pl. Strony otwierają się w systemowej przeglądarce Safari. Aplikacja nie dołącza danych pacjenta do adresów.")
            }
        }
        .navigationTitle("Edukacja")
        .sheet(item: $article) { item in
            EducationSafariView(url: item.url, onClose: { article = nil })
                .ignoresSafeArea()
        }
    }
}

private enum EducationArticle: String, CaseIterable, Identifiable {
    case skinCheck, prevention, symptoms
    var id: String { rawValue }
    var title: String {
        switch self {
        case .skinCheck: return "Samobadanie skóry"
        case .prevention: return "Profilaktyka nowotworów skóry"
        case .symptoms: return "Objawy czerniaka"
        }
    }
    var url: URL {
        switch self {
        case .skinCheck:
            return URL(string: "https://pacjent.gov.pl/aktualnosc/zbadaj-skore-po-lecie")!
        case .prevention:
            return URL(string: "https://onkologia.pacjent.gov.pl/pl/profilaktyka/profilaktyka-nowotworow-skory")!
        case .symptoms:
            return URL(string: "https://onkologia.pacjent.gov.pl/pl/kompendium-chorob-nowotworowych/czerniak/objawy-czerniaka")!
        }
    }
}

private struct EducationSafariView: UIViewControllerRepresentable {
    let url: URL
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onClose: onClose) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .close
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let onClose: () -> Void
        init(onClose: @escaping () -> Void) { self.onClose = onClose }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            onClose()
        }
    }
}
