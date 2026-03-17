import SwiftUI

// MARK: - LegalView
//
// Inline sheet for Privacy Policy and Terms of Service.
// Replace the body text below once live documents are published.

enum LegalDocument: Identifiable {
    case faq
    case privacy
    case terms

    var id: String { title }

    var title: String {
        switch self {
        case .faq:     return "Help & FAQ"
        case .privacy: return "Privacy Policy"
        case .terms:   return "Terms of Service"
        }
    }

    var iconName: String {
        switch self {
        case .faq:     return "questionmark.circle.fill"
        case .privacy: return "doc.text.fill"
        case .terms:   return "doc.fill"
        }
    }

    var sections: [(heading: String, body: String)] {
        switch self {
        case .faq:
            return [
                (
                    heading: "Co je YKNO?",
                    body: "YKNO je produktivní appka která ti pomáhá se soustředit — ale jinak než klasické timery. Každá session je Journey: vybereš trasu, spustíš ji a pracuješ. Po dokončení vidíš progres, sbíráš odměny a buduješ streak. Focus se stává něčím co chceš dělat, ne něčím co musíš."
                ),
                (
                    heading: "Musím někam jít nebo se pohybovat?",
                    body: "Ne. Journey je simulovaná — mapa se pohybuje, ty zůstáváš kde jsi. U stolu, v kavárně, doma. Pohyb na mapě je vizuální nástroj, ne navigace."
                ),
                (
                    heading: "Jak funguje mapa?",
                    body: "Mapa a navigace slouží k imerzi. Pohybující se trasa navozuje pocit že se něco děje, že postupuješ vpřed — a to přirozeně pomáhá k soustředění. Je to roleplay element který funguje líp než prázdný odpočítávač."
                ),
                (
                    heading: "Co jsou odměny?",
                    body: "Odměny jsou tvůj score za session — číslo v eurech které odráží délku journey, vzdálenost trasy a tvůj aktuální streak. Nejsou to reálné peníze, je to herní mechanika která ti dává pocit že ses posunul. XP pro tvůj focus."
                ),
                (
                    heading: "Co je streak?",
                    body: "Streak počítá dny po sobě kdy jsi dokončil aspoň jednu Journey. Čím delší streak, tím vyšší bonus k odměnám. Přerušíš ho tím že jeden den přeskočíš — pak začíná od nuly."
                ),
                (
                    heading: "Jaký je rozdíl mezi free a premium?",
                    body: "Zdarma: sessions 20–30 minut, až 4 plné odměny denně — pak se odměna postupně snižuje. Premium: sessions 5–90 minut, žádné snižování odměn, širší výběr tras. Obojí přes Apple In-App Purchase, zrušení kdykoliv v iOS Nastavení."
                ),
                (
                    heading: "Je moje poloha ukládána nebo sdílena?",
                    body: "Poloha se používá pouze v moment kdy hledáš trasy — nic se neposílá na žádný server, YKNO žádný nemá. Data zůstávají na tvém zařízení nebo v tvém soukromém iCloud kontejneru pokud máš iCloud zapnutý."
                ),
                (
                    heading: "Appka nenačítá trasy — co s tím?",
                    body: "Zkontroluj připojení k internetu a jestli má YKNO povolení k poloze v Nastavení → Soukromí → Poloha. Pokud problém přetrvává, restartuj appku. Pořád nefunguje? Napiš na support@ykno.app."
                ),
            ]
        case .privacy:
            return [
                (
                    heading: "What we collect",
                    body: "YKNO collects only the data required to provide the service: your Apple ID identifier (to link your account), location while using the app (to find nearby routes), and session statistics (duration, distance, rewards). We do not sell your data to third parties."
                ),
                (
                    heading: "How we use it",
                    body: "Location data is used solely to calculate route options and is never stored beyond the active session. Session statistics are saved on-device (Local Storage) or in your private iCloud container (CloudKit) when iCloud is enabled — no YKNO server ever receives them."
                ),
                (
                    heading: "Analytics",
                    body: "We use TelemetryDeck for anonymous, privacy-preserving analytics. Events contain no personally identifiable information. You can review TelemetryDeck's privacy policy at telemetrydeck.com."
                ),
                (
                    heading: "Your rights",
                    body: "You can delete all your data at any time via Account → Delete Account. This removes local files and attempts to delete your private CloudKit records. For questions or erasure requests contact us at support@ykno.app."
                ),
                (
                    heading: "Changes",
                    body: "We may update this policy. Significant changes will be communicated inside the app. Continued use after notification constitutes acceptance."
                ),
            ]

        case .terms:
            return [
                (
                    heading: "Usage",
                    body: "YKNO is provided for personal focus and navigation purposes. You agree to use the app in compliance with applicable laws and not to misuse, reverse-engineer, or redistribute any part of it."
                ),
                (
                    heading: "Premium subscription",
                    body: "Premium is offered as a monthly or yearly auto-renewing subscription via Apple In-App Purchase. Payment is charged to your Apple ID at confirmation. Subscriptions renew automatically unless cancelled at least 24 hours before the renewal date via your Apple ID settings."
                ),
                (
                    heading: "Limitation of liability",
                    body: "YKNO is provided \"as is\". We are not liable for any damage arising from reliance on route data, navigation suggestions, or any interruption of service. Always follow local traffic laws and use your own judgement while navigating."
                ),
                (
                    heading: "Governing law",
                    body: "These terms are governed by the laws of the Czech Republic. Any dispute shall be resolved in the courts of competent jurisdiction therein."
                ),
                (
                    heading: "Contact",
                    body: "Questions about these terms: support@ykno.app"
                ),
            ]
        }
    }
}

struct LegalView: View {
    let document: LegalDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                DS.bg.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(document.sections, id: \.heading) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(section.heading)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(DS.accent)

                                Text(section.body)
                                    .font(.system(size: 14))
                                    .foregroundColor(DS.labelDim)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Text("Last updated: March 2026")
                            .font(.system(size: 11))
                            .foregroundColor(DS.labelDim.opacity(0.5))
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 8)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                }
            }
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(DS.labelDim)
                            .frame(width: 30, height: 30)
                            .background(DS.separator, in: Circle())
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Preview

#Preview {
    LegalView(document: .privacy)
}
