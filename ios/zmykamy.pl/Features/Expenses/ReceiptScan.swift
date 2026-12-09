import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What the backend read from a receipt photo. `amount` is in minor units of `currency`,
/// or of the trip currency when the currency wasn't recognized.
nonisolated struct ReceiptScan: Decodable, Equatable, Sendable {
    let merchant: String?
    let amount: Int?
    let currency: String?
    let date: LocalDate?
    let icon: String

    /// The expense form fields a scan fills in; whatever the scan couldn't read stays as it was.
    nonisolated struct Fields: Equatable, Sendable {
        var title: String
        var amountText: String
        var currency: String
        var date: LocalDate
        var icon: PlanIcon
    }

    func filling(_ fields: Fields, tripCurrency: String) -> Fields {
        var filled = fields
        if let merchant, !merchant.isEmpty {
            filled.title = merchant
        }
        if let currency {
            filled.currency = currency
        }
        if let amount {
            let amountCurrency = currency ?? tripCurrency
            filled.currency = amountCurrency
            filled.amountText = MoneyFormat.input(minorUnits: amount, currency: amountCurrency)
        }
        if let date {
            filled.date = date
        }
        if let icon = PlanIcon(rawValue: icon) {
            filled.icon = icon
        }
        return filled
    }
}

/// Prepares photos for scanning: small enough to upload quickly, sharp enough to read.
nonisolated enum ReceiptImage {
    static let maxPixelSize = 2000

    static func jpeg(from imageData: Data, quality: Double = 0.8) -> Data? {
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
        else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
