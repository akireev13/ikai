import SwiftUI

struct ChangelogView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var days: [HubChangelogDay] = []
    @State private var loading = true
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
#if os(macOS)
            header
#endif

            Form {
                if days.isEmpty {
                    Section {
                        placeholder
                    }
                    .groupedRow()
                }

                ForEach(days) { day in
                    Section {
                        ChangelogDayRow(entries: day.entries)
                    } header: {
                        Text(verbatim: day.title).appFont(.headline)
                    } footer: {
                        if day.id == days.last?.id {
                            Text("This device has Neron \(AppVersion.text).")
                                .appFont(.footnote)
                        }
                    }
                    .groupedRow()
                }
            }
            .formStyle(.grouped)
#if os(iOS)
            .refreshable {
                await load()
            }
#endif
        }
        .groupedSurface()
        .navigationTitle("What's New")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
#else
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .windowToolbar)
#endif
        .task {
            await load()
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        if let failure {
            Text(failure)
                .appFont(size: 14)
                .foregroundStyle(Color(.systemRed))

            Button(action: retry) {
                Label("Try Again", systemImage: "arrow.clockwise")
            }
        } else if loading {
            HStack {
                Spacer()
                ProgressView()
                    .controlSize(.small)
                Spacer()
            }
            .padding(.vertical, 6)
        } else {
            Text("Nothing here yet")
                .foregroundStyle(Color(.systemGray))
        }
    }

    private func retry() {
        failure = nil
        loading = true
        Task {
            await load()
        }
    }

    private func load() async {
        defer {
            loading = false
        }
        guard let client = AccountStore.shared.client else { return }
        do {
            days = try await client.changelog().days
            failure = nil
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            AccountStore.shared.handle(error)
            failure = error.localizedDescription
        }
    }

#if os(macOS)
    private var header: some View {
        ZStack {
            HStack {
                Button(action: { dismiss() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Settings")
                    }
                    .appFont(size: 16)
                    .foregroundStyle(Color(.label))
                }

                Spacer()
            }

            HStack {
                Spacer()
                Text("What's New")
                    .appFont(size: 16)
                    .fontWeight(.medium)
                    .foregroundStyle(Color(.label))
                Spacer()
            }
        }
        .padding()
    }
#endif
}

private struct ChangelogDayRow: View {
    let entries: [HubChangelogEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                if index > 0 {
                    Divider()
                        .overlay(Palette.border)
                }

                ChangelogRow(entry: entry)
            }
        }
        .padding(.vertical, 6)
    }
}

private struct ChangelogRow: View {
    let entry: HubChangelogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: entry.title)
                    .appFont(size: 16, weight: .semibold)
                    .foregroundStyle(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let version = entry.version {
                    Text(verbatim: version)
                        .appFont(size: 13)
                        .monospacedDigit()
                        .foregroundStyle(Palette.secondaryText)
                        .accessibilityLabel(Text("Version \(version)"))
                }
            }

            Text(verbatim: entry.text)
                .appFont(size: 15)
                .lineSpacing(2)
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

private extension HubChangelogDay {
    static let parser: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    var title: String {
        guard let day = Self.parser.date(from: date) else { return date }
        let style = Date.FormatStyle.dateTime.day().month(.wide).locale(AppLanguage.locale)
        return day.formatted(Calendar.current.isDate(day, equalTo: Date(), toGranularity: .year) ? style : style.year())
    }
}
