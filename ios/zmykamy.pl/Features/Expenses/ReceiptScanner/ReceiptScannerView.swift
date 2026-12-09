import PhotosUI
import SwiftUI

/// Full-screen camera that photographs a receipt and hands back what the backend read from it.
/// A receipt photo can also be picked from the library.
struct ReceiptScannerView: View {
    let trip: Trip
    let onScan: (ReceiptScan) -> Void

    @Environment(ExpensesStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.theme) private var theme

    private struct Failure: Equatable {
        let id = UUID()
        let message: String
    }

    @State private var camera = ReceiptCamera()
    @State private var permissions = PermissionsModel()
    @State private var hasCheckedPermission = false
    @State private var scannerFailed = false
    @State private var photo: UIImage?
    @State private var failure: Failure?
    @State private var isPickingPhoto = false
    @State private var photoItem: PhotosPickerItem?

    private var isReading: Bool {
        photo != nil
    }

    private var isScannerLive: Bool {
        hasCheckedPermission && permissions.camera == .granted && !scannerFailed && ReceiptCameraView.isAvailable
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
            if let photo {
                reading(photo)
            }
        }
        .overlay(alignment: .top) { topBar }
        .overlay(alignment: .bottom) {
            if isScannerLive { bottomBar }
        }
        .photosPicker(isPresented: $isPickingPhoto, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await scanPickedPhoto(item) }
        }
        .task { await checkPermission() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, hasCheckedPermission else { return }
            Task { await permissions.refresh() }
        }
        .task(id: failure?.id) {
            guard failure != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            withAnimation(.smooth) { failure = nil }
        }
        .sensoryFeedback(.warning, trigger: failure?.id) { _, new in new != nil }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var content: some View {
        if !hasCheckedPermission {
            EmptyView()
        } else if permissions.camera == .notDetermined {
            unavailable(
                title: "Skanuj paragon aparatem",
                description: "Zezwól Zmykamy na dostęp do aparatu, żeby skanować paragony, albo wybierz zdjęcie paragonu z galerii."
            ) {
                Button("Pozwól na dostęp do aparatu") {
                    Task { await permissions.requestCamera() }
                }
                .buttonStyle(.glassProminent)
                pickPhotoButton
            }
        } else if permissions.camera == .denied {
            unavailable(
                title: "Brak dostępu do aparatu",
                description: "Wybierz zdjęcie paragonu z galerii albo włącz dostęp do aparatu w Ustawieniach."
            ) {
                Button("Wybierz z galerii") { isPickingPhoto = true }
                    .buttonStyle(.glassProminent)
                Button("Otwórz Ustawienia") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.glass)
            }
        } else if scannerFailed {
            unavailable(
                title: "Nie udało się uruchomić aparatu",
                description: "Aparat jest chwilowo niedostępny. Spróbuj ponownie albo wybierz zdjęcie paragonu z galerii."
            ) {
                Button("Spróbuj ponownie") {
                    Task {
                        await permissions.refresh()
                        scannerFailed = false
                    }
                }
                .buttonStyle(.glassProminent)
                pickPhotoButton
            }
        } else if !ReceiptCameraView.isAvailable {
            unavailable(
                title: "Skanowanie aparatem niedostępne",
                description: "To urządzenie nie obsługuje skanowania aparatem. Wybierz zdjęcie paragonu z galerii."
            ) {
                Button("Wybierz z galerii") { isPickingPhoto = true }
                    .buttonStyle(.glassProminent)
            }
        } else {
            ReceiptCameraView(camera: camera, isScanning: !isReading, onUnavailable: {
                scannerFailed = true
            })
            .ignoresSafeArea()
            .accessibilityLabel("Podgląd aparatu")
        }
    }

    private var topBar: some View {
        VStack(spacing: Spacing.s12) {
            HStack {
                circleButton("Zamknij", image: Image(.close)) { dismiss() }
                Spacer()
                Text("Skanuj paragon")
                    .typography(.headline)
                    .foregroundStyle(.white)
                Spacer()
                if isScannerLive {
                    circleButton(camera.isTorchOn ? "Wyłącz latarkę" : "Włącz latarkę", image: Image(systemName: camera.isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")) {
                        camera.setTorch(on: !camera.isTorchOn)
                    }
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            if let hintText {
                hint(hintText)
            }
        }
        .padding(.horizontal, Spacing.gutter)
        .padding(.top, Spacing.s8)
    }

    private var hintText: String? {
        if let failure { return failure.message }
        guard isScannerLive, !isReading else { return nil }
        return camera.seesReceipt ? "Paragon wykryty. Nie ruszaj telefonu." : "Nakieruj aparat na cały paragon"
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .typography(.subheadEmphasis)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Spacing.s16)
            .padding(.vertical, Spacing.s8)
            .glassEffect(.regular, in: .capsule)
            .contentTransition(.opacity)
            .animation(.smooth, value: text)
            .accessibilityAddTraits(.updatesFrequently)
    }

    private var bottomBar: some View {
        HStack {
            circleButton("Wybierz z galerii", image: Image(.photoLibrary)) { isPickingPhoto = true }
            Spacer()
            Button(action: capture) {
                Circle()
                    .fill(.white)
                    .padding(6)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 4) }
                    .frame(width: 76, height: 76)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zrób zdjęcie paragonu")
            Spacer()
            circleButton("Wpisz ręcznie", image: Image(.edit)) { dismiss() }
        }
        .disabled(isReading)
        .padding(.horizontal, Spacing.s24)
        .padding(.bottom, Spacing.s24)
    }

    private func reading(_ photo: UIImage) -> some View {
        Image(uiImage: photo)
            .resizable()
            .scaledToFit()
            .overlay { Color.black.opacity(0.45) }
            .overlay {
                VStack(spacing: Spacing.s12) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                    Text("Czytam paragon…")
                        .typography(.bodyEmphasis)
                        .foregroundStyle(.white)
                }
            }
            .ignoresSafeArea()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Czytam paragon")
    }

    private func circleButton(_ label: String, image: Image, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            image
                .resizable()
                .scaledToFit()
                .frame(width: 22, height: 22)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }

    private var pickPhotoButton: some View {
        Button("Wybierz z galerii") { isPickingPhoto = true }
            .buttonStyle(.glass)
    }

    private func unavailable(
        title: String,
        description: String,
        @ViewBuilder actions: () -> some View
    ) -> some View {
        ContentUnavailableView {
            Label(title, image: .photoCamera)
        } description: {
            Text(description)
        } actions: {
            actions()
            Button("Wpisz ręcznie") { dismiss() }
                .buttonStyle(.glass)
        }
        .background { theme.background.ignoresSafeArea() }
    }

    private func checkPermission() async {
        await permissions.refresh()
        if permissions.camera == .notDetermined {
            await permissions.requestCamera()
        }
        hasCheckedPermission = true
    }

    private func capture() {
        guard !isReading else { return }
        Task {
            let captured: UIImage
            do {
                captured = try await camera.capturePhoto()
            } catch {
                fail("Nie udało się zrobić zdjęcia. Spróbuj ponownie.")
                return
            }
            await read(captured, data: captured.jpegData(compressionQuality: 0.95))
        }
    }

    private func scanPickedPhoto(_ item: PhotosPickerItem) async {
        guard !isReading else { return }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            fail("Nie udało się wczytać zdjęcia.")
            return
        }
        await read(image, data: data)
    }

    private func read(_ image: UIImage, data: Data?) async {
        withAnimation(.smooth) { photo = image }
        camera.setTorch(on: false)
        let jpeg = await Task.detached { data.flatMap { ReceiptImage.jpeg(from: $0) } }.value
        guard let jpeg else {
            fail("Nie udało się wczytać zdjęcia.")
            return
        }
        do {
            let scan = try await store.scanReceipt(jpeg, in: trip)
            onScan(scan)
            dismiss()
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func fail(_ message: String) {
        withAnimation(.smooth) {
            photo = nil
            failure = Failure(message: message)
        }
        AccessibilityNotification.Announcement(message).post()
    }
}
