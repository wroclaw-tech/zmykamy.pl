import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import zmykamy_pl

struct ReceiptScanTests {
    private static let current = ReceiptScan.Fields(
        title: "Zakupy",
        amountText: "10",
        currency: "PLN",
        date: LocalDate(year: 2027, month: 5, day: 12),
        icon: .restaurant
    )

    private func scan(_ json: String) throws -> ReceiptScan {
        try APIClient.decoder.decode(ReceiptScan.self, from: Data(json.utf8))
    }

    @Test func decodesWhatTheBackendReadFromTheReceipt() throws {
        let receipt = try scan(#"{"merchant":"PINGO DOCE","amount":4782,"currency":"EUR","date":"2027-05-14","icon":"shopping_cart"}"#)

        #expect(receipt == ReceiptScan(merchant: "PINGO DOCE", amount: 4782, currency: "EUR", date: LocalDate(year: 2027, month: 5, day: 14), icon: "shopping_cart"))
    }

    @Test func decodesDetailsTheBackendCouldNotRead() throws {
        let receipt = try scan(#"{"merchant":null,"amount":null,"currency":null,"date":null,"icon":"savings"}"#)

        #expect(receipt == ReceiptScan(merchant: nil, amount: nil, currency: nil, date: nil, icon: "savings"))
    }

    @Test(arguments: [
        (4782, "EUR" as String?, "47,82", "EUR"),
        (1500, "JPY", "1500", "JPY"),
        (2000, "PLN", "20", "PLN"),
        (1250, nil, "12,50", "PLN"),
    ])
    func fillsTheAmountInTheReceiptCurrency(amount: Int, currency: String?, amountText: String, formCurrency: String) {
        let receipt = ReceiptScan(merchant: "PINGO DOCE", amount: amount, currency: currency, date: nil, icon: "shopping_cart")

        let filled = receipt.filling(Self.current, tripCurrency: "PLN")

        #expect(filled.amountText == amountText)
        #expect(filled.currency == formCurrency)
        #expect(MoneyFormat.minorUnits(from: filled.amountText, currency: filled.currency) == amount)
    }

    @Test func fillsTitleDateAndCategory() {
        let receipt = ReceiptScan(merchant: "PINGO DOCE", amount: 4782, currency: "EUR", date: LocalDate(year: 2027, month: 5, day: 14), icon: "shopping_cart")

        let filled = receipt.filling(Self.current, tripCurrency: "PLN")

        #expect(filled.title == "PINGO DOCE")
        #expect(filled.date == LocalDate(year: 2027, month: 5, day: 14))
        #expect(filled.icon == .shoppingCart)
    }

    @Test func keepsWhatTheScanCouldNotRead() {
        let receipt = ReceiptScan(merchant: nil, amount: nil, currency: nil, date: nil, icon: "rocket")

        #expect(receipt.filling(Self.current, tripCurrency: "PLN") == Self.current)
    }

    @Test func switchesTheCurrencyEvenWithoutAReadableTotal() {
        let receipt = ReceiptScan(merchant: nil, amount: nil, currency: "EUR", date: nil, icon: "savings")

        let filled = receipt.filling(Self.current, tripCurrency: "PLN")

        #expect(filled.currency == "EUR")
        #expect(filled.amountText == "10")
    }

    @Test(arguments: [(4000, 3000, 2000, 1500), (1500, 3000, 1000, 2000), (800, 600, 800, 600)])
    func shrinksLargePhotosBeforeUpload(width: Int, height: Int, expectedWidth: Int, expectedHeight: Int) throws {
        let jpeg = try #require(ReceiptImage.jpeg(from: try Self.png(width: width, height: height)))

        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(CGImageSourceGetType(source).map { $0 as String } == UTType.jpeg.identifier)
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == expectedWidth)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == expectedHeight)
    }

    @Test func rejectsDataThatIsNotAnImage() {
        #expect(ReceiptImage.jpeg(from: Data("not an image".utf8)) == nil)
    }

    private static func png(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }
}

@MainActor
struct ReceiptScanStoreTests {
    let backend = FakeBackend()
    let trip = Trip.fixture()

    private func store() -> ExpensesStore {
        let auth = backend.signedIn()
        return ExpensesStore(api: backend.api(auth), trips: TripsStore(auth: auth, client: backend.apiClient))
    }

    @Test func sendsThePhotoAsRawJPEG() async throws {
        backend.on("POST", "trips/t1/scans/receipt", json: #"{"merchant":"PINGO DOCE","amount":4782,"currency":"EUR","date":"2027-05-14","icon":"shopping_cart"}"#)
        let photo = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x01])

        let receipt = try await store().scanReceipt(photo, in: trip)

        let request = try #require(backend.requests("POST", "trips/t1/scans/receipt").first)
        #expect(request.body == photo)
        #expect(request.header("Content-Type") == "image/jpeg")
        #expect(request.header("Authorization") == "Bearer token-1")
        #expect(receipt.merchant == "PINGO DOCE")
    }

    @Test(arguments: [
        (422, "not_a_receipt", "Nie widać paragonu"),
        (503, "scan_unavailable", "Wpisz wydatek ręcznie"),
        (502, "scan_failed", "Nie udało się odczytać paragonu"),
    ])
    func explainsWhyTheScanFailed(status: Int, code: String, message: String) async {
        backend.on("POST", "trips/t1/scans/receipt", status: status, json: #"{"error":{"code":"\#(code)","message":"x"}}"#)

        await #expect(throws: APIError.server(status: status, code: code)) {
            _ = try await store().scanReceipt(Data([0xFF, 0xD8]), in: trip)
        }
        #expect(APIError.server(status: status, code: code).localizedDescription.contains(message))
    }
}
