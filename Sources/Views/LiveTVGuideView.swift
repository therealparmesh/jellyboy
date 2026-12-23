import SwiftUI

struct LiveTVGuideView: View {
    private enum LoadState {
        case loading
        case loaded([LiveTVProgram], date: Date)
        case failed(String)
    }

    let channel: MediaItem
    let store: AppStore

    @Environment(GameBoyTheme.self) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @State private var date = Date()
    @State private var reload = 0
    @State private var state: LoadState = .loading

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("TV GUIDE")
                    .font(.pixel(.headline))
                Spacer()
                Button("REFRESH") { reload &+= 1 }
                    .buttonStyle(PixelCompactButtonStyle())
                    .accessibilityLabel("Refresh TV guide")
            }

            VStack(alignment: .leading, spacing: 12) {
                DatePicker("DATE", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .font(.pixel(.caption))
                    .tint(theme.accent)
                    .accessibilityIdentifier("guide.date")
                HStack {
                    Text("TIMES IN \(TimeZone.current.identifier)")
                        .font(.pixel(.caption2))
                    Spacer()
                    if !Calendar.current.isDateInToday(date) {
                        Button("TODAY") { date = .now }
                            .buttonStyle(PixelCompactButtonStyle())
                    }
                }
            }
            .pixelPanel(padding: 12)

            content
        }
        .foregroundStyle(theme.ink)
        .task(id: "\(date)-\(reload)-\(scenePhase)") {
            guard scenePhase == .active else { return }
            let preservesLoaded =
                if case .loaded(let programs, let loadedDate) = state {
                    !programs.isEmpty && Calendar.current.isDate(loadedDate, inSameDayAs: date)
                } else {
                    false
                }
            if !preservesLoaded {
                state = .loading
            }
            do {
                let programs = try await store.programs(for: channel, on: date)
                try Task.checkCancellation()
                state = .loaded(programs, date: date)
            } catch {
                guard !Task.isCancelled else { return }
                if !preservesLoaded {
                    state = .failed(error.localizedDescription)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            PixelStateView(title: "LOADING GUIDE...", detail: "ASKING YOUR SERVER FOR PROGRAMS.", showsProgress: true)
        case .failed(let message):
            PixelStateView(title: "GUIDE COULDN'T LOAD", detail: message, actionTitle: "TRY AGAIN") {
                reload &+= 1
            }
        case .loaded(let programs, _):
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let visible = programs.filter {
                    !Calendar.current.isDateInToday(date) || ($0.end ?? .distantFuture) > context.date
                }
                if visible.isEmpty {
                    PixelStateView(
                        title: "NO PROGRAMS FOUND",
                        detail: "TRY ANOTHER DATE. GUIDE DATA COMES FROM YOUR JELLYFIN SERVER."
                    )
                } else {
                    let nextID =
                        Calendar.current.isDateInToday(date)
                        ? visible.first { ($0.start ?? .distantPast) > context.date }?.id : nil
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(visible) { program in
                            programRow(program, now: context.date, isNext: program.id == nextID)
                        }
                    }
                }
            }
        }
    }

    private func programRow(_ program: LiveTVProgram, now: Date, isNext: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if program.isAiring(at: now) || isNext {
                Text(program.isAiring(at: now) ? "NOW" : "NEXT")
                    .font(.pixel(.caption2))
                    .foregroundStyle(theme.accent)
            }
            Text(program.name.uppercased())
                .font(.pixel(.callout))
            if let start = program.start, let end = program.end {
                Text(
                    "\(start.formatted(date: .omitted, time: .shortened)) - "
                        + end.formatted(date: .omitted, time: .shortened)
                )
                .font(.pixel(.caption))
                .foregroundStyle(theme.accent)
            } else {
                Text("TIME UNAVAILABLE")
                    .font(.pixel(.caption))
                    .foregroundStyle(theme.accent)
            }
            if let overview = program.overview, !overview.isEmpty {
                Text(overview)
                    .font(.pixel(.callout))
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if program.isAiring(at: now) {
                PixelProgressBar(value: program.progress(at: now))
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .pixelPanel()
        .accessibilityElement(children: .combine)
    }
}
