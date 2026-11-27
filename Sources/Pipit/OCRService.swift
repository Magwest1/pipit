import AppKit
import PipitCore

@MainActor final class OCRService {
    var onStatus: ((String) -> Void)?
    private var process: Process?
    private var input: Pipe?
    private var reader: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var idle: Task<Void, Never>?
    private var ready: CheckedContinuation<Void, Error>?
    private var request: CheckedContinuation<String, Error>?
    private var requestID: String?
    private var generation = UUID()
    private(set) var busy = false
    private var installContinuation: CheckedContinuation<Void, Error>?
    static let modelRevision = "23d544085c886bbdace647bcfab91203299417e2"
    static var modelRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pipit/Models")
    }
    var installed: Bool { FileManager.default.fileExists(atPath: Self.modelRoot.appendingPathComponent("installed.json").path) }
    func install() async throws {
        guard !busy else { return }; busy = true; defer { busy = false }
        cancelWorker(); onStatus?("Downloading OCR model…")
        try await withCheckedThrowingContinuation { continuation in
            installContinuation = continuation
            do { try launch(install: true) } catch { fail(error) }
        }
        onStatus?("OCR model installed")
    }
    func extract(_ image: URL) async throws -> String {
        guard !busy else { throw error("OCR is already running.") }
        busy = true; defer { busy = false }
        idle?.cancel()
        if process == nil {
            onStatus?("Loading OCR model…")
            try await withCheckedThrowingContinuation { continuation in
                ready = continuation
                do { try launch(install: false) } catch { fail(error) }
            }
        }
        onStatus?("Reading text…")
        let text: String = try await withCheckedThrowingContinuation { continuation in
            request = continuation; requestID = UUID().uuidString
            do {
                let data = try JSONSerialization.data(withJSONObject: ["id": requestID!, "imagePath": image.path])
                try input?.fileHandleForWriting.write(contentsOf: data + Data([10]))
                armTimeout(seconds: 300)
            } catch { fail(error) }
        }
        idle = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.cancelWorker()
        }
        return OCRText.clean(text)
    }
    func cancel() { fail(error("OCR cancelled.")) }
    private func launch(install: Bool) throws {
        let executable = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/PipitOCR")
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw error("This build does not include the OCR worker.") }
        try FileManager.default.createDirectory(at: Self.modelRoot, withIntermediateDirectories: true)
        let worker = Process(); let output = Pipe(); let input = Pipe()
        worker.executableURL = executable
        worker.arguments = [install ? "install" : "serve", Self.modelRoot.path]
        worker.standardInput = input; worker.standardOutput = output
        // Never log screenshots or recognized text. Worker diagnostics are bounded JSON messages.
        worker.standardError = FileHandle.nullDevice
        let token = UUID(); generation = token
        try worker.run(); self.process = worker; self.input = input
        armTimeout(seconds: install ? 3600 : 180)
        reader = Task { [weak self] in
            do {
                for try await line in output.fileHandleForReading.bytes.lines {
                    guard let self, self.generation == token else { return }
                    self.receive(line)
                }
                guard let self, self.generation == token else { return }
                self.fail(self.error("The OCR worker stopped unexpectedly."))
            } catch {
                guard let self, self.generation == token else { return }; self.fail(error)
            }
        }
    }
    private func receive(_ line: String) {
        guard let data = line.data(using: .utf8),
              let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let message = event["error"] as? String { fail(error(message)); return }
        switch event["event"] as? String {
        case "progress":
            let percent = event["percent"] as? Int ?? 0; onStatus?("Downloading OCR model · \(percent)%")
        case "installed":
            let continuation = installContinuation; installContinuation = nil
            cancelWorker(); continuation?.resume()
        case "ready":
            timeout?.cancel(); let continuation = ready; ready = nil; continuation?.resume()
        case "result":
            guard event["id"] as? String == requestID else { return }
            timeout?.cancel()
            let continuation = request; request = nil; requestID = nil
            if event["truncated"] as? Bool == true { continuation?.resume(throwing: error("Text exceeded the OCR limit. Capture a smaller region.")) }
            else { continuation?.resume(returning: event["text"] as? String ?? "") }
        default: break
        }
    }
    private func armTimeout(seconds: Int) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self else { return }; self.fail(self.error("OCR timed out. Try again or select a smaller region."))
        }
    }
    private func fail(_ error: Error) {
        let loading = ready; ready = nil
        let pending = request; request = nil; requestID = nil
        let installing = installContinuation; installContinuation = nil
        cancelWorker()
        loading?.resume(throwing: error); pending?.resume(throwing: error); installing?.resume(throwing: error)
    }
    private func cancelWorker() {
        generation = UUID(); timeout?.cancel(); idle?.cancel(); reader?.cancel(); reader = nil
        let old = process; process = nil
        try? input?.fileHandleForWriting.close(); input = nil
        if let old, old.isRunning {
            old.terminate()
            Task.detached {
                try? await Task.sleep(for: .seconds(2))
                if old.isRunning { kill(old.processIdentifier, SIGKILL) }
            }
        }
    }
    private func error(_ message: String) -> NSError { NSError(domain: "Pipit", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
