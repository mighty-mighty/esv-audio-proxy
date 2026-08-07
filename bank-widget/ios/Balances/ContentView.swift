import SwiftUI
import WidgetKit

struct ContentView: View {
    @State private var serverURL = Settings.serverURL
    @State private var apiKey = Settings.apiKey
    @State private var accounts: [Account] = []
    @State private var fetchedAt: Date?
    @State private var errorMessage: String?
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            List {
                Section("Server") {
                    TextField("https://your-proxy.up.railway.app", text: $serverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Secret key", text: $apiKey)
                    Button("Save & Test") { saveAndRefresh() }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }

                if !accounts.isEmpty {
                    Section {
                        ForEach(accounts) { account in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(account.name).font(.body)
                                    Text("••\(account.mask) · \(account.subtype)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(account.formattedBalance)
                                    .font(.body.monospacedDigit())
                                    .bold()
                            }
                        }
                    } header: {
                        Text("Accounts")
                    } footer: {
                        if let fetchedAt {
                            Text("Updated \(fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                        }
                    }
                }
            }
            .navigationTitle("Balances")
            .refreshable { await refresh(fresh: true) }
            .overlay { if isLoading { ProgressView() } }
            .task { if Settings.isConfigured { await refresh(fresh: false) } }
        }
    }

    private func saveAndRefresh() {
        Settings.serverURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        Settings.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { await refresh(fresh: true) }
    }

    private func refresh(fresh: Bool) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await BalanceClient.fetchBalances(fresh: fresh)
            accounts = response.accounts
            fetchedAt = response.fetchedDate
            errorMessage = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    ContentView()
}
