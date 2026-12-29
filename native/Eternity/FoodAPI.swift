import Foundation

struct FoodError: Error {
    var message: String
    var notFound = false
    var offline = false
}

/// Rozpoznání jídla dělá stejný server jako u webové verze, klíč ke Gemini zůstává na něm.
enum FoodAPI {
    private static let base = "https://kcal-topaz.vercel.app/api"

    private struct Remote: Decodable {
        struct Per100: Decodable { let kcal: Double; let protein: Double; let carbs: Double? }
        let name: String
        let unit: String?
        let grams: Double
        let per100g: Per100

        var portion: Portion {
            let amount = grams > 0 ? grams : 100
            return Portion(key: UUID().uuidString, name: name.isEmpty ? "Rozpoznané jídlo" : name, unit: .grams, baseGrams: 100,
                           per: Macros(kcal: per100g.kcal, protein: per100g.protein, carbs: per100g.carbs ?? 0),
                           defaultAmount: amount, isMl: unit == "ml")
        }
    }

    private struct Line: Decodable {
        let type: String?
        let item: Remote?
        let comment: String?
        let error: String?
        let notFound: Bool?
    }

    /// Probudí funkci na serveru, ať první odhad nečeká na studený start.
    static func warmUp() {
        guard Launch.demo == nil, let url = URL(string: "\(base)/analyze") else { return }
        Task { _ = try? await URLSession.shared.data(from: url) }
    }

    static func text(_ text: String) async throws -> ([Portion], String) { try await analyze(["text": text, "mode": "text"]) }

    static func photo(_ base64: String, label: Bool) async throws -> ([Portion], String) {
        try await analyze(["image": ["data": base64, "mimeType": "image/jpeg"], "mode": label ? "label" : "food"])
    }

    static func barcode(_ code: String) async throws -> ([Portion], String) {
        try await guarded {
            guard let url = URL(string: "\(base)/barcode?code=\(code.filter(\.isNumber))") else { throw URLError(.badURL) }
            let (data, response) = try await URLSession.shared.data(from: url)
            let line = try JSONDecoder().decode(Line.self, from: data)
            let status = (response as? HTTPURLResponse)?.statusCode
            if status == 200, let item = line.item { return ([item.portion], line.comment ?? "") }
            throw FoodError(message: line.error ?? "Kód se nepodařilo dohledat.", notFound: status == 404 || line.notFound == true)
        }
    }

    private static func analyze(_ body: [String: Any]) async throws -> ([Portion], String) {
        try await guarded {
            guard let url = URL(string: "\(base)/analyze") else { throw URLError(.badURL) }
            var request = URLRequest(url: url, timeoutInterval: 90)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            var items: [Portion] = []
            var comment = ""
            for try await raw in bytes.lines {
                guard let data = raw.data(using: .utf8), let line = try? JSONDecoder().decode(Line.self, from: data) else { continue }
                if let error = line.error { throw FoodError(message: error) }
                if let item = line.item { items.append(item.portion) }
                if line.type == "done" { comment = line.comment ?? "" }
            }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw FoodError(message: "AI teď neodpovídá. Zkus to za chvíli.") }
            guard !items.isEmpty else { throw FoodError(message: "Nic jsem nerozpoznal. Zkus to popsat jinak.") }
            return (items, comment)
        }
    }

    private static func guarded(_ work: () async throws -> ([Portion], String)) async throws -> ([Portion], String) {
        do { return try await work() } catch let error as FoodError { throw error } catch let error as URLError {
            let offline = [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code)
            throw FoodError(message: "Server neodpověděl. Zkus to znovu.", offline: offline)
        } catch { throw FoodError(message: "Odpověď se nepodařilo přečíst. Zkus to znovu.") }
    }
}
