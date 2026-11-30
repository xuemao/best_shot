import SwiftUI
import Photos
import BestShotCore

struct HomeView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var review: ReviewViewModel?
    @AppStorage("useStartDate") private var useStartDate = false
    @AppStorage("startDate") private var startDateInterval: Double = Date().timeIntervalSince1970
    @State private var showReview = false
    @State private var permissionAlert: PermissionAlert?
    @State private var lastRun = LastRunInfo.load()

    enum PermissionAlert: Identifiable {
        case denied, limited
        var id: Self { self }
    }

    private var startDate: Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: startDateInterval) },
                set: { startDateInterval = $0.timeIntervalSince1970 })
    }

    private var effectiveStart: Date? {
        useStartDate ? DateFilter.startDate(for: startDate.wrappedValue) : nil
    }

    var body: some View {
        VStack(spacing: 32) {
            Spacer()
            Button {
                Task { await start() }
            } label: {
                Label("Start picking best photos", systemImage: "sparkles")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 18))
            .padding(.horizontal, 32)

            VStack(spacing: 12) {
                Toggle("Only photos since", isOn: $useStartDate)
                if useStartDate {
                    DatePicker("Start date", selection: startDate, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.compact)
                }
            }
            .padding(.horizontal, 40)
            .animation(.default, value: useStartDate)

            if let lastRun {
                Text("Last run: \(lastRun.date.formatted(.dateTime.month(.abbreviated).day())) · \(lastRun.batches) batches · \(Format.bytes(lastRun.bytesFreed)) freed")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .navigationTitle("Best Shot")
        .navigationDestination(isPresented: $showReview) {
            if let review {
                ReviewFlowView(start: review.start, model: review)
            }
        }
        .onChange(of: showReview) { _, shown in
            guard !shown else { return }
            // Back (or "Back to Home"): this is the only place a review session is stopped.
            review?.stop()
            review = nil
            lastRun = LastRunInfo.load()
        }
        .alert(item: $permissionAlert) { kind in
            switch kind {
            case .denied:
                Alert(title: Text("Photo access needed"),
                      message: Text("Best Shot needs access to your photos to find similar shots. Everything stays on your iPhone."),
                      primaryButton: .default(Text("Open Settings")) { PhotoLibraryService.openSettings() },
                      secondaryButton: .cancel())
            case .limited:
                Alert(title: Text("Limited photo access"),
                      message: Text("Only the photos you selected are visible to Best Shot."),
                      primaryButton: .default(Text("Continue")) { openReview() },
                      secondaryButton: .default(Text("Change")) { PhotoLibraryService.presentLimitedLibraryPicker() })
            }
        }
    }

    private func start() async {
        var status = PhotoLibraryService.authorizationStatus
        if status == .notDetermined {
            status = await PhotoLibraryService.requestAuthorization()
        }
        switch status {
        case .authorized: openReview()
        case .limited: permissionAlert = .limited
        default: permissionAlert = .denied
        }
    }

    private func openReview() {
        review?.stop()
        let model = ReviewViewModel(env: env)
        model.start(since: effectiveStart)
        review = model
        showReview = true
    }
}
