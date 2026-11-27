import Foundation
import Darwin
import MLX
import MLXLMCommon
import MLXVLM
import MLXHuggingFace
import HuggingFace
import Tokenizers

private let repository = "lightonai/LightOnOCR-3-1B"
private let revision = "23d544085c886bbdace647bcfab91203299417e2"
private func emit(_ value: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else { return }
    FileHandle.standardOutput.write(data + Data([10]))
}
private struct Request: Decodable { let id: String; let imagePath: String }
private struct Installation: Codable { let revision: String; let path: String }

@main struct PipitOCR {
    static func main() async {
        do { try await run() }
        catch { emit(["event": "error", "error": error.localizedDescription]); exit(1) }
    }
    static func run() async throws {
        guard CommandLine.arguments.count == 3, ["install", "serve"].contains(CommandLine.arguments[1]) else {
            throw CocoaError(.coderInvalidValue)
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let marker = root.appendingPathComponent("installed.json")
        if CommandLine.arguments[1] == "install" {
            let cache = HubCache(cacheDirectory: root.appendingPathComponent("hub"))
            guard let repo = Repo.ID(rawValue: repository) else { throw CocoaError(.coderInvalidValue) }
            let client = HubClient(cache: cache)
            let directory = try await client.downloadSnapshot(of: repo, revision: revision,
                matching: ["*.json", "*.safetensors", "*.jinja", "*.txt", "*.model"],
                progressHandler: { progress in emit(["event": "progress", "percent": Int(progress.fractionCompleted * 100)]) })
            try validate(directory)
            try JSONEncoder().encode(Installation(revision: revision, path: directory.path)).write(to: marker, options: .atomic)
            emit(["event": "installed"]); return
        }
        let installation = try JSONDecoder().decode(Installation.self, from: Data(contentsOf: marker))
        guard installation.revision == revision else { throw CocoaError(.fileReadCorruptFile) }
        let directory = URL(fileURLWithPath: installation.path, isDirectory: true)
        try validate(directory)
        // Serving loads only the installed snapshot. No hub downloader is used during OCR.
        let model = try await VLMModelFactory.shared.loadContainer(from: directory, using: #huggingFaceTokenizerLoader())
        emit(["event": "ready"])
        while let line = readLine() {
            let request = try JSONDecoder().decode(Request.self, from: Data(line.utf8))
            let url = URL(fileURLWithPath: request.imagePath)
            guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileReadNoSuchFile) }
            let session = ChatSession(model, generateParameters: GenerateParameters(maxTokens: 4096, temperature: 0),
                                      processing: UserInput.Processing(resize: CGSize(width: 1540, height: 1540)))
            var text = ""
            var count = 0
            do {
                for try await event in session.streamDetails(to: "", role: .user, images: [.url(url)], videos: []) {
                    switch event {
                    case .chunk(let chunk): text += chunk
                    case .info(let info): count = info.generationTokenCount
                    case .toolCall: break
                    }
                }
            } catch {
                await session.synchronize(); await session.clear(); await session.synchronize(); throw error
            }
            await session.synchronize(); await session.clear(); await session.synchronize()
            Stream.defaultStream(Device.defaultDevice()).synchronize(); Memory.clearCache(); Stream.defaultStream(Device.defaultDevice()).synchronize()
            emit(["event": "result", "id": request.id, "text": text, "truncated": count >= 4096])
        }
    }
    static func validate(_ directory: URL) throws {
        for file in ["model.safetensors", "config.json", "tokenizer.json", "tokenizer_config.json", "processor_config.json"] {
            let attributes = try FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent(file).path)
            guard let size = attributes[.size] as? NSNumber, size.intValue > 0 else { throw CocoaError(.fileReadCorruptFile) }
        }
    }
}
