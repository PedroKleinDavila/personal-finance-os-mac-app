import SwiftUI

struct AppRootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationSplitView {
            SidebarView()
        } detail: {
            ZStack {
                LinearGradient(
                    colors: [Color(nsColor: .windowBackgroundColor), Color.pfoSand.opacity(0.36)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                Group {
                    switch appState.selected {
                    case .dashboard:
                        DashboardView()
                    case .onboarding:
                        OnboardingView()
                    case .accounts:
                        AccountsView()
                    case .imports:
                        ImportsView()
                    case .transactions:
                        TransactionsView()
                    case .budgets:
                        BudgetsView()
                    case .forecast:
                        ForecastView()
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 1120, minHeight: 720)
    }
}

private struct SidebarView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        List(selection: $appState.selected) {
            Section("Workspace") {
                sidebarItem(.dashboard, "Dashboard", "rectangle.3.group")
                sidebarItem(.accounts, "Accounts", "building.columns")
                sidebarItem(.imports, "Imports", "tray.and.arrow.down")
                sidebarItem(.transactions, "Transactions", "list.bullet.rectangle")
                sidebarItem(.budgets, "Budgets", "chart.pie")
                sidebarItem(.forecast, "Forecast", "calendar.badge.clock")
            }

            Section("System") {
                sidebarItem(.onboarding, "Start", "sparkles")
                sidebarItem(.settings, "Settings", "gearshape")
            }
        }
        .navigationTitle("Finance OS")
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text(appState.selectedActiveAccountName)
                    .font(.caption)
                    .fontWeight(.semibold)
                Text(appState.statusMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
    }

    private func sidebarItem(_ destination: AppDestination, _ label: String, _ icon: String) -> some View {
        Label(label, systemImage: icon)
            .tag(destination)
    }
}
